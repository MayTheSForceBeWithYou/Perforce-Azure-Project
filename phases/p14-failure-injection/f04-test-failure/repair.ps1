#Requires -Version 7.4
<#
.SYNOPSIS
    Undoes the scoring change with p4 undo; the trigger rebuilds.

.DESCRIPTION
    Runs 'p4 undo' on the change inject.ps1 submitted, as dev1. (If the new rule were intended,
    the repair would be to update the test instead: README.md discusses which.)

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f04-test-failure/repair.ps1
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
if (-not $PSCmdlet.ShouldProcess('//game/main', 'Undo the scoring change as dev1')) { return }

Invoke-FaultAction -Lab $lab -Role p4 -Action undo-last-fault
Write-FaultNext 'Undone. The build the trigger starts should succeed.'
