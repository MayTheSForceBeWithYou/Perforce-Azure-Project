# Key Vault for every lab secret. Terraform creates the vault and its access rules only:
# secrets are written by scripts/New-LabSecrets.ps1, so their values never enter Terraform
# state or plan output.
#
# It's in the persist stack because the secrets must live as long as the data they protect:
# P4's backups carry its users' passwords, so a P4 server restored next session must find the
# same passwords here. A vault has no standing charge (operations only), so keeping it costs
# nothing between sessions. Full teardown deletes it and purges it from soft delete.

resource "azurerm_key_vault" "lab" {
  name                       = "kv-p4lab-${var.environment}-${local.suffix}"
  resource_group_name        = azurerm_resource_group.persist.name
  location                   = azurerm_resource_group.persist.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true # Azure RBAC, not the older access policies

  # SECURITY trade-off for a lab: 7-day soft delete and no purge protection, so a full
  # teardown can purge the vault (scripts/Remove-Lab.ps1 -Mode Full) and a rebuild can reuse
  # its name. Production vaults turn purge protection on.
  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  # SECURITY: public endpoint with a deny-by-default firewall. Allowed: your workstation
  # and the two lab subnets (Key Vault service endpoint). Verify with:
  #   az keyvault network-rule list --name <vault>
  public_network_access_enabled = true
  network_acls {
    default_action             = "Deny"
    bypass                     = "AzureServices"
    ip_rules                   = [var.workstation_ip]
    virtual_network_subnet_ids = [for s in azurerm_subnet.this : s.id]
  }

  tags = local.tags
}

# SECURITY: you, the person running Terraform, may write and read secrets in this vault (and
# nowhere else): New-LabSecrets.ps1 and Rotate-LabSecrets.ps1 need it. Owner on the
# subscription doesn't include data access to Key Vault in RBAC mode.
# Verify: az role assignment list --scope <vault id> -o table
resource "azurerm_role_assignment" "learner_secrets_officer" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}
