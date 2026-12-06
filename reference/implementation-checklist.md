# Implementation checklist

Every component of the lab in **dependency order**: nothing in a row needs anything below it. `Deploy-Lab.ps1` follows this order; the phase column says where each row is explained. Use it to build the lab by hand one step at a time, to find where a failed deployment stopped, or to plan a variation.

| # | Component | Depends on | Built by | Phase | Proof it worked |
|---|---|---|---|---|---|
| 1 | Workstation tools: PowerShell 7.4+, Azure CLI, Terraform, git, ssh | — | You ([phase 1](../phases/p01-tooling-and-state/LESSON.md)) | 1 | `./scripts/Test-Preflight.ps1 -SkipAzure` |
| 2 | Lab SSH key `~/.ssh/p4lab_ed25519` | 1 | `ssh-keygen` | 1 | `Test-Preflight.ps1` |
| 3 | Azure sign-in, roles, resource providers, quota | 1 | `az login`; `Test-Preflight.ps1 -RegisterProviders` | 1 | `./scripts/Test-Preflight.ps1` |
| 4 | Terraform state: `rg-p4lab-tfstate`, its storage account, `tfstate` container, your data role, `terraform/.state-backend.hcl` | 3 | [`Initialize-TfState.ps1`](../scripts/Initialize-TfState.ps1) | 1 | `Initialize-TfState.ps1 -WhatIf` reports nothing to change |
| 5 | Personal values: `local.auto.tfvars` (email, IP, SSH public key) | 2, 3 | `Deploy-Lab.ps1` | 1 | The files exist and are gitignored (`git check-ignore -v terraform/*/local.auto.tfvars`) |
| 6 | Persist resource group, tags, policy (allowed locations, inherit tag), budget | 4 | [`terraform/persist`](../terraform/persist/main.tf) | 2 | `az policy assignment list -g rg-p4lab-persist-lab -o table` |
| 7 | Persist storage account, containers, lifecycle rules, soft delete, lock | 6 | [`terraform/persist/main.tf`](../terraform/persist/main.tf) | 3 | `az lock list -g rg-p4lab-persist-lab -o table` |
| 8 | VNet, two subnets, service endpoints, NSGs and ASGs | 6 | [`terraform/persist/network.tf`](../terraform/persist/network.tf) | 4 | `./scripts/Test-Exposure.ps1` (once VMs exist) |
| 9 | Key Vault (RBAC, firewall) and your Secrets Officer role | 6, 8 | [`terraform/persist/keyvault.tf`](../terraform/persist/keyvault.tf) | 3 | `az keyvault show -n <vault> --query properties.enableRbacAuthorization` |
| 10 | Secrets | 9 | [`New-LabSecrets.ps1`](../scripts/New-LabSecrets.ps1) | 3, 5 | `az keyvault secret list --vault-name <vault> --query "[].name" -o tsv` |
| 11 | Core resource group, policy (allowed VM sizes), budget | 4 | [`terraform/core/governance.tf`](../terraform/core/governance.tf) | 2, 5 | `az policy assignment list -g rg-p4lab-core-lab -o table` |
| 12 | Log Analytics workspace, action group | 11 | [`terraform/core/monitoring.tf`](../terraform/core/monitoring.tf) | 12 | `az monitor log-analytics workspace show -g rg-p4lab-core-lab -n log-p4lab-lab` |
| 13 | Private DNS zone and VNet link | 8, 11 | [`terraform/core/dns.tf`](../terraform/core/dns.tf) | 4, 5 | `az network private-dns record-set a list -g rg-p4lab-core-lab -z p4lab.internal -o table` |
| 14 | VMs: public IPs, NICs (in ASGs), disks, cloud-init, auto-shutdown, system-assigned identities | 8, 11, 13 | [`terraform/core/vms.tf`](../terraform/core/vms.tf), [`terraform/modules/`](../terraform/modules/linux-vm/main.tf), [`cloud-init/`](../cloud-init/README.md) | 5, 9 | `az vm list -d -g rg-p4lab-core-lab -o table` |
| 15 | VM role assignments (Key Vault, containers) | 7, 9, 14 | [`terraform/core/rbac.tf`](../terraform/core/rbac.tf) | 5, 15 | `./phases/p15-security-review/Test-LeastPrivilege.ps1` |
| 16 | Data collection rules, diagnostic settings, alerts | 7, 9, 12, 14 | [`terraform/core/monitoring.tf`](../terraform/core/monitoring.tf) | 12 | `az monitor data-collection rule list -g rg-p4lab-core-lab -o table` |
| 17 | P4 Server: package, TLS, systemd, backup timer | 10, 14, 15 | [`config/p4/install-p4d.sh`](../config/p4/install-p4d.sh) through `Invoke-Configure.ps1 -Role p4` | 6 | `Test-LabHealth.ps1` (P4 rows) |
| 18 | P4 restore (if a backup exists) | 7, 17 | [`config/p4/backup/p4-restore.sh`](../config/p4/backup/p4-restore.sh) | 13 | `p4 changes -m1` shows your last change |
| 19 | P4 users, groups, protections, depot, streams, typemap, triggers | 17 | [`config/p4/seed-p4.sh`](../config/p4/seed-p4.sh), [`config/p4/specs/`](../config/p4/specs/protect.txt) | 7 | `p4 protects -u svc-jenkins` |
| 20 | The sample game in `//game/main` | 19 | [`config/p4/seed-game.sh`](../config/p4/seed-game.sh), [`game/`](../game/README.md) | 8 | `p4 changes -m2 //game/main/...` |
| 21 | Build agents: `jenkins` account and the controller's public key | 10, 14 | [`config/jenkins/setup-agent-linux.sh`](../config/jenkins/setup-agent-linux.sh) through `Invoke-Configure.ps1 -Role agents` | 9 | `Test-LabHealth.ps1` (agent rows) |
| 22 | Jenkins controller: package, plugins, secrets on tmpfs, JCasC, agents' host keys, the job | 10, 14, 17, 21 | [`config/jenkins/install-jenkins.sh`](../config/jenkins/install-jenkins.sh) through `Invoke-Configure.ps1 -Role jenkins` | 9 | `Test-LabHealth.ps1` (Jenkins rows) |
| 23 | Trigger API token (Jenkins → Key Vault) | 9, 22 | [`config/jenkins/new-trigger-token.sh`](../config/jenkins/new-trigger-token.sh) | 10 | A submit starts a build (`journalctl -t p4-notify-jenkins`) |
| 24 | Pipeline, artifacts and provenance | 7, 15, 20, 22, 23 | [`config/jenkins/jobs/`](../config/jenkins/jobs/), the game's build tools | 10, 11 | `./phases/p14-failure-injection/Start-LabBuild.ps1` succeeds; `build-info.json` in `build-metadata` |
| 25 | Health, exposure and least-privilege checks | all | [`Test-LabHealth.ps1`](../scripts/Test-LabHealth.ps1), [`Test-Exposure.ps1`](../scripts/Test-Exposure.ps1), `Test-LeastPrivilege.ps1` | 5, 15 | No FAIL lines; `Compliant`; `0 unexpected` |

Teardown runs this table **bottom-up**: the session teardown removes rows 11–25 (after backing up row 18's data), the full teardown everything down to row 4. Rows 1–3 stay on your workstation and in your tenant.
