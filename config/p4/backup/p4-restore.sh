#!/usr/bin/env bash
# Restores the P4 Server from a backup made by p4-backup.sh. DESTRUCTIVE: the current
# server's database is replaced. The old P4ROOT is kept beside it (P4ROOT.before-restore-*)
# so you can go back. Submits made after that backup's checkpoint are lost.
#
#   sudo ./p4-restore.sh --list                          backups in the p4-backups container
#   sudo ./p4-restore.sh latest --yes                    the newest one
#   sudo ./p4-restore.sh p4lab-20261206T213000Z.tgz --yes
#   sudo ./p4-restore.sh --from-file /path/backup.tgz --yes
#   sudo ./p4-restore.sh latest --yes --if-new-server    what Invoke-Configure.ps1 runs: does
#        nothing if this server already holds lab data, or if there's no backup yet
#
# Steps: download -> stop p4d -> move P4ROOT and the live journal aside -> unpack the depot
# files -> rebuild the database from the checkpoint (p4d -jr) -> start p4d -> p4 verify.
#
# "Lab data" means $P4ROOT/.p4lab-initialized, which seed-game.sh writes after the first
# import. It's inside P4ROOT, so every backup carries it and every restore brings it back.
. "$(dirname "$0")/../lib.sh"

require_root
load_env
require_vars P4ROOT P4JOURNAL P4_SUPER_USER
MARKER="$P4ROOT/.p4lab-initialized"

SOURCE=""; FILE=""; YES=false; IF_NEW=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --list) SOURCE=list; shift ;;
    --from-file) FILE="${2:?--from-file needs a path}"; SOURCE="file"; shift 2 ;;
    --yes) YES=true; shift ;;
    --if-new-server) IF_NEW=true; shift ;;
    -*) die "unknown option $1 (see the comment at the top of $0)" ;;
    *) SOURCE="$1"; shift ;;
  esac
done
[[ -n "$SOURCE" ]] || SOURCE=list

if $IF_NEW && [[ -e "$MARKER" ]]; then
  log "This server already holds lab data ($MARKER): not restoring."
  exit 0
fi

blob_api() { curl -sf -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03" "$@"; }
if [[ "$SOURCE" != file ]]; then
  require_vars STORAGE_ACCOUNT
  container="https://${STORAGE_ACCOUNT}.blob.core.windows.net/p4-backups"
  token="$(imds_token https://storage.azure.com/)"
  list_backups() {
    blob_api "${container}?restype=container&comp=list&prefix=p4lab-" |
      grep -o '<Name>[^<]*</Name>' | sed 's/<[^>]*>//g' | sort
  }
fi

case "$SOURCE" in
  list) list_backups || log "no backups (or the container can't be read)"; exit 0 ;;
  latest)
    name="$(list_backups | tail -n1 || true)"
    if [[ -z "$name" ]]; then
      $IF_NEW && { log "No backup in $container yet: starting a new server."; exit 0; }
      die "no backups in $container"
    fi ;;
  file) [[ -f "$FILE" ]] || die "no such file: $FILE"; name="$(basename "$FILE")" ;;
  *) name="$SOURCE" ;;
esac
$YES || die "restoring replaces the server's database. Run again with --yes."

work="/p4/restore-$(date -u +%Y%m%dT%H%M%SZ)"
install -d -o perforce -g perforce -m 750 "$work"
if [[ "$SOURCE" == file ]]; then
  cp "$FILE" "$work/$name"
else
  log "Downloading $name"
  blob_api -o "$work/$name" "$container/$name" || die "download failed: $container/$name"
fi
tar -xzf "$work/$name" -C "$work"
ckp="$(find "$work" -name '*.ckp.*' ! -name '*.md5' | head -n1)"
[[ -n "$ckp" ]] || die "no checkpoint inside $name"
[[ -d "$work${P4ROOT}" ]] || die "no ${P4ROOT} inside $name"

log "Stopping p4d"
systemctl stop p4d
aside="${P4ROOT}.before-restore-$(date -u +%Y%m%dT%H%M%SZ)"
mv "$P4ROOT" "$aside"
[[ -f "$P4JOURNAL" ]] && mv "$P4JOURNAL" "$aside/journal.live"
mv "$work${P4ROOT}" "$P4ROOT"
chown -R perforce:perforce "$P4ROOT"

log "Rebuilding the database from $(basename "$ckp")"
P4D_BIN="$(systemctl show -p ExecStart p4d | grep -o 'path=[^ ;]*' | cut -d= -f2)"
sudo -u perforce "$P4D_BIN" -r "$P4ROOT" -J "$P4JOURNAL" -jr "$ckp" >&2 || die "p4d -jr failed; the old server is in $aside"
systemctl start p4d
wait_for_p4d
p4_login "$P4_SUPER_USER" "$(secret_for_user "$P4_SUPER_USER")"
log "Verifying archive files against the database (p4 verify)"
if p4u "$P4_SUPER_USER" verify -q //... >&2; then log "Restore of $name complete. Old server kept in $aside"
else die "p4 verify reported problems (above). The old server is in $aside"; fi
rm -rf "$work"
