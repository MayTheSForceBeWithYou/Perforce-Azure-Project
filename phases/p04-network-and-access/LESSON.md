# Phase 4 · Network, NSGs, ASGs and secure access

[Course map](../../README.md#course-map) · Previous: [Phase 3](../p03-storage-and-secrets/LESSON.md) · Next: [Phase 5, the P4 server VM →](../p05-p4-server-vm/LESSON.md)

**You already know** subnets and firewalls in general. **After this phase** you can explain every NSG rule in the lab, why the subnets have no default internet access, and how you'll reach the VMs, and you can prove that nothing else can.

## 1. Goal

Understand the network that phase 2 already deployed (it lives in the persist stack, and it's free), and the access model the next phases depend on: your workstation's /32, and nothing else from the internet.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Virtual networking | Create and configure virtual networks, including peering | `vnet-p4lab-lab`, two /24 subnets (peering is an optional exercise later) |
| Virtual networking | Configure public IP addresses | Why each VM gets a Standard static public IP (phase 5 creates them) |
| Virtual networking | Create and configure network security groups (NSGs) and application security groups (ASGs) | Two NSGs, three ASGs |
| Virtual networking | Evaluate effective security rules in NSGs | Rule order, priorities, the default rules, the lab's explicit deny |
| Virtual networking | Implement Azure Bastion / secure access | [Access options](../../reference/access-options.md) compared |
| Virtual networking | Configure service endpoints for Azure PaaS | `Microsoft.Storage` and `Microsoft.KeyVault` on both subnets |

**Exam traps to remember**

- NSG rules are evaluated by **priority, lowest number first**; the first match wins. The default rules (65000 and up) **allow** all traffic inside the VNet and from the Azure load balancer, and deny all other inbound traffic.
- An NSG can sit on a **subnet** and/or a **NIC**. For inbound traffic the subnet NSG is evaluated first, then the NIC's; both must allow it.
- ASGs group NICs by role; an NSG rule can use them as source or destination, but only for NICs in the same VNet.
- From 2026, **new subnets default to private**: no implicit outbound internet access. Something explicit must provide it (a public IP, NAT gateway, load balancer, or firewall).

## 3. Perforce concepts introduced

- **P4PORT** is `transport:host:port`. The lab uses `ssl:<P4 VM's DNS name>:1666`: TLS only. A client without `ssl:` can't connect at all.
- Builds reach P4 by its **private** name (`vm-p4-01.p4lab.internal`); you reach it by its public name. Same server, two network paths, two NSG rules.

## 4. Prerequisites

Phase 2 deployed (the network is part of the persist stack).

## 5. Estimated time

45–60 minutes.

## 6. Estimated Azure cost for this phase

**$0.** VNets, subnets, NSGs, ASGs and service endpoints are free.

## 7. Files

- [`terraform/persist/network.tf`](../../terraform/persist/network.tf): the VNet, subnets, ASGs, NSGs and their rules
- [`terraform/core/dns.tf`](../../terraform/core/dns.tf): the private DNS zone (deployed with core in phase 5)
- [`scripts/Update-AccessIp.ps1`](../../scripts/Update-AccessIp.ps1): when your address changes
- [`scripts/Test-Exposure.ps1`](../../scripts/Test-Exposure.ps1): checks what's exposed against the lab's policy
- [`reference/access-options.md`](../../reference/access-options.md)

## 8. Commands

### 8.1 The VNet and its subnets

```powershell
$rg = 'rg-p4lab-persist-lab'
az network vnet show -g $rg -n vnet-p4lab-lab --query "{space:addressSpace.addressPrefixes, subnets:subnets[].name}"
az network vnet subnet show -g $rg --vnet-name vnet-p4lab-lab -n snet-p4 --query "{prefix:addressPrefixes, defaultOutbound:defaultOutboundAccess, endpoints:serviceEndpoints[].service, nsg:networkSecurityGroup.id}"
```

### 8.2 The NSG rules

🔮 **Predict** before you list them: from which sources may anything reach Jenkins on port 8080?

```powershell
az network nsg rule list -g $rg --nsg-name nsg-p4lab-build --query "sort_by([], &priority)[].{prio:priority, name:name, port:destinationPortRange, src:sourceAddressPrefix, srcAsg:sourceApplicationSecurityGroups[0].id, dstAsg:destinationApplicationSecurityGroups[0].id, access:access}" -o table
az network nsg rule list -g $rg --nsg-name nsg-p4lab-p4 --include-default --query "sort_by([], &priority)[].{prio:priority, name:name, port:destinationPortRange, src:sourceAddressPrefix, access:access}" -o table
```

### 8.3 The exposure check

```powershell
./scripts/Test-Exposure.ps1
```

### 8.4 Break it: an address that isn't yours

⚠️ **SECURITY:** this briefly widens nothing: it replaces your address with a documentation-only one (203.0.113.10), then Terraform puts yours back.

```powershell
az network nsg rule update -g $rg --nsg-name nsg-p4lab-p4 -n allow-ssh-from-workstation --source-address-prefixes 203.0.113.10 -o none
./scripts/Test-Exposure.ps1          # 🔮 predict: pass or fail?
./scripts/Update-AccessIp.ps1 -Force # read the plan: what does Terraform change back?
```

### 8.5 Break it for real: open a port to the world, and catch it

⚠️ **SECURITY:** this opens SSH to the whole internet on the P4 subnet for about a minute. There's no VM yet (phase 5 creates them), so nothing actually listens. Never do this with VMs running.

```powershell
az network nsg rule create -g $rg --nsg-name nsg-p4lab-p4 -n bad-open-ssh --priority 150 --access Allow --protocol Tcp --direction Inbound --source-address-prefixes '*' --destination-port-ranges 22 -o none
./scripts/Test-Exposure.ps1          # 🔮 predict the exit code
az network nsg rule delete -g $rg --nsg-name nsg-p4lab-p4 -n bad-open-ssh
./scripts/Test-Exposure.ps1
```

## 9. Expected output

- 8.1: `10.40.0.0/16`, subnets `snet-p4` and `snet-build`; `defaultOutbound: false`; endpoints `Microsoft.Storage` and `Microsoft.KeyVault`.
- 8.2: on `nsg-p4lab-build`, 8080 is allowed only from the `asg-p4lab-p4` and `asg-p4lab-agents` ASGs, never from an address; SSH to Jenkins only from your /32; `deny-other-vnet-inbound` at 4000; with `--include-default`, the built-in rules at 65000+.
- 8.3: `Compliant: only <your IP> is allowed in from the internet, and never to port 8080.`
- 8.4: Test-Exposure fails with `public address 203.0.113.10 isn't your workstation`; the plan changes only `source_address_prefix` on that rule.
- 8.5: Test-Exposure prints `open to the whole internet (source '*')` and exits 1; after the delete it's compliant again.

## 10. Verification

`./scripts/Test-Exposure.ps1` is compliant, and you can say for each rule in 8.2 which traffic it's for. Record in [`PROGRESS.md`](../../PROGRESS.md).

## 11. Explanation

### The rules, by intent

| NSG | Priority | Rule | Allows |
|---|---|---|---|
| `nsg-p4lab-p4` | 100 | `allow-ssh-from-workstation` | You → P4 VM, SSH |
| `nsg-p4lab-p4` | 110 | `allow-p4-from-workstation` | You → P4, 1666 (TLS) |
| `nsg-p4lab-p4` | 200 | `allow-p4-from-build` | Jenkins and agents (ASGs) → P4, 1666 |
| `nsg-p4lab-build` | 100 | `allow-ssh-from-workstation` | You → Jenkins, SSH (and your tunnel to 8080) |
| `nsg-p4lab-build` | 200 | `allow-trigger-from-p4` | P4 (ASG) → Jenkins 8080: the change-commit trigger |
| `nsg-p4lab-build` | 210 | `allow-agents-to-jenkins` | Agents (ASG) → Jenkins 8080 |
| `nsg-p4lab-build` | 220 | `allow-ssh-jenkins-to-agents` | Jenkins (ASG) → agents, SSH: how agents start |
| both | 4000 | `deny-other-vnet-inbound` | Nothing: overrides the default "allow all inside the VNet" (65000) |

Without the deny at 4000, any VM could reach any port on any other, because the default rule allows all traffic within the VNet. With it, only the role-to-role flows above exist. That's least privilege for the network.

### Why ASGs

The rules say "agents may reach Jenkins", not "10.40.2.5 may reach 10.40.2.4". Each VM's NIC joins its role's ASG (phase 5). Rebuild a VM with a new address and the rules still hold.

### Why private subnets and a public IP per VM

The subnets have **no default outbound access**, so a VM gets to the internet (package repositories, Perforce's and Jenkins' downloads) only through something explicit. Here each VM's Standard public IP is that path, and the same IP carries your inbound SSH and P4. A NAT gateway would cost a fixed hourly charge plus data processing, more than three public IPs for a one-person lab.

### Service endpoints

The storage and Key Vault firewalls allow the two subnets (phase 3). That only works because each subnet has the `Microsoft.Storage` and `Microsoft.KeyVault` service endpoints: traffic from the subnet then reaches those services over Azure's backbone, carrying the subnet's identity.

### Your address will change

`Update-AccessIp.ps1` writes your current public IP into the persist stack's `local.auto.tfvars` and applies it. The NSG rules, the storage firewall and the Key Vault firewall all live in persist and follow from that one variable. Phase 14's [network exercise](../p14-failure-injection/f06-network-access/README.md) practices the symptoms.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Test-Exposure: `isn't your workstation` | Your public IP changed | `./scripts/Update-AccessIp.ps1` |
| `Update-AccessIp.ps1` says "Already allowing …" but a rule is wrong | It compares with `local.auto.tfvars`, not Azure | `-Force` re-applies anyway |
| `az network nsg rule update` "not found" | Typo in NSG or rule name | `az network nsg rule list -g $rg --nsg-name <nsg> -o table` |

## 13. Checkpoint questions

1. An NSG has an Allow rule at 300 and a Deny rule at 200 for the same traffic. What happens?
2. Why is `deny-other-vnet-inbound` needed, when the internet is already denied by default?
3. Why can't you simply allow 8080 from your workstation, as you do for SSH?
4. A VM in `snet-build` without a public IP tries `apt-get update`. What happens, and why?
5. What's the difference between an ASG and a service tag such as `VirtualNetwork`?

Answers: [`answers/p04-network-and-access/ANSWERS.md`](../../answers/p04-network-and-access/ANSWERS.md).

## 14. Cleanup

Make sure the test rule is gone (`az network nsg rule list -g $rg --nsg-name nsg-p4lab-p4 -o table` has no `bad-open-ssh`) and that Test-Exposure is compliant. The network stays: it's part of the persistent stack.
