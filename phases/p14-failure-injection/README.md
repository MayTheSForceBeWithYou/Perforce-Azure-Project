# Phase 14 exercises: break it, diagnose it, repair it

Start with [the phase 14 lesson](LESSON.md): it teaches the troubleshooting method and the order to work in. Eight faults, each in its own folder with a `README.md`, an `inject.ps1` that causes it and a `repair.ps1` that puts it right. Work through them in the rhythm the whole course uses: **predict, break, diagnose, repair, explain**. Read the symptoms, collect the evidence, and form a theory *before* you open the root cause.

| # | Fault | What breaks | You practice |
|---|---|---|---|
| [f01](f01-p4-permissions/README.md) | P4 permissions | Jenkins can't sync: its account lost access | `p4 protects`, the P4 server log, misleading error messages |
| [f02](f02-failed-sync/README.md) | Failed sync | A build pinned to a changelist that isn't in the stream | Changelist numbers, `@N` revision specifiers, pinned builds |
| [f03](f03-compile-failure/README.md) | Compile failure | A submitted syntax error | Build logs, `build-info.json`, `p4 describe`, `p4 undo` |
| [f04](f04-test-failure/README.md) | Test failure | A submitted rule change breaks a unit test | Test output, deciding whether the code or the test is wrong |
| [f05](f05-artifact-upload/README.md) | Artifact upload | The agent lost its Azure Storage role | Azure RBAC, Storage logs in Log Analytics, the Activity Log, Terraform drift |
| [f06](f06-network-access/README.md) | Network access | Your workstation's address no longer matches the NSG | Effective security rules, IP flow verify, `Update-AccessIp` |
| [f07](f07-identity-keyvault/README.md) | Identity | Jenkins can't read its secrets from Key Vault | Managed identities, Key Vault audit logs, systemd logs |
| [f08](f08-storage-soft-delete/README.md) | Storage | A build record was deleted | Blob soft delete, finding who deleted what |

## Rules

- **One fault at a time.** Repair each before you start the next: several at once produce symptoms none of these READMEs describe.
- **The lab must be deployed and healthy first**: `scripts/Test-LabHealth.ps1` with no FAIL lines, and at least one successful build. If something is already broken, fix that first.
- **Cost:** the faults add nothing to your bill. The time you spend does: the core stack bills by the hour (`scripts/Get-LabCostEstimate.ps1`). Tear down with `scripts/Remove-Lab.ps1 -Mode Session` when you stop.
- Every script supports `-WhatIf` (shows what it would do) and asks before it changes anything. The faults change only your lab, and only in ways the repair reverses.

## Shared pieces

- [`faults.sh`](faults.sh): the actions the scripts run on the VMs (copied over SSH, run as root).
- [`FaultLab.ps1`](FaultLab.ps1): PowerShell helpers the scripts share.
- [`Start-LabBuild.ps1`](Start-LabBuild.ps1): starts a build without the Jenkins UI (`-Changelist N` to pin one).

The faults about Perforce and the pipeline (f01–f04) were also run against a real P4 Server and Jenkins by [`tests/integration/run-local-pipeline.sh`](../../tests/integration/run-local-pipeline.sh): the symptoms quoted in those READMEs are what that run printed. The Azure faults (f05–f08) need a deployed lab and haven't been run by the author.
