# Configuration as code

Everything installed on the VMs after they boot. Scripts are idempotent and fail with a clear message when a prerequisite is missing. [`scripts/Invoke-Configure.ps1`](../scripts/Invoke-Configure.ps1) copies them to `/opt/p4lab` on each VM and runs them in order: P4 first, then the agents, then Jenkins.

| Folder | What | Runs on |
|---|---|---|
| [`common/`](common/) | [`azure.sh`](common/azure.sh): logging, settings file, Key Vault secrets through the VM's managed identity | every Linux VM |
| [`p4/`](p4/) | P4 Server: [install](p4/install-p4d.sh), [seed](p4/seed-p4.sh) from [specs](p4/specs/), [game import](p4/seed-game.sh), [submit trigger](p4/triggers/check-submit.py), [Jenkins notification trigger](p4/triggers/notify-jenkins.sh), [backup](p4/backup/p4-backup.sh) and [restore](p4/backup/p4-restore.sh), [admin scripts](p4/admin/) | `vm-p4-01` |
| [`jenkins/`](jenkins/) | Jenkins controller: [install](jenkins/install-jenkins.sh), [plugins (complete lock file)](jenkins/plugins.txt), [JCasC](jenkins/casc/jenkins.yaml), [the job](jenkins/jobs/lantern-keeper.groovy), [secrets from Key Vault into RAM](jenkins/fetch-secrets.sh), [trigger token](jenkins/new-trigger-token.sh), [health](jenkins/check-health.sh); Linux agent: [setup](jenkins/setup-agent-linux.sh) | `vm-jenkins-01`, `vm-agent-lx-01` |
| [`windows-agent/`](windows-agent/) | Optional Windows agent: [OpenSSH, jenkins account, JDK, Python](windows-agent/install-agent.ps1), sent with Azure Run Command | `vm-agent-win-01` |

Settings ([`p4/p4lab.env`](p4/p4lab.env), [`jenkins/jenkins.env`](jenkins/jenkins.env)) contain no secrets. Passwords and keys are read on the VM from Key Vault with the VM's managed identity: piped to `p4` on standard input, or (for Jenkins) written to files on RAM-backed `/run` at each start. Never passed as arguments or written to disk.

[`tests/integration/run-local-pipeline.sh`](../tests/integration/run-local-pipeline.sh) runs these same scripts end to end on a disposable Linux machine.
