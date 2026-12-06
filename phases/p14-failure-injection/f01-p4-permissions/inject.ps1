#Requires -Version 7.4
<#
.SYNOPSIS
    Breaks Jenkins' access to Perforce: removes the build group from the protections table.

.DESCRIPTION
    Removes every protections line for the 'build' group (svc-jenkins), as if someone had tidied
    the table by hand, then starts a build so you can watch it fail.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f01-p4-permissions/inject.ps1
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
if (-not $PSCmdlet.ShouldProcess('P4 protections table', 'Remove the build group''s access, then start a build')) { return }

Invoke-FaultAction -Lab $lab -Role p4 -Action protect-break
Invoke-FaultAction -Lab $lab -Role jenkins -Action jenkins-build
Write-FaultNext 'Fault injected. Open the build in Jenkins (http://localhost:8080 through the SSH tunnel) and follow README.md.'
