# f02 · Failed sync: a changelist that isn't there

[← Phase 14 exercises](../README.md)

**Scenario.** QA asks for a rebuild of "changelist 999999, the one from the ticket". Somebody pastes the number into **Build with Parameters**.

**You practice:** what a changelist number means to Perforce, `@N` revision specifiers, and why a pipeline should check what it actually synced.

## Break it

```powershell
./phases/p14-failure-injection/f02-failed-sync/inject.ps1
```

It starts the job with `CHANGELIST=999999`. Nothing on the servers is broken: the input is wrong.

## What you'll see

The build fails in the **Sync** stage:

```text
ERROR: Changelist 999999 isn't a submitted change in //game/main: as of 999999 the stream is at changelist 6. List real ones with: p4 changes -m5 //game/main/...
Finished: FAILURE
```

(Your "changelist 6" will be your stream's latest change.)

🔮 **Predict:** without that check in the Jenkinsfile, what do you think Perforce would have synced for `@999999`?

## Where to look

1. **The Jenkins console**: the error names both numbers.
2. **Perforce itself**: which changes exist in the stream, and which is the latest?
3. **The Jenkinsfile's Sync stage** ([`game/Jenkinsfile`](../../../game/Jenkinsfile)): what does it compare?

## Evidence to collect

```text
p4 changes -m5 //game/main/...                 (the real, recent changelists)
p4 describe -s 999999                          (does that change exist at all?)
p4 files //game/main/...@999999 | head         (what "@999999" resolves to)
p4 changes -m1 //game/main/...@999999          (the change the stream was at "as of" 999999)
```

## Root cause

<details>
<summary>Open once you have a theory</summary>

Perforce reads `@999999` as **"the stream as of changelist 999999"**, not "exactly changelist 999999". For a number in the future, that's simply the latest change. For a number from *another* stream (say a `//game/dev` change), it's whatever `//game/main` looked like at that moment. Either way, the sync succeeds and builds something you didn't ask for.

The lab's Jenkinsfile compares the change it synced (`P4_CHANGELIST`, reported by the p4 plugin) with the one requested, and fails when they differ. The author found this on the end-to-end test: before that check, a build "pinned" to 999999 quietly built the latest change and reported success.

</details>

## Repair

Find a real changelist with `p4 changes -m5 //game/main/...` and build it:

```powershell
./phases/p14-failure-injection/Start-LabBuild.ps1 -Changelist <<YOU SUPPLY: a changelist from p4 changes>>
```

or let `repair.ps1` build the latest change:

```powershell
./phases/p14-failure-injection/f02-failed-sync/repair.ps1
```

## Verify

The build succeeds, its display name is `#<n> cl<number you chose>`, and `build-info.json` (archived with the build) has that `changelist`.

## Explain

- A changelist number is a point in the **server's** history, shared by every stream and depot. "As of N" is how labels, `p4 sync @N` and pinned builds use it.
- Changelist numbers aren't contiguous within a stream, and aren't even contiguous for submits: the lab's own import became changes 3 and 4 because the server numbers a change when it's submitted.

## Prevent

- Validate inputs where they enter the system: the Jenkinsfile accepts digits only and checks the synced change.
- Prefer labels (`rel-1.0-build-42`) over raw numbers when people hand builds to each other (phase 10).

### Related: the other ways a sync fails

Not injected here, because they would disturb the whole server, but worth knowing:

- **Workspace limit.** The free tier allows 20 workspaces. Over that, the server limits itself to 1,000 files and syncs fail in confusing ways. `config/p4/admin/license-report.sh` shows the count; `remove-stale-workspaces.sh` cleans up.
- **Disk full on the agent.** The sync fails partway with "No space left on device". `df -h` on the agent, and the workspace cleanup Jenkins does with `autoClean`.
