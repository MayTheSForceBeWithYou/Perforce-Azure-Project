# Log Analytics, the data collection rule the VMs' Azure Monitor Agent uses, an action group,
# and a few alerts. Phase 12 builds on this.

resource "azurerm_log_analytics_workspace" "lab" {
  name                = "log-p4lab-${var.environment}"
  resource_group_name = azurerm_resource_group.core.name
  location            = azurerm_resource_group.core.location
  sku                 = "PerGB2018"
  retention_in_days   = 30 # inside the included analytics retention (see reference/verified-facts.md)
  daily_quota_gb      = var.log_daily_cap_gb
  tags                = local.tags
}

resource "azurerm_monitor_action_group" "lab" {
  name                = "ag-p4lab-${var.environment}"
  resource_group_name = azurerm_resource_group.core.name
  short_name          = "p4lab"
  tags                = local.tags

  email_receiver {
    name                    = "learner"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }
}

resource "azurerm_monitor_data_collection_rule" "linux" {
  name                = "dcr-p4lab-linux-${var.environment}"
  resource_group_name = azurerm_resource_group.core.name
  location            = azurerm_resource_group.core.location
  kind                = "Linux"
  tags                = local.tags

  destinations {
    log_analytics {
      name                  = "law"
      workspace_resource_id = azurerm_log_analytics_workspace.lab.id
    }
  }

  data_flow {
    streams      = ["Microsoft-Syslog", "Microsoft-Perf"]
    destinations = ["law"]
  }

  data_sources {
    syslog {
      name           = "syslog"
      streams        = ["Microsoft-Syslog"]
      facility_names = ["auth", "authpriv", "daemon", "kern", "syslog", "user"]
      log_levels     = ["Warning", "Error", "Critical", "Alert", "Emergency", "Notice", "Info"]
    }
    performance_counter {
      name                          = "perf"
      streams                       = ["Microsoft-Perf"]
      sampling_frequency_in_seconds = 60
      counter_specifiers = [
        "Processor(*)\\% Processor Time",
        "Memory(*)\\% Used Memory",
        "Logical Disk(*)\\% Used Space",
        "Logical Disk(*)\\Disk Transfers/sec",
        "Network(*)\\Total Bytes Transmitted",
      ]
    }
  }
}

resource "azurerm_monitor_data_collection_rule" "windows" {
  count               = var.deploy_windows_agent ? 1 : 0
  name                = "dcr-p4lab-windows-${var.environment}"
  resource_group_name = azurerm_resource_group.core.name
  location            = azurerm_resource_group.core.location
  kind                = "Windows"
  tags                = local.tags

  destinations {
    log_analytics {
      name                  = "law"
      workspace_resource_id = azurerm_log_analytics_workspace.lab.id
    }
  }

  data_flow {
    streams      = ["Microsoft-Event", "Microsoft-Perf"]
    destinations = ["law"]
  }

  data_sources {
    windows_event_log {
      name           = "events"
      streams        = ["Microsoft-Event"]
      x_path_queries = ["System!*[System[(Level=1 or Level=2 or Level=3)]]", "Application!*[System[(Level=1 or Level=2 or Level=3)]]"]
    }
    performance_counter {
      name                          = "perf"
      streams                       = ["Microsoft-Perf"]
      sampling_frequency_in_seconds = 60
      counter_specifiers            = ["\\Processor(_Total)\\% Processor Time", "\\Memory\\% Committed Bytes In Use", "\\LogicalDisk(_Total)\\% Free Space"]
    }
  }
}

# One alert rule covers every VM in the resource group.
resource "azurerm_monitor_metric_alert" "cpu" {
  name                     = "alert-p4lab-vm-cpu"
  resource_group_name      = azurerm_resource_group.core.name
  scopes                   = [azurerm_resource_group.core.id]
  target_resource_type     = "Microsoft.Compute/virtualMachines"
  target_resource_location = var.location
  description              = "A lab VM averaged over 90% CPU for 15 minutes. B-series VMs throttle to their base CPU when burst credits run out."
  severity                 = 3
  frequency                = "PT5M"
  window_size              = "PT15M"
  tags                     = local.tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 90
  }

  action {
    action_group_id = azurerm_monitor_action_group.lab.id
  }
}

# Someone removed a lock in the persist resource group: that's the step before deleting
# backups, so it should never happen by surprise.
resource "azurerm_monitor_activity_log_alert" "lock_deleted" {
  name                = "alert-p4lab-lock-deleted"
  resource_group_name = azurerm_resource_group.core.name
  location            = "global"
  scopes              = [data.azurerm_resource_group.persist.id]
  description         = "A management lock was deleted in the persist resource group."
  tags                = local.tags

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Authorization/locks/delete"
  }

  action {
    action_group_id = azurerm_monitor_action_group.lab.id
  }
}

# Key Vault audit log: who read which secret, and when.
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  name                       = "diag-to-law"
  target_resource_id         = data.azurerm_key_vault.lab.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.lab.id

  enabled_log {
    category = "AuditEvent"
  }
}

# Blob access log for the persist account (reads, writes, deletes, and denied requests).
resource "azurerm_monitor_diagnostic_setting" "persist_blob" {
  name                       = "diag-to-law-core"
  target_resource_id         = "${data.azurerm_storage_account.persist.id}/blobServices/default"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.lab.id

  enabled_log {
    category = "StorageRead"
  }
  enabled_log {
    category = "StorageWrite"
  }
  enabled_log {
    category = "StorageDelete"
  }
}
