# Who can do what with data. Every assignment is scoped as narrowly as the resource allows:
# one container, or one vault. No managed identity gets a control-plane role.
# Verify any time:  az role assignment list --all --assignee <principal id> -o table

locals {
  agent_principals = merge(
    { linux = module.linux_vm["agent"].principal_id },
    var.deploy_windows_agent ? { windows = module.windows_vm[0].principal_id } : {}
  )

  # SECURITY: data-plane grants for VM identities.
  vm_grants = merge(
    {
      p4-backups = {
        principal = module.linux_vm["p4"].principal_id
        role      = "Storage Blob Data Contributor"
        scope     = local.container_id.backups
      }
      p4-secrets = {
        principal = module.linux_vm["p4"].principal_id
        role      = "Key Vault Secrets User"
        scope     = azurerm_key_vault.lab.id
      }
      jenkins-secrets = {
        principal = module.linux_vm["jenkins"].principal_id
        role      = "Key Vault Secrets User"
        scope     = azurerm_key_vault.lab.id
      }
    },
    merge([for k, p in local.agent_principals : {
      "agent-${k}-artifacts" = {
        principal = p
        role      = "Storage Blob Data Contributor"
        scope     = local.container_id.artifacts
      }
      "agent-${k}-metadata" = {
        principal = p
        role      = "Storage Blob Data Contributor"
        scope     = local.container_id.build_metadata
      }
    }]...)
  )
}

resource "azurerm_role_assignment" "vm" {
  for_each             = local.vm_grants
  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = each.value.principal
  principal_type       = "ServicePrincipal"
}

# SECURITY: you, the person running Terraform. Owner on the subscription doesn't include
# data access, so these are needed to write secrets and download artifacts.
resource "azurerm_role_assignment" "learner_secrets_officer" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "learner_blob_reader" {
  scope                = data.azurerm_storage_account.persist.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = data.azurerm_client_config.current.object_id
}
