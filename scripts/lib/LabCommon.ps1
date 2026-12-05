# Shared helpers for the lab scripts. Dot-source it:  . "$PSScriptRoot/lib/LabCommon.ps1"
# No side effects on load: it only defines functions.

Set-StrictMode -Version Latest

function Get-LabStateInfo {
    <#
    .SYNOPSIS
        Names of the Terraform remote-state resources for a subscription.
    .DESCRIPTION
        Storage account names are global, so the account name carries a suffix derived from
        the subscription ID. Deriving it (instead of choosing or randomizing it) keeps
        Initialize-TfState.ps1 idempotent without needing any state to find its own account.
        Result is 'stp4labtf' + 8 hex characters = 17 characters, inside the 3-24 limit.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')]
        [string] $SubscriptionId
    )

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($SubscriptionId.ToLowerInvariant())
    $hash = [System.Security.Cryptography.SHA256]::HashData($bytes)
    $suffix = ([System.BitConverter]::ToString($hash) -replace '-', '').Substring(0, 8).ToLowerInvariant()

    [pscustomobject]@{
        ResourceGroup  = 'rg-p4lab-tfstate'
        StorageAccount = "stp4labtf$suffix"
        Container      = 'tfstate'
    }
}

function Invoke-Az {
    <#
    .SYNOPSIS
        Runs the Azure CLI and fails loudly. Returns parsed JSON with -Json, otherwise text.
    .DESCRIPTION
        Native commands don't throw in PowerShell, so every az call goes through here:
        a non-zero exit code becomes an exception carrying az's own error message.
        Warnings az writes to stderr are dropped on success.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromRemainingArguments)]
        [string[]] $Arguments,
        [switch] $Json
    )

    $all = & az @Arguments 2>&1
    $exit = $LASTEXITCODE
    $errors = @($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { $_.ToString() })
    $text = (@($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n").Trim()

    if ($exit -ne 0) {
        $detail = if ($errors.Count) { $errors -join "`n" } else { $text }
        throw "az $($Arguments -join ' ') failed (exit $exit): $detail"
    }
    if ($Json) {
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        return $text | ConvertFrom-Json -Depth 20
    }
    return $text
}

function Get-LabRepoRoot {
    [CmdletBinding()]
    param()
    (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
}
