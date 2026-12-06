#!/usr/bin/env bash
# Boots the lab's Jenkins on this Linux machine (or WSL) with the real configuration and
# test secrets, checks it, and stops it. Nothing is installed system-wide and nothing
# touches Azure: downloads go to a cache folder, Jenkins runs from a temp folder on a
# localhost-only port.
#
#   tests/jenkins/run-casc-check.sh            (needs Java 21, curl, jq, ssh-keygen)
#
# Checks: the pinned war and plugin manager match their published SHA-256; plugins.txt has
# no security warnings; JCasC applies with strict secret resolution and no SEVERE log lines;
# the admin can log in and anonymous users can't read anything; the job, both credentials
# and both agent nodes exist (windows-agent.yaml merged in); the controller runs no builds; game/Jenkinsfile passes the
# declarative validator. Exit 1 on the first failed check; the Jenkins folder is kept then.
set -Eeuo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${CACHE:-$HOME/.cache/p4lab-jenkins}"
PORT="${PORT:-18080}"
URL="http://127.0.0.1:$PORT"
HOME_DIR="$(mktemp -d /tmp/p4lab-jenkins.XXXXXX)"
PASS=0
log() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
ok() { PASS=$((PASS + 1)); log "PASS $*"; }
fail() { log "FAIL $*"; log "Jenkins home kept for debugging: $HOME_DIR (log: $HOME_DIR/jenkins.log)"; exit 1; }

# shellcheck source=../../config/jenkins/jenkins.env
set -a; . "$REPO/config/jenkins/jenkins.env"; set +a
java -version 2>&1 | grep -q '"21\.' || fail "Java 21 is required (java -version)"

# ---- Downloads, verified ----------------------------------------------------------------------
mkdir -p "$CACHE"
WAR="$CACHE/jenkins-$JENKINS_PACKAGE_VERSION.war"
if [[ ! -s "$WAR" ]]; then
  curl -fsSL -o "$WAR" "https://get.jenkins.io/war-stable/$JENKINS_PACKAGE_VERSION/jenkins.war"
fi
want="$(curl -fsSL "https://get.jenkins.io/war-stable/$JENKINS_PACKAGE_VERSION/jenkins.war.sha256" | cut -c1-64)"
[[ "$(sha256sum "$WAR" | cut -c1-64)" == "$want" ]] && ok "jenkins.war $JENKINS_PACKAGE_VERSION matches its published SHA-256" || fail "jenkins.war checksum"
PM="$CACHE/jenkins-plugin-manager-$PLUGIN_MANAGER_VERSION.jar"
[[ -s "$PM" ]] || curl -fsSL -o "$PM" "https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/$PLUGIN_MANAGER_VERSION/jenkins-plugin-manager-$PLUGIN_MANAGER_VERSION.jar"
[[ "$(sha256sum "$PM" | cut -c1-64)" == "$PLUGIN_MANAGER_SHA256" ]] && ok "plugin manager $PLUGIN_MANAGER_VERSION matches the pinned SHA-256" || fail "plugin manager checksum"

PLUGINS="$CACHE/plugins-$(sha256sum "$REPO/config/jenkins/plugins.txt" | cut -c1-12)"
if [[ ! -d "$PLUGINS" ]]; then
  mkdir -p "$PLUGINS.tmp"
  java -jar "$PM" --war "$WAR" --plugin-file "$REPO/config/jenkins/plugins.txt" --latest false \
    --plugin-download-directory "$PLUGINS.tmp" >/dev/null 2>&1 || fail "plugin download"
  mv "$PLUGINS.tmp" "$PLUGINS"
fi
warnings="$(java -jar "$PM" --war "$WAR" --plugin-file "$REPO/config/jenkins/plugins.txt" --latest false --no-download --view-security-warnings 2>&1 | grep -c 'SECURITY-' || true)"
[[ "$warnings" == 0 ]] && ok "plugins.txt: $(ls "$PLUGINS" | wc -l) plugins, no security warnings" || fail "plugins.txt has $warnings security warnings"

# ---- A Jenkins home like install-jenkins.sh builds, with throwaway secrets --------------------
mkdir -p "$HOME_DIR/plugins" "$HOME_DIR/casc/jobs" "$HOME_DIR/secrets"
cp "$PLUGINS"/* "$HOME_DIR/plugins/"
cp "$REPO/config/jenkins/casc/jenkins.yaml" "$REPO/config/jenkins/casc/windows-agent.yaml" "$HOME_DIR/casc/"
cp "$REPO/config/jenkins/jobs/"*.groovy "$HOME_DIR/casc/jobs/"
ADMIN_PW="$(head -c 18 /dev/urandom | base64)"
printf '%s' "$ADMIN_PW" > "$HOME_DIR/secrets/jenkins-admin-password"
head -c 18 /dev/urandom | base64 | tr -d '\n' > "$HOME_DIR/secrets/p4-svc-jenkins-password"
head -c 18 /dev/urandom | base64 | tr -d '\n' > "$HOME_DIR/secrets/p4-trigger-unusable-password"
ssh-keygen -q -t ed25519 -N '' -C test -f "$HOME_DIR/agent-key"
cp "$HOME_DIR/agent-key" "$HOME_DIR/secrets/jenkins-agent-ssh-key"
chmod 600 "$HOME_DIR/secrets/"*

export JENKINS_HOME="$HOME_DIR" SECRETS="$HOME_DIR/secrets" CASC_JENKINS_CONFIG="$HOME_DIR/casc"
export CASC_STRICT_SECRET_RESOLUTION=true JENKINS_URL="$URL/"
export P4_TRUST_FINGERPRINT="${P4_TRUST_FINGERPRINT:-AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD}"
export STORAGE_ACCOUNT="${STORAGE_ACCOUNT:-}" LINUX_AGENT_HOST="${LINUX_AGENT_HOST:-127.0.0.1}" LINUX_AGENT_PORT="${LINUX_AGENT_PORT:-2222}"
export WINDOWS_AGENT_HOST="${WINDOWS_AGENT_HOST:-127.0.0.2}"   # loads windows-agent.yaml too, as with deploy_windows_agent

java -Djenkins.install.runSetupWizard=false -jar "$WAR" --httpListenAddress=127.0.0.1 --httpPort="$PORT" \
  > "$HOME_DIR/jenkins.log" 2>&1 &
JPID=$!
trap 'kill $JPID 2>/dev/null || true' EXIT
for _ in $(seq 1 120); do
  curl -sf -o /dev/null "$URL/login" && break
  if grep -q 'BootFailure' "$HOME_DIR/jenkins.log"; then
    grep -E 'SEVERE|Exception:' "$HOME_DIR/jenkins.log" | head -8
    fail "Jenkins failed to boot (configuration error above)"
  fi
  sleep 2
done
curl -sf -o /dev/null "$URL/login" || fail "Jenkins didn't start (see the log)"
ok "Jenkins $JENKINS_PACKAGE_VERSION started with JCasC"

# ---- Checks -----------------------------------------------------------------------------------
if grep -E 'SEVERE|ConfiguratorException|UnknownConfiguratorException' "$HOME_DIR/jenkins.log" | grep -v 'no JDK' >/dev/null; then
  grep -E 'SEVERE|Configurator' "$HOME_DIR/jenkins.log" | head -20
  fail "SEVERE or JCasC errors in the log"
fi
ok "no SEVERE or JCasC errors in the log"

api() { printf 'user = "admin:%s"\n' "$ADMIN_PW" | curl -sf -K - "$@"; }
[[ "$(api "$URL/whoAmI/api/json" | jq -r .name)" == admin ]] && ok "admin logs in with the password from the secrets folder" || fail "admin login"
code="$(curl -s -o /dev/null -w '%{http_code}' "$URL/api/json")"
[[ "$code" == 403 ]] && ok "anonymous users get 403" || fail "anonymous access returned $code, expected 403"
[[ "$(api "$URL/computer/api/json" | jq -r '.computer[] | select(.displayName=="Built-In Node") | .numExecutors')" == 0 ]] && ok "controller runs no builds (0 executors)" || fail "built-in node has executors"
api "$URL/computer/agent-linux-01/api/json" >/dev/null && ok "agent node agent-linux-01 exists" || fail "agent node missing"
api "$URL/computer/agent-windows-01/api/json" >/dev/null && ok "windows-agent.yaml merges in: agent-windows-01 exists" || fail "Windows agent node missing (JCasC merge)"
api "$URL/job/lantern-keeper/api/json" >/dev/null && ok "job lantern-keeper was generated by Job DSL" || fail "job missing"
creds="$(api -g "$URL/credentials/store/system/domain/_/api/json?tree=credentials[id]" | jq -r '.credentials[].id' | sort | paste -sd, -)"
[[ "$creds" == "jenkins-agent-ssh,p4-svc-jenkins" ]] && ok "credentials: $creds" || fail "credentials are '$creds'"

crumb="$(api -c "$HOME_DIR/cookies" "$URL/crumbIssuer/api/json" | jq -r '.crumbRequestField + ":" + .crumb')"
result="$(api -b "$HOME_DIR/cookies" -H "$crumb" --data-urlencode "jenkinsfile@$REPO/game/Jenkinsfile" "$URL/pipeline-model-converter/validate")"
[[ "$result" == *"successfully validated"* ]] && ok "game/Jenkinsfile passes the declarative validator" || fail "Jenkinsfile: $result"

log "All $PASS checks passed."
rm -rf "$HOME_DIR"
