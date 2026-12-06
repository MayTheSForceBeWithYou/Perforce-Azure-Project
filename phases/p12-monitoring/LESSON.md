# Phase 12 · Monitoring, logging, alerts and diagnostics

[Course map](../../README.md#course-map) · Previous: [Phase 11](../p11-artifacts-and-provenance/LESSON.md) · Next: [Phase 13, backup and disaster recovery →](../p13-backup-and-dr/LESSON.md)

**You already know** log files and `grep`. **After this phase** you can find out what happened on the lab from Azure instead of from SSH sessions: query logs with KQL, read VM metrics, follow a Key Vault read or a blob upload back to the identity that made it, and get an email when something goes wrong.

## 1. Goal

Understand what the lab collects, where it goes and what it costs; query it; and fire a real alert.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Monitor and maintain Azure resources | Interpret metrics in Azure Monitor | 8.4: VM CPU, disk and network metrics |
| Monitor and maintain Azure resources | Configure log settings in Azure Monitor | The data collection rule and the two diagnostic settings (11) |
| Monitor and maintain Azure resources | Query and analyze logs in Azure Monitor | 8.1–8.3, 8.6: KQL against `Syslog`, `Perf`, Key Vault and storage logs, `Usage` |
| Monitor and maintain Azure resources | Set up alert rules, action groups, and alert processing rules | 8.5: the metric and activity log alerts, the action group, an alert processing rule |

**Exam traps to remember**

- **Metrics and logs are different stores.** Platform metrics (CPU, disk, network) exist for every VM with nothing installed, kept 93 days. Anything from *inside* the OS (syslog, memory, per-disk space) needs the **Azure Monitor Agent** and a **data collection rule** (DCR).
- **A diagnostic setting** sends a resource's own logs (Key Vault audit, storage reads and writes) somewhere. Without one, those logs aren't kept anywhere you can query.
- **Activity log ≠ resource logs.** The activity log records control-plane operations (create, delete, role assignment) for 90 days at no charge. Reading a secret or a blob is a data-plane operation: it's only in the resource logs.
- An **action group** says *who* gets told; an **alert rule** says *when*; an **alert processing rule** changes what happens to alerts that fire (mute them during maintenance, add an action group).

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **The P4 server log** (`P4LOG`): logins, commands, errors, trigger output | `/p4/logs/log` on the P4 VM. **Not** sent to Log Analytics: section 11 explains why and how to read it |
| **Trigger logging**: the submit trigger never fails a submit, so its problems have to go somewhere you look | `notify-jenkins.sh` writes to syslog with the tag `p4-notify-jenkins`, which the DCR collects |

## 4. Prerequisites

- Phase 11 (a few builds have published, so there are storage logs). Core running.
- Your alert email from phase 2 (`alert_email`). Check your spam folder for mail from Azure Monitor.

## 5. Estimated time

60 minutes, plus 20 minutes of waiting in 8.5.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. Log Analytics charges per GB ingested; a lab session sends a few megabytes. The 0.5 GB daily cap limits the worst case to $1.38 a day ([cost model](../../reference/cost-model.md)). Queries in the workspace's own retention aren't charged. Alert processing rules aren't in the lab's [pricing snapshot](../../reference/pricing-snapshot.json): the one in 8.5 is deleted at the end of the step, and with core anyway.

## 7. Files

- [`terraform/core/monitoring.tf`](../../terraform/core/monitoring.tf): the workspace, DCRs, action group, alerts and diagnostic settings
- [`terraform/modules/linux-vm/main.tf`](../../terraform/modules/linux-vm/main.tf): the Azure Monitor Agent extension and the DCR association, per VM
- [`config/p4/triggers/notify-jenkins.sh`](../../config/p4/triggers/notify-jenkins.sh): logs to syslog

## 8. Commands

Set these once in your terminal:

```powershell
$core = 'rg-p4lab-core-lab'
$ws = az monitor log-analytics workspace show -g $core -n log-p4lab-lab --query customerId -o tsv
function Get-LabLog([string] $Kql) { az monitor log-analytics query -w $ws --analytics-query $Kql -o table }
```

(`customerId` is the workspace's GUID, which the query API wants instead of its name.) Everything below also works in the portal: workspace **log-p4lab-lab** → **Logs**.

### 8.1 Is anything arriving?

🔮 **Predict:** three VMs, one DCR. Which syslog facilities will you see, and from which computers?

```powershell
Get-LabLog 'Syslog | where TimeGenerated > ago(1h) | summarize count() by Computer, Facility | order by Computer asc'
Get-LabLog 'Perf | where TimeGenerated > ago(15m) | summarize samples=count() by Computer, ObjectName, CounterName'
```

✅ **Explain:** the facilities match `facility_names` in `monitoring.tf`, and only those. `Perf` has one row per counter in `counter_specifiers`, per VM, every 60 seconds. If a VM is missing, its agent or its DCR association is the problem (section 12).

### 8.2 Follow a submit through syslog

Submit something as `dev1` (any small change, as in phase 10), then:

```powershell
Get-LabLog 'Syslog | where TimeGenerated > ago(30m) | where ProcessName == "p4-notify-jenkins" | project TimeGenerated, Computer, SyslogMessage'
Get-LabLog 'Syslog | where TimeGenerated > ago(2h) | where Facility in ("auth", "authpriv") | where SyslogMessage has "Accepted publickey" | project TimeGenerated, Computer, SyslogMessage'
```

🔮 **Predict** before the second query: whose logins will you see? Could anyone but you appear?

> ❓ The queries in this phase haven't been run against the lab's workspace yet (nothing here was deployed while the course was written). If a column such as `ProcessName` comes back empty, run `Syslog | take 5` to see what the agent actually fills in, and record it in `PROGRESS.md`.

### 8.3 Who read that secret? Who wrote that blob?

```kusto
union isfuzzy=true
    (AzureDiagnostics | where ResourceProvider == "MICROSOFT.KEYVAULT"),
    (AZKVAuditLogs)
| where TimeGenerated > ago(4h)
| where OperationName has "SecretGet"
| take 20
```

```kusto
StorageBlobLogs
| where TimeGenerated > ago(4h)
| where OperationName in ("PutBlob", "GetBlob", "DeleteBlob")
| project TimeGenerated, OperationName, StatusCode, AuthenticationType, RequesterObjectId, Uri
| order by TimeGenerated desc
```

Run them in the portal (or pass each to `Get-LabLog` as one line). Match each caller's object id to a VM identity:

```powershell
az vm list -g $core --query "[].{vm:name, principalId:identity.principalId}" -o table
az ad signed-in-user show --query id -o tsv     # you
```

✅ **Explain:** the Jenkins VM reads three secrets at every start (phase 9), the P4 VM reads passwords while it seeds and at every backup, and each build's agent writes two blobs. You downloaded an artifact in phase 11 with your own identity: it's there too. No request uses a key or a SAS: `AuthenticationType` is `OAuth` for all of them.

### 8.4 Metrics, without any agent

```powershell
$vmId = az vm show -g $core -n vm-agent-lx-01 --query id -o tsv
az monitor metrics list --resource $vmId --metric "Percentage CPU" "Available Memory Bytes" --interval PT5M --aggregation Average -o table
az monitor metrics list-definitions --resource $vmId --query "[].name.value" -o tsv | Select-Object -First 20
```

🔮 **Predict:** the agent VM was idle until you started a build. Will the 5-minute averages show the build?

The portal shows the same under the VM's **Metrics**, and burst credits as **CPU Credits Remaining**: when a B-series VM runs out, it slows to its base CPU.

### 8.5 Alerts: fire one, then mute them

```powershell
az monitor metrics alert list -g $core --query "[].{name:name, severity:severity, enabled:enabled, window:windowSize}" -o table
az monitor activity-log alert list -g $core --query "[].{name:name, enabled:enabled}" -o table
az monitor action-group show -g $core -n ag-p4lab-lab --query "emailReceivers[].{name:name, email:emailAddress}" -o table
```

**Fire the CPU alert.** On the agent, keep both CPUs busy for 20 minutes:

```powershell
$jenkinsIp = az vm show -d -g $core -n vm-jenkins-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 -J p4labadmin@$jenkinsIp p4labadmin@vm-agent-lx-01.p4lab.internal "nohup timeout 20m sh -c 'yes > /dev/null & yes > /dev/null & wait' > /dev/null 2>&1 &"
```

🔮 **Predict:** the rule averages over 15 minutes and is checked every 5. How long after you start until the email arrives? After `timeout` ends, what does Azure send?

While you wait: **mute alerts during maintenance** with an alert processing rule. It doesn't stop alerts firing; it stops their action groups running.

```powershell
$coreId = az group show -n $core --query id -o tsv
az monitor alert-processing-rule create -g $core -n apr-p4lab-quiet --rule-type RemoveAllActionGroups --scopes $coreId --description "Mute lab alerts during teardown"
az monitor alert-processing-rule show -g $core -n apr-p4lab-quiet --query "{enabled:properties.enabled, scopes:properties.scopes}"
az monitor alert-processing-rule delete -g $core -n apr-p4lab-quiet --yes
```

Delete it before the CPU alert fires, or you won't get the email: that's the point of the rule.

### 8.6 What does logging cost?

```powershell
Get-LabLog 'Usage | where TimeGenerated > ago(1d) | where IsBillable == true | summarize MB=round(sum(Quantity), 2) by DataType | order by MB desc'
az monitor log-analytics workspace show -g $core -n log-p4lab-lab --query "{retentionDays:retentionInDays, dailyCapGb:workspaceCapping.dailyQuotaGb, sku:sku.name}"
```

`Quantity` is in megabytes. Compare the total with the 0.5 GB cap.

### 8.7 The P4 server log, where it really is

```powershell
$p4Ip = az vm show -d -g $core -n vm-p4-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo tail -n 30 /p4/logs/log"
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo grep -c 'user-login' /p4/logs/log"
```

## 9. Expected output

- 8.1: rows for `vm-p4-01`, `vm-jenkins-01` and `vm-agent-lx-01`, with facilities from the DCR's list (`auth`, `authpriv`, `daemon`, `syslog`, `user`, sometimes `kern`). `Perf`: five counters per VM (`% Processor Time`, `% Used Memory`, `% Used Space`, `Disk Transfers/sec`, `Total Bytes Transmitted`), about 15 samples each per instance. Data appears a few minutes after it happens.
- 8.2: `change <N>: sent to http://vm-jenkins-01.p4lab.internal:8080/p4/change` from `vm-p4-01`; your own SSH logins, from your IP. Nobody else's: the NSGs admit SSH only from your address and from Jenkins to the agents.
- 8.3: `SecretGet` rows with result 200 for the VM identities; `PutBlob` rows with `StatusCode` 201 from the agent's identity and `GetBlob` rows from you, all `OAuth`.
- 8.4: a table of 5-minute points; the build shows as a short rise in CPU on the agent.
- 8.5: one metric alert (`alert-p4lab-vm-cpu`, severity 3, 15-minute window) and one activity log alert (`alert-p4lab-lock-deleted`); an email titled with **Fired** about 15–20 minutes after the start, and one with **Resolved** some time after the load stops.
- 8.6: a few MB in total, most of it `Perf` and `Syslog`; retention 30, cap 0.5, `PerGB2018`.
- 8.7: log entries for commands such as `user-sync` (Jenkins) and `user-admin checkpoint` (backups).

## 10. Verification

`./scripts/Test-LabHealth.ps1` is unchanged by this phase. Record phase 12 in [`PROGRESS.md`](../../PROGRESS.md) with the total MB from 8.6 and how long the alert email took in 8.5.

## 11. Explanation

### What goes where

| Source | Path | Table | Why |
|---|---|---|---|
| Syslog on the three Linux VMs (6 facilities, Info and up) | Azure Monitor Agent → DCR `dcr-p4lab-linux-lab` → workspace | `Syslog` | Logins, service starts and stops, the trigger's messages |
| 5 performance counters, every 60 s | same | `Perf` | Memory and disk space, which platform metrics don't show |
| Key Vault audit events | diagnostic setting on the vault | `AzureDiagnostics` (or `AZKVAuditLogs`) | Who read which secret |
| Blob reads, writes, deletes on the persist account | diagnostic setting on the account's blob service | `StorageBlobLogs` | Who uploaded, downloaded or deleted an artifact or backup |
| VM CPU, disk, network | platform metrics, nothing to configure | metrics, not logs | The CPU alert |
| Create, delete, role changes, lock deletion | activity log, nothing to configure | activity log | The lock alert |

The Windows agent, if you deploy it, gets its own DCR (`Microsoft-Event`: System and Application errors and warnings, plus three counters).

**The agent and the rule are separate.** The Azure Monitor Agent is a VM extension (`AzureMonitorLinuxAgent`) that does nothing until a **DCR association** links the VM to a rule. One rule serves all three Linux VMs; change the rule, and every associated VM collects the new set.

### Why the P4 server log isn't in Log Analytics

Syslog is collected because every Linux program already writes to it. p4d writes its own file instead. The Azure Monitor Agent can collect a text file, but that needs a custom table in the workspace and a DCR with a file data source, and the agent has to be able to read `/p4/logs/log`, which belongs to the `perforce` account. None of that could be tested without Azure, so the lab leaves it out: it's listed as a gap in [`reference/az104-coverage.md`](../../reference/az104-coverage.md). The trigger's messages, which you most need when builds don't start, do reach Log Analytics through syslog.

### Alerts that fit a lab

- **CPU over 90% for 15 minutes**, on every VM in the core group, by one rule. On a B-series VM that's the sign it will soon run out of burst credits and slow down. Severity 3 (informational).
- **A lock deleted in the persist group.** Deleting the storage account's lock is the step before deleting the backups. An activity log alert is free, and it's an email you never expect to get.
- **Budgets** (phase 2) are the cost alerts. They're evaluated about once a day, so they report spend; they don't prevent it.

There's no "VM stopped" or "P4 down" alert. For a lab that's torn down every evening, they would fire every evening. `Test-LabHealth.ps1` is the up/down check.

### The daily cap

At 0.5 GB a day, the workspace stops accepting billable data until the next day (UTC), and the lab's syslog and counters are lost until then. Security-relevant gaps are the risk: a real deployment would set the cap far above normal volume and alert on it, not use it as the primary cost control. Here it limits a mistake (for example, adding a debug-level syslog facility) to $1.38 a day.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Syslog` or `Perf` empty for a VM | The agent extension failed, or no DCR association | `az vm extension list -g $core --vm-name <vm> -o table`; `az monitor data-collection rule association list --resource <vm id> -o table` |
| Data from 20 minutes ago but not the last 5 | Ingestion delay, normal | Wait |
| `StorageBlobLogs` doesn't exist | No blob operation since the diagnostic setting was created, or not yet ingested | Run a build (phase 10), wait 10 minutes |
| `Failed to resolve table or column` | The table has no data yet, or a different name | `union isfuzzy=true` as in 8.3, or `search * \| take 10` |
| No alert email | Spam folder; or an alert processing rule is muting it; or the rule hasn't evaluated 15 minutes yet | `az monitor alert-processing-rule list -g $core`; the **Alerts** page shows fired alerts even without email |
| `az monitor log-analytics query`: workspace not found | Name instead of GUID | Use `customerId`, as in the setup lines |

## 13. Checkpoint questions

1. A VM's CPU is in the metrics but not its memory. Why, and what would you change to get memory?
2. Someone downloaded a backup blob last night. Which log tells you who, and which column identifies them?
3. Why doesn't the lab alert when a VM stops?
4. You add the `local0` facility at Debug level to the DCR, and a chatty program logs there. What happens to cost, and what protects you?
5. What's the difference between disabling an alert rule and adding an alert processing rule that removes its action groups?

Answers: [`answers/p12-monitoring/ANSWERS.md`](../../answers/p12-monitoring/ANSWERS.md).

## 14. Cleanup

Delete `apr-p4lab-quiet` if you didn't (8.5). The CPU load stops by itself after 20 minutes. End the session with `./scripts/Remove-Lab.ps1 -Mode Session`: the workspace is in core and goes with it. Its logs go too: export anything you want to keep as evidence first (a screenshot or `-o json > file` is enough for `PROGRESS.md`).
