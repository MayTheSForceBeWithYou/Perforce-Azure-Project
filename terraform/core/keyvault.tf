# Key Vault for every lab secret. Terraform creates the vault and its access rules only:
# secrets are written by scripts/New-LabSecrets.ps1, so their values never enter Terraform
# state or plan output.

resource "azurerm_key_vault" "lab" {
  name                       = "kv-p4lab-${var.environment}-${local.suffix}"
  resource_group_name        = azurerm_resource_group.core.name
  location                   = azurerm_resource_group.core.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true # Azure RBAC, not the older access policies

  # SECURITY trade-off for a lab you rebuild every session: 7-day soft delete, no purge
  # protection, purged on destroy (providers.tf). Production vaults turn purge protection on.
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
    virtual_network_subnet_ids = [for s in data.azurerm_subnet.this : s.id]
  }

  tags = local.tags
}
