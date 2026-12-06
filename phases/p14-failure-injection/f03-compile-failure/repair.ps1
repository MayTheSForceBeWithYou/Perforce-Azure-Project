#Requires -Version 7.4
<#
.SYNOPSIS
    Undoes the broken change with p4 undo; the trigger rebuilds.

.DESCRIPTION
    Runs 'p4 undo' on the change inject.ps1 submitted, as dev1, and submits the undo. Perforce
    keeps both changes in history: nothing is erased. The trigger starts a build that succeeds.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f03-compile-failure/repair.ps1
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
if (-not $PSCmdlet.ShouldProcess('//game/main', 'Undo the broken change as dev1')) { return }

Invoke-FaultAction -Lab $lab -Role p4 -Action undo-last-fault
Write-FaultNext 'Undone. The build the trigger starts should succeed.'
