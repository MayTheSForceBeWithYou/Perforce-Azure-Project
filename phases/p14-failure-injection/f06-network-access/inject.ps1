#Requires -Version 7.4
<#
.SYNOPSIS
    Points the NSG rules for your workstation at an address that isn't yours.

.DESCRIPTION
    Changes the SSH and P4 allow rules to source 203.0.113.10 (a documentation-only address),
    exactly what you'd see after your home IP changed. The change is made outside Terraform.

        SECURITY: the new source is a single address reserved for documentation (RFC 5737), so
        nothing is opened to anyone.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f06-network-access/inject.ps1
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',
    [string] $AdminUsername = 'p4labadmin',
    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..' 'FaultLab.ps1')
$lab = Get-FaultLab -Environment $Environment -AdminUsername $AdminUsername -SshKeyPath $SshKeyPath
if (-not $PSCmdlet.ShouldProcess('NSG rules for your workstation', 'Change their source to 203.0.113.10')) { return }

$rg = $lab.Names.PersistResourceGroup
$changes = @(
    @{ Nsg = $lab.Names.NetworkSecurityGroup.p4; Rule = 'allow-ssh-from-workstation' }
    @{ Nsg = $lab.Names.NetworkSecurityGroup.p4; Rule = 'allow-p4-from-workstation' }
    @{ Nsg = $lab.Names.NetworkSecurityGroup.build; Rule = 'allow-ssh-from-workstation' }
)
foreach ($c in $changes) {
    Invoke-Az network nsg rule update --resource-group $rg --nsg-name $c.Nsg --name $c.Rule --source-address-prefixes 203.0.113.10 --output none | Out-Null
}
Write-FaultNext 'Fault injected. Try ssh to the P4 VM and p4 info from your workstation, then follow README.md.'
