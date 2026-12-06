# Phase 10 · The Perforce-to-Jenkins pipeline

[Course map](../../README.md#course-map) · Previous: [Phase 9](../p09-jenkins/LESSON.md) · Next: [Phase 11, artifacts and provenance →](../p11-artifacts-and-provenance/LESSON.md)

**You already know** what a CI pipeline is. **After this phase** a submit to `//game/main` starts a build within seconds, every build is pinned to one exact changelist, and you know what happens, and what to do, when the trigger can't reach Jenkins.

## 1. Goal

Build the game from Perforce: by hand for a chosen changelist, and automatically on every submit. Then break the automatic path and recover.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Networking | Configure NSG and ASG rules | `allow-trigger-from-p4`: the P4 server's ASG may reach Jenkins on 8080, inside the VNet |
| Identities and governance | Managed identities | The P4 VM reads the trigger's API token from Key Vault with its own identity at every submit |
| Networking | Azure DNS (private zones) | The trigger and the P4 credential use `vm-*.p4lab.internal` names, which survive a rebuild with new addresses |

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **Trigger types**: `change-submit` runs *before* the submit commits and can refuse it; `change-commit` runs *after*, and can't | `check-submit` (phase 7) refuses; `notify-jenkins` only reports |
| **Building a changelist**: `@N` means "the files as of changelist N" | Each build syncs exactly one changelist and says so in its name: `#3 cl6` |
| **Changelist numbers have gaps**: a number is used when a change is created, even if its submit is refused or it's deleted | Don't compute changelist numbers: list them with `p4 changes` |
| **The pipeline is versioned with the code**: `//game/main/Jenkinsfile` | A pipeline change is a submit, reviewed like any other |

## 4. Prerequisites

- Phase 9: Jenkins running, `agent-linux-01` online, the trigger token in Key Vault (`Test-LabHealth.ps1` passes **P4 trigger token**).
- A `dev1` workspace on `//game/main` (phase 8, 8.2). If you deleted it, recreate it as phase 8 shows.
- Two terminals: one with `Open-LabJenkins.ps1` running (the tunnel), one for `p4` and scripts.

## 5. Estimated time

60 minutes.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. Each build also writes two blobs to persist storage (phase 11): fractions of a cent.

## 7. Files

- [`game/Jenkinsfile`](../../game/Jenkinsfile): the pipeline (sync a changelist → build and test → archive → publish)
- [`config/jenkins/jobs/lantern-keeper.groovy`](../../config/jenkins/jobs/lantern-keeper.groovy): the job that runs it, and its trigger
- [`config/p4/triggers/notify-jenkins.sh`](../../config/p4/triggers/notify-jenkins.sh) and [`config/p4/specs/triggers.txt`](../../config/p4/specs/triggers.txt): the submit trigger
- [`config/p4/p4lab.env`](../../config/p4/p4lab.env): `JENKINS_TRIGGER_URL`, `P4PORT_PUBLISHED`
- [`game/tools/build.py`](../../game/tools/build.py): what the build stage runs
- [`phases/p14-failure-injection/Start-LabBuild.ps1`](../p14-failure-injection/Start-LabBuild.ps1): start a build from your terminal

## 8. Commands

In the `p4` terminal, connect as the super user first:

```powershell
./scripts/Enter-LabP4.ps1 -User p4admin
```

### 8.1 The pipeline lives in Perforce

```powershell
p4 filelog -m3 //game/main/Jenkinsfile
p4 print -q //game/main/Jenkinsfile | Select-Object -First 30
p4 triggers -o | Select-String -Pattern '^\s+\S+ change-'
```

🔮 **Predict:** if `dev1` submits a change to the Jenkinsfile, which build is the first to use it?

### 8.2 A pinned build, by hand

Find the two changelists the game was imported in (oldest first):

```powershell
p4 changes -r -m2 //game/main/...
```

The first is the code, the second the generated assets. 🔮 **Predict:** what happens when you build the **first** one?

```powershell
./phases/p14-failure-injection/Start-LabBuild.ps1 -Changelist <<YOU SUPPLY: the code-only changelist>>
```

Watch it in the UI (`http://localhost:8080/job/lantern-keeper/`), then open the build's **Console Output** and its archived `build-info.json`. Now build the second one, and then the newest change without a pin:

```powershell
./phases/p14-failure-injection/Start-LabBuild.ps1 -Changelist <<YOU SUPPLY: the assets changelist>>
./phases/p14-failure-injection/Start-LabBuild.ps1
```

### 8.3 A submit starts a build

In a second terminal, as `dev1`:

```powershell
./scripts/Enter-LabP4.ps1 -User dev1
$env:P4CLIENT = 'ws-dev1'
cd C:\p4ws\ws-dev1
p4 sync
p4 edit docs/design.md
Add-Content docs/design.md "`nBuilt by the pipeline in phase 10."
p4 submit -d "Docs: phase 10 pipeline test"
```

🔮 **Predict:** how many seconds until the build appears in Jenkins? What will its name be?

Then see what the trigger did, on the P4 VM:

```powershell
$core = 'rg-p4lab-core-lab'
$p4Ip = az vm show -d -g $core -n vm-p4-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "journalctl -t p4-notify-jenkins -n 5 --no-pager"
```

### 8.4 Break it: Jenkins isn't there

```powershell
$jenkinsIp = az vm show -d -g $core -n vm-jenkins-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$jenkinsIp sudo systemctl stop jenkins
```

🔮 **Predict:** will `dev1`'s next submit succeed?

As `dev1`, edit and submit `docs/design.md` again (as in 8.3). Then:

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "journalctl -t p4-notify-jenkins -n 3 --no-pager"
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$jenkinsIp sudo systemctl start jenkins
```

Reconnect the tunnel (`Open-LabJenkins.ps1`). 🔮 **Predict:** now that Jenkins is back, will it build the change it missed by itself?

Recover by hand, then check that the newest build is your missed change:

```powershell
./phases/p14-failure-injection/Start-LabBuild.ps1
p4 changes -m1 //game/main/...
```

### 8.5 What the builds cost in workspaces

```powershell
p4 clients
```

### 8.6 Optional: the same change on Windows

If you deployed the Windows agent in phase 9 (8.7): in the UI, **Build with Parameters** with the same `CHANGELIST` as a Linux build and `AGENT_LABEL` = `windows`. Compare the two builds' `inputs_sha256` in `build-info.json`.

> ❓ **Untested**, like the Windows agent itself. Record what you find in `PROGRESS.md`.

## 9. Expected output

From the end-to-end test (`tests/integration/run-local-pipeline.sh`), where the same scripts run against a real P4 Server 2026.2 and Jenkins 2.580.3. Your changelist numbers will differ.

- 8.1: the trigger table holds both lines:

  ```text
  check-submit change-submit //game/... "python3 /p4/triggers/check-submit.py %change%"
  notify-jenkins change-commit //game/main/... "/p4/triggers/notify-jenkins.sh %change%"
  ```

- 8.2: the code-only build fails in the **assets** step, as it should (the assets weren't submitted yet). Its `build-info.json`:

  ```text
  "changelist": "3",
  "result": "FAILURE",
  "failed_step": "assets",
  "message": "missing asset art/tiles.png (sync it from Perforce, or use --generate-assets)",
  ```

  The assets build succeeds. Its console shows the pinned sync and the build:

  ```text
  P4 Task: syncing files at change: 4
  ... totalFileSize 10462316
  ... totalFileCount 8
  + python3 tools/build.py --changelist 4 --build-number 2 --stream //game/main --agent agent-linux-01 --out out
  ==> compile
  ==> assets
  ==> test
  Ran 23 tests in 0.256s
  OK
  ==> package
  ==> SUCCESS: changelist 4, build 2 -> out/build-info.json
  ```

  On Azure the console then shows `Published https://stp4lablab….blob.core.windows.net/…` twice (phase 11); the local test has no storage account and prints `Not publishing: STORAGE_ACCOUNT is not set …` instead. Builds are named `#<build> cl<changelist>`.
- 8.3: a build named `#<n> cl<your change>`, started within seconds, cause **Started by an SCM change**. The trigger's log: `change <N>: sent to http://vm-jenkins-01.p4lab.internal:8080/p4/change`.
- 8.4: the submit **succeeds**. The trigger's log says `change <N>: Jenkins didn't accept the notification (…)`. Jenkins builds nothing when it comes back, until you start a build; then the build is your missed change.
- 8.5: two workspaces for the job, `jenkins-agent-linux-01-lantern-keeper` (where builds sync) and `jenkins-master-lantern-keeper` (the controller's, for polling), plus your own.

## 10. Verification

`./scripts/Test-LabHealth.ps1` passes as in phase 9. In Jenkins, the job page lists your builds with their changelists. Record phase 10 in [`PROGRESS.md`](../../PROGRESS.md): the build numbers and changelists of 8.2–8.4, and how many seconds the triggered build took to start.

## 11. Explanation

### From submit to build

```mermaid
sequenceDiagram
    participant Dev as dev1 (p4 submit)
    participant P4 as P4 Server (vm-p4-01)
    participant KV as Key Vault
    participant J as Jenkins (vm-jenkins-01)
    participant A as Agent (vm-agent-lx-01)
    Dev->>P4: submit to //game/main
    P4->>P4: change-submit: check-submit.py (may refuse)
    P4-->>Dev: Change N submitted
    P4->>KV: notify-jenkins.sh reads the API token (VM identity)
    P4->>J: POST /p4/change {"change":N,"p4port":"vm-p4-01.p4lab.internal:1666"}
    J->>P4: poll //game/main (jenkins-master workspace)
    J->>A: start build over SSH
    A->>P4: read Jenkinsfile, then sync @N (svc-jenkins)
    A->>A: build.py: compile, assets, test, package
    A->>A: archive, publish (phase 11)
```

1. **The trigger** runs on the P4 VM as `perforce` after the submit has committed. It reads the `p4-trigger` user's API token from Key Vault and sends it to `curl` on standard input, never on a command line. If anything fails, it logs to syslog and exits 0: a build problem must never stop people submitting.
2. **The p4 plugin** receives the change number and the server's `host:port`. It starts every job whose P4 credential uses that same `host:port` and whose view includes the change. That's why `P4PORT_PUBLISHED` and the credential's `P4_HOSTPORT` must be identical (the end-to-end test found builds silently not starting when they weren't).
3. **The `p4-trigger` Jenkins user** can read jobs and start builds, nothing else. Its password is random and replaced at every start; only its API token is used.
4. **The network path** is inside the VNet: the NSG rule `allow-trigger-from-p4` lets the P4 VM's ASG reach Jenkins' ASG on 8080 (phase 4).

### Why every build is pinned

`checkout perforce(... populate: autoClean(pin: N))` syncs the files *as of* changelist N, so a build is a statement about one changelist, which phase 11 lets you prove. Two lessons from the end-to-end test are built into the Jenkinsfile:

- After a pinned build, the plugin's next poll would reuse the pin (`@N,N`), find nothing new, and later submits would stop starting builds. `FilterLatestWithPinImpl` makes polls look at the latest change instead.
- `@N` for a number that isn't a change in the stream silently syncs an older one. The pipeline compares what was synced with what you asked for and fails if they differ: phase 14 [f02](../p14-failure-injection/f02-failed-sync/README.md).

### The fallback when the trigger fails

There's no scheduled polling: nothing checks Perforce every few minutes. A missed notification means no build until someone starts one (8.4). The lab accepts that because:

- The failure is visible: the trigger logs every notification, delivered or not, to syslog, which reaches Log Analytics (phase 12).
- The fix is one command (`Start-LabBuild.ps1`, or **Build with Parameters** with an empty `CHANGELIST`), and it builds the newest change, which includes the missed one.
- A schedule would add load on the P4 server around the clock for a problem that happens only when Jenkins is down.

A studio with many teams would add a scheduled poll as a safety net (the plugin supports it in the job's triggers) or alert on the trigger's failures.

### Lightweight checkout and the Jenkinsfile

The job reads only the Jenkinsfile from `//game/main` (`lightweight(true)`, `previewOnly`), with a temporary workspace that the plugin deletes. The real sync happens on the agent. A change to the Jenkinsfile takes effect on the first build *after* it's submitted, including the build that its own submit triggers.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Submit works, no build starts; trigger log says `sent` | The job's credential `host:port` differs from `P4PORT_PUBLISHED`, or the change is outside `//game/main` | Compare `p4lab.env` and `jenkins.env`; `p4 describe -s <N>` for the paths |
| Trigger log: `Jenkins didn't accept the notification` | Jenkins down, the NSG rule, or a refused token | `systemctl status jenkins`; `./scripts/Invoke-Configure.ps1 -Role jenkins` re-tests the token |
| Trigger log: `Jenkins isn't configured … yet` | `JENKINS_TRIGGER_URL` missing on the P4 VM | `./scripts/Invoke-Configure.ps1 -Role p4` |
| Build fails in **Sync**: `P4: Invalid credentials` | `svc-jenkins` can't log in or has no access | Phase 14 [f01](../p14-failure-injection/f01-p4-permissions/README.md) |
| Build fails: `Changelist N isn't a submitted change in //game/main` | A typo, or a change from another stream | `p4 changes -m5 //game/main/...` |
| Build fails in **compile** or **test** | The submitted code | Phase 14 [f03](../p14-failure-injection/f03-compile-failure/README.md), [f04](../p14-failure-injection/f04-test-failure/README.md) |
| Build waits: `Waiting for next available executor` | The agent is offline or busy (one executor) | **Manage Jenkins → Nodes** |

## 13. Checkpoint questions

1. Why is the Jenkins trigger a `change-commit` trigger and not a `change-submit` one?
2. You build changelist 120, but the stream's newest change at or before 120 is 117. What does Perforce sync, and how does the lab's pipeline react?
3. The submit that changes the Jenkinsfile triggers a build. Does that build use the old or the new pipeline?
4. Jenkins was down for an hour and three changes were submitted. After a manual build, which of them are built, and which have their own build?
5. Why does the trigger read the API token from Key Vault at every submit instead of keeping it in a file on the P4 VM?

Answers: [`answers/p10-pipeline/ANSWERS.md`](../../answers/p10-pipeline/ANSWERS.md).

## 14. Cleanup

Close the tunnel (Ctrl+C). Keep the builds: phase 11 downloads their outputs. If you stop here, `./scripts/Remove-Lab.ps1 -Mode Session`. Jenkins' build history goes with the VM; the outputs stay in Blob storage.
