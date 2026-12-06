# SPEC — Perforce-on-Azure Game Build Lab Tutorial

| | |
|---|---|
| Source prompt | [PROMPT.md](PROMPT.md) |
| Spec created | 2026-12-05 |
| Status | **Steps 0–2 and 4–8 done; Step 3 done except 3.6 (optional exercises); Step 9 done (phases 0–18 written, reference pages and AZ-104 matrix complete); Step 10 next** (see [§12 Build Plan](#12-build-plan-living-checklist)) |
| Owner of execution | Claude (authoring only — never deploys to the user's subscription) |

This spec turns PROMPT.md into a buildable plan. It records how I read the prompt, the conflicts and gaps I found, the design decisions that settle them, what the deliverable must contain, and how each part will be checked. §12 is the step-by-step plan. I'll update it as work progresses.

---

## 1. Prompt evaluation

### 1.1 What the prompt asks for (summary)

A complete **tutorial repository** (not a deployment): Markdown lessons in numbered phase folders, alongside the working lab files they teach, that teaches a cost-conscious DevSecOps engineer to build, operate, break, repair, tear down, and rebuild a small Perforce-backed game build pipeline on Azure. It has two equal goals: learning **Perforce administration** and preparing for **AZ-104**. Everything must be Terraform IaC and configuration as code (see §1.5), with every important file present in full in the repository, cost estimates checked against official sources, and an AZ-104 coverage matrix.

### 1.2 Strengths of the prompt

- Clear audience, so the tutorial can skip Git, shell, and CI basics.
- Concrete acceptance criteria (§"Acceptance criteria") that can be turned straight into a verification checklist.
- A required per-phase template (14 elements) and a learning rhythm (Predict → Run → Verify → Break → Diagnose → Repair → Explain).
- Explicit cost and security guardrails, with expensive services ruled out by default.

### 1.3 Conflicts, ambiguities and risks, and how this spec resolves them

| # | Issue in the prompt | Risk if ignored | Resolution (decision) |
|---|---|---|---|
| C1 | Lessons explain files that live elsewhere in the repository (`terraform/`, `config/`, `scripts/`, `game/`). | Lesson text drifts from the files it describes: wrong paths, stale snippets, files no lesson ever explains. | Lessons **link** to the real files (relative links, with line anchors where useful) and quote only short excerpts. A docs check (§10) fails on broken relative links, on any important file that no lesson links to, and on quoted excerpts that no longer match their source file. One source of truth: the code a lesson points at is the code that was validated. |
| C2 | "Make complete teardown the normal end of every lab session" vs. "resources persistent between lab sessions". | If everything is deleted every time, Perforce history is lost between sessions. If things persist, money is spent while idle. | **Two-tier lifecycle.** `rg-p4lab-core-*` is ephemeral and deleted every session. `rg-p4lab-persist-*` holds a single Standard_LRS storage account (backups + artifacts), costs cents per month, and its storage account is protected by a `CanNotDelete` lock. Two teardown modes: `-Mode Session` (core only) and `-Mode Full` (everything, plus purge of soft-deleted items, plus a zero-billable verification). Sample content can always be re-seeded from Git, so persistence is a convenience and never a requirement. |
| C3 | "Verify current pricing against official documentation", but there's no access to the user's subscription. | Made-up or stale prices. | Get prices from the **Azure Retail Prices API** (`https://prices.azure.com/api/retail/prices`, public, no auth). Record the query, the date, the region, and the currency. Mark every number as *region and agreement dependent, retrieved on YYYY-MM-DD*. Never quote a price without a source. |
| C4 | "Do not build or deploy the system yourself." | Untested IaC. | Validation is **offline only**: `terraform fmt -check`, `terraform init -backend=false` + `terraform validate`, tflint (azurerm ruleset) if obtainable, PSScriptAnalyzer, Python unit tests for the sample game, YAML parsing, and a dry-run harness. `terraform plan`/`apply` are **instructions to the learner**, never run by me. The tutorial must say plainly that the code was statically validated but not deployed by the author. |
| C5 | No inbound exposure to the internet, but VMs need outbound internet (apt, Perforce and Jenkins package repos). From 31 Mar 2026, **new VNets default to private subnets** (no default outbound access) when using API ≥ 2025-07-01. | VMs can't install packages, and cloud-init fails silently. | Explicit outbound through a **Standard public IP per VM** (≈ cents per hour) with an NSG that **denies all inbound except the workstation /32**. Weighed against a NAT Gateway (fixed hourly charge plus data processing, more expensive for a 1-person lab). Set `defaultOutboundAccess: false` on subnets explicitly and teach why. *Verify against the current "default outbound access" doc during the build.* |
| C6 | The secure access comparison includes **JIT** and **Bastion**. | JIT needs **Defender for Servers Plan 2** (billed per server-hour). The Bastion Developer SKU can't tunnel arbitrary ports such as 1666, and other Bastion SKUs bill hourly. | **Primary approach: NSG allowlist of the workstation public IP**, refreshed by an idempotent `Update-AccessIp.ps1` that redeploys only the NSG rule parameter. Jenkins UI is **never public**: it's reached through an SSH tunnel. P4 uses `ssl:` on 1666. The tutorial includes a comparison table (NSG allowlist / P2S VPN / Bastion Developer, Basic, Standard / JIT / third-party overlay). JIT and Bastion are optional exercises with their own teardown. |
| C7 | "Azure Backup or a lower-cost alternative." Recovery Services vaults have **soft delete** on by default, which blocks resource group deletion for up to 14 days. | Teardown fails, and protected-instance charges continue. | **Primary: Perforce-native backup** (checkpoint, journal rotation, archive tarball) uploaded to Blob using the VM's managed identity, plus a **managed disk incremental snapshot** exercise. **Azure Backup is optional (AZ-104)** with a scripted teardown: stop protection, delete backup data, handle soft-deleted items, then delete the vault. |
| C8 | Key Vault soft delete is mandatory, and Log Analytics workspaces also soft-delete. | Redeploying with the same name fails (name already exists in a deleted state). | Purge protection is **off** (lab only, flagged as a security trade-off). The vault is in the persist stack (it survives sessions; see C19), so only a full teardown deletes it, and `Remove-Lab.ps1 -Mode Full` purges it with `az keyvault purge`; persist sets `key_vault.recover_soft_deleted_key_vaults = true` so a rebuild within the retention window recovers it. Core sets `log_analytics_workspace.permanently_delete_on_destroy = true`. Names include a deterministic suffix (`random_string` with a fixed `keepers` value stored in state). The rebuild checklist checks for soft-deleted leftovers. |
| C9 | Perforce free tier: **5 users / 20 workspaces** (confirmed on perforce.com; P4 is the former Helix Core). The Jenkins p4 plugin creates **one workspace per job × node × executor**. | The workspace limit is exceeded silently, and the server drops to a **1,000-file limit** for the whole system (Perforce pricing FAQ, verified 2026-12-05). | Budget the licenses: standard users `p4admin`, `svc-jenkins`, `dev1`, `artist1` (4 of 5, one spare for the permissions failure exercise). Operator and service users need no license (2024.2 admin guide), so backup automation runs as an operator user `op-backup` if the operator command set covers checkpoints and journal rotation (confirm in phase 6). `svc-jenkins` must sync files, which operators can't, so it stays standard. Workspace names use a fixed template with executors = 1 per agent. A `Remove-StaleWorkspaces` admin script and a `p4 license -u` check appear in every phase that creates workspaces. The tutorial shows the workspace count budget. |
| C10 | Product rebrand: **Helix Core → "P4"** (P4 Server, P4V, and so on). Package names and documentation URLs changed: the old `helix-p4d` packages stop at 2024.x. | Broken install commands and dead links. | Use the new names with "(formerly Helix Core)" on first mention. Install **P4 Server 2026.2** from the `p4-server` package (pinned `2026.2-3151160~noble`) and run it from the lab's own systemd unit (`configure-p4d.sh` isn't used: its flags aren't documented). Details and sources: [reference/verified-facts.md](reference/verified-facts.md). |
| C11 | Jenkins: the current LTS is **2.580.3** (Nov 2026). **Java 17 support ended** with 2.541.3. Java 21 support is planned to end September 2027. | Install fails on the wrong JDK, or the lab ages onto an unsupported JDK. | Target Jenkins LTS 2.580.3 on **Java 21 (OpenJDK, Ubuntu 24.04 package)**, with a pinned `plugins.txt` installed by `jenkins-plugin-manager --latest false`. Note the move to Java 25 before September 2027. |
| C12 | "At least one Linux agent and, if cost-effective, one Windows agent." | Windows license plus memory raises cost. | The Windows agent is **off by default** (`deployWindowsAgent=false`), deployed only for its exercise, and has its own teardown. Hourly cost is shown side by side with Linux. |
| C13 | Subscription quotas. Free trial subscriptions cap regional vCPUs (commonly 4). Three Linux VMs × 2 vCPU = 6. | Deployment fails at quota. | Assumption: **Pay-As-You-Go** subscription. A preflight script checks `az vm list-usage` against the required vCPUs per family and fails clearly. Mark quota values as subscription specific. |
| C14 | "Ansible" is listed, but the learner's workstation is Windows. An Ansible control node needs WSL or Linux. | An extra toolchain just for configuration. | **cloud-init** (OS bootstrap, packages, disk mount, non-secret config) plus **idempotent bash scripts in the repo** pushed and run over SSH (`scp` / `ssh` from PowerShell 7, the built-in Windows OpenSSH). Explain why this is simpler than Ansible for 3–4 hosts, and name Ansible as the next step at scale. No secrets in `customData` (it's readable through the VM model). Secrets are fetched at runtime from Key Vault via IMDS and the managed identity. |
| C15 | AZ-104 objectives that don't fit naturally (App Service, ACI/ACR, Container Apps, Load Balancer, VNet peering, Azure Files/File Sync, SSPR, management groups, and others). | Forcing services into the design, or gaps going unreported. | Natural optional fits get **optional exercises with their own teardown**: VMSS or ACI ephemeral build agents, VNet peering to a "studio branch" VNet, Azure Files share, JIT, Bastion, Azure Backup, a custom RBAC role, Entra group. Everything else is listed honestly as a **gap needing separate study** in the coverage matrix. |
| C16 | AZ-104 skills outline version. Third-party sources cite a **17 Apr 2026** update with 5 domains. | Mapping to a stale outline. | Get the live study guide from learn.microsoft.com during the build. Record its "skills measured as of" date in the tutorial. Map phases to that exact outline wording. |
| C17 | The prompt mentions **Unicode and case-sensitivity** but sets no choice. Unicode mode is one-way once turned on. | Corrupted or ambiguous assets for mixed Windows and Linux clients. | Decision (revised in Step 0 from Perforce's own guidance): **non-Unicode server**, storing UTF-8 text as plain `text` (bytes unchanged; the `utf8` type adds a byte-order mark on sync, which JSON forbids, found by the end-to-end test) and keeping `utf8`/`utf16` for text that needs a BOM. Perforce says not to use Unicode mode if you only need to manage Unicode text files. Keep the Linux default **case-sensitive** server and enforce consistent naming with the `change-submit` trigger (rejects paths that differ from an existing path only by case), as Perforce recommends. The lesson explains both choices, why they must be made before any data exists, and when a real studio would choose otherwise. |
| C18 | Budgets are evaluated with a delay of hours, not real time. | A false sense of protection. | Deploy budgets at **resource group scope** (`azurerm_consumption_budget_resource_group`, core and persist), plus an optional subscription budget. Teach the delay explicitly. Auto-shutdown (`azurerm_dev_test_global_vm_shutdown_schedule`) is the real-time guard, and teardown is the real guard. |
| C19 | The prompt has the learner "tear down and rebuild" every session, but P4 history is the point of a P4 lab: a server that starts empty each session loses everything learned in it. | Each session would restart from the seeded game; backups would exist but never be used. | **Sessions resume.** `Remove-Lab -Mode Session` backs P4 up first (already the case). The Key Vault lives in **persist**, so the passwords a restored server's users have still match. `Invoke-Configure.ps1` restores the newest backup onto a new, empty server (`p4-restore.sh latest --yes --if-new-server`; "new" means no `$P4ROOT/.p4lab-initialized`, a marker `seed-game.sh` writes and every backup carries). The Jenkins trigger token is tested against the new Jenkins and recreated only if refused. `-FreshP4` opts out. Jenkins itself is rebuilt from JCasC each session (build history restarts; artifacts stay in storage). |

### 1.4 Things the prompt doesn't specify, and my assumptions

| Area | Assumption (stated in the tutorial; the learner can change it) |
|---|---|
| Azure region | `eastus2` by default (wide SKU availability, typically low price). One parameter. Prices and SKUs are marked as region dependent. |
| Subscription | Pay-As-You-Go, the learner is **Owner** (needed for role assignments and policy). This elevated right is flagged. |
| Workstation | Windows 11, PowerShell 7.x, Azure CLI ≥ 2.91, **Terraform 1.17+** (pinned with `required_version = "~> 1.17"`), tflint (optional), Git, VS Code with the HashiCorp Terraform extension, Windows OpenSSH client, optional P4V. |
| IaC | Terraform **1.17** with the **azurerm 5.x** provider (`~> 5.16`; see the 5.x changes in [reference/verified-facts.md](reference/verified-facts.md)), plus `random` and `cloudinit`/`templatefile`. No `azapi` unless a resource is missing from azurerm, and then it's flagged in the code. The provider is authenticated through the Azure CLI login (`az login`); no service principal secrets. |
| Server OS | Ubuntu Server 24.04 LTS (Gen2) for all Linux VMs. Windows Server 2025 Datacenter Azure Edition (smallest image) for the optional agent. *Verify images with `az vm image list` at build time.* |
| VM sizes (initial, verify availability and price) | **Standard_B2s** (2 vCPU / 4 GiB, BS family) for the P4 server, Jenkins controller, Linux agent and the optional Windows agent. Basv2 was the first choice (cheaper), but its default quota was 0 on the author's subscription and the CLI quota request failed (see [verified-facts](reference/verified-facts.md#azure-behavior)). `vm_size` is a variable, so a learner with Basv2 quota can switch. |
| Disks | Standard SSD LRS OS disks; one Standard SSD **32 GiB data disk** on the P4 server (`/p4`, with depots, metadata, journal and logs as subdirectories, and the production best practice of separate volumes explained). |
| Perforce | P4 Server 2026.2 (`p4-server` apt package), free tier, `ssl:1666`. |
| Jenkins | LTS 2.580.3, Java 21, JCasC, plugins pinned (versions in [reference/verified-facts.md](reference/verified-facts.md)). |
| Build system | **Jenkins**, chosen because Perforce maintains the official `p4` plugin, it's free, it's widely used in game studios, and JCasC makes it reproducible. Alternatives considered: TeamCity (free tier limits, P4 support is good but the config-as-code story is Kotlin DSL), GitHub Actions or Azure Pipelines (no first-class P4 checkout), Unreal Horde (engine-specific). |
| Sample game | Pure **Python 3 standard library** (no pip needed): game logic, JSON config, `unittest` tests, `compileall` as the "compile" step, deterministic generated binary assets (PNG, WAV, `.level` blobs of 1–5 MB), and a `build.py` that writes `build-info.json` and a zip. It runs the same on the Linux and Windows agents. |
| Artifact store | Azure Blob (persist RG), **Entra auth only** (`allowSharedKeyAccess=false`), access through the agent's managed identity. Firewall: VNet service endpoint plus the workstation IP. No private endpoint (per-hour cost), which is explained as the production alternative. |
| DNS | **Azure Private DNS zone** `p4lab.internal` with VM auto-registration (AZ-104 DNS), plus a public IP **DNS label** for the workstation-facing P4 endpoint. |
| Monitoring | Log Analytics (PerGB2018, 30-day retention, **daily cap**), Azure Monitor Agent plus a Data Collection Rule (syslog, perf counters), diagnostic settings for Key Vault and Storage, an action group with email, metric and activity-log alerts. The P4 server log as a custom text log was **dropped in 9c**: it needs a custom table, a file data source and read access to a file owned by `perforce`, none testable without Azure. Phase 12 reads the log over SSH; the trigger's messages reach Log Analytics through syslog; the coverage matrix lists the gap. |
| Secrets | Generated locally with a CSPRNG in PowerShell, written straight to Key Vault (never echoed or written to disk or history). VMs and Jenkins read them through their managed identity. Rotation and destruction scripts are provided. |

### 1.5 Terraform design

| PROMPT.md requirement | Terraform implementation |
|---|---|
| Complete files organized into modules | Complete `.tf` files: two root configurations (`persist`, `core`) plus local modules under `terraform/modules/`. Local modules exist only where they're reused (`linux-vm` ×3, `windows-vm`). Everything else is a flat, per-topic `.tf` file (network, dns, monitoring, and so on) so each AZ-104 area maps to one readable file. |
| Parameter files per environment | `*.tfvars` per environment (`lab.tfvars`); `variables.tf` with types, descriptions and `validation` blocks. No secrets in tfvars. Values the learner must supply are marked `# YOU SUPPLY`. |
| Linting and validation | `terraform fmt -check -recursive`, `terraform validate`, tflint with the azurerm ruleset. |
| Review before deployment | `terraform plan -out=tfplan`, reviewed before `terraform apply tfplan`. The plan compares the configuration against **state** plus a refresh of live resources. |
| Drift and unmanaged resources | Terraform deletes only what it tracks in state and ignores unmanaged resources. Drift and import exercise: create a resource by hand in the portal or CLI, see it ignored by plan, then `terraform import` it or delete it. |
| Deployment outputs for later steps | `output` blocks read by scripts with `terraform output -json`. |
| Idempotent redeployment | A second `terraform plan` must show `No changes.` This is an automated check in `Deploy-Lab.ps1`. |
| Single deploy / teardown command | `Deploy-Lab.ps1` (init → fmt/validate → plan → confirm → apply → configure → health) and `Remove-Lab.ps1` (`terraform destroy` per stack, then verify). |
| Verify teardown removed everything | `terraform state list` is empty, **and** an Azure Resource Graph query across the subscription (Terraform state alone isn't proof: resources made outside Terraform are invisible to it). |

**State management:**
- **Remote state in Azure Blob** (`azurerm` backend, `use_azuread_auth = true`, so no storage account keys). State can contain sensitive values, so the state container is private, Entra-auth only, versioned, and only the learner has data-plane access to it.
- **Bootstrap chicken-and-egg:** the state storage account can't be created by the configuration that stores its state in it. Decision: a small, idempotent `scripts/Initialize-TfState.ps1` creates `rg-p4lab-tfstate` plus its storage account and container with the Azure CLI (it's the only non-Terraform infrastructure, and the tutorial explains why). It costs cents per month and is deleted last, by `Remove-Lab.ps1 -Mode Full`, after both stacks are destroyed.
- **Two stacks, two state files:** `persist` (storage for backups and artifacts, lock, budget) and `core` (everything ephemeral). `core` finds persist resources by their deterministic names with `azurerm_*` data sources (a naming contract, not a state dependency: core never needs read access to persist's state). Session teardown is `terraform destroy` on `core` only. The persist storage account also has `lifecycle { prevent_destroy = true }` and a `CanNotDelete` management lock on the account. `prevent_destroy` must be a literal, so no variable can turn it off: full teardown doesn't use `terraform destroy` on persist. It removes the lock (scripted, flagged), deletes the persist resource group with the Azure CLI, and then deletes the state account, which discards the persist state with it.
- **Locking:** the azurerm backend uses blob leases. The tutorial shows a stuck-lock failure and `terraform force-unlock` as a troubleshooting exercise.
- **Secrets never pass through Terraform:** secrets are generated by `New-LabSecrets.ps1` and written straight to Key Vault after `persist` creates the vault. Terraform creates the vault and its RBAC only, never `azurerm_key_vault_secret` resources with values, so secrets don't end up in state or plan output. SSH **public** keys are the only key material passed as variables.
- **Version pinning:** `required_version` and `required_providers` with `~>` constraints, and `.terraform.lock.hcl` committed so provider hashes are reproducible.

---

## 2. Deliverables

This repository **is** the tutorial and the lab. The learner clones it (or copies it to their own remote) and works through it phase by phase. Modeled on the LearnAzureByGrinding layout: numbered folders, one lesson per folder, exercises as subfolders, answers kept apart.

| Path | Description |
|---|---|
| `README.md` | Front door and **course map**: what the lab is, safety rules, prerequisites, and an ordered table linking every phase lesson, with time and cost per phase. Serves as the table of contents. |
| `phases/pNN-<topic>/LESSON.md` | **The tutorial itself**, one lesson per phase (§5), each small enough for one sitting. |
| `phases/pNN-<topic>/eNN-<task>/README.md` | Hands-on exercises inside a phase (for example, lock a binary asset, resolve a conflict). Break/fix exercises also hold their `inject.ps1` / `repair.ps1`. |
| `reference/` | Material shared across phases: architecture and inventory, cost model, access options, AZ-104 coverage matrix, troubleshooting guide, checklists, final review questions, references, implementation checklist. |
| `answers/pNN-<topic>/ANSWERS.md` | Answers to checkpoint questions and break/fix root causes. No lesson links here, so the learner tries first. |
| `PROGRESS.md` | Learner's ledger: one row per phase and exercise, with date and evidence (command output, screenshot path, artifact URL). Template is committed; the learner fills it in. |
| `terraform/`, `config/`, `cloud-init/`, `pipelines/`, `game/`, `scripts/`, `tests/` | The working lab files (§4), in full. Lessons link to them. |
| `SPEC.md`, `PROMPT.md` | This plan and its source prompt. |
| `VALIDATION.md` | A record of every offline check run, with results, and a list of what wasn't verified (deployment-time behavior). |

---

## 3. Target architecture (summary — the full Mermaid diagram goes in `reference/architecture.md`)

```
Workstation (Win11, dynamic public IP)
   │  ssh:22 (all mgmt), ssl:1666 (P4) — allowed only from <myIp>
   ▼
┌──────────── rg-p4lab-core-<env> (EPHEMERAL: destroyed every session) ───┐
│ vm-p4-01        (P4 Server, /p4 data disk)  NIC→asg-p4       PIP+DNS    │
│ vm-jenkins-01   (controller, 0 executors)   NIC→asg-jenkins  PIP        │
│ vm-agent-lx-01  (Linux agent)               NIC→asg-agents   PIP(out)   │
│ vm-agent-win-01 (optional)                  NIC→asg-agents   PIP(out)   │
│ Private DNS zone p4lab.internal (auto-registration, linked to the VNet) │
│ Log Analytics + DCRs + action group + alerts + diagnostic settings      │
│ Budget (RG scope), auto-shutdown schedules, policy assignments          │
└──────────────────────────────────────────────────────────────────────────┘
┌──────────── rg-p4lab-persist-<env> (PERSISTENT: survives sessions) ──────┐
│ vnet-p4lab-<env> 10.40.0.0/16   (free; persists so the VNet rule holds) │
│  ├─ snet-p4    10.40.1.0/24  private, endpoints: Storage, KeyVault      │
│  ├─ snet-build 10.40.2.0/24  private, endpoints: Storage, KeyVault      │
│  NSGs (per subnet, explicit deny of other VNet traffic) + ASGs           │
│ Storage stp4lab<env><suffix> (Standard_LRS, no shared key, lock)         │
│   firewall: Deny; workstation IP rule; VNet rules for both subnets      │
│   containers: p4-backups, artifacts, build-metadata                      │
│ Key Vault kv-p4lab-<env>-<suffix> (RBAC, firewall: workstation+subnets) │
│   lifecycle: artifacts 14d, metadata 90d, backups cool 7d / delete 30d   │
│ Budget (RG scope), policy assignments                                    │
└──────────────────────────────────────────────────────────────────────────┘
```

Identity flows:
- `vm-p4-01` system MI → **Storage Blob Data Contributor** on `p4-backups` (container scope), **Key Vault Secrets User** on KV.
- `vm-jenkins-01` system MI → **Key Vault Secrets User** (`fetch-secrets.sh` reads Jenkins' secrets at every start).
- `vm-agent-*` system MI → **Storage Blob Data Contributor** on `artifacts` and `build-metadata` only.
- Learner → Owner (deploy), plus **Storage Blob Data Reader** on persist storage (download artifacts). A custom role "P4Lab VM Operator" (start/stop/deallocate) is an optional exercise.

Perforce layout: stream depot `//game` with `//game/main` (mainline) and `//game/dev` (development), created by `seed-p4.sh`; the phase 8 exercises add a release stream `//game/rel-1.0`. Groups `p4lab-admins`, `developers`, `artists`, `build` (svc-jenkins) and `p4lab-automation`. Protections give least privilege (`svc-jenkins` read-only on `//game/...`; artists can't write `src/`). Typemap: `binary+l` for art, audio and levels, `utf8` for localized text, `text+x` for scripts, `binary+lS16` for generated outputs if stored. Triggers: `change-submit` policy check (empty descriptions, junk files, case-only collisions) and `change-commit` notify Jenkins (`/p4/change` on the p4 plugin, private VNet only; Step 7).

Pipeline: parameter `CHANGELIST` (default = head) → p4 plugin `populate` with `pin` → `build.py` (compile, test, package) → `build-info.json` (changelist, build number, timestamp, agent, result, stream, git-free provenance) → `az storage blob upload --auth-mode login` through the agent's MI → archived in Jenkins → status reported. A label (`rel-1.0-build-<n>`) or `p4 tag` marks release builds.

---

## 4. Repository layout (planned, repository root)

```
Perforce-Azure-Project/
├─ README.md                        # course map + safety rules (table of contents)
├─ PROGRESS.md                      # learner ledger template
├─ SPEC.md  PROMPT.md  VALIDATION.md
├─ phases/
│  ├─ p00-orientation/LESSON.md
│  ├─ p01-tooling-and-state/LESSON.md
│  ├─ …                             # one folder per phase in §5
│  ├─ p08-game-and-assets/
│  │  ├─ LESSON.md
│  │  ├─ e01-lock-binary-asset/README.md
│  │  ├─ e02-shelve-and-unshelve/README.md
│  │  ├─ e03-integrate-dev-to-main/README.md
│  │  └─ e04-resolve-a-conflict/README.md
│  ├─ p14-failure-injection/
│  │  ├─ LESSON.md
│  │  ├─ README.md  faults.sh  FaultLab.ps1  Start-LabBuild.ps1
│  │  └─ f01-p4-permissions/ … f08-storage-soft-delete/   # README.md + inject.ps1 + repair.ps1 each
│  └─ p18-az104-review/LESSON.md
├─ reference/
│  ├─ architecture.md               # Mermaid diagram + resource inventory (9 columns)
│  ├─ cost-model.md                 # hourly/daily/monthly, "bills when deallocated", pricing snapshot
│  ├─ access-options.md             # NSG allowlist vs VPN vs Bastion vs JIT
│  ├─ az104-coverage.md             # coverage matrix
│  ├─ troubleshooting.md
│  ├─ checklists/ (cost.md, teardown.md, rebuild.md, security-review.md)
│  ├─ review-questions.md
│  ├─ references.md
│  ├─ implementation-checklist.md   # dependency order
│  ├─ verified-facts.md             # every version, limit, price and behavior, with source and date
│  └─ pricing-snapshot.json         # dated Retail Prices API output
├─ answers/pNN-<topic>/ANSWERS.md
├─ .gitignore                       # *.secret, *.pem, .env, out/, generated assets
├─ .tflint.hcl                      # azurerm ruleset
├─ terraform/
│  ├─ persist/                      # stack 1: persist RG (network foundation, storage, Key Vault, lock, budget, policy)
│  │  ├─ versions.tf  backend.tf  providers.tf  variables.tf  main.tf  network.tf  keyvault.tf  outputs.tf
│  │  ├─ tests/persist.tftest.hcl   # mocked-provider tests
│  │  ├─ .terraform.lock.hcl
│  │  └─ lab.tfvars                 # environment values; no secrets
│  ├─ core/                         # stack 2: ephemeral RG (finds persist resources by name)
│  │  ├─ versions.tf  backend.tf  providers.tf  variables.tf  main.tf  outputs.tf
│  │  ├─ governance.tf              # RG, tags, policy assignments, budget
│  │  ├─ dns.tf  monitoring.tf  rbac.tf  vms.tf
│  │  ├─ tests/core.tftest.hcl      # mocked-provider tests
│  │  ├─ .terraform.lock.hcl
│  │  └─ lab.tfvars
│  ├─ modules/
│  │  ├─ linux-vm/                  # VM + NIC + PIP + MI + AMA + DCR association + auto-shutdown
│  │  └─ windows-vm/                # optional agent
│  └─ optional/                     # each its own root config + state key, own destroy
│     ├─ backup-vault/
│     ├─ bastion-developer/
│     ├─ peering-branch/
│     ├─ files-share/
│     └─ custom-role/
├─ cloud-init/
│  ├─ p4.yaml
│  ├─ jenkins.yaml
│  └─ agent-linux.yaml
├─ config/
│  ├─ p4/
│  │  ├─ p4lab.env  lib.sh  p4d.service   # settings (no secrets), bash helpers, systemd unit
│  │  ├─ install-p4d.sh             # idempotent: repo (key fingerprint checked), pinned p4-server, TLS, systemd, backup timer
│  │  ├─ seed-p4.sh                 # applies specs below via `p4 ... -i`; passwords from Key Vault on stdin
│  │  ├─ specs/ (user-*, group-*, protect, configurables, depot-game, stream-*, typemap, triggers)
│  │  ├─ triggers/check-submit.py   # notify-jenkins.sh is added with Jenkins (Step 7)
│  │  ├─ backup/ (p4-backup.sh, p4-restore.sh, p4-backup.service, p4-backup.timer)
│  │  └─ admin/ (remove-stale-workspaces.sh, license-report.sh, rotate-p4-password.sh)
│  ├─ common/azure.sh               # logging, settings file, Key Vault through the managed identity
│  ├─ jenkins/
│  │  ├─ jenkins.env  lib.sh  jenkins-p4lab.conf (systemd drop-in)
│  │  ├─ install-jenkins.sh         # pinned package + key fingerprint, plugins from the lock file, JCasC, known_hosts
│  │  ├─ plugins.txt                # complete lock file (80 plugins, no security warnings)
│  │  ├─ casc/jenkins.yaml          # JCasC: local admin, matrix auth, no controller executors, SSH agent, credentials
│  │  ├─ casc/windows-agent.yaml    # optional node, added only when the Windows agent exists
│  │  ├─ jobs/lantern-keeper.groovy # Job DSL: the pipeline job, P4 trigger, Jenkinsfile from Perforce
│  │  ├─ fetch-secrets.sh           # ExecStartPre: Key Vault -> files on tmpfs for JCasC
│  │  ├─ new-trigger-token.sh  check-health.sh  setup-agent-linux.sh
│  └─ windows-agent/install-agent.ps1   # OpenSSH, jenkins account, JDK 21, Python (Authenticode checked)
├─ pipelines/README.md              # signpost: the pipeline lives in game/Jenkinsfile
├─ game/                            # seed content imported into //game/main
│  ├─ Jenkinsfile                   # the pipeline, versioned in Perforce with the code
│  ├─ src/ tests/ config/ docs/ tools/build.py tools/gen_assets.py tools/publish.py
├─ scripts/                         # PowerShell 7 workstation entry points
│  ├─ Initialize-TfState.ps1        # idempotent bootstrap of the remote-state storage account (az CLI)
│  ├─ Deploy-Lab.ps1                # single deploy command (preflight → fmt/validate → plan → apply → configure → verify)
│  ├─ Remove-Lab.ps1                # single teardown: -Mode Session|Full, -VerifyOnly
│  ├─ Test-Preflight.ps1            # tools, login, quota, region SKU availability, providers
│  ├─ Update-AccessIp.ps1
│  ├─ Install-P4Client.ps1 / Enter-LabP4.ps1 / Open-LabJenkins.ps1   # p4.exe, P4 login, Jenkins UI through an SSH tunnel
│  ├─ New-LabSecrets.ps1 / Rotate-LabSecrets.ps1
│  ├─ Invoke-Configure.ps1          # scp + ssh config scripts in order
│  ├─ Test-LabHealth.ps1            # end-to-end verification
│  ├─ Test-NoBillableResources.ps1
│  ├─ Update-PricingSnapshot.ps1    # queries the Retail Prices API → reference/pricing-snapshot.json
│  ├─ Get-LabCostEstimate.ps1       # computes hourly/daily/monthly cost from the snapshot
│  └─ Test-Docs.ps1                 # link check, orphan-file check, excerpt-drift check, placeholder check
└─ tests/                           # Pester + python unittest (offline); jenkins/run-casc-check.sh and
                                    # integration/run-local-pipeline.sh (Linux/WSL, no Azure)
```

---

## 5. Tutorial structure (`phases/`)

The root `README.md` holds the title, verification date, assumptions table, **safety rules** (teardown at the end of every session, budget, no secrets in Git), how to use the repository, and the ordered course map linking each phase. Each lesson opens with an advance organizer (what you already know, what you'll be able to do after), links back to the course map and forward to the next phase, and links to the `reference/` pages it relies on instead of repeating them.

Phases (one folder each, reordered from the prompt for dependencies; all underlying work kept):

| # | Phase | Notes |
|---|---|---|
| 0 | Orientation, architecture, budget, safety rules, cost inventory | Mermaid diagram, resource inventory table (all 9 required columns), cost tables |
| 1 | Repo, local tooling, and Terraform state bootstrap | Preflight script, tflint, Git hygiene, `Initialize-TfState.ps1`, backend and state concepts |
| 2 | Identity, governance, RGs, tags, policy, budgets | `persist` stack + `core/governance.tf`, lock on persist |
| 3 | Persistent storage, Key Vault, and how secrets flow | Storage and Key Vault hands-on on the persist stack (settings, firewall, secret names, RBAC); rotation is in phase 5, once a server uses the secrets |
| 4 | Network, NSG/ASG, DNS, secure access | Includes the access option comparison and `Update-AccessIp` |
| 5 | P4 server VM and managed disks | |
| 6 | P4 install via config as code | Server root, journal, checkpoint, unicode/case, TLS, logs |
| 7 | Depots, streams, users, groups, protections, typemaps, triggers | |
| 8 | Sample game and binary asset workflow | Changelists, locking, shelving, branching, integrate, resolve conflict, labels |
| 9 | Jenkins controller and agents | JCasC, secrets from Key Vault through the VM identity into RAM, SSH agents (Linux; Windows optional, also over SSH) |
| 10 | P4 → Jenkins pipeline | Pinned changelist, trigger, manual fallback (no scheduled polling: the lesson explains the choice) |
| 11 | Artifact publication and provenance | Download plus prove the changelist from the workstation |
| 12 | Monitoring, logging, alerts | |
| 13 | Backup, checkpoint, restore, DR, disk snapshots | Optional Azure Backup |
| 14 | Failure injection (≥ 5 scenarios + network/identity/storage) | Where to look, evidence, root cause, repair |
| 15 | Security review and least privilege hardening | Exposure verification script |
| 16 | Complete teardown | Session vs Full, zero-billable verification |
| 17 | Clean rebuild from source control | Timed, checklist-driven |
| 18 | AZ-104 review and portfolio | Coverage matrix, evidence capture |
| `reference/` | Troubleshooting guide, teardown/rebuild/cost/security checklists, final review questions, references, implementation checklist (dependency order) | Linked from the lessons that use them |

**Every phase `LESSON.md`** uses the 14-element template from PROMPT.md, in this order: Goal · AZ-104 objectives · Perforce concepts · Prerequisites · Time · Phase cost · Files · Commands · Expected output · Verification · Explanation · Troubleshooting · Checkpoint questions (answers in `answers/`) · Cleanup. Important commands get a **🔮 Predict** callout before them and an **✅ Explain/Verify** callout after. Steps that create public exposure, grant elevated permissions, or weaken security get a **⚠️ SECURITY** flag with a verification command.

---

## 6. Cost model requirements

- `Update-PricingSnapshot.ps1` queries the Retail Prices API for every metered SKU in the inventory (VM compute Linux and Windows, Standard SSD disks, Standard public IP, Log Analytics ingestion, Blob LRS hot storage and operations, Key Vault operations, Private DNS zone, snapshots, and the optional Backup protected instance, Bastion, NAT Gateway, Defender P2 for comparison).
- Tutorial tables: per resource **hourly / daily / monthly (730 h)** if left running. Columns split compute, storage, networking, backup, monitoring, and public IP. A separate "**what still bills when deallocated**" table (disks, public IPs, storage, LAW retention, DNS zone, snapshots).
- Every price is tagged with region, currency, retrieval date, and the API filter used. Free grants (for example the Log Analytics free allowance) are stated only if found in official docs, with a link.

## 7. Security requirements → implementation map

| Requirement | Implementation |
|---|---|
| Least-privilege RBAC | Container-scoped data roles, KV Secrets User only, no Contributor for MIs; optional custom VM Operator role |
| Managed identities | System-assigned per VM; no service principals or keys |
| Service accounts | P4 `svc-jenkins` (standard user, read-only protections, ticket-based login with a long timeout group); Jenkins SSH agent user `jenkins` with no sudo |
| Protections | Explicit table in `specs/protect.txt` with a line-by-line explanation; `p4 protects -u` verification |
| Key Vault | RBAC mode, public network restricted to workstation IP plus VNet; diagnostic logs to LAW |
| SSH keys | ed25519 generated on the workstation (`~/.ssh/p4lab_ed25519`); public key passed as a parameter; password auth disabled; Jenkins → agent key generated and stored only in KV |
| Restricted network | NSG allowlist /32; agents have no inbound from the internet; Jenkins only through an SSH tunnel; `Test-Exposure.ps1` lists every NSG rule with a source of `*`/`Internet` and fails if any exist |
| P4 TLS | `ssl:1666`, self-signed cert generated on the server (`p4d -Gc`), fingerprint verified out of band (`p4 trust`); explains the trust-on-first-use risk |
| Jenkins credentials | Secrets are read from Key Vault through the controller's managed identity at every start (`fetch-secrets.sh`) into files on tmpfs that JCasC reads; nothing in JCasC or Git is secret. Credentials are stored by Jenkins encrypted on its disk. The P4 `change-commit` trigger calls Jenkins with the `p4-trigger` user's API token, which lives in Key Vault and is read by the P4 VM's managed identity at trigger time. |
| Rotation | `Rotate-LabSecrets.ps1` (P4 svc password, Jenkins admin, agent SSH key), with steps to verify old credentials fail |
| Audit | Activity log, KV diagnostics, P4 `P4AUDIT` / structured logs, Jenkins audit trail plugin |
| Windows agent password (exception) | Windows VMs require an admin password and azurerm has no write-only form for it, so a `random_password` lands in core state. Accepted because the state blob is Entra-only, the agent is optional and rebuilt every session, and nothing uses the password (no RDP). Flagged ⚠️ in `vms.tf` |
| No secrets in params/scripts/history/logs/Git | Only SSH **public** keys are Terraform variables; secrets read from KV at runtime; `.gitignore`; a pre-commit secret scan script (regex) in `tests/` |

---

## 8. Acceptance criteria → verification

The PROMPT.md criteria, each mapped to a tutorial step **and** an observable check the learner runs (implemented in `Test-LabHealth.ps1` where it can be automated):

| Criterion | Evidence |
|---|---|
| Deploy from IaC (Terraform) | `Deploy-Lab.ps1` exit 0; `terraform apply` completes for both stacks; a second `terraform plan -detailed-exitcode` returns 0 (`No changes.`, idempotency) |
| Configure P4 and Jenkins from version control | Rebuild produces identical `p4 depots/streams/groups/protect -o` output (diffed against `specs/`), JCasC "reload" shows no drift |
| Secure connection | `p4 -p ssl:<fqdn>:1666 info` works from the workstation; `Test-NetConnection` from another IP (documented method) fails |
| Changelists, locking, integrate, resolve | Scripted lab steps with expected `p4 opened` / `p4 fstat` output |
| Build from a known changelist | Jenkins build N with `CHANGELIST=@<cl>`; `build-info.json.changelist == <cl>` |
| Download artifact and prove provenance | `az storage blob download --auth-mode login` + `p4 describe -s <cl>` matches |
| Diagnose failures | 5+ inject/repair scripts, each with documented evidence |
| Backup and restore | Restore onto a fresh VM; `p4 verify -q //...` clean; counters match |
| Explain in AZ-104 terms | Checkpoint questions plus coverage matrix |
| Teardown and verify zero billable | `Remove-Lab.ps1 -Mode Full` then `Test-NoBillableResources.ps1` (Resource Graph query across the subscription for `tags.project=='p4lab'` plus soft-deleted KV/LAW checks) returns zero |
| Rebuild from clean | Rebuild checklist, timed |

---

## 9. Verification sources to fetch during the build (no unverified facts)

| Topic | Official source |
|---|---|
| AZ-104 skills measured | learn.microsoft.com/credentials/certifications/resources/study-guides/az-104 |
| P4 free tier limits | perforce.com free version control page and license docs |
| P4 install and packages | package.perforce.com; P4 Server admin guide and release notes (`ftp.perforce.com/perforce/r26.2/doc/user/relnotes.txt`) |
| Jenkins LTS and Java | jenkins.io/changelog-stable, jenkins.io/doc/book/installing/linux, Java support policy |
| p4 plugin and JCasC | plugins.jenkins.io/p4, plugins.jenkins.io/configuration-as-code (secrets.adoc), plugins.jenkins.io/job-dsl |
| B-series sizes | learn.microsoft.com/azure/virtual-machines/sizes/general-purpose/bv1-series (B2s, B2ms); .../basv2-series (Basv2 alternative) |
| Default outbound access | learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access |
| JIT / Defender P2 | learn.microsoft.com/azure/defender-for-cloud/just-in-time-access-overview |
| Bastion SKUs | learn.microsoft.com/azure/bastion/bastion-sku-comparison |
| KV soft delete | learn.microsoft.com/azure/key-vault/general/soft-delete-overview |
| Backup soft delete | learn.microsoft.com/azure/backup/backup-azure-security-feature-cloud |
| Budgets / Cost Management | learn.microsoft.com/azure/cost-management-billing/costs/tutorial-acm-create-budgets |
| Auto-shutdown | learn.microsoft.com/azure/virtual-machines/auto-shutdown-vm |
| Terraform + azurerm | developer.hashicorp.com/terraform (CLI, backends/azurerm, state locking); registry.terraform.io/providers/hashicorp/azurerm (current 4.x version, `features` block, each resource used); learn.microsoft.com/azure/developer/terraform (state in Azure Storage) |
| Pricing | Azure Retail Prices API + azure.microsoft.com/pricing pages |

Step 0 results (2026-12-05), with sources, statuses and open items: [reference/verified-facts.md](reference/verified-facts.md). Open items marked ❓ there are confirmed in the phase named next to them.

---

## 10. Validation strategy (offline; I never deploy)

Tools available locally (checked 2026-12-05): Azure CLI 2.91.0, Terraform 1.9.8 (**older than the pinned 1.17**: must be upgraded before `terraform validate` can run), PowerShell 7, Python 3.13, Node, Git, ssh. Not installed: tflint, shellcheck, yamllint (fallbacks: `bash -n`, Python `yaml`/`json` parse if PyYAML is available, otherwise a node YAML parse; record any gap in VALIDATION.md).

| Check | Command |
|---|---|
| Terraform formats and validates | `terraform fmt -check -recursive`; for each root (`persist`, `core`, each optional): `terraform init -backend=false` + `terraform validate` (downloads providers only; no Azure calls) |
| Terraform lint | `tflint --recursive` with the azurerm ruleset (if tflint can be installed; otherwise record the gap) |
| tfvars | Every variable without a default has a value in `lab.tfvars` or is marked `# YOU SUPPLY`; `validation` blocks reject bad input |
| PowerShell | `Invoke-ScriptAnalyzer -Recurse -Severity Warning,Error`; parse every script |
| Bash | `bash -n` on every `.sh`; shellcheck if obtainable |
| cloud-init / JCasC YAML | YAML parse; cloud-init `#cloud-config` header check; size < 64 KB after base64 |
| Sample game | `python -m unittest` and `python tools/build.py` produce a zip plus `build-info.json` |
| Jenkins (Linux/WSL, no Azure) | `tests/jenkins/run-casc-check.sh`: the pinned war and plugins (checksums, no security warnings), JCasC applied strictly, security, job, credentials, agents, declarative validation |
| P4 + Jenkins end to end (disposable Linux/WSL, no Azure) | `tests/integration/run-local-pipeline.sh`: the real `config/` scripts against P4 Server 2026.2 and Jenkins 2.580.3 with throwaway secrets |
| Lessons and docs | `scripts/Test-Docs.ps1`: every relative link resolves; every important lab file is linked by at least one lesson; quoted excerpts match their source; the course map lists every phase folder in order; Mermaid blocks parse (via `@mermaid-js/mermaid-cli` if installable, otherwise a syntax review); no `TODO`/`insert` placeholders except deliberately marked `<<YOU SUPPLY: …>>` values |
| Secrets | Regex scan of the whole repository for keys, passwords, connection strings |

What can't be verified without a subscription, and is listed as such in VALIDATION.md and the tutorial: `terraform plan`/`apply` against real Azure, actual cloud-init runtime behavior, managed identity and Key Vault access from the VMs, the Windows agent, real prices on the learner's agreement, and quotas. (P4 and Jenkins runtime behavior is now exercised locally by the end-to-end test; Azure-specific parts use a test seam that reads secrets from files.)

---

## 11. Out of scope

Kubernetes, microservices, multi-region or replicas (P4 edge/commit servers are mentioned only as concepts), enterprise landing zones, real game engines (Unreal/Unity), any action against the user's Azure subscription, purchasing licenses.

---

## 12. Build plan (living checklist)

Status legend: `[ ]` not started · `[~]` in progress · `[x]` done · `[!]` blocked (see notes). Update the **Progress log** at the bottom with each change.

### Step 0 — Re-verify facts (gate for everything else)
- [x] 0.1 Fetch the AZ-104 study guide; record the "skills as of" date, domains, weights, and objective text → `reference/az104-coverage.md` skeleton (April 17, 2026 outline; 82 objectives)
- [x] 0.2 Confirm the P4 Server current GA version, apt repo, package name, configure script, and free-tier terms (2026.2, `p4-server`, `configure-p4d.sh`; operator/service users need no license, per the 2024.2 admin guide; cross-check on 2026.2 in phase 7)
- [x] 0.3 Confirm the Jenkins LTS version, Java requirement, and plugin IDs/versions (p4, configuration-as-code, job-dsl, workflow-aggregator, ssh-slaves, azure-keyvault, audit-trail) (2.580.3, Java 21)
- [x] 0.4 Confirm VM size availability in eastus2, Ubuntu 24.04 and Windows Server image URNs, current Terraform CLI and azurerm versions, and the azurerm resource for each Azure service. Done: Terraform 1.17.3, azurerm 5.16.0 (5.x breaking changes recorded), resource names confirmed; Basv2 quota is 0, so the lab uses Standard_B2s; image URNs and B2s encryption-at-host support confirmed in Step 3.
- [x] 0.5 Confirm default outbound access behavior, Bastion SKU capabilities, JIT/Defender requirement, Backup soft-delete behavior, KV/LAW soft delete (auto-shutdown deallocation still ❓ → phase 5)
- [x] 0.6 Pull prices via the Retail Prices API → `reference/pricing-snapshot.json` (dated), using `scripts/Update-PricingSnapshot.ps1`

### Step 1 — Repository skeleton and tooling
- [x] 1.1 Create the repository tree (`phases/`, `reference/`, `answers/`, lab folders), README course-map skeleton, PROGRESS.md template, .gitignore (`.terraform/`, `*.tfstate*`, `tfplan`), .tflint.hcl
- [x] 1.4 `Initialize-TfState.ps1` (idempotent state RG + storage + container, Entra auth, versioning)
- [x] 1.2 `Test-Preflight.ps1` (tools, versions, login, providers, quota, SKU availability)
- [x] 1.3 `scripts/Test-Docs.ps1` (links, orphan files, excerpt drift, placeholders) — built early so each lesson is checked as it lands

### Step 2 — Terraform: persist stack and governance
- [x] 2.1 `terraform/persist/` (versions, azurerm backend, providers with `features {}` soft-delete settings, variables with validation)
- [x] 2.2 Persist RG + storage account (containers, lifecycle, blob soft delete, firewall, `shared_access_key_enabled = false`) + `CanNotDelete` lock + `prevent_destroy` + RG budget + policy assignments (allowed locations, allowed VM SKUs, require/inherit tag)
- [x] 2.3 `fmt` / `validate` / tflint clean; `.terraform.lock.hcl` generated (hashes for windows_amd64, linux_amd64, darwin_arm64); mocked `terraform test` suite; `tests/Terraform.Tests.ps1` runs all of it under Pester

### Step 3 — Terraform: core stack
- [x] 3.1 `governance.tf` (core RG, tags, allowed locations + **allowed VM sizes** + inherit-tag policies, budget). **Network moved to persist** (`persist/network.tf`: VNet, private subnets with Storage and KeyVault service endpoints, NSGs with role-to-role ASG rules and an explicit deny of other VNet traffic, ASGs). Reason: the storage VNet rule lives in persist and must keep naming existing subnets; storage IP rules don't apply to same-region traffic; all of it is free. Public IPs stay in core (per VM, in the module)
- [x] 3.2 `dns.tf`, `keyvault.tf` (RBAC mode, no secret resources), `monitoring.tf` (LAW with daily cap, DCRs, action group, alerts, diagnostic settings)
- [x] 3.3 `modules/linux-vm` (cloud-init via `file()` of `cloud-init/*.yaml` baselines (no templating needed yet), trusted launch, optional encryption at host, MI, AMA extension, DCR association, auto-shutdown); `modules/windows-vm` (behind `count = var.deploy_windows_agent ? 1 : 0`)
- [x] 3.4 `rbac.tf`: container-scoped Storage Blob Data Contributor (P4 → p4-backups; agents → artifacts, build-metadata), vault-scoped Key Vault Secrets User (P4, Jenkins), learner Key Vault Secrets Officer + Storage Blob Data Reader. Firewall question settled: **subnet service endpoints + VNet rules** (learner's choice; also the only option that works, see verified-facts)
- [x] 3.5 `vms.tf`, `outputs.tf`, `lab.tfvars`, `local.auto.tfvars.example`
- [ ] 3.6 Optional root configs (backup vault, bastion developer, peering, files share, custom role), each with its own state key and destroy steps — **deferred to a separate PR** so the core stack can be reviewed on its own
- [x] 3.7 `fmt` / `validate` / tflint clean for every root; lock files committed (3 platforms); mocked `terraform test`: persist 5 runs, core 5 runs

### Step 4 — Workstation scripts
- [x] 4.1 `New-LabSecrets.ps1`, `Rotate-LabSecrets.ps1`: CSPRNG passwords and an ed25519 agent key, written with Key Vault's REST API (never echoed, never on a command line; the SSH key exists on disk only inside ssh-keygen's temp folder, deleted in `finally`). Create-if-missing; rotation writes a new version and prints where to apply it. Secret catalog in `Get-LabSecretCatalog`. The Jenkins API token is stored in Step 7 (only Jenkins can create it).
- [x] 4.2 `Deploy-Lab.ps1` (preflight → state bootstrap → personal values into `local.auto.tfvars` → per stack: init → fmt -check → validate → `plan -out` → confirm → apply → re-plan must show no changes → secrets with retry while the role propagates → health). **The "configure" step is added in Steps 5 and 7** when the P4 and Jenkins configuration exists.
- [x] 4.3 `Update-AccessIp.ps1` (writes the new IP to both stacks' tfvars and applies through the same reviewed plan; only deployed stacks)
- [x] 4.4 `Remove-Lab.ps1` (Session = destroy optional stacks then core; Full = also delete any remaining `rg-p4lab-*` after removing its locks, purge soft-deleted `kv-p4lab-*`, delete the state RG and the backend file; then the zero check; falls back to group deletion when Terraform can't run)
- [x] 4.5 `Test-NoBillableResources.ps1` (two Resource Graph queries; a `union` returned unrelated rows), `Test-Exposure.ps1` (rule logic in `Get-LabNsgRuleFinding`), `Test-LabHealth.ps1` (persist, access IP, VMs, secrets, SSH, cloud-init, exposure; later steps add P4 and Jenkins checks), `Get-LabCostEstimate.ps1` (looks the VM price up by ARM SKU, so a different `vm_size` works)
- [x] 4.6 PSScriptAnalyzer clean; 66 Pester tests (names agree with Terraform, tfvars escaping, password strength, catalog vs `-Name`, NSG policy cases, cost math, script conventions such as `SupportsShouldProcess` and no `-auto-approve`)

### Step 5 — Perforce configuration as code
- [x] 5.1 `cloud-init/p4.yaml` (disk mount by LUN, packages incl. python3 for the trigger; no secrets). Users are created by `install-p4d.sh`, not cloud-init.
- [x] 5.2 `install-p4d.sh` (idempotent; signing-key fingerprint checked before trusting the repo; pinned `p4-server`, held; non-Unicode and case-sensitive by default (C17); TLS via `p4d -Gc` in a 0700 `P4SSLDIR`; own hardened systemd unit with documented settings only, since `configure-p4d.sh` flags are undocumented; fails fast if `/p4` isn't mounted)
- [x] 5.3 Spec files + `seed-p4.sh`: 4 standard users + operator `op-backup`, groups (ticket timeouts), protections (default "everyone is super" table replaced), configurables read back after setting, stream depot `game` with `//game/main` and `//game/dev`, typemap (`+l` binaries), trigger table. Passwords from Key Vault piped on stdin.
- [x] 5.4 `check-submit.py` (empty description, junk files, case-only collisions at every folder level and inside one changelist) with 8 Python unit tests. **`notify-jenkins.sh` moved to Step 7**, where the Jenkins endpoint and token exist.
- [x] 5.5 `p4-backup.sh` (online checkpoint → tarball without `db.*` → upload with the managed identity → size check → keep 3 local), `p4-restore.sh` (`--list`, `latest --yes`; old P4ROOT kept; `p4d -jr`; `p4 verify`), daily timer. **`Remove-Lab -Mode Session` backs up first** and refuses to destroy if that fails (`-SkipBackup` to override). Admin: `license-report.sh`, `remove-stale-workspaces.sh` (dry run by default), `rotate-p4-password.sh` (sets from Key Vault, proves login with a throwaway ticket file).
- [x] 5.6 `tests/Config.Tests.ps1`: `bash -n`, shebang and LF, spec structure, ≤ 5 standard users, every user has a Key Vault secret, groups and protections name real users, streams after parents, trigger scripts exist, pinned version and key match verified-facts, no password arguments. shellcheck 0.11.0 (`-S warning`) runs when installed and is clean.
- [x] 5.7 Workstation side: `scripts/Invoke-Configure.ps1` (waits for cloud-init, copies `config/p4`, appends Key Vault/storage/FQDN, runs install and seed, prints the TLS fingerprint); `Deploy-Lab.ps1` runs it after secrets; `Test-LabHealth.ps1` checks port 1666, p4d, the backup timer and free-tier usage.

### Step 6 — Sample game
- [x] 6.1 "Lantern Keeper" (original grid puzzle): `src/lantern` (rules, binary `.level` format, BFS solver, CLI), `config/` (+ `loc/en.json`, stored as `text`: see Step 7), `docs/design.md`, `tools/gen_assets.py`. Assets are generated, not committed to Git (`game/assets/` ignored): 2 PNGs (stored-deflate, so no zlib version changes them), 3 WAVs (integer-only waveforms), 3 levels of 1/3/5 MB (seeded Mersenne Twister padding); `tools/asset-manifest.json` holds their hashes.
- [x] 6.2 `tools/build.py`: compile gate (py_compile to a temp dir) → assets checked against the manifest → tests in-process → reproducible zip (sources, stored, sorted, fixed dates, `version.json`) → `build-info.json` (changelist, stream, build number, timestamp, agent, OS, Python, result, failed step, test counts, package hash, `inputs_sha256`). Always writes build-info; exit 1 on failure, no package.
- [x] 6.3 Run locally: 18 game tests pass (every level proven winnable by the solver); asset hashes identical on Windows/Python 3.13 and Linux (WSL)/Python 3.14; **the same changelist built on both gives the same package hash**; compile and test failures produce FAILURE build-info with the right step.
- [x] 6.4 `config/p4/seed-game.sh` (code submitted as dev1, generated assets as artist1, temporary `LineEnd: unix` workspaces deleted afterwards; skipped if `//game/main` has files), run by `Invoke-Configure.ps1`. Typemap gained `.level` and `.bin`. **The lock/shelve/branch/integrate/conflict/label exercise scripts move to Step 9** with the phase 8 lesson they belong to.

### Step 7 — Jenkins configuration as code
- [x] 7.0a Workspaces use `LineEnd: unix` through a `manualSpec` stream workspace (only the manual spec has a line-ending field). Proven end to end: a Jenkins build from Perforce has the same `inputs_sha256` as a local build of the Git checkout.
- [x] 7.0 `config/p4/triggers/notify-jenkins.sh` (`change-commit`; token from Key Vault on curl's stdin; payload unencoded; never fails a submit; logs to syslog) and its line in `specs/triggers.txt`
- [x] 7.1 `install-jenkins.sh` (Jenkins apt key fingerprint checked, `jenkins=2.580.3` held, plugin manager SHA-256 checked, exactly the lock file's plugins, JCasC, systemd drop-in, agent host keys, post-start check); `cloud-init/jenkins.yaml` unchanged (Java 21)
- [x] 7.2 `plugins.txt` as a complete lock file (the 11 chosen plugins pin 69 dependencies; `--latest false` alone picked 5 versions with security advisories). `azure-keyvault` was dropped: unused once secrets come from `fetch-secrets.sh`. `casc/jenkins.yaml`: local admin + `p4-trigger` user, matrix authorization, 0 controller executors, no inbound agent port, SSH agent with known_hosts verification, P4 and SSH credentials, Job DSL. **Secrets: `fetch-secrets.sh` (ExecStartPre, root) reads them from Key Vault with the VM's identity into files on tmpfs, which JCasC reads as `${name}`.** The Azure Key Vault JCasC secret source was not used: its managed-identity behavior wasn't documented and couldn't be tested without Azure; the file source is documented and testable.
- [x] 7.3 `game/Jenkinsfile` (CHANGELIST and AGENT_LABEL parameters, number check, pinned `checkout perforce` with `FilterLatestWithPinImpl`, build with `PYTHONDONTWRITEBYTECODE`, archive, publish in `post { always }` so failures are recorded) and `tools/publish.py` (stdlib upload with the agent's managed identity; 3 unit tests). The job (`jobs/lantern-keeper.groovy`) reads the Jenkinsfile from `//game/main` with a lightweight checkout.
- [x] 7.4 `setup-agent-linux.sh` (jenkins account, key restricted with `from=`, unusable but unlocked password); Windows: `install-agent.ps1` (OpenSSH Server, non-admin jenkins account, JDK 21 and Python 3.13.15 with Authenticode checks) via Azure Run Command with only the public key as parameter, and `casc/windows-agent.yaml`. **The Windows agent is untested** (no Windows VM).
- [x] 7.5 Checks: `tests/jenkins/run-casc-check.sh` (13 checks on the real pinned Jenkins in WSL) and `tests/integration/run-local-pipeline.sh` (17 checks: real P4 2026.2 seeded by the lab scripts, SSH agent, Jenkins, pinned builds, reproducible package, trigger-started build). Pester: plugin lock, JCasC YAML and `${...}` names, trigger p4port matches the credential, credential IDs, parse every `.ps1`. The end-to-end run found and fixed 8 bugs in Steps 5–7 (verified-facts lists them).
- [x] 7.6 Workstation: `Invoke-Configure.ps1` roles p4 → agents → jenkins (copies `config/common` too, appends deployment values, creates the trigger token straight into Key Vault); `Test-LabHealth.ps1` checks Jenkins, agents and the trigger token; `Get-LabKeyVaultSecretValue` (REST read).

### Step 8 — Failure injection and repair (`phases/p14-failure-injection/fNN-*/`: README + inject.ps1 + repair.ps1)
Shared: `faults.sh` (VM-side actions), `FaultLab.ps1` (PowerShell helpers), `Start-LabBuild.ps1`, and an index `README.md`. Each fault folder has a README (break, what you'll see, where to look, evidence, root cause in a `<details>`, repair, verify, explain, prevent) plus `inject.ps1`/`repair.ps1` with `-WhatIf`. The temporary-workspace helpers moved from `seed-game.sh` into `config/p4/lib.sh` so faults can submit as dev1.
- [x] 8.1 `f01-p4-permissions`: the build group's protections removed. Real symptom: Jenkins "P4: Invalid credentials"; `p4 login` as the user says "password invalid or unset" (P4 doesn't reveal "no access"); cause shown by a super user's `p4 protects -u`. Repair: apply `protect.txt`.
- [x] 8.2 `f02-failed-sync`: a build pinned to a changelist that isn't in the stream. **Found a real bug**: `@999999` means "as of", so the pipeline built the head and reported success; the Jenkinsfile now fails when the synced change differs from the requested one. Workspace limit and disk full are described, not injected (they would disturb the whole server).
- [x] 8.3 `f03-compile-failure`: dev1 submits a syntax error to `//game/main` (the job builds main, so the trigger shows the failure); repair with `p4 undo`.
- [x] 8.4 `f04-test-failure`: a scoring change breaks a unit test (548 != 598); repair with `p4 undo`, and the README discusses changing the test instead.
- [x] 8.5 `f05-artifact-upload`: the agent identity's container role deleted outside Terraform; evidence from StorageBlobLogs and the Activity Log; repair by re-applying core (drift). `publish.py` now attempts every upload, so build metadata is still published when the package upload is refused.
- [x] 8.6 `f06-network-access` (NSG source changed; effective rules, IP flow verify; repair `Update-AccessIp -Force`), `f07-identity-keyvault` (Jenkins identity loses Key Vault Secrets User; Jenkins fails at its next restart in ExecStartPre; Key Vault audit log), `f08-storage-soft-delete` (newest build-metadata blob deleted by the agent identity; list with `--include d`, who-deleted from StorageBlobLogs, undelete).
- [x] 8.7 Validation: f01–f04 run for real in `tests/integration/run-local-pipeline.sh` (25 checks; the READMEs quote its output). f05–f08 need Azure and are **untested**. `tests/Phases.Tests.ps1`: structure, README sections, actions exist, parse, analyzer; shellcheck covers `faults.sh`.

### Step 9 — Tutorial content
Delivered in four PRs: 9a (9.1, 9.2, phases 0–3), 9b (phases 4–8), 9c (phases 9–13), 9d (phases 14–18, 9.7, 9.8).
- [x] 9.1 Root `README.md`: status, safety rules, folder table, course map linking each written lesson; `PROGRESS.md` template (unchanged)
- [x] 9.2 `reference/architecture.md` (Mermaid diagram; inventory with the prompt's 8 columns plus Lifecycle), `reference/cost-model.md` (figures from `Get-LabCostEstimate.ps1`, what bills when stopped vs deallocated, final cost checklist), `reference/access-options.md`
- [x] 9.3 `phases/p00`–`p06` lessons + exercises + answers. p00–p03 in 9a; p04–p06 in 9b. p03 covers storage and Key Vault hands-on (the vault moved to persist in 9c-pre); rotation and versions are in p05, where core is first deployed (`Deploy-Lab.ps1 -SkipConfigure`)
- [x] 9.4 `phases/p07`–`p11` lessons + exercises + answers. **9b: p07 and p08** (exercises e01 lock, e02 shelve, e03 populate and copy up, e04 conflict, e05 release stream and label). Every P4 command in p06–p08 was run against P4 Server 2026.2 by `tests/integration/run-local-pipeline.sh --p4-exercises` (24 checks); the lessons quote its output. New workstation scripts: `Install-P4Client.ps1` (p4.exe 2026.2, SHA-256 checked), `Enter-LabP4.ps1` (trust from the fingerprint read over SSH, password from Key Vault on stdin). **9c: p09–p11**, with `Open-LabJenkins.ps1` (UI through an SSH tunnel, admin password on the clipboard for 60 s). Their expected output quotes a fresh end-to-end run (25 checks): build consoles, `build-info.json`, the trigger's syslog lines
- [x] 9.5 `phases/p12`–`p15` lessons + break/fix exercises + answers. **9c: p12 and p13** (p13 quotes the `--backup-restore` run, 18 checks; its optional Azure Backup exercise uses its own resource group because the vault can't be deleted for 14 days). **9d: p14 and p15**, with `Test-LeastPrivilege.ps1` (probes each VM identity's real access from the VM; never prints a secret)
- [x] 9.6 `phases/p16`–`p18` lessons + answers
- [x] 9.7 Remaining `reference/` pages: troubleshooting, security/teardown/rebuild/implementation checklists, review questions, references
- [x] 9.8 `reference/az104-coverage.md` (objective · where practiced · resources · evidence · gaps)

### Step 10 — QA
- [ ] 10.1 `Test-Docs.ps1` clean: no broken links, orphan files, drifted excerpts or placeholders
- [ ] 10.2 Full offline validation suite → `VALIDATION.md`
- [ ] 10.3 Walk through PROMPT.md line by line against the repository (requirements traceability table appended to VALIDATION.md)
- [ ] 10.4 Walk through the acceptance criteria (§8) against the phase lessons
- [ ] 10.5 Final secret scan; final read-through for consistency (names, IPs, ports, versions)

### Progress log

| Date | Step | Change |
|---|---|---|
| 2026-12-05 | — | PROMPT.md evaluated; SPEC.md created; initial fact checks recorded in §9. |
| 2026-12-05 | — | IaC set to **Terraform** (azurerm) throughout: added §1.5 (requirement mapping, remote state, bootstrap, two stacks); updated the repo layout, validation, sources and build steps 0–4. |
| 2026-12-05 | — | Tutorial is a multi-file repository (numbered `phases/` folders with lessons and exercises, `reference/`, `answers/`, `PROGRESS.md`), not one generated Markdown file. Dropped the `TUTORIAL.md` generator; added `Test-Docs.ps1`. |
| 2026-12-05 | 0 | Facts verified → `reference/verified-facts.md`; AZ-104 skeleton → `reference/az104-coverage.md`; `scripts/Update-PricingSnapshot.ps1` + `reference/pricing-snapshot.json`. Changes from verification: azurerm 5.x (not 4.x), Terraform 1.17, P4 Server 2026.2 via `p4-server`, Jenkins 2.580.3, C17 revised to a non-Unicode, case-sensitive server, 1,000-file over-limit behavior confirmed. 0.4 partly left for Step 3. |
| 2026-12-05 | 0 | Learner supplied the 2024.2 admin guide: operator and service users need no license. C9 now plans an operator user `op-backup` for backup automation; `svc-jenkins` stays a standard user. |
| 2026-12-05 | 1 | Repository skeleton (`.gitattributes`, `.gitignore`, `.tflint.hcl`, folder READMEs, root `README.md` course map, `PROGRESS.md`); `scripts/lib/LabCommon.ps1`, `scripts/Test-Preflight.ps1`, `scripts/Initialize-TfState.ps1`, `scripts/Test-Docs.ps1`; 18 Pester tests in `tests/`. Preflight on the author's subscription found Basv2 vCPU quota = 0 in eastus2 (see verified-facts); B2s fallback prices added to the snapshot. `Initialize-TfState.ps1` was dry-run (`-WhatIf`) only; nothing was created in Azure. |
| 2026-12-05 | 2 | `terraform/persist/` stack: RG, hardened storage account (Entra only, firewall Deny + workstation IP, soft delete 7 days), three private containers, lifecycle (artifacts 14d, metadata 90d, backups cool at 7d and delete at 30d), `CanNotDelete` lock **on the storage account** (not the RG, so group-scoped policy and role assignments stay editable), `prevent_destroy`, RG budget (80% actual, 100% forecast), allowed-locations policy, inherit-tag policies (project, environment) with Tag Contributor for their identities. Personal values in gitignored `local.auto.tfvars`; subscription from `ARM_SUBSCRIPTION_ID`. Validated: fmt, validate (azurerm 5.16 schema), tflint, 4 mocked `terraform test` runs, built-in policy names checked live (read-only). Nothing deployed. |
| 2026-12-05 | 3 | `terraform/core/` stack and `modules/linux-vm`, `modules/windows-vm`; baseline `cloud-init/*.yaml`. Network foundation moved into persist so the storage firewall's VNet rules always reference existing subnets (storage IP rules don't cover same-region traffic; the network is free). Core finds persist resources by deterministic name. Validated offline: fmt, validate, tflint, 10 mocked `terraform test` runs, 31 Pester tests. Image URNs and B2s capabilities checked live (read-only). 3.6 deferred. Nothing deployed. |
| 2026-12-06 | 4 | Workstation scripts: `Deploy-Lab`, `Remove-Lab`, `Update-AccessIp`, `New-LabSecrets`, `Rotate-LabSecrets`, `Test-LabHealth`, `Test-Exposure`, `Test-NoBillableResources`, `Get-LabCostEstimate`, with their shared helpers in `LabCommon.ps1` (names computed like Terraform, so teardown works without state). Fixed leftovers from the B2s switch (preflight default, pricing roles, README, SPEC §1.4, coverage row for encryption at host is now Optional). Pricing script retries HTTP 429. Read-only smoke runs against the author's subscription: `Test-NoBillableResources` (clean), `Test-Exposure`, `Test-LabHealth`, `Remove-Lab -Mode Full -WhatIf`. Deploy, teardown and secret writes were not run. Nothing deployed. |
| 2026-12-06 | 5 | P4 Server configuration as code in `config/p4` (install, seed, specs, submit trigger, backup/restore with timer, admin scripts) and `scripts/Invoke-Configure.ps1`; Deploy-Lab configures P4, Remove-Lab backs up before a session teardown, Test-LabHealth checks P4. P4 2026.2 admin guide read for SSL, security levels, protections, triggers, typemap modifiers, journals and passwords (verified-facts); `configure-p4d.sh` dropped because its flags are undocumented; unconfirmed items listed in verified-facts and checked by the scripts at run time. 104 Pester tests pass (including shellcheck 0.11.0 at warning level, which found two `ls | grep` pipelines, an unused loop variable and an unfollowable `source`, all fixed) plus 8 Python unit tests. Nothing deployed and no P4 server run: the scripts are untested against a live server. |
| 2026-12-06 | 6 | Sample game "Lantern Keeper" in `game/` with deterministic asset generator, reproducible `build.py`, 18 unit tests, and `seed-game.sh` import (code as dev1, assets as artist1). Verified locally: identical asset and package hashes on Windows (Python 3.13) and Linux/WSL (Python 3.14). SPEC §3 stream and group names aligned with what Step 5 built. Unmerged step-1 branch reviewed: its unique notes carried over, branch deleted. P4 import untested against a live server. |
| 2026-12-06 | 7 | Jenkins configuration as code (`config/jenkins`, `config/windows-agent`, `config/common`, `game/Jenkinsfile`, `game/tools/publish.py`, P4 `notify-jenkins.sh`) and Invoke-Configure roles for agents and Jenkins. With the learner's WSL distro: Jenkins 2.580.3 and its plugins checked (13 checks), then an end-to-end run against a real P4 Server 2026.2 seeded by the lab's own scripts (17 checks). That run found 8 bugs no offline check could (P4 bootstrap order at security 4, expired super-set passwords, missing `ParentView`, configurable read-back format, credential host:port, utf8 BOM breaking JSON, unencoded trigger payload, polling reusing the pin), all fixed; and resolved most of the ❓ P4 facts. Plugins became a full lock file after `--latest false` picked 5 vulnerable dependency versions. Nothing deployed to Azure; the Windows agent is untested. |
| 2026-12-06 | 8 | Eight failure exercises in `phases/p14-failure-injection` (P4 permissions, failed sync, compile, test, artifact upload, network, identity, storage), with shared `faults.sh`/`FaultLab.ps1`. f01–f04 run against real P4 and Jenkins in the end-to-end test (25 checks), so their READMEs quote real output. That found a pipeline bug (a pinned build of a changelist outside the stream built the head) and showed P4 hides "no access" behind "password invalid". `publish.py` now publishes build metadata even when the package upload fails. Local merged branches deleted. f05–f08 need Azure: untested. |
| 2026-12-06 | 9a | Root README course map and status; `reference/architecture.md`, `cost-model.md`, `access-options.md`; lessons and answers for phases 0–3 (14-part template, predict/break/explain steps, ⚠️ SECURITY notes). VM state billing and static public IP billing checked against Microsoft's pages (verified-facts). Phase 3 scope changed: Key Vault hands-on moves to phase 5. |
| 2026-12-06 | 9b | Lessons and answers for phases 4–8, phase 8 exercises e01–e05, `Install-P4Client.ps1`, `Enter-LabP4.ps1`, and `--p4-exercises` mode for the end-to-end test. Running the exercises against a real server found two more bugs: the artists' `=write` exclusion still let them open code (now a plain exclusion: no access to `src/`), and imported files arrived as `text+x` (seed-game now sets modes). Test-LabHealth reports P4 as not installed (WARN) instead of FAIL before phase 6. |
| 2026-12-06 | 9c-pre | Sessions resume where they ended (C19). Key Vault moved from core to persist (`git mv`; core reads it with a data source; learner Secrets Officer grant moved with it; `workstation_ip` is now persist-only, so `Update-AccessIp` applies persist only). `p4-backup.sh` gained `--output` and `--as`; `p4-restore.sh` gained `--from-file` and `--if-new-server`; `seed-game.sh` writes the data marker; `Invoke-Configure.ps1` restores on a new server and revalidates the trigger token. New `tests/integration/run-local-pipeline.sh --backup-restore` (18 checks): backup, a later submit, an empty server, restore, logins with the same passwords, re-run and re-seed are no-ops. It settled three ❓: the operator user can checkpoint (backups now run as `op-backup`), checkpoint names are `p4lab.ckp.N`, and p4d stops cleanly on SIGTERM. The end-to-end harness now runs p4d through the lab's own systemd unit. Lessons p00, p02–p06, architecture, verified facts updated. |
| 2026-12-06 | 9c | Lessons and answers for phases 9–13 (Jenkins, pipeline, artifacts and provenance, monitoring, backup and DR) and `scripts/Open-LabJenkins.ps1`. Fresh end-to-end (25 checks) and backup/restore (18 checks) runs supply the quoted output. Decisions: no scheduled polling (manual fallback, explained in phase 10); the P4 server log isn't collected by Log Analytics (dropped from §1.5, listed as a gap). Azure Backup and incremental snapshot facts checked on Microsoft Learn (verified-facts). Every `az` command in the new lessons was checked against `az … --help` (CLI 2.91.0); none was run against Azure. |
| 2026-12-06 | 9d | Lessons and answers for phases 14–18; `Test-LeastPrivilege.ps1` with `probe-secret` and `probe-blob-write` in `faults.sh`; reference pages (troubleshooting, security, teardown, rebuild and implementation checklists, review questions, references); the AZ-104 matrix filled from the written lessons (82 objectives: 27 Core, 12 Partial, 5 Optional, 38 Gap; the unwritten optional exercises from 3.6 count as gaps). `Remove-Lab.ps1 -Mode Full` now carries on past a group it can't delete (phase 13's Recovery Services vault) so the purge and state steps still run. Verified: a P4 password rotation done the lab's way invalidates the user's tickets (WSL, P4 Server 2026.2); resource lock semantics; Network Watcher auto-enablement; Cost Management latency is up to 72 hours on pay-as-you-go (cost model and p00 answer corrected). |
