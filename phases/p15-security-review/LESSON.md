# Phase 15 · Security review and least-privilege hardening

[Course map](../../README.md#course-map) · Previous: [Phase 14](../p14-failure-injection/LESSON.md) · Next: [Phase 16, complete teardown →](../p16-teardown/LESSON.md)

**You already know** what every identity, rule and secret in the lab is for. **After this phase** you've audited the deployed lab rather than its code: what's reachable from the internet, who holds which role, what each identity can *actually* do, and where the lab knowingly takes a shortcut. You can explain each shortcut, its risk, and what a production design would do instead.

## 1. Goal

Run a security review of the live lab, prove its least-privilege claims with probes, record the findings with a decision for each, and harden what's worth hardening.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Identities and governance | Manage built-in Azure roles; assign roles at different scopes; interpret access assignments | 8.2, 8.3: every assignment in the lab, and what each one really allows |
| Identities and governance | Implement and manage Azure Policy | 8.4: compliance state |
| Networking | Configure and verify NSGs; evaluate effective rules | 8.1 |
| Storage | Configure storage firewalls, access keys, and Entra authorization | 8.1: no shared keys, no anonymous access, deny by default |

**Exam traps to remember**

- **Scope is inherited downward.** A role at the subscription applies to every group and resource in it; a role at a vault applies to every secret in it. The narrowest scope that works is the right one.
- **Key Vault RBAC can be scoped to a single secret**, not only to the vault.
- **Owner can grant itself anything** (it includes `Microsoft.Authorization/roleAssignments/write`). Holding Owner day to day is itself a finding.

## 3. Perforce concepts introduced

| Concept | In the lab |
|---|---|
| **Security level** (`security=4`): strong passwords, tickets only, no unauthenticated commands | Set by `seed-p4.sh` (phase 7) |
| **Ticket lifetime per group** (`Timeout`) | 12 hours for people; **unlimited** for `build` and `automation`: a finding (8.6) |
| **User types**: standard (licensed), operator, service | `op-backup` is an operator: it can checkpoint and nothing else |

## 4. Prerequisites

- Phase 14 finished, every fault repaired. Core running and healthy.

## 5. Estimated time

90 minutes.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**. The probes write and delete a 14-byte blob in two containers.

## 7. Files

- [`phases/p15-security-review/Test-LeastPrivilege.ps1`](Test-LeastPrivilege.ps1): the identity probes; the VM side is `probe-secret` and `probe-blob-write` in [`faults.sh`](../p14-failure-injection/faults.sh)
- [`scripts/Test-Exposure.ps1`](../../scripts/Test-Exposure.ps1) and its rule logic, `Get-LabNsgRuleFinding` in [`scripts/lib/LabCommon.ps1`](../../scripts/lib/LabCommon.ps1)
- [`terraform/core/rbac.tf`](../../terraform/core/rbac.tf), [`terraform/persist/keyvault.tf`](../../terraform/persist/keyvault.tf), [`terraform/persist/main.tf`](../../terraform/persist/main.tf), [`terraform/persist/network.tf`](../../terraform/persist/network.tf)
- [`config/p4/specs/protect.txt`](../../config/p4/specs/protect.txt), [`config/p4/specs/group-build.txt`](../../config/p4/specs/group-build.txt), [`config/jenkins/casc/jenkins.yaml`](../../config/jenkins/casc/jenkins.yaml)
- [`reference/security-checklist.md`](../../reference/security-checklist.md): the checklist this phase walks through

## 8. Commands

### 8.1 What can the internet reach?

```powershell
./scripts/Test-Exposure.ps1
az network nic list-effective-nsg -g rg-p4lab-core-lab -n nic-vm-p4-01 --query "value[].effectiveSecurityRules[?access=='Allow' && direction=='Inbound'].{name:name, ports:destinationPortRange, from:sourceAddressPrefix}" -o table
```

🔮 **Predict:** which ports on which VM can your workstation reach directly, and which can nobody on the internet reach?

### 8.2 Every role assignment in the lab

```powershell
$sub = az account show --query id -o tsv
az role assignment list --all --query "[?contains(scope, 'p4lab')].{role:roleDefinitionName, type:principalType, principal:principalId, scope:scope}" -o table
az role assignment list --assignee (az ad signed-in-user show --query id -o tsv) --scope "/subscriptions/$sub" --include-inherited --query "[].{role:roleDefinitionName, scope:scope}" -o table
az vm list -g rg-p4lab-core-lab --query "[].{vm:name, principal:identity.principalId}" -o table
```

Match each principal to a VM, a policy assignment or you. For each row, write down in one sentence why it's needed.

### 8.3 What can each identity really do?

The table in 8.2 says what's granted. The probes check what works, from each VM, with that VM's own identity:

```powershell
./phases/p15-security-review/Test-LeastPrivilege.ps1
```

🔮 **Predict** before you run it: can the P4 server's identity read the Jenkins admin password?

### 8.4 Is policy being enforced?

```powershell
az policy assignment list -g rg-p4lab-core-lab --query "[].{name:displayName, effect:parameters}" -o table
az policy state list -g rg-p4lab-core-lab --filter "complianceState eq 'NonCompliant'" --query "[].{policy:policyDefinitionName, resource:resourceId}" -o table
```

Then try to break a policy: ask for a VM size the lab doesn't allow, without creating anything:

```powershell
az vm create -g rg-p4lab-core-lab -n vm-policy-test --image Ubuntu2404 --size Standard_D4s_v5 --validate
```

🔮 **Predict:** what stops it, and at which point: validation, or later?

### 8.5 Inside the VMs

```powershell
$p4Ip = az vm show -d -g rg-p4lab-core-lab -n vm-p4-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo sshd -T | grep -E '^(passwordauthentication|permitrootlogin|pubkeyauthentication) '"
./scripts/Enter-LabP4.ps1 -User p4admin
p4 configure show security
p4 protects -u svc-jenkins
p4 protects -u artist1 //game/main/src/...
p4 -ztag users -a | Select-String '^\.\.\. (User|Type) '
p4 groups -v
```

In the Jenkins UI (`Open-LabJenkins.ps1`): **Manage Jenkins → Security**. Note the authorization strategy, and the inbound agent TCP port.

### 8.6 Record the findings

Copy the table in section 11 into `PROGRESS.md`. For each finding, add your own decision: accept (and why), harden now, or "in production I would…".

### 8.7 Harden one thing: retire an unlimited ticket

The `build` group's unlimited ticket means a stolen `svc-jenkins` ticket never expires. Rotating the password invalidates every ticket the user holds. Do it, and watch the next build log in again with the new password:

```powershell
./scripts/Rotate-LabSecrets.ps1 -Name p4-svc-jenkins-password
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$p4Ip "sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh svc-jenkins"
$jenkinsIp = az vm show -d -g rg-p4lab-core-lab -n vm-jenkins-01 --query publicIps -o tsv
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@$jenkinsIp sudo systemctl restart jenkins
./phases/p14-failure-injection/Start-LabBuild.ps1
```

🔮 **Predict:** what would the build say if you'd skipped the Jenkins restart?

## 9. Expected output

- 8.1: `Compliant: only <your IP> is allowed in from the internet, and never to port 8080.`, and three public IPs. On `nic-vm-p4-01`, inbound allows for 22 and 1666 from your address, 1666 from the build ASG's addresses, and Azure's defaults (VNet, load balancer); never 8080 from anywhere public.
- 8.2: about a dozen assignments: two Storage Blob Data Contributor per agent (two containers), one for the P4 VM (`p4-backups`), Key Vault Secrets User for the P4 and Jenkins VMs (the vault), Tag Contributor for the policy identities, and for you Key Vault Secrets Officer (vault), Storage Blob Data Reader (account) and Owner (subscription, inherited).
- 8.3: ten probes, `0 unexpected, 2 known finding(s)`: the agent is refused secrets (403) and `p4-backups` (403) and may write `build-metadata` (201); Jenkins reads its own secret **and** `p4-admin-password` (both 200, the second a FINDING) and can't write `artifacts` (403); the P4 VM reads `p4-dev1-password` **and** `jenkins-admin-password` (200, FINDING), writes `p4-backups` (201) and is refused `artifacts` (403).

  > ❓ The probes haven't been run against Azure yet (they need a deployed lab). An `UNEXPECTED` row means the deployment differs from the design, or the probe itself is wrong: check the role assignments in 8.2 before you trust either.

- 8.4: the allowed-locations, allowed-VM-sizes and inherit-tag assignments; no non-compliant resources (new resources take up to about 30 minutes to be evaluated). The `--validate` call fails with `RequestDisallowedByPolicy`, before anything is created.
- 8.5: `passwordauthentication no`, `permitrootlogin` not `yes`, `pubkeyauthentication yes`; `security=4`; `svc-jenkins` has `read` on `//game/...` only; `artist1` has **no** line for `src/` (exclusion); `op-backup` is `operator`; `build` and `automation` show `Timeout: unlimited`. Jenkins: matrix-based security, inbound agent port disabled.
- 8.7: the build succeeds; its console shows `p4 login` again for `svc-jenkins`.

## 10. Verification

`Test-Exposure.ps1` compliant, `Test-LeastPrivilege.ps1` with 0 unexpected, a findings table with your decisions in `PROGRESS.md`, and a successful build after 8.7.

## 11. Explanation

### The lab's findings, and why each is accepted

Every shortcut below is deliberate, and each is marked in the code with a `SECURITY` comment. A review that finds nothing isn't thorough; a review that finds these and nothing else means the lab is as designed.

| # | Finding | Risk | Why the lab accepts it | Production fix |
|---|---|---|---|---|
| 1 | VM identities have **Key Vault Secrets User on the whole vault**: the P4 VM can read Jenkins' secrets and Jenkins can read the P4 super user's password (8.3) | Compromise of one VM exposes every secret | One vault and one assignment per VM is simple to follow. Secret-scoped assignments need the secrets to exist first, and the trigger token is created by Jenkins after core is deployed | One vault per role, or role assignments scoped to individual secrets |
| 2 | Every VM has a **public IP**; SSH and P4 accept your one address | A mistake in an NSG rule exposes SSH or P4 (phase 14 f06) | The cheapest secure path for one person: [access options](../../reference/access-options.md) compares the alternatives and their costs | Bastion or a VPN, no public IPs on servers, a NAT gateway for outbound |
| 3 | **Unlimited P4 tickets** for `build` and `automation` | A stolen ticket never expires | A build must never fail because a ticket expired | Rotate the password on a schedule (8.7), or ticket timeouts longer than the longest build |
| 4 | **Purge protection off**, 7-day soft delete on the vault | A deleted vault can be purged immediately | A full teardown must free the vault's name for a rebuild | Purge protection on, longer retention |
| 5 | **Agents can overwrite and delete** artifacts and build records (Contributor) | A compromised build could tamper with earlier builds' records (phase 14 f08) | Blob soft delete keeps deleted records 7 days, and builds are reproducible (phase 11) | A publishing identity that can only create, blob versioning, or immutable storage |
| 6 | **Backups in LRS** storage, in the same region, without immutability | A regional loss, or someone with delete rights, loses every backup | Cost, and the lock plus `prevent_destroy` protect the account | GRS, immutable (WORM) storage for backups, a copy outside the subscription |
| 7 | **You are Owner** on the subscription | Your credentials can do anything, including grant more access | Creating role and policy assignments needs it | A least-privileged admin role, with Owner activated just in time (Privileged Identity Management) |
| 8 | **Jenkins' Job DSL runs without script approval** | A malicious change to the job script runs on the controller | The only job script comes from the repository, and is reviewed like code | Script security on, or job definitions only from a protected branch |
| 9 | **One local Jenkins admin**, no MFA | A leaked password is enough | The UI is reachable only through your SSH tunnel | Single sign-on with Entra ID and MFA |
| 10 | **Encryption at host off** by default | Temporary disks and caches aren't encrypted with the platform's host encryption | It needs a feature registration (phase 5, 8.9); managed disks are encrypted at rest either way | Encryption at host on, or customer-managed keys where policy requires them |
| 11 | The **Log Analytics daily cap** can stop collection | Security logs are lost for the rest of the day after a burst | Cost control for a lab | A cap far above normal volume, with an alert when it's near |

### What the probes prove that `az role assignment list` doesn't

An assignment list shows intent. The probes show effect: the role, its scope, the vault and storage firewalls, the service endpoints and the identity's token all have to agree for a request to succeed. A probe that returns 403 where the design expects 403 proves the *denial* works, which an assignment list can't show at all.

The probes never reveal a secret: the Key Vault probe sends the response body to `/dev/null` and prints only the status code (a Pester test checks that).

### Why there's no "harden everything" step

Each fix in the table has a cost: money (Bastion, GRS), complexity (secret-scoped roles, SSO), or convenience (purge protection blocks the lab's own full teardown). Security review is about knowing which risks you carry and why, then fixing the ones whose cost is worth it. 8.7 is the one that's free.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Test-LeastPrivilege.ps1`: every Key Vault probe returns 403 | The vault firewall doesn't admit the subnets, or the roles are missing | `az keyvault network-rule list --name <vault>`; 8.2 |
| Every storage probe returns 403, including the expected 201s | The storage firewall's VNet rules, or the subnets' service endpoints | `az storage account network-rule list -g rg-p4lab-persist-lab -n <account>` |
| A probe prints `PROBE 000` | No network path (DNS or firewall) from that VM | Run it again; then `curl -sI https://<vault>.vault.azure.net` on the VM |
| `az policy state list` is empty | Evaluation hasn't run yet for new resources | Wait, or `az policy state trigger-scan -g rg-p4lab-core-lab` |
| 8.7: build fails with `P4: Invalid credentials` | Jenkins still holds the old password | Restart Jenkins (8.7's third command) |

## 13. Checkpoint questions

1. Finding 1: describe the smallest change to the design that would stop the P4 VM reading Jenkins' secrets. What new problem does it create?
2. Why does a 403 from a probe tell you more than a missing line in `az role assignment list`?
3. Which finding would you fix first if this lab became a small studio's real build system, and why?
4. Why doesn't rotating `p4-svc-jenkins-password` break builds permanently, even though the ticket was "unlimited"?
5. `Test-Exposure.ps1` passes. Name two ways the lab could still be attacked from the internet.

Answers: [`answers/p15-security-review/ANSWERS.md`](../../answers/p15-security-review/ANSWERS.md).

## 14. Cleanup

The probes clean up after themselves (their deleted blobs sit in soft delete for 7 days). End the session with `./scripts/Remove-Lab.ps1 -Mode Session`, or go straight on to phase 16, which tears everything down.
