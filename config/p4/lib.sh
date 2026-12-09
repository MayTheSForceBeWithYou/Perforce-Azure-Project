#!/usr/bin/env bash
# Shared helpers for config/p4/*.sh. Source it:  . "$(dirname "$0")/lib.sh"
# Secrets are read from Key Vault with the VM's managed identity and kept in shell
# variables only: never echoed, never written to disk, never passed as arguments.

# shellcheck disable=SC2034  # read by common/azure.sh (load_env)
ENV_FILE="${P4LAB_ENV:-/etc/perforce/p4lab.env}"
# shellcheck source=../common/azure.sh
. "$(dirname "${BASH_SOURCE[0]}")/../common/azure.sh"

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

# Set another user's password to its Key Vault value, in two steps. A password that a super
# user sets is EXPIRED (P4 2026.2: "Your password has expired, please change your password"
# at the user's next login), so:
#   1. the super user sets a random temporary password (p4 asks for it twice)
#   2. the user changes it to the Key Vault value (old, new, new), which isn't expired
# Every value travels on stdin; no password is an argument or touches the disk. Step 2 gets its
# own temporary ticket file, deleted straight away, so the shared one isn't touched. Never point
# P4TICKETS at /dev/null: this runs as root, and a tool that rewrites its ticket file could
# replace the device with a regular file that only root can write to.
set_password() {
  local user="$1" pw tmp tickets rc=0
  pw="$(kv_secret "$(secret_for_user "$user")")"
  tmp="Tmp$(head -c 24 /dev/urandom | base64 | tr -d '/+=\n')9"
  printf '%s\n%s\n' "$tmp" "$tmp" | p4u "${P4_SUPER_USER:-p4admin}" passwd "$user" >/dev/null ||
    die "couldn't set a temporary password for $user"
  tickets="$(mktemp)"
  printf '%s\n%s\n%s\n' "$tmp" "$pw" "$pw" |
    P4PORT="ssl:localhost:${P4PORT##*:}" P4USER="$user" P4TICKETS="$tickets" P4TRUST="$P4_TRUST_FILE" p4 passwd >/dev/null ||
    rc=$?
  rm -f "$tickets"; unset pw tmp
  [[ $rc -eq 0 ]] || die "$user couldn't change its temporary password to the Key Vault value"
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

# ---- Temporary workspaces ------------------------------------------------------------------
# For scripts that submit on a user's behalf (seed-game.sh, the phase 14 fault scripts).
# Each workspace counts toward the free tier's 20, so they're always deleted afterwards:
#   temp_workspaces_begin            # once; sets a trap that deletes them on exit
#   new_workspace dev1 seed-dev1     # sets ROOT
#   submit_all dev1 seed-dev1 "$ROOT" "description"

temp_workspaces_begin() {
  TEMP_WORK="$(mktemp -d /p4/work.XXXXXX)"
  TEMP_CLIENTS=()
  trap temp_workspaces_end EXIT
}

temp_workspaces_end() {
  local c
  for c in "${TEMP_CLIENTS[@]}"; do p4u "${P4_SUPER_USER:-p4admin}" client -d -f "$c" >/dev/null 2>&1 || true; done
  rm -rf "${TEMP_WORK:?}"
}

# A workspace on a stream (default //game/main), rooted in TEMP_WORK, storing text with Unix
# line endings so the depot holds the same bytes whoever submits. Sets ROOT. (Not echoed:
# inside a $(...) subshell TEMP_CLIENTS would be lost and the workspace left behind.)
new_workspace() {
  local user="$1" name="$2" stream="${3:-//game/main}"
  ROOT="$TEMP_WORK/$name"
  mkdir -p "$ROOT"
  p4u "$user" client -o -S "$stream" "$name" |
    sed -e "s#^Root:.*#Root:\t$ROOT#" -e "s#^LineEnd:.*#LineEnd:\tunix#" |
    p4u "$user" client -i >/dev/null
  TEMP_CLIENTS+=("$name")
}

# Runs p4 as a user in one of those workspaces, from its root.
p4w() {
  local user="$1" client="$2"; shift 2
  (cd "$TEMP_WORK/$client" && P4CLIENT="$client" p4u "$user" "$@")
}

submit_all() {
  local user="$1" client="$2" root="$3" description="$4"
  (cd "$root" && P4CLIENT="$client" p4u "$user" reconcile -a //"$client"/... >/dev/null)
  (cd "$root" && P4CLIENT="$client" p4u "$user" submit -d "$description") >&2 ||
    die "submit by $user failed (the check-submit trigger prints why above)"
}
