#Requires -Version 7.4
<#
.SYNOPSIS
    Generates every lab secret that's missing from Key Vault and writes it there directly.

.DESCRIPTION
    Each secret is generated on your workstation with the operating system's cryptographic
    random number generator and sent straight to Key Vault over HTTPS. No value is printed,
    written to a file, put on a command line, or stored in Terraform state. The VMs read
    them later with their managed identities.

    Safe to run again: secrets that already exist are left alone, so a redeploy never
    changes a password a server is using. To replace one on purpose, use Rotate-LabSecrets.ps1.

    The secrets and who uses them are listed by Get-LabSecretCatalog in scripts/lib/LabCommon.ps1.

    Needs: the persist stack deployed (it creates the vault and grants you the Key Vault
    Secrets Officer role), and your workstation IP allowed by the vault firewall
    (Update-AccessIp.ps1). A new role assignment can take a few minutes to work.

    The vault persists between sessions, like the P4 backups: a P4 server restored next
    session finds the same passwords here.

.PARAMETER Environment
    Lab environment name. Defaults to lab.

.EXAMPLE
    ./scripts/New-LabSecrets.ps1

.EXAMPLE
    ./scripts/New-LabSecrets.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$ctx = Get-LabAzureContext -Environment $Environment
$vault = $ctx.Names.KeyVault

try { $existing = Get-LabKeyVaultSecretName -VaultName $vault }
catch {
    throw "Can't list secrets in $vault. Is the persist stack deployed, is your IP current (Update-AccessIp.ps1), and has your Key Vault Secrets Officer role had a few minutes to take effect? ($_)"
}

foreach ($entry in Get-LabSecretCatalog) {
    if ($existing -contains $entry.Name) {
        [pscustomobject]@{ Secret = $entry.Name; Action = 'kept (already exists)'; Version = '' }
        continue
    }
    if (-not $PSCmdlet.ShouldProcess("$vault/$($entry.Name)", 'Generate and store')) { continue }
    $values = New-LabSecretValue -Entry $entry
    foreach ($name in $values.Keys) {
        $result = Set-LabKeyVaultSecret -VaultName $vault -Name $name -Value $values[$name].Value -ContentType $values[$name].ContentType
        [pscustomobject]@{ Secret = $name; Action = 'created'; Version = $result.Version }
    }
}
