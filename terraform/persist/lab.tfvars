# Environment values for the persist stack. Not secret, safe to commit.
# Personal values (alert_email, workstation_ip) go in local.auto.tfvars, which is gitignored.
location       = "eastus2"
environment    = "lab"
monthly_budget = 2

retention_days = {
  artifacts      = 14
  build_metadata = 90
  backups        = 30
}
