#Requires -Version 7.4
<#
.SYNOPSIS
    Captures a dated snapshot of Azure list prices for every meter this lab can bill.

.DESCRIPTION
    Queries the public Azure Retail Prices API (no sign-in, no subscription access)
    and writes the matching price items, together with the exact filter used for each
    one, to a JSON file. The cost tables in reference/cost-model.md are calculated
    from this file, so every price in the tutorial can be traced to a query and a date.

    Prices are retail (pay-as-you-go) list prices. Your agreement, currency, credits,
    or region can make your real price different. Re-run this script before you trust
    an old snapshot.

.PARAMETER Region
    Azure region name, for example eastus2. Must match the region in terraform/*/lab.tfvars.

.PARAMETER Currency
    ISO currency code supported by the Retail Prices API, for example USD or EUR.

.PARAMETER OutFile
    Where to write the snapshot. Defaults to reference/pricing-snapshot.json.

.PARAMETER AllowEmpty
    Write the snapshot even if some queries return no items. Without this switch the
    script leaves any existing snapshot untouched and exits with code 1, so a typo in
    -Region or a renamed meter can't silently replace good prices with empty ones.

.EXAMPLE
    ./scripts/Update-PricingSnapshot.ps1

.EXAMPLE
    ./scripts/Update-PricingSnapshot.ps1 -Region westeurope -Currency EUR -OutFile ./out/prices-weu.json
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9]+$')]
    [string] $Region = 'eastus2',

    [ValidatePattern('^[A-Z]{3}$')]
    [string] $Currency = 'USD',

    [string] $OutFile = (Join-Path $PSScriptRoot '..' 'reference' 'pricing-snapshot.json'),

    [switch] $AllowEmpty
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$apiBase = 'https://prices.azure.com/api/retail/prices'
$apiVersion = '2023-01-01-preview'

# Each query names one billable thing the lab (or an optional exercise) can create.
# {region} is replaced with -Region. Global = $true means the meter isn't regional.
$queries = @(
    @{ Id = 'vm-linux-b2als-v2';   Use = 'alternative'; Purpose = 'Cheaper Linux size if your subscription has Basv2 quota (Standard_B2als_v2, 4 GiB)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Machines' and armSkuName eq 'Standard_B2als_v2' and skuName eq 'B2als v2' and productName eq 'Virtual Machines Basv2 Series' and priceType eq 'Consumption'" }
    @{ Id = 'vm-linux-b2ats-v2';   Use = 'alternative'; Purpose = 'Smaller Linux agent option (Standard_B2ats_v2, 1 GiB)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Machines' and armSkuName eq 'Standard_B2ats_v2' and skuName eq 'B2ats v2' and productName eq 'Virtual Machines Basv2 Series' and priceType eq 'Consumption'" }
    @{ Id = 'vm-linux-b2s';        Use = 'core';       Purpose = 'Linux VMs: P4 server, Jenkins controller, Linux agent (Standard_B2s, 2 vCPU / 4 GiB)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Machines' and armSkuName eq 'Standard_B2s' and skuName eq 'B2s' and productName eq 'Virtual Machines BS Series' and priceType eq 'Consumption'" }
    @{ Id = 'vm-windows-b2s';      Use = 'optional';   Purpose = 'Windows build agent (Standard_B2s, 4 GiB), includes the Windows license'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Machines' and armSkuName eq 'Standard_B2s' and skuName eq 'B2s' and productName eq 'Virtual Machines BS Series Windows' and priceType eq 'Consumption'" }
    @{ Id = 'vm-windows-b2as-v2';  Use = 'alternative'; Purpose = 'Windows agent on Basv2 if you have the quota (Standard_B2as_v2), includes the license'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Machines' and armSkuName eq 'Standard_B2as_v2' and skuName eq 'B2as v2' and productName eq 'Virtual Machines Basv2 Series Windows' and priceType eq 'Consumption'" }
    @{ Id = 'disk-ssd-e4';         Use = 'core';       Purpose = 'Standard SSD 32 GiB (E4): every OS disk (Linux, and the Windows smalldisk image) and the P4 data disk'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Storage' and productName eq 'Standard SSD Managed Disks' and skuName eq 'E4 LRS' and priceType eq 'Consumption'" }
    @{ Id = 'disk-ssd-e10';        Use = 'alternative'; Purpose = 'Standard SSD 128 GiB (E10): a full-size Windows OS disk, for comparison'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Storage' and productName eq 'Standard SSD Managed Disks' and skuName eq 'E10 LRS' and priceType eq 'Consumption'" }
    @{ Id = 'disk-snapshot';       Use = 'core';       Purpose = 'Managed disk incremental snapshots (backup exercise)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Storage' and productName eq 'Standard SSD Managed Disks' and skuName eq 'Snapshots LRS' and priceType eq 'Consumption'" }
    @{ Id = 'public-ip-standard';  Use = 'core';       Purpose = 'Standard static public IPv4, one per VM (inbound allowlist + explicit outbound)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Network' and productName eq 'IP Addresses' and meterName eq 'Standard IPv4 Static Public IP' and priceType eq 'Consumption'" }
    @{ Id = 'blob-hot-lrs';        Use = 'persist';    Purpose = 'Blob storage Hot LRS: backups, artifacts, build metadata, Terraform state'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Storage' and productName eq 'General Block Blob v2' and skuName eq 'Hot LRS' and priceType eq 'Consumption'" }
    @{ Id = 'key-vault-standard';  Use = 'core';       Purpose = 'Key Vault Standard: secret operations'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Key Vault' and productName eq 'Key Vault' and skuName eq 'Standard' and priceType eq 'Consumption'" }
    @{ Id = 'private-dns-zone';    Use = 'core';       Purpose = 'Azure Private DNS zone and queries (global meter, billing zone 1)'; Global = $true
       Filter = "serviceName eq 'Azure DNS' and skuName eq 'Private' and armRegionName eq 'Zone 1' and priceType eq 'Consumption'" }
    @{ Id = 'log-analytics';       Use = 'core';       Purpose = 'Log Analytics: Analytics Logs ingestion and retention'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Log Analytics' and skuName eq 'Analytics Logs' and priceType eq 'Consumption'" }
    @{ Id = 'egress-internet';     Use = 'core';       Purpose = 'Internet egress (artifact downloads to the workstation)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Bandwidth' and productName eq 'Bandwidth - Routing Preference: Internet' and meterName eq 'Standard Data Transfer Out' and priceType eq 'Consumption'" }
    @{ Id = 'bastion';             Use = 'optional';   Purpose = 'Azure Bastion gateway hours (comparison; Developer SKU has no hourly charge)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Azure Bastion' and priceType eq 'Consumption' and (meterName eq 'Basic Gateway' or meterName eq 'Standard Gateway' or meterName eq 'Premium Gateway')" }
    @{ Id = 'vpn-gateway';         Use = 'comparison'; Purpose = 'Point-to-site VPN gateway (access-option comparison only)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'VPN Gateway' and priceType eq 'Consumption' and (skuName eq 'Basic' or skuName eq 'VpnGw1')" }
    @{ Id = 'defender-servers-p2'; Use = 'optional';   Purpose = 'Defender for Servers Plan 2 (required for just-in-time VM access)'
       Filter = "armRegionName eq '{region}' and productName eq 'Microsoft Defender for Servers' and skuName eq 'Standard P2' and priceType eq 'Consumption'" }
    @{ Id = 'backup-vm';           Use = 'optional';   Purpose = 'Azure Backup protected instance for a VM (optional exercise)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Backup' and meterName eq 'Azure VM Protected Instance' and priceType eq 'Consumption'" }
    @{ Id = 'vnet-peering';        Use = 'optional';   Purpose = 'VNet peering data transfer (optional peering exercise)'
       Filter = "armRegionName eq '{region}' and serviceName eq 'Virtual Network' and contains(productName, 'Peering') and priceType eq 'Consumption'" }
    # NAT Gateway isn't listed here: on 2026-12-05 the Retail Prices API returned no NAT Gateway
    # meters for any filter tried. reference/verified-facts.md links the official pricing page instead.
)

function Get-RetailPriceItem {
    param([Parameter(Mandatory)][string] $Filter)

    $query = 'api-version={0}&currencyCode={1}&$filter={2}' -f $apiVersion, $Currency, [uri]::EscapeDataString($Filter)
    $uri = "${apiBase}?${query}"
    $items = [System.Collections.Generic.List[object]]::new()
    while ($uri) {
        # The API rate-limits (HTTP 429). Invoke-RestMethod retries 4xx/5xx responses itself.
        $page = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec 60 -MaximumRetryCount 6 -RetryIntervalSec 10
        foreach ($item in $page.Items) { $items.Add($item) }
        $uri = $page.NextPageLink
    }
    return , $items
}

$retrievedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$results = foreach ($q in $queries) {
    $filter = $q.Filter.Replace('{region}', $Region)
    Write-Verbose "Querying $($q.Id): $filter"
    $items = Get-RetailPriceItem -Filter $filter
    if ($items.Count -eq 0) {
        Write-Warning "No price items returned for '$($q.Id)' ($($q.Purpose)). Check the filter or the official pricing page."
    }
    [ordered]@{
        id      = $q.Id
        use     = $q.Use
        purpose = $q.Purpose
        global  = [bool]$q['Global']
        filter  = $filter
        items   = @($items | Sort-Object meterName, tierMinimumUnits | ForEach-Object {
            [ordered]@{
                productName        = $_.productName
                skuName            = $_.skuName
                meterName          = $_.meterName
                armSkuName         = $_.armSkuName
                armRegionName      = $_.armRegionName
                unitOfMeasure      = $_.unitOfMeasure
                tierMinimumUnits   = $_.tierMinimumUnits
                retailPrice        = $_.retailPrice
                effectiveStartDate = $_.effectiveStartDate
                meterId            = $_.meterId
            }
        })
    }
}

$snapshot = [ordered]@{
    source       = $apiBase
    apiVersion   = $apiVersion
    retrievedUtc = $retrievedUtc
    region       = $Region
    currency     = $Currency
    note         = 'Retail pay-as-you-go list prices. Your agreement, credits, currency, or region can change the real price. Regenerate with scripts/Update-PricingSnapshot.ps1.'
    queries      = @($results)
}

$empty = @($results | Where-Object { $_.items.Count -eq 0 } | ForEach-Object { $_.id })
if ($empty.Count -gt 0 -and -not $AllowEmpty) {
    Write-Error ("Queries with no price items: {0}. Nothing was written. Fix the filter or region, or re-run with -AllowEmpty to accept the gap." -f ($empty -join ', ')) -ErrorAction Continue
    exit 1
}

$outDir = Split-Path -Parent $OutFile
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$snapshot | ConvertTo-Json -Depth 6 | Set-Content -Path $OutFile -Encoding utf8NoBOM
Write-Output "Wrote $(@($results).Count) queries to $((Resolve-Path $OutFile).Path) (retrieved $retrievedUtc, $Region, $Currency)."
