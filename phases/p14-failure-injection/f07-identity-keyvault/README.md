# f07 · Identity: Jenkins can't read its secrets

[← Phase 14 exercises](../README.md)

**Scenario.** After a routine restart, Jenkins doesn't come back. The VM is up, SSH works, and nothing changed on the VM.

**You practice (AZ-104):** managed identities, Key Vault RBAC, Key Vault audit logs in Log Analytics, and systemd logs.

## Break it

```powershell
./phases/p14-failure-injection/f07-identity-keyvault/inject.ps1
```

It deletes the Jenkins VM identity's **Key Vault Secrets User** role assignment. Jenkins keeps running, because it read its secrets when it started. Wait about 5 minutes (role changes take a while to reach Key Vault), then restart it the way the script prints:

```text
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@<Jenkins public IP> sudo systemctl restart jenkins
```

## What you'll see

The restart fails: `Job for jenkins.service failed because the control process exited with error code.` The tunnel to `localhost:8080` gets no answer, and `scripts/Test-LabHealth.ps1` reports Jenkins down.

🔮 **Predict:** Jenkins itself never started. What runs before it, and what does that need?

## Where to look

1. **systemd**: which step of the service failed.
2. **The journal** of that step.
3. **Key Vault's audit log**: who asked for which secret, and what was the answer?
4. **The identity's role assignments**, and the Activity Log for who removed one.

## Evidence to collect

On the Jenkins VM:

```text
systemctl status jenkins            (look at the ExecStartPre line)
journalctl -u jenkins -n 30         (fetch-secrets.sh says which secret and why)
```

In the Log Analytics workspace, **Logs** (the Key Vault table depends on how diagnostics are set up, so this covers both):

```kusto
union isfuzzy=true
    (AzureDiagnostics | where ResourceProvider == "MICROSOFT.KEYVAULT"),
    (AZKVAuditLogs)
| where TimeGenerated > ago(2h)
| where OperationName has "SecretGet"
| take 20
```

Look for HTTP status 403 and the caller's object id. If a column name differs, run the first line alone with `| take 5` to see the table's columns.

```powershell
az role assignment list --scope (az keyvault show -n <<YOU SUPPLY: your vault name>> --query id -o tsv) -o table
```

## Root cause

<details>
<summary>Open once you have a theory</summary>

`fetch-secrets.sh` runs before Jenkins (`ExecStartPre` in [`config/jenkins/jenkins-p4lab.conf`](../../../config/jenkins/jenkins-p4lab.conf)). It asks Key Vault for each secret with the VM's managed identity. That identity no longer has **Key Vault Secrets User**, so Key Vault answers 403 Forbidden, the script fails, and systemd never starts Jenkins. Jenkins was fine while running because it only reads secrets at start: the failure surfaced at the next restart, hours or days after the cause.

</details>

## Repair

```powershell
./phases/p14-failure-injection/f07-identity-keyvault/repair.ps1
```

It re-applies the core Terraform stack (check that the plan creates exactly one role assignment), then restarts Jenkins every minute until the role has reached Key Vault, for up to 10 minutes.

## Verify

`systemctl is-active jenkins` prints `active`, `scripts/Test-LabHealth.ps1` shows Jenkins and its agents healthy, and a build succeeds.

## Explain

- A managed identity has no password to rotate or leak, but it's only as good as its role assignments.
- Failures that appear at **restart** have causes that can be days old. The Activity Log and Key Vault's audit log are how you find them.
- Reading secrets at start (rather than storing them on disk) is the trade-off the lab makes: secrets stay in RAM, but Jenkins can't start without Key Vault.

## Prevent

- Manage role assignments only in `terraform/core/rbac.tf`; re-run `terraform plan` regularly to catch drift.
- Alert on Key Vault 403s for the lab's identities (phase 12).
