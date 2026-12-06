# Phase 0 · Orientation: the architecture, the budget and the safety rules

[Course map](../../README.md#course-map) · Next: [Phase 1, tooling and Terraform state →](../p01-tooling-and-state/LESSON.md)

**You already know** Git, CI/CD, scripting, and Windows and Linux administration. **After this phase** you can describe what the lab builds and why, say what each part costs and when it's deleted, and you have committed to the habits that keep the bill near zero. Nothing is deployed in this phase.

## 1. Goal

Understand the system before building it: what runs where, which Azure resources exist and for how long, what costs money, and the rules that stop a learning lab from becoming a monthly bill.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Manage Azure identities and governance | Manage costs by using alerts, budgets, and Azure Advisor recommendations | Reading the cost model; deciding where budgets go (they're deployed in phase 2) |
| Manage Azure identities and governance | Manage resource groups | Why the lab uses three resource groups with different lifetimes |

**Exam traps to remember**

- A **budget never stops resources**. It sends notifications (and can trigger an action group). Azure has no built-in "spending limit" for pay-as-you-go subscriptions.
- **Stopped is not deallocated.** A VM shut down from inside its OS keeps its hardware reservation and keeps billing for compute.
- A **resource group is a lifecycle boundary**: deleting the group deletes everything in it. The lab uses that on purpose.

## 3. Perforce concepts introduced

- **P4 Server** (formerly Helix Core): a central version-control server. Clients talk to it over TCP (here, TLS on port 1666). Unlike Git, the server holds the history; workspaces hold only the files you've synced.
- **The free tier**: up to 5 users and 20 workspaces. Over either limit, the whole server is restricted to 1,000 files ([verified facts](../../reference/verified-facts.md#p4-server-formerly-helix-core)). The lab budgets for this: 4 standard users, and workspaces deleted when not needed.
- **Why Perforce for games**: large binary assets, exclusive locking of files that can't be merged (art, audio, levels), and streams that model mainline, development and release branches.

## 4. Prerequisites

- A Windows workstation, and an Azure subscription where you hold **Owner**. Use a personal subscription you're allowed to experiment in, not your employer's.
- This repository cloned: `git clone <<YOU SUPPLY: your fork or copy of this repository>>`.
- PowerShell 7 to run the cost script (phase 1 installs and checks everything else).

## 5. Estimated time

45–60 minutes of reading and thinking.

## 6. Estimated Azure cost for this phase

**$0.** Nothing is created.

## 7. Files you'll read

- [`reference/architecture.md`](../../reference/architecture.md): diagram and resource inventory
- [`reference/cost-model.md`](../../reference/cost-model.md): what costs what, and the final cost checklist
- [`reference/access-options.md`](../../reference/access-options.md): how you'll reach the lab, and why
- [`reference/verified-facts.md`](../../reference/verified-facts.md): every version, limit and price, with its source
- [`scripts/Get-LabCostEstimate.ps1`](../../scripts/Get-LabCostEstimate.ps1) and [`reference/pricing-snapshot.json`](../../reference/pricing-snapshot.json)
- [`SPEC.md`](../../SPEC.md): how the course was designed (optional)

## 8. Commands

### 8.1 Read the architecture

Open [`reference/architecture.md`](../../reference/architecture.md). In VS Code, the Markdown preview draws the Mermaid diagram (install a Mermaid preview extension if it shows as text).

🔮 **Predict:** of the resources in the inventory, which will still exist after your first lab session ends? Write your list down, then compare it with the **Lifecycle** column.

### 8.2 Price a session

```powershell
./scripts/Get-LabCostEstimate.ps1
```

🔮 **Predict** before you press Enter: will the three VMs or everything else cost more per hour?

### 8.3 Price your own habits

```powershell
./scripts/Get-LabCostEstimate.ps1 -SessionHours 4 -SessionsPerMonth 12
./scripts/Get-LabCostEstimate.ps1 -IncludeWindowsAgent
```

### 8.4 (Optional) Refresh the prices

The snapshot is from 2026-12-06. Prices change; the API is public and needs no sign-in:

```powershell
./scripts/Update-PricingSnapshot.ps1
git diff --stat reference/pricing-snapshot.json
```

If a query returns nothing, the script writes nothing and tells you which one, rather than saving a broken snapshot.

## 9. Expected output

`Get-LabCostEstimate.ps1` prints a table of line items and a summary like this (with the 2026-12-06 prices):

```text
Core, per hour it exists                            : 0.154 USD
One session (3 h)                                   : 0.46 USD
Persist storage, per month                          : 0.09 USD
Month: 8 sessions + persist                         : 3.78 USD
Month if you never tear core down                   : 112.29 USD
```

✅ **Explain:** the VMs are about 80% of the hourly cost. The other 20% (public IPs, disks, the DNS zone) is the part that keeps billing after a VM is deallocated. That's why a session ends with a **teardown**, not a stop.

## 10. Verification

You're done with this phase when you can, without looking:

- Name the three resource groups and say when each is deleted.
- Say which resources bill while the VMs are deallocated, and why the lab deletes them instead.
- Explain why the P4 server isn't open to the internet, and how you'll reach it.

Record it in your [`PROGRESS.md`](../../PROGRESS.md): phase 0, today's date, and your predicted vs actual hourly cost.

## 11. Explanation

### Two goals, one system

A small studio's pipeline: artists and programmers submit to **P4 Server**, a submit triggers **Jenkins**, an **agent** syncs that exact changelist, builds and tests the game, and publishes the package and a provenance record to **Blob storage**. Every Azure piece is there because the pipeline needs it, and each one is an AZ-104 topic: networking and NSGs to reach it safely, managed identities and Key Vault for secrets, storage with firewalls and lifecycle rules, monitoring, backup, policy and budgets.

### Three lifetimes

| Resource group | Holds | Deleted |
|---|---|---|
| `rg-p4lab-tfstate` | Terraform's state | Only by a full teardown |
| `rg-p4lab-persist-lab` | P4 backups, artifacts, the network skeleton, the Key Vault, governance | Only by a full teardown |
| `rg-p4lab-core-lab` | VMs, disks, IPs, monitoring | At the end of **every** session |

The network lives in persist because it's free and because the storage firewall must always point at subnets that exist. The Key Vault lives there because it has no standing charge and the P4 backups need it: a restored server expects the same passwords. Everything billed by the hour lives in core.

### The safety rules

1. **Tear down at the end of every session** (`scripts/Remove-Lab.ps1 -Mode Session`, which backs up P4 first).
2. **Budgets are a smoke alarm, not a sprinkler**: they arrive hours late and stop nothing.
3. **No secret in Git, tfvars, scripts or shell history**: generated locally, sent straight to Key Vault.
4. **Use a subscription you're allowed to break.**
5. **Read every ⚠️ SECURITY note**: each one comes with a command that verifies the result.

### How you'll reach the lab

Your workstation's public address, and only that /32, is allowed to SSH to the VMs and to reach P4 on 1666. Jenkins' web UI is never exposed at all: you tunnel to it over SSH. [Access options](../../reference/access-options.md) compares this with VPN, Bastion and just-in-time access.

### "Verified facts"

Every version, limit and price in this course is in [`reference/verified-facts.md`](../../reference/verified-facts.md) with its source and the date it was checked, marked ✅ (confirmed), ⚠️ (confirmed, with a design consequence) or ❓ (not confirmed yet, and where you'll confirm it). When the lab behaves differently from a lesson, that page is the first place to look.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Get-LabCostEstimate.ps1` throws "no Linux price for …" | You changed `vm_size` to a size the snapshot doesn't have | Add a query for it to `scripts/Update-PricingSnapshot.ps1` and run it |
| `Update-PricingSnapshot.ps1` fails with HTTP 429 | The price API rate-limits bursts | It retries on its own; if it still fails, wait a minute and run it again |
| The diagram shows as text | No Mermaid renderer | View the file on GitHub, or install a Mermaid preview extension |

## 13. Checkpoint questions

1. Your VMs are deallocated. Name three things that still cost money.
2. Why is the virtual network in the *persistent* resource group when it isn't billed?
3. A budget reaches 100% at 14:00. When do you find out, and what happens to the VMs?
4. Why does the free tier's workspace limit matter more to a build system than to a single user?
5. Which access option would you choose if your ISP changed your address every hour, and what would it cost?

Answers: [`answers/p00-orientation/ANSWERS.md`](../../answers/p00-orientation/ANSWERS.md).

## 14. Cleanup

Nothing to clean up: nothing was created. If you refreshed the pricing snapshot, commit it or `git restore reference/pricing-snapshot.json`.
