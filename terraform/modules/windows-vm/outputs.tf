output "id" {
  value = azurerm_windows_virtual_machine.this.id
}

output "name" {
  value = azurerm_windows_virtual_machine.this.name
}

output "principal_id" {
  description = "Object ID of the VM's system-assigned managed identity."
  value       = azurerm_windows_virtual_machine.this.identity[0].principal_id
}

output "private_ip" {
  value = azurerm_network_interface.this.private_ip_address
}

output "public_ip" {
  value = azurerm_public_ip.this.ip_address
}

output "public_fqdn" {
  value = azurerm_public_ip.this.fqdn
}
