# Architecture

What the lab builds, why each piece is there, what it costs, and when it's deleted. Lessons link here instead of repeating it.

## Diagram

```mermaid
flowchart LR
  ws["Your workstation<br/>PowerShell 7, Terraform, az, p4, ssh"]

  subgraph state["rg-p4lab-tfstate (persistent, deleted only by Full teardown)"]
    tfsa[("stp4labtf…<br/>Terraform state<br/>versioning on")]
  end

  subgraph persist["rg-p4lab-persist-lab (persistent between sessions)"]
    sa[("stp4lablab…<br/>p4-backups · artifacts · build-metadata<br/>firewall: Deny by default")]
    lock["Delete lock on the storage account"]
    kv["kv-p4lab-lab-…<br/>Key Vault (RBAC)"]
    subgraph vnet["vnet-p4lab-lab 10.40.0.0/16"]
      subgraph snetp4["snet-p4 10.40.1.0/24 · nsg-p4lab-p4"]
        p4vm["vm-p4-01<br/>P4 Server ssl:1666<br/>data disk /p4"]
      end
      subgraph snetbuild["snet-build 10.40.2.0/24 · nsg-p4lab-build"]
        jk["vm-jenkins-01<br/>Jenkins :8080 (no public rule)"]
        ag["vm-agent-lx-01<br/>Linux agent (no public IP rule)"]
        agw["vm-agent-win-01<br/>Windows agent (optional)"]
      end
    end
    gov["Budget · Policy: allowed locations, inherit tags"]
  end

  subgraph core["rg-p4lab-core-lab (deleted at the end of every session)"]
    law["log-p4lab-lab<br/>Log Analytics"]
    dns["p4lab.internal<br/>Private DNS"]
    alerts["Alerts · action group · budget · policy: VM sizes"]
  end

  ws -- "SSH 22, P4 1666<br/>your /32 only (NSG)" --> p4vm
  ws -- "SSH 22 + tunnel to 8080<br/>your /32 only" --> jk
  ws -- "az / Terraform<br/>your IP in the firewalls" --> sa
  ws --> tfsa
  p4vm -- "change-commit trigger :8080" --> jk
  jk -- "SSH 22 (agents' ASG)" --> ag
  jk -. "SSH 22" .-> agw
  ag -- "sync ssl:1666" --> p4vm
  jk -- "Jenkinsfile, polling :1666" --> p4vm
  ag -- "upload, managed identity<br/>service endpoint" --> sa
  p4vm -- "backups, managed identity" --> sa
  p4vm -- "secrets, managed identity" --> kv
  jk -- "secrets, managed identity" --> kv
  p4vm & jk & ag -. "Azure Monitor Agent" .-> law
  kv -. "audit logs" .-> law
  sa -. "blob logs" .-> law
```

The three VMs are drawn inside the persist network because their subnets live there: the VNet, subnets, NSGs and ASGs are free, and the storage firewall's VNet rules need the subnets to exist even between sessions ([why](verified-facts.md#azure-behavior)). The VMs themselves, their disks, NICs and public IPs belong to the core resource group and are deleted with it.

## Resource inventory

Lifecycle: **Core** is part of the main path; **Optional** is an exercise with its own teardown. **Session** resources are deleted by `Remove-Lab.ps1 -Mode Session` at the end of every session; **Persistent** ones survive it; **Full** means only `-Mode Full` deletes them.

| Resource name | Azure service | Purpose | SKU or size | Network exposure | Identity used | Cost driver | AZ-104 objective | Lifecycle |
|---|---|---|---|---|---|---|---|---|
| `rg-p4lab-tfstate` | Resource group | Holds Terraform's remote state | — | — | — | free | Manage resource groups | Core · Full |
| `stp4labtf<suffix>` | Storage account (Blob) | Terraform state, with versioning and 7-day soft delete | Standard LRS, Hot | Public endpoint; Entra ID only, no shared keys | You (Storage Blob Data Contributor) | GB stored (kilobytes) | Create and configure storage accounts; blob versioning | Core · Full |
| `rg-p4lab-persist-lab` | Resource group | Everything that survives a session | — | — | — | free | Manage resource groups; tags | Core · Persistent |
| `stp4lablab<suffix>` | Storage account (Blob) | P4 backups, build artifacts, build metadata; lifecycle rules; soft delete | Standard LRS, Hot | Firewall Deny; allows your IP and the two lab subnets (service endpoints) | VMs' managed identities, by container | GB stored, operations | Storage firewalls and VNets; soft delete; lifecycle; containers | Core · Persistent |
| `lock-p4lab-persist-storage` | Management lock | Stops anyone deleting the backups by accident | CanNotDelete | — | — | free | Configure resource locks | Core · Persistent |
| `budget-p4lab-persist-lab` | Cost Management budget | Emails at 80% actual and 100% forecast | $2 / month | — | — | free | Manage costs with budgets | Core · Persistent |
| `p4lab-allowed-locations`, `p4lab-inherit-project`, `p4lab-inherit-environment` | Azure Policy assignments | Keep resources in one region; copy tags from the group | built-in definitions | — | The inherit-tag assignments' own identities (Tag Contributor on the group) | free | Implement and manage Azure Policy; tags | Core · Persistent |
| `vnet-p4lab-lab`, `snet-p4`, `snet-build` | Virtual network, subnets | Private network; subnets are private (no default outbound) with Storage and Key Vault service endpoints | 10.40.0.0/16 | Private | — | free | Virtual networks and subnets; service endpoints | Core · Persistent |
| `nsg-p4lab-p4`, `nsg-p4lab-build` | Network security groups | Allow only your /32 to SSH and P4, and role-to-role traffic inside; deny the rest | — | Rules for your public /32 only | — | free | Create and configure NSGs | Core · Persistent |
| `asg-p4lab-p4`, `asg-p4lab-jenkins`, `asg-p4lab-agents` | Application security groups | Name roles in NSG rules instead of IP addresses | — | — | — | free | Configure ASGs | Core · Persistent |
| `kv-p4lab-lab-<suffix>` | Key Vault | Every lab secret, kept between sessions so a restored P4 Server finds the same passwords; RBAC mode; 7-day soft delete, purged by a full teardown | Standard | Firewall Deny; allows your IP and the lab subnets | You (Secrets Officer); P4 and Jenkins identities (Secrets User, assigned by core each session) | Operations only, no standing charge | Key Vault; RBAC at resource scope | Core · Persistent |
| `rg-p4lab-core-lab` | Resource group | Everything that is rebuilt each session | — | — | — | free | Manage resource groups | Core · Session |
| `vm-p4-01` | Virtual machine | P4 Server 2026.2, TLS on 1666 | Standard_B2s, Ubuntu 24.04, trusted launch | Public IP; NSG allows SSH and 1666 from your /32 | System-assigned managed identity (backups container, Key Vault) | Compute hours | Create a VM; VM sizes; managed identities | Core · Session |
| `datadisk-vm-p4-01-lun0` | Managed disk | `/p4`: P4 root, journal, checkpoints, logs | Standard SSD E4, 32 GiB | — | — | Disk-month, even while the VM is stopped | Manage VM disks | Core · Session |
| `vm-jenkins-01` | Virtual machine | Jenkins 2.580.3 controller (no builds on it) | Standard_B2s | Public IP; NSG allows only SSH from your /32. 8080 only inside the VNet | System-assigned managed identity (Key Vault) | Compute hours | Create a VM; managed identities | Core · Session |
| `vm-agent-lx-01` | Virtual machine | Linux build agent | Standard_B2s | Public IP for outbound only: no inbound rule from the internet | System-assigned managed identity (artifacts, build-metadata) | Compute hours | Create a VM | Core · Session |
| `vm-agent-win-01` | Virtual machine | Windows build agent | Standard_B2s, Windows Server 2025 | Public IP for outbound only | System-assigned managed identity | Compute hours, Windows license included | Create a VM | Optional · Session |
| `pip-vm-*` | Public IP addresses | Your inbound path (P4, Jenkins) and every VM's explicit outbound | Standard, static | Each VM's address; NSGs decide what reaches it | — | Hourly while it exists, attached or not | Public IP addresses | Core · Session |
| `osdisk-vm-*` | Managed disks | OS disks | Standard SSD E4, 32 GiB | — | — | Disk-month | Manage VM disks | Core · Session |
| `nic-vm-*` | Network interfaces | Private IP, ASG membership | — | — | — | free | Network interfaces | Core · Session |
| shutdown schedules | DevTest Labs schedules | Stop the VMs at 22:00 UTC if you forget | — | — | — | free | VM maintenance | Core · Session |
| `p4lab.internal` | Private DNS zone | `vm-p4-01.p4lab.internal` and friends; VMs register themselves | — | Private | — | Per zone, per month | Configure private DNS zones | Core · Session |
| `log-p4lab-lab` | Log Analytics workspace | Syslog, performance, Key Vault and Storage logs | PerGB2018 (pay as you go), 30-day retention, 0.5 GB/day cap | — | — | GB ingested | Log Analytics; queries | Core · Session |
| `dcr-p4lab-linux-lab` (+ `-windows-`) | Data collection rules | What the Azure Monitor Agent collects | — | — | — | free (ingestion is billed in the workspace) | Configure monitoring | Core · Session |
| `ag-p4lab-lab`, `alert-p4lab-vm-cpu`, `alert-p4lab-lock-deleted` | Action group, metric alert, Activity Log alert | Email you on high CPU or when the backup lock is deleted | — | — | — | free at this scale | Alerts and action groups | Core · Session |
| `diag-to-law`, `diag-to-law-core` | Diagnostic settings | Key Vault audit log; blob reads, writes, deletes | — | — | — | Ingestion | Diagnostic settings | Core · Session |
| `budget-p4lab-core-lab`, `p4lab-allowed-vm-sizes`, … | Budget, policy | Core's own budget ($20) and an allowed-VM-sizes policy | — | — | — | free | Budgets; Azure Policy | Core · Session |
| VM role assignments | Azure RBAC | Each identity gets one data role on one container or the vault | built-in roles | — | — | free | Assign roles at different scopes | Core · Session |

The Terraform that defines each: [`terraform/persist/`](../terraform/persist/main.tf), [`terraform/persist/network.tf`](../terraform/persist/network.tf), [`terraform/core/`](../terraform/core/main.tf), and the VM modules [`linux-vm`](../terraform/modules/linux-vm/main.tf) and [`windows-vm`](../terraform/modules/windows-vm/main.tf). The state account is the one thing Terraform doesn't create: [`scripts/Initialize-TfState.ps1`](../scripts/Initialize-TfState.ps1) does, with the Azure CLI, because Terraform can't store its state in an account it hasn't created yet.

## What runs where

| VM | Software (configured by) | Talks to |
|---|---|---|
| `vm-p4-01` | P4 Server, submit and notify triggers, daily backup timer ([`config/p4`](../config/p4/install-p4d.sh)) | Key Vault (passwords), storage (backups), Jenkins (trigger) |
| `vm-jenkins-01` | Jenkins, plugins, configuration as code ([`config/jenkins`](../config/jenkins/install-jenkins.sh)) | Key Vault (its secrets), P4 (Jenkinsfile, polling), agents (SSH) |
| `vm-agent-lx-01` | `jenkins` account, Java 21, Python 3 ([`setup-agent-linux.sh`](../config/jenkins/setup-agent-linux.sh)) | P4 (sync), storage (artifacts, metadata) |

## Choices worth knowing

- **Two Terraform stacks.** `persist` holds what must survive (backups, the network skeleton, the Key Vault); `core` holds everything billed by the hour. A session teardown destroys only core. [Cost model](cost-model.md) has the numbers.
- **Each session picks up where the last one ended.** `Remove-Lab.ps1 -Mode Session` backs up P4 before deleting the VM. The next session's `Invoke-Configure.ps1` finds an empty server and restores the newest backup onto it ([`p4-restore.sh`](../config/p4/backup/p4-restore.sh) `latest --if-new-server`); the vault, kept in persist, still holds the passwords that backup expects. Jenkins is rebuilt from configuration as code, so its build history starts again, but the artifacts and build metadata stay in storage. The Jenkins trigger token is tested against the new Jenkins and recreated only if it's refused. `Invoke-Configure.ps1 -FreshP4` skips the restore.
- **Public IPs with a /32 allowlist** for access, chosen over Bastion, VPN and just-in-time access on cost and simplicity. [Access options](access-options.md) compares them.
- **No secret in Terraform.** Terraform creates the vault and its role assignments; [`scripts/New-LabSecrets.ps1`](../scripts/New-LabSecrets.ps1) generates the values and writes them straight to Key Vault. The one exception is the optional Windows agent's local administrator password, which Windows requires at creation.
- **Managed identities everywhere.** No VM holds a key or a SAS token: each asks the instance metadata service for a token for its own identity, and that identity has one data role on one container or the vault.
