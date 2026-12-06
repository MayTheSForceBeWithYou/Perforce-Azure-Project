#!/usr/bin/env bash
# Shared helpers for config/p4/*.sh. Source it:  . "$(dirname "$0")/lib.sh"
# Secrets are read from Key Vault with the VM's managed identity and kept in shell
# variables only: never echoed, never written to disk, never passed as arguments.

set -Eeuo pipefail

ENV_FILE="${P4LAB_ENV:-/etc/perforce/p4lab.env}"

log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

require_root() { [[ $EUID -eq 0 ]] || die "run as root (sudo $0)"; }

load_env() {
  [[ -r "$ENV_FILE" ]] || die "$ENV_FILE not found. Run install-p4d.sh first (Invoke-Configure.ps1 copies it)."
  set -a
  # shellcheck source=p4lab.env
  . "$ENV_FILE"
  set +a
}

require_vars() {
  local v
  for v in "$@"; do [[ -n "${!v:-}" ]] || die "$v is not set in $ENV_FILE"; done
}

# Access token for an Azure resource from the instance metadata service (IMDS). Only
# reachable from inside the VM; it returns a token for the VM's managed identity.
imds_token() {
  local resource="$1"
  curl -sf --max-time 10 -H Metadata:true \
    "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=${resource}" |
    jq -er .access_token || die "no managed identity token for $resource (is the identity enabled?)"
}

# Prints one secret's current value to stdout, for capture into a variable:
#   pw="$(kv_secret p4-admin-password)"
kv_secret() {
  local name="$1" token
  require_vars KEY_VAULT_NAME
  token="$(imds_token https://vault.azure.net)"
  curl -sf --max-time 15 -H "Authorization: Bearer $token" \
    "https://${KEY_VAULT_NAME}.vault.azure.net/secrets/${name}?api-version=7.4" |
    jq -er .value || die "can't read secret $name from $KEY_VAULT_NAME (role 'Key Vault Secrets User'? firewall?)"
}

# p4 as a given user on this host. Tickets live in a file only the perforce account can read.
P4_TICKETS_FILE=/p4/.p4tickets
P4_TRUST_FILE=/p4/.p4trust
p4u() {
  local user="$1"; shift
  P4PORT="ssl:localhost:${P4PORT##*:}" P4USER="$user" P4TICKETS="$P4_TICKETS_FILE" P4TRUST="$P4_TRUST_FILE" \
    p4 "$@"
}

# Log a user in, with the password piped on stdin (never on the command line).
p4_login() {
  local user="$1" secret="$2" pw
  pw="$(kv_secret "$secret")"
  printf '%s\n' "$pw" | p4u "$user" login >/dev/null || die "p4 login failed for $user"
  unset pw
  # The submit trigger runs as the perforce account and uses these tickets too.
  chown perforce:perforce "$P4_TICKETS_FILE" 2>/dev/null || true
  chmod 600 "$P4_TICKETS_FILE"
}

# Wait until p4d answers on its port.
wait_for_p4d() {
  local _
  for _ in $(seq 1 30); do
    # Accept our own server's TLS fingerprint (localhost). Fails quietly until p4d is up.
    p4u "${P4_SUPER_USER:-p4admin}" trust -y -f >/dev/null 2>&1 || true
    if p4u "${P4_SUPER_USER:-p4admin}" -ztag info >/dev/null 2>&1; then
      chown perforce:perforce "$P4_TRUST_FILE" 2>/dev/null || true   # triggers read it too
      return 0
    fi
    sleep 2
  done
  die "p4d didn't answer on ${P4PORT} within 60 seconds: journalctl -u p4d -n 50"
}

# Key Vault secret that holds each P4 user's password (see Get-LabSecretCatalog).
secret_for_user() {
  case "$1" in
    p4admin) echo p4-admin-password ;;
    svc-jenkins) echo p4-svc-jenkins-password ;;
    op-backup) echo p4-op-backup-password ;;
    dev1) echo p4-dev1-password ;;
    artist1) echo p4-artist1-password ;;
    *) die "no Key Vault secret for P4 user $1" ;;
  esac
}

# Set another user's password as the super user, from its Key Vault secret.
# p4 asks for the new password twice, so it's sent twice.
set_password() {
  local user="$1" pw
  pw="$(kv_secret "$(secret_for_user "$user")")"
  printf '%s\n%s\n' "$pw" "$pw" | p4u "${P4_SUPER_USER:-p4admin}" passwd "$user" >/dev/null ||
    die "couldn't set the password for $user"
  unset pw
}

# Prove a user can log in with its current Key Vault password, without touching the shared
# ticket file: the ticket goes to a temporary file that's deleted straight away.
verify_login() {
  local user="$1" pw tickets rc=0
  pw="$(kv_secret "$(secret_for_user "$user")")"
  tickets="$(mktemp)"
  printf '%s\n' "$pw" | P4TICKETS="$tickets" P4PORT="ssl:localhost:${P4PORT##*:}" P4USER="$user" P4TRUST="$P4_TRUST_FILE" \
    p4 login >/dev/null 2>&1 || rc=$?
  rm -f "$tickets"; unset pw
  return $rc
}

# Log in the account that runs backups, if its ticket is missing or expired.
ensure_login() {
  local user="$1"
  p4u "$user" login -s >/dev/null 2>&1 || p4_login "$user" "$(secret_for_user "$user")"
}
