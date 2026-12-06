#!/usr/bin/env bash
# Restores the P4 Server from a backup in the p4-backups container. DESTRUCTIVE: the current
# server's database is replaced. The old P4ROOT is kept beside it (P4ROOT.before-restore-*)
# so you can go back. Submits made after that backup's checkpoint are lost.
#
#   sudo ./p4-restore.sh --list
#   sudo ./p4-restore.sh latest --yes
#   sudo ./p4-restore.sh p4lab-20261206T213000Z.tgz --yes
#
# Steps: download -> stop p4d -> move P4ROOT and the live journal aside -> unpack the depot
# files -> rebuild the database from the checkpoint (p4d -jr) -> start p4d -> p4 verify.
. "$(dirname "$0")/../lib.sh"

require_root
load_env
require_vars STORAGE_ACCOUNT P4ROOT P4JOURNAL P4_SUPER_USER

container="https://${STORAGE_ACCOUNT}.blob.core.windows.net/p4-backups"
token="$(imds_token https://storage.azure.com/)"
list_backups() {
  curl -sf -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03" \
    "${container}?restype=container&comp=list&prefix=p4lab-" |
    grep -o '<Name>[^<]*</Name>' | sed 's/<[^>]*>//g' | sort
}

case "${1:-}" in
  --list|"") list_backups || log "no backups (or the container can't be read)"; exit 0 ;;
  latest) name="$(list_backups | tail -n1 || true)"; [[ -n "$name" ]] || die "no backups in $container" ;;
  *) name="$1" ;;
esac
[[ "${2:-}" == --yes ]] || die "restoring replaces the server's database. Run again with --yes: $0 $name --yes"

work="/p4/restore-$(date -u +%Y%m%dT%H%M%SZ)"
install -d -o perforce -g perforce -m 750 "$work"
log "Downloading $name"
curl -sf -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03" -o "$work/$name" "$container/$name" ||
  die "download failed: $container/$name"
tar -xzf "$work/$name" -C "$work"
ckp="$(find "$work" -name '*.ckp.*' ! -name '*.md5' | head -n1)"
[[ -n "$ckp" ]] || die "no checkpoint inside $name"

log "Stopping p4d"
systemctl stop p4d
aside="${P4ROOT}.before-restore-$(date -u +%Y%m%dT%H%M%SZ)"
mv "$P4ROOT" "$aside"
[[ -f "$P4JOURNAL" ]] && mv "$P4JOURNAL" "$aside/journal.live"
mv "$work${P4ROOT}" "$P4ROOT"
chown -R perforce:perforce "$P4ROOT"

log "Rebuilding the database from $(basename "$ckp")"
P4D_BIN="$(systemctl show -p ExecStart p4d | grep -o 'path=[^ ;]*' | cut -d= -f2)"
sudo -u perforce "$P4D_BIN" -r "$P4ROOT" -J "$P4JOURNAL" -jr "$ckp" || die "p4d -jr failed; the old server is in $aside"
systemctl start p4d
wait_for_p4d
p4_login "$P4_SUPER_USER" "$(secret_for_user "$P4_SUPER_USER")"
log "Verifying archive files against the database (p4 verify)"
if p4u "$P4_SUPER_USER" verify -q //... >&2; then log "Restore complete. Old server kept in $aside"
else die "p4 verify reported problems (above). The old server is in $aside"; fi
rm -rf "$work"
