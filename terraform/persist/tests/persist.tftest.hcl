# Offline tests: a mocked azurerm provider, so no Azure sign-in and nothing is created.
#   cd terraform/persist; terraform init -backend=false; terraform test

mock_provider "azurerm" {
  # Use the mocked values during plan, so assertions can read IDs.
  override_during = plan

  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "11111111-2222-3333-4444-555555555555"
      tenant_id       = "00000000-0000-0000-0000-000000000000"
      object_id       = "aaaaaaaa-0000-0000-0000-000000000001"
    }
  }
  mock_data "azurerm_policy_definition" {
    defaults = {
      id = "/providers/Microsoft.Authorization/policyDefinitions/00000000-0000-0000-0000-000000000001"
    }
  }
  mock_resource "azurerm_resource_group" {
    defaults = {
      id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab"
    }
  }
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Network/virtualNetworks/vnet-p4lab-lab/subnets/snet-x"
    }
  }
  mock_resource "azurerm_application_security_group" {
    defaults = {
      id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Network/applicationSecurityGroups/asg-p4lab-x"
    }
  }
  mock_resource "azurerm_key_vault" {
    defaults = {
      id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.KeyVault/vaults/kv-p4lab-lab-666ff6cc"
    }
  }
  mock_resource "azurerm_storage_account" {
    defaults = {
      id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Storage/storageAccounts/stp4lablab666ff6cc"
    }
  }
}

variables {
  alert_email    = "learner@example.com"
  workstation_ip = "203.0.113.10"
}

run "names_and_hardening" {
  command = plan

  assert {
    # Same suffix rule as scripts/lib/LabCommon.ps1 (its Pester test derives 666ff6cc
    # for this subscription id too).
    condition     = azurerm_storage_account.persist.name == "stp4lablab666ff6cc"
    error_message = "Storage account name doesn't follow the subscription-derived naming rule."
  }
  assert {
    condition     = azurerm_resource_group.persist.name == "rg-p4lab-persist-lab"
    error_message = "Unexpected resource group name."
  }
  assert {
    condition     = azurerm_storage_account.persist.shared_access_key_enabled == false && azurerm_storage_account.persist.allow_nested_items_to_be_public == false
    error_message = "Shared keys and public blobs must be disabled."
  }
  assert {
    condition     = azurerm_storage_account.persist.network_rules[0].default_action == "Deny" && contains(azurerm_storage_account.persist.network_rules[0].ip_rules, "203.0.113.10")
    error_message = "Storage firewall must deny by default and allow the workstation IP."
  }
  assert {
    condition     = length(azurerm_storage_container.this) == 3 && alltrue([for c in azurerm_storage_container.this : c.container_access_type == "private"])
    error_message = "Expected three private containers."
  }
  assert {
    condition     = azurerm_management_lock.storage.lock_level == "CanNotDelete"
    error_message = "The storage account must carry a CanNotDelete lock."
  }
  assert {
    condition     = azurerm_consumption_budget_resource_group.persist.amount == 2 && length(azurerm_consumption_budget_resource_group.persist.notification) == 2
    error_message = "Budget amount or notifications are wrong."
  }
  assert {
    condition     = alltrue([for k, v in azurerm_resource_group.persist.tags : v != ""]) && azurerm_resource_group.persist.tags["project"] == "p4lab"
    error_message = "Resource group must be tagged project=p4lab."
  }
  assert {
    condition     = jsondecode(azurerm_resource_group_policy_assignment.allowed_locations.parameters).listOfAllowedLocations.value == ["eastus2"]
    error_message = "Allowed-locations policy must allow only the lab region."
  }
  assert {
    condition     = length(azurerm_role_assignment.inherit_tag) == 2 && alltrue([for r in azurerm_role_assignment.inherit_tag : r.role_definition_name == "Tag Contributor"])
    error_message = "Each tag-inheritance policy needs Tag Contributor on the group, and nothing more."
  }
}

run "network_foundation" {
  command = plan

  assert {
    condition = alltrue([for s in azurerm_subnet.this :
      s.default_outbound_access_enabled == false &&
      toset([for e in s.service_endpoint : e.service]) == toset(["Microsoft.Storage", "Microsoft.KeyVault"])
    ])
    error_message = "Every lab subnet must be private and carry Storage and Key Vault service endpoints."
  }
  assert {
    condition     = length(azurerm_storage_account.persist.network_rules[0].virtual_network_subnet_ids) >= 1
    error_message = "The storage firewall must admit the lab subnets through VNet rules."
  }
  assert {
    # SECURITY: nothing is open to the whole internet. Every rule's source is either the
    # workstation address, an ASG, or (for the deny rule) the VNet itself.
    condition = alltrue(flatten([for n in azurerm_network_security_group.this : [for r in n.security_rule :
      !contains(["*", "Internet", "0.0.0.0/0"], coalesce(r.source_address_prefix, "asg"))
    ]]))
    error_message = "An NSG rule allows traffic from the whole internet."
  }
  assert {
    condition = alltrue([for n in azurerm_network_security_group.this :
      length([for r in n.security_rule : r if r.name == "deny-other-vnet-inbound" && r.access == "Deny" && r.priority == 4000]) == 1
    ])
    error_message = "Each NSG needs the explicit deny-other-vnet-inbound rule at priority 4000."
  }
  assert {
    condition = length([for r in azurerm_network_security_group.this["p4"].security_rule : r
    if r.destination_port_range == "1666" && r.source_address_prefix == "203.0.113.10"]) == 1
    error_message = "The P4 NSG must allow 1666 from the workstation."
  }
  assert {
    condition = length([for r in azurerm_network_security_group.this["build"].security_rule : r
    if r.destination_port_range == "8080" && r.source_address_prefix != null]) == 0
    error_message = "Jenkins' UI (8080) must never be opened to an address prefix; only ASGs reach it."
  }
}

run "rejects_cidr_for_workstation_ip" {
  command = plan
  variables {
    workstation_ip = "203.0.113.10/32"
  }
  expect_failures = [var.workstation_ip]
}

run "rejects_bad_email" {
  command = plan
  variables {
    alert_email = "not-an-email"
  }
  expect_failures = [var.alert_email]
}

run "rejects_bad_environment" {
  command = plan
  variables {
    environment = "Lab-1"
  }
  expect_failures = [var.environment]
}

run "key_vault" {
  command = plan

  assert {
    condition     = azurerm_key_vault.lab.name == "kv-p4lab-lab-666ff6cc" && length(azurerm_key_vault.lab.name) <= 24
    error_message = "Key Vault name must follow the subscription-derived rule and fit in 24 characters."
  }
  assert {
    condition = (
      azurerm_key_vault.lab.rbac_authorization_enabled &&
      azurerm_key_vault.lab.network_acls[0].default_action == "Deny" &&
      contains(azurerm_key_vault.lab.network_acls[0].ip_rules, "203.0.113.10") &&
      length(azurerm_key_vault.lab.network_acls[0].virtual_network_subnet_ids) >= 1 # the mock gives both subnets one id
    )
    error_message = "Key Vault must use RBAC and a deny-by-default firewall that admits the workstation and both lab subnets."
  }
  assert {
    condition     = azurerm_role_assignment.learner_secrets_officer.role_definition_name == "Key Vault Secrets Officer" && azurerm_role_assignment.learner_secrets_officer.scope == azurerm_key_vault.lab.id
    error_message = "You get Key Vault Secrets Officer on the vault only."
  }
}
