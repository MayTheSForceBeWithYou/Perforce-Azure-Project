# Terraform

Infrastructure as code for the lab. Two stacks with separate state: `persist/` (backups and artifacts, survives sessions) and `core/` (VMs and everything else, destroyed every session), plus local `modules/` and `optional/` exercises. Added in build step 2 onward; layout in [SPEC.md §4](../SPEC.md#4-repository-layout-planned-repository-root).

`terraform/.state-backend.hcl` is generated for your subscription by [`scripts/Initialize-TfState.ps1`](../scripts/Initialize-TfState.ps1) and is gitignored.
