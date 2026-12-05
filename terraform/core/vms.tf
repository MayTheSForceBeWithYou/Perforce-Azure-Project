# Three Linux VMs and the optional Windows agent.

locals {
  linux_vms = {
    p4 = {
      name       = "vm-p4-01"
      subnet     = "p4"
      asg        = "p4"
      cloud_init = "p4.yaml"
      dns_label  = "p4lab-${var.environment}-${local.suffix}" # <label>.<region>.cloudapp.azure.com, used for the P4 TLS endpoint
      data_disks = [{ lun = 0, size_gb = var.p4_data_disk_gb }]
    }
    jenkins = {
      name       = "vm-jenkins-01"
      subnet     = "build"
      asg        = "jenkins"
      cloud_init = "jenkins.yaml"
      dns_label  = null
      data_disks = []
    }
    agent = {
      name       = "vm-agent-lx-01"
      subnet     = "build"
      asg        = "agents"
      cloud_init = "agent-linux.yaml"
      dns_label  = null
      data_disks = []
    }
  }
}

module "linux_vm" {
  source   = "../modules/linux-vm"
  for_each = local.linux_vms

  name                          = each.value.name
  resource_group_name           = azurerm_resource_group.core.name
  location                      = azurerm_resource_group.core.location
  size                          = var.vm_size
  subnet_id                     = data.azurerm_subnet.this[each.value.subnet].id
  application_security_group_id = data.azurerm_application_security_group.this[each.value.asg].id
  admin_username                = var.admin_username
  ssh_public_key                = var.ssh_public_key
  custom_data                   = file("${path.module}/../../cloud-init/${each.value.cloud_init}")
  public_dns_label              = each.value.dns_label
  data_disks                    = each.value.data_disks
  encryption_at_host            = var.encryption_at_host
  data_collection_rule_id       = azurerm_monitor_data_collection_rule.linux.id
  shutdown_time                 = var.shutdown_time
  shutdown_timezone             = var.shutdown_timezone
  tags                          = merge(local.tags, { role = each.key })

  # The private DNS link must exist before the VMs boot, or they won't auto-register.
  depends_on = [azurerm_private_dns_zone_virtual_network_link.lab]
}

# SECURITY: Windows VMs require a local administrator password, and azurerm keeps it in
# Terraform state (no write-only form exists for it). The state blob is Entra-only and
# private, nothing ever needs this password (no RDP; manage with `az vm run-command`), and
# the VM and password are recreated every session.
resource "random_password" "windows_admin" {
  count            = var.deploy_windows_agent ? 1 : 0
  length           = 24
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "!@#%^*-_=+"
}

module "windows_vm" {
  source = "../modules/windows-vm"
  count  = var.deploy_windows_agent ? 1 : 0

  name                          = "vm-agent-win-01"
  resource_group_name           = azurerm_resource_group.core.name
  location                      = azurerm_resource_group.core.location
  size                          = var.windows_vm_size
  subnet_id                     = data.azurerm_subnet.this["build"].id
  application_security_group_id = data.azurerm_application_security_group.this["agents"].id
  admin_username                = var.admin_username
  admin_password                = random_password.windows_admin[0].result
  encryption_at_host            = var.encryption_at_host
  data_collection_rule_id       = azurerm_monitor_data_collection_rule.windows[0].id
  shutdown_time                 = var.shutdown_time
  shutdown_timezone             = var.shutdown_timezone
  tags                          = merge(local.tags, { role = "agent-windows" })

  depends_on = [azurerm_private_dns_zone_virtual_network_link.lab]
}
