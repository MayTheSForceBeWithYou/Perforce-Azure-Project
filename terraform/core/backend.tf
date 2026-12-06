# Remote state in the account created by scripts/Initialize-TfState.ps1.
#   terraform init -backend-config=../.state-backend.hcl
terraform {
  backend "azurerm" {
    key = "core.tfstate"
  }
}
