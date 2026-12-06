# Clean-rebuild checklist

Rebuilding the whole lab from an empty subscription and a fresh clone, using only the repository and secrets the scripts generate. [Phase 17](../phases/p17-clean-rebuild/LESSON.md) walks through it; the [implementation checklist](implementation-checklist.md) lists what gets built, in order.

## Before

- [ ] The subscription is clean: `./scripts/Test-NoBillableResources.ps1` (no `-AllowPersistent`) prints `Clean`.
- [ ] No soft-deleted lab vault holds the name: `az keyvault list-deleted --resource-type vault -o table`.
- [ ] You have exactly these, and nothing else from the previous build:
  - [ ] your Azure sign-in, with Owner on the subscription (phase 1 explains why);
  - [ ] `~/.ssh/p4lab_ed25519` and `.pub` (or a new pair: `ssh-keygen -t ed25519 -f "$HOME/.ssh/p4lab_ed25519" -C p4lab`);
  - [ ] an email address for alerts;
  - [ ] the repository URL.

## Build

- [ ] A fresh clone in a new folder; `git status --ignored --short` prints nothing.
- [ ] `./scripts/Test-Preflight.ps1`: no FAIL lines.
- [ ] `./scripts/Deploy-Lab.ps1 -AlertEmail <<YOU SUPPLY: your alert email>>`, timed. Read each plan before you confirm it.
  - [ ] The second plan of each stack shows no changes.
  - [ ] `New-LabSecrets.ps1` created every secret (they're all missing after a full teardown).
  - [ ] The P4 step says `No backup in p4-backups yet: starting a new server.` and the seed imports changes 1 and 2.

## Verify

- [ ] `./scripts/Test-LabHealth.ps1`: no FAIL lines (wait five minutes and repeat if cloud-init was still running).
- [ ] `./scripts/Test-Exposure.ps1`: `Compliant`.
- [ ] `./phases/p15-security-review/Test-LeastPrivilege.ps1`: `0 unexpected`.
- [ ] `./scripts/Enter-LabP4.ps1 -User dev1`, then `p4 streams //game/...` and `p4 changes -m3 //game/main/...`.
- [ ] `./phases/p14-failure-injection/Start-LabBuild.ps1`: the build succeeds and its `build-info.json` names the latest changelist.
- [ ] `PROGRESS.md`: the deployment time, and every manual step you needed, with a decision for each.

## After

- [ ] `./scripts/Remove-Lab.ps1 -Mode Session` (keep going) or `-Mode Full` (finished), then the [teardown checklist](teardown-checklist.md).
