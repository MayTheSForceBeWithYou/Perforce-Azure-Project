#!/usr/bin/env bash
# Creates an API token for the p4-trigger user and prints ONLY the token on stdout, for
# Invoke-Configure.ps1 to store in Key Vault (jenkins-p4-trigger-token). The P4 server's
# change-commit trigger reads it from there to start builds.
# Run it only when Key Vault has no token yet: every run creates another token.
#
#   sudo ./new-trigger-token.sh
. "$(dirname "$0")/lib.sh"

require_root
load_env
wait_for_jenkins
crumb_jar="$(mktemp)"; trap 'rm -f "$crumb_jar"' EXIT
crumb="$(jenkins_api -c "$crumb_jar" http://localhost:8080/crumbIssuer/api/json | jq -r '.crumbRequestField + ":" + .crumb')"
jenkins_api -b "$crumb_jar" -H "$crumb" --data-urlencode "newTokenName=p4-change-trigger-$(date -u +%Y%m%d)" \
  "http://localhost:8080/user/p4-trigger/descriptorByName/jenkins.security.ApiTokenProperty/generateNewToken" |
  jq -er .data.tokenValue || die "couldn't create the token (is adminCanGenerateNewTokens set? journalctl -u jenkins)"
