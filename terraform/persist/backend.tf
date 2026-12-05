# Remote state in the account created by scripts/Initialize-TfState.ps1.
# Everything except the key comes from the generated, gitignored backend file:
#   terraform init -backend-config=../.state-backend.hcl
terraform {
  backend "azurerm" {
    key = "persist.tfstate"
  }
}
