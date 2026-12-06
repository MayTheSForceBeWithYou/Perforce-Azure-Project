# Phase 18 answers

These are personal questions; the answers below are models of a good answer, not the only one.

1. **Three least-confident objectives.** A strong answer names specific objectives (not domains) and gives each a concrete plan: for example, "Bicep files: the Learn module, then rewrite the persist network in Bicep and deploy it to its own resource group; load balancers: the Learn sandbox exercise; SSPR: reading first, including which Entra ID licences it needs, then the sandbox if one is offered."

2. **Subscription scope vs Key Vault scope.** A role assignment applies to its scope and everything beneath it. You hold **Owner at subscription scope**, so it covers every resource group and resource in the subscription, but Owner is a control-plane role: it doesn't let you read a secret's value. The Jenkins VM's identity holds **Key Vault Secrets User at the vault's scope**, so it can read every secret in that one vault (phase 15, finding 1) and nothing elsewhere. You hold Key Vault Secrets Officer at the same vault scope, which is what lets you create secrets.

3. **Learned most by breaking.** Any with a reason. Example: "Evaluating effective security rules (f06). Reading the rules, I'd have said P4 was reachable; IP flow verify named the exact rule that denied it, and I understood priority order for the first time."

4. **Why not Azure Backup for P4.** Azure Backup takes a crash-consistent or file-system-consistent copy of the disk, but P4's database is only guaranteed consistent through its own checkpoint, so you'd still need the checkpoint. The checkpoint plus the depot files in Blob storage costs cents a month, against $10 per protected VM per month plus storage in the pricing snapshot, and it restores into any new server rather than only into a copy of the old VM. A studio might still add Azure Backup as a second, independent layer.

5. **Ten developers.** Points a good answer covers: P4 licensing (the free tier allows five users and twenty workspaces); a larger P4 VM and a Premium SSD for the depot, sized from measured I/O; developer access through a VPN or Bastion instead of one allowed IP; Entra ID sign-in for Jenkins; more or ephemeral build agents (a scale set); journals shipped off the server often, or a replica, to shrink the recovery point; secret-scoped Key Vault roles; and no session teardown: a production system runs continuously, so reserved capacity and alerting replace the teardown discipline.
