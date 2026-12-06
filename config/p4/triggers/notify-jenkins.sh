#!/usr/bin/env bash
# change-commit trigger: tells Jenkins that a changelist was submitted, so the build starts
# within seconds (no polling). The p4 plugin's endpoint is POST /p4/change with
# payload={"change":N,"p4port":"..."}; it starts every job whose Perforce credential uses that
# same p4port and whose view includes the change. The payload is sent as-is (--data), not
# URL-encoded: p4 plugin 1.18.2 parses it without decoding (an encoded one returns HTTP 500).
#
# The trigger table (specs/triggers.txt) runs it as:  notify-jenkins.sh %change%
# It runs on the P4 VM as the perforce account. The Jenkins API token comes from Key Vault
# (jenkins-p4-trigger-token) through the VM's managed identity and goes to curl on stdin.
#
# A change-commit trigger runs after the submit has succeeded, so this one never fails the
# submit: problems go to syslog (journalctl -t p4-notify-jenkins) and the build can always be
# started by hand.
. /opt/p4lab/config/p4/lib.sh

note() { logger -t p4-notify-jenkins -- "$*" 2>/dev/null || true; }

notify() {
  local change="$1" token
  [[ "$change" =~ ^[0-9]+$ ]] || { note "not a changelist number: '$change'"; return 0; }
  load_env
  if [[ -z "${JENKINS_TRIGGER_URL:-}" || -z "${P4PORT_PUBLISHED:-}" || -z "${KEY_VAULT_NAME:-}" ]]; then
    note "change $change: Jenkins isn't configured in $ENV_FILE yet; nothing sent"
    return 0
  fi
  token="$(kv_secret jenkins-p4-trigger-token)"
  if printf 'user = "p4-trigger:%s"\n' "$token" | curl -sf --max-time 10 -K - \
      --data "payload={\"change\":$change,\"p4port\":\"$P4PORT_PUBLISHED\"}" "$JENKINS_TRIGGER_URL" >/dev/null; then
    note "change $change: sent to $JENKINS_TRIGGER_URL"
  else
    note "change $change: Jenkins didn't accept the notification ($JENKINS_TRIGGER_URL)"
  fi
  unset token
}

( notify "${1:-}" ) 2>/dev/null || note "change ${1:-?}: notification failed (Key Vault or network); start the build by hand"
exit 0
