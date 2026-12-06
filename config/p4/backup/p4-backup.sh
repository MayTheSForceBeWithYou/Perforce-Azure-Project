#!/usr/bin/env bash
# Backs up the P4 Server:
#   1. 'p4 admin checkpoint': writes a checkpoint (the metadata database as one file) and
#      rotates the journal, both into P4_CHECKPOINT_DIR (journalPrefix)
#   2. a tarball of that checkpoint plus the depot archive files (the file contents)
#   3. upload to the p4-backups container with the VM's managed identity (no keys, no SAS),
#      and a check of the uploaded size; or, with --output, the tarball is left in a folder
#   4. keep only the last 3 checkpoints and journals on the disk
# The db.* files are left out on purpose: a restore rebuilds them from the checkpoint.
# Anything submitted after the checkpoint is not in this backup (that's your recovery point).
#
#   sudo ./p4-backup.sh                      (the p4-backup.timer runs it daily; Remove-Lab
#                                             runs it before a session teardown)
#   sudo ./p4-backup.sh --output /p4/manual  (a local tarball, no upload)
#   sudo ./p4-backup.sh --as op-backup       (checkpoint as another user, e.g. the operator)
#
# Prints the backup's name (or path, with --output) as its last line.
. "$(dirname "$0")/../lib.sh"

require_root
load_env
OUTPUT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output) OUTPUT="${2:?--output needs a folder}"; shift 2 ;;
    --as) P4_BACKUP_USER="${2:?--as needs a P4 user}"; shift 2 ;;
    *) die "unknown option $1 (see the comment at the top of $0)" ;;
  esac
done
require_vars P4_BACKUP_USER P4ROOT P4_CHECKPOINT_DIR
[[ -n "$OUTPUT" ]] || require_vars STORAGE_ACCOUNT

ensure_login "$P4_BACKUP_USER"
log "Checkpoint as $P4_BACKUP_USER"
p4u "$P4_BACKUP_USER" admin checkpoint >&2 || die "p4 admin checkpoint failed as $P4_BACKUP_USER"

# Files in the checkpoint folder matching a pattern, newest first (one path per line).
newest_first() {
  find "$P4_CHECKPOINT_DIR" -maxdepth 1 -type f -name "$1" ! -name '*.md5' -printf '%T@ %p\n' |
    sort -rn | cut -d' ' -f2-
}

ckp="$(newest_first '*.ckp.*' | head -n1 || true)"   # || true: head closing early mustn't trip pipefail
[[ -n "$ckp" ]] || die "no checkpoint found in $P4_CHECKPOINT_DIR after 'p4 admin checkpoint' (ls -l $P4_CHECKPOINT_DIR)"
log "Checkpoint file: $ckp"

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
name="p4lab-${stamp}.tgz"
staging="$(mktemp -d /p4/backup.XXXXXX)"; trap 'rm -rf "$staging"' EXIT
extra=(); [[ -f "$ckp.md5" ]] && extra+=("${ckp#/}.md5")
# GNU tar exits 1 when a file changed while it was read (someone submitted): still usable,
# because the restore checks every file with 'p4 verify'. Exit 2 is a real failure.
rc=0
tar -czf "$staging/$name" -C / --exclude='db.*' --exclude='*.lck' "${P4ROOT#/}" "${ckp#/}" "${extra[@]}" || rc=$?
(( rc <= 1 )) || die "tar failed (exit $rc)"
size="$(stat -c %s "$staging/$name")"
log "Archive $name: $size bytes"

if [[ -n "$OUTPUT" ]]; then
  install -d -m 750 "$OUTPUT"
  mv "$staging/$name" "$OUTPUT/$name"
  result="$OUTPUT/$name"
else
  url="https://${STORAGE_ACCOUNT}.blob.core.windows.net/p4-backups/${name}"
  token="$(imds_token https://storage.azure.com/)"
  curl -sf --max-time 1800 -X PUT -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03" \
    -H "x-ms-blob-type: BlockBlob" -H "Content-Type: application/gzip" \
    --upload-file "$staging/$name" "$url" || die "upload to $url failed (role 'Storage Blob Data Contributor' on p4-backups? storage firewall?)"
  remote="$(curl -sfI -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03" "$url" |
    awk 'tolower($1)=="content-length:"{gsub("\r",""); print $2}')"
  [[ "$remote" == "$size" ]] || die "uploaded blob is $remote bytes, local archive is $size"
  result="$name"
  log "Backed up to $url"
fi

# Keep the 3 newest checkpoints and rotated journals locally; the backup copy is elsewhere.
newest_first '*.ckp.*' | tail -n +4 | while read -r f; do rm -f "$f" "$f.md5"; done
newest_first '*.jnl.*' | tail -n +4 | while read -r f; do rm -f "$f"; done
echo "$result"
