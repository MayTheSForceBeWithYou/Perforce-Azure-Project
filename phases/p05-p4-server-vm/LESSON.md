# Phase 5 · The VMs, managed disks, managed identities and Key Vault access

[Course map](../../README.md#course-map) · Previous: [Phase 4](../p04-network-and-access/LESSON.md) · Next: [Phase 6, installing P4 →](../p06-p4-install/LESSON.md)

**You already know** Linux VMs and SSH. **After this phase** the core stack is running: three VMs, their disks, identities that can read the lab's Key Vault, private DNS and monitoring. Nothing is installed on the VMs yet beyond what cloud-init does.

## 1. Goal

Deploy the core stack, without configuring the software, and examine what makes a VM in this lab: size, image, disks, network interface, public IP, managed identity, auto-shutdown. Then use Key Vault: how a VM reads the secrets phase 2's deploy created, and a rotation.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Compute | Create a virtual machine | Three Ubuntu 24.04 VMs, trusted launch, from Terraform |
| Compute | Manage virtual machine sizes | Standard_B2s; a resize the policy refuses |
| Compute | Manage virtual machine disks | OS disks and the P4 data disk (LUN 0, mounted at `/p4`) |
| Compute | Configure encryption at host (optional) | Section 8.8 |
| Identities and governance | Managed identities; assign roles at different scopes | System-assigned identities with data roles on one container or the vault |
| Storage / security | Key Vault secrets and RBAC | `New-LabSecrets.ps1`, `Rotate-LabSecrets.ps1`, versions |
| Virtual networking | Configure Azure DNS (private zones) | `p4lab.internal`, VM auto-registration |
| Virtual networking | Evaluate effective security rules | Effective NSG on a real NIC |
| Monitor and maintain | VM auto-shutdown | Does it deallocate? You find out |

**Exam traps to remember**

- **Stopped is not deallocated**: a VM stopped from inside the OS still bills compute ([verified facts](../../reference/verified-facts.md#azure-behavior)). `az vm deallocate` releases the hardware.
- A **system-assigned** identity lives and dies with its VM; a **user-assigned** one is a separate resource you can attach to several VMs.
- **Resizing** a running VM to a size not available on its current hardware cluster needs a deallocation first.
- Key Vault in **RBAC** mode uses roles (Secrets Officer, Secrets User); **access policies** are the older model. A vault uses one or the other.

## 3. Perforce concepts introduced

- The **P4 root** (`/p4/root`) holds the database (`db.*` files) and the depot files. The lab puts it, the journal, checkpoints and logs on a dedicated **data disk** so the OS disk can be replaced without touching them. Phase 6 installs P4 onto it.

## 4. Prerequisites

Phases 1–4. Your SSH key loaded in the agent (`ssh-add -l`).

## 5. Estimated time

60–90 minutes (deployment takes 10–15 of them).

## 6. Estimated Azure cost for this phase

**$0.154 per hour** from the moment core is deployed until you tear it down ([cost model](../../reference/cost-model.md)). A 90-minute session is about $0.25. End with section 14.

## 7. Files

- [`terraform/core/vms.tf`](../../terraform/core/vms.tf) and the module [`terraform/modules/linux-vm/main.tf`](../../terraform/modules/linux-vm/main.tf)
- [`terraform/core/rbac.tf`](../../terraform/core/rbac.tf) (the VM identities' roles on the persist stack's [vault](../../terraform/persist/keyvault.tf) and containers), [`dns.tf`](../../terraform/core/dns.tf), [`monitoring.tf`](../../terraform/core/monitoring.tf), [`governance.tf`](../../terraform/core/governance.tf)
- [`cloud-init/p4.yaml`](../../cloud-init/p4.yaml), [`jenkins.yaml`](../../cloud-init/jenkins.yaml), [`agent-linux.yaml`](../../cloud-init/agent-linux.yaml): first-boot packages and the data disk
- `terraform/core/local.auto.tfvars`: **created** with your email, IP and SSH **public** key
- [`scripts/New-LabSecrets.ps1`](../../scripts/New-LabSecrets.ps1), [`scripts/Rotate-LabSecrets.ps1`](../../scripts/Rotate-LabSecrets.ps1)

## 8. Commands

### 8.1 Deploy core, without configuring software

🔮 **Predict:** which resource will take longest to create?

```powershell
./scripts/Deploy-Lab.ps1 -SkipConfigure
```

It re-checks persist (no changes), then plans and applies core, re-plans (must be "No changes"), and runs `New-LabSecrets.ps1` (every secret already exists, so it creates nothing). ⚠️ **SECURITY:** this creates three public IPs (NSG-protected), role assignments for the VM identities (one container or the vault each) and for you (Storage Blob Data Reader). Verify: `./scripts/Test-Exposure.ps1` and `az role assignment list --all --query "[?contains(scope,'p4lab')].{role:roleDefinitionName, scope:scope}" -o table`.

### 8.2 Look at a VM

```powershell
$core = 'rg-p4lab-core-lab'
az vm list -g $core -d --query "[].{name:name, size:hardwareProfile.vmSize, power:powerState, public:publicIps, private:privateIps, fqdn:fqdns}" -o table
az vm show -g $core -n vm-p4-01 --query "{image:storageProfile.imageReference, security:securityProfile.securityType, identity:identity.type, dataDisks:storageProfile.dataDisks[].{lun:lun, name:name, gb:diskSizeGb}}"
az disk list -g $core --query "[].{name:name, sku:sku.name, gb:diskSizeGb, state:diskState}" -o table
```

### 8.3 Inside the P4 VM: the data disk

```powershell
ssh -i ~/.ssh/p4lab_ed25519 p4labadmin@<P4 VM public IP>
```

On the VM:

```text
cloud-init status --long
ls -l /dev/disk/azure/scsi1/ /dev/disk/azure/data/by-lun/ 2>/dev/null
findmnt /p4
getent hosts vm-jenkins-01.p4lab.internal
```

🔮 **Predict** what `findmnt /p4` shows. Then record in [`PROGRESS.md`](../../PROGRESS.md) which of the two `/dev/disk/azure/...` paths exists on your image: [verified facts](../../reference/verified-facts.md#azure-behavior) marks it ❓, and you're the one who confirms it.

### 8.4 The VM's identity, from inside

Still on the VM (this prints only the token's lifetime, never the token):

```text
curl -s -H Metadata:true "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net" | jq '.expires_in, .resource'
exit
```

From your workstation, what that identity may do:

```powershell
$p4id = az vm show -g $core -n vm-p4-01 --query identity.principalId -o tsv
az role assignment list --assignee $p4id --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```

### 8.5 Key Vault: the secrets, and a rotation

```powershell
$kv = az keyvault list -g rg-p4lab-persist-lab --query "[0].name" -o tsv
az keyvault secret list --vault-name $kv --query "[].name" -o tsv
./scripts/Rotate-LabSecrets.ps1 -Name p4-dev1-password
az keyvault secret list-versions --vault-name $kv -n p4-dev1-password --query "[].{created:attributes.created, enabled:attributes.enabled}" -o table
```

🔮 **Predict:** after the rotation, how many versions does `p4-dev1-password` have, and which does a VM get when it asks for the secret?

Note that nothing here prints a secret's **value**. You could (`az keyvault secret show` as Secrets Officer), but the lab never needs you to, and a value printed in a terminal lands in scrollback and logs.

### 8.6 Effective security rules

```powershell
az network nic list-effective-nsg -g $core -n nic-vm-p4-01 --query "value[0].effectiveSecurityRules[?direction=='Inbound'].{name:name, prio:priority, access:access, ports:destinationPortRange, src:sourceAddressPrefix}" -o table
```

### 8.7 Break it: a size the policy forbids

```powershell
az vm resize -g $core -n vm-agent-lx-01 --size Standard_D2s_v5      # 🔮 predict
```

### 8.8 Optional: auto-shutdown, and does it deallocate?

The VMs shut down at 22:00 UTC. To see what that does without waiting, move the agent's schedule to a few minutes from now (UTC, `HHMM`), wait, and look:

```powershell
az vm auto-shutdown -g $core -n vm-agent-lx-01 --time ((Get-Date).ToUniversalTime().AddMinutes(5).ToString('HHmm'))
# … after 6–7 minutes:
az vm get-instance-view -g $core -n vm-agent-lx-01 --query "instanceView.statuses[?starts_with(code,'PowerState')].displayStatus" -o tsv
```

Record the answer (`VM deallocated` or `VM stopped`) in `PROGRESS.md`: the docs don't say ([verified facts](../../reference/verified-facts.md#azure-behavior)). Then put things back: `az vm start -g $core -n vm-agent-lx-01`, and `./scripts/Deploy-Lab.ps1 -Stack core -SkipConfigure` restores the 22:00 schedule (Terraform sees the drift).

### 8.9 Optional: encryption at host

Standard_B2s supports it, but the subscription feature must be registered first (once; it can take a while):

```powershell
az feature register --namespace Microsoft.Compute --name EncryptionAtHost
az feature show --namespace Microsoft.Compute --name EncryptionAtHost --query properties.state -o tsv   # wait for Registered
az provider register --namespace Microsoft.Compute
```

Then set `encryption_at_host = true` in `terraform/core/lab.tfvars` and run `./scripts/Deploy-Lab.ps1 -Stack core -SkipConfigure`. 🔮 **Predict** from the plan: are the VMs updated in place, or replaced?

## 9. Expected output

- 8.1: the core plan creates the resource group, workspace, DNS zone, three VMs with their NICs, public IPs, disks, extensions and schedules, role assignments, the vault's diagnostic setting and alerts; the second plan says `No changes.`; `New-LabSecrets.ps1` lists each secret as `kept (already exists)`.
- 8.2: three `Standard_B2s` VMs `VM running`; `TrustedLaunch`; `SystemAssigned`; a data disk at LUN 0 of 32 GiB on `vm-p4-01`; five disks in all (`StandardSSD_LRS`).
- 8.3: `status: done`; `findmnt /p4` shows an ext4 filesystem labelled `p4data`; `getent hosts` answers with Jenkins' 10.40.2.x address.
- 8.4: an `expires_in` of several thousand seconds and `https://vault.azure.net`; the P4 identity has **Storage Blob Data Contributor** on `…/containers/p4-backups` and **Key Vault Secrets User** on the vault, nothing else.
- 8.5: eight secret names (seven from the catalog plus `jenkins-agent-ssh-pubkey`; nine once phase 9 has added `jenkins-p4-trigger-token`); after rotation, two versions of `p4-dev1-password`. A VM asking without a version gets the **latest**.
- 8.6: your workstation rules, the role rules, the deny at 4000, and the defaults.
- 8.7: `RequestDisallowedByPolicy`, with the lab's message listing the allowed sizes.

## 10. Verification

```powershell
./scripts/Test-LabHealth.ps1
```

Expect PASS for the persist checks, the three VMs, the Key Vault secrets, SSH ports and cloud-init; P4 port 1666 and the P4 service are WARNs until phase 6 ("not installed yet"), and so is Jenkins ("not configured yet"). Record phase 5 in `PROGRESS.md`, with your findings from 8.3 and 8.8.

## 11. Explanation

### What makes up one VM

For each role, the [`linux-vm` module](../../terraform/modules/linux-vm/main.tf) creates a Standard static **public IP**, a **NIC** in the role's subnet and ASG, the **VM** (Ubuntu 24.04 Gen2, trusted launch with secure boot and vTPM, SSH key only, password login disabled, system-assigned identity, boot diagnostics), its **OS disk**, any **data disks**, the **Azure Monitor Agent** extension with a data collection rule, and a 22:00 UTC **shutdown schedule**. cloud-init (passed as `custom_data`) installs packages and, on the P4 VM, partitions, formats and mounts the data disk at `/p4` by its LUN. cloud-init contains no secrets: anyone who can read the VM's model can read it.

### Identities instead of keys

Each VM asks the instance metadata service (169.254.169.254, reachable only from inside the VM) for a token for **its own** identity. What the token allows is decided by role assignments, and the lab gives each identity exactly one data role, on one container or the vault. Nothing to rotate, nothing to leak.

### Secrets, end to end

`New-LabSecrets.ps1` created every password and the agent SSH key on your workstation and sent them straight to Key Vault (phase 3 has the details). It only creates what's **missing**, so a redeploy never changes a password a server is using. `Rotate-LabSecrets.ps1` writes a new **version**; servers keep using what they read until you apply the new one (phase 6 shows how for P4). The vault is in persist, so the same secrets carry over to every session; that's what lets phase 6 restore yesterday's P4 server and log in to it.

### Why `-SkipConfigure`

`Deploy-Lab.ps1` normally also installs P4 and Jenkins (`Invoke-Configure.ps1`). This course does that one step at a time, in phases 6 and 9, so you see each part.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `SkuNotAvailable` or quota errors during apply | Size or quota in your region | `./scripts/Test-Preflight.ps1`; change region or request quota |
| SSH hangs | Your IP changed, or the VM is stopped | `./scripts/Update-AccessIp.ps1`; `az vm start` |
| SSH asks for a passphrase every time | Key not in the agent | `ssh-add ~/.ssh/p4lab_ed25519` |
| `cloud-init status` says `running` | First boot still installing packages | Wait; `cloud-init status --wait` |
| `/p4` not mounted | The data disk path differs on your image (❓ above) | `ls -l /dev/disk/azure/`, then fix `cloud-init/p4.yaml` and redeploy core; record it |

## 13. Checkpoint questions

1. Your session ends. Which of these keep billing if you only `az vm deallocate` all VMs: compute, OS disks, the data disk, public IPs, the Key Vault?
2. Why is the P4 data on a separate managed disk, when the whole VM is deleted every session anyway?
3. The P4 VM's identity has Key Vault Secrets User. Can it read the Jenkins admin password? Should it be able to?
4. You rotate `p4-svc-jenkins-password`. What still uses the old password, and until when?
5. What would you change so that the agent VM could be replaced without losing its role assignments?

Answers: [`answers/p05-p4-server-vm/ANSWERS.md`](../../answers/p05-p4-server-vm/ANSWERS.md).

## 14. Cleanup

End the session; core is billed by the hour:

```powershell
./scripts/Remove-Lab.ps1 -Mode Session
```

It would back up P4 first, but P4 isn't installed yet, so it says there's nothing to back up. Then it destroys core and checks that only the persist and state groups remain. Next session: `./scripts/Deploy-Lab.ps1 -SkipConfigure` brings this phase back in 10–15 minutes.
