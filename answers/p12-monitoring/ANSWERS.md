# Phase 12 answers

1. **CPU in metrics, memory not.** CPU is a **platform metric**: the hypervisor measures it from outside the VM, so every VM has it with nothing installed. Memory use as the OS sees it is only known inside the VM, so it needs the Azure Monitor Agent and a data collection rule with a memory counter. The lab's DCR collects `Memory(*)\% Used Memory` into the `Perf` table. (Azure also offers a host-level `Available Memory Bytes` metric for many VM sizes.)

2. **Who downloaded a backup?** `StorageBlobLogs` in the workspace, from the persist account's diagnostic setting: `OperationName == "GetBlob"` on a `p4-backups` URI. `RequesterObjectId` identifies the caller (an Entra user or a managed identity), with `CallerIpAddress` showing from where. The activity log wouldn't show it: a read is a data-plane operation.

3. **No "VM stopped" alert.** The lab stops and deletes its VMs on purpose at the end of every session, and auto-shutdown stops them at 22:00 UTC. An alert would fire every time, and alerts that always fire get ignored. `Test-LabHealth.ps1` is the check you run when you expect the lab to be up.

4. **A chatty `local0` at Debug.** Ingestion grows with every message, and Log Analytics bills per GB ingested. The daily cap (0.5 GB) stops billable ingestion for the rest of the UTC day, which limits the cost to about $1.38 a day, but also stops *all* collection, including the logs you want. The real fix is to collect only the facilities and levels you need.

5. **Disabling a rule vs an alert processing rule.** A disabled rule doesn't evaluate: no alert is created, nothing is recorded. An alert processing rule that removes action groups lets the rule evaluate and the alert fire (it appears in **Alerts**, with its history) but suppresses the notifications. Processing rules can also be scheduled (a maintenance window) and cover many rules at once by scope.
