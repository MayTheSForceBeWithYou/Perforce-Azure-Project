# Offline tests with a mocked azurerm provider: no sign-in, nothing created.
#   cd terraform/core; terraform init -backend=false; terraform test

mock_provider "azurerm" {
  # Use the mocked values during plan, so assertions can read IDs and principal IDs.
  override_during = plan

  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "11111111-2222-3333-4444-555555555555"
      tenant_id       = "00000000-0000-0000-0000-000000000000"
      object_id       = "aaaaaaaa-0000-0000-0000-000000000001"
    }
  }
  mock_data "azurerm_policy_definition" {
    defaults = { id = "/providers/Microsoft.Authorization/policyDefinitions/00000000-0000-0000-0000-000000000001" }
  }
  mock_data "azurerm_resource_group" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab" }
  }
  mock_data "azurerm_storage_account" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Storage/storageAccounts/stp4lablab666ff6cc" }
  }
  mock_data "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Network/virtualNetworks/vnet-p4lab-lab" }
  }
  mock_data "azurerm_subnet" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Network/virtualNetworks/vnet-p4lab-lab/subnets/snet-x" }
  }
  mock_data "azurerm_application_security_group" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-persist-lab/providers/Microsoft.Network/applicationSecurityGroups/asg-p4lab-x" }
  }
  mock_resource "azurerm_resource_group" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-core-lab" }
  }
  mock_resource "azurerm_key_vault" {
    defaults = { id = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-core-lab/providers/Microsoft.KeyVault/vaults/kv-p4lab-lab-666ff6cc" }
  }
  mock_resource "azurerm_linux_virtual_machine" {
    defaults = {
      id       = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-core-lab/providers/Microsoft.Compute/virtualMachines/vm-x"
      identity = { principal_id = "bbbbbbbb-0000-0000-0000-000000000001", tenant_id = "00000000-0000-0000-0000-000000000000" }
    }
  }
  mock_resource "azurerm_windows_virtual_machine" {
    defaults = {
      id       = "/subscriptions/11111111-2222-3333-4444-555555555555/resourceGroups/rg-p4lab-core-lab/providers/Microsoft.Compute/virtualMachines/vm-agent-win-01"
      identity = { principal_id = "bbbbbbbb-0000-0000-0000-000000000002", tenant_id = "00000000-0000-0000-0000-000000000000" }
    }
  }
  mock_resource "azurerm_resource_group_policy_assignment" {
    defaults = {
      identity = { principal_id = "cccccccc-0000-0000-0000-000000000001", tenant_id = "00000000-0000-0000-0000-000000000000" }
    }
  }
}

variables {
  alert_email    = "learner@example.com"
  workstation_ip = "203.0.113.10"
  # A throwaway public key generated for these tests; its private half was deleted.
  ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHX6kkI56TIJQZIF6AW2Hx7zDXtnDIdtvDDulg6sDcqz test-only-not-a-real-key"
}

run "default_lab" {
  command = plan

  assert {
    condition     = azurerm_resource_group.core.name == "rg-p4lab-core-lab" && azurerm_resource_group.core.tags["lifecycle"] == "ephemeral"
    error_message = "Core resource group name or lifecycle tag is wrong."
  }
  assert {
    condition     = azurerm_key_vault.lab.name == "kv-p4lab-lab-666ff6cc" && length(azurerm_key_vault.lab.name) <= 24
    error_message = "Key Vault name must follow the subscription-derived rule and fit in 24 characters."
  }
  assert {
    condition = (
      azurerm_key_vault.lab.rbac_authorization_enabled &&
      azurerm_key_vault.lab.network_acls[0].default_action == "Deny" &&
      contains(azurerm_key_vault.lab.network_acls[0].ip_rules, "203.0.113.10") &&
      length(azurerm_key_vault.lab.network_acls[0].virtual_network_subnet_ids) >= 1
    )
    error_message = "Key Vault must use RBAC and a deny-by-default firewall that admits the workstation and the lab subnets."
  }
  assert {
    condition     = length(module.linux_vm) == 3 && length(module.windows_vm) == 0
    error_message = "Default lab is three Linux VMs and no Windows agent."
  }
  assert {
    condition     = length(random_password.windows_admin) == 0
    error_message = "No Windows password should exist unless the Windows agent is deployed."
  }
  assert {
    condition     = azurerm_private_dns_zone_virtual_network_link.lab.registration_enabled
    error_message = "The private DNS zone must auto-register VM records."
  }
  assert {
    # Least privilege: VM identities only ever get data roles on a container or the vault.
    condition = alltrue([for k, r in azurerm_role_assignment.vm :
      contains(["Storage Blob Data Contributor", "Key Vault Secrets User"], r.role_definition_name) &&
      (strcontains(r.scope, "/blobServices/default/containers/") || strcontains(r.scope, "/Microsoft.KeyVault/vaults/"))
    ])
    error_message = "A VM identity got a role or scope wider than a container or the vault."
  }
  assert {
    condition     = length(azurerm_role_assignment.vm) == 5
    error_message = "Expected 5 VM grants: P4 backups + secrets, Jenkins secrets, agent artifacts + metadata."
  }
  assert {
    condition     = jsondecode(azurerm_resource_group_policy_assignment.allowed_vm_sizes.parameters).listOfAllowedSKUs.value[0] == "Standard_B2s"
    error_message = "The allowed-sizes policy must include the lab's VM size."
  }
  assert {
    condition     = azurerm_log_analytics_workspace.lab.daily_quota_gb == 0.5 && azurerm_log_analytics_workspace.lab.retention_in_days == 30
    error_message = "Log Analytics must have a daily cap and 30-day retention."
  }
  assert {
    condition     = azurerm_monitor_activity_log_alert.lock_deleted.criteria[0].operation_name == "Microsoft.Authorization/locks/delete"
    error_message = "The lock-deleted alert watches the wrong operation."
  }
}

run "with_windows_agent" {
  command = plan
  variables {
    deploy_windows_agent = true
  }

  assert {
    condition     = length(module.windows_vm) == 1 && length(azurerm_monitor_data_collection_rule.windows) == 1
    error_message = "Windows agent and its data collection rule should be planned."
  }
  assert {
    condition     = length(azurerm_role_assignment.vm) == 7
    error_message = "The Windows agent should add exactly two grants (artifacts, metadata)."
  }
}

run "rejects_ssh_key_path" {
  command = plan
  variables {
    ssh_public_key = "C:/Users/me/.ssh/p4lab_ed25519.pub"
  }
  expect_failures = [var.ssh_public_key]
}

run "rejects_reserved_admin_name" {
  command = plan
  variables {
    admin_username = "admin"
  }
  expect_failures = [var.admin_username]
}

run "rejects_bad_shutdown_time" {
  command = plan
  variables {
    shutdown_time = "25:00"
  }
  expect_failures = [var.shutdown_time]
}
