# Cost model

What the lab costs, what drives each cost, and what keeps billing when you think it stopped. All prices are **list prices in USD for eastus2 from the Azure Retail Prices API, retrieved 2026-12-06** ([snapshot](pricing-snapshot.json)). Your agreement, credits, currency and region change them. Cost Management shows what you actually paid; this page is for deciding before you spend.

Recompute any time, with your own session length:

```powershell
./scripts/Get-LabCostEstimate.ps1 -SessionHours 3 -SessionsPerMonth 8
./scripts/Get-LabCostEstimate.ps1 -IncludeWindowsAgent
./scripts/Update-PricingSnapshot.ps1        # refresh the prices first (public API, no sign-in)
```

## The short version

| Situation | Cost |
|---|---|
| Core stack, per hour it exists (3 Linux VMs) | **$0.154** |
| Same, with the optional Windows agent | $0.211 |
| One 3-hour session | $0.46 |
| A month: 8 three-hour sessions + persistent storage | $3.78 |
| Persistent storage between sessions (5 GB) | $0.09 a month |
| **A month with core never torn down** | **$112** (Windows agent too: $154) |
| Log Analytics, worst case at the 0.5 GB daily cap | $1.38 a day |

The gap between $3.78 and $112 is the whole reason for the safety rule *tear down at the end of every session*.

## Line by line (core, per hour it exists)

| Item | Quantity | Unit price | Per hour | Category |
|---|---|---|---|---|
| Linux VM Standard_B2s | 3 | $0.0416 / hour | $0.1248 | Compute |
| Windows VM Standard_B2s (optional, license included) | 1 | $0.0496 / hour | $0.0496 | Compute |
| Standard static public IPv4 | 3 (4) | $0.005 / hour | $0.0150 | Networking |
| Standard SSD E4 disks (3 OS + 1 data) | 4 (5) | $2.40 / month | $0.0132 | Storage |
| Private DNS zone | 1 | $0.50 / month | $0.0007 | Networking |

Persistent, all month: Blob storage Hot LRS at $0.0184 per GB-month, so 5 GB of backups and artifacts is $0.09. The Terraform state is a few kilobytes.

### Left out on purpose

- **Disk "Mount" and transaction meters.** The meaning of the "Mount" meter isn't documented on the price list ([verified facts](verified-facts.md)); transactions are fractions of a cent at lab volume.
- **Key Vault operations**: $0.03 per 10,000; a session uses a few hundred.
- **Internet egress**: the first 100 GB a month are priced at $0 in the price list, and the lab moves megabytes.
- **Log Analytics**: shown separately as a worst case. The daily cap stops ingestion at 0.5 GB, and the lab normally sends far less. The price list shows a $0 first tier of 5 GB, but its scope isn't documented, so the estimate doesn't count on it.
- **Budgets, policy, NSGs, ASGs, VNets, private subnets, managed identities, role assignments**: free.

### How partial months are charged

Managed disks are prorated hourly, so the estimate spreads their monthly price over 730 hours. How a DNS zone that exists for part of a month is charged isn't stated on the price list: the worst case is the full $0.50 for any month you deploy.

## What still costs money when "stopped"

| You did this | Still billing | Not billing |
|---|---|---|
| Shut down from inside the VM (`sudo shutdown`) | **Compute too**: the VM is *Stopped*, not *deallocated*, and Azure keeps its hardware reserved | — |
| `az vm deallocate`, or Stop in the portal | Disks, static public IPs, DNS zone, Log Analytics retention | Compute |
| The 22:00 UTC auto-shutdown | Whether it deallocates isn't documented: check the power state after it runs (phase 5) | — |
| `Remove-Lab.ps1 -Mode Session` | Persistent storage (cents a month) and the state account | Everything in core |
| `Remove-Lab.ps1 -Mode Full` | Nothing (soft-deleted vaults are purged; deleted workspaces aren't billed) | Everything |

A **Standard static public IP bills whether or not anything is attached**. That's why the public IPs are in the core stack and deleted every session, not kept for convenience.

## Cost drivers by category

| Category | Resources | Driver | How the lab keeps it small |
|---|---|---|---|
| Compute | 3 (or 4) VMs | Hours the VM is allocated | B-series burstable sizes; teardown every session; auto-shutdown as a backstop |
| Storage | OS and data disks; blob storage | Provisioned GiB per month (disks); GB stored (blobs) | Smallest Standard SSD (32 GiB); lifecycle rules expire artifacts at 14 days, metadata at 90, backups at 30 (cool after 7) |
| Networking | Public IPs, DNS zone, egress | Hours (IPs); zones per month; GB out | One IP per VM, deleted each session; no NAT gateway, Bastion or VPN gateway |
| Monitoring | Log Analytics | GB ingested | 0.5 GB daily cap; six syslog facilities (Info and above) and five counters |
| Backup | P4 checkpoints in blob storage | GB stored | P4's own checkpoint and journal instead of Azure Backup ($10 per protected VM per month in the snapshot) |

## Guards

- **Budgets** on both resource groups: $2 a month for persist, $20 for core, emailing at 80% of actual and 100% of forecast spend. Budgets are evaluated about once a day and **never stop anything** ([verified facts](verified-facts.md#azure-behavior)).
- **Allowed VM sizes** policy on core: a typo can't deploy a large size.
- **Auto-shutdown** at 22:00 UTC on every VM.
- **`scripts/Test-NoBillableResources.ps1`** after every teardown: a Resource Graph search for anything left.

## Final cost checklist

Run at the end of every session, and once more after a full teardown.

- [ ] `./scripts/Remove-Lab.ps1 -Mode Session` finished without errors (it backs up P4 first).
- [ ] `./scripts/Test-NoBillableResources.ps1 -AllowPersistent` prints "Clean".
- [ ] `az vm list -o table` shows no lab VMs.
- [ ] `az network public-ip list -o table` shows no `pip-vm-*` addresses.
- [ ] `az disk list -o table` shows no `osdisk-*` or `datadisk-*` disks.
- [ ] Cost Management → Cost analysis, grouped by resource group, shows charges only for `rg-p4lab-persist-lab` and `rg-p4lab-tfstate` after today. Cost data lags 8–24 hours (EA, MCA) or up to 72 hours (pay-as-you-go): check again three days later.
- [ ] After a **full** teardown: `./scripts/Test-NoBillableResources.ps1` (without `-AllowPersistent`) prints "Clean", and `az keyvault list-deleted` shows no `kv-p4lab-*`.
