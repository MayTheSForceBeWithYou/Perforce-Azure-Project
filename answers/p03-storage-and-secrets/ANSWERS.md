# Phase 3 answers

1. **A same-region VM blocked despite its IP rule.** Storage firewall IP rules don't apply to requests from the same Azure region: that traffic arrives over Azure's network, not from the VM's public address. Admit it with a VNet rule for the VM's subnet (which needs the `Microsoft.Storage` service endpoint on the subnet), or with a private endpoint.

2. **Service endpoint vs private endpoint.** A service endpoint extends the subnet's identity to the service over Azure's backbone: the account keeps its public endpoint, and its firewall can allow that subnet. A private endpoint gives the account a private IP address inside your VNet (a network interface plus DNS), and the public endpoint can be turned off entirely. Service endpoints are free; private endpoints bill per hour and per GB.

3. **Shared keys and SAS.** An account SAS (and a service SAS) is signed with an account key, so with shared-key access off Azure refuses it. A user delegation SAS is signed with a key obtained through Entra ID, so it still works, and it's limited by the signer's own RBAC permissions.

4. **Cool after 7 days, deleted on day 30.** Yes: Cool has a 30-day minimum, and the blob spent 23 days in Cool, so the remaining 7 days of Cool storage are charged at deletion. At the lab's sizes that's a fraction of a cent, and the lifecycle comment in `terraform/persist/main.tf` makes the same point.

5. **Where the P4 admin password lives.** As a SecureString in your PowerShell session while `New-LabSecrets.ps1` runs; in the body of one HTTPS request to Key Vault; encrypted in Key Vault; then in a shell variable on the P4 VM while `seed-p4.sh` pipes it to `p4` on standard input. Never in Git, a tfvars file, Terraform state or plan, a command line, a file on disk, a log, or your shell history.
