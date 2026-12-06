#!/usr/bin/env bash
# End-to-end test of the P4 + Jenkins part of the lab on ONE disposable Linux machine
# (a WSL distro or a throwaway VM), with no Azure: the real scripts from config/ run in the
# same order as on the VMs, with throwaway secrets instead of Key Vault.
#
#   sudo tests/integration/run-local-pipeline.sh          # run, check, clean up
#   sudo tests/integration/run-local-pipeline.sh --keep   # leave everything running to explore
#   sudo tests/integration/run-local-pipeline.sh --p4-exercises   # P4 only: the phase 6-8 exercises
#   sudo tests/integration/run-local-pipeline.sh --backup-restore # P4 only: backup, new server, restore
#
# What it does
#   1. P4 Server 2026.2 binaries from ftp.perforce.com, checked against SHA256SUMS AND the GPG
#      signature from the key pinned in config/p4/p4lab.env; p4d on ssl:1666 as 'perforce'
#   2. config/p4/seed-p4.sh and seed-game.sh, exactly as on the P4 VM
#   3. An SSH build agent on 127.0.0.1:2222, prepared by config/jenkins/setup-agent-linux.sh
#   4. Jenkins with config/jenkins (JCasC, Job DSL, plugins.txt), as in run-casc-check.sh
#   5. Builds:
#        pinned to the code import (no assets yet) -> must FAIL in the assets step
#        pinned to the assets import             -> must SUCCEED; inputs_sha256 must equal a
#                                                    local build of game/ from this checkout
#        a new submit                             -> the change-commit trigger must start a
#                                                    build by itself, which must build it
#
# It CHANGES THE MACHINE while it runs: users 'perforce' and 'jenkins', /p4, /etc/perforce,
# /opt/p4lab, /usr/local/bin/p4 and p4d, the openssh-server package. Cleanup removes all of
# that except the package. Don't run it on a machine you care about. Needs root, Java 21,
# python3, curl, jq, gpg.
set -Eeuo pipefail

KEEP=false; P4_EXERCISES=false; BACKUP_RESTORE=false
for arg in "$@"; do
  case "$arg" in --keep) KEEP=true ;; --p4-exercises) P4_EXERCISES=true ;; --backup-restore) BACKUP_RESTORE=true ;; esac
done
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${CACHE:-/var/cache/p4lab-test}"
WORK="$(mktemp -d /tmp/p4lab-e2e.XXXXXX)"
JPORT=18080; SSHPORT=2222
JURL="http://127.0.0.1:$JPORT"
PASS=0; PIDS=()
log() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
ok() { PASS=$((PASS + 1)); log "PASS $*"; }
fail() { log "FAIL $*"; log "Kept for debugging: $WORK (jenkins.log, p4d log /p4/logs/log). Clean up with: $0 --cleanup-only"; KEEP=true; exit 1; }

cleanup() {
  local p
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
  systemctl stop p4d 2>/dev/null || true
  rm -f /etc/systemd/system/p4d.service; systemctl daemon-reload 2>/dev/null || true
  pkill -u perforce p4d 2>/dev/null || true
  sleep 1
  rm -rf /p4 /etc/perforce /opt/p4lab /usr/local/bin/p4 /usr/local/bin/p4d
  userdel -r jenkins 2>/dev/null || true
  userdel perforce 2>/dev/null || true
  rm -rf /tmp/p4lab-e2e.?????? /var/lib/p4lab-e2e-secrets 2>/dev/null || true   # this run and any earlier run kept with --keep or by a failure
}
if [[ "${1:-}" == --cleanup-only ]]; then cleanup; log "Cleaned up."; exit 0; fi
on_exit() { if $KEEP; then log "Left running (--keep). Jenkins: $JURL (admin password: /var/lib/p4lab-e2e-secrets/jenkins-admin-password)"; else cleanup; fi; }
trap on_exit EXIT

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
for c in java python3 curl jq gpg ssh-keygen; do command -v "$c" >/dev/null || fail "$c is missing"; done
[[ ! -e /p4 && ! -e /etc/perforce ]] || fail "/p4 or /etc/perforce already exists: not a disposable machine, or a previous run is still there ($0 --cleanup-only)"

set -a; . "$REPO/config/jenkins/jenkins.env"; . "$REPO/config/p4/p4lab.env"; set +a

# ---- 1. P4 binaries, verified ------------------------------------------------------------------
B=https://ftp.perforce.com/perforce/r26.2/bin.linux26x86_64
mkdir -p "$CACHE"
[[ -s "$CACHE/perforce.pubkey" ]] || curl -fsSL -o "$CACHE/perforce.pubkey" https://package.perforce.com/perforce.pubkey
fpr="$(gpg --show-keys --with-colons "$CACHE/perforce.pubkey" | awk -F: '$1=="fpr"{print $10; exit}')"
[[ "$fpr" == "$P4_REPO_KEY_FINGERPRINT" ]] || fail "Perforce key fingerprint $fpr != $P4_REPO_KEY_FINGERPRINT"
export GNUPGHOME="$WORK/gnupg"; mkdir -m 700 "$GNUPGHOME"; gpg -q --import "$CACHE/perforce.pubkey" 2>/dev/null
curl -fsSL -o "$CACHE/SHA256SUMS" "$B/SHA256SUMS"
for f in p4 p4d; do
  [[ -s "$CACHE/$f" ]] || curl -fsSL -o "$CACHE/$f" "$B/$f"
  curl -fsSL -o "$CACHE/$f.asc" "$B/$f.asc"
  want="$(awk -v f="*$f" '$2==f{print $1}' "$CACHE/SHA256SUMS")"
  [[ "$(sha256sum "$CACHE/$f" | cut -c1-64)" == "$want" ]] || fail "$f SHA-256 mismatch"
  gpg -q --verify "$CACHE/$f.asc" "$CACHE/$f" 2>/dev/null || fail "$f GPG signature doesn't verify"
  install -m 755 "$CACHE/$f" "/usr/local/bin/$f"
done
ok "p4 and p4d $(env -u P4ROOT p4d -V | awk '/^Rev\./{print $2}') match SHA256SUMS and Perforce's signature"

# ---- 2. P4 Server, laid out like install-p4d.sh does ---------------------------------------------
useradd --system --home-dir /p4 --shell /usr/sbin/nologin perforce
for d in "$P4ROOT" "$(dirname "$P4JOURNAL")" "$(dirname "$P4LOG")" "$P4_CHECKPOINT_DIR" "$P4_TRIGGER_DIR"; do
  install -d -o perforce -g perforce -m 750 "$d"
done
install -d -o perforce -g perforce -m 700 "$P4SSLDIR"
runuser -u perforce -- env P4SSLDIR="$P4SSLDIR" p4d -Gc >/dev/null
P4_TRUST_FINGERPRINT="$(runuser -u perforce -- env P4SSLDIR="$P4SSLDIR" p4d -Gf | sed -n 's/^Fingerprint: //p')"
[[ "$P4_TRUST_FINGERPRINT" =~ ^([0-9A-F]{2}:){19,}[0-9A-F]{2}$ ]] || fail "couldn't read the TLS fingerprint"
# Throwaway secrets, named like the Key Vault secrets. Outside /tmp: the p4d unit has
# PrivateTmp, and its triggers read the Jenkins token from here (as perforce).
SECRETS_DIR=/var/lib/p4lab-e2e-secrets
rm -rf "$SECRETS_DIR"; install -d -m 750 -g perforce "$SECRETS_DIR"
for s in p4-admin-password p4-svc-jenkins-password p4-op-backup-password p4-dev1-password p4-artist1-password jenkins-admin-password; do
  printf 'T%s9x' "$(head -c 18 /dev/urandom | base64 | tr -d '/+=\n')" > "$SECRETS_DIR/$s"
done
ssh-keygen -q -t ed25519 -N '' -C test-agent -f "$SECRETS_DIR/jenkins-agent-ssh-key"
mv "$SECRETS_DIR/jenkins-agent-ssh-key.pub" "$SECRETS_DIR/jenkins-agent-ssh-pubkey"
printf '%s' "$(head -c 24 /dev/urandom | base64)" > "$SECRETS_DIR/p4-trigger-unusable-password"
chgrp perforce "$SECRETS_DIR"/*; chmod 640 "$SECRETS_DIR"/*
export P4LAB_TEST_SECRETS_DIR="$SECRETS_DIR"

# config/ where the VM keeps it, plus this deployment's values (as Invoke-Configure.ps1 writes).
install -d /opt/p4lab; cp -r "$REPO/config" /opt/p4lab/config
find /opt/p4lab/config -name '*.sh' -exec chmod 755 {} +
cat >> /opt/p4lab/config/p4/p4lab.env <<EOF

# Added by run-local-pipeline.sh
KEY_VAULT_NAME=test-not-used
STORAGE_ACCOUNT=test-not-used
JENKINS_TRIGGER_URL=$JURL/p4/change
P4PORT_PUBLISHED=127.0.0.1:${P4PORT##*:}
P4LAB_TEST_SECRETS_DIR=$SECRETS_DIR
EOF
install -d -m 755 /etc/perforce; install -m 644 /opt/p4lab/config/p4/p4lab.env /etc/perforce/p4lab.env

# p4d under systemd with the lab's own unit, as install-p4d.sh installs it (triggers get the
# unit's environment, including the test secrets folder above).
sed "s|@P4D@|/usr/local/bin/p4d|" /opt/p4lab/config/p4/p4d.service > /etc/systemd/system/p4d.service
systemctl daemon-reload
systemctl start p4d || { journalctl -u p4d -n 20 --no-pager; fail "p4d.service didn't start"; }
for _ in $(seq 1 30); do (exec 3<>/dev/tcp/127.0.0.1/"${P4PORT##*:}") 2>/dev/null && break; sleep 1; done
ok "p4d.service (config/p4/p4d.service) started p4d on $P4PORT (TLS fingerprint ${P4_TRUST_FINGERPRINT:0:17}...)"

/opt/p4lab/config/p4/seed-p4.sh > "$WORK/seed-p4.log" 2>&1 || { tail -20 "$WORK/seed-p4.log"; fail "seed-p4.sh"; }
ok "seed-p4.sh: users, groups, protections, configurables, depot, streams, typemap, triggers"
grep -q 'TEST MODE' "$WORK/seed-p4.log" || fail "seed-p4.sh didn't use the test secrets"

SU() { P4PORT="ssl:localhost:${P4PORT##*:}" P4USER=p4admin P4TICKETS=/p4/.p4tickets P4TRUST=/p4/.p4trust p4 "$@"; }
SU configure show security | grep -q '^security=4' && ok "security=4 is set" || fail "security level: $(SU configure show security)"
[[ "$(SU -ztag -F %Type% user -o op-backup)" == operator ]] && ok "op-backup is an operator user" || fail "op-backup type"
SU streams //game/... | grep -q '//game/dev' && ok "streams //game/main and //game/dev exist" || fail "streams"

/opt/p4lab/config/p4/seed-game.sh "$REPO/game" > "$WORK/seed-game.log" 2>&1 || { tail -20 "$WORK/seed-game.log"; fail "seed-game.sh"; }
[[ "$(SU changes //game/main/... | wc -l)" == 2 ]] && ok "seed-game.sh submitted 2 changelists (code as dev1, assets as artist1)" || fail "expected 2 changelists"
# Real numbers, never assumed: the server numbers a changelist when it is submitted, so they skip.
CL_CODE="$(SU changes -u dev1 -m1 //game/main/... | awk '{print $2}')"; CL_ASSETS="$(SU changes -u artist1 -m1 //game/main/... | awk '{print $2}')"
SU fstat -T headType //game/main/assets/levels/tower.level | grep -q 'headType binary+l' && ok "levels are stored as binary+l (exclusive lock)" || fail "typemap not applied to .level: $(SU fstat -T headType //game/main/assets/levels/tower.level)"
[[ "$(SU clients | wc -l)" == 0 ]] && ok "seed workspaces were cleaned up (0 workspaces in use)" || fail "seed workspaces left behind"

# The submit trigger rejects a case-only collision.
CASE_ROOT="$WORK/case"; mkdir -p "$CASE_ROOT/Assets"
DEV() { P4PORT="ssl:localhost:${P4PORT##*:}" P4USER=dev1 P4TICKETS="$WORK/dev1.tickets" P4TRUST=/p4/.p4trust P4CLIENT=e2e-dev1 p4 "$@"; }
cat "$SECRETS_DIR/p4-dev1-password" | DEV login >/dev/null
DEV client -o -S //game/main e2e-dev1 | sed "s#^Root:.*#Root:\t$CASE_ROOT#" | DEV client -i >/dev/null
echo x > "$CASE_ROOT/Assets/x.txt"
(cd "$CASE_ROOT" && DEV add Assets/x.txt >/dev/null && ! DEV submit -d "case test" > "$WORK/case.log" 2>&1) && grep -q "differs only by case" "$WORK/case.log" &&
  ok "check-submit rejects //game/main/Assets/ next to existing assets/" || { cat "$WORK/case.log"; fail "case trigger"; }
(cd "$CASE_ROOT" && DEV revert -k //... >/dev/null 2>&1; DEV change -d "$(DEV changes -s pending -m1 -c e2e-dev1 | awk '{print $2}')" >/dev/null 2>&1 || true)
rm -rf "$CASE_ROOT/Assets"

# --p4-exercises: the phase 6-8 Perforce exercises instead of the Jenkins part.
if $BACKUP_RESTORE; then
  # shellcheck source=p4-backup-restore.sh
  . "$(dirname "$0")/p4-backup-restore.sh"
  log "All $PASS checks passed."
  exit 0
fi
if $P4_EXERCISES; then
  # shellcheck source=p4-exercises.sh
  . "$(dirname "$0")/p4-exercises.sh"
  log "All $PASS checks passed."
  exit 0
fi

# ---- 3. SSH agent on 127.0.0.1:2222 ------------------------------------------------------------
command -v sshd >/dev/null || { DEBIAN_FRONTEND=noninteractive apt-get install -y -qq openssh-server >/dev/null 2>&1 || fail "can't install openssh-server"; }
AGENT_ALLOWED_FROM=127.0.0.1 /opt/p4lab/config/jenkins/setup-agent-linux.sh < "$SECRETS_DIR/jenkins-agent-ssh-pubkey" > "$WORK/agent.log" 2>&1 || fail "setup-agent-linux.sh"
ssh-keygen -q -t ed25519 -N '' -f "$WORK/ssh_host_ed25519_key"
cat > "$WORK/sshd_config" <<EOF
Port $SSHPORT
ListenAddress 127.0.0.1
HostKey $WORK/ssh_host_ed25519_key
PidFile $WORK/sshd.pid
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
EOF
mkdir -p /run/sshd; /usr/sbin/sshd -f "$WORK/sshd_config" || fail "sshd didn't start"
ok "SSH agent account ready (setup-agent-linux.sh), sshd on 127.0.0.1:$SSHPORT"

# ---- 4. Jenkins ----------------------------------------------------------------------------------
JH="$WORK/jenkins"; mkdir -p "$JH/plugins" "$JH/casc/jobs" "$WORK/home/.ssh"
PLUGINS="$(ls -d /opt/jenkins-cache/plugins-* "$HOME"/.cache/p4lab-jenkins/plugins-* 2>/dev/null | head -n1 || true)"
WAR="$(ls /opt/jenkins-cache/jenkins-"$JENKINS_PACKAGE_VERSION".war "$HOME"/.cache/p4lab-jenkins/jenkins-"$JENKINS_PACKAGE_VERSION".war 2>/dev/null | head -n1 || true)"
[[ -n "$PLUGINS" && -n "$WAR" ]] || fail "run tests/jenkins/run-casc-check.sh first (it downloads and verifies Jenkins and the plugins)"
cp "$PLUGINS"/* "$JH/plugins/"; cp /opt/p4lab/config/jenkins/casc/jenkins.yaml "$JH/casc/"; cp /opt/p4lab/config/jenkins/jobs/*.groovy "$JH/casc/jobs/"
ssh-keyscan -p "$SSHPORT" -t ed25519 127.0.0.1 > "$WORK/home/.ssh/known_hosts" 2>/dev/null
export JENKINS_HOME="$JH" SECRETS="$SECRETS_DIR" CASC_JENKINS_CONFIG="$JH/casc" CASC_STRICT_SECRET_RESOLUTION=true
export JENKINS_URL="$JURL/" P4_HOSTPORT="127.0.0.1:${P4PORT##*:}" P4_TRUST_FINGERPRINT STORAGE_ACCOUNT=""
export LINUX_AGENT_HOST=127.0.0.1 LINUX_AGENT_PORT=$SSHPORT
java -Duser.home="$WORK/home" -Djenkins.install.runSetupWizard=false -Djenkins.security.ApiTokenProperty.adminCanGenerateNewTokens=true \
  -jar "$WAR" --httpListenAddress=127.0.0.1 --httpPort=$JPORT > "$WORK/jenkins.log" 2>&1 &
PIDS+=($!)
for _ in $(seq 1 120); do curl -sf -o /dev/null "$JURL/login" && break; grep -q BootFailure "$WORK/jenkins.log" && fail "Jenkins boot failure"; sleep 2; done
ADMIN_PW="$(cat "$SECRETS_DIR/jenkins-admin-password")"
api() { printf 'user = "admin:%s"\n' "$ADMIN_PW" | curl -sf -K - "$@"; }
for _ in $(seq 1 60); do [[ "$(api "$JURL/computer/agent-linux-01/api/json" | jq -r .offline)" == false ]] && break; sleep 2; done
[[ "$(api "$JURL/computer/agent-linux-01/api/json" | jq -r .offline)" == false ]] && ok "Jenkins started agent-linux-01 over SSH (known_hosts verification)" || fail "agent didn't connect (see $JH/logs/slaves/agent-linux-01/slave.log)"

# Trigger token, the way new-trigger-token.sh makes it.
crumb="$(api -c "$WORK/cj" "$JURL/crumbIssuer/api/json" | jq -r '.crumbRequestField + ":" + .crumb')"
api -b "$WORK/cj" -H "$crumb" --data-urlencode newTokenName=e2e "$JURL/user/p4-trigger/descriptorByName/jenkins.security.ApiTokenProperty/generateNewToken" |
  jq -er .data.tokenValue | tr -d '\n' > "$SECRETS_DIR/jenkins-p4-trigger-token" || fail "couldn't create the trigger token"

# ---- 5. Builds -----------------------------------------------------------------------------------
build_and_wait() {  # $1 = CHANGELIST ('' = latest); prints the build number when it's done
  local before n
  before="$(api "$JURL/job/lantern-keeper/api/json" | jq -r '.lastBuild.number // 0')"
  crumb="$(api -c "$WORK/cj" "$JURL/crumbIssuer/api/json" | jq -r '.crumbRequestField + ":" + .crumb')"
  api -b "$WORK/cj" -H "$crumb" -X POST --data-urlencode "CHANGELIST=$1" --data-urlencode AGENT_LABEL=linux "$JURL/job/lantern-keeper/buildWithParameters" >/dev/null
  wait_for_build "$before"
}
wait_for_build() {  # waits for a build newer than $1 to finish; prints its number
  local n
  for _ in $(seq 1 150); do
    n="$(api "$JURL/job/lantern-keeper/api/json" | jq -r '.lastBuild.number // 0')"
    if (( n > $1 )) && [[ "$(api "$JURL/job/lantern-keeper/$n/api/json" | jq -r .building)" == false ]]; then echo "$n"; return 0; fi
    sleep 2
  done
  return 1
}
result() { api "$JURL/job/lantern-keeper/$1/api/json" | jq -r .result; }
info() { api "$JURL/job/lantern-keeper/$1/artifact/out/build-info.json"; }
console() { api "$JURL/job/lantern-keeper/$1/consoleText" | tail -40; }

n="$(build_and_wait "$CL_CODE")" || fail "build pinned to cl$CL_CODE never finished"
[[ "$(result "$n")" == FAILURE && "$(info "$n" | jq -r '.changelist + " " + .failed_step')" == "$CL_CODE assets" ]] &&
  ok "build #$n pinned to changelist $CL_CODE (code only) fails in the assets step" || { console "$n"; fail "pinned cl$CL_CODE build: $(info "$n" 2>/dev/null)"; }

n="$(build_and_wait "$CL_ASSETS")" || fail "build pinned to cl$CL_ASSETS never finished"
[[ "$(result "$n")" == SUCCESS ]] || { console "$n"; fail "build pinned to cl$CL_ASSETS failed"; }
remote_inputs="$(info "$n" | jq -r .inputs_sha256)"
LOCAL="$WORK/local-game"; cp -r "$REPO/game" "$LOCAL"; rm -rf "$LOCAL/assets" "$LOCAL/out"
python3 "$LOCAL/tools/build.py" --root "$LOCAL" --out "$WORK/local-out" --generate-assets --changelist "$CL_ASSETS" --build-number 0 >/dev/null 2>&1 || fail "local build"
local_inputs="$(jq -r .inputs_sha256 "$WORK/local-out/build-info.json")"
[[ "$remote_inputs" == "$local_inputs" ]] &&
  ok "build #$n (cl$CL_ASSETS) succeeded; inputs_sha256 equals a local build of this checkout (${local_inputs:0:12}...): Perforce + LineEnd UNIX reproduce the bytes" ||
  fail "inputs_sha256 differs: Jenkins $remote_inputs, local $local_inputs"

# The endpoint the trigger calls must accept the trigger user's token (what notify-jenkins.sh sends).
code="$(printf 'user = "p4-trigger:%s"\n' "$(cat "$SECRETS_DIR/jenkins-p4-trigger-token")" |
  curl -s -o "$WORK/p4change.out" -w '%{http_code}' -K - --data "payload={\"change\":0,\"p4port\":\"$P4_HOSTPORT\"}" "$JURL/p4/change")"
[[ "$code" == 200 ]] && ok "POST /p4/change with the p4-trigger token is accepted" ||
  { head -c 600 "$WORK/p4change.out"; echo; fail "POST /p4/change returned HTTP $code"; }

# A new submit: the change-commit trigger must start a build on its own.
before="$(api "$JURL/job/lantern-keeper/api/json" | jq -r '.lastBuild.number // 0')"
DEV sync -q //game/main/docs/... >/dev/null
(cd "$CASE_ROOT" && DEV edit docs/design.md >/dev/null && printf '\nEdited by the end-to-end test.\n' >> docs/design.md && DEV submit -d "Docs: note from the end-to-end test" >/dev/null) || fail "dev1 submit"
newcl="$(SU changes -m1 -s submitted //game/main/... | awk '{print $2}')"
n="$(wait_for_build "$before")" || fail "the change-commit trigger didn't start a build (journalctl -t p4-notify-jenkins)"
[[ "$(result "$n")" == SUCCESS && "$(info "$n" | jq -r .changelist)" == "$newcl" ]] &&
  ok "submitting changelist $newcl started build #$n through the P4 trigger, and it built cl$newcl" || { console "$n"; fail "triggered build"; }
[[ "$(SU clients | wc -l)" -le 3 ]] && ok "workspaces in use: $(SU clients | wc -l) of 20" || fail "too many workspaces"

# ---- 6. Phase 14 failure exercises (the P4 and pipeline ones) ------------------------------------
# Each: inject with phases/p14-failure-injection/faults.sh, check the build fails the way the
# exercise README says, repair, check the next build succeeds. The console lines that show the
# failure are kept in /tmp/p4lab-e2e-evidence (the READMEs quote them).
FAULTS="$REPO/phases/p14-failure-injection/faults.sh"
EVIDENCE=/tmp/p4lab-e2e-evidence; rm -rf "$EVIDENCE"; mkdir -p "$EVIDENCE"
evidence() {  # $1 = build, $2 = file: keep the console lines a learner would search for
  { api "$JURL/job/lantern-keeper/$1/consoleText" | grep -iE 'error|exception|fail|denied|permission|protect|traceback|syntax|assert|no such|unknown|changelist' | grep -v '^\[Pipeline\]' | head -15; } > "$EVIDENCE/$2" || true
}
bash "$FAULTS" protect-break > /dev/null 2>&1 || fail "faults.sh protect-break"
# What P4 itself says to svc-jenkins now (Jenkins only reports "Invalid credentials").
{ P4PORT="ssl:localhost:${P4PORT##*:}" P4USER=svc-jenkins P4TICKETS="$WORK/svc.tickets" P4TRUST=/p4/.p4trust \
    p4 login < "$SECRETS_DIR/p4-svc-jenkins-password" 2>&1 || true; } > "$EVIDENCE/fault-f01-p4login.txt"
grep -i 'svc-jenkins' /p4/logs/log | tail -5 > "$EVIDENCE/fault-f01-p4log.txt" || true
n="$(build_and_wait "")" || fail "f01 build never finished"
evidence "$n" fault-f01.txt
[[ "$(result "$n")" == FAILURE ]] && ok "f01: with the build group's read access removed, build #$n fails in Sync" || fail "f01 build didn't fail"
bash "$FAULTS" protect-restore > /dev/null 2>&1 || fail "faults.sh protect-restore"
n="$(build_and_wait "")" || fail "f01 repair build never finished"
[[ "$(result "$n")" == SUCCESS ]] && ok "f01: protect-restore (protect.txt) repairs it: build #$n succeeds" || { console "$n"; fail "f01 repair"; }

n="$(build_and_wait 999999)" || fail "f02 build never finished"
evidence "$n" fault-f02.txt
[[ "$(result "$n")" == FAILURE ]] && ok "f02: a build pinned to changelist 999999 fails in Sync" || fail "f02 build didn't fail"

for f in compile:submit-compile-error test:submit-test-failure; do
  step="${f%%:*}"; action="${f#*:}"
  before="$(api "$JURL/job/lantern-keeper/api/json" | jq -r '.lastBuild.number // 0')"
  bash "$FAULTS" "$action" > "$WORK/fault-$step-inject.log" 2>&1 || { cat "$WORK/fault-$step-inject.log"; fail "faults.sh $action"; }
  n="$(wait_for_build "$before")" || fail "the $step fault's submit didn't start a build"
  evidence "$n" "fault-$step.txt"
  [[ "$(result "$n")" == FAILURE && "$(info "$n" | jq -r .failed_step)" == "$step" ]] &&
    ok "$action: the submit starts build #$n, which fails in the $step step" || { console "$n"; fail "$action build: $(info "$n" 2>/dev/null | jq -c '{result,failed_step}')"; }
  before="$n"
  bash "$FAULTS" undo-last-fault > "$WORK/fault-$step-repair.log" 2>&1 || { cat "$WORK/fault-$step-repair.log"; fail "faults.sh undo-last-fault"; }
  n="$(wait_for_build "$before")" || fail "the undo's submit didn't start a build"
  [[ "$(result "$n")" == SUCCESS ]] && ok "undo-last-fault (p4 undo) repairs it: build #$n succeeds" || { console "$n"; fail "undo build"; }
done
[[ "$(SU clients | wc -l)" -le 3 ]] && ok "fault exercises left no workspaces behind ($(SU clients | wc -l) in use)" || fail "fault workspaces left behind: $(SU clients)"

log "All $PASS checks passed."
