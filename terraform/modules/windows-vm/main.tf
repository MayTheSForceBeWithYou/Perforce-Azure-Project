# The optional Windows build agent: same shape as the Linux module (public IP for outbound,
# NIC in its role's ASG, Azure Monitor Agent, auto-shutdown), with a password instead of an
# SSH key. Nothing opens RDP: manage it with `az vm run-command`, and the Jenkins agent
# connects outbound to the controller.

# Explicit outbound: the subnet is private (no default outbound access), so this Standard
# public IP is the VM's only route to the internet. Inbound is still governed by the NSG.
resource "azurerm_public_ip" "this" {
  name                = "pip-${var.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = "Standard"
  allocation_method   = "Static"
  domain_name_label   = var.public_dns_label
  tags                = var.tags
}

resource "azurerm_network_interface" "this" {
  name                = "nic-${var.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.this.id
  }
}

resource "azurerm_network_interface_application_security_group_association" "this" {
  network_interface_id          = azurerm_network_interface.this.id
  application_security_group_id = var.application_security_group_id
}

resource "azurerm_windows_virtual_machine" "this" {
  name                  = var.name
  computer_name         = var.name
  resource_group_name   = var.resource_group_name
  location              = var.location
  size                  = var.size
  network_interface_ids = [azurerm_network_interface.this.id]

  admin_username = var.admin_username
  admin_password = var.admin_password

  # Windows Update runs inside the OS. The agent is rebuilt every session, so it starts patched.
  patch_mode = "AutomaticByOS"

  os_disk {
    name                 = "osdisk-${var.name}"
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2025-datacenter-azure-edition-smalldisk"
    version   = "latest"
  }

  # Trusted launch: secure boot and a virtual TPM.
  secure_boot_enabled        = true
  vtpm_enabled               = true
  encryption_at_host_enabled = var.encryption_at_host

  identity {
    type = "SystemAssigned"
  }

  # Managed boot diagnostics: serial console and boot screenshots when a VM won't come up.
  boot_diagnostics {}

  tags = var.tags

  lifecycle {
    # A newer "latest" image shouldn't replace a running VM; rebuilds pick it up.
    ignore_changes = [source_image_reference[0].version]
  }
}

resource "azurerm_managed_disk" "data" {
  for_each             = { for d in var.data_disks : tostring(d.lun) => d }
  name                 = "datadisk-${var.name}-lun${each.key}"
  resource_group_name  = var.resource_group_name
  location             = var.location
  storage_account_type = "StandardSSD_LRS"
  create_option        = "Empty"
  disk_size_gb         = each.value.size_gb
  tags                 = var.tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  for_each           = azurerm_managed_disk.data
  managed_disk_id    = each.value.id
  virtual_machine_id = azurerm_windows_virtual_machine.this.id
  lun                = tonumber(each.key)
  caching            = "ReadOnly"
}

resource "azurerm_virtual_machine_extension" "ama" {
  name                       = "AzureMonitorWindowsAgent"
  virtual_machine_id         = azurerm_windows_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorWindowsAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
  tags                       = var.tags
}

resource "azurerm_monitor_data_collection_rule_association" "this" {
  name                    = "dcra-${var.name}"
  target_resource_id      = azurerm_windows_virtual_machine.this.id
  data_collection_rule_id = var.data_collection_rule_id
}

# Cost guard for forgotten sessions. Teardown is still the real guard: a stopped VM keeps
# billing for its disks and public IP.
resource "azurerm_dev_test_global_vm_shutdown_schedule" "this" {
  virtual_machine_id    = azurerm_windows_virtual_machine.this.id
  location              = var.location
  enabled               = true
  daily_recurrence_time = var.shutdown_time
  timezone              = var.shutdown_timezone
  tags                  = var.tags

  notification_settings {
    enabled = false
  }
}
