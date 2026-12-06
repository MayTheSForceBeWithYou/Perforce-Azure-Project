#Requires -Version 7.4
<#
.SYNOPSIS
    Estimates what the lab costs per session hour, per month, and if you forget to tear it
    down, from the saved Azure Retail Prices snapshot. Needs no Azure sign-in.

.DESCRIPTION
    Prices come from reference/pricing-snapshot.json (list prices in USD for one region on
    the date it shows). Your agreement, credits, currency and region change the real price:
    check Cost Management for what you actually spent. Refresh the snapshot with
    scripts/Update-PricingSnapshot.ps1.

    What's left out and why is in Get-LabCostModel (scripts/lib/LabCommon.ps1).

.PARAMETER SessionHours
    Hours the core stack exists per session, from deploy to teardown.

.PARAMETER SessionsPerMonth
    Lab sessions per month.

.PARAMETER StoredGb
    GB kept in the persist storage account (backups, artifacts, metadata).

.PARAMETER IncludeWindowsAgent
    Add the optional Windows agent VM.

.PARAMETER VmSize
    Linux VM size. Must match vm_size in terraform/core/lab.tfvars.

.EXAMPLE
    ./scripts/Get-LabCostEstimate.ps1

.EXAMPLE
    ./scripts/Get-LabCostEstimate.ps1 -SessionHours 4 -SessionsPerMonth 12 -IncludeWindowsAgent
#>
[CmdletBinding()]
param(
    [ValidateRange(0.5, 24)][double] $SessionHours = 3,
    [ValidateRange(0, 31)][int] $SessionsPerMonth = 8,
    [ValidateRange(0, 10000)][double] $StoredGb = 5,
    [switch] $IncludeWindowsAgent,
    [string] $VmSize = 'Standard_B2s',
    [string] $WindowsVmSize = 'Standard_B2s',
    [string] $SnapshotPath = (Join-Path $PSScriptRoot '..' 'reference' 'pricing-snapshot.json')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$snapshot = Get-Content -LiteralPath $SnapshotPath -Raw | ConvertFrom-Json
$model = Get-LabCostModel -Snapshot $snapshot -VmSize $VmSize -WindowsVmSize $WindowsVmSize -IncludeWindowsAgent:$IncludeWindowsAgent -StoredGb $StoredGb
$c = $snapshot.currency

$perSession = $model.CorePerHour * $SessionHours
$monthly = $perSession * $SessionsPerMonth + $model.PersistPerMonth
$forgotten = $model.CorePerHour * $model.HoursPerMonth + $model.PersistPerMonth

Write-Output "List prices, $($snapshot.region), $c, retrieved $(([datetime]$snapshot.retrievedUtc).ToUniversalTime().ToString('yyyy-MM-dd HH:mm')) UTC. Your real price can differ."
$model.Items | Format-Table Item, Quantity, @{ n = 'UnitPrice'; e = { '{0:0.0####}' -f $_.UnitPrice } }, Unit,
    @{ n = 'PerSessionHour'; e = { '{0:N4}' -f $_.PerSessionHour } }, @{ n = 'PerMonthFixed'; e = { '{0:N4}' -f $_.PerMonthFixed } } -AutoSize | Out-String | Write-Output

[pscustomobject]@{
    'Core, per hour it exists'                          = '{0:N3} {1}' -f $model.CorePerHour, $c
    "One session ($SessionHours h)"                     = '{0:N2} {1}' -f $perSession, $c
    'Persist storage, per month'                        = '{0:N2} {1}' -f $model.PersistPerMonth, $c
    "Month: $SessionsPerMonth sessions + persist"       = '{0:N2} {1}' -f $monthly, $c
    'Month if you never tear core down'                 = '{0:N2} {1}' -f $forgotten, $c
    'Log Analytics worst case per day (at the daily cap)' = '{0:N2} {1} (assumes every GB is paid; the lab normally ingests far less than the cap)' -f $model.LogsUpperBoundPerDay, $c
} | Format-List | Out-String | Write-Output
