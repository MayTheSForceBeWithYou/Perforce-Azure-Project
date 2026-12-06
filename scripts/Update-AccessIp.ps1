#Requires -Version 7.4
<#
.SYNOPSIS
    Points every lab allowlist at your current public IP: NSG rules, storage and Key Vault
    firewalls.

.DESCRIPTION
    Home IP addresses change. When yours does, SSH and P4 time out, and the storage and Key
    Vault firewalls reject you. This script writes the new address into each stack's
    local.auto.tfvars and applies it with Terraform, so the change goes through the same
    reviewed plan as everything else (no hand edits in the portal for Terraform to undo).

    The plan should show only the workstation address changing: the SSH and P4 rules in
    the NSGs, the storage account's ip_rules and the Key Vault's ip_rules. Anything else
    in the plan means drift: stop and find out why.

    SECURITY: replaces your old address with the new one; it never widens the rule.

.PARAMETER WorkstationIp
    The address to allow. Detected if you leave it out.

.PARAMETER Force
    Apply even if local.auto.tfvars already has this address (to repair drift).

.EXAMPLE
    ./scripts/Update-AccessIp.ps1
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [ValidatePattern('^(\d{1,3}\.){3}\d{1,3}$')]
    [string] $WorkstationIp,

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$tfRoot = Join-Path (Get-LabRepoRoot) 'terraform'
if (-not $WorkstationIp) { $WorkstationIp = Get-LabWorkstationIp }

$ctx = Get-LabAzureContext -Environment $Environment
$env:ARM_SUBSCRIPTION_ID = $ctx.Account.id

# Only stacks that are deployed: core is gone between sessions.
$stacks = @('persist')
if ((Invoke-Az group exists --name $ctx.Names.CoreResourceGroup) -eq 'true') { $stacks += 'core' }

$changed = $false
foreach ($name in $stacks) {
    $file = Join-Path $tfRoot $name 'local.auto.tfvars'
    $old = Get-LabTfvarsValue -Path $file -Name workstation_ip
    if ($old -ne $WorkstationIp) {
        Write-Information "[$name] workstation_ip: $(if ($old) { $old } else { '(not set)' }) -> $WorkstationIp" -InformationAction Continue
        Set-LabTfvarsValue -Path $file -Name workstation_ip -Value $WorkstationIp | Out-Null
        $changed = $true
    }
}
if (-not $changed -and -not $Force) {
    Write-Information "Already allowing $WorkstationIp. Nothing to do (use -Force to re-apply anyway)." -InformationAction Continue
    return
}

foreach ($name in $stacks) {
    $path = Join-Path $tfRoot $name
    Initialize-LabStack -StackPath $path
    [pscustomobject]@{ Stack = $name; Result = (Invoke-LabStackApply -StackPath $path) }
}
