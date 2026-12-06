# The subscription comes from ARM_SUBSCRIPTION_ID (scripts/Deploy-Lab.ps1 sets it from
# `az account show`). Credentials come from your `az login`: no service principal secrets.
provider "azurerm" {
  # azurerm 5 registers nothing by default. Register only what this stack uses.
  resource_provider_registrations = "none"
  resource_providers_to_register  = ["Microsoft.Storage", "Microsoft.Network", "Microsoft.KeyVault", "Microsoft.Consumption", "Microsoft.PolicyInsights"]

  # The storage account has shared keys disabled, so data-plane calls must use Entra ID.
  storage_use_azuread = true

  features {
    key_vault {
      # If a full teardown soft-deleted the vault and you rebuild within 7 days before it was
      # purged, recover it instead of failing on the name.
      recover_soft_deleted_key_vaults = true
    }
    resource_group {
      # Refuse to delete a resource group that still holds resources Terraform doesn't know about.
      prevent_deletion_if_contains_resources = true
    }
  }
}
