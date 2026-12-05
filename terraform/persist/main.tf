# Persist stack: the only part of the lab that survives a session teardown.
# One resource group holding one small storage account for P4 backups, build artifacts
# and build metadata, guarded by a delete lock, a budget and two policy assignments.

data "azurerm_client_config" "current" {}

locals {
  # Storage account names are global. Derive a stable suffix from the subscription id
  # (same rule as scripts/lib/LabCommon.ps1) so a clean rebuild gets the same name.
  suffix = substr(sha256(lower(data.azurerm_client_config.current.subscription_id)), 0, 8)

  tags = {
    project     = "p4lab"
    environment = var.environment
    lifecycle   = "persistent"
    managed_by  = "terraform"
  }

  containers = {
    backups        = "p4-backups"
    artifacts      = "artifacts"
    build_metadata = "build-metadata"
  }
}

resource "azurerm_resource_group" "persist" {
  name     = "rg-p4lab-persist-${var.environment}"
  location = var.location
  tags     = local.tags
}

# ---- Storage ---------------------------------------------------------------------------------

resource "azurerm_storage_account" "persist" {
  name                     = "stp4lab${var.environment}${local.suffix}"
  resource_group_name      = azurerm_resource_group.persist.name
  location                 = azurerm_resource_group.persist.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "LRS" # one copy set in one datacenter: cheapest, fine for re-creatable lab data
  access_tier              = "Hot"

  # SECURITY: Entra ID is the only way in. No account keys, no SAS signed with keys,
  # no anonymous blobs, TLS 1.2 only.
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  allow_nested_items_to_be_public = false
  https_traffic_only_enabled      = true
  min_tls_version                 = "TLS1_2"

  # SECURITY: the public endpoint stays on, but the firewall denies everything except your
  # workstation (IP rule) and the two lab subnets (VNet rules through their service
  # endpoints, see network.tf). Verify with:
  #   az storage account show -n <name> --query networkRuleSet
  public_network_access = "Enabled"
  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    ip_rules                   = [var.workstation_ip]
    virtual_network_subnet_ids = [for s in azurerm_subnet.this : s.id]
  }

  blob_properties {
    delete_retention_policy {
      days = 7 # undo an accidental delete for a week
    }
    container_delete_retention_policy {
      days = 7
    }
  }

  tags = local.tags

  lifecycle {
    # `terraform destroy` on this stack fails on purpose. Full teardown removes the lock
    # and deletes the resource group with the Azure CLI instead (scripts/Remove-Lab.ps1).
    prevent_destroy = true
  }
}

resource "azurerm_storage_container" "this" {
  for_each              = local.containers
  name                  = each.value
  storage_account_id    = azurerm_storage_account.persist.id
  container_access_type = "private"
}

resource "azurerm_storage_management_policy" "retention" {
  storage_account_id = azurerm_storage_account.persist.id

  rule {
    name    = "expire-artifacts"
    enabled = true
    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["${local.containers.artifacts}/"]
    }
    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = var.retention_days.artifacts
      }
    }
  }

  rule {
    name    = "expire-build-metadata"
    enabled = true
    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["${local.containers.build_metadata}/"]
    }
    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = var.retention_days.build_metadata
      }
    }
  }

  rule {
    name    = "cool-then-expire-backups"
    enabled = true
    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["${local.containers.backups}/"]
    }
    actions {
      base_blob {
        # Cool is cheaper to store but has a 30-day minimum: deleting a cool blob earlier
        # bills the remaining days. With these defaults that's at most 7 days of cool storage
        # per backup, a fraction of a cent. The lesson works through the numbers.
        tier_to_cool_after_days_since_modification_greater_than = 7
        delete_after_days_since_modification_greater_than       = var.retention_days.backups
      }
    }
  }
}

# A lock protects the data from `az group delete` and portal deletes, which Terraform's
# prevent_destroy can't see. It sits on the account, not the group, so policy and role
# assignments at group scope can still change.
resource "azurerm_management_lock" "storage" {
  name       = "lock-p4lab-persist-storage"
  scope      = azurerm_storage_account.persist.id
  lock_level = "CanNotDelete"
  notes      = "Holds P4 backups and build artifacts between sessions. Remove only for full teardown (scripts/Remove-Lab.ps1 -Mode Full)."
}

# ---- Cost --------------------------------------------------------------------------------------

resource "azurerm_consumption_budget_resource_group" "persist" {
  name              = "budget-p4lab-persist-${var.environment}"
  resource_group_id = azurerm_resource_group.persist.id
  amount            = var.monthly_budget
  time_grain        = "Monthly"

  time_period {
    # Budgets must start on the first of a month. Fixed at creation; see ignore_changes.
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  notification {
    enabled        = true
    operator       = "GreaterThanOrEqualTo"
    threshold      = 80
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
  }

  notification {
    enabled        = true
    operator       = "GreaterThanOrEqualTo"
    threshold      = 100
    threshold_type = "Forecasted"
    contact_emails = [var.alert_email]
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}

# ---- Governance --------------------------------------------------------------------------------

data "azurerm_policy_definition" "allowed_locations" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition" "inherit_tag" {
  display_name = "Inherit a tag from the resource group if missing"
}

resource "azurerm_resource_group_policy_assignment" "allowed_locations" {
  name                 = "p4lab-allowed-locations"
  display_name         = "p4lab: resources only in ${var.location}"
  resource_group_id    = azurerm_resource_group.persist.id
  policy_definition_id = data.azurerm_policy_definition.allowed_locations.id
  parameters = jsonencode({
    listOfAllowedLocations = { value = [var.location] }
  })
  non_compliance_message {
    content = "The p4lab resource groups only allow resources in ${var.location}."
  }
}

# Modify-effect policies need an identity with permission to write tags.
resource "azurerm_resource_group_policy_assignment" "inherit_tag" {
  for_each             = toset(["project", "environment"])
  name                 = "p4lab-inherit-${each.key}"
  display_name         = "p4lab: inherit the '${each.key}' tag from the resource group"
  resource_group_id    = azurerm_resource_group.persist.id
  policy_definition_id = data.azurerm_policy_definition.inherit_tag.id
  location             = var.location
  parameters = jsonencode({
    tagName = { value = each.key }
  })

  identity {
    type = "SystemAssigned"
  }
}

# SECURITY: grants the policy's identity Tag Contributor on this resource group only.
# Verify: az role assignment list --scope <resource group id> -o table
resource "azurerm_role_assignment" "inherit_tag" {
  for_each             = azurerm_resource_group_policy_assignment.inherit_tag
  scope                = azurerm_resource_group.persist.id
  role_definition_name = "Tag Contributor"
  principal_id         = each.value.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}
