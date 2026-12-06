#Requires -Version 7.4
<#
.SYNOPSIS
    Checks what the lab exposes to the internet against its policy. Exit 0 means compliant.

.DESCRIPTION
    Reads the deployed configuration (not the Terraform files) and fails on:
      - an inbound NSG Allow rule from Any, Internet, 0.0.0.0/0, a public range wider than
        one address, or a public address that isn't your workstation
      - any public address allowed to reach port 8080 (Jenkins is SSH-tunnel only)
      - a lab subnet without an NSG
      - the storage account or Key Vault firewall defaulting to Allow, public blob access,
        or storage shared keys turned on
    and lists every public IP so you can see what has an internet-facing address.

    The rule logic is Get-LabNsgRuleFinding in scripts/lib/LabCommon.ps1. Read-only.

.PARAMETER WorkstationIp
    The one public address allowed in. Defaults to workstation_ip in the persist stack's
    local.auto.tfvars, which is what Terraform deployed.

.EXAMPLE
    ./scripts/Test-Exposure.ps1
#>
[CmdletBinding()]
param(
    [ValidatePattern('^(\d{1,3}\.){3}\d{1,3}$')]
    [string] $WorkstationIp,

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$ctx = Get-LabAzureContext -Environment $Environment
$names = $ctx.Names
if (-not $WorkstationIp) {
    $WorkstationIp = Get-LabTfvarsValue -Path (Join-Path (Get-LabRepoRoot) 'terraform' 'persist' 'local.auto.tfvars') -Name workstation_ip
    if (-not $WorkstationIp) { throw 'No workstation_ip in terraform/persist/local.auto.tfvars. Pass -WorkstationIp.' }
}

$findings = [System.Collections.Generic.List[object]]::new()
function Add-Finding($Resource, $Problem) { $findings.Add([pscustomobject]@{ Resource = $Resource; Problem = $Problem }) }

if ((Invoke-Az group exists --name $names.PersistResourceGroup) -ne 'true') {
    Write-Output "$($names.PersistResourceGroup) doesn't exist: nothing deployed, nothing exposed."
    exit 0
}

# NSG rules
foreach ($nsg in @(Invoke-Az network nsg list --resource-group $names.PersistResourceGroup --output json -Json)) {
    foreach ($rule in @($nsg.securityRules)) {
        foreach ($f in @(Get-LabNsgRuleFinding -Rule $rule -NsgName $nsg.name -AllowedPublicIp $WorkstationIp)) {
            Add-Finding "$($f.Nsg)/$($f.Rule) (priority $($f.Priority), ports $($f.Ports))" $f.Problem
        }
    }
}

# Every lab subnet has an NSG
foreach ($vnet in @(Invoke-Az network vnet list --resource-group $names.PersistResourceGroup --output json -Json)) {
    foreach ($subnet in @($vnet.subnets)) {
        if (-not $subnet.networkSecurityGroup) { Add-Finding "$($vnet.name)/$($subnet.name)" 'subnet has no NSG' }
    }
}

# Storage
$sa = Invoke-Az storage account show --name $names.StorageAccount --resource-group $names.PersistResourceGroup --output json -Json
if ($sa.networkRuleSet.defaultAction -ne 'Deny') { Add-Finding $sa.name "firewall default action is $($sa.networkRuleSet.defaultAction), not Deny" }
if ($sa.allowBlobPublicAccess) { Add-Finding $sa.name 'anonymous blob access is allowed' }
if ($sa.allowSharedKeyAccess -ne $false) { Add-Finding $sa.name 'shared key (account key) access is on' }
foreach ($rule in @($sa.networkRuleSet.ipRules)) {
    if ($rule.ipAddressOrRange -ne $WorkstationIp) { Add-Finding $sa.name "firewall allows $($rule.ipAddressOrRange), which isn't your workstation" }
}

# Key Vault and public IPs (core: only during a session)
$publicIps = @()
if ((Invoke-Az group exists --name $names.CoreResourceGroup) -eq 'true') {
    $kv = $null
    try { $kv = Invoke-Az keyvault show --name $names.KeyVault --output json -Json } catch { Write-Verbose "No vault: $_" }
    if ($kv) {
        if ($kv.properties.networkAcls.defaultAction -ne 'Deny') { Add-Finding $kv.name "firewall default action is $($kv.properties.networkAcls.defaultAction), not Deny" }
        foreach ($rule in @($kv.properties.networkAcls.ipRules)) {
            if (($rule.value -replace '/32$', '') -ne $WorkstationIp) { Add-Finding $kv.name "firewall allows $($rule.value), which isn't your workstation" }
        }
    }
    $publicIps = @(Invoke-Az network public-ip list --resource-group $names.CoreResourceGroup --query '[].{name:name, address:ipAddress, fqdn:dnsSettings.fqdn}' --output json -Json)
}

if ($publicIps) {
    Write-Output 'Public IP addresses (each VM has one for its allowlisted inbound and its outbound traffic):'
    $publicIps | Format-Table -AutoSize | Out-String | Write-Output
}
if ($findings.Count -eq 0) {
    Write-Output "Compliant: only $WorkstationIp is allowed in from the internet, and never to port 8080."
    exit 0
}
$findings | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Output
Write-Output "$($findings.Count) exposure problem(s)."
exit 1
