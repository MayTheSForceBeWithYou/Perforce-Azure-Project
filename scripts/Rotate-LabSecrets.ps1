#Requires -Version 7.4
<#
.SYNOPSIS
    Replaces one or more lab secrets with new random values (a new version in Key Vault).

.DESCRIPTION
    Rotation has two halves, and this script does the first:

      1. Store a new value. Key Vault keeps the old value as the previous version, so the
         thing that uses it keeps working until step 2 and you can roll back.
      2. Apply it where it's used (the P4 server, Jenkins, the agent). The output names
         the step for each secret; the phase that sets up that component shows it.

    Then prove the old credential no longer works. Each phase's rotation exercise does that.

    Values are generated and sent exactly as in New-LabSecrets.ps1: never printed, never
    on disk (except an SSH key's moment inside ssh-keygen's temp folder), never in state.

.PARAMETER Name
    Secrets to rotate. Tab completion lists them. The public half of the agent SSH key rotates with it.

.PARAMETER Environment
    Lab environment name. Defaults to lab.

.EXAMPLE
    ./scripts/Rotate-LabSecrets.ps1 -Name p4-svc-jenkins-password

.EXAMPLE
    ./scripts/Rotate-LabSecrets.ps1 -Name jenkins-agent-ssh-key -WhatIf
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    # Must match Get-LabSecretCatalog (tests/Scripts.Tests.ps1 checks).
    [ValidateSet('p4-admin-password', 'p4-svc-jenkins-password', 'p4-op-backup-password', 'p4-dev1-password',
        'p4-artist1-password', 'jenkins-admin-password', 'jenkins-agent-ssh-key')]
    [string[]] $Name,

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$catalog = Get-LabSecretCatalog
$ctx = Get-LabAzureContext -Environment $Environment
$vault = $ctx.Names.KeyVault
$existing = Get-LabKeyVaultSecretName -VaultName $vault

foreach ($entry in $catalog | Where-Object Name -In $Name) {
    if ($existing -notcontains $entry.Name) {
        Write-Warning "$($entry.Name) doesn't exist yet. Run New-LabSecrets.ps1 to create it."
        continue
    }
    if (-not $PSCmdlet.ShouldProcess("$vault/$($entry.Name)", 'Store a new random value (the old one stays as the previous version)')) { continue }
    $values = New-LabSecretValue -Entry $entry
    foreach ($secretName in $values.Keys) {
        $result = Set-LabKeyVaultSecret -VaultName $vault -Name $secretName -Value $values[$secretName].Value -ContentType $values[$secretName].ContentType
        [pscustomobject]@{ Secret = $secretName; NewVersion = $result.Version; NextStep = $entry.ApplyWith }
    }
}
