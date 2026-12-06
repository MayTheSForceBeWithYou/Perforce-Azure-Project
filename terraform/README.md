# Terraform

Infrastructure as code for the lab. Two stacks with separate state: `persist/` (backups and artifacts, survives sessions) and `core/` (VMs and everything else, destroyed every session), plus local `modules/` and `optional/` exercises. Layout in [SPEC.md §4](../SPEC.md#4-repository-layout-planned-repository-root).

| Stack | State key | Status |
|---|---|---|
| [`persist/`](persist/main.tf) | `persist.tfstate` | written (build steps 2–3: storage, network foundation) |
| [`core/`](core/main.tf) | `core.tfstate` | written (build step 3) |

Normally you deploy and tear down with [`scripts/Deploy-Lab.ps1`](../scripts/Deploy-Lab.ps1) and [`scripts/Remove-Lab.ps1`](../scripts/Remove-Lab.ps1). Running a stack by hand does the same steps:

```powershell
$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
Copy-Item terraform/persist/local.auto.tfvars.example terraform/persist/local.auto.tfvars   # then edit it
terraform -chdir=terraform/persist init -backend-config=../.state-backend.hcl
terraform -chdir=terraform/persist plan -var-file=lab.tfvars -out=tfplan
```

Offline checks need no sign-in: `terraform -chdir=terraform/persist init -backend=false`, then `validate` and `test` (the tests mock the azurerm provider).

`terraform/.state-backend.hcl` is generated for your subscription by [`scripts/Initialize-TfState.ps1`](../scripts/Initialize-TfState.ps1) and is gitignored.
