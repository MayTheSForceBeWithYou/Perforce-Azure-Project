#!/usr/bin/env bash
# Helpers every lab VM script uses: logging, root check, settings file, and Key Vault secrets
# through the VM's managed identity. Sourced by config/p4/lib.sh and config/jenkins/lib.sh.
# Secrets are kept in shell variables only: never echoed, never written to disk, never
# passed as arguments.

set -Eeuo pipefail

log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

require_root() { [[ $EUID -eq 0 ]] || die "run as root (sudo $0)"; }

load_env() {
  # ENV_FILE is set by the sourcing lib.sh (p4 or jenkins); Invoke-Configure.ps1 installs it.
  [[ -r "${ENV_FILE:-}" ]] || die "${ENV_FILE:-settings file} not found. Run the install script first (Invoke-Configure.ps1 does)."
  set -a
  # shellcheck disable=SC1090  # the file is chosen at run time
  . "$ENV_FILE"
  set +a
}

require_vars() {
  local v
  for v in "$@"; do [[ -n "${!v:-}" ]] || die "$v is not set in ${ENV_FILE:-the settings file}"; done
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
  # Test seam for tests/integration/run-local-pipeline.sh only: secrets from files in a
  # throwaway folder instead of Key Vault. Never set on the lab VMs.
  if [[ -n "${P4LAB_TEST_SECRETS_DIR:-}" ]]; then
    log "TEST MODE: secret $name from $P4LAB_TEST_SECRETS_DIR, not Key Vault"
    cat "$P4LAB_TEST_SECRETS_DIR/$name" || die "no test secret $name"
    return 0
  fi
  require_vars KEY_VAULT_NAME
  token="$(imds_token https://vault.azure.net)"
  curl -sf --max-time 15 -H "Authorization: Bearer $token" \
    "https://${KEY_VAULT_NAME}.vault.azure.net/secrets/${name}?api-version=7.4" |
    jq -er .value || die "can't read secret $name from $KEY_VAULT_NAME (role 'Key Vault Secrets User'? firewall?)"
}
