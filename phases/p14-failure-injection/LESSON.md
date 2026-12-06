# Phase 14 · Failure injection and troubleshooting

[Course map](../../README.md#course-map) · Previous: [Phase 13](../p13-backup-and-dr/LESSON.md) · Next: [Phase 15, security review →](../p15-security-review/LESSON.md)

**You already know** every part of the lab from the inside. **After this phase** you've diagnosed eight realistic failures across Perforce, Jenkins, networking, identity and storage, from the symptom to the root cause, using evidence rather than guesses, and repaired each one the way the lab says configuration must be repaired: from the repository.

## 1. Goal

Practise one troubleshooting method on eight faults, until it's a habit: **symptom → layer → evidence → theory → test → repair → verify → prevent**.

## 2. AZ-104 objectives practiced

| Domain | Objective | Fault |
|---|---|---|
| Identities and governance | Manage role assignments; interpret access | [f05](f05-artifact-upload/README.md), [f07](f07-identity-keyvault/README.md) |
| Storage | Blob soft delete; storage access and logs | [f05](f05-artifact-upload/README.md), [f08](f08-storage-soft-delete/README.md) |
| Networking | Evaluate effective security rules; IP flow verify | [f06](f06-network-access/README.md) |
| Monitor and maintain Azure resources | Query logs; the activity log | f05–f08 |

**Exam traps to remember**

- **Effective security rules** combine the NIC's NSG and the subnet's NSG; IP flow verify (Network Watcher) answers "would this packet be allowed, and by which rule?" without sending one.
- A role assignment removed **outside Terraform** is **drift**: Terraform's next plan shows it being added back. Repairing by hand fixes today; repairing from code fixes tomorrow too.
- **Blob soft delete** protects blobs from deletion for the retention period; **container soft delete** protects containers. Neither protects against overwriting (that's versioning).

## 3. Perforce concepts introduced

| Concept | Fault |
|---|---|
| **The protections table** decides access; with no matching line, a login fails *as if the password were wrong* | [f01](f01-p4-permissions/README.md) |
| **`@N` means "as of N"**: a changelist that isn't in the stream syncs something else, silently | [f02](f02-failed-sync/README.md) |
| **`p4 undo`**: a new changelist that reverses a submitted one, keeping history | [f03](f03-compile-failure/README.md), [f04](f04-test-failure/README.md) |

## 4. Prerequisites

- Phases 9–13. The lab healthy: `./scripts/Test-LabHealth.ps1` with no FAIL lines, and at least one successful build.
- The rules in [the exercise index](README.md#rules): **one fault at a time**.

## 5. Estimated time

30–45 minutes per fault; four to six hours for all eight. Split them across sessions: each one starts and ends with a healthy lab.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. The faults add nothing to the bill. Log queries (f05, f07, f08) are covered by the workspace's included retention.

## 7. Files

- [The exercise index](README.md) and the eight fault folders, each with `README.md`, `inject.ps1` and `repair.ps1`
- [`faults.sh`](faults.sh) (what runs on the VMs), [`FaultLab.ps1`](FaultLab.ps1) (shared PowerShell), [`Start-LabBuild.ps1`](Start-LabBuild.ps1)
- [`tests/integration/run-local-pipeline.sh`](../../tests/integration/run-local-pipeline.sh): runs f01–f04 against a real P4 Server and Jenkins on every test run

## 8. Commands

### 8.1 Start from a known-good state

```powershell
./scripts/Test-LabHealth.ps1
./phases/p14-failure-injection/Start-LabBuild.ps1
```

Wait for the build to succeed. Note its number and changelist: it's your baseline.

### 8.2 See what a fault will do, before it does it

```powershell
./phases/p14-failure-injection/f01-p4-permissions/inject.ps1 -WhatIf
```

### 8.3 Work through the faults

Open each README and follow it. Recommended order (each builds on the skills of the one before):

| Order | Fault | Layer | Main evidence |
|---|---|---|---|
| 1 | [f03 compile failure](f03-compile-failure/README.md) | Code | Jenkins console, `build-info.json`, `p4 describe` |
| 2 | [f04 test failure](f04-test-failure/README.md) | Code | Test output |
| 3 | [f02 failed sync](f02-failed-sync/README.md) | Pipeline | The synced changelist vs the requested one |
| 4 | [f01 P4 permissions](f01-p4-permissions/README.md) | Perforce | `p4 protects`, the P4 server log |
| 5 | [f06 network access](f06-network-access/README.md) | Network | Effective rules, IP flow verify |
| 6 | [f07 identity](f07-identity-keyvault/README.md) | Identity | `journalctl`, Key Vault audit log |
| 7 | [f05 artifact upload](f05-artifact-upload/README.md) | Identity and storage | `StorageBlobLogs`, the activity log, `terraform plan` |
| 8 | [f08 storage](f08-storage-soft-delete/README.md) | Storage | Soft-deleted blobs, `StorageBlobLogs` |

For each one, before you open the root cause, write in `PROGRESS.md`: the symptom, the layer you suspect, the evidence that convinced you, and your theory. Then open the `<details>` and compare.

🔮 **Predict** before every `inject.ps1`: which stage of the build fails (or which command), and what the first error message says.

### 8.4 After each repair

```powershell
./scripts/Test-LabHealth.ps1
./phases/p14-failure-injection/Start-LabBuild.ps1
```

## 9. Expected output

Each README's **What you'll see** shows the real symptom. For f01–f04 it's what the end-to-end test printed against P4 Server 2026.2 and Jenkins 2.580.3; its summary, from the run on 2026-12-06:

```text
PASS f01: with the build group's read access removed, build #4 fails in Sync
PASS f01: protect-restore (protect.txt) repairs it: build #5 succeeds
PASS f02: a build pinned to changelist 999999 fails in Sync
PASS submit-compile-error: the submit starts build #7, which fails in the compile step
PASS undo-last-fault (p4 undo) repairs it: build #8 succeeds
PASS submit-test-failure: the submit starts build #9, which fails in the test step
PASS undo-last-fault (p4 undo) repairs it: build #10 succeeds
PASS fault exercises left no workspaces behind (3 in use)
```

f05–f08 need Azure and **haven't been run by the author** (❓): their READMEs describe what the services document. If what you see differs, that's evidence too: record it.

## 10. Verification

After the last fault: `Test-LabHealth.ps1` with no FAIL lines, a successful build, and in `PROGRESS.md` eight rows with symptom, layer, evidence, your theory, the real root cause and the repair.

## 11. Explanation

### The method

1. **Symptom.** Exactly what failed, and the exact message. Copy it; don't paraphrase it.
2. **Layer.** Which part of the system produced the message? Code (compile, test), pipeline (Jenkins, the plugin), Perforce (protections, streams), network (NSG, DNS), identity (RBAC, managed identity), storage (firewall, soft delete).
3. **Evidence.** From the layer's own logs, in the order the request travelled. The table below says where each layer writes.
4. **Theory**, one at a time, that explains *all* the evidence.
5. **Test** the theory with a read-only command before changing anything.
6. **Repair** from the source of truth: the repository (`protect.txt`, Terraform, `Update-AccessIp.ps1`) or the history (`p4 undo`). A hand fix that the next deployment overwrites isn't a repair.
7. **Verify** with the same check that showed the symptom, then the health check.
8. **Prevent**: what check, alert or design change would have caught it earlier? Each README has a **Prevent** section.

### Where each layer writes its evidence

| Layer | Where | How |
|---|---|---|
| Build | Jenkins console, `build-info.json` (archived and in `build-metadata`) | UI; phase 11's download |
| Jenkins itself | `journalctl -u jenkins` on the controller | SSH |
| Agent connection | **Manage Jenkins → Nodes → agent → Log** | UI |
| Perforce | `/p4/logs/log`; `p4 protects -u <user>` as a super user | SSH; `Enter-LabP4.ps1 -User p4admin` |
| P4 trigger | syslog, tag `p4-notify-jenkins` | `journalctl -t p4-notify-jenkins`, or `Syslog` in Log Analytics |
| Network | Effective security rules, IP flow verify | `az network nic list-effective-nsg`, `az network watcher test-ip-flow` |
| Identity | Role assignments; Key Vault audit log | `az role assignment list`; `AzureDiagnostics` / `AZKVAuditLogs` |
| Storage | `StorageBlobLogs` (who, what, which status) | Log Analytics |
| Control plane | The activity log (who changed which resource) | `az monitor activity-log list` |

### Messages that point the wrong way

- **f01**: P4 says "password invalid or unset" for a user with no protections line, so it doesn't reveal which accounts exist or what they may do. The fix is never to change the password.
- **f02**: before the lab's check, a wrong changelist didn't fail at all: it built something else and reported success. The worst failures are the quiet ones.
- **f07**: Jenkins fails at its *next restart*, not when the role is removed: the secrets were already in memory. Cause and symptom can be hours apart.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `inject.ps1`: `rg-p4lab-core-lab doesn't exist` | Core isn't deployed | Start a session |
| `inject.ps1`: `<vm> isn't running` | Auto-shutdown at 22:00 UTC, or stopped | `az vm start -g rg-p4lab-core-lab -n <vm>` |
| A symptom no README describes | Two faults at once, or the lab wasn't healthy first | Run every `repair.ps1` you've used, then `Test-LabHealth.ps1` |
| `repair.ps1` of f05 or f06 shows other changes in the Terraform plan | Something else drifted too | Read the plan; apply only if every change is one you understand |

## 13. Checkpoint questions

1. Why does the method test a theory with a read-only command before repairing?
2. f05's role assignment was deleted in the portal. Why is re-applying Terraform a better repair than adding the role back in the portal?
3. Which evidence tells you whether a failed build is the code's fault or the platform's?
4. A colleague says "the build is broken" and nothing else. What three things do you ask for first?
5. Pick one fault and design a check or alert that would have caught it before a person noticed.

Answers: [`answers/p14-failure-injection/ANSWERS.md`](../../answers/p14-failure-injection/ANSWERS.md).

## 14. Cleanup

Every fault has a `repair.ps1`: make sure you ran it for each one you injected. f08's undelete restores the blob; f05 and f06 re-apply Terraform. End the session with `./scripts/Remove-Lab.ps1 -Mode Session`.
