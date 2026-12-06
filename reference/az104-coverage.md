# AZ-104 coverage matrix

Every objective in the **AZ-104 skills outline as of April 17, 2026** ([study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/az-104), checked 2026-12-05), and where this lab practices it.

> **Status: skeleton.** The "Where" column is the plan from [SPEC.md](../SPEC.md) §5. It gets filled with real lesson links, resources and evidence as each phase is written. As you finish each item, record the evidence in your own `PROGRESS.md` ledger (added in build step 1).

How to read it:

- **Core:** practiced in the main lab path.
- **Optional:** a marked optional exercise with its own teardown.
- **Partial:** touched or explained, but not the full skill. Study more.
- **Gap:** this lab doesn't cover it. Use the study guide's Learn modules or a separate lab.

Phase numbers refer to `phases/pNN-*` folders (see the course map in the root README once it exists).

---

## Manage Azure identities and governance (20–25%)

### Manage Microsoft Entra users and groups

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create users and groups | Optional | p02 optional: `p4lab-operators` group | Entra group | |
| Manage user and group properties | Optional | p02 optional (same group: owners, membership) | Entra group | |
| Manage licenses in Microsoft Entra ID | Gap | — | — | |
| Manage external users | Gap | — | — | |
| Configure self-service password reset (SSPR) | Gap | — | — | |

### Manage access to Azure resources

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Manage built-in Azure roles | Core | p02, p03 (Storage Blob Data Contributor/Reader, Key Vault Secrets User) | role assignments | |
| Assign roles at different scopes | Core | p02 (resource group), p03 (storage container, Key Vault) | role assignments | |
| Interpret access assignments | Core | p15 (`az role assignment list`, least-privilege review) | role assignments | |

### Manage Azure subscriptions and governance

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Implement and manage Azure Policy | Core | p02 (allowed locations, allowed VM sizes, required tags) | policy assignments | |
| Configure resource locks | Core | p02 (`CanNotDelete` on persist), p16 (lock blocks teardown) | management lock | |
| Apply and manage tags on resources | Core | p02 | tags, policy | |
| Manage resource groups | Core | p01, p02, p16 | resource groups | |
| Manage subscriptions | Partial | p01 (preflight: resource providers, quotas) | subscription | |
| Manage costs by using alerts, budgets, and Azure Advisor recommendations | Core | p00, p02 (budgets, cost alerts), p15 (Advisor review) | budgets, action group | |
| Configure management groups | Gap | — | — | |

## Implement and manage storage (15–20%)

### Configure access to storage

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Configure Azure Storage firewalls and virtual networks | Core | p03 (workstation IP rule + VNet service endpoint) | storage account | |
| Create and use shared access signature (SAS) tokens | Optional | p11 optional: user delegation SAS to share an artifact | storage account | |
| Configure stored access policies | Gap | Needs account-key (service) SAS; the lab disables shared keys | — | |
| Manage access keys | Partial | p03 (why shared keys are disabled; key rotation explained) | storage account | |
| Configure identity-based access for Azure Files | Gap | — | — | |

### Configure and manage storage accounts

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create and configure storage accounts | Core | p01 (state account), p03 (persist account) | storage accounts | |
| Configure Azure Storage redundancy | Partial | p03 (LRS chosen; other options compared) | storage account | |
| Configure object replication | Gap | — | — | |
| Configure storage account encryption | Partial | p03 (encryption at rest explained; customer-managed keys not used) | storage account | |
| Manage data by using Azure Storage Explorer and AzCopy | Partial | p11, p13 (`az storage blob` with Entra auth; the VMs upload through the REST API with their managed identities). AzCopy and Storage Explorer themselves aren't used | storage account | |

### Configure Azure Files and Azure Blob Storage

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create and configure a file share in Azure Files | Optional | optional `files-share` exercise | file share | |
| Create and configure a container in Azure Blob Storage | Core | p01, p03 | containers | |
| Configure storage tiers | Partial | p03 (lifecycle rule moves to cool) | lifecycle policy | |
| Configure soft delete for blobs and containers | Core | p03 | storage account | |
| Configure snapshots and soft delete for Azure Files | Optional | optional `files-share` exercise | file share | |
| Configure blob lifecycle management | Core | p03 | lifecycle policy | |
| Configure blob versioning | Core | p01 (Terraform state container) | storage account | |

## Deploy and manage Azure compute resources (20–25%)

### Automate deployment of resources by using ARM templates or Bicep files

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Interpret an Azure Resource Manager template or a Bicep file | Gap | The lab uses Terraform | — | |
| Modify an existing Azure Resource Manager template | Gap | — | — | |
| Modify an existing Bicep file | Gap | — | — | |
| Deploy resources by using an ARM template or a Bicep file | Gap | — | — | |
| Export a deployment as an ARM template or convert an ARM template to a Bicep file | Gap | — | — | |

### Create and configure virtual machines

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create a virtual machine | Core | p05 (P4 server), p09 (Jenkins + agents) | VMs | |
| Configure encryption at host for Azure virtual machines | Optional | p05 optional: register the `EncryptionAtHost` feature, set `encryption_at_host = true` (Standard_B2s supports it) | VMs | |
| Move a virtual machine to another resource group, subscription, or region | Optional | p05 optional: move the agent VM to another resource group | VM | |
| Manage virtual machine sizes | Core | p05 (resize exercise) | VM | |
| Manage virtual machine disks | Core | p05 (data disk), p13 (snapshots) | managed disks | |
| Deploy virtual machines to availability zones and availability sets | Gap | One-VM-per-role lab | — | |
| Deploy and configure an Azure Virtual Machine Scale Sets | Optional | optional ephemeral build-agent scale set | VMSS | |

### Provision and manage containers in the Azure portal

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create and manage an Azure Container Registry | Gap | — | — | |
| Provision a container by using Azure Container Instances | Optional | optional ACI build agent | ACI | |
| Provision a container by using Azure Container Apps | Gap | — | — | |
| Manage sizing and scaling for containers, including ACI and Container Apps | Gap | — | — | |

### Create and configure Azure App Service

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Provision an App Service plan | Gap | — | — | |
| Configure scaling for an App Service plan | Gap | — | — | |
| Create an App Service | Gap | — | — | |
| Configure certificates and TLS for an App Service | Gap | — | — | |
| Map an existing custom DNS name to an App Service | Gap | — | — | |
| Configure backup for an App Service | Gap | — | — | |
| Configure networking settings for an App Service | Gap | — | — | |
| Configure deployment slots for an App Service | Gap | — | — | |

## Implement and manage virtual networking (15–20%)

### Configure and manage virtual networks in Azure

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create and configure virtual networks and subnets | Core | p04 | VNet, subnets | |
| Create and configure virtual network peering | Optional | optional `peering-branch` exercise | peering | |
| Configure public IP addresses | Core | p04 | public IPs | |
| Configure user-defined routes | Gap | — | — | |
| Troubleshoot network connectivity | Core | p14 (IP changed, NSG blocks, DNS) | NSG, Network Watcher | |

### Configure secure access to virtual networks

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create and configure NSGs and application security groups | Core | p04 | NSGs, ASGs | |
| Evaluate effective security rules in NSGs | Core | p04, p14 | NSGs | |
| Implement Azure Bastion | Optional | optional `bastion-developer` exercise | Bastion | |
| Configure service endpoints for Azure PaaS | Core | p03, p04 (Storage, Key Vault) | subnets | |
| Configure private endpoints for Azure PaaS | Gap | Hourly cost; explained as the production alternative in p03 | — | |

### Configure name resolution and load balancing

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Configure Azure DNS | Core | p04 (private DNS zone, auto-registration; public IP DNS label) | Private DNS | |
| Configure an internal or public load balancer | Gap | — | — | |
| Troubleshoot load balancing | Gap | — | — | |

## Monitor and maintain Azure resources (10–15%)

### Monitor resources in Azure

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Interpret metrics in Azure Monitor | Core | p12 | VM metrics | |
| Configure log settings in Azure Monitor | Core | p12 (diagnostic settings, data collection rules). Gap inside it: the P4 server log isn't collected (a custom text log wasn't built: see p12) | DCR, diagnostic settings | |
| Query and analyze logs in Azure Monitor | Core | p12, p14 (KQL) | Log Analytics | |
| Set up alert rules, action groups, and alert processing rules in Azure Monitor | Core | p12 (metric + activity log alerts, action group, processing rule to mute alerts during teardown) | alerts | |
| Configure and interpret monitoring of VMs, storage accounts, and networks by using Azure Monitor Insights | Partial | p12 (platform metrics, the agent's `Perf` counters). VM insights isn't enabled (it needs its own DCR); the Storage insights workbook can be opened in the portal | Insights | |
| Use Azure Network Watcher and Connection monitor | Partial | p14 (IP flow verify, connection troubleshoot); Connection monitor optional | Network Watcher | |

### Implement backup and recovery

| Objective | Status | Where (planned) | Resources | Evidence |
|---|---|---|---|---|
| Create a Recovery Services vault | Optional | p13, 8.7 (own resource group, two-part teardown) | Recovery Services vault | |
| Create an Azure Backup vault | Gap | Not practiced: p13's optional exercise uses a Recovery Services vault | Backup vault | |
| Create and configure a backup policy | Partial | p13, 8.7 uses `DefaultPolicy`; creating your own policy isn't practiced | backup policy | |
| Perform backup and restore operations by using Azure Backup | Partial | p13, 8.7: backup on demand and recovery points (optional). No restore from the vault; core p13 restores with P4's own backup and uses disk snapshots | vault, snapshots | |
| Configure Azure Site Recovery for Azure resources | Gap | Multi-region is out of scope | — | |
| Perform a failover to a secondary region by using Site Recovery | Gap | — | — | |
| Configure and interpret reports and alerts for backups | Gap | p13, 8.7 shows backup jobs only | vault | |

---

## Summary (planned)

| Area | Objectives | Core | Partial | Optional | Gap |
|---|---|---|---|---|---|
| Identities and governance | 15 | 8 | 1 | 2 | 4 |
| Storage | 17 | 7 | 4 | 3 | 3 |
| Compute | 24 | 3 | 0 | 4 | 17 |
| Virtual networking | 13 | 7 | 0 | 2 | 4 |
| Monitor and maintain | 13 | 4 | 3 | 4 | 2 |
| **Total** | **82** | **29** | **8** | **15** | **30** |

Compute has the largest gap: ARM/Bicep authoring, containers and App Service don't fit a Perforce build lab. Plan separate study for them.
