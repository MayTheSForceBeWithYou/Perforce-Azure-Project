#!/usr/bin/env bash
# Runs as root before every Jenkins start (ExecStartPre in the systemd drop-in). Reads the
# secrets Jenkins needs from Key Vault with the VM's managed identity and writes each one to
# $SECRETS/<name>: a folder on /run, which is RAM (tmpfs), readable only by the jenkins
# account. JCasC turns ${jenkins-admin-password} into the content of that file.
#
# So a rotated secret takes effect at the next 'systemctl restart jenkins'. Nothing is ever
# written to the disk, and the values never appear in Jenkins' configuration files in Git.
. "$(dirname "$0")/lib.sh"

require_root
load_env
require_vars SECRETS KEY_VAULT_NAME

install -d -o jenkins -g jenkins -m 700 "$SECRETS"
for name in "${JENKINS_SECRETS[@]}"; do
  value="$(kv_secret "$name")"
  ( umask 377; printf '%s' "$value" > "$SECRETS/$name.tmp" )
  chown jenkins:jenkins "$SECRETS/$name.tmp"
  mv "$SECRETS/$name.tmp" "$SECRETS/$name"
  unset value
done
# The p4-trigger user must have a password (JCasC requires one) but nobody logs in as it.
( umask 377; head -c 48 /dev/urandom | base64 | tr -d '\n' > "$SECRETS/p4-trigger-unusable-password" )
chown jenkins:jenkins "$SECRETS/p4-trigger-unusable-password"
log "Fetched ${#JENKINS_SECRETS[@]} secrets from $KEY_VAULT_NAME into $SECRETS (tmpfs)"
