#Requires -Version 7.4
<#
.SYNOPSIS
    Removes the Jenkins VM identity's access to Key Vault, then restarts Jenkins.

.DESCRIPTION
    Deletes the Jenkins VM identity's Key Vault Secrets User role assignment, outside Terraform.
    Jenkins reads its secrets from Key Vault at every start, so the next restart fails.

        SECURITY: this removes a permission; it doesn't add one.

    Part of phase 14 (failure injection). Read README.md in this folder first.

.EXAMPLE
    ./phases/p14-failure-injection/f07-identity-keyvault/inject.ps1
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
if (-not $PSCmdlet.ShouldProcess('Jenkins identity role assignment on the Key Vault', 'Delete it')) { return }

$jenkinsId = Invoke-Az vm show --resource-group $lab.Names.CoreResourceGroup --name $lab.Names.Vm.jenkins --query identity.principalId --output tsv
$vaultId = Invoke-Az keyvault show --name $lab.Names.KeyVault --query id --output tsv
$ids = Get-LabRoleAssignmentId -PrincipalId $jenkinsId -Role 'Key Vault Secrets User' -Scope $vaultId
if (-not $ids) { Write-Warning 'No such role assignment: already removed?' }
foreach ($id in $ids) { Invoke-Az role assignment delete --ids $id | Out-Null }
$vm = $lab.Vms[$lab.Names.Vm.jenkins]
Write-FaultNext @(
    'Fault injected. Role changes take a few minutes to reach Key Vault.'
    "Wait 5 minutes, then restart Jenkins:  ssh -i $($lab.Ssh.KeyPath) $($lab.Ssh.User)@$($vm.publicIp) sudo systemctl restart jenkins"
    'and follow README.md.'
)
