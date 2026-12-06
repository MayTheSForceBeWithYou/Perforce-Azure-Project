#Requires -Version 7.4
<#
.SYNOPSIS
    Removes the Linux agent's permission to write build artifacts (an Azure role assignment).

.DESCRIPTION
    Deletes the agent VM identity's Storage Blob Data Contributor role assignment on the
    artifacts container, outside Terraform, as a well-meaning cleanup might.

        SECURITY: this removes a permission; it doesn't add one.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f05-artifact-upload/inject.ps1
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
if (-not $PSCmdlet.ShouldProcess('agent role assignment on the artifacts container', 'Delete it')) { return }

$agentId = Invoke-Az vm show --resource-group $lab.Names.CoreResourceGroup --name $lab.Names.Vm.agent --query identity.principalId --output tsv
$scope = "/subscriptions/$($lab.Account.id)/resourceGroups/$($lab.Names.PersistResourceGroup)/providers/Microsoft.Storage/storageAccounts/$($lab.Names.StorageAccount)/blobServices/default/containers/artifacts"
$ids = Get-LabRoleAssignmentId -PrincipalId $agentId -Role 'Storage Blob Data Contributor' -Scope $scope
if (-not $ids) { Write-Warning 'No such role assignment: already removed?' }
foreach ($id in $ids) { Invoke-Az role assignment delete --ids $id | Out-Null }
Write-FaultNext @(
    'Fault injected. Role changes take a few minutes to reach Azure Storage.'
    'Wait 5 minutes, then start a build:  ./phases/p14-failure-injection/Start-LabBuild.ps1'
    'and follow README.md.'
)
