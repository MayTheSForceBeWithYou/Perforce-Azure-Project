#Requires -Version 7.4
<#
.SYNOPSIS
    Starts a build of the latest submitted changelist, which should succeed.

.DESCRIPTION
    The repair for a wrong input is the right input. This starts a build with CHANGELIST empty
    (the latest change); README.md shows how to find and pin a real changelist yourself.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f02-failed-sync/repair.ps1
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
if (-not $PSCmdlet.ShouldProcess('Jenkins job lantern-keeper', 'Start a build of the latest changelist')) { return }

Invoke-FaultAction -Lab $lab -Role jenkins -Action jenkins-build
Write-FaultNext 'Build started with the latest changelist: it should succeed.'
