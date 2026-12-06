#!/usr/bin/env bash
# Second half of a password rotation (Rotate-LabSecrets.ps1 is the first): sets a P4 user's
# password to the current value of its Key Vault secret, then proves the new one works.
# Changing the password invalidates the user's existing tickets.
#
#   sudo ./rotate-p4-password.sh svc-jenkins
#
# Not for p4admin: changing your own password needs the old one too. Do that by hand:
#   p4 -u p4admin passwd   (enter the old password, then the new one from Key Vault twice)
. "$(dirname "$0")/../lib.sh"

require_root
load_env
require_vars P4_SUPER_USER
user="${1:?usage: $0 <p4-user>}"
[[ "$user" != "$P4_SUPER_USER" ]] || die "rotate $P4_SUPER_USER by hand (see the comment at the top of this script)"
secret_for_user "$user" >/dev/null

ensure_login "$P4_SUPER_USER"
set_password "$user"
verify_login "$user" || die "$user can't log in with the new password"
log "$user now uses the current value of $(secret_for_user "$user"). Next: prove the old password fails."
[[ "$user" == "$P4_BACKUP_USER" ]] && p4_login "$user" "$(secret_for_user "$user")"   # fresh ticket for the timer
exit 0
