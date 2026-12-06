#!/usr/bin/env bash
# Installs and configures the Jenkins controller. Idempotent: run it again after any change
# to plugins.txt, casc/ or jobs/ and it brings the controller in line.
#
#   sudo P4LAB_ENV=./jenkins.env ./install-jenkins.sh      (Invoke-Configure.ps1 does this)
#
# Steps
#   1. Prerequisites: Ubuntu 24.04, Java 21 (from cloud-init)
#   2. Jenkins apt repository, signing key fingerprint checked first; jenkins=<pinned>, held
#   3. Plugin manager (SHA-256 checked) installs exactly plugins.txt; anything else is removed
#   4. JCasC files and the job script into /var/lib/jenkins/casc
#   5. systemd drop-in: settings, secrets from Key Vault into RAM, no setup wizard
#   6. The Linux agent's SSH host key into ~jenkins/.ssh/known_hosts (inside the VNet)
#   7. Restart, then check that JCasC applied: admin login works and the job exists
. "$(dirname "$0")/lib.sh"

require_root
HERE="$(cd "$(dirname "$0")" && pwd)"
install -d -m 755 /etc/p4lab
if [[ "$ENV_FILE" != /etc/p4lab/jenkins.env ]]; then
  install -m 644 "$ENV_FILE" /etc/p4lab/jenkins.env
  ENV_FILE=/etc/p4lab/jenkins.env
fi
load_env
require_vars JENKINS_PACKAGE_VERSION JENKINS_REPO_KEY_URL JENKINS_REPO_KEY_FINGERPRINT PLUGIN_MANAGER_VERSION \
  PLUGIN_MANAGER_SHA256 KEY_VAULT_NAME P4_HOSTPORT P4_TRUST_FINGERPRINT LINUX_AGENT_HOST SECRETS

# 1. Prerequisites ---------------------------------------------------------------------------
. /etc/os-release
[[ "${VERSION_CODENAME:-}" == noble ]] || die "expected Ubuntu 24.04 (noble), found ${PRETTY_NAME:-unknown}"
java -version 2>&1 | grep -q '"21\.' || die "Java 21 missing (cloud-init installs openjdk-21-jre-headless): cloud-init status --long"

# 2. Repository and package ------------------------------------------------------------------
KEYRING=/etc/apt/keyrings/jenkins-keyring.asc
if [[ ! -s "$KEYRING" ]]; then
  tmp="$(mktemp)"
  curl -fsSL "$JENKINS_REPO_KEY_URL" -o "$tmp"
  fpr="$(gpg --show-keys --with-colons "$tmp" | awk -F: '$1=="fpr"{print $10; exit}')"
  [[ "$fpr" == "$JENKINS_REPO_KEY_FINGERPRINT" ]] || { rm -f "$tmp"; die "Jenkins key fingerprint is $fpr, expected $JENKINS_REPO_KEY_FINGERPRINT"; }
  install -d -m 755 /etc/apt/keyrings
  install -m 644 "$tmp" "$KEYRING"; rm -f "$tmp"
fi
echo "deb [signed-by=$KEYRING] https://pkg.jenkins.io/debian-stable binary/" > /etc/apt/sources.list.d/jenkins.list
if [[ "$(dpkg-query -W -f='${Version}' jenkins 2>/dev/null || true)" != "$JENKINS_PACKAGE_VERSION" ]]; then
  log "Installing jenkins=$JENKINS_PACKAGE_VERSION"
  apt-get update -q
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-change-held-packages "jenkins=$JENKINS_PACKAGE_VERSION"
  apt-mark hold jenkins >/dev/null
fi
WAR=/usr/share/java/jenkins.war
[[ -s "$WAR" ]] || die "$WAR missing after installing the jenkins package"
systemctl stop jenkins || true

# 3. Plugins: exactly the lock file -----------------------------------------------------------
PM="/opt/p4lab/tools/jenkins-plugin-manager-$PLUGIN_MANAGER_VERSION.jar"
if [[ ! -s "$PM" ]]; then
  install -d -m 755 /opt/p4lab/tools
  curl -fsSL -o "$PM.tmp" "https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/$PLUGIN_MANAGER_VERSION/jenkins-plugin-manager-$PLUGIN_MANAGER_VERSION.jar"
  [[ "$(sha256sum "$PM.tmp" | cut -c1-64)" == "$PLUGIN_MANAGER_SHA256" ]] || { rm -f "$PM.tmp"; die "plugin manager checksum mismatch"; }
  mv "$PM.tmp" "$PM"
fi
staging="$(mktemp -d)"
java -jar "$PM" --war "$WAR" --plugin-file "$HERE/plugins.txt" --latest false --plugin-download-directory "$staging" >&2 ||
  { rm -rf "$staging"; die "plugin installation failed"; }
rm -rf /var/lib/jenkins/plugins
install -d -o jenkins -g jenkins /var/lib/jenkins/plugins
cp "$staging"/* /var/lib/jenkins/plugins/
chown -R jenkins:jenkins /var/lib/jenkins/plugins
rm -rf "$staging"
log "Installed $(ls /var/lib/jenkins/plugins | wc -l) plugins from plugins.txt"

# 4. Configuration as code ---------------------------------------------------------------------
rm -rf /var/lib/jenkins/casc
install -d -o jenkins -g jenkins -m 750 /var/lib/jenkins/casc /var/lib/jenkins/casc/jobs
install -o jenkins -g jenkins -m 640 "$HERE/casc/jenkins.yaml" /var/lib/jenkins/casc/
install -o jenkins -g jenkins -m 640 "$HERE"/jobs/*.groovy /var/lib/jenkins/casc/jobs/
if [[ -n "${WINDOWS_AGENT_HOST:-}" ]]; then
  install -o jenkins -g jenkins -m 640 "$HERE/casc/windows-agent.yaml" /var/lib/jenkins/casc/
fi

# 5. Service settings --------------------------------------------------------------------------
install -d -m 755 /etc/systemd/system/jenkins.service.d
install -m 644 "$HERE/jenkins-p4lab.conf" /etc/systemd/system/jenkins.service.d/p4lab.conf
systemctl daemon-reload

# 6. Agent host keys (trust on first use, from inside the VNet) --------------------------------
install -d -o jenkins -g jenkins -m 700 /var/lib/jenkins/.ssh
for host in "$LINUX_AGENT_HOST" ${WINDOWS_AGENT_HOST:-}; do
  if ! ssh-keygen -F "$host" -f /var/lib/jenkins/.ssh/known_hosts >/dev/null 2>&1; then
    ssh-keyscan -T 10 -t ed25519 "$host" >> /var/lib/jenkins/.ssh/known_hosts 2>/dev/null ||
      log "WARNING: couldn't read $host's host key yet; run this script again once that agent is up"
  fi
done
touch /var/lib/jenkins/.ssh/known_hosts
chown jenkins:jenkins /var/lib/jenkins/.ssh/known_hosts; chmod 644 /var/lib/jenkins/.ssh/known_hosts

# 7. Start and check ---------------------------------------------------------------------------
systemctl enable jenkins >/dev/null
systemctl restart jenkins
wait_for_jenkins
[[ "$(jenkins_api http://localhost:8080/whoAmI/api/json | jq -r .name)" == admin ]] || die "admin can't log in: JCasC didn't apply (journalctl -u jenkins)"
jenkins_api -o /dev/null http://localhost:8080/job/lantern-keeper/api/json || die "job lantern-keeper is missing: check jobs/lantern-keeper.groovy (journalctl -u jenkins)"
log "Jenkins $JENKINS_PACKAGE_VERSION is running with the lab configuration. UI: ssh -L 8080:localhost:8080, then http://localhost:8080"
