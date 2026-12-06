#Requires -Version 7.4
<#
.SYNOPSIS
    dev1 submits a rule change that breaks a unit test; the trigger starts a build that fails.

.DESCRIPTION
    Halves the points a lantern is worth in src/lantern/game.py. It compiles fine, so the build
    gets as far as the tests, which expect the old score.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f04-test-failure/inject.ps1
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
if (-not $PSCmdlet.ShouldProcess('//game/main/src/lantern/game.py', 'Submit a scoring change as dev1')) { return }

Invoke-FaultAction -Lab $lab -Role p4 -Action submit-test-failure
Write-FaultNext 'Submitted. A build starts within seconds: open it in Jenkins and follow README.md.'
