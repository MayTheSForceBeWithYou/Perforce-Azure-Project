#Requires -Version 7.4
<#
.SYNOPSIS
    Checks that your workstation, sign-in and subscription are ready for the lab.

.DESCRIPTION
    Makes no changes (except with -RegisterProviders). Prints one line per check:
    PASS, WARN (works, but fix it soon) or FAIL (the lab will not work). Exits 1 if
    anything FAILed, so Deploy-Lab.ps1 can stop before spending money.

    Workstation: PowerShell, Azure CLI, Terraform, git, ssh, plus optional tflint,
    PSScriptAnalyzer, Python and your lab SSH key.
    Azure: you're signed in, you hold the roles the lab needs, the resource providers
    are registered, the VM size exists in your region, and your vCPU quota is enough.

.PARAMETER Region
    Azure region the lab will use. Defaults to eastus2. Quotas and VM sizes are per region.

.PARAMETER VmSize
    VM size the lab will use for its Linux VMs. Defaults to Standard_B2s. The quota check
    reads the size's quota family from Azure, so it works for any size.

.PARAMETER IncludeWindowsAgent
    Count the optional Windows build agent (2 more vCPUs) in the quota check.

.PARAMETER SkipAzure
    Only check the workstation. Use it offline or in CI.

.PARAMETER RegisterProviders
    Register any missing resource providers instead of just reporting them. This changes
    your subscription (registration is free and can't be undone with a single command).

.EXAMPLE
    ./scripts/Test-Preflight.ps1

.EXAMPLE
    ./scripts/Test-Preflight.ps1 -Region westus3 -IncludeWindowsAgent
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive, colored PASS/WARN/FAIL report for a person at a terminal.')]
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9]+$')]
    [string] $Region = 'eastus2',

    [ValidatePattern('^Standard_[A-Za-z0-9_]+$')]
    [string] $VmSize = 'Standard_B2s',

    [switch] $IncludeWindowsAgent,
    [switch] $SkipAzure,
    [switch] $RegisterProviders
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$script:results = [System.Collections.Generic.List[object]]::new()
function Add-Check {
    param(
        [Parameter(Mandatory)][ValidateSet('PASS', 'WARN', 'FAIL')][string] $Status,
        [Parameter(Mandatory)][string] $Name,
        [string] $Detail = '',
        [string] $Fix = ''
    )
    $script:results.Add([pscustomobject]@{ Status = $Status; Name = $Name; Detail = $Detail; Fix = $Fix })
}

function Get-ToolVersion {
    # Returns [version] or $null. $Pattern's first capture group is the version text.
    param([string] $Command, [string[]] $Arguments, [string] $Pattern)
    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) { return $null }
    $out = & $Command @Arguments 2>&1 | Out-String
    if ($out -match $Pattern) { return [version]$Matches[1] }
    return $null
}

function Test-ToolVersion {
    param(
        [string] $Name, [string] $Command, [string[]] $Arguments, [string] $Pattern,
        [version] $Minimum, [version] $LessThan, [bool] $Required, [string] $Fix
    )
    $v = Get-ToolVersion -Command $Command -Arguments $Arguments -Pattern $Pattern
    $missing = if ($Required) { 'FAIL' } else { 'WARN' }
    if (-not $v) { Add-Check $missing $Name 'not found' $Fix; return }
    if ($v -lt $Minimum -or ($LessThan -and $v -ge $LessThan)) {
        $want = if ($LessThan) { ">= $Minimum and < $LessThan" } else { ">= $Minimum" }
        Add-Check $missing $Name "found $v, need $want" $Fix
        return
    }
    Add-Check 'PASS' $Name "$v"
}

# ---- Workstation -----------------------------------------------------------------------------

if ($PSVersionTable.PSVersion -ge [version]'7.4') {
    Add-Check PASS 'PowerShell' "$($PSVersionTable.PSVersion)"
} else {
    Add-Check FAIL 'PowerShell' "found $($PSVersionTable.PSVersion), need >= 7.4" 'winget install Microsoft.PowerShell'
}

Test-ToolVersion 'Azure CLI' 'az' @('version', '--output', 'json') '"azure-cli":\s*"(\d+\.\d+\.\d+)"' ([version]'2.91.0') $null $true 'winget upgrade Microsoft.AzureCLI'
Test-ToolVersion 'Terraform' 'terraform' @('version') 'Terraform v(\d+\.\d+\.\d+)' ([version]'1.17.0') ([version]'2.0.0') $true 'choco upgrade terraform   (or install from https://developer.hashicorp.com/terraform/install)'
Test-ToolVersion 'Git' 'git' @('--version') 'git version (\d+\.\d+\.\d+)' ([version]'2.40.0') $null $true 'winget install Git.Git'
Test-ToolVersion 'tflint (optional)' 'tflint' @('--version') 'TFLint version (\d+\.\d+\.\d+)' ([version]'0.66.0') $null $false 'winget install TerraformLinters.tflint'
Test-ToolVersion 'Python (optional, runs the sample game tests locally)' 'python' @('--version') 'Python (\d+\.\d+\.\d+)' ([version]'3.10.0') $null $false 'winget install Python.Python.3.13'

if (Get-Command ssh -ErrorAction SilentlyContinue) { Add-Check PASS 'OpenSSH client' } else {
    Add-Check FAIL 'OpenSSH client' 'ssh not found' 'Settings > Optional features > OpenSSH Client'
}

$analyzer = Get-Module -ListAvailable PSScriptAnalyzer | Sort-Object Version -Descending | Select-Object -First 1
if ($analyzer) { Add-Check PASS 'PSScriptAnalyzer (optional)' "$($analyzer.Version)" } else {
    Add-Check WARN 'PSScriptAnalyzer (optional)' 'not found' 'Install-Module PSScriptAnalyzer -Scope CurrentUser'
}

$sshKey = Join-Path $HOME '.ssh' 'p4lab_ed25519.pub'
if (Test-Path $sshKey) { Add-Check PASS 'Lab SSH key' $sshKey } else {
    Add-Check WARN 'Lab SSH key' "$sshKey not found. Needed from phase 5." "ssh-keygen -t ed25519 -f `"$HOME/.ssh/p4lab_ed25519`" -C p4lab   (use a passphrase)"
}

# ---- Azure -----------------------------------------------------------------------------------

if ($SkipAzure) {
    Add-Check WARN 'Azure checks' 'skipped (-SkipAzure)'
} elseif (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    Add-Check FAIL 'Azure checks' 'skipped: the Azure CLI is missing'
} else {
    # Resource Graph searches the whole subscription at once; the teardown check uses it.
    $null = & az extension show --name resource-graph --output none 2>&1
    if ($LASTEXITCODE -eq 0) { Add-Check PASS 'Azure CLI extension resource-graph' }
    else { Add-Check FAIL 'Azure CLI extension resource-graph' 'not installed (Test-NoBillableResources.ps1 needs it)' 'az extension add --name resource-graph' }

    $account = $null
    try { $account = Invoke-Az account show --output json -Json } catch {
        Add-Check FAIL 'Azure sign-in' 'not signed in' "az login   then   az account set --subscription '<name>'"
    }

    if ($account) {
        Add-Check PASS 'Azure sign-in' "$($account.user.name) -> subscription '$($account.name)'"
        if ($account.state -ne 'Enabled') { Add-Check FAIL 'Subscription state' $account.state 'Use an enabled subscription' }

        # Roles. Deploying creates policy and role assignments, which needs Owner,
        # or Contributor plus User Access Administrator.
        try {
            # Look up by object id: a personal (Microsoft) account's sign-in name isn't resolvable in the directory.
            $me = Invoke-Az ad signed-in-user show --query id --output tsv
            $roles = @(Invoke-Az role assignment list --assignee $me --scope "/subscriptions/$($account.id)" --include-inherited --include-groups `
                    --query '[].roleDefinitionName' --output json -Json)
            $roles = @($roles | Sort-Object -Unique)
            if ($roles -contains 'Owner' -or ($roles -contains 'Contributor' -and $roles -contains 'User Access Administrator')) {
                Add-Check PASS 'Roles on the subscription' ($roles -join ', ')
            } else {
                $shown = if ($roles.Count) { $roles -join ', ' } else { 'none found' }
                Add-Check FAIL 'Roles on the subscription' "have: $shown. Need Owner (or Contributor + User Access Administrator)." 'Use a subscription you own'
            }
        } catch {
            Add-Check WARN 'Roles on the subscription' "couldn't list role assignments: $($_.Exception.Message)" 'Confirm you are Owner: az role assignment list --assignee <you> --all'
        }

        # Resource providers. azurerm 5 no longer registers them for you.
        $providers = @(
            'Microsoft.Authorization', 'Microsoft.Compute', 'Microsoft.Consumption', 'Microsoft.DevTestLab',
            'Microsoft.Insights', 'Microsoft.KeyVault', 'Microsoft.ManagedIdentity', 'Microsoft.Network',
            'Microsoft.OperationalInsights', 'Microsoft.PolicyInsights', 'Microsoft.Resources',
            'Microsoft.Storage', 'Microsoft.AlertsManagement'
        )
        try {
            $registered = @(Invoke-Az provider list --query "[?registrationState=='Registered'].namespace" --output json -Json)
            $missing = @($providers | Where-Object { $registered -notcontains $_ })
            if ($missing.Count -eq 0) {
                Add-Check PASS 'Resource providers' "all $($providers.Count) registered"
            } elseif ($RegisterProviders) {
                foreach ($p in $missing) { Invoke-Az provider register --namespace $p --output none | Out-Null }
                Add-Check WARN 'Resource providers' "registering: $($missing -join ', '). Registration takes a few minutes; run this again."
            } else {
                $cmd = ($missing | ForEach-Object { "az provider register --namespace $_" }) -join '; '
                Add-Check FAIL 'Resource providers' "not registered: $($missing -join ', ')" "$cmd   (or rerun with -RegisterProviders)"
            }
        } catch {
            Add-Check WARN 'Resource providers' "couldn't list providers: $($_.Exception.Message)"
        }

        # VM size available in this region and not restricted for this subscription.
        $size = $VmSize
        $family = $null
        try {
            $skus = @(Invoke-Az vm list-skus --location $Region --size $size --resource-type virtualMachines --output json -Json)
            if ($skus.Count -eq 0) {
                Add-Check FAIL "VM size $size in $Region" 'not offered in this region' 'Pick another region with -Region, or another size'
            } else {
                $blocked = @($skus | Where-Object { $_.restrictions -and @($_.restrictions | Where-Object { $_.type -eq 'Location' }).Count })
                if ($blocked.Count -gt 0) {
                    Add-Check FAIL "VM size $size in $Region" 'restricted for this subscription' 'Request access, or pick another region'
                } else {
                    $family = $skus[0].family
                    Add-Check PASS "VM size $size in $Region" "available (quota family: $family)"
                }
            }
        } catch {
            Add-Check WARN "VM size $size in $Region" "couldn't query: $($_.Exception.Message)"
        }

        # vCPU quota (the size's own family, and the regional total): three 2-vCPU Linux VMs (+ one 2-vCPU Windows agent if requested).
        $needed = if ($IncludeWindowsAgent) { 8 } else { 6 }
        try {
            $usage = @(Invoke-Az vm list-usage --location $Region --output json -Json)
            foreach ($row in @(
                    @{ Label = 'Total Regional vCPUs'; Match = { $_.name.value -eq 'cores' } },
                    @{ Label = "$family vCPUs"; Match = { $family -and $_.name.value -eq $family } })) {
                $u = $usage | Where-Object $row.Match | Select-Object -First 1
                if (-not $u) { Add-Check WARN "Quota: $($row.Label) in $Region" 'not listed'; continue }
                $free = [int]$u.limit - [int]$u.currentValue
                if ($free -ge $needed) {
                    Add-Check PASS "Quota: $($row.Label) in $Region" "$free free of $($u.limit), need $needed"
                } else {
                    Add-Check FAIL "Quota: $($row.Label) in $Region" "$free free of $($u.limit), need $needed" 'Request a quota increase in the portal (Quotas), or use another region'
                }
            }
        } catch {
            Add-Check WARN "Quota in $Region" "couldn't query: $($_.Exception.Message)"
        }
    }
}

# ---- Report ----------------------------------------------------------------------------------

foreach ($r in $script:results) {
    $color = switch ($r.Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } default { 'Red' } }
    $line = '{0,-4}  {1}' -f $r.Status, $r.Name
    if ($r.Detail) { $line += "  ($($r.Detail))" }
    Write-Host $line -ForegroundColor $color
    if ($r.Fix -and $r.Status -ne 'PASS') { Write-Host "      fix: $($r.Fix)" -ForegroundColor DarkGray }
}

$fails = @($script:results | Where-Object Status -eq 'FAIL').Count
$warns = @($script:results | Where-Object Status -eq 'WARN').Count
Write-Host ''
Write-Host "$fails failed, $warns warnings, $(@($script:results | Where-Object Status -eq 'PASS').Count) passed."
if ($fails -gt 0) { exit 1 }
