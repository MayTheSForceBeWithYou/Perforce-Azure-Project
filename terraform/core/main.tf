# Core stack: everything that bills by the hour, destroyed at the end of every session.
# It finds the persist stack's resources by their deterministic names, so the two stacks
# share a naming contract instead of reading each other's state.

data "azurerm_client_config" "current" {}

locals {
  suffix = substr(sha256(lower(data.azurerm_client_config.current.subscription_id)), 0, 8)

  tags = {
    project     = "p4lab"
    environment = var.environment
    lifecycle   = "ephemeral"
    managed_by  = "terraform"
  }

  persist = {
    resource_group  = "rg-p4lab-persist-${var.environment}"
    storage_account = "stp4lab${var.environment}${local.suffix}"
    vnet            = "vnet-p4lab-${var.environment}"
    key_vault       = "kv-p4lab-${var.environment}-${local.suffix}"
  }
}

resource "azurerm_resource_group" "core" {
  name     = "rg-p4lab-core-${var.environment}"
  location = var.location
  tags     = local.tags
}

# ---- What the persist stack owns --------------------------------------------------------------

data "azurerm_resource_group" "persist" {
  name = local.persist.resource_group
}

data "azurerm_storage_account" "persist" {
  name                = local.persist.storage_account
  resource_group_name = local.persist.resource_group
}

data "azurerm_key_vault" "lab" {
  name                = local.persist.key_vault
  resource_group_name = local.persist.resource_group
}

data "azurerm_virtual_network" "lab" {
  name                = local.persist.vnet
  resource_group_name = local.persist.resource_group
}

data "azurerm_subnet" "this" {
  for_each             = { p4 = "snet-p4", build = "snet-build" }
  name                 = each.value
  virtual_network_name = local.persist.vnet
  resource_group_name  = local.persist.resource_group
}

data "azurerm_application_security_group" "this" {
  for_each            = toset(["p4", "jenkins", "agents"])
  name                = "asg-p4lab-${each.key}"
  resource_group_name = local.persist.resource_group
}

locals {
  # Container IDs for container-scoped role assignments.
  container_id = {
    for k, name in { backups = "p4-backups", artifacts = "artifacts", build_metadata = "build-metadata" } :
    k => "${data.azurerm_storage_account.persist.id}/blobServices/default/containers/${name}"
  }
}
