# Phase 4 answers

1. **Allow at 300, Deny at 200.** Lower numbers are evaluated first and the first match wins, so the Deny at 200 applies and the Allow at 300 is never reached.

2. **Why the explicit deny inside the VNet.** The default rule `AllowVnetInBound` (65000) allows all traffic between anything in the VNet, so without the lab's deny at 4000 every VM could reach every port on every other VM. The deny limits internal traffic to the role-to-role flows the rules above it allow.

3. **No 8080 from your workstation.** Jenkins' login page would then face the internet (to your address, but also to anyone sharing it: a café, carrier-grade NAT, a compromised home router). An SSH tunnel needs only port 22, which is already allowed, authenticated by your key, and encrypted. `Test-Exposure.ps1` fails if any public address can reach 8080, yours included.

4. **No public IP on a private subnet.** The subnet has default outbound access turned off, so the VM has no route to the internet: `apt-get update` times out. It needs an explicit outbound method: a public IP, a NAT gateway, a load balancer outbound rule, or a firewall/NVA.

5. **ASG vs service tag.** An ASG is a group *you* define, of your VMs' NICs, so rules can name roles ("agents"). A service tag is a group of addresses that *Microsoft* maintains, such as `VirtualNetwork`, `Internet`, `AzureLoadBalancer` or `Storage.EastUS2`.
