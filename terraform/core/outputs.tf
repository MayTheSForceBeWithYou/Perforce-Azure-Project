output "resource_group_name" {
  value = azurerm_resource_group.core.name
}

output "vms" {
  description = "Per role: VM name, private and public IP, public FQDN, managed identity."
  value = merge(
    { for k, m in module.linux_vm : k => {
      name         = m.name
      private_ip   = m.private_ip
      public_ip    = m.public_ip
      public_fqdn  = m.public_fqdn
      private_fqdn = "${m.name}.${azurerm_private_dns_zone.lab.name}"
      principal_id = m.principal_id
    } },
    { for m in module.windows_vm : "agent_windows" => {
      name         = m.name
      private_ip   = m.private_ip
      public_ip    = m.public_ip
      public_fqdn  = m.public_fqdn
      private_fqdn = "${m.name}.${azurerm_private_dns_zone.lab.name}"
      principal_id = m.principal_id
    } }
  )
}

output "p4port" {
  description = "P4PORT for your workstation (TLS on 1666, set up in phase 6)."
  value       = "ssl:${module.linux_vm["p4"].public_fqdn}:1666"
}

output "ssh_commands" {
  description = "SSH from your workstation. Jenkins' UI is reached through the tunnel (-L 8080:localhost:8080)."
  value = {
    p4      = "ssh -i ~/.ssh/p4lab_ed25519 ${var.admin_username}@${module.linux_vm["p4"].public_ip}"
    jenkins = "ssh -i ~/.ssh/p4lab_ed25519 -L 8080:localhost:8080 ${var.admin_username}@${module.linux_vm["jenkins"].public_ip}"
    agent   = "ssh -i ~/.ssh/p4lab_ed25519 -J ${var.admin_username}@${module.linux_vm["jenkins"].public_ip} ${var.admin_username}@${module.linux_vm["agent"].private_ip}"
  }
}

output "key_vault_name" {
  value = data.azurerm_key_vault.lab.name
}

output "key_vault_uri" {
  value = data.azurerm_key_vault.lab.vault_uri
}

output "log_analytics_workspace_id" {
  description = "Workspace (customer) ID for KQL queries: az monitor log-analytics query -w <id> ..."
  value       = azurerm_log_analytics_workspace.lab.workspace_id
}
