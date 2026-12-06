#Requires -Version 7.4
<#
.SYNOPSIS
    Restores the protections table from config/p4/specs/protect.txt and rebuilds.

.DESCRIPTION
    Applies the protections file from the repository again (configuration as code is the source of
    truth, not whatever the table holds now), then starts a build that should succeed.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f01-p4-permissions/repair.ps1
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
if (-not $PSCmdlet.ShouldProcess('P4 protections table', 'Apply config/p4/specs/protect.txt, then start a build')) { return }

Invoke-FaultAction -Lab $lab -Role p4 -Action protect-restore
Invoke-FaultAction -Lab $lab -Role jenkins -Action jenkins-build
Write-FaultNext 'Repaired. The new build should succeed: check it in Jenkins.'
