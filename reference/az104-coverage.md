# AZ-104 coverage matrix

Every objective in the **AZ-104 skills outline as of April 17, 2026** ([study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/az-104), checked 2026-12-05), where this lab practises it, the resources involved, the evidence to keep in your [`PROGRESS.md`](../PROGRESS.md), and what's left to study. [Phase 18](../phases/p18-az104-review/LESSON.md) walks you through it.

How to read it:

- **Core:** practised in the main lab path, hands-on.
- **Optional:** a marked optional exercise with its own teardown.
- **Partial:** touched or explained, but not the whole skill. The "Remaining gap" column says what's missing.
- **Gap:** this lab doesn't cover it. Use the study guide's Learn modules or a separate lab.

Phase links go to the lesson; the section number (8.x) is in the lesson's Commands section. If Microsoft publishes a newer outline, compare it with the date above before trusting this page (phase 18, 8.1).

---

## Manage Azure identities and governance (20–25%)

### Manage Microsoft Entra users and groups

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create users and groups | Optional | [p02](../phases/p02-identity-and-governance/LESSON.md) 8.7: an Entra group | Entra group | `az ad group show -g p4lab-operators` | Creating users; dynamic groups |
| Manage user and group properties | Optional | [p02](../phases/p02-identity-and-governance/LESSON.md) 8.7: membership, a role for the group | Entra group | `az ad group member list` | Owners, user properties, bulk operations |
| Manage licenses in Microsoft Entra ID | Gap | — | — | — | All |
| Manage external users | Gap | — | — | — | All |
| Configure self-service password reset (SSPR) | Gap | — | — | — | All |

### Manage access to Azure resources

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Manage built-in Azure roles | Core | [p01](../phases/p01-tooling-and-state/LESSON.md), [p03](../phases/p03-storage-and-secrets/LESSON.md) 8.2–8.3, [p05](../phases/p05-p4-server-vm/LESSON.md), [p11](../phases/p11-artifacts-and-provenance/LESSON.md), [p15](../phases/p15-security-review/LESSON.md) 8.2 | Role assignments | Why Owner can't read blobs (p03 8.2); the role table from p15 8.2 | Custom roles (not in the outline, but often asked) |
| Assign roles at different scopes | Core | [p02](../phases/p02-identity-and-governance/LESSON.md) (group), [p03](../phases/p03-storage-and-secrets/LESSON.md) 8.3 (container), [p05](../phases/p05-p4-server-vm/LESSON.md) (vault), [p15](../phases/p15-security-review/LESSON.md) | Role assignments | The scope of each assignment in p15 8.2 | Management group scope |
| Interpret access assignments | Core | [p14](../phases/p14-failure-injection/LESSON.md) f05, f07; [p15](../phases/p15-security-review/LESSON.md) 8.2–8.3 | Role assignments | `Test-LeastPrivilege.ps1`: 0 unexpected | — |

### Manage Azure subscriptions and governance

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Implement and manage Azure Policy | Core | [p02](../phases/p02-identity-and-governance/LESSON.md) 8.4, [p05](../phases/p05-p4-server-vm/LESSON.md) 8.7, [p15](../phases/p15-security-review/LESSON.md) 8.4 | Policy assignments (Deny, Modify) | `RequestDisallowedByPolicy` from p05 8.7; compliance in p15 8.4 | Custom policy definitions, initiatives, remediation tasks |
| Configure resource locks | Core | [p02](../phases/p02-identity-and-governance/LESSON.md) 8.5, [p16](../phases/p16-teardown/LESSON.md) 8.3–8.4 | Management lock | `ScopeLocked` from p02 8.5 | Read-only locks |
| Apply and manage tags on resources | Core | [p02](../phases/p02-identity-and-governance/LESSON.md) | Tags, inherit-tag policy | A resource with the inherited tag | — |
| Manage resource groups | Core | [p00](../phases/p00-orientation/LESSON.md), [p01](../phases/p01-tooling-and-state/LESSON.md), [p02](../phases/p02-identity-and-governance/LESSON.md), [p16](../phases/p16-teardown/LESSON.md) | Resource groups | Three groups and their lifetimes; the full teardown | Moving resources between groups |
| Manage subscriptions | Partial | [p01](../phases/p01-tooling-and-state/LESSON.md) (providers, quotas, VM size availability) | Subscription | `Test-Preflight.ps1` output | Transferring, renaming, subscription policies |
| Manage costs by using alerts, budgets, and Azure Advisor recommendations | Core | [p00](../phases/p00-orientation/LESSON.md), [p02](../phases/p02-identity-and-governance/LESSON.md) (budgets), [p12](../phases/p12-monitoring/LESSON.md) (alerts), [p16](../phases/p16-teardown/LESSON.md) 8.1 (Advisor), 8.6 (Cost analysis) | Budgets, action group | Your course total from p16 8.6 | Advisor needs days of usage: a lab may get no recommendations |
| Configure management groups | Gap | — | — | — | All |

## Implement and manage storage (15–20%)

### Configure access to storage

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Configure Azure Storage firewalls and virtual networks | Core | [p03](../phases/p03-storage-and-secrets/LESSON.md) 8.5, [p11](../phases/p11-artifacts-and-provenance/LESSON.md), [p15](../phases/p15-security-review/LESSON.md) | Storage account, service endpoints | The 403 after an IP change, and `Update-AccessIp.ps1` fixing it | Resource instance rules, private endpoints |
| Create and use shared access signature (SAS) tokens | Optional | [p11](../phases/p11-artifacts-and-provenance/LESSON.md) 8.6: a user delegation SAS | Storage account | The SAS URL's expiry (not the URL itself) | Account and service SAS (need shared keys, which the lab disables) |
| Configure stored access policies | Gap | Needs a service SAS signed with an account key; the lab disables shared keys | — | — | All |
| Manage access keys | Partial | [p01](../phases/p01-tooling-and-state/LESSON.md), [p03](../phases/p03-storage-and-secrets/LESSON.md) (shared keys disabled, and why) | Storage accounts | `allowSharedKeyAccess: false` | Rotating keys, Key Vault-managed keys |
| Configure identity-based access for Azure Files | Gap | — | — | — | All |

### Configure and manage storage accounts

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create and configure storage accounts | Core | [p01](../phases/p01-tooling-and-state/LESSON.md) (state, by the CLI), [p03](../phases/p03-storage-and-secrets/LESSON.md) (persist, by Terraform) | Storage accounts | The settings from p01 and p03 8.1 | Premium and other account kinds |
| Configure Azure Storage redundancy | Partial | [p03](../phases/p03-storage-and-secrets/LESSON.md), [p15](../phases/p15-security-review/LESSON.md) finding 6 (LRS chosen, alternatives compared) | Storage account | Your reasoning for LRS | Changing redundancy; GRS/RA-GRS failover |
| Configure object replication | Gap | — | — | — | All |
| Configure storage account encryption | Partial | [p03](../phases/p03-storage-and-secrets/LESSON.md) (encryption at rest explained) | Storage account | — | Customer-managed keys, infrastructure encryption |
| Manage data by using Azure Storage Explorer and AzCopy | Partial | [p11](../phases/p11-artifacts-and-provenance/LESSON.md), [p13](../phases/p13-backup-and-dr/LESSON.md): `az storage blob` with Entra auth; the VMs upload through the REST API | Storage account | Downloads in p11 8.2 | AzCopy and Storage Explorer themselves |

### Configure Azure Files and Azure Blob Storage

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create and configure a file share in Azure Files | Gap | Planned as an optional exercise; not written yet | — | — | All |
| Create and configure a container in Azure Blob Storage | Core | [p01](../phases/p01-tooling-and-state/LESSON.md), [p03](../phases/p03-storage-and-secrets/LESSON.md) | Containers | `az storage container list --auth-mode login` | Container access levels (anonymous access is disabled) |
| Configure storage tiers | Partial | [p03](../phases/p03-storage-and-secrets/LESSON.md), [p13](../phases/p13-backup-and-dr/LESSON.md) (lifecycle moves backups to Cool) | Lifecycle policy | The rule in p03 8.1 | Changing a blob's tier by hand; Archive and rehydration |
| Configure soft delete for blobs and containers | Core | [p03](../phases/p03-storage-and-secrets/LESSON.md) 8.4, [p14](../phases/p14-failure-injection/LESSON.md) f08 | Storage account | An undeleted blob | — |
| Configure snapshots and soft delete for Azure Files | Gap | Planned with the file share exercise | — | — | All |
| Configure blob lifecycle management | Core | [p03](../phases/p03-storage-and-secrets/LESSON.md), [p11](../phases/p11-artifacts-and-provenance/LESSON.md), [p13](../phases/p13-backup-and-dr/LESSON.md) | Lifecycle policy | The rules and their day counts | — |
| Configure blob versioning | Core | [p01](../phases/p01-tooling-and-state/LESSON.md) (the state container) | Storage account | `isVersioningEnabled: true` on the state account | Restoring a previous version by hand |

## Deploy and manage Azure compute resources (20–25%)

### Automate deployment of resources by using ARM templates or Bicep files

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Interpret an Azure Resource Manager template or a Bicep file | Gap | The lab uses Terraform | — | — | All (Terraform teaches the same ideas: declarative resources, dependencies, idempotency) |
| Modify an existing Azure Resource Manager template | Gap | — | — | — | All |
| Modify an existing Bicep file | Gap | — | — | — | All |
| Deploy resources by using an ARM template or a Bicep file | Gap | — | — | — | All |
| Export a deployment as an ARM template or convert an ARM template to a Bicep file | Gap | — | — | — | All |

### Create and configure virtual machines

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create a virtual machine | Core | [p05](../phases/p05-p4-server-vm/LESSON.md), [p09](../phases/p09-jenkins/LESSON.md), [p17](../phases/p17-clean-rebuild/LESSON.md) | VMs | `az vm list -d -o table` | Portal creation; images from a gallery |
| Configure encryption at host for Azure virtual machines | Optional | [p05](../phases/p05-p4-server-vm/LESSON.md) 8.9 | VM, feature registration | `securityProfile.encryptionAtHost: true` | — |
| Move a virtual machine to another resource group, subscription, or region | Gap | Planned as an optional exercise; not written yet | — | — | All |
| Manage virtual machine sizes | Partial | [p05](../phases/p05-p4-server-vm/LESSON.md) 8.7: a resize that policy refuses | VM | `RequestDisallowedByPolicy` | A resize that succeeds; deallocation for resizes |
| Manage virtual machine disks | Core | [p05](../phases/p05-p4-server-vm/LESSON.md) (the P4 data disk), [p13](../phases/p13-backup-and-dr/LESSON.md) 8.5 (snapshot, new disk, attach, detach) | Managed disks, snapshots | The snapshot and disk commands from p13 8.5 | Resizing a disk; changing its type |
| Deploy virtual machines to availability zones and availability sets | Gap | One VM per role | — | — | All |
| Deploy and configure an Azure Virtual Machine Scale Sets | Gap | Planned as an optional ephemeral build agent; not written yet | — | — | All |

### Provision and manage containers in the Azure portal

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create and manage an Azure Container Registry | Gap | — | — | — | All |
| Provision a container by using Azure Container Instances | Gap | Planned as an optional build agent; not written yet | — | — | All |
| Provision a container by using Azure Container Apps | Gap | — | — | — | All |
| Manage sizing and scaling for containers, including ACI and Container Apps | Gap | — | — | — | All |

### Create and configure Azure App Service

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Provision an App Service plan | Gap | — | — | — | All |
| Configure scaling for an App Service plan | Gap | — | — | — | All |
| Create an App Service | Gap | — | — | — | All |
| Configure certificates and TLS for an App Service | Gap | — | — | — | All |
| Map an existing custom DNS name to an App Service | Gap | — | — | — | All |
| Configure backup for an App Service | Gap | — | — | — | All |
| Configure networking settings for an App Service | Gap | — | — | — | All |
| Configure deployment slots for an App Service | Gap | — | — | — | All |

## Implement and manage virtual networking (15–20%)

### Configure and manage virtual networks in Azure

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create and configure virtual networks and subnets | Core | [p04](../phases/p04-network-and-access/LESSON.md) 8.1 | VNet, two subnets | Address spaces; `defaultOutboundAccess: false` | — |
| Create and configure virtual network peering | Gap | Planned as an optional exercise; not written yet | — | — | All |
| Configure public IP addresses | Core | [p04](../phases/p04-network-and-access/LESSON.md), [p05](../phases/p05-p4-server-vm/LESSON.md) | Standard static public IPs, DNS labels | `az network public-ip list -o table` | Public IP prefixes; Basic vs Standard differences |
| Configure user-defined routes | Gap | — | — | — | All |
| Troubleshoot network connectivity | Core | [p04](../phases/p04-network-and-access/LESSON.md) 8.4–8.5, [p14](../phases/p14-failure-injection/LESSON.md) f06 | NSGs, Network Watcher | Your f06 evidence | Connection troubleshoot, next hop |

### Configure secure access to virtual networks

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create and configure NSGs and application security groups | Core | [p04](../phases/p04-network-and-access/LESSON.md) 8.2, [p09](../phases/p09-jenkins/LESSON.md), [p10](../phases/p10-pipeline/LESSON.md) | Two NSGs, three ASGs | The rule tables | — |
| Evaluate effective security rules in NSGs | Core | [p04](../phases/p04-network-and-access/LESSON.md), [p05](../phases/p05-p4-server-vm/LESSON.md), [p14](../phases/p14-failure-injection/LESSON.md) f06, [p15](../phases/p15-security-review/LESSON.md) 8.1 | NICs, NSGs | `list-effective-nsg` output | — |
| Implement Azure Bastion | Partial | [p04](../phases/p04-network-and-access/LESSON.md), [access options](access-options.md): compared with the lab's design, not deployed | — | Your comparison | Deploying Bastion (it bills by the hour) |
| Configure service endpoints for Azure PaaS | Core | [p03](../phases/p03-storage-and-secrets/LESSON.md), [p04](../phases/p04-network-and-access/LESSON.md) | Subnets, storage and Key Vault firewalls | The service endpoints on both subnets | Service endpoint policies |
| Configure private endpoints for Azure PaaS | Gap | Explained in [p03](../phases/p03-storage-and-secrets/LESSON.md) as the production alternative | — | — | All (hourly cost, plus a private DNS zone) |

### Configure name resolution and load balancing

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Configure Azure DNS | Core | [p04](../phases/p04-network-and-access/LESSON.md), [p05](../phases/p05-p4-server-vm/LESSON.md), [p10](../phases/p10-pipeline/LESSON.md) | Private DNS zone with auto-registration; public IP DNS labels | `p4lab.internal` records | Public DNS zones and delegation |
| Configure an internal or public load balancer | Gap | — | — | — | All |
| Troubleshoot load balancing | Gap | — | — | — | All |

## Monitor and maintain Azure resources (10–15%)

### Monitor resources in Azure

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Interpret metrics in Azure Monitor | Core | [p12](../phases/p12-monitoring/LESSON.md) 8.4 | VM metrics | Your CPU and disk readings | Metrics for other services |
| Configure log settings in Azure Monitor | Core | [p12](../phases/p12-monitoring/LESSON.md) (a data collection rule, two diagnostic settings) | DCR, diagnostic settings | The settings list | Collecting a custom text log (the P4 server log isn't collected: p12 8.7) |
| Query and analyze logs in Azure Monitor | Core | [p12](../phases/p12-monitoring/LESSON.md) 8.1–8.3, 8.6; [p14](../phases/p14-failure-injection/LESSON.md) | Log Analytics | Your KQL queries and results | — |
| Set up alert rules, action groups, and alert processing rules in Azure Monitor | Core | [p12](../phases/p12-monitoring/LESSON.md) 8.5 | Metric alert, activity log alert, action group, processing rule | The alert email | Log search alerts |
| Configure and interpret monitoring of VMs, storage accounts, and networks by using Azure Monitor Insights | Partial | [p12](../phases/p12-monitoring/LESSON.md) (platform metrics, the agent's counters) | — | — | VM insights (needs its own DCR); Storage and Network insights workbooks |
| Use Azure Network Watcher and Connection monitor | Partial | [p14](../phases/p14-failure-injection/LESSON.md) f06 (IP flow verify) | Network Watcher | Your IP flow verify result | Connection monitor; packet capture |

### Implement backup and recovery

| Objective | Status | Where practised | Resources | Evidence to collect | Remaining gap |
|---|---|---|---|---|---|
| Create a Recovery Services vault | Optional | [p13](../phases/p13-backup-and-dr/LESSON.md) 8.7 (its own resource group, two-part teardown) | Recovery Services vault | `az backup vault show` | — |
| Create an Azure Backup vault | Gap | p13's optional exercise uses a Recovery Services vault | — | — | All |
| Create and configure a backup policy | Partial | [p13](../phases/p13-backup-and-dr/LESSON.md) 8.7 uses `DefaultPolicy` | Backup policy | — | Creating your own policy |
| Perform backup and restore operations by using Azure Backup | Partial | [p13](../phases/p13-backup-and-dr/LESSON.md) 8.7: an on-demand backup and its recovery points (optional) | Vault | The recovery point list | Restoring from the vault (the core path restores with P4's own backup, and uses disk snapshots) |
| Configure Azure Site Recovery for Azure resources | Gap | Multi-region is out of scope | — | — | All |
| Perform a failover to a secondary region by using Site Recovery | Gap | — | — | — | All |
| Configure and interpret reports and alerts for backups | Gap | [p13](../phases/p13-backup-and-dr/LESSON.md) 8.7 shows backup jobs only | — | — | All |

---

## Summary

| Area | Objectives | Core | Partial | Optional | Gap |
|---|---|---|---|---|---|
| Identities and governance | 15 | 8 | 1 | 2 | 4 |
| Storage | 17 | 6 | 5 | 1 | 5 |
| Compute | 24 | 2 | 1 | 1 | 20 |
| Virtual networking | 13 | 7 | 1 | 0 | 5 |
| Monitor and maintain | 13 | 4 | 4 | 1 | 4 |
| **Total** | **82** | **27** | **12** | **5** | **38** |

Compute has the largest gap: ARM and Bicep, containers and App Service don't fit a Perforce build lab. Several **Gap** rows say "planned as an optional exercise; not written yet": those exercises (file share, VM move, peering, scale set, container instance) are on the build plan but not part of the course today. Plan separate study for all the Gap rows (phase 18, 8.3).
