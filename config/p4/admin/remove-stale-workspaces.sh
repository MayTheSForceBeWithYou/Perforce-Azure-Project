#!/usr/bin/env bash
# Lists workspaces nobody has used for N days (default 14) and, with --yes, deletes them.
# Jenkins creates one workspace per job, node and executor, so stale ones pile up toward the
# free tier's 20-workspace limit. Deleting a workspace spec doesn't delete any files from the
# depot, only the server's record of what that workspace had synced.
#
#   sudo ./remove-stale-workspaces.sh            # dry run: shows what would go
#   sudo ./remove-stale-workspaces.sh 7 --yes    # delete those unused for 7 days
. "$(dirname "$0")/../lib.sh"

require_root
load_env
require_vars P4_SUPER_USER
SU="$P4_SUPER_USER"
days="${1:-14}"; [[ "$days" =~ ^[0-9]+$ ]] || die "days must be a number"
ensure_login "$SU"

cutoff=$(( $(date +%s) - days * 86400 ))
stale="$(p4u "$SU" -ztag -F '%client% %Access%' clients | awk -v c="$cutoff" '$2 < c {print $1}')"
if [[ -z "$stale" ]]; then log "No workspace unused for $days days."; exit 0; fi
log "Unused for $days days or more:"; sed 's/^/  /' <<< "$stale" >&2
if [[ "${2:-}" != --yes ]]; then log "Dry run. Add --yes to delete them."; exit 0; fi
while read -r c; do p4u "$SU" client -d -f "$c" >&2; done <<< "$stale"
