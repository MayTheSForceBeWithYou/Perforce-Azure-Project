# Final review questions

For [phase 18](../phases/p18-az104-review/LESSON.md). Answer each one without the lessons first, then open the answer. Mark the ones you missed and come back to them a day later. The phase in brackets is where the topic is taught.

## Identities and governance

1. You're Owner on the subscription. Why can't you read a blob in `artifacts` until you're given another role? (1, 11)
   <details><summary>Answer</summary>Owner is a control-plane role: it manages resources but has no data actions. Reading blob contents needs a data-plane role such as Storage Blob Data Reader, assigned at the account or the container.</details>

2. The lab's VM roles are scoped to containers or the vault, not the resource group. What's the benefit, and what's the cost? (5, 15)
   <details><summary>Answer</summary>Least privilege: a compromised agent can touch two containers, not every account in the group. The cost is more assignments to manage, and each one needs its target to exist first.</details>

3. A policy with the **Deny** effect is assigned. A resource that already broke the rule existed before. What happens to it? (2, 15)
   <details><summary>Answer</summary>Nothing: Deny stops new or updated requests. The existing resource shows as non-compliant once evaluation runs.</details>

4. Why does the inherit-tag policy assignment need a managed identity and the Tag Contributor role? (2)
   <details><summary>Answer</summary>The Modify effect changes resources; a remediation task acts as the assignment's identity, which needs permission to write tags.</details>

5. Someone deletes the persist resource group with `az group delete`. What happens, and why? (2, 16)
   <details><summary>Answer</summary>It fails with `ScopeLocked` and nothing is deleted: a delete lock on a resource in a group blocks the whole group delete.</details>

6. A budget reached 100% at 14:00. When will you hear about it, and what stops the VMs? (0)
   <details><summary>Answer</summary>Cost data is late (8–24 hours, up to 72 on pay-as-you-go) and budgets are evaluated about daily, so the email may come the next day. Nothing stops the VMs: budgets only notify.</details>

7. Name the lab's three resource groups and why they have different lifetimes. (0, 2)
   <details><summary>Answer</summary>`rg-p4lab-tfstate` (Terraform's state: until the end of the course), `rg-p4lab-persist-lab` (backups, artifacts, network, Key Vault: across sessions), `rg-p4lab-core-lab` (VMs and everything billed by the hour: one session).</details>

## Storage

8. Shared keys are disabled on both storage accounts. Name one thing that stops working and what the lab uses instead. (1, 3)
   <details><summary>Answer</summary>Account keys, account SAS and service SAS stop working (and stored access policies with them). The lab uses Entra ID: data roles and `--auth-mode login`, and a user delegation SAS when a link is needed.</details>

9. The storage firewall denies by default. How do the VMs get through without public IP rules? (3, 4)
   <details><summary>Answer</summary>The subnets have the `Microsoft.Storage` service endpoint and the account has VNet rules for them.</details>

10. An artifact was overwritten by a bad build. Does blob soft delete bring it back? (3, 14)
    <details><summary>Answer</summary>No: soft delete protects against deletion. Overwrites need blob versioning (on for the state account, not the persist account).</details>

11. What do the lifecycle rules do to `p4-backups`, and why Cool at 7 days? (3, 13)
    <details><summary>Answer</summary>Move to Cool at 7 days and delete at 30. Old backups are rarely read, so the cheaper storage tier fits; Cool has higher read costs, which a rare restore can afford.</details>

## Compute

12. A VM was shut down with `sudo shutdown`. Is it still billed for compute? (0, 5)
    <details><summary>Answer</summary>Yes: it's Stopped, not deallocated. Only a deallocation (portal Stop, `az vm deallocate`) ends compute billing.</details>

13. Why does the P4 server keep its depot on a separate data disk? (5)
    <details><summary>Answer</summary>To separate the data from the OS: a disk sized for the depot that you can snapshot, detach or replace without touching the OS disk.</details>

14. A snapshot of the running P4 data disk is crash-consistent. Why isn't that enough on its own? (13)
    <details><summary>Answer</summary>The `db.*` files may be mid-write. P4's checkpoint is the consistent copy of the database; the snapshot is only safe to use after P4's own recovery, or alongside a checkpoint.</details>

15. You resize a VM to `Standard_D2s_v5` and get `RequestDisallowedByPolicy`. Which assignment refused it, and where is it defined? (5)
    <details><summary>Answer</summary>The allowed-VM-sizes assignment on `rg-p4lab-core-lab`, in `terraform/core/governance.tf`.</details>

## Networking

16. Two NSG rules match a packet: priority 200 Allow and priority 4000 Deny. What happens? (4)
    <details><summary>Answer</summary>Allowed: the lowest priority number is evaluated first, and evaluation stops at the first match.</details>

17. Why does the lab use ASGs instead of IP addresses in rules between VMs? (4, 9)
    <details><summary>Answer</summary>Rules follow the role, not the address: a rebuilt VM gets a new private IP but joins the same ASG, so no rule changes.</details>

18. How does Jenkins reach the P4 server by name, when every session gets new addresses? (5, 10)
    <details><summary>Answer</summary>The private DNS zone `p4lab.internal` with auto-registration: each VM's name resolves to its current private IP.</details>

19. Port 8080 isn't open to the internet. How do you reach the Jenkins UI? (9)
    <details><summary>Answer</summary>Through an SSH tunnel (`Open-LabJenkins.ps1`): `localhost:8080` on your machine forwards to the controller's 8080 inside the encrypted SSH connection.</details>

20. Which Network Watcher tool tells you which rule blocks a packet, without sending one? (14)
    <details><summary>Answer</summary>IP flow verify (`az network watcher test-ip-flow`).</details>

## Monitoring and backup

21. Which table would show who deleted a blob, and which shows who deleted a role assignment? (12, 14)
    <details><summary>Answer</summary>`StorageBlobLogs` for the blob (data plane); the activity log for the role assignment (control plane).</details>

22. What does an alert processing rule do that an alert rule can't? (12)
    <details><summary>Answer</summary>It acts on alerts after they fire: for example, suppresses notifications during a maintenance window (the lab's teardown) without disabling the alert rules.</details>

23. Why is the optional Recovery Services vault in its own resource group? (13)
    <details><summary>Answer</summary>After protection stops, soft-deleted backup items are kept 14 days and the vault can't be deleted until then; in its own group it can't hold up core's teardown.</details>

24. What's the lab's recovery point for P4, and how would you shorten it? (13)
    <details><summary>Answer</summary>The last backup: daily at 21:30 UTC, plus one at every session teardown. Ship the rotated journals off the server more often, or replicate, so you lose minutes instead of a day.</details>

## Perforce

25. A user with a correct password gets `password invalid or unset`. What do you check first? (7, 14)
    <details><summary>Answer</summary>`p4 protects -u <user>` as a super user: a user with no protections line gets that message.</details>

26. Why are `.png` and `.wav` files `+l` in the typemap? (7, 8)
    <details><summary>Answer</summary>Exclusive lock: binary files can't be merged, so only one person may have them open for edit at a time.</details>

27. What's the difference between a checkpoint and a journal? (13)
    <details><summary>Answer</summary>A checkpoint is the whole database at one moment; the journal records every change since. Restore = checkpoint, then replay journals.</details>

28. Why does the build user (`svc-jenkins`) have `read` only? (7, 15)
    <details><summary>Answer</summary>A build needs to sync, not submit; if the credential leaks, nobody can change the source with it.</details>

## Jenkins and the pipeline

29. Where do Jenkins' secrets live on the controller, and why there? (9)
    <details><summary>Answer</summary>In `/run/jenkins-secrets`, on tmpfs (RAM), fetched from Key Vault at each start by the VM's identity: never on disk, never in the image or the repository.</details>

30. Why has the controller zero executors? (9)
    <details><summary>Answer</summary>Builds run code from the depot; on the controller they could read its secrets and configuration. Agents are the only place a build runs.</details>

31. A build reports success, but on a different changelist than requested. Why is that worse than a failure, and how does the lab prevent it? (10, 14 f02)
    <details><summary>Answer</summary>Nobody notices: wrong code ships as if it were right. The pipeline checks the changelist is a submitted change in `//game/main` before building, and records it in `build-info.json`.</details>

32. How do you prove that an artifact came from a given changelist? (11)
    <details><summary>Answer</summary>Rebuild that changelist in a clean workspace synced to `@N` and compare `inputs_sha256` (and the package hash, with the same build number) with the archived `build-info.json`.</details>

## Operations

33. Put these in teardown order and say why: Key Vault purge, terraform destroy core, delete state, delete persist group. (16)
    <details><summary>Answer</summary>Destroy core, delete persist (after removing its lock), purge the vault, delete state last: each step only removes what later steps don't need, and state survives until nothing else can fail.</details>

34. After a full teardown, what does a rebuild need that isn't in the repository? (17)
    <details><summary>Answer</summary>Your Azure sign-in, your SSH key, an alert email. Secrets are generated anew; depot history is gone unless a backup was kept elsewhere.</details>
