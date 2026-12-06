# Security checklist

The checks [phase 15](../phases/p15-security-review/LESSON.md) walks through, as a list you can run against any deployment of the lab. Each line has the command that proves it. Where the lab knowingly accepts a risk, the line says so and points to the finding in phase 15's table.

Run with core deployed. `<vault>` and `<account>` are the lab's Key Vault and persist storage account: `az keyvault list -g rg-p4lab-persist-lab --query "[].name" -o tsv` and `az storage account list -g rg-p4lab-persist-lab --query "[].name" -o tsv`.

## Network exposure

- [ ] Only your workstation's address can reach the VMs from the internet, and never on 8080: `./scripts/Test-Exposure.ps1` prints `Compliant`.
- [ ] The effective rules on each NIC match: `az network nic list-effective-nsg -g rg-p4lab-core-lab -n nic-vm-p4-01 -o table` (and the other NICs).
- [ ] The build agents have no inbound SSH from the internet: `Test-Exposure.ps1`, and `az network nsg rule list -g rg-p4lab-persist-lab --nsg-name nsg-p4lab-build -o table`.
- [ ] Subnets have no default outbound access: `az network vnet subnet list -g rg-p4lab-persist-lab --vnet-name vnet-p4lab-lab --query "[].{name:name, defaultOutbound:defaultOutboundAccess}" -o table` shows `false`.
- [ ] Accepted risk: every VM has a public IP (finding 2).

## Identity and access

- [ ] Every role assignment in the lab has a reason you can state: `az role assignment list --all --query "[?contains(scope, 'p4lab')].{role:roleDefinitionName, principal:principalId, scope:scope}" -o table`.
- [ ] The identities can do what they need and are refused what they don't: `./phases/p15-security-review/Test-LeastPrivilege.ps1` prints `0 unexpected`.
- [ ] No VM has a user-assigned identity or a role outside its own data: `az vm list -g rg-p4lab-core-lab --query "[].{vm:name, type:identity.type}" -o table` shows `SystemAssigned`.
- [ ] Accepted risks: vault-wide Key Vault Secrets User for the P4 and Jenkins VMs (finding 1); agents' Contributor on two containers (finding 5); you hold Owner (finding 7).

## Secrets

- [ ] No secret in Git: `git grep -nIiE "(password|secret|token)\s*[:=]\s*['\"][^'\"<$]{6,}"` finds nothing but tests and placeholders.
- [ ] No secret in Terraform state: secrets are created by `New-LabSecrets.ps1` straight into Key Vault, never by Terraform. `terraform -chdir=terraform/persist state list | Select-String secret` finds nothing.
- [ ] Key Vault uses Azure RBAC, denies by default and admits only your address and the lab subnets: `az keyvault show -n <vault> --query "{rbac:properties.enableRbacAuthorization, default:properties.networkAcls.defaultAction, ips:properties.networkAcls.ipRules[].value}"`.
- [ ] On the VMs, secrets live only in memory-backed files: on the Jenkins VM, `findmnt -T /run/jenkins-secrets` shows the folder is on `tmpfs` (RAM).
- [ ] Accepted risk: purge protection off, 7-day soft delete (finding 4).

## Storage

- [ ] No shared keys, no anonymous access, TLS 1.2, deny by default: `az storage account show -g rg-p4lab-persist-lab -n <account> --query "{sharedKey:allowSharedKeyAccess, publicBlobs:allowBlobPublicAccess, tls:minimumTlsVersion, default:networkRuleSet.defaultAction}"`.
- [ ] The same for the state account: `az storage account show -g rg-p4lab-tfstate -n <state account> --query "{sharedKey:allowSharedKeyAccess, publicBlobs:allowBlobPublicAccess, tls:minimumTlsVersion}"`.
- [ ] Blob and container soft delete are on: `az storage account blob-service-properties show -g rg-p4lab-persist-lab -n <account> --query "{blob:deleteRetentionPolicy, container:containerDeleteRetentionPolicy}"`.
- [ ] The persist account is locked: `az lock list -g rg-p4lab-persist-lab -o table` shows `CanNotDelete`.
- [ ] Accepted risk: LRS, no immutability for backups (finding 6).

## Virtual machines

- [ ] SSH accepts keys only, and not for root: `ssh … "sudo sshd -T | grep -E '^(passwordauthentication|permitrootlogin|pubkeyauthentication) '"` shows `no`, not `yes`, and `yes`.
- [ ] Trusted launch is on: `az vm list -g rg-p4lab-core-lab --query "[].{vm:name, security:securityProfile.securityType}" -o table` shows `TrustedLaunch`.
- [ ] Policy is enforced: `az vm create … --size Standard_D4s_v5 --validate` fails with `RequestDisallowedByPolicy` (phase 15, 8.4).
- [ ] Accepted risk: encryption at host off by default (finding 10).

## Perforce

- [ ] `p4 configure show security` shows `4`.
- [ ] Protections match `config/p4/specs/protect.txt`: `p4 protects -u svc-jenkins` is `read` on `//game/...`; `p4 protects -u artist1 //game/main/src/...` shows no access.
- [ ] Every user has the type you expect, and `op-backup` is `operator`: `p4 -ztag users -a`.
- [ ] TLS is on: `p4 info` shows an `ssl:` address, and the fingerprint you trusted matches the one `Invoke-Configure.ps1` printed.
- [ ] Accepted risk: unlimited tickets for `build` and `automation` (finding 3). Rotate their passwords on a schedule (phase 15, 8.7).

## Jenkins

- [ ] The UI isn't exposed: `Test-Exposure.ps1` (no rule allows 8080 from outside the VNet), and you reach it only through `Open-LabJenkins.ps1`.
- [ ] No builds run on the controller, and the inbound agent port is off: **Manage Jenkins → Nodes → Built-In Node** shows 0 executors; **Security** shows the TCP port for inbound agents disabled.
- [ ] Agents' host keys are checked: **Manage Jenkins → Nodes → agent → Configure** shows the known-hosts verification strategy.
- [ ] Plugins have no security warnings: **Manage Jenkins** shows none.
- [ ] Accepted risks: Job DSL without script approval (finding 8); one local admin without MFA (finding 9).

## Monitoring

- [ ] Key Vault and storage diagnostic logs reach Log Analytics: `az monitor diagnostic-settings list --resource <vault resource ID> -o table`.
- [ ] The alerts exist and the action group emails you: `az monitor metrics alert list -g rg-p4lab-core-lab -o table`, `az monitor activity-log alert list -g rg-p4lab-core-lab -o table`.
- [ ] Accepted risk: the daily cap can stop collection (finding 11).

## Teardown

- [ ] After every session: `./scripts/Test-NoBillableResources.ps1 -AllowPersistent` prints `Clean`, so no public IP outlives the session.
- [ ] After the course: phase 16, and no soft-deleted `kv-p4lab-*` vault left holding secrets: `az keyvault list-deleted -o table`.
