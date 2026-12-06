# Configuration as code

Everything installed on the VMs after they boot. Scripts are idempotent and fail with a clear message when a prerequisite is missing. [`scripts/Invoke-Configure.ps1`](../scripts/Invoke-Configure.ps1) copies them to the VMs and runs them in order.

| Folder | What | Runs on |
|---|---|---|
| [`p4/`](p4/) | P4 Server: [install](p4/install-p4d.sh), [seed](p4/seed-p4.sh) from [specs](p4/specs/), [submit trigger](p4/triggers/check-submit.py), [backup](p4/backup/p4-backup.sh) and [restore](p4/backup/p4-restore.sh), [admin scripts](p4/admin/) | `vm-p4-01` |
| `jenkins/`, `windows-agent/` | Jenkins controller and agents (build step 7) | `vm-jenkins-01`, agents |

Settings live in [`p4/p4lab.env`](p4/p4lab.env) and contain no secrets. Passwords are read on the VM from Key Vault with the VM's managed identity and piped to `p4` on standard input, never passed as arguments or written to disk.
