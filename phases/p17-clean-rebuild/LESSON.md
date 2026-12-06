# Phase 17 · Clean rebuild from source control

[Course map](../../README.md#course-map) · Previous: [Phase 16](../p16-teardown/LESSON.md) · Next: [Phase 18, AZ-104 review →](../p18-az104-review/LESSON.md)

**You already know** that the lab is "configuration as code". **After this phase** you've proved it: from an empty subscription and a fresh clone of the repository, with nothing but your Azure sign-in, your SSH key and an email address, you've rebuilt the whole lab, timed it, and run a successful build. Anything the rebuild needed that wasn't in the repository is a gap you've written down.

## 1. Goal

Rebuild everything from the repository alone, measure how long it takes, and find out what the repository *doesn't* capture.

## 2. AZ-104 objectives practiced

Every objective the lab covers is exercised again, in dependency order, by the deployment. Watch for these in particular:

| Domain | Objective | Here |
|---|---|---|
| Identities and governance | Manage resource groups; implement and manage Azure Policy; apply tags; configure locks | The persist stack, from nothing |
| Storage | Create and configure storage accounts | The state account (by the CLI) and the persist account (by Terraform) |
| Compute | Create a virtual machine | Core, from nothing |
| Identities and governance | Manage built-in Azure roles | 8.4: role assignments take minutes to work, and the deployment waits for them |

**Exam traps to remember**

- A new **role assignment can take several minutes to take effect**. Automation that grants a role and uses it straight away needs to retry, not fail.
- **Soft-deleted names** block a rebuild: a Key Vault name in soft delete can't be reused until it's purged or its retention ends (phase 16 purged it).

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **A new server vs a restored one** | With no backup in `p4-backups`, `p4-restore.sh --if-new-server` does nothing and `seed-p4.sh` and `seed-game.sh` build the server from `config/p4/specs` and `game/`. With a backup (after a session teardown) the same command restores it, and the seed only adds what's missing. `Invoke-Configure.ps1 -FreshP4` forces the first path. |
| **A new server identity** | New TLS key and fingerprint, new server ID: every workstation must trust it again (`Enter-LabP4.ps1` does it) |

## 4. Prerequisites

- Phase 16: `Test-NoBillableResources.ps1` printed `Clean` (without `-AllowPersistent`).
- What you're allowed to bring, and nothing else:
  - the tools from phase 1 (`Test-Preflight.ps1` checks them);
  - your Azure sign-in (`az login`);
  - your SSH key pair `~/.ssh/p4lab_ed25519` (lost it? create a new one with phase 1's `ssh-keygen` command: nothing in Azure remembers the old one);
  - the email address for alerts;
  - the URL of your copy of the repository.

## 5. Estimated time

One to two hours, including the checks. The deployment's own time is what 8.3 measures.

> ❓ The author hasn't timed a full deployment against Azure. Record yours: it's the number a studio would call the **recovery time** for "we lost everything but Git".

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour** while it runs ($0.211 with the Windows agent), plus persist and state at cents a month ([cost model](../../reference/cost-model.md)). A two-hour rebuild and check: about $0.31. End the phase with a teardown (section 14).

## 7. Files

- The whole repository. In particular [`scripts/Deploy-Lab.ps1`](../../scripts/Deploy-Lab.ps1), which runs every other script in dependency order
- [The clean-rebuild checklist](../../reference/rebuild-checklist.md): what this phase does, as a list
- [The implementation checklist](../../reference/implementation-checklist.md): every component in dependency order, with the phase that explains it

## 8. Commands

### 8.1 A fresh clone, somewhere new

Use a new folder so nothing from your working copy (Terraform caches, `local.auto.tfvars`, backend settings) can help.

```powershell
git clone <<YOU SUPPLY: your repository URL>> "$HOME/p4lab-rebuild"
Set-Location "$HOME/p4lab-rebuild"
git status --ignored --short
```

🔮 **Predict:** which gitignored files exist in a fresh clone?

### 8.2 Preflight

```powershell
az login
./scripts/Test-Preflight.ps1
```

### 8.3 Deploy everything, timed

> ⚠️ **COST.** Starts billing for VMs, disks and public IPs until section 14.
>
> ⚠️ **SECURITY.** Creates public IPs, NSG rules and storage and Key Vault firewall rules that admit your workstation's public IP; grants the VMs' managed identities their data roles and you Key Vault Secrets Officer and Storage Blob Data Reader. Verify in 8.4 with `Test-Exposure.ps1` and `Test-LeastPrivilege.ps1`.

```powershell
$clock = [Diagnostics.Stopwatch]::StartNew()
./scripts/Deploy-Lab.ps1 -AlertEmail <<YOU SUPPLY: your alert email>>
$clock.Elapsed.ToString('hh\:mm\:ss')
```

Read each plan before you confirm it. Stop the clock when the health check prints, and write the time in `PROGRESS.md`.

🔮 **Predict:** which step takes longest? Which step waits for something other than Azure creating resources?

### 8.4 Prove it's the same lab

```powershell
./scripts/Test-LabHealth.ps1
./scripts/Test-Exposure.ps1
./phases/p15-security-review/Test-LeastPrivilege.ps1
./scripts/Enter-LabP4.ps1 -User dev1
p4 streams //game/...
p4 changes -m3 //game/main/...
./phases/p14-failure-injection/Start-LabBuild.ps1
```

Then open Jenkins (`./scripts/Open-LabJenkins.ps1`) and check that the build's `build-info.json` names the changelist you just saw.

### 8.5 What did you have to do by hand?

List every step that wasn't a script from the repository: a value you typed, a portal click, a wait, a retry, a fix. Each one is a gap between "in source control" and "reproducible". For each, decide: fix it in the repository, document it, or accept it.

### 8.6 Optional: prove the other recovery path

A full rebuild starts P4 from the seed. A session rebuild restores it from the last backup. Prove the second path still works on the rebuilt lab:

```powershell
./scripts/Enter-LabP4.ps1 -User dev1
# submit one small change (phase 8), and note its number
./scripts/Remove-Lab.ps1 -Mode Session
./scripts/Deploy-Lab.ps1
./scripts/Enter-LabP4.ps1 -User dev1
p4 changes -m1 //game/main/...
```

🔮 **Predict:** is your change there?

## 9. Expected output

- 8.1: `git status --ignored` prints nothing: a fresh clone has no ignored files. Everything personal is created by the deployment.
- 8.3: the same steps as your first deployment: preflight PASS lines; `Initialize-TfState.ps1` creating `rg-p4lab-tfstate` and its account; persist's plan creating the group, storage account, network, policy, budget, lock and Key Vault; `Key Vault not ready for you yet (role assignments take a few minutes). Retrying in 30 seconds...` possibly a few times; core's plan; and in the P4 configuration, from `p4-restore.sh` and `seed-game.sh`:

  ```text
  No backup in p4-backups yet: starting a new server.
  Imported. Change 2 on … by artist1@… 'Add art, audio and the three levels …'|Change 1 on … by dev1@… 'Import Lantern Keeper: source, …'
  ```

  (each line starts with a UTC time). What matters is **changes 1 and 2**: a new server, seeded from `game/`.

- 8.4: health with no FAIL lines; `Compliant`; `0 unexpected, 2 known finding(s)`; the `main` and development streams; changes 1 and 2 (or later ones if you've submitted since); the build succeeds, numbered from 1 again because Jenkins' history is new too.
- 8.6: your change is there: the session teardown backed it up and the deployment restored it.

## 10. Verification

- `Test-LabHealth.ps1` with no FAIL lines, `Test-Exposure.ps1` compliant, a successful build.
- `PROGRESS.md`: the deployment time, and the list from 8.5 with a decision for each item.

## 11. Explanation

### What "only the repository" means here

The repository holds every *decision*: Terraform for Azure, `config/` for the software, `game/` for the source, the specs for Perforce users and protections, the plugin lock file for Jenkins. It deliberately does **not** hold:

| Not in Git | Why | Where it comes from in a rebuild |
|---|---|---|
| Secrets | They'd be in every clone forever | `New-LabSecrets.ps1` generates new ones straight into Key Vault |
| Your email, IP and SSH public key | Personal, and they change | `Deploy-Lab.ps1` writes them to the gitignored `local.auto.tfvars` |
| Terraform state | It describes one deployment, not the design | `Initialize-TfState.ps1` creates an empty one |
| Depot history and build history | Data, not configuration | Restored from `p4-backups` after a session teardown; gone after a full one |

So a full rebuild reproduces the **system** exactly, and the **data** only as far back as the last backup you kept. A studio that must survive losing everything keeps a backup outside the subscription (phase 15, finding 6).

### Why the deployment is idempotent, and why that matters here

Every step checks before it changes anything: `Initialize-TfState.ps1` re-applies the same settings, Terraform plans against state, `New-LabSecrets.ps1` only creates missing secrets, `seed-p4.sh` and `seed-game.sh` skip what exists. That's what lets you run `Deploy-Lab.ps1` again after a failure without fearing a second, different result, and it's what `Deploy-Lab.ps1` proves when it plans each stack a second time and expects no changes.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `VaultAlreadyExists` or the vault name is "already in use" | The old vault is still soft-deleted | `az keyvault list-deleted`; purge it (`az keyvault purge --name …`), or finish phase 16 |
| The storage account name isn't available | The old account's name hasn't been released yet, or (unlikely) someone else took it | ❓ How long a deleted account's name stays unavailable isn't in the lab's sources: wait and retry, and record what you see |
| `Key Vault not ready for you yet…` repeats for minutes | Role assignment propagation | Normal; the script retries until its deadline. If it gives up, run `Deploy-Lab.ps1` again |
| `ssh`: `REMOTE HOST IDENTIFICATION HAS CHANGED` | Azure gave a new VM an IP your `known_hosts` remembers from an old one | Confirm it's the new VM's address (`az vm list-ip-addresses -g rg-p4lab-core-lab -o table`), then `ssh-keygen -R <that IP>` |
| Health check FAILs right after the deploy | cloud-init still installing packages | Wait five minutes, run `Test-LabHealth.ps1` again |
| `p4`: the server's fingerprint changed | A new server has a new TLS key | `Enter-LabP4.ps1` trusts the fingerprint it reads over SSH, which is the safe way to accept the change |

## 13. Checkpoint questions

1. Your rebuild took 35 minutes (say). What else would a studio count in its recovery time after losing everything but Git?
2. Why does a fresh clone have no `local.auto.tfvars`, and why is that safe?
3. What did the full rebuild lose for good, and what one design change would have kept it?
4. `Deploy-Lab.ps1` plans each stack again after applying and expects no changes. What kind of bug does that second plan catch?
5. Pick one item from your 8.5 list. Would you fix it in the repository, document it, or accept it? Why?

Answers: [`answers/p17-clean-rebuild/ANSWERS.md`](../../answers/p17-clean-rebuild/ANSWERS.md).

## 14. Cleanup

If you're going on to phase 18 straight away, you can keep the lab running for its evidence-gathering, but phase 18 doesn't need it. Otherwise:

```powershell
./scripts/Remove-Lab.ps1 -Mode Session    # keep persist for later sessions
./scripts/Remove-Lab.ps1 -Mode Full       # finished with the course
```

Delete the rebuild folder when you're done with it: `Remove-Item -Recurse "$HOME/p4lab-rebuild"`.
