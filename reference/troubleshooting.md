# Troubleshooting guide

Start here when something in the lab fails and you don't know which phase it belongs to. The method comes from [phase 14](../phases/p14-failure-injection/LESSON.md); the tables send you to the lesson section with the full explanation.

## The method

1. **Symptom**: copy the exact message.
2. **Layer**: which part produced it (the tables below are grouped by layer).
3. **Evidence**: from that layer's own log ([where each layer writes](../phases/p14-failure-injection/LESSON.md#where-each-layer-writes-its-evidence)).
4. **Theory**, then a **read-only test** of it.
5. **Repair from the repository** (Terraform, `config/`, a script), never only by hand.
6. **Verify** with the same check that showed the symptom, then `./scripts/Test-LabHealth.ps1`.

## First, the three most common causes

| Check | Command | Fix |
|---|---|---|
| Your public IP changed (firewalls and NSGs admit only the old one) | `./scripts/Test-Exposure.ps1` says `isn't your workstation` | `./scripts/Update-AccessIp.ps1` |
| A VM is stopped (auto-shutdown at 22:00 UTC) | `az vm list -d -g rg-p4lab-core-lab --query "[].{vm:name, power:powerState}" -o table` | `az vm start -g rg-p4lab-core-lab -n <vm>` |
| A new role assignment hasn't propagated yet | The error says Forbidden, `AuthorizationPermissionMismatch` or "not authorized" within minutes of a deploy | Wait five minutes and retry |

## By layer

### Workstation and deployment

| Symptom | Likely cause | Details |
|---|---|---|
| Preflight FAIL: quota, providers, roles | Subscription not ready | [Phase 1, section 12](../phases/p01-tooling-and-state/LESSON.md#12-common-errors-and-troubleshooting) |
| `Storage account name … isn't available` | Name recently deleted or taken | [Phase 1](../phases/p01-tooling-and-state/LESSON.md#12-common-errors-and-troubleshooting), [phase 17](../phases/p17-clean-rebuild/LESSON.md#12-common-errors-and-troubleshooting) |
| `Error acquiring the state lock` | Another run, or a crashed one | [Phase 2](../phases/p02-identity-and-governance/LESSON.md#12-common-errors-and-troubleshooting) |
| A plan shows changes on the second run | Drift, or a non-idempotent value | [Phase 2](../phases/p02-identity-and-governance/LESSON.md#12-common-errors-and-troubleshooting), [phase 14 f05](../phases/p14-failure-injection/f05-artifact-upload/README.md) |
| `VaultAlreadyExists` | A soft-deleted vault holds the name | [Phase 17](../phases/p17-clean-rebuild/LESSON.md#12-common-errors-and-troubleshooting) |
| `SkuNotAvailable`, `RequestDisallowedByPolicy` | Size not offered, or not allowed by policy | [Phase 5](../phases/p05-p4-server-vm/LESSON.md#12-common-errors-and-troubleshooting) |

### Storage and Key Vault

| Symptom | Likely cause | Details |
|---|---|---|
| `AuthorizationFailure` / 403 from every command | Your IP changed | [Phase 3](../phases/p03-storage-and-secrets/LESSON.md#12-common-errors-and-troubleshooting) |
| `KeyBasedAuthenticationNotPermitted` | The command used account keys | Add `--auth-mode login` ([phase 3](../phases/p03-storage-and-secrets/LESSON.md#12-common-errors-and-troubleshooting)) |
| A VM can't read a secret or write a blob | Its role or the firewall's subnet rule | [Phase 14 f07](../phases/p14-failure-injection/f07-identity-keyvault/README.md), [f05](../phases/p14-failure-injection/f05-artifact-upload/README.md), [phase 15](../phases/p15-security-review/LESSON.md#12-common-errors-and-troubleshooting) |
| A blob is gone | Lifecycle rule, or a delete | [Phase 14 f08](../phases/p14-failure-injection/f08-storage-soft-delete/README.md) |

### Network and SSH

| Symptom | Likely cause | Details |
|---|---|---|
| SSH or P4 hangs | IP changed, VM stopped, or an NSG rule | [Phase 5](../phases/p05-p4-server-vm/LESSON.md#12-common-errors-and-troubleshooting), [phase 14 f06](../phases/p14-failure-injection/f06-network-access/README.md) |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | A new VM on an address you've used before | [Phase 17](../phases/p17-clean-rebuild/LESSON.md#12-common-errors-and-troubleshooting) |
| `Test-Exposure.ps1` not compliant | A rule opened too wide | [Phase 4](../phases/p04-network-and-access/LESSON.md#12-common-errors-and-troubleshooting) |

### P4 Server

| Symptom | Likely cause | Details |
|---|---|---|
| `password invalid or unset` | Wrong password, **or no protections line** | [Phase 14 f01](../phases/p14-failure-injection/f01-p4-permissions/README.md) |
| `protected namespace - access denied` | The protections table excludes the path | [Phase 7](../phases/p07-p4-structure/LESSON.md#12-common-errors-and-troubleshooting) |
| `/p4` not mounted, install fails | Data disk path | [Phase 5](../phases/p05-p4-server-vm/LESSON.md#12-common-errors-and-troubleshooting), [phase 6](../phases/p06-p4-install/LESSON.md#12-common-errors-and-troubleshooting) |
| Exclusive lock, resolve, workspace errors | Normal Perforce workflow | [Phase 8](../phases/p08-game-and-assets/LESSON.md#12-common-errors-and-troubleshooting) |
| Backup or restore fails | Role, firewall, `op-backup` login | [Phase 13](../phases/p13-backup-and-dr/LESSON.md#12-common-errors-and-troubleshooting) |

### Jenkins and the pipeline

| Symptom | Likely cause | Details |
|---|---|---|
| Jenkins won't start; journal mentions `fetch-secrets.sh` | Its identity can't read Key Vault | [Phase 9](../phases/p09-jenkins/LESSON.md#12-common-errors-and-troubleshooting), [phase 14 f07](../phases/p14-failure-injection/f07-identity-keyvault/README.md) |
| Agent offline | Host key or `authorized_keys` | [Phase 9](../phases/p09-jenkins/LESSON.md#12-common-errors-and-troubleshooting) |
| A submit doesn't start a build | Trigger, token, NSG rule, or path | [Phase 10](../phases/p10-pipeline/LESSON.md#12-common-errors-and-troubleshooting) |
| Build fails in Sync | Credentials, protections, or a bad changelist | [Phase 14 f01](../phases/p14-failure-injection/f01-p4-permissions/README.md), [f02](../phases/p14-failure-injection/f02-failed-sync/README.md) |
| Build fails in compile or test | The code | [Phase 14 f03](../phases/p14-failure-injection/f03-compile-failure/README.md), [f04](../phases/p14-failure-injection/f04-test-failure/README.md) |
| Provenance check doesn't match | Workspace line endings, or not synced to `@N` | [Phase 11](../phases/p11-artifacts-and-provenance/LESSON.md#12-common-errors-and-troubleshooting) |

### Monitoring

| Symptom | Likely cause | Details |
|---|---|---|
| A table is empty or doesn't exist | No data yet, ingestion delay, missing DCR association | [Phase 12](../phases/p12-monitoring/LESSON.md#12-common-errors-and-troubleshooting) |
| No alert email | Spam, a processing rule, or not evaluated yet | [Phase 12](../phases/p12-monitoring/LESSON.md#12-common-errors-and-troubleshooting) |

### Teardown and cost

| Symptom | Likely cause | Details |
|---|---|---|
| `Remove-Lab.ps1 -Mode Session` stops before destroying | The P4 backup failed, or the P4 VM is stopped | [Phase 13](../phases/p13-backup-and-dr/LESSON.md#12-common-errors-and-troubleshooting); start the VM, or `-SkipBackup` |
| `Couldn't delete rg-p4lab-backup-lab` | Recovery Services soft delete (14 days) | [Phase 16](../phases/p16-teardown/LESSON.md#12-common-errors-and-troubleshooting) |
| `Test-NoBillableResources.ps1` still lists items | Resource Graph lag, or a real leftover | [Phase 16](../phases/p16-teardown/LESSON.md#12-common-errors-and-troubleshooting) |
| Charges after a teardown | Cost data arrives up to 72 hours late; or something survived | [Phase 16, 8.6](../phases/p16-teardown/LESSON.md#86-three-days-later-the-bill) |
