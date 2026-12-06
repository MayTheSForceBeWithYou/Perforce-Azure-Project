# Perforce on Azure: a game build pipeline lab

Build, operate, break, repair, tear down and rebuild a small Perforce-backed game development and build pipeline on Microsoft Azure. Two goals, equal weight:

1. Learn **P4 Server** (formerly Helix Core) administration in a realistic small-game-studio workflow: streams, binary-asset locking, shelving, integration, triggers, backup and restore.
2. Practice the **AZ-104** (Azure Administrator) skills outline as of April 17, 2026, through hands-on administration. See [the coverage matrix](reference/az104-coverage.md).

Everything is infrastructure as code (Terraform) and configuration as code, kept in this repository. You never click through the portal to build anything.

> **Status:** the lab itself (Terraform, configuration, the sample game, the pipeline, the failure exercises) is complete and tested offline and, for P4 and Jenkins, end to end on Linux. All nineteen lessons (phases 0–18) are written. What hasn't been run against Azure yet is marked ❓ where it appears. The plan of record is [SPEC.md](SPEC.md).

## Safety rules

1. **Tear down at the end of every session.** Billable resources left running are the only way this lab costs real money. A session teardown deletes everything except one small storage account of backups and artifacts.
2. **Set a budget before you deploy anything.** Budget emails arrive hours late and never stop resources. They are a smoke alarm, not a sprinkler.
3. **Secrets never go in Git, tfvars, scripts or shell history.** They're generated locally and written straight to Key Vault.
4. **Use a personal Azure subscription you're allowed to experiment in.** The lab creates policy assignments and role assignments, which need the Owner role.
5. **Check the exposure steps.** Every step that opens a port, grants a role or weakens a control is flagged ⚠️ SECURITY with a command to verify the result.

## What you need

| Item | Version | Check |
|---|---|---|
| Windows 11 | | |
| PowerShell | 7.4+ | `$PSVersionTable.PSVersion` |
| Azure CLI | 2.91+ | `az version` |
| Terraform | 1.17+ | `terraform version` |
| tflint | 0.66+ (optional, for linting) | `tflint --version` |
| PSScriptAnalyzer | 1.25+ (optional, for linting) | `Get-Module -ListAvailable PSScriptAnalyzer` |
| Git, VS Code, Windows OpenSSH client | current | `git --version`, `ssh -V` |
| P4V (optional) | current | |
| An Azure subscription, pay-as-you-go | Owner role | `az account show` |

`scripts/Test-Preflight.ps1` checks all of this, plus your sign-in, resource provider registrations, quota and VM size availability in your region. Run it first.

## Assumptions

Region `eastus2`; Ubuntu 24.04 LTS on all Linux VMs; P4 Server 2026.2 on the free tier (5 users, 20 workspaces); Jenkins LTS 2.580.3 on Java 21; VM size Standard_B2s (2 vCPU, 4 GiB; Basv2 sizes are cheaper but often have no default quota). Prices and VM availability vary by region and agreement. Every version, limit and price is listed with its source and date in [reference/verified-facts.md](reference/verified-facts.md).

## How the repository is organized

| Folder | What's in it |
|---|---|
| [`phases/`](phases/README.md) | The tutorial: one folder per phase with a `LESSON.md` and exercises |
| [`reference/`](reference/architecture.md) | Shared pages: [architecture](reference/architecture.md), [cost model and cost checklist](reference/cost-model.md), [access options](reference/access-options.md), [verified facts](reference/verified-facts.md), [AZ-104 coverage](reference/az104-coverage.md), [troubleshooting](reference/troubleshooting.md), [security checklist](reference/security-checklist.md), [teardown checklist](reference/teardown-checklist.md), [rebuild checklist](reference/rebuild-checklist.md), [implementation checklist](reference/implementation-checklist.md), [review questions](reference/review-questions.md), [references](reference/references.md) |
| [`answers/`](answers/README.md) | Checkpoint answers, kept apart so you try first |
| [`terraform/`](terraform/README.md) | Infrastructure as code |
| [`config/`](config/README.md), [`cloud-init/`](cloud-init/README.md) | VM configuration as code |
| [`pipelines/`](pipelines/README.md), [`game/`](game/README.md) | The Jenkins pipeline and the sample game |
| [`scripts/`](scripts/) | PowerShell 7 entry points: preflight, state bootstrap, deploy, teardown, checks |
| [`tests/`](tests/README.md) | Offline tests |
| [`PROGRESS.md`](PROGRESS.md) | Your ledger: what you finished, when, and the evidence |

## The learning rhythm

**Predict → Run → Verify → Break → Diagnose → Repair → Explain.** Before an important command, write down what you expect. Run it, check the result independently, then break something on purpose and repair it. Every lesson follows the same 14-part template, listed in [SPEC.md §5](SPEC.md#5-tutorial-structure-phases).

## Course map

Phases are worked in order. Each lives in `phases/pNN-<topic>/LESSON.md`. A phase appears as a link once its lesson is written.

| # | Phase | Lesson |
|---|---|---|
| 0 | Orientation, architecture, budget, safety rules, cost inventory | [Phase 0](phases/p00-orientation/LESSON.md) |
| 1 | Repository, local tooling, and Terraform state bootstrap | [Phase 1](phases/p01-tooling-and-state/LESSON.md) |
| 2 | Identity, governance, resource groups, tags, policy, budgets | [Phase 2](phases/p02-identity-and-governance/LESSON.md) |
| 3 | Persistent storage, Key Vault, and how secrets flow | [Phase 3](phases/p03-storage-and-secrets/LESSON.md) |
| 4 | Network, NSGs, DNS and secure workstation access | [Phase 4](phases/p04-network-and-access/LESSON.md) |
| 5 | P4 server VM and managed disks | [Phase 5](phases/p05-p4-server-vm/LESSON.md) |
| 6 | P4 installation through configuration as code | [Phase 6](phases/p06-p4-install/LESSON.md) |
| 7 | Depots, streams, users, groups, protections, typemaps, triggers | [Phase 7](phases/p07-p4-structure/LESSON.md) |
| 8 | Sample game and the binary-asset workflow | [Phase 8](phases/p08-game-and-assets/LESSON.md) |
| 9 | Jenkins controller and build agents | [Phase 9](phases/p09-jenkins/LESSON.md) |
| 10 | Perforce-to-Jenkins pipeline | [Phase 10](phases/p10-pipeline/LESSON.md) |
| 11 | Artifact publication and build provenance | [Phase 11](phases/p11-artifacts-and-provenance/LESSON.md) |
| 12 | Monitoring, logging, alerts and diagnostics | [Phase 12](phases/p12-monitoring/LESSON.md) |
| 13 | Backup, checkpoint, restore and disaster recovery | [Phase 13](phases/p13-backup-and-dr/LESSON.md) |
| 14 | Failure injection and troubleshooting | [Phase 14](phases/p14-failure-injection/LESSON.md) |
| 15 | Security review and least-privilege hardening | [Phase 15](phases/p15-security-review/LESSON.md) |
| 16 | Complete teardown | [Phase 16](phases/p16-teardown/LESSON.md) |
| 17 | Clean rebuild from source control | [Phase 17](phases/p17-clean-rebuild/LESSON.md) |
| 18 | AZ-104 review and portfolio | [Phase 18](phases/p18-az104-review/LESSON.md) |

## Official references

- [AZ-104 study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/az-104)
- [P4 Server administrator guide](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/Home-p4sag.html)
- [Jenkins documentation](https://www.jenkins.io/doc/)
- [Terraform azurerm provider](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs)
- Everything else the lab relies on, by topic: [reference/references.md](reference/references.md)

A full, per-phase reference list comes with the last part of the course.
