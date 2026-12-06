#Requires -Version 7.4
<#
.SYNOPSIS
    Puts the role assignment back by re-applying the core Terraform stack.

.DESCRIPTION
    Terraform notices the missing role assignment (drift) and recreates it. Review the plan: it
    should create exactly one azurerm_role_assignment and change nothing else.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f05-artifact-upload/repair.ps1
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
if (-not $PSCmdlet.ShouldProcess('terraform/core', 'Re-apply the stack to restore the role assignment')) { return }

Repair-LabCoreStack -Lab $lab | Out-Host
Write-FaultNext 'Restored. Wait 5 minutes for the role to take effect, then: ./phases/p14-failure-injection/Start-LabBuild.ps1'
