# f06 · Network access: your address changed

[← Phase 14 exercises](../README.md)

**Scenario.** You start a session from a café, or your ISP renewed your home IP overnight. SSH hangs; `p4 info` times out. Nothing in the lab changed.

**You practice (AZ-104):** NSG rules and effective security rules, Network Watcher IP flow verify, and refreshing an allowlist through Terraform.

## Break it

```powershell
./phases/p14-failure-injection/f06-network-access/inject.ps1
```

It changes the source of the workstation rules (SSH and P4 on `nsg-p4lab-p4`, SSH on `nsg-p4lab-build`) to `203.0.113.10`, a documentation-only address. To Azure, that's the same as your own address having changed.

## What you'll see

- `ssh` to either VM **hangs** and then times out. It isn't refused: NSGs drop packets silently.
- `p4 info` hangs, then fails with a connection timeout.
- `scripts/Test-LabHealth.ps1` reports `FAIL Workstation IP allowed: NSG allows 203.0.113.10, you are <your address>`.

🔮 **Predict:** a hang and a "connection refused" point to different layers. Which layer drops traffic without answering?

## Where to look

1. **Your current public address** compared with the NSG rule's source.
2. **The effective rules** on the VM's network interface: what actually applies to the packet.
3. **IP flow verify**: Azure tells you which rule allows or denies one specific packet.

## Evidence to collect

```powershell
(Invoke-RestMethod https://api.ipify.org)                       # your address now
az network nsg rule show -g rg-p4lab-persist-lab --nsg-name nsg-p4lab-p4 -n allow-ssh-from-workstation --query sourceAddressPrefix -o tsv
az network nic list-effective-nsg -g rg-p4lab-core-lab -n nic-vm-p4-01 -o table

# Network Watcher: is SSH from your address allowed to the P4 VM's private address?
az network watcher test-ip-flow -g rg-p4lab-core-lab --vm vm-p4-01 --direction Inbound --protocol TCP `
    --local <<YOU SUPPLY: the P4 VM's private IP>>:22 --remote <<YOU SUPPLY: your public IP>>:50000
```

IP flow verify needs Network Watcher in the region; Azure creates it automatically (resource group `NetworkWatcherRG`) unless your subscription opted out.

## Root cause

<details>
<summary>Open once you have a theory</summary>

The rules allow `203.0.113.10`, not your address. Your packets match no Allow rule, fall through to the lab's `deny-other-vnet-inbound` and Azure's default `DenyAllInBound`, and are dropped. IP flow verify names the denying rule.

</details>

## Repair

```powershell
./phases/p14-failure-injection/f06-network-access/repair.ps1
```

It runs `scripts/Update-AccessIp.ps1 -Force`: your current address goes into the persist stack's `local.auto.tfvars`, and Terraform applies it. The plan shows Terraform **reverting the hand-made change**. It also updates the storage and Key Vault firewalls, which a portal edit of the NSG alone would have missed.

## Verify

`scripts/Test-LabHealth.ps1` shows `PASS Workstation IP allowed`, and SSH and `p4 info` respond.

## Explain

- NSGs are stateful packet filters with no "reject": a denied packet gets no answer, so clients wait and time out.
- Effective security rules combine the subnet NSG and any NIC NSG; IP flow verify evaluates them for one packet. Both are faster than guessing.
- The allowlist exists in three places (NSGs, storage firewall, Key Vault firewall). Updating it through one variable in Terraform keeps them consistent.

## Prevent

- Start every session with `scripts/Test-LabHealth.ps1`; it compares your address with the rule.
- Run `scripts/Update-AccessIp.ps1` whenever your network changes.
- The comparison of access options (phase 4) covers alternatives that don't depend on your address (VPN, Bastion).
