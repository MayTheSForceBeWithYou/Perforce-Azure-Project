#!/usr/bin/env bash
# Shared helpers for config/jenkins/*.sh. Source it:  . "$(dirname "$0")/lib.sh"
# shellcheck disable=SC2034  # read by common/azure.sh (load_env)
ENV_FILE="${P4LAB_ENV:-/etc/p4lab/jenkins.env}"
# shellcheck source=../common/azure.sh
. "$(dirname "${BASH_SOURCE[0]}")/../common/azure.sh"

# Secrets Jenkins needs, by Key Vault name. Each becomes the file $SECRETS/<name>.
# shellcheck disable=SC2034  # used by fetch-secrets.sh
JENKINS_SECRETS=(jenkins-admin-password p4-svc-jenkins-password jenkins-agent-ssh-key)

# Calls the local Jenkins as admin. The password goes to curl on stdin (-K -), never argv.
jenkins_api() {
  local pw
  pw="$(cat "$SECRETS/jenkins-admin-password")"
  printf 'user = "admin:%s"\n' "$pw" | curl -sf -K - "$@"
  unset pw
}

wait_for_jenkins() {
  local _
  for _ in $(seq 1 90); do
    curl -sf -o /dev/null http://localhost:8080/login && return 0
    sleep 2
  done
  die "Jenkins didn't answer on port 8080 within 3 minutes: journalctl -u jenkins -n 80"
}
