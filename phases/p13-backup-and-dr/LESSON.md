# Phase 13 · Backup, checkpoint, restore and disaster recovery

[Course map](../../README.md#course-map) · Previous: [Phase 12](../p12-monitoring/LESSON.md) · Next: Phase 14, failure injection (lesson coming in the next part of the course; the [eight exercises](../p14-failure-injection/README.md) are ready)

**You already know** that a backup you've never restored is a hope, not a backup. **After this phase** you've taken a P4 backup, restored it over a live server, measured what was lost, and compared it with two Azure-level alternatives: managed disk snapshots and (optionally) Azure Backup. You can say what each one protects against and what it can't.

## 1. Goal

Run the lab's backup and a real restore drill, take and use a disk snapshot, and write down your recovery point and recovery time for each kind of failure.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Compute | Manage virtual machine disks | 8.5: an incremental snapshot, a disk created from it, attached, read, detached and deleted |
| Storage | Configure blob lifecycle management, access tiers, soft delete | Backups move to Cool at 7 days and are deleted at 30; blob soft delete keeps a deleted backup 7 more days |
| Storage | Configure Azure Storage access (Entra ID) | The P4 VM uploads with its managed identity, to one container |
| Monitor and maintain Azure resources | Create a Recovery Services vault; create and configure a backup policy; perform backup operations | 8.7, optional, with its own resource group and its own teardown |

**Exam traps to remember**

- **A snapshot of a running VM's disk is crash-consistent**: like pulling the power cord. Databases need their own consistent copy (here, a P4 checkpoint) or an application-consistent backup.
- **The first incremental snapshot is a full copy** of the disk; later ones store only changes. Incremental snapshots are billed for the space they use, not the disk's size.
- **Recovery Services vault soft delete is always on** in public regions: after you stop protection and delete the data, the vault keeps the deleted backup 14 days, and **the vault can't be deleted until then**. Plan the teardown before you start.
- **LRS** storage keeps three copies in one datacenter. It doesn't survive the loss of the region. GRS does, at a higher price.

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **Checkpoint**: the whole metadata database as one file, consistent at one moment | `p4 admin checkpoint`, run as the operator user `op-backup`, writes `/p4/checkpoints/p4lab.ckp.N` |
| **Journal rotation**: the checkpoint starts a new journal; the old one becomes `p4lab.jnl.N-1` | Kept on the VM (last 3) |
| **Archive files**: the depot's file contents, under `/p4/root` | In the backup tarball; the `db.*` files are left out because the checkpoint rebuilds them |
| **Restore**: `p4d -jr checkpoint` into an empty root, then `p4 verify` | `p4-restore.sh` |
| **Operator user**: may run admin commands such as checkpoints, doesn't use a licence, can't read or change files | `op-backup` |
| **Recovery point**: what you lose when you restore | Everything submitted after the last checkpoint |

## 4. Prerequisites

- Phases 10–12 (some builds and history worth protecting).
- `Enter-LabP4.ps1` for `dev1` and `p4admin`; SSH to the P4 VM.

## 5. Estimated time

75 minutes; 30 more for the optional Azure Backup exercise, and a reminder in your calendar 15 days later to finish its teardown.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. Backups in Blob storage: $0.0184 per GB-month while Hot, less once Cool. The snapshot in 8.5 is billed for the space it uses; the pricing snapshot lists Standard SSD snapshots (LRS) at $0.12 per GB-month, though which meter an incremental snapshot uses isn't stated there (❓ check Cost Management). Even for the whole 32 GiB, an hour is under a cent. The disk made from it is an E4 at $2.40 a month, prorated hourly. Both are deleted at the end of the step. The optional Azure Backup: **$10 per protected VM per month** in the [pricing snapshot](../../reference/pricing-snapshot.json), plus backup storage; how a protected instance for part of a month is charged isn't stated on the price list (❓ check Cost Management afterwards). Soft-deleted backup data costs nothing during the 14-day soft delete period.

## 7. Files

- [`config/p4/backup/p4-backup.sh`](../../config/p4/backup/p4-backup.sh): checkpoint, tarball, upload with the VM's identity, local clean-up
- [`config/p4/backup/p4-restore.sh`](../../config/p4/backup/p4-restore.sh): list, download, rebuild, verify
- [`config/p4/backup/p4-backup.timer`](../../config/p4/backup/p4-backup.timer) and [`config/p4/backup/p4-backup.service`](../../config/p4/backup/p4-backup.service): daily at 21:30 UTC
- [`scripts/Remove-Lab.ps1`](../../scripts/Remove-Lab.ps1): backs up before a session teardown; [`scripts/Invoke-Configure.ps1`](../../scripts/Invoke-Configure.ps1): restores at the start of the next
- [`tests/integration/p4-backup-restore.sh`](../../tests/integration/p4-backup-restore.sh): the same drill, run against a real P4 Server 2026.2 on every test run

## 8. Commands

```powershell
$core = 'rg-p4lab-core-lab'
$p4Ip = az vm show -d -g $core -n vm-p4-01 --query publicIps -o tsv
$sa = az storage account list -g rg-p4lab-persist-lab --query "[0].name" -o tsv
```

### 8.1 The schedule, and what already ran

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "systemctl list-timers p4-backup.timer --no-pager; journalctl -u p4-backup -n 20 --no-pager"
az storage blob list --account-name $sa -c p4-backups --auth-mode login --query "[].{name:name, bytes:properties.contentLength, tier:properties.blobTier, modified:properties.lastModified}" -o table
```

🔮 **Predict:** how many backups are in the container if you've run five sessions? (Hint: who else, apart from the timer, takes one?)

### 8.2 Take a backup now

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo /opt/p4lab/config/p4/backup/p4-backup.sh"
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "ls -l /p4/checkpoints; sudo grep -c 'admin checkpoint' /p4/logs/log"
```

### 8.3 Look inside a backup

```powershell
$name = az storage blob list --account-name $sa -c p4-backups --auth-mode login --query "sort_by([], &name)[-1].name" -o tsv
$dir = New-Item -ItemType Directory -Force "$HOME\p4lab-backup-check"
az storage blob download --account-name $sa -c p4-backups -n $name -f "$dir\$name" --auth-mode login -o none
tar -tzf "$dir\$name" | Select-String -Pattern 'ckp|p4lab-initialized|db\.' | Select-Object -First 10
tar -tzf "$dir\$name" | Measure-Object -Line
```

🔮 **Predict** before the `Select-String`: will you see any `db.*` files?

### 8.4 The restore drill

Note the newest change, then submit one more as `dev1` (any small edit to `docs/design.md`, as in phase 10), **after** the backup you took in 8.2:

```powershell
./scripts/Enter-LabP4.ps1 -User p4admin
p4 changes -m2 //game/main/...
```

🔮 **Predict:** after restoring the latest backup, which change will be the newest? Will `dev1`'s password still work?

> ⚠️ **This replaces the server's database** (the old one is kept on the VM, so you can go back). Run it only on the lab server.

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo /opt/p4lab/config/p4/backup/p4-restore.sh --list"
Measure-Command { ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo /opt/p4lab/config/p4/backup/p4-restore.sh latest --yes" | Out-Host }
./scripts/Enter-LabP4.ps1 -User p4admin
p4 changes -m2 //game/main/...
./scripts/Enter-LabP4.ps1 -User dev1
```

`Measure-Command` gives you the **recovery time** of this step. Write it down, with the changes before and after.

Then run one more build (`./phases/p14-failure-injection/Start-LabBuild.ps1`): Jenkins and the restored server must still agree.

### 8.5 A disk snapshot, used

> ⚠️ **SECURITY:** a snapshot or a disk made from it is a full copy of the P4 data, outside the VM: anyone with read access to it can copy the depot. Both stay in the core resource group, with no export (SAS) access, and are deleted at the end of this step. Verify nothing is left with the last command of the step.

🔮 **Predict:** p4d is running while you snapshot. Will the copy's database be usable as it is?

```powershell
$diskId = az disk show -g $core -n datadisk-vm-p4-01-lun0 --query id -o tsv
az snapshot create -g $core -n snap-p4data-drill --source $diskId --incremental true --sku Standard_LRS --query "{name:name, incremental:incremental, sizeGb:diskSizeGB, state:provisioningState}"
az disk create -g $core -n disk-p4data-drill --source snap-p4data-drill --sku StandardSSD_LRS --query "{name:name, sizeGb:diskSizeGB, sku:sku.name}"
az vm disk attach -g $core --vm-name vm-p4-01 --name disk-p4data-drill --lun 1
```

On the VM, find the copy and mount it **read-only** (the path pattern is the same as the data disk's: phase 5 asked you to record it):

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip
```

```text
ls -l /dev/disk/azure/scsi1/ /dev/disk/azure/data/by-lun/ 2>/dev/null
sudo mkdir -p /mnt/p4copy
sudo mount -o ro /dev/disk/azure/scsi1/lun1-part1 /mnt/p4copy
ls /mnt/p4copy /mnt/p4copy/checkpoints
sudo diff <(ls /p4/root) <(ls /mnt/p4copy/root) && echo "same top-level entries"
sudo umount /mnt/p4copy
exit
```

Detach and delete, then check nothing is left:

```powershell
az vm disk detach -g $core --vm-name vm-p4-01 --name disk-p4data-drill
az disk delete -g $core -n disk-p4data-drill --yes
az snapshot delete -g $core -n snap-p4data-drill
az resource list -g $core --query "[?contains(name, 'drill')].name" -o tsv
```

### 8.6 Your recovery table

Fill this in `PROGRESS.md` from what you measured and what you know about each mechanism:

| Failure | What recovers it | Recovery point (what's lost) | Recovery time |
|---|---|---|---|
| A bad submit | `p4 undo` (phase 14) | nothing | minutes |
| The P4 VM or its disk is lost | `p4-restore.sh latest` on a new VM (every session start) | since the last backup | 8.4's time, plus a deployment |
| A backup blob deleted by mistake | blob soft delete, 7 days (phase 14 [f08](../p14-failure-injection/f08-storage-soft-delete/README.md)) | nothing | minutes |
| The storage account deleted | the lock and `prevent_destroy` stop it (phase 3) | — | — |
| The region is lost | nothing in this lab: the backups are LRS, in the same region | everything | — |

### 8.7 Optional: Azure Backup for the P4 VM

> ⚠️ **COST AND TEARDOWN.** $10 per protected VM per month in the pricing snapshot, plus backup storage. The vault **can't be deleted for 14 days** after you stop protection (soft delete is always on), so this exercise uses its own resource group, `rg-p4lab-backup-lab`, which stays behind until you come back. `Test-NoBillableResources.ps1` will report it until then. Do the teardown (step 6) **before** the session teardown: deleting a protected VM doesn't stop its backups being kept and billed.

> ⚠️ **SECURITY:** the vault holds a full copy of the P4 VM's disks. Only you (Owner) can restore from it.

1. A vault in its own group, with locally redundant storage. Set the redundancy **before** the first backup.

   ```powershell
   az group create -n rg-p4lab-backup-lab -l eastus2 --tags project=p4lab environment=lab
   az backup vault create -g rg-p4lab-backup-lab -n rsv-p4lab-lab -l eastus2
   az backup vault backup-properties set -g rg-p4lab-backup-lab -n rsv-p4lab-lab --backup-storage-redundancy LocallyRedundant
   ```

2. Protect the P4 VM with the default policy (a daily backup, recovery points kept 30 days):

   ```powershell
   $vmId = az vm show -g $core -n vm-p4-01 --query id -o tsv
   az backup protection enable-for-vm -g rg-p4lab-backup-lab --vault-name rsv-p4lab-lab --vm $vmId --policy-name DefaultPolicy
   az backup item list -g rg-p4lab-backup-lab --vault-name rsv-p4lab-lab -o table
   ```

3. Back up now, kept for two days (the date is `dd-mm-yyyy`, UTC):

   ```powershell
   $until = (Get-Date).ToUniversalTime().AddDays(2).ToString('dd-MM-yyyy')
   az backup protection backup-now -g rg-p4lab-backup-lab --vault-name rsv-p4lab-lab --container-name vm-p4-01 --item-name vm-p4-01 --backup-management-type AzureIaaSVM --retain-until $until
   ```

4. Watch the job until it completes (it can take an hour or more):

   ```powershell
   az backup job list -g rg-p4lab-backup-lab --vault-name rsv-p4lab-lab -o table
   ```

5. See the recovery point:

   ```powershell
   az backup recoverypoint list -g rg-p4lab-backup-lab --vault-name rsv-p4lab-lab --container-name vm-p4-01 --item-name vm-p4-01 --backup-management-type AzureIaaSVM -o table
   ```

6. **Teardown, part 1 (today, before `Remove-Lab.ps1`)**: stop protection and delete the backup data.

   ```powershell
   az backup protection disable -g rg-p4lab-backup-lab --vault-name rsv-p4lab-lab --container-name vm-p4-01 --item-name vm-p4-01 --backup-management-type AzureIaaSVM --delete-backup-data true --yes
   az backup vault delete -g rg-p4lab-backup-lab -n rsv-p4lab-lab --yes     # 🔮 predict the result
   ```

7. **Teardown, part 2 (15 days later)**: the soft-deleted item has expired.

   ```powershell
   az backup vault delete -g rg-p4lab-backup-lab -n rsv-p4lab-lab --yes
   az group delete -n rg-p4lab-backup-lab --yes
   ./scripts/Test-NoBillableResources.ps1
   ```

This exercise doesn't restore from the vault: restoring an Azure VM backup creates disks or a VM through a staging storage account, which the lab's storage firewall would also have to admit. The P4 restore in 8.4 is the recovery the lab depends on.

## 9. Expected output

From the end-to-end test's backup and restore run (`tests/integration/run-local-pipeline.sh --backup-restore`, P4 Server 2026.2, 2026-12-06), which does what 8.2 and 8.4 do with a local file instead of Blob storage:

```text
PASS op-backup (an operator user, no licence) can run p4 admin checkpoint
PASS p4-backup.sh --output wrote p4lab-20261206T072358Z.tgz (9578895 bytes; checkpoint p4lab.ckp.2)
PASS restore brought back history up to change 4; the later change is gone, as designed
PASS the restored server carries the lab-data marker
PASS p4 verify passed after the restore
PASS dev1 logs in to the restored server with the same Key Vault password
PASS --if-new-server leaves a server with data alone
PASS seed-p4.sh and seed-game.sh after a restore change nothing (no second import)
```

The restore itself, from its log (three seconds for the sample game):

```text
07:24:00 Stopping p4d
07:24:00 Rebuilding the database from p4lab.ckp.2
Recovering from /p4/restore-20261206T072400Z/p4/checkpoints/p4lab.ckp.2...
07:24:03 Verifying archive files against the database (p4 verify)
07:24:03 Restore of p4lab-20261206T072358Z.tgz complete. Old server kept in /p4/root.before-restore-20261206T072400Z
```

> ❓ The test restores from a local file. Downloading the backup from Blob storage with the VM's identity (`p4-restore.sh latest`) hasn't been run on Azure yet: 8.4 is its first real run. Record the result in `PROGRESS.md`.

On Azure:

- 8.1: the timer's next run at 21:30 UTC; one `p4lab-<yyyymmddThhmmssZ>.tgz` per timer run and per `Remove-Lab.ps1 -Mode Session`; blobs older than 7 days in the `Cool` tier.
- 8.2: `Checkpoint as op-backup`, `Checkpoint file: /p4/checkpoints/p4lab.ckp.<n>`, `Archive p4lab-….tgz: … bytes`, `Backed up to https://…/p4-backups/p4lab-….tgz`, and the name as the last line. At most three `p4lab.ckp.*` (with their `.md5`) and three `p4lab.jnl.*` in `/p4/checkpoints`.
- 8.3: the checkpoint, `p4/root/.p4lab-initialized` and the archive files, and **no** `db.*`.
- 8.4: `Rebuilding the database from p4lab.ckp.<n>`, `Verifying archive files against the database (p4 verify)`, `Restore of p4lab-….tgz complete. Old server kept in /p4/root.before-restore-…`. The newest change is the one from before `dev1`'s submit; `dev1` logs in with the same password. Your workstation may need to log in again (`Enter-LabP4.ps1`): tickets issued after the backup aren't in the restored database.
- 8.5: `incremental: true`; the disk is 32 GiB; the mount shows `checkpoints`, `journals`, `logs`, `root`, `ssl`, `triggers` (and `lost+found`, and anything 8.4 left, such as `root.before-restore-…`); the last command prints nothing.
- 8.7 (optional): `enable-for-vm` and `backup-now` complete with a job; the job list shows `ConfigureBackup` and then `Backup` in progress, then `Completed`; one recovery point. In step 6 the first `vault delete` **fails**, because of the item in soft-deleted state.

## 10. Verification

`./scripts/Test-LabHealth.ps1` passes **P4 service** (p4d and the backup timer are active), and the build after the restore succeeded. Record phase 13 in [`PROGRESS.md`](../../PROGRESS.md): the backup name, the changes before and after the restore, the restore time, your recovery table, and (if you did 8.7) the date for teardown part 2.

## 11. Explanation

### What a P4 backup must contain

The database (`db.*` files) changes with every command, so copying it while p4d runs gives an inconsistent copy. A **checkpoint** is a consistent dump of the whole database, taken by the server itself. Together with the **archive files** (the file contents) it's a complete backup. The lab's tarball holds exactly that:

```text
p4/checkpoints/p4lab.ckp.N      the database at checkpoint time
p4/checkpoints/p4lab.ckp.N.md5  its checksum
p4/root/...                     archive files and the lab-data marker, no db.*
```

A restore rebuilds `db.*` from the checkpoint with `p4d -jr`, then `p4 verify` checks that every archive file the database mentions exists with the right content. If `verify` fails, the restore script stops and tells you where the old server is.

### The recovery point, and how a studio would shrink it

The lab restores to the checkpoint, so anything submitted after it is lost (8.4). That's acceptable here because backups happen at every session end. A production server would also ship the **rotated journal** files (every change since the previous checkpoint) off the server frequently, and replay them after the checkpoint (`p4d -jr checkpoint journal…`), losing only what happened since the last journal shipment. It would also keep its checkpoints and journals on a different disk from the database.

### Why the operator user

`op-backup` is an **operator** user: it can run `p4 admin checkpoint` and similar commands, and nothing else, and it doesn't count toward the five licensed users. The backup automation doesn't use the super user's password at all. (The end-to-end test confirms the operator user can checkpoint on P4 Server 2026.2.)

### Snapshots and Azure Backup: what they add

| | P4 checkpoint backup | Disk snapshot | Azure Backup (VM) |
|---|---|---|---|
| Consistency | P4-consistent | crash-consistent | crash- or file-system-consistent, depending on the OS and configuration |
| Restores | the P4 data onto any server | a whole disk, as of the snapshot | disks or a whole VM |
| Granularity | one server | one disk | one VM, on a schedule with retention |
| Cost in the lab | cents a month | cents an hour while kept | $10 a month per VM, plus storage |
| Survives the core teardown | yes (persist storage) | no, if kept in core | yes (its own vault) |

A snapshot of a running P4 server's disk would usually start, because p4d recovers its database the way it would after a power cut, but nothing guarantees it. The checkpoint on that disk is consistent, and so is the backup in Blob storage. That's why the lab's recovery depends on checkpoints, and treats snapshots and Azure Backup as extra layers for the whole machine.

### Disaster recovery honestly

Everything in the lab is in **one region**, and the persist storage is **LRS**. A regional outage would take the backups with it. The fixes a studio would choose from: GRS or GZRS storage for the backups (paid per GB, more than LRS), Azure Backup with geo-redundant storage and cross-region restore, or copying checkpoints to another region or provider. The lab doesn't price them because they aren't in its pricing snapshot.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `p4 admin checkpoint failed as op-backup` | Its password changed in Key Vault but not on the server, or it lost its login | `sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh op-backup` |
| `upload to … failed (role 'Storage Blob Data Contributor' on p4-backups? storage firewall?)` | The P4 VM's identity lost its role, or the storage firewall blocks the P4 subnet | `az role assignment list --scope <p4-backups container id>`; phase 14 [f05](../p14-failure-injection/f05-artifact-upload/README.md) is the same problem for artifacts |
| `uploaded blob is … bytes, local archive is …` | A partial upload | Run the backup again |
| `p4 verify reported problems` | Archive files missing or damaged in that backup | The old server is kept: move it back (`/p4/root.before-restore-…`), or restore an older backup by name |
| `no backups in …` | No backup yet, or the wrong storage account | `p4-restore.sh --list` |
| 8.5: `mount: wrong fs type` | Wrong device (the whole disk instead of its partition) | `ls -l /dev/disk/azure/scsi1/` and use the `-part1` entry |
| 8.7: `vault delete` fails after `protection disable` | Soft-deleted backup items, kept 14 days | Expected: step 7 |

## 13. Checkpoint questions

1. Why does the backup tarball leave out the `db.*` files, and why is that safe?
2. A backup ran at 21:30 and the VM was deleted at 23:00. A colleague submitted at 22:15. What happens to that change at the next session start, and how could a studio avoid losing it?
3. Why does the backup run as `op-backup` instead of `p4admin`?
4. You snapshot the P4 data disk while p4d runs. What's consistent in that copy, and what might not be?
5. Why does the optional Azure Backup exercise use its own resource group instead of core?

Answers: [`answers/p13-backup-and-dr/ANSWERS.md`](../../answers/p13-backup-and-dr/ANSWERS.md).

## 14. Cleanup

- Delete the downloaded backup: `Remove-Item -Recurse -Force "$HOME\p4lab-backup-check"`.
- On the VM, once you're sure the restore is good, delete the old server: `sudo rm -rf /p4/root.before-restore-*` (it uses space on the 32 GiB data disk).
- 8.5 already deleted the snapshot and disk. If you did 8.7, teardown part 1 must be done before `Remove-Lab.ps1`; part 2 waits 15 days.
- End the session with `./scripts/Remove-Lab.ps1 -Mode Session`. It takes one more backup first, and the next session restores it.
