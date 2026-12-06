#!/usr/bin/env bash
# Shows how much of the free tier is used: 5 standard users and 20 workspaces. Over either
# limit, the whole server is limited to 1,000 files (reference/verified-facts.md).
# Operator and service users don't count. Exit 1 when a limit is exceeded.
#
#   sudo ./license-report.sh
. "$(dirname "$0")/../lib.sh"

require_root
load_env
require_vars P4_SUPER_USER
SU="$P4_SUPER_USER"
ensure_login "$SU"

USER_LIMIT=5
CLIENT_LIMIT=20
standard="$(p4u "$SU" -ztag -F '%Type% %User%' users -a | awk '$1=="standard"{print $2}')"
users="$(grep -c . <<< "$standard" || true)"
clients="$(p4u "$SU" -ztag -F %client% clients | grep -c . || true)"

printf 'Standard users: %s of %s  (%s)\n' "$users" "$USER_LIMIT" "$(paste -sd' ' <<< "$standard")"
printf 'Workspaces:     %s of %s\n' "$clients" "$CLIENT_LIMIT"
echo '--- p4 license -u (the server'"'"'s own count) ---'
p4u "$SU" license -u || log "p4 license -u failed; the counts above still apply"

status=0
(( users > USER_LIMIT )) && { log "OVER the user limit: remove a standard user (p4 user -d -f <name>)"; status=1; }
(( clients > CLIENT_LIMIT )) && { log "OVER the workspace limit: run remove-stale-workspaces.sh"; status=1; }
(( clients >= CLIENT_LIMIT - 2 && clients <= CLIENT_LIMIT )) && log "Close to the workspace limit: run remove-stale-workspaces.sh"
exit $status
