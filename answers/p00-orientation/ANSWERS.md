# Phase 0 answers

1. **Deallocated VMs: what still costs money?** Their managed disks (OS and data, billed per provisioned GiB-month), their Standard static public IPs (billed by the hour whether attached or not), and the private DNS zone. Log Analytics keeps billing for data it already holds past the included retention. That's why the lab deletes core at the end of a session instead of stopping it.

2. **Why is the VNet persistent?** The storage account's firewall has virtual network rules that name the lab subnets. Storage IP rules don't apply to traffic from the same region, so the VMs can only be admitted through a service endpoint and a VNet rule. If the subnets were deleted with core, those rules would point at nothing between sessions. VNets, subnets, NSGs and ASGs are free, so keeping them costs nothing.

3. **Budget at 100% at 14:00.** Cost data reaches Cost Management 8–24 hours late (up to 72 on a pay-as-you-go subscription), and budgets are evaluated about once a day, so the email can arrive the next day. Nothing happens to the VMs: budgets notify (and can call an action group); they never stop resources.

4. **Workspaces and build systems.** A person uses one or two workspaces. The Jenkins p4 plugin creates one per job, per agent (and per executor), plus one on the controller for polling. Two jobs on two agents already use several of the 20. Going over limits the whole server to 1,000 files, which breaks everyone, not just the builds.

5. **An address that changes every hour.** The NSG allowlist would need refreshing every hour, so a point-to-site VPN is the better fit: about $0.036 per gateway-hour plus $0.01 per connection-hour in the snapshot, and nothing on the VMs listens on the internet. Bastion Standard would also work for SSH and tunnels, at $0.29 per hour.
