# Environment values for the core stack. Not secret, safe to commit.
# Personal values (alert_email, workstation_ip, ssh_public_key) go in local.auto.tfvars.
location             = "eastus2"
environment          = "lab"
vm_size              = "Standard_B2s"
deploy_windows_agent = false
windows_vm_size      = "Standard_B2s"
p4_data_disk_gb      = 32
encryption_at_host   = false
shutdown_time        = "2200"
shutdown_timezone    = "UTC"
monthly_budget       = 20
log_daily_cap_gb     = 0.5
