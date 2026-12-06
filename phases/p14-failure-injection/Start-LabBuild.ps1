#Requires -Version 7.4
<#
.SYNOPSIS
    Starts a build of the lantern-keeper job, as if you clicked "Build with Parameters".

.DESCRIPTION
    Runs on the Jenkins VM (over SSH), so you don't need the UI or a token. -Changelist pins the
    build; leave it out to build the latest submitted change.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/Start-LabBuild.ps1 -Changelist 4
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',
    [string] $AdminUsername = 'p4labadmin',
    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519'),
    [ValidatePattern('^[0-9]*$')]
    [string] $Changelist = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'FaultLab.ps1')
$lab = Get-FaultLab -Environment $Environment -AdminUsername $AdminUsername -SshKeyPath $SshKeyPath
if (-not $PSCmdlet.ShouldProcess('Jenkins job lantern-keeper', 'Start a build')) { return }

Invoke-FaultAction -Lab $lab -Role jenkins -Action jenkins-build -Argument $Changelist
Write-FaultNext 'Watch it in Jenkins: http://localhost:8080/job/lantern-keeper/ (through the SSH tunnel).'
