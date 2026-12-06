# Phase 9 · The Jenkins controller and build agents

[Course map](../../README.md#course-map) · Previous: [Phase 8](../p08-game-and-assets/LESSON.md) · Next: [Phase 10, the Perforce-to-Jenkins pipeline →](../p10-pipeline/LESSON.md)

**You already know** what a CI server does. **After this phase** Jenkins runs on its own VM, configured entirely from files in Git, with its secrets coming from Key Vault through the VM's identity into memory, and it starts its build agent over SSH. You can explain why nothing you change in the Jenkins UI survives a restart, and why that's the point.

## 1. Goal

Install the Jenkins controller and the Linux build agent with one command, reach the UI without exposing it, and trace every secret Jenkins uses back to Key Vault.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Compute | Create and configure virtual machines | Configuring two more VMs from the repository; Run Command for the optional Windows agent |
| Identities and governance | Managed identities; Azure RBAC | The Jenkins VM's identity reads three secrets, with **Key Vault Secrets User** on one vault |
| Networking | NSGs and ASGs | SSH from the controller to the agent allowed by ASG, not by address; the UI reached through an SSH tunnel |

**Exam traps to remember**

- A **system-assigned** managed identity is deleted with its VM. A new VM next session gets a new identity, so role assignments must be recreated with it: Terraform does, because they're in the same stack (`terraform/core/rbac.tf`).
- **Run Command** runs as SYSTEM (Windows) or root (Linux), and its parameters are kept in the VM's run history. Never pass a secret as a Run Command parameter.
- Reading a secret needs a **data-plane** role (Key Vault Secrets User). Contributor on the vault lets you change its settings, not read its secrets.

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **A service account for automation**: `svc-jenkins`, a standard user with read access to `//game/...` only | One of the five users the free tier allows, so it has to earn its place: no write access, no super |
| **The P4 plugin's credential**: P4PORT plus the server's **trust fingerprint** plus a password | Jenkins refuses to sync from a server whose fingerprint doesn't match, as `p4` does on your workstation |
| **Build workspaces**: the plugin creates them (`jenkins-<agent>-<job>`, and `jenkins-master-<job>` on the controller) | They count toward the 20 workspaces the free tier allows |

## 4. Prerequisites

- Phase 8. P4 is configured and holds the game (a new session restores it for you: phase 6).
- Core running. If you tore down, start a session: `./scripts/Deploy-Lab.ps1 -SkipConfigure`, then `./scripts/Invoke-Configure.ps1 -Role p4`.

## 5. Estimated time

75 minutes (plus 45 for the optional Windows agent).

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. With the optional Windows agent, **$0.211 per hour** while it exists (its VM, public IP and disk; [cost model](../../reference/cost-model.md)). Jenkins and its plugins are free.

## 7. Files

- [`config/jenkins/install-jenkins.sh`](../../config/jenkins/install-jenkins.sh): the install, step by step
- [`config/jenkins/casc/jenkins.yaml`](../../config/jenkins/casc/jenkins.yaml): the whole controller configuration (JCasC)
- [`config/jenkins/jobs/lantern-keeper.groovy`](../../config/jenkins/jobs/lantern-keeper.groovy): the build job (Job DSL)
- [`config/jenkins/plugins.txt`](../../config/jenkins/plugins.txt): every plugin, version-locked
- [`config/jenkins/fetch-secrets.sh`](../../config/jenkins/fetch-secrets.sh) and [`config/jenkins/jenkins-p4lab.conf`](../../config/jenkins/jenkins-p4lab.conf): secrets into RAM before every start
- [`config/jenkins/jenkins.env`](../../config/jenkins/jenkins.env), [`config/jenkins/lib.sh`](../../config/jenkins/lib.sh), [`config/common/azure.sh`](../../config/common/azure.sh)
- [`config/jenkins/setup-agent-linux.sh`](../../config/jenkins/setup-agent-linux.sh): the agent's `jenkins` account
- [`config/jenkins/check-health.sh`](../../config/jenkins/check-health.sh), [`config/jenkins/new-trigger-token.sh`](../../config/jenkins/new-trigger-token.sh)
- Optional Windows agent: [`config/windows-agent/install-agent.ps1`](../../config/windows-agent/install-agent.ps1), [`config/jenkins/casc/windows-agent.yaml`](../../config/jenkins/casc/windows-agent.yaml)
- [`scripts/Open-LabJenkins.ps1`](../../scripts/Open-LabJenkins.ps1): the UI through an SSH tunnel

## 8. Commands

### 8.1 Install the agent and the controller

🔮 **Predict:** the controller needs an admin password, the `svc-jenkins` P4 password and the agent's private SSH key. Which of the three will be written to the VM's disk?

```powershell
./scripts/Invoke-Configure.ps1 -Role agents, jenkins
```

`agents` prepares `vm-agent-lx-01` through the controller (the agent accepts SSH only from inside the VNet). `jenkins` copies `config/jenkins` to the controller and runs `install-jenkins.sh`, then creates the API token the P4 trigger uses (phase 10) straight into Key Vault.

### 8.2 Look inside the controller

```powershell
$core = 'rg-p4lab-core-lab'
$jenkinsIp = az vm show -d -g $core -n vm-jenkins-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$jenkinsIp
```

On the VM:

```text
systemctl cat jenkins --no-pager | tail -n 20
findmnt /run
sudo ls -l /run/jenkins-secrets
sudo journalctl -u jenkins -n 40 --no-pager | grep -iE 'fetched|casc|configuration|fully up'
apt-mark showhold
ls /var/lib/jenkins/plugins/*.jpi | wc -l
exit
```

✅ **Explain:** the secrets are files on `/run`, a `tmpfs`: RAM. A reboot or `systemctl stop` doesn't leave them on a disk, and `fetch-secrets.sh` writes them again from Key Vault before every start.

### 8.3 The UI, without exposing it

```powershell
./scripts/Open-LabJenkins.ps1
```

Browse to `http://localhost:8080` and sign in as `admin` (the password is on your clipboard for 60 seconds). Look at:

- **Manage Jenkins → Nodes**: `Built-In Node` with **0 executors**, and `agent-linux-01` online.
- **Manage Jenkins → Configuration as Code → View Configuration**: the live configuration. Look for the credentials: their values aren't shown in clear.
- **Manage Jenkins → Credentials**: `p4-svc-jenkins` and `jenkins-agent-ssh`. You can't read their values in the UI.
- The job **lantern-keeper**: two parameters, `CHANGELIST` and `AGENT_LABEL`. Don't build yet (phase 10).

🔮 **Predict** before you open a second terminal: does anything on the internet now reach port 8080?

```powershell
./scripts/Test-Exposure.ps1
```

Press Ctrl+C in the first terminal to close the tunnel when you're done with the UI.

### 8.4 How the controller reaches its agent

```powershell
ssh -i ~/.ssh/p4lab_ed25519 -J p4labadmin@$jenkinsIp p4labadmin@vm-agent-lx-01.p4lab.internal "sudo cat /home/jenkins/.ssh/authorized_keys; sudo getent shadow jenkins | cut -d: -f1,2"
az network nsg rule list -g rg-p4lab-persist-lab --nsg-name nsg-p4lab-build --query "[?destinationPortRange=='22'].{name:name, priority:priority, from:sourceApplicationSecurityGroups[0].id, address:sourceAddressPrefix}" -o table
```

`-J` (jump) connects you to the agent *through* the controller, the same way the controller connects for builds.

### 8.5 Break it: configure Jenkins in the UI

In the UI, **Manage Jenkins → System**, change the **System Message** to anything, and save. Reload the page: your message is there. Now restart Jenkins:

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$jenkinsIp sudo systemctl restart jenkins
```

🔮 **Predict:** what will the system message be after the restart? Reconnect with `Open-LabJenkins.ps1` and check.

### 8.6 Rotate the admin password

```powershell
./scripts/Rotate-LabSecrets.ps1 -Name jenkins-admin-password
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$jenkinsIp sudo systemctl restart jenkins
./scripts/Open-LabJenkins.ps1
```

🔮 **Predict:** which password works now, the old or the new? Which would have worked if you'd skipped the restart?

### 8.7 Optional: a Windows build agent

> ❓ **Untested.** The lab's Windows agent scripts have never run (there was no Windows VM when they were written). If you do this exercise, you're the first: record what happens in `PROGRESS.md`.

> ⚠️ **SECURITY:** this deploys a Windows VM with a public IP and runs a script on it as SYSTEM through Run Command. The script receives only the agent's **public** key. Verify afterwards that only your IP reaches it, and only on SSH: `./scripts/Test-Exposure.ps1`.

1. In `terraform/core/local.auto.tfvars`, add `deploy_windows_agent = true`.
2. `./scripts/Deploy-Lab.ps1 -Stack core -SkipConfigure` (read the plan: one VM, NIC, public IP, disk, DCR, DCR association, two role assignments, and more).
3. `./scripts/Invoke-Configure.ps1 -Role agents, jenkins`. The Windows part runs through Run Command and takes several minutes (it installs OpenSSH Server, a JDK and Python).
4. In the UI, `agent-windows-01` should come online. Phase 10 builds on it with `AGENT_LABEL=windows`.
5. To remove it: set `deploy_windows_agent = false`, run step 2 again, then `./scripts/Invoke-Configure.ps1 -Role jenkins`. A session teardown removes it too, but your `local.auto.tfvars` would deploy it again next session.

## 9. Expected output

- 8.1 ends with a table: `agent-linux` with `Agent account ready: jenkins@vm-agent-lx-01, Java 21…, Python 3…`, and `jenkins` `running`, with the next step `ssh -i … -L 8080:localhost:8080 …`. Before it: `Installed 80 plugins from plugins.txt` and `Jenkins 2.580.3 is running with the lab configuration`.
- 8.2: the drop-in with `EnvironmentFile=/etc/p4lab/jenkins.env`, `CASC_STRICT_SECRET_RESOLUTION=true` and `ExecStartPre=+/opt/p4lab/config/jenkins/fetch-secrets.sh`; `/run` is `tmpfs`; the journal has `Fetched 3 secrets from kv-p4lab-lab-… into /run/jenkins-secrets (tmpfs)`; four files in `/run/jenkins-secrets`, owned by `jenkins`, mode `-r--------`; `jenkins` on hold; 80 plugins.
- 8.3: what's described above; `Test-Exposure.ps1` reports that nothing admits 8080 from the internet.
- 8.4: one line beginning `from="10.40.0.0/16",no-agent-forwarding,no-X11-forwarding ssh-ed25519 …`, and `jenkins:*`: a password field no password can match. (`passwd -S` would call that `L` too, but it isn't the `!` of `passwd -l`, which makes sshd refuse even key logins: see section 11.) The NSG rule `allow-ssh-jenkins-to-agents` has the Jenkins ASG as its source and no address.
- 8.5: the message from `casc/jenkins.yaml` is back.
- 8.6: only the new password works.

The end-to-end test (`tests/integration/run-local-pipeline.sh`) reads the same nodes through the Jenkins API:

```text
{"displayName":"Built-In Node","offline":false,"numExecutors":0}
{"displayName":"agent-linux-01","offline":false,"numExecutors":1}
```

## 10. Verification

`./scripts/Test-LabHealth.ps1` now passes **Jenkins** (it answers, and every agent is online) and **P4 trigger token** (in Key Vault). Record phase 9 in [`PROGRESS.md`](../../PROGRESS.md) with the plugin count and the node list.

## 11. Explanation

### Configuration as code, all the way down

Nothing about this Jenkins is set by clicking:

| What | Where it's defined | Applied by |
|---|---|---|
| Jenkins version | `jenkins.env` (`JENKINS_PACKAGE_VERSION`), package held | `install-jenkins.sh` |
| Plugins, every version | `plugins.txt` (11 chosen, 69 dependencies) | the plugin manager, checked by SHA-256 |
| Security, users, nodes, credentials, settings | `casc/jenkins.yaml` | JCasC, **at every start** |
| The job | `jobs/lantern-keeper.groovy` | Job DSL, run by JCasC |
| The pipeline | `game/Jenkinsfile`, stored **in Perforce** | read at each build (phase 10) |

Because JCasC applies the file at every start, the file always wins (8.5). That's what makes the controller disposable: each session's new VM is configured exactly like the last, and Jenkins' build history is the only thing that doesn't come back (build outputs live in Blob storage, phase 11).

### The secrets path

1. Key Vault holds `jenkins-admin-password`, `p4-svc-jenkins-password` and `jenkins-agent-ssh-key` (persist stack; phase 3).
2. The Jenkins VM's **managed identity** has Key Vault Secrets User on that vault (`terraform/core/rbac.tf`).
3. Before every start, systemd runs `fetch-secrets.sh` as root (`ExecStartPre=+`). It gets a token from the instance metadata service (`169.254.169.254`, reachable only from inside the VM), reads each secret, and writes it to `/run/jenkins-secrets/<name>`, mode 0400, owner `jenkins`, in RAM.
4. JCasC replaces `${jenkins-admin-password}` with that file's content. `CASC_STRICT_SECRET_RESOLUTION=true` makes Jenkins fail to start if a secret is missing, instead of silently using an empty password.

A rotated secret takes effect at the next restart (8.6). The values never appear in Git, in `customData`, on a command line or in Jenkins' configuration files on disk.

Why not the Azure Key Vault plugin's JCasC secret source? Its managed-identity behaviour wasn't documented clearly enough to rely on, and it couldn't be tested without Azure. A file per secret is documented JCasC behaviour, and the end-to-end test exercises it.

### SSH agents, outbound only

Jenkins can also run "inbound" agents that connect *to* the controller on a TCP port. The lab turns that port off (`slaveAgentPort: -1`) and uses SSH agents: the controller logs in to the agent and starts the agent process.

- The agent accepts exactly one key, only from the VNet (`from="10.40.0.0/16"`), without agent or X11 forwarding. The `jenkins` account has no usable password and no sudo. Its password field is `*`, not the `!` that `passwd -l` writes: with PAM off, sshd refuses key logins to a `!` account (the end-to-end test found that).
- The controller checks the agent's **host key** against `known_hosts`, which `install-jenkins.sh` fills with `ssh-keyscan` from inside the VNet. A different machine answering as `vm-agent-lx-01` would be refused.
- The controller runs **no builds** (`numExecutors: 0`). A build on the controller could read Jenkins' own files: its credentials and configuration.
- The NSG rule says "Jenkins' ASG may reach the agents' ASG on 22" (phase 4). No address appears in it.

### Why there's no setup wizard

Normally Jenkins starts with a wizard and an initial admin password in a file. The drop-in turns the wizard off (`runSetupWizard=false`) because JCasC sets up security before anyone can connect. The UI is only ever reached through your SSH tunnel, so its login page is never on the internet.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `jenkins` fails to start; journal mentions `fetch-secrets.sh` | The VM's identity can't read Key Vault (role missing, or the vault firewall) | Phase 14 [f07](../p14-failure-injection/f07-identity-keyvault/README.md) |
| Jenkins fails: `Unable to resolve secret` | A `${name}` in `jenkins.yaml` has no file in `/run/jenkins-secrets` | Add the secret to `JENKINS_SECRETS` in `lib.sh`, or fix the name |
| `agent-linux-01` offline: `Host key verification failed` | The agent was rebuilt and has a new host key | Run `./scripts/Invoke-Configure.ps1 -Role jenkins` again (it re-scans) |
| Agent offline: `Permission denied (publickey)` | The agent's `authorized_keys` doesn't hold the current public key | `./scripts/Invoke-Configure.ps1 -Role agents, jenkins` |
| `Open-LabJenkins.ps1`: `bind: Address already in use` | Something on your workstation uses 8080 | `-LocalPort 18080`, then browse to that port |
| `install-jenkins.sh`: `Jenkins key fingerprint is …, expected …` | Jenkins rotated its signing key (it does, yearly), or tampering | Check pkg.jenkins.io before changing `jenkins.env` |
| Windows agent offline (optional) | ❓ untested path | Its Run Command output: `az vm run-command list -g rg-p4lab-core-lab --vm-name vm-agent-win-01` |

## 13. Checkpoint questions

1. You change the job's description in the Jenkins UI. When is your change lost, and where should you have made it?
2. Why doesn't the controller run builds itself?
3. An attacker gets a shell as `jenkins` on the agent. Which secrets can they read? Which could they read on the controller?
4. Why is the agent's key restricted with `from=` when the NSG already blocks SSH from outside?
5. You rotate `p4-svc-jenkins-password`. What else must happen before builds work again? (Hint: `Rotate-LabSecrets.ps1` prints it.)

Answers: [`answers/p09-jenkins/ANSWERS.md`](../../answers/p09-jenkins/ANSWERS.md).

## 14. Cleanup

Go straight on to phase 10 if you can. Otherwise `./scripts/Remove-Lab.ps1 -Mode Session`. Next session, `Invoke-Configure.ps1` rebuilds Jenkins exactly as it is now; the trigger token in Key Vault is kept if the new Jenkins accepts it and replaced if not. If you deployed the Windows agent, set `deploy_windows_agent = false` in `local.auto.tfvars` before the next session.
