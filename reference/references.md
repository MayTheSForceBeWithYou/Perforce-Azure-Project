# References

The official documentation the lab is built on, grouped by topic. Every link here was read while the lab was written; [verified facts](verified-facts.md) records which fact came from which page, and when. Documentation moves: if a link breaks, search the vendor's site for the page title.

## Microsoft: AZ-104

- [AZ-104 study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/az-104): the skills outline the [coverage matrix](az104-coverage.md) follows
- [Azure Administrator certification](https://learn.microsoft.com/en-us/credentials/certifications/azure-administrator/)

## Microsoft: governance and cost

| Topic | Page | Phases that use it |
|---|---|---|
| Resource locks | [Lock your resources](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/lock-resources) | 2, 16 |
| Deleting resource groups | [Delete a resource group](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/delete-resource-group) | 16 |
| Budgets | [Create budgets](https://learn.microsoft.com/en-us/azure/cost-management-billing/costs/tutorial-acm-create-budgets) | 0, 2 |
| Cost data latency | [Understand Cost Management data](https://learn.microsoft.com/en-us/azure/cost-management-billing/costs/understand-cost-mgt-data) | 16 |

## Microsoft: compute

| Topic | Page | Phases that use it |
|---|---|---|
| VM power states and billing | [States and billing](https://learn.microsoft.com/en-us/azure/virtual-machines/states-billing) | 0, 5 |
| Auto-shutdown | [Auto-shutdown a VM](https://learn.microsoft.com/en-us/azure/virtual-machines/auto-shutdown-vm) | 5 |
| B-series sizes | [Bv1 series](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/bv1-series), [Basv2 series](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/basv2-series) | 0, 5 |
| Incremental snapshots | [Incremental snapshots](https://learn.microsoft.com/en-us/azure/virtual-machines/disks-incremental-snapshots) | 13 |
| Managed disk prices | [Managed disks pricing](https://azure.microsoft.com/pricing/details/managed-disks/) | 0 |

## Microsoft: networking

| Topic | Page | Phases that use it |
|---|---|---|
| Default outbound access | [Default outbound access](https://learn.microsoft.com/en-us/azure/virtual-network/ip-services/default-outbound-access) | 4 |
| Network Watcher | [Enable or disable Network Watcher](https://learn.microsoft.com/en-us/azure/network-watcher/network-watcher-create), [pricing](https://azure.microsoft.com/en-us/pricing/details/network-watcher/) | 14, 16 |
| Access alternatives | [Bastion SKU comparison](https://learn.microsoft.com/en-us/azure/bastion/bastion-sku-comparison), [just-in-time VM access](https://learn.microsoft.com/en-us/azure/defender-for-cloud/just-in-time-access-overview) | 0, 4, 15 |
| Prices | [Public IP addresses](https://azure.microsoft.com/en-us/pricing/details/ip-addresses/), [Virtual Network](https://azure.microsoft.com/pricing/details/virtual-network/), [NAT gateway](https://azure.microsoft.com/pricing/details/azure-nat-gateway/) | 0, 4 |

## Microsoft: secrets, monitoring and backup

| Topic | Page | Phases that use it |
|---|---|---|
| Key Vault soft delete and purge | [Soft delete overview](https://learn.microsoft.com/en-us/azure/key-vault/general/soft-delete-overview) | 3, 16 |
| Key Vault REST API | [Set Secret](https://learn.microsoft.com/en-us/rest/api/keyvault/secrets/set-secret/set-secret) | 3 |
| Log Analytics cost | [Azure Monitor Logs cost](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/cost-logs) | 12 |
| Deleting a workspace | [Delete a workspace](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/delete-workspace) | 16 |
| Azure Backup | [Back up a VM with the CLI](https://learn.microsoft.com/en-us/azure/backup/quick-backup-vm-cli), [secure by default](https://learn.microsoft.com/en-us/azure/backup/secure-by-default), [delete a vault](https://learn.microsoft.com/en-us/azure/backup/backup-azure-delete-vault) | 13 |

## Perforce (P4 Server, formerly Helix Core)

- [P4 Server administrator guide](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/Home-p4sag.html): the home page for everything below
- Installing: [Linux packages](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/install.linux.packages.html), [configure after install](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/install.linux.packages.configure.html), [release notes](https://ftp.perforce.com/perforce/r26.2/doc/user/relnotes.txt)
- Security: [security levels](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/security-levels.html), [passwords](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/superuser.basic.manage_passwords.html), [protections](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/protections.set.html), [SSL](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/ssl-encrypted.html), [encryption setup](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/superuser.advanced.encrypting.setup.html), [key and certificate](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/securing-server-key-and-certificate.html)
- Structure: [typemap](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/defining-filetype-with-p4-typemap.html), [file type modifiers](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/file.types.synopsis.modifiers.html), [case sensitivity](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/case-sensitivity-and-platforms.html), [Unicode](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/superuser.unicode.html)
- Triggers: [trigger table fields](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/scripting.trigger.table.fields.html), [trigger variables](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/scripting.triggers.variables.html)
- Backup: [checkpoints and journals](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/backup.concepts.journals.html)
- Licensing: [free version](https://www.perforce.com/products/helix-core/free-version-control), [pricing FAQ](https://www.perforce.com/resources/vcs/helix-core-pricing)

## Jenkins

- [Jenkins documentation](https://www.jenkins.io/doc/), [installing on Linux](https://www.jenkins.io/doc/book/installing/linux/), [Java support policy](https://www.jenkins.io/doc/book/platform-information/support-policy-java/), [LTS changelog](https://www.jenkins.io/changelog-stable/)
- [Configuration as Code: secrets](https://github.com/jenkinsci/configuration-as-code-plugin/blob/master/docs/features/secrets.adoc)
- [Plugin installation manager](https://github.com/jenkinsci/plugin-installation-manager-tool)
- P4 plugin: [pipeline usage](https://github.com/jenkinsci/p4-plugin/blob/master/docs/WORKFLOW.md), [build triggers](https://github.com/jenkinsci/p4-plugin/blob/master/docs/BUILDTRIGGERPERFORCE.md)
- [Azure Key Vault plugin](https://github.com/jenkinsci/azure-keyvault-plugin) (compared in phase 9; the lab uses a startup script instead)

## Terraform

- [azurerm provider](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs), its [5.0 upgrade guide](https://github.com/hashicorp/terraform-provider-azurerm/blob/v5.16.0/website/docs/guides/5.0-upgrade-guide.html.markdown) and [features block](https://github.com/hashicorp/terraform-provider-azurerm/blob/main/website/docs/guides/features-block.html.markdown)
- [azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm) (remote state in Blob storage)
- [TFLint](https://github.com/terraform-linters/tflint/releases) and its [azurerm ruleset](https://github.com/terraform-linters/tflint-ruleset-azurerm/releases)
