# Phase 15 answers

1. **Stop the P4 VM reading Jenkins' secrets.** Replace the P4 VM's vault-wide Key Vault Secrets User with one assignment per secret it needs: the P4 passwords (`p4-admin-password`, `p4-op-backup-password`, the user passwords) and nothing else. Key Vault RBAC allows a role scoped to a single secret. The new problem: every secret must exist before its assignment can be created, and the list must be kept in step with the secrets. A secret added later (like the trigger token Jenkins creates after core is deployed) needs its own assignment, or it fails with a 403 that nobody expected. A second vault per role avoids per-secret assignments, at the price of a second vault to name, protect and purge.

2. **A 403 versus a missing role assignment.** The list shows only what's granted at the scopes you asked about. Access can also come from an inherited assignment at a higher scope, a group the identity belongs to, a vault access policy (if the vault weren't in RBAC mode), or a key or SAS token; and the request can be refused by a firewall even when a role allows it. A probe asks the real service with the real identity's token, so every one of those is included. A 403 proves that this identity, from this VM, over this network path, is refused right now.

3. **Which finding first, for a real studio** (a reasoned answer is right). A strong choice is **#1, vault-wide secret access**: today one compromised VM yields every secret, including the P4 super user's password, which means full control of the source code. The fix costs nothing. **#7 (Owner every day)** is a close second: PIM needs Entra ID P2 licences, but an attacker with your session can do anything. **#6 (backups in LRS without immutability)** is the one that decides whether you survive ransomware.

4. **Rotating the password doesn't break builds permanently.** "Unlimited" is how long a ticket stays valid, not a promise that it survives a password change: P4 invalidates a user's tickets when the password changes. The p4 plugin logs in with the credential stored in Jenkins whenever it has no valid ticket. Jenkins reads its credentials from Key Vault when it starts (`fetch-secrets.sh`), so after the restart it holds the new password and logs in again. Without the restart, it keeps trying the old one: `P4: Invalid credentials`.

5. **Two ways in despite `Test-Exposure.ps1` passing** (any two):
   - From **your own address**: anything else on your network that shares your public IP (other devices behind the same router, a café's Wi-Fi) can reach SSH and P4.
   - A **vulnerability in the exposed services**: sshd or p4d, reachable from your address, is only as safe as its patch level.
   - **Stolen credentials**: your SSH private key, or a P4 password, used from your address or from a machine you've compromised.
   - **Your Azure credentials**: the management plane (portal, `az`) is reachable from the whole internet; with your account an attacker can open any NSG rule.
   - **The supply chain**: a malicious Jenkins plugin update, a package mirror, or a change submitted to the depot that the pipeline then builds and runs.
