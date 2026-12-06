# Phase 6 · Installing P4 Server through configuration as code

[Course map](../../README.md#course-map) · Previous: [Phase 5](../p05-p4-server-vm/LESSON.md) · Next: [Phase 7, depots, streams and protections →](../p07-p4-structure/LESSON.md)

**You already know** package managers and systemd. **After this phase** P4 Server 2026.2 runs on the P4 VM with TLS, your workstation trusts it and talks to it, and you can explain where its database, journal, checkpoints and logs live, and why it isn't in Unicode mode.

## 1. Goal

Install and configure P4 Server with one idempotent command, connect to it from Windows, and understand every decision the install script makes.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Compute | Manage virtual machines (configuration, extensions) | Configuring a VM from the repository over SSH; cloud-init vs configuration scripts |
| Identities and governance | Managed identities | The P4 VM reads its passwords from Key Vault with its own identity |

**Exam traps to remember**

- **Custom data (cloud-init) is readable** by anyone who can read the VM's model. Never put secrets in it. The lab passes only packages and the disk layout.
- **Run Command** and the **Custom Script Extension** are Azure's ways to run scripts on a VM without SSH; the lab uses SSH because you need it anyway, and uses Run Command for the Windows agent.

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **P4ROOT**: the server's database (`db.*`) and, by default, depot files | `/p4/root` on the data disk |
| **Journal**: every database change since the last checkpoint, written as it happens | `/p4/journals/journal` |
| **Checkpoint**: the whole database as one file; with the journal and depot files, a backup | written to `/p4/checkpoints` (`journalPrefix`) |
| **Server log** | `/p4/logs/log` |
| **TLS**: `ssl:` in P4PORT; a self-signed certificate; clients **trust** its fingerprint | `/p4/ssl`, owner-only |
| **Unicode mode**: off (and the decision is one-way) | text is stored as UTF-8 bytes |
| **Case handling**: sensitive (the Linux default), with a trigger that blocks case-only collisions | phase 7 |
| **Security level 4** (the default since 2026.1): strong passwords, ticket-based login | `p4 login` with a ticket, never a password per command |
| **Super user**: the first user, who sets the protections table | `p4admin` |

## 4. Prerequisites

- Phase 5. If you tore down at the end of it, start a session: `./scripts/Deploy-Lab.ps1 -SkipConfigure`.
- The first time, the P4 server starts empty and is seeded with the sample game. In later sessions `Invoke-Configure.ps1` restores the backup `Remove-Lab.ps1` took, so you continue where you stopped (section 11). Phase 13 looks at backups in depth.

## 5. Estimated time

60 minutes.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour** while it exists. P4 itself is free (the free tier).

## 7. Files

- [`config/p4/install-p4d.sh`](../../config/p4/install-p4d.sh): the install, step by step
- [`config/p4/p4lab.env`](../../config/p4/p4lab.env): every setting, none secret
- [`config/p4/p4d.service`](../../config/p4/p4d.service): the systemd unit, hardened
- [`config/p4/lib.sh`](../../config/p4/lib.sh), [`config/common/azure.sh`](../../config/common/azure.sh): helpers, Key Vault access
- [`config/p4/seed-p4.sh`](../../config/p4/seed-p4.sh) and [`config/p4/seed-game.sh`](../../config/p4/seed-game.sh): run in the same step (phases 7 and 8 explain them)
- [`scripts/Invoke-Configure.ps1`](../../scripts/Invoke-Configure.ps1), [`scripts/Install-P4Client.ps1`](../../scripts/Install-P4Client.ps1), [`scripts/Enter-LabP4.ps1`](../../scripts/Enter-LabP4.ps1)

## 8. Commands

### 8.1 Install and configure P4

🔮 **Predict:** the script will verify a signing key before it installs anything. Why would a fingerprint in a Git repository be better than trusting whatever key the download server hands out?

```powershell
./scripts/Invoke-Configure.ps1 -Role p4
```

It copies `config/p4`, `config/common` and `game/` to `/opt/p4lab` on the VM, then runs `install-p4d.sh`, restores the newest backup if this is a new, empty server and a backup exists, and runs `seed-p4.sh` and `seed-game.sh`. It ends by printing the server's P4PORT and **TLS fingerprint**. Note the fingerprint.

The first time, there's no backup yet: the output says `No backup in … yet: starting a new server`, and `seed-game.sh` imports the sample game.

### 8.2 A P4 client on your workstation

```powershell
./scripts/Install-P4Client.ps1      # checks Perforce's published SHA-256 before installing
```

Open a new terminal, then:

```powershell
./scripts/Enter-LabP4.ps1 -User p4admin
p4 info
```

🔮 **Predict:** `Enter-LabP4.ps1` prints a fingerprint too. Where did it get it, and should it match 8.1's?

### 8.3 Look at the server from the inside

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@<P4 VM public IP>
```

On the VM:

```text
systemctl status p4d --no-pager
sudo ls -la /p4 /p4/ssl
sudo tail -n 20 /p4/logs/log
cat /etc/perforce/p4lab.env
systemctl list-timers p4-backup.timer --no-pager
exit
```

### 8.4 The server's configuration

```powershell
p4 configure show
p4 -ztag info | Select-String 'caseHandling|unicode|serverEncryption|serverCertExpires'
```

### 8.5 Break it: the server stops

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@<P4 VM public IP> sudo systemctl stop p4d
p4 info                    # 🔮 predict the message
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@<P4 VM public IP> sudo systemctl start p4d
p4 info
```

### 8.6 Break it: you don't trust the server any more

```powershell
p4 trust -d                # forget its fingerprint
p4 info                    # 🔮 predict
./scripts/Enter-LabP4.ps1 -User p4admin
```

### 8.7 Apply a rotated password

Phase 5 rotated `p4-dev1-password`, and this session's secrets are new anyway. Rotate it again, and apply it on the server:

```powershell
./scripts/Rotate-LabSecrets.ps1 -Name p4-dev1-password
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@<P4 VM public IP> sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh dev1
./scripts/Enter-LabP4.ps1 -User dev1
```

## 9. Expected output

- 8.1 ends with `P4 Server is running on ssl:1666`, `Seeded. Users: …`, `Imported.` and a table with your `P4PORT` (`ssl:p4lab-lab-<suffix>.eastus2.cloudapp.azure.com:1666`) and `Fingerprint: …`.
- 8.2 shows the same fingerprint, and `p4 info` includes:

```text
Server root: /p4/root
Server version: P4D/LINUX26X86_64/2026.2/3151160 (2026/11/18)
Server encryption: encrypted
Server cert expires: … 2028 GMT
Server license: none
Case Handling: sensitive
```

- 8.3: `active (running)`; `/p4` has `root`, `journals`, `checkpoints`, `logs`, `ssl`, `triggers`, owned by `perforce`; `/p4/ssl` is `drwx------` with `privatekey.txt` readable by `perforce` only; the backup timer is scheduled for 21:30 UTC.
- 8.4: `security=4`, `dm.user.noautocreate: 2`, `journalPrefix=/p4/checkpoints/p4lab`, the three `filesys.*.min` values, `monitor=1`, and the startup values `P4ROOT`, `P4PORT`, `P4JOURNAL`, `P4LOG`.
- 8.5: `p4 info` fails to connect (connection refused) while p4d is stopped, and works after the start.
- 8.6: `p4 info` refuses to connect because the server's fingerprint isn't trusted; `Enter-LabP4.ps1` installs the right one again.
- 8.7: the rotate script ends `dev1 now uses the current value of p4-dev1-password`, and `Enter-LabP4.ps1 -User dev1` logs in with it.

## 10. Verification

`./scripts/Test-LabHealth.ps1` now passes `P4 port`, `P4 service` and `P4 free-tier limits`. Record phase 6 in [`PROGRESS.md`](../../PROGRESS.md) with the `p4 info` lines above (not the fingerprint, which is yours).

## 11. Explanation

### What `install-p4d.sh` does, in order

1. **Prerequisites**: Ubuntu 24.04, and `/p4` mounted. It fails clearly rather than installing onto the OS disk.
2. **Repository**: downloads Perforce's package signing key and compares its fingerprint with the one in `p4lab.env` before trusting it. A tampered key or download server would be caught here.
3. **Package**: installs exactly `p4-server=2026.2-3151160~noble` and **holds** it, so an unattended `apt upgrade` can't change the server version (a P4 Server upgrade is a deliberate procedure; you can't downgrade a 2026.2 database).
4. **Directories** on `/p4`, owned by the `perforce` account; `/p4/ssl` owner-only, as the admin guide requires.
5. **TLS**: `p4d -Gc` creates a private key and a self-signed certificate (valid two years); `p4d -Gf` prints its fingerprint.
6. **systemd unit** ([`p4d.service`](../../config/p4/p4d.service)): runs p4d as `perforce`, restarts it on failure, and lets it write only under `/p4`.
7. **Backup timer**: daily at 21:30 UTC (phase 13).

Perforce also ships a `configure-p4d.sh`, but its options aren't documented, so the lab doesn't use it: every setting here is visible in the repository.

### Unicode and case: decided before any data exists

Unicode mode can't be turned off once on. Perforce's own advice is not to use it just to store Unicode text: a non-Unicode server stores UTF-8 files byte for byte. The lab's JSON, which contains non-ASCII text, is stored as plain `text`. (The `utf8` file type would add a byte-order mark on sync, which breaks JSON; the end-to-end test caught that.)

The server is **case-sensitive**, the Linux default. Windows and macOS workspaces aren't, so `Art/hero.png` and `art/hero.png` would be one file there and two on the server. Phase 7's submit trigger refuses such collisions.

### Trust is about identity, not encryption

TLS encrypts either way. The fingerprint is how p4 knows it's talking to *your* server. `Enter-LabP4.ps1` reads the fingerprint from the server **over SSH**, a channel you already authenticated through the VM's host key, and installs that exact value with `p4 trust -i`. If someone intercepted port 1666, p4 would refuse to connect.

### Starting a session from the last backup

`Remove-Lab.ps1 -Mode Session` backs the server up before it deletes the VM. The next session's VM has an empty `/p4`, so `Invoke-Configure.ps1` runs [`p4-restore.sh`](../../config/p4/backup/p4-restore.sh) `latest --yes --if-new-server`:

1. If `/p4/root/.p4lab-initialized` exists, the server already holds lab data: nothing happens. `seed-game.sh` writes that marker after the first import, and because it's inside the P4 root, every backup carries it.
2. If there's no backup in `p4-backups` yet, nothing happens: a new server.
3. Otherwise it downloads the newest backup, rebuilds the database from its checkpoint (`p4d -jr`), starts p4d and runs `p4 verify`.

`seed-p4.sh` then re-applies the users, groups and protections from Git (a no-op if nothing changed), and `seed-game.sh` sees the marker and imports nothing. The passwords still work because the Key Vault is in the persist stack and survives the teardown. Anything submitted after the last backup is lost: that's the **recovery point**. To start a new session with an empty server instead, run `./scripts/Invoke-Configure.ps1 -Role p4 -FreshP4`.

### Passwords without exposure

The seed and rotate scripts read passwords from Key Vault on the VM and pipe them to `p4` on standard input. A password set by a super user is **expired** in P4 2026.2 (the user must change it at the next login), so the scripts set a random temporary password and then have the user change it to the Key Vault value.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `install-p4d.sh`: `/p4 isn't mounted` | The data disk wasn't set up by cloud-init | Phase 5, 8.3: check the disk path |
| `signing key fingerprint is …, expected …` | Perforce rotated its key, or something is tampering | Check the key on perforce.com before changing `p4lab.env` |
| `p4 info`: "Connect to server failed" | p4d stopped, wrong P4PORT, or your IP changed | `systemctl status p4d`; `./scripts/Update-AccessIp.ps1` |
| `p4 login`: "password invalid or unset" | Wrong password, or the user has no protections line | Phase 14 [f01](../p14-failure-injection/f01-p4-permissions/README.md) |
| `seed-p4.sh` fails on a configurable | The server didn't accept a value | `p4 configure show <name>` on the VM |
| `p4: command not found` | Not on PATH yet | Open a new terminal after `Install-P4Client.ps1` |

## 13. Checkpoint questions

1. Which three things together make a complete P4 backup?
2. Why does the install script hold the `p4-server` package?
3. You turn on Unicode mode by mistake on a server with data. What can you do?
4. `p4 info` shows `Server encryption: encrypted`. Does that prove you're talking to your server?
5. Why does the seed script set a temporary password before the real one?

Answers: [`answers/p06-p4-install/ANSWERS.md`](../../answers/p06-p4-install/ANSWERS.md).

## 14. Cleanup

Delete nothing yet if you go straight on to phase 7. Otherwise end the session with `./scripts/Remove-Lab.ps1 -Mode Session` (it backs up P4 first). Your workstation keeps the trust and a ticket for the server's address, which changes next session: `Enter-LabP4.ps1` handles that.
