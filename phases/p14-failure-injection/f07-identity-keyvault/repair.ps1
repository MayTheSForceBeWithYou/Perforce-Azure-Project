#Requires -Version 7.4
<#
.SYNOPSIS
    Restores the role assignment with Terraform, then restarts Jenkins until it comes up.

.DESCRIPTION
    Re-applies the core stack (Terraform recreates the missing role assignment), then restarts
    Jenkins every minute for up to 10 minutes, until the role has reached Key Vault.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f07-identity-keyvault/repair.ps1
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
$lab = Get-FaultLab -Environment $Environment -AdminUsername $AdminUsername -SshKeyPath $SshKeyPath
if (-not $PSCmdlet.ShouldProcess('terraform/core and Jenkins', 'Restore the role assignment and restart Jenkins')) { return }

Repair-LabCoreStack -Lab $lab | Out-Host
$vm = $lab.Vms[$lab.Names.Vm.jenkins]
$ssh = $lab.Ssh
for ($i = 1; $i -le 10; $i++) {
    $r = Invoke-LabSsh @ssh -Target $vm.publicIp -Command 'sudo systemctl restart jenkins && systemctl is-active jenkins'
    if ($r.Exit -eq 0) { Write-FaultNext 'Repaired: Jenkins started and read its secrets from Key Vault.'; return }
    Write-Information "Jenkins didn't start yet (attempt $i of 10): the role may still be propagating. Retrying in 60 seconds..." -InformationAction Continue
    Start-Sleep -Seconds 60
}
throw 'Jenkins still fails to start after 10 minutes. Check: journalctl -u jenkins -n 50 (README.md, "Evidence").'
