#Requires -Version 7.4
<#
.SYNOPSIS
    Searches the whole subscription for anything the lab left behind. Exit 0 means clean.

.DESCRIPTION
    Uses Azure Resource Graph, which searches every resource group at once, for:
      - resource groups named rg-p4lab-*
      - resources in those groups, or anywhere with the tag project=p4lab
    and the Key Vault and Log Analytics lists for:
      - soft-deleted vaults named kv-p4lab-* (not billed, but they reserve the name;
        Remove-Lab -Mode Full purges them)
      - soft-deleted workspaces named log-p4lab-* (not billed; reported for information)

    Resource Graph is eventually consistent: a resource deleted a minute ago can still show
    up. If something is found, the script asks again every 20 seconds, up to -WaitSeconds.

.PARAMETER AllowPersistent
    Accept the persist and Terraform state resource groups (the end of a normal session).
    Without it, nothing may remain (the end of a full teardown).

.PARAMETER WaitSeconds
    How long to wait for Resource Graph to catch up with recent deletes.

.EXAMPLE
    ./scripts/Test-NoBillableResources.ps1 -AllowPersistent

.EXAMPLE
    ./scripts/Test-NoBillableResources.ps1
#>
[CmdletBinding()]
param(
    [switch] $AllowPersistent,

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [ValidateRange(0, 900)]
    [int] $WaitSeconds = 180
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$ctx = Get-LabAzureContext -Environment $Environment
$names = $ctx.Names

try { Invoke-Az extension show --name resource-graph --output none | Out-Null }
catch { throw "This check needs the Azure CLI Resource Graph extension: az extension add --name resource-graph" }

$allowed = if ($AllowPersistent) { @($names.PersistResourceGroup, $names.StateResourceGroup) } else { @() }
# Two queries, not one `union`: on 2026-12-06 a union of these two filters returned
# unrelated rows (the subscription itself, other resource groups) even though each half
# alone returned nothing.
$queries = @(
    "resourcecontainers | where type =~ 'microsoft.resources/subscriptions/resourcegroups' and name startswith 'rg-p4lab-' | project name, type, resourceGroup = name"
    "resources | where resourceGroup startswith 'rg-p4lab-' or tags['project'] =~ 'p4lab' | project name, type, resourceGroup"
)

$deadline = [DateTime]::UtcNow.AddSeconds($WaitSeconds)
while ($true) {
    $rows = @(@(foreach ($q in $queries) { (Invoke-Az graph query --graph-query $q --subscriptions $ctx.Account.id --first 1000 --output json -Json).data }) |
            Where-Object { $_ -and $_.resourceGroup -notin $allowed })
    if (-not $rows -or [DateTime]::UtcNow -ge $deadline) { break }
    Write-Information "Resource Graph still lists $($rows.Count) item(s); it can lag a few minutes behind deletes. Checking again in 20 seconds..." -InformationAction Continue
    Start-Sleep -Seconds 20
}

$findings = [System.Collections.Generic.List[object]]::new()
foreach ($r in $rows) {
    $findings.Add([pscustomobject]@{ Status = 'FAIL'; Kind = $r.type; Name = $r.name; ResourceGroup = $r.resourceGroup; Fix = 'scripts/Remove-Lab.ps1 (or az group delete)' })
}

foreach ($kv in @(Invoke-Az keyvault list-deleted --resource-type vault --query "[?starts_with(name, 'kv-p4lab-')].name" --output json -Json)) {
    $status = if ($AllowPersistent) { 'WARN' } else { 'FAIL' }
    $findings.Add([pscustomobject]@{ Status = $status; Kind = 'soft-deleted Key Vault'; Name = $kv; ResourceGroup = ''; Fix = "az keyvault purge --name $kv" })
}

try {
    $deletedLogs = @(Invoke-Az monitor log-analytics workspace list-deleted-workspaces --query "[?starts_with(name, 'log-p4lab-')].name" --output json -Json)
    foreach ($ws in $deletedLogs) {
        $findings.Add([pscustomobject]@{ Status = 'WARN'; Kind = 'soft-deleted Log Analytics workspace'; Name = $ws; ResourceGroup = ''; Fix = 'Not billed. Removed for good after 14 days; recreating it in the same group recovers it.' })
    }
} catch {
    $findings.Add([pscustomobject]@{ Status = 'WARN'; Kind = 'check skipped'; Name = 'soft-deleted Log Analytics workspaces'; ResourceGroup = ''; Fix = "$_" })
}

$scope = if ($AllowPersistent) { "allowed: $($allowed -join ', ')" } else { 'nothing allowed' }
if ($findings.Count -eq 0) {
    Write-Output "Clean: nothing from the lab is left in subscription '$($ctx.Account.name)' ($scope)."
    exit 0
}
$findings | Sort-Object Status, Kind, Name | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Output
$fails = @($findings | Where-Object Status -EQ 'FAIL').Count
Write-Output "$fails problem(s), $($findings.Count - $fails) warning(s) ($scope)."
if ($fails) { exit 1 }
exit 0
