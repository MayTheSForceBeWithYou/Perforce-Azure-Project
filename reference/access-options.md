# Secure access: the options compared

How you reach the P4 server (TLS on 1666) and the VMs (SSH) from home, when your public IP address can change. Prices are list prices from the [pricing snapshot](pricing-snapshot.json) (eastus2, USD, 2026-12-06); limits come from [verified facts](verified-facts.md#azure-behavior).

| Option | How it works | Security | Complexity | Cost | Carries P4 (1666)? |
|---|---|---|---|---|---|
| **NSG allowlist of your /32** (the lab's choice) | Each VM has a public IP; NSG rules admit SSH and P4 from your address only. `Update-AccessIp.ps1` updates them when your address changes. | Good: one source address, TLS on P4, SSH keys only. Exposed if someone shares your address (same café Wi-Fi, carrier-grade NAT). | Low: Terraform rules plus one script. | Public IPs only: $0.005 per IP-hour, already needed for outbound access. | Yes |
| Point-to-site VPN gateway | Your PC joins the VNet over a VPN; no public IPs on the VMs. | Very good: nothing listens on the internet but the gateway. | Medium: gateway, certificates or Entra ID authentication, client profile. | Gateway $0.036/hour (Basic) + $0.01 per connection-hour, and the gateway is slow to create and delete, so it tends to stay up. | Yes |
| Azure Bastion, Developer | Browser-based SSH/RDP to one VM at a time. | Very good. | Low. | No hourly charge. | **No**: no custom ports and no native client |
| Azure Bastion, Basic / Standard / Premium | Managed jump host; Standard and Premium add native client tunnels and IP-based connections. | Very good. | Low to medium. | $0.19 / $0.29 / $0.45 per hour: more than all three VMs together. | Standard and Premium only, through `az network bastion tunnel` |
| Just-in-time VM access | Defender for Cloud opens the NSG for your address for a limited time, on request. | Very good: closed by default, audited. | Medium. | Defender for Servers Plan 2: $0.02 per server-hour. | Yes (any port you configure) |
| Overlay network (Tailscale, ZeroTier, …) | An agent on each VM and your PC builds a private mesh. | Very good, if you trust the provider. | Low to medium; a third party outside Azure. | Varies; not part of the AZ-104 material. | Yes |

## Why the lab uses the NSG allowlist

- It's the only option that is **free beyond what the lab already needs**: the public IPs exist anyway, because the subnets are private and each VM needs an explicit outbound path.
- It **carries P4's port** without extra parts, which Bastion Developer can't.
- It teaches NSGs, ASGs, effective security rules and IP flow verify, which are core AZ-104 skills.
- Its weakness, the changing home address, is handled by `scripts/Update-AccessIp.ps1` and checked by `scripts/Test-LabHealth.ps1`. Phase 14's [network exercise](../phases/p14-failure-injection/f06-network-access/README.md) practices exactly that failure.

Jenkins' web UI (8080) is **never** in the allowlist: you reach it through an SSH tunnel (`ssh -L 8080:localhost:8080`), so its login page is never exposed to the internet, even to your own address. `scripts/Test-Exposure.ps1` fails if any rule admits 8080 from a public address.

## If you want to try another option

Each one is an optional exercise with its own teardown, because each costs money by the hour:

- **Bastion Developer** (free): connect to `vm-p4-01` from the portal, and see that P4 traffic can't use it.
- **Just-in-time access**: needs Defender for Servers Plan 2 on the subscription; remember to turn the plan off afterwards, or it keeps billing per server.
- A **point-to-site VPN** is the production-grade answer; plan it as a separate study session, because the gateway takes long enough to create that you'll be tempted to leave it running.
