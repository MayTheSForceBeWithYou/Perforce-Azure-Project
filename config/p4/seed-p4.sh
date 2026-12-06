#!/usr/bin/env bash
# Applies the server's configuration from specs/: users, groups, protections, configurables,
# the game depot and its streams, the typemap and the submit trigger. Idempotent: each spec
# is applied with 'p4 <spec> -i', which creates or updates it to match the file.
#
#   sudo ./seed-p4.sh        (Invoke-Configure.ps1 runs it after install-p4d.sh)
#
# Passwords come from Key Vault through the VM's managed identity and are piped to p4 on
# stdin. They're set only when a user is created; to change one later, use
# admin/rotate-p4-password.sh.
. "$(dirname "$0")/lib.sh"

require_root
load_env
require_vars KEY_VAULT_NAME P4_SUPER_USER P4_TRIGGER_DIR
HERE="$(cd "$(dirname "$0")" && pwd)"
SPECS="$HERE/specs"
SU="$P4_SUPER_USER"

wait_for_p4d

# 1. Super user ------------------------------------------------------------------------------
# On a new server there are no users and no protections, so anyone is super. At security
# level 4 (the default since 2026.1) the server refuses every command from a user without a
# password, 'p4 user' included, except setting that password. So the order is: set the
# password (which creates the user), log in, then apply the user spec. Later runs just log in.
if ! p4u "$SU" login -s >/dev/null 2>&1; then
  pw="$(kv_secret p4-admin-password)"
  if ! printf '%s\n' "$pw" | p4u "$SU" login >/dev/null 2>&1; then
    log "First run: creating super user $SU"
    printf '%s\n%s\n' "$pw" "$pw" | p4u "$SU" passwd >/dev/null || die "couldn't set $SU's first password"
  fi
  unset pw
  p4_login "$SU" p4-admin-password
fi
p4u "$SU" user -f -i < "$SPECS/user-$SU.txt" >/dev/null

# 2. Users ------------------------------------------------------------------------------------
existing="$(p4u "$SU" -ztag -F %User% users -a)"
for f in "$SPECS"/user-*.txt; do
  user="$(awk '$1=="User:"{print $2}' "$f")"
  p4u "$SU" user -f -i < "$f" >/dev/null
  if [[ "$user" != "$SU" ]] && ! grep -qx "$user" <<< "$existing"; then
    log "Created user $user; setting its password from Key Vault"
    set_password "$user"
  fi
done

# 3. Groups, then protections (the groups must exist before rules name them) ------------------
for f in "$SPECS"/group-*.txt; do p4u "$SU" group -i < "$f" >/dev/null; done
p4u "$SU" protect -i < "$SPECS/protect.txt" >/dev/null

# 4. Server configurables ---------------------------------------------------------------------
while IFS='=' read -r name value; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  p4u "$SU" configure set "$name=$value" >/dev/null
  # 'configure show' prints  security=4 (configure)  for most configurables, but
  # dm.user.noautocreate:2 (configure)  for debug-style ones (seen on 2026.2).
  actual="$(p4u "$SU" configure show "$name" | awk -F'[=: ]+' -v n="$name" '$1==n{print $2; exit}')"
  [[ "$actual" == "$value" ]] || die "configurable $name is '$actual' after setting '$value'"
done < "$SPECS/configurables.txt"

# 5. Depot, streams, typemap ------------------------------------------------------------------
p4u "$SU" depot -i < "$SPECS/depot-game.txt" >/dev/null
p4u "$SU" stream -i < "$SPECS/stream-main.txt" >/dev/null   # parent before child
p4u "$SU" stream -i < "$SPECS/stream-dev.txt" >/dev/null
p4u "$SU" typemap -i < "$SPECS/typemap.txt" >/dev/null

# 6. Triggers: scripts onto the server first, then the table that calls them -----------------------
install -o perforce -g perforce -m 750 "$HERE/triggers/check-submit.py" "$P4_TRIGGER_DIR/check-submit.py"
install -o perforce -g perforce -m 750 "$HERE/triggers/notify-jenkins.sh" "$P4_TRIGGER_DIR/notify-jenkins.sh"
p4u "$SU" triggers -i < "$SPECS/triggers.txt" >/dev/null

# 7. Unattended accounts log in once; their group gives the tickets no expiry ----------------
p4_login "$SU" p4-admin-password

log "Seeded. Users: $(p4u "$SU" -ztag -F %User% users -a | paste -sd' ')"
"$HERE/admin/license-report.sh"
