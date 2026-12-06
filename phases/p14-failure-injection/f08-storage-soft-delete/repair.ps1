#Requires -Version 7.4
<#
.SYNOPSIS
    Restores the deleted blob from soft delete.

.DESCRIPTION
    Undeletes the blob inject.ps1 deleted, using the agent's identity. Blob soft delete keeps
    deleted blobs for 7 days in this lab (terraform/persist/main.tf).

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f08-storage-soft-delete/repair.ps1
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
if (-not $PSCmdlet.ShouldProcess('deleted blob in build-metadata', 'Undelete it')) { return }

Invoke-FaultAction -Lab $lab -Role agent -Action blob-undelete -Argument $lab.Names.StorageAccount
Write-FaultNext 'Restored. List the container again to see it back (README.md, "Verify").'
