#Requires -Version 7.4
<#
.SYNOPSIS
    Deletes the newest build-metadata blob (a build's provenance record).

.DESCRIPTION
    Uses the Linux agent's managed identity (which may write build metadata) to delete the most
    recent build-info.json in the build-metadata container, as a buggy cleanup job might.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f08-storage-soft-delete/inject.ps1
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
if (-not $PSCmdlet.ShouldProcess('newest blob in build-metadata', 'Delete it')) { return }

Invoke-FaultAction -Lab $lab -Role agent -Action blob-delete-latest -Argument $lab.Names.StorageAccount
Write-FaultNext 'Fault injected. Follow README.md to find out what was deleted, by whom, and get it back.'
