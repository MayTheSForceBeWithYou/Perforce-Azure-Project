output "resource_group_name" {
  description = "Persist resource group."
  value       = azurerm_resource_group.persist.name
}

output "resource_group_id" {
  description = "Persist resource group ID."
  value       = azurerm_resource_group.persist.id
}

output "storage_account_name" {
  description = "Storage account for backups, artifacts and build metadata."
  value       = azurerm_storage_account.persist.name
}

output "storage_account_id" {
  description = "Storage account ID. The core stack scopes data-plane roles and firewall rules to it."
  value       = azurerm_storage_account.persist.id
}

output "blob_endpoint" {
  description = "Blob service URL."
  value       = azurerm_storage_account.persist.primary_blob_endpoint
}

output "container_ids" {
  description = "Container resource IDs by purpose (backups, artifacts, build_metadata), for container-scoped role assignments."
  value       = { for k, c in azurerm_storage_container.this : k => c.id }
}

output "container_names" {
  description = "Container names by purpose."
  value       = { for k, c in azurerm_storage_container.this : k => c.name }
}
