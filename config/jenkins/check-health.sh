#!/usr/bin/env bash
# Health of the Jenkins controller, for scripts/Test-LabHealth.ps1: Jenkins answers, and each
# agent is online. One line per check: "PASS|FAIL <what>". Exit 1 if anything failed.
#
#   sudo ./check-health.sh
. "$(dirname "$0")/lib.sh"

require_root
load_env
status=0
if curl -sf -o /dev/null http://localhost:8080/login; then echo "PASS Jenkins answers on 8080"
else echo "FAIL Jenkins doesn't answer on 8080 (journalctl -u jenkins -n 80)"; exit 1; fi

nodes="$(jenkins_api http://localhost:8080/computer/api/json | jq -r '.computer[] | select(.displayName != "Built-In Node") | "\(.displayName) \(.offline)"')"
while read -r name offline; do
  [[ -z "$name" ]] && continue
  if [[ "$offline" == false ]]; then echo "PASS agent $name online"
  else echo "FAIL agent $name offline (Jenkins: Manage Jenkins > Nodes > $name > Log)"; status=1; fi
done <<< "$nodes"
exit $status
