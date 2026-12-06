#Requires -Version 7.4
<#
.SYNOPSIS
    Starts a build pinned to a changelist that doesn't exist in //game/main.

.DESCRIPTION
    Nothing on the servers is broken: the input is wrong. This starts the job with
    CHANGELIST=999999, the kind of typo or wrong-stream number people paste into a build form.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f02-failed-sync/inject.ps1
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
if (-not $PSCmdlet.ShouldProcess('Jenkins job lantern-keeper', 'Start a build pinned to changelist 999999')) { return }

Invoke-FaultAction -Lab $lab -Role jenkins -Action jenkins-build -Argument 999999
Write-FaultNext 'Build started. Open it in Jenkins and follow README.md.'
