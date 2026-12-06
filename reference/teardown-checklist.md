# Teardown checklist

Two lists: the **session** teardown at the end of every lab session, and the **full** teardown at the end of the course. [Phase 16](../phases/p16-teardown/LESSON.md) explains every step; the [cost model](cost-model.md#final-cost-checklist) explains what each one saves.

## Session teardown (every session)

Keeps persist (P4 backups, artifacts, network, Key Vault) and the Terraform state; deletes everything that bills by the hour.

- [ ] Every phase 14 fault you injected is repaired (its `repair.ps1`).
- [ ] If you did phase 13's optional Azure Backup exercise this session: protection stopped and backup data deleted (its step 6) **before** the teardown.
- [ ] `./scripts/Remove-Lab.ps1 -Mode Session` finished without errors. It backs up P4 first; if the P4 VM is stopped, start it (`az vm start -g rg-p4lab-core-lab -n vm-p4-01`) so it can.
- [ ] Its last line says `Clean: … (allowed: rg-p4lab-persist-lab, rg-p4lab-tfstate)`.
- [ ] `az vm list -o table` shows no lab VMs.
- [ ] `az network public-ip list -o table` shows no `pip-vm-*` addresses.
- [ ] `az disk list -o table` shows no `osdisk-*` or `datadisk-*` disks, and `az snapshot list -o table` no snapshot from phase 13.
- [ ] A row in `PROGRESS.md`'s sessions table.

## Full teardown (end of the course)

Deletes everything, including the P4 backups, the artifacts, every secret and the state. Nothing can be recovered afterwards.

- [ ] `PROGRESS.md` holds all the evidence you want to keep.
- [ ] Phase 13's optional Azure Backup group (`rg-p4lab-backup-lab`) is gone, or you've noted the date it can go (14 days after its step 6).
- [ ] `./scripts/Remove-Lab.ps1 -Mode Full -WhatIf` lists what will go, and nothing else.
- [ ] `./scripts/Remove-Lab.ps1 -Mode Full` finished; its last line says `Clean: … (nothing allowed)`.
- [ ] `az lock list -o table` shows no lab lock.
- [ ] `az keyvault list-deleted --resource-type vault -o table` shows no `kv-p4lab-*`.
- [ ] `az monitor log-analytics workspace list-deleted-workspaces -o table`: a `log-p4lab-*` workspace here is fine (not billed, gone after 14 days).
- [ ] `az role assignment list --all --query "[?contains(scope, 'p4lab')]" -o table` is empty.
- [ ] If you did phase 2's optional group: `az ad group list --filter "startswith(displayName, 'p4lab')" -o table` is empty (`az ad group delete -g p4lab-operators`).
- [ ] **Cost Management → Budgets**: no `budget-p4lab-*` left (delete any you find).
- [ ] `NetworkWatcherRG`: left alone unless you know nothing else in the subscription uses it (phase 16, section 11).
- [ ] **Three days later**, Cost Management → Cost analysis, grouped by resource group: no charges for `rg-p4lab-*` after the teardown day.
- [ ] On your workstation, if you won't rebuild: delete `~/.ssh/p4lab_ed25519*` and the lab's lines in `~/.ssh/known_hosts`, and `p4 tickets` / `p4 trust -l` entries for the lab server (harmless, but stale).
