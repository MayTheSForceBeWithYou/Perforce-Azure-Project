#!/usr/bin/env bash
# VM-side actions for the phase 14 failure exercises and the phase 15 probes. The fNN-*/inject.ps1 and repair.ps1
# scripts copy this file to a VM and run one action as root:
#
#   sudo bash faults.sh <action> [argument]
#
# P4 server actions (use config/p4/lib.sh, installed in /opt/p4lab on the P4 VM):
#   protect-break          drop the build group's read access from the protections table
#   protect-restore        apply config/p4/specs/protect.txt again (the source of truth)
#   submit-compile-error   dev1 submits a syntax error to //game/main
#   submit-test-failure    dev1 submits a rule change that breaks a unit test
#   undo-last-fault        dev1 undoes the change the last submit-* action made (p4 undo)
# Jenkins controller action:
#   jenkins-build [changelist]              start the lantern-keeper job (empty = latest)
# Agent actions (use the agent VM's managed identity):
#   blob-delete-latest <storage account>    delete the newest build-metadata blob
#   blob-undelete <storage account>          restore it from blob soft delete
# Least-privilege probes for phase 15 (any VM, with that VM's managed identity). Each prints
# one line, "PROBE <HTTP status>", and nothing else from the response:
#   probe-secret <vault>/<secret>           try to read a Key Vault secret (the value is discarded)
#   probe-blob-write <account>/<container>  try to write security-probe/<host>.txt; deleted
#                                            again if the write succeeded
#
# Every action prints what it did. Nothing here is secret: passwords come from Key Vault.
set -Eeuo pipefail
STATE=/var/tmp/p4lab-faults
mkdir -p "$STATE"

p4_actions() {
  # shellcheck source=../../config/p4/lib.sh
  . /opt/p4lab/config/p4/lib.sh
  require_root
  load_env
  ensure_login "$P4_SUPER_USER"
}

# Opens one file for edit as dev1 in a temporary workspace; sets FILE to its local path.
dev1_edit() {
  local depot_path="$1"
  p4_login dev1 "$(secret_for_user dev1)"
  temp_workspaces_begin
  new_workspace dev1 fault-dev1
  p4w dev1 fault-dev1 sync -q "$depot_path"
  p4w dev1 fault-dev1 edit "$depot_path" >/dev/null
  FILE="$ROOT/${depot_path#//game/main/}"
}

# The submitted change number. p4 prints "Change N submitted." or, when the server renumbers
# it, "Change N renamed change M and submitted."
submitted_change() {
  sed -n -e 's/^Change [0-9]* renamed change \([0-9]*\) and submitted\./\1/p' -e 's/^Change \([0-9]*\) submitted\./\1/p' | tail -n1
}

dev1_submit() {
  local description="$1" out change
  out="$(p4w dev1 fault-dev1 submit -d "$description" 2>&1)" || { echo "$out" >&2; die "submit failed"; }
  change="$(submitted_change <<< "$out")"
  echo "$change" > "$STATE/last-change"
  log "dev1 submitted change $change: $description"
}

case "${1:-}" in
  protect-break)
    p4_actions
    p4u "$P4_SUPER_USER" protect -o > "$STATE/protect.before"
    grep -v 'group build ' "$STATE/protect.before" | p4u "$P4_SUPER_USER" protect -i >/dev/null
    log "Removed the 'build' group's lines from the protections table (copy of the old table: $STATE/protect.before)"
    ;;
  protect-restore)
    p4_actions
    p4u "$P4_SUPER_USER" protect -i < /opt/p4lab/config/p4/specs/protect.txt >/dev/null
    log "Protections table set from config/p4/specs/protect.txt"
    ;;
  submit-compile-error)
    p4_actions
    dev1_edit //game/main/src/lantern/game.py
    printf '\n\ndef faster_moves(moves:\n    return moves\n' >> "$FILE"
    dev1_submit "Speed up keeper movement"
    ;;
  submit-test-failure)
    p4_actions
    dev1_edit //game/main/src/lantern/game.py
    grep -q 'score += scoring\["lantern"\]$' "$FILE" || die "game.py doesn't have the expected scoring line; was it already changed?"
    sed -i 's/score += scoring\["lantern"\]$/score += scoring["lantern"] \/\/ 2/' "$FILE"
    dev1_submit "Balance: lanterns are worth half as much"
    ;;
  undo-last-fault)
    p4_actions
    [[ -s "$STATE/last-change" ]] || die "no fault change recorded in $STATE/last-change"
    change="$(cat "$STATE/last-change")"
    p4_login dev1 "$(secret_for_user dev1)"
    temp_workspaces_begin
    new_workspace dev1 fault-dev1
    p4w dev1 fault-dev1 sync -q //game/main/...
    p4w dev1 fault-dev1 undo "//game/main/...@=$change" >/dev/null
    out="$(p4w dev1 fault-dev1 submit -d "Undo change $change (it broke the build)" 2>&1)" || { echo "$out" >&2; die "submit of the undo failed"; }
    rm -f "$STATE/last-change"
    log "Undid change $change with change $(submitted_change <<< "$out")"
    ;;
  jenkins-build)
    # Starts the lantern-keeper job (on the Jenkins VM). Argument: a changelist, or empty
    # for the latest. Uses the admin password Jenkins itself read from Key Vault.
    # shellcheck source=../../config/jenkins/lib.sh
    . /opt/p4lab/config/jenkins/lib.sh
    require_root
    load_env
    jar="$(mktemp)"; trap 'rm -f "$jar"' EXIT
    crumb="$(jenkins_api -c "$jar" http://localhost:8080/crumbIssuer/api/json | jq -r '.crumbRequestField + ":" + .crumb')"
    before="$(jenkins_api http://localhost:8080/job/lantern-keeper/api/json | jq -r '.lastBuild.number // 0')"
    jenkins_api -b "$jar" -H "$crumb" -X POST --data-urlencode "CHANGELIST=${2:-}" --data-urlencode AGENT_LABEL=linux \
      http://localhost:8080/job/lantern-keeper/buildWithParameters -o /dev/null
    log "Started lantern-keeper build #$((before + 1)) with CHANGELIST='${2:-}' (it may wait in the queue a few seconds)"
    ;;
  blob-delete-latest|blob-undelete)
    account="${2:?storage account name required}"
    token="$(curl -sf --max-time 10 -H Metadata:true \
      'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/' | jq -er .access_token)"
    api=(-sf -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03")
    base="https://$account.blob.core.windows.net/build-metadata"
    if [[ "$1" == blob-delete-latest ]]; then
      name="$(curl "${api[@]}" "$base?restype=container&comp=list&prefix=lantern-keeper/" |
        grep -o '<Name>[^<]*</Name>' | sed 's/<[^>]*>//g' | sort -V | tail -n1)"
      [[ -n "$name" ]] || { echo "No build metadata yet: run a build first." >&2; exit 1; }
      curl "${api[@]}" -X DELETE "$base/$name" -o /dev/null
      echo "$name" > "$STATE/deleted-blob"
      echo "Deleted build-metadata/$name"
    else
      [[ -s "$STATE/deleted-blob" ]] || { echo "No deleted blob recorded in $STATE/deleted-blob" >&2; exit 1; }
      name="$(cat "$STATE/deleted-blob")"
      curl "${api[@]}" -X PUT "$base/$name?comp=undelete" -H 'Content-Length: 0' -o /dev/null
      rm -f "$STATE/deleted-blob"
      echo "Restored build-metadata/$name from soft delete"
    fi
    ;;
  probe-secret)
    # Never print the response: on success it holds the secret's value.
    target="${2:?<vault>/<secret> required}"
    token="$(curl -sf --max-time 10 -H Metadata:true       'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net' | jq -er .access_token)"
    code="$(curl -s --max-time 15 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $token"       "https://${target%%/*}.vault.azure.net/secrets/${target#*/}?api-version=7.4")"
    echo "PROBE $code"
    ;;
  probe-blob-write)
    target="${2:?<account>/<container> required}"
    token="$(curl -sf --max-time 10 -H Metadata:true       'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/' | jq -er .access_token)"
    api=(-s --max-time 15 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $token" -H "x-ms-version: 2023-11-03")
    url="https://${target%%/*}.blob.core.windows.net/${target#*/}/security-probe/$(hostname).txt"
    code="$(curl "${api[@]}" -X PUT -H 'x-ms-blob-type: BlockBlob' -H 'Content-Type: text/plain' --data-binary 'phase 15 probe' "$url")"
    if [[ "$code" == 201 ]]; then curl "${api[@]}" -X DELETE "$url" > /dev/null; fi
    echo "PROBE $code"
    ;;
  *)
    sed -n '2,24p' "$0"; exit 2 ;;
esac
