# Phase 11 · Artifact publication and build provenance

[Course map](../../README.md#course-map) · Previous: [Phase 10](../p10-pipeline/LESSON.md) · Next: [Phase 12, monitoring →](../p12-monitoring/LESSON.md)

**You already know** that a build produces files. **After this phase** you can take any package from Blob storage and prove, from your own workstation, which changelist it was built from: not because a label says so, but because you rebuilt it from Perforce and got the same bytes.

## 1. Goal

Find a build's outputs in storage, download them with your own Entra identity (no keys), and verify their provenance three ways.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Storage | Configure Azure Storage access: Entra ID authorization, RBAC data roles | Agents write with **Storage Blob Data Contributor** on two containers; you read with **Storage Blob Data Reader** |
| Storage | Create and use shared access signature (SAS) tokens | 8.6 (optional): a **user delegation** SAS, signed with your Entra identity, for one blob, one hour |
| Storage | Configure storage firewalls | Your downloads work because the firewall admits your IP; a SAS doesn't get around it |
| Storage | Configure blob lifecycle management | Artifacts expire after 14 days, build metadata after 90 (phase 3) |

**Exam traps to remember**

- **Owner or Contributor doesn't let you read blob data** with `--auth-mode login`: those are control-plane roles. You need a data role (Storage Blob Data Reader or higher). That's why core grants you one.
- With **shared key access disabled**, account-key SAS and service SAS stop working. A **user delegation SAS** still works: it's signed with a key Entra issues to you, and it can't grant more than your own role allows.
- Revoking a user delegation SAS: `az storage account revoke-delegation-keys` revokes **every** user delegation key on the account at once.

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **`p4 describe -s N`**: a changelist's author, time, description and files, without diffs | Proves the change exists and where it was submitted |
| **`p4 changes -m1 //stream/...@N`**: the newest change in a stream at or before N | Proves N is a change *in that stream*, not just a number |
| **Syncing a workspace to `@N`**, with `LineEnd: unix` | Rebuilds exactly what the agent built, on Windows |

## 4. Prerequisites

- Phase 10: at least one successful build (it published to storage).
- `Enter-LabP4.ps1` works for `dev1`. Python 3 on your workstation (as in phase 8) for 8.5.

## 5. Estimated time

45 minutes.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. Downloads are read operations ($0.004 per 10,000) and a few MB of egress, inside the first 100 GB a month that the price list shows at $0 ([cost model](../../reference/cost-model.md)).

## 7. Files

- [`game/tools/publish.py`](../../game/tools/publish.py): the upload, with the agent's managed identity
- [`game/tools/build.py`](../../game/tools/build.py): what `build-info.json` contains, and why the package is reproducible
- [`game/Jenkinsfile`](../../game/Jenkinsfile): publishes in `post { always }`
- [`terraform/core/rbac.tf`](../../terraform/core/rbac.tf): who may write and read which container

## 8. Commands

```powershell
$sa = az storage account list -g rg-p4lab-persist-lab --query "[0].name" -o tsv
$sa
```

### 8.1 What did the builds publish?

```powershell
az storage blob list --account-name $sa -c build-metadata --auth-mode login --query "[].{name:name, bytes:properties.contentLength, modified:properties.lastModified}" -o table
az storage blob list --account-name $sa -c artifacts --auth-mode login --query "[].{name:name, bytes:properties.contentLength}" -o table
```

🔮 **Predict** before the second command: the failed build from phase 10 (8.2) has a metadata blob. Does it have an artifact?

### 8.2 Download one build

Pick the newest successful build from 8.1 and set its numbers:

```powershell
$build = <<YOU SUPPLY: build number>>
$cl = <<YOU SUPPLY: changelist>>
$dir = New-Item -ItemType Directory -Force "$HOME\p4lab-provenance\b$build"
az storage blob download --account-name $sa -c build-metadata -n "lantern-keeper/b$build-cl$cl.json" -f "$dir\build-info.json" --auth-mode login -o none
$info = Get-Content "$dir\build-info.json" | ConvertFrom-Json
$info | Select-Object changelist, stream, build_number, agent, result, package, package_sha256, inputs_sha256
az storage blob download --account-name $sa -c artifacts -n "lantern-keeper/cl$cl/b$build/$($info.package)" -f "$dir\$($info.package)" --auth-mode login -o none
```

### 8.3 Proof 1: the package is the one the build described

```powershell
$hash = (Get-FileHash "$dir\$($info.package)" -Algorithm SHA256).Hash.ToLowerInvariant()
$hash -eq $info.package_sha256
```

✅ **Explain:** this proves the file wasn't changed or swapped *after* the build. It doesn't prove what the build was made from: whoever could replace the package could replace `build-info.json` too.

### 8.4 Proof 2: the changelist is real, and in that stream

```powershell
./scripts/Enter-LabP4.ps1 -User dev1
p4 describe -s $info.changelist
p4 changes -m1 "$($info.stream)/...@$($info.changelist)"
```

🔮 **Predict:** for a build of changelist N from `//game/main`, what must the second command print for the claim to be true?

### 8.5 Proof 3: rebuild it yourself and compare the bytes

A workspace with Unix line endings, synced to the build's changelist:

```powershell
$ws = "C:\p4ws\prov-b$build"
p4 --field "Root=$ws" --field "LineEnd=unix" client -S $info.stream -o prov-check | p4 client -i
p4 -c prov-check sync -q "$($info.stream)/...@$($info.changelist)"
cd $ws
python tools/build.py --changelist $info.changelist --build-number $info.build_number --stream $info.stream --agent workstation --out "$dir\rebuild"
$mine = Get-Content "$dir\rebuild\build-info.json" | ConvertFrom-Json
"package_sha256 equal: $($mine.package_sha256 -eq $info.package_sha256)"
"inputs_sha256 equal:  $($mine.inputs_sha256 -eq $info.inputs_sha256)"
cd ~
```

🔮 **Predict:** your workstation runs Windows and maybe a different Python than the agent. Will the package hashes match?

### 8.6 Optional: share one artifact for an hour

> ⚠️ **SECURITY:** a SAS is a bearer credential: anyone holding the URL can read that blob until it expires, without signing in. This one is read-only, one blob, one hour, HTTPS only, and the storage firewall still admits only your IP. Verify the expiry in the URL (`se=`) before you share it, The last command below revokes it.

```powershell
$expiry = (Get-Date).ToUniversalTime().AddHours(1).ToString('yyyy-MM-ddTHH:mmZ')
$url = az storage blob generate-sas --account-name $sa -c artifacts -n "lantern-keeper/cl$cl/b$build/$($info.package)" --permissions r --expiry $expiry --https-only --as-user --auth-mode login --full-uri -o tsv
(Invoke-WebRequest -Method Head -Uri $url).StatusCode
```

🔮 **Predict:** a colleague on another network opens the URL. What do they get, and why?

Revoke every user delegation SAS on the account (this one included) when you're done:

```powershell
az storage account revoke-delegation-keys -g rg-p4lab-persist-lab -n $sa
```

## 9. Expected output

- 8.1: one `build-metadata` blob per build, named `lantern-keeper/b<build>-cl<changelist>.json`, a few hundred bytes each; one artifact per **successful** build, `lantern-keeper/cl<changelist>/b<build>/lantern-keeper-1.0.0-b<build>-cl<changelist>.zip`, about 10 MB. Failed builds have metadata (with `failed_step`) and no artifact.
- 8.2: the build's fields. From the end-to-end test, for build 2 of changelist 4:

  ```text
  "changelist": "4",
  "stream": "//game/main",
  "build_number": "2",
  "agent": "agent-linux-01",
  "result": "SUCCESS",
  "package": "lantern-keeper-1.0.0-b2-cl4.zip",
  "package_sha256": "c22e09c5e2f5df43178a60c3cab18439c2cb183672015ddbc1e72698536cbb13",
  "package_bytes": 10473534,
  "inputs_sha256": "d08663e3e1232a6ff77a1238c921ad1d30ea8bca3382e1ed88cc4e69825b1dd1",
  ```

  Yours will have other numbers and hashes; the shape is the same.
- 8.3: `True`.
- 8.4: `p4 describe -s` shows the change, its author and files under `//game/main/...`; `p4 changes -m1 …@N` prints `Change N on …`, the same N.
- 8.5: `package_sha256 equal: True` and `inputs_sha256 equal: True`. The end-to-end test makes the same check on every run: a Jenkins build from Perforce has the same `inputs_sha256` as a local build of the Git checkout. During the build of the course, the same changelist built on Windows with Python 3.13 and on Linux with Python 3.14 gave the same package hash.
- 8.6: `200`, and the URL contains `skoid=` (your object id) and `sp=r`. From any other IP, the storage firewall answers `403` (AuthorizationFailure).

## 10. Verification

All three proofs hold for one build. Record phase 11 in [`PROGRESS.md`](../../PROGRESS.md): build number, changelist, the first 12 characters of the package hash, and the three results.

## 11. Explanation

### Who can do what with build outputs

| Identity | Container | Role | Can |
|---|---|---|---|
| Linux agent (and Windows agent, if deployed) | `artifacts`, `build-metadata` | Storage Blob Data Contributor, **scoped to each container** | Write, overwrite and delete there; nothing in `p4-backups` |
| P4 VM | `p4-backups` | Storage Blob Data Contributor | Backups only (phase 13) |
| Jenkins controller | none | none | It never touches storage: builds run on agents |
| You | the whole account | Storage Blob Data Reader | Read everything; write nothing |

`publish.py` gets an OAuth token from the agent's instance metadata service and PUTs each blob. No account key exists to leak (shared key access is off), and no SAS is involved. It publishes in `post { always }` and tries every upload even if one fails, so a failed build still leaves its `build-info.json`: the record of what failed and where (phase 14 [f05](../p14-failure-injection/f05-artifact-upload/README.md) shows the case where the package upload is refused).

### What `build-info.json` proves, and what it doesn't

| Field | Meaning |
|---|---|
| `changelist`, `stream` | What the build synced. The pipeline fails if the synced change differs from the requested one |
| `build_number`, `agent`, `os`, `python`, `timestamp_utc` | Where and when |
| `result`, `failed_step`, `message`, `tests` | What happened |
| `package`, `package_sha256`, `package_bytes` | The exact output |
| `inputs_sha256` | A hash of every packaged input file, independent of the build number: two builds of one changelist share it |

On its own, `build-info.json` is a claim made by the agent. The three proofs turn it into evidence:

1. **Integrity** (8.3): the package matches the claim.
2. **Existence** (8.4): the claimed changelist is a real change in the claimed stream, in the server's history, which records who submitted it.
3. **Reproduction** (8.5): independent of Jenkins, the agent and storage, the same source gives the same bytes. Anyone who can read Perforce can check any build.

Reproduction works because `build.py` makes the package deterministic: files sorted, stored uncompressed, every timestamp fixed at 1980-01-01, and `version.json` holding only the project, version, changelist, stream and build number. The workspace's `LineEnd: unix` matters on Windows: with the default line endings, text files would sync with CRLF and every hash would differ.

### Lifecycle

The persist account deletes artifacts 14 days and build metadata 90 days after they're written (phase 3). A release you want to keep is marked in Perforce (a label or a release stream, phase 8 [e05](../p08-game-and-assets/e05-label-a-release/README.md)), and can always be rebuilt from it: that's what 8.5 proved.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `You do not have the required permissions needed to perform this operation` | Your Storage Blob Data Reader role isn't there yet (it takes minutes after core is deployed), or you're signed in as someone else | `az role assignment list --assignee (az ad signed-in-user show --query id -o tsv) --scope (az storage account show -n $sa --query id -o tsv) -o table` |
| `This request is not authorized to perform this operation` (403) | Your IP changed; the storage firewall blocks it | `./scripts/Update-AccessIp.ps1` |
| `The specified blob does not exist` | Wrong build or changelist number, or the lifecycle rule deleted it | 8.1 lists what exists |
| 8.5: package hashes differ, `inputs_sha256` equal | Different build number passed to `build.py` | Use `$info.build_number` |
| 8.5: `inputs_sha256` differs | The workspace isn't `LineEnd: unix`, or it isn't synced to exactly `@N` | `p4 client -o prov-check`; `p4 -c prov-check have` |
| 8.5: `missing asset …` | The sync didn't include the assets (a changelist before the assets were imported) | Pick a build whose `result` was `SUCCESS` |

## 13. Checkpoint questions

1. You're Owner on the subscription. Why can't you download a blob with `--auth-mode login` without another role?
2. Proof 1 passed but proof 3 failed. What could have happened?
3. Why can't an agent delete a P4 backup, even though it has Contributor on blob data?
4. A user delegation SAS leaks. How do you revoke it, and what else does that revoke?
5. Why is the build number kept out of `inputs_sha256`?

Answers: [`answers/p11-artifacts-and-provenance/ANSWERS.md`](../../answers/p11-artifacts-and-provenance/ANSWERS.md).

## 14. Cleanup

Delete the rebuild workspace (it counts toward the 20) and its folder, and the downloads:

```powershell
p4 client -d prov-check
Remove-Item -Recurse -Force "C:\p4ws\prov-b$build", "$HOME\p4lab-provenance"
```

The blobs expire by themselves. If you stop here, `./scripts/Remove-Lab.ps1 -Mode Session`.
