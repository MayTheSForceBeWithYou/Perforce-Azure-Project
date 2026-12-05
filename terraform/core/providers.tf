# Subscription from ARM_SUBSCRIPTION_ID; credentials from `az login`.
provider "azurerm" {
  resource_provider_registrations = "none"
  resource_providers_to_register = [
    "Microsoft.Compute", "Microsoft.Network", "Microsoft.KeyVault", "Microsoft.OperationalInsights",
    "Microsoft.Insights", "Microsoft.DevTestLab", "Microsoft.Consumption", "Microsoft.PolicyInsights",
    "Microsoft.ManagedIdentity",
  ]

  storage_use_azuread = true

  features {
    key_vault {
      # Lab trade-off: destroy purges the soft-deleted vault so the same name works next
      # session. Production vaults keep purge protection on.
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
    log_analytics_workspace {
      # Skip the 14-day soft-delete on destroy, so nothing lingers after teardown.
      permanently_delete_on_destroy = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
    virtual_machine {
      delete_os_disk_on_deletion = true
    }
  }
}
