# Policy, tags and budget for the core resource group.

data "azurerm_policy_definition" "allowed_locations" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition" "allowed_vm_sizes" {
  display_name = "Allowed virtual machine size SKUs"
}

data "azurerm_policy_definition" "inherit_tag" {
  display_name = "Inherit a tag from the resource group if missing"
}

resource "azurerm_resource_group_policy_assignment" "allowed_locations" {
  name                 = "p4lab-allowed-locations"
  display_name         = "p4lab: resources only in ${var.location}"
  resource_group_id    = azurerm_resource_group.core.id
  policy_definition_id = data.azurerm_policy_definition.allowed_locations.id
  parameters = jsonencode({
    listOfAllowedLocations = { value = [var.location] }
  })
  non_compliance_message {
    content = "The p4lab resource groups only allow resources in ${var.location}."
  }
}

resource "azurerm_resource_group_policy_assignment" "allowed_vm_sizes" {
  name                 = "p4lab-allowed-vm-sizes"
  display_name         = "p4lab: small burstable VM sizes only"
  resource_group_id    = azurerm_resource_group.core.id
  policy_definition_id = data.azurerm_policy_definition.allowed_vm_sizes.id
  parameters = jsonencode({
    listOfAllowedSKUs = { value = var.allowed_vm_sizes }
  })
  non_compliance_message {
    content = "Only these VM sizes are allowed in the p4lab: ${join(", ", var.allowed_vm_sizes)}. Bigger sizes cost more than this lab needs."
  }
}

resource "azurerm_resource_group_policy_assignment" "inherit_tag" {
  for_each             = toset(["project", "environment"])
  name                 = "p4lab-inherit-${each.key}"
  display_name         = "p4lab: inherit the '${each.key}' tag from the resource group"
  resource_group_id    = azurerm_resource_group.core.id
  policy_definition_id = data.azurerm_policy_definition.inherit_tag.id
  location             = var.location
  parameters = jsonencode({
    tagName = { value = each.key }
  })
  identity {
    type = "SystemAssigned"
  }
}

# SECURITY: Tag Contributor for each policy identity, on this resource group only.
resource "azurerm_role_assignment" "inherit_tag" {
  for_each             = azurerm_resource_group_policy_assignment.inherit_tag
  scope                = azurerm_resource_group.core.id
  role_definition_name = "Tag Contributor"
  principal_id         = each.value.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_consumption_budget_resource_group" "core" {
  name              = "budget-p4lab-core-${var.environment}"
  resource_group_id = azurerm_resource_group.core.id
  amount            = var.monthly_budget
  time_grain        = "Monthly"

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  notification {
    enabled        = true
    operator       = "GreaterThanOrEqualTo"
    threshold      = 50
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
