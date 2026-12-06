#Requires -Version 7.4
<#
.SYNOPSIS
    Puts your workstation address back with Update-AccessIp.ps1 (Terraform).

.DESCRIPTION
    Runs scripts/Update-AccessIp.ps1 -Force, which re-applies the stacks with your current
    public IP. The plan shows Terraform reverting the hand-made rule changes.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f06-network-access/repair.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',
    [string] $AdminUsername = 'p4labadmin',
    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..' 'FaultLab.ps1')
Get-FaultLab -Environment $Environment -AdminUsername $AdminUsername -SshKeyPath $SshKeyPath | Out-Null   # checks the lab is deployed
if (-not $PSCmdlet.ShouldProcess('NSG rules', 'Re-apply your workstation address with Terraform')) { return }

& (Join-Path (Get-LabRepoRoot) 'scripts' 'Update-AccessIp.ps1') -Environment $Environment -Force | Out-Host
Write-FaultNext 'Repaired. ssh and p4 info should work again (scripts/Test-LabHealth.ps1 checks both).'
