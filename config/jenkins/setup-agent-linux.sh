#!/usr/bin/env bash
# Prepares the Linux build agent: a 'jenkins' account the controller logs in to with its
# SSH key. The PUBLIC key arrives on stdin (Invoke-Configure.ps1 reads it from Key Vault:
# jenkins-agent-ssh-pubkey); it isn't secret. Idempotent.
#
#   sudo ./setup-agent-linux.sh < agent-key.pub
#
# AGENT_ALLOWED_FROM limits where that key may log in from (default: the lab VNet).
set -Eeuo pipefail
ALLOWED_FROM="${AGENT_ALLOWED_FROM:-10.40.0.0/16}"
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root"

pubkey="$(tr -d '\r' | head -n1)"
[[ "$pubkey" =~ ^ssh-(ed25519|rsa)\ [A-Za-z0-9+/=]+ ]] || die "stdin isn't an SSH public key"
for cmd in java python3; do command -v "$cmd" >/dev/null || die "$cmd missing (cloud-init installs it)"; done

id jenkins >/dev/null 2>&1 || useradd --create-home --shell /bin/bash jenkins
install -d -o jenkins -g jenkins -m 700 /home/jenkins/.ssh /home/jenkins/agent
# SECURITY: only this key, only from inside the VNet (the NSG allows 22 from the controller's
# ASG alone). No password, no sudo for the jenkins account.
printf 'from="%s",no-agent-forwarding,no-X11-forwarding %s\n' "$ALLOWED_FROM" "$pubkey" > /home/jenkins/.ssh/authorized_keys
chown jenkins:jenkins /home/jenkins/.ssh/authorized_keys
chmod 600 /home/jenkins/.ssh/authorized_keys
# No usable password ('*'), but not "locked" ('!'): sshd refuses even key logins to locked
# accounts when PAM is off, so passwd -l would break the agent.
usermod -p '*' jenkins
log "Agent account ready: jenkins@$(hostname), Java $(java -version 2>&1 | head -n1 | cut -d'"' -f2), $(python3 --version)"
