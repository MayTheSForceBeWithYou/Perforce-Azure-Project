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

    [pscustomobject]@{
        ResourceGroup  = 'rg-p4lab-tfstate'
        StorageAccount = "stp4labtf$(Get-LabSuffix -SubscriptionId $SubscriptionId)"
        Container      = 'tfstate'
    }
}

function Get-LabSuffix {
    <#
    .SYNOPSIS
        The 8 hex characters that make the lab's global names unique: the first 8 of
        SHA-256(lowercase subscription id). Terraform uses the same rule:
        substr(sha256(lower(subscription_id)), 0, 8).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')]
        [string] $SubscriptionId
    )
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($SubscriptionId.ToLowerInvariant())
    $hash = [System.Security.Cryptography.SHA256]::HashData($bytes)
    ([System.BitConverter]::ToString($hash) -replace '-', '').Substring(0, 8).ToLowerInvariant()
}

function Get-LabResourceName {
    <#
    .SYNOPSIS
        Names of the lab's Azure resources, computed the same way the Terraform stacks name them.
    .DESCRIPTION
        The scripts find resources by these names instead of reading Terraform outputs, so they
        still work when a stack's state is gone (half-finished teardown, deleted state account).
        If you rename something in terraform/, change it here too: tests/Scripts.Tests.ps1
        checks the two agree.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')]
        [string] $SubscriptionId,

        [ValidatePattern('^[a-z0-9]{2,6}$')]
        [string] $Environment = 'lab'
    )
    $suffix = Get-LabSuffix -SubscriptionId $SubscriptionId
    [pscustomobject]@{
        Suffix               = $suffix
        StateResourceGroup   = 'rg-p4lab-tfstate'
        PersistResourceGroup = "rg-p4lab-persist-$Environment"
        CoreResourceGroup    = "rg-p4lab-core-$Environment"
        StorageAccount       = "stp4lab$Environment$suffix"
        KeyVault             = "kv-p4lab-$Environment-$suffix"
        NetworkSecurityGroup = @{ p4 = 'nsg-p4lab-p4'; build = 'nsg-p4lab-build' }
        StorageLock          = 'lock-p4lab-persist-storage'
        LogAnalytics         = "log-p4lab-$Environment"
        Vm                   = [ordered]@{ p4 = 'vm-p4-01'; jenkins = 'vm-jenkins-01'; agent = 'vm-agent-lx-01'; agent_windows = 'vm-agent-win-01' }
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

function Get-LabAzureContext {
    <#
    .SYNOPSIS
        The signed-in subscription plus every lab resource name for it. Throws a clear
        message when you aren't signed in.
    #>
    [CmdletBinding()]
    param([ValidatePattern('^[a-z0-9]{2,6}$')][string] $Environment = 'lab')
    try { $account = Invoke-Az account show --output json -Json }
    catch { throw "Not signed in to Azure. Run 'az login', then 'az account set --subscription <name>'. ($_)" }
    [pscustomobject]@{
        Account = $account
        Names   = Get-LabResourceName -SubscriptionId $account.id -Environment $Environment
    }
}

function Get-LabRepoRoot {
    [CmdletBinding()]
    param()
    (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
}

# ---- Terraform -----------------------------------------------------------------------------

function Invoke-LabTerraform {
    <#
    .SYNOPSIS
        Runs terraform in one stack folder, shows its output, and throws on failure.
    .PARAMETER AllowedExitCodes
        Exit codes that aren't failures. `plan -detailed-exitcode` exits 2 for "changes present".
    .OUTPUTS
        The exit code.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $StackPath,
        [Parameter(Mandatory)][string[]] $Arguments,
        [int[]] $AllowedExitCodes = @(0)
    )
    & terraform "-chdir=$StackPath" @Arguments | Out-Host
    $exit = $LASTEXITCODE
    if ($exit -notin $AllowedExitCodes) {
        throw "terraform $($Arguments[0]) failed in $StackPath (exit $exit). Read the error above."
    }
    $exit
}

function Initialize-LabStack {
    <#
    .SYNOPSIS
        terraform init against the remote state written by Initialize-TfState.ps1.
        -reconfigure makes it safe after the state account was deleted and recreated.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string] $StackPath)
    $backend = Join-Path (Split-Path -Parent $StackPath) '.state-backend.hcl'
    if (-not (Test-Path $backend)) {
        throw "No remote state settings at $backend. Run scripts/Initialize-TfState.ps1 first."
    }
    Invoke-LabTerraform -StackPath $StackPath -Arguments 'init', '-input=false', '-reconfigure', "-backend-config=$backend" | Out-Null
}

function Invoke-LabStackApply {
    <#
    .SYNOPSIS
        Plan, confirm, apply, then prove idempotency: a second plan must show no changes.
    .DESCRIPTION
        The saved plan (tfplan) is applied exactly as you reviewed it and deleted afterwards,
        because plan files can hold sensitive values. -WhatIf stops after the plan.
        -Confirm:$false applies without asking.
    .OUTPUTS
        'NoChanges', 'Applied' or 'Skipped'.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)][string] $StackPath,
        [string[]] $ExtraArguments = @()
    )
    $name = Split-Path -Leaf $StackPath
    $varArgs = @('-input=false', '-var-file=lab.tfvars') + $ExtraArguments

    Invoke-LabTerraform -StackPath $StackPath -Arguments 'fmt', '-check', '-diff' | Out-Null
    Invoke-LabTerraform -StackPath $StackPath -Arguments 'validate', '-no-color' | Out-Null

    $planFile = 'tfplan'
    try {
        $exit = Invoke-LabTerraform -StackPath $StackPath -Arguments (@('plan') + $varArgs + "-out=$planFile", '-detailed-exitcode') -AllowedExitCodes 0, 2
        if ($exit -eq 0) {
            Write-Information "[$name] No changes. Infrastructure matches the configuration." -InformationAction Continue
            return 'NoChanges'
        }
        if (-not $PSCmdlet.ShouldProcess("stack '$name'", 'terraform apply the plan shown above')) {
            return 'Skipped'
        }
        Invoke-LabTerraform -StackPath $StackPath -Arguments 'apply', '-input=false', $planFile | Out-Null
    } finally {
        Remove-Item -LiteralPath (Join-Path $StackPath $planFile) -ErrorAction SilentlyContinue
    }

    # Idempotency: the same configuration applied twice must change nothing the second time.
    $again = Invoke-LabTerraform -StackPath $StackPath -Arguments (@('plan') + $varArgs + '-detailed-exitcode') -AllowedExitCodes 0, 2
    if ($again -ne 0) {
        throw "[$name] A second plan still shows changes right after apply, so the configuration isn't idempotent. The diff above shows which attribute keeps changing."
    }
    'Applied'
}

function Invoke-LabStackDestroy {
    <#
    .SYNOPSIS
        Plan a destroy, confirm, apply it. Same plan-file discipline as Invoke-LabStackApply.
    .OUTPUTS
        'NothingToDestroy', 'Destroyed' or 'Skipped'.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([Parameter(Mandatory)][string] $StackPath)
    $name = Split-Path -Leaf $StackPath
    $planFile = 'tfdestroy.tfplan'
    try {
        $exit = Invoke-LabTerraform -StackPath $StackPath -Arguments 'plan', '-destroy', '-input=false', '-var-file=lab.tfvars', "-out=$planFile", '-detailed-exitcode' -AllowedExitCodes 0, 2
        if ($exit -eq 0) { return 'NothingToDestroy' }
        if (-not $PSCmdlet.ShouldProcess("stack '$name'", 'terraform destroy everything listed above')) { return 'Skipped' }
        Invoke-LabTerraform -StackPath $StackPath -Arguments 'apply', '-input=false', $planFile | Out-Null
        'Destroyed'
    } finally {
        Remove-Item -LiteralPath (Join-Path $StackPath $planFile) -ErrorAction SilentlyContinue
    }
}

# ---- Personal values in local.auto.tfvars --------------------------------------------------

function Get-LabTfvarsValue {
    <# Reads one string variable from a .tfvars file. Returns $null if the file or line is missing. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string] $Path, [Parameter(Mandatory)][string] $Name)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match "^\s*$([regex]::Escape($Name))\s*=\s*""((?:[^""\\]|\\.)*)""") {
            return ($Matches[1] -replace '\\"', '"' -replace '\\\\', '\')
        }
    }
    $null
}

function Set-LabTfvarsValue {
    <#
    .SYNOPSIS
        Sets one string variable in a .tfvars file: replaces its line, or appends one.
        Creates the file if needed. Other lines (and comments) are kept as they are.
    .OUTPUTS
        $true if the file changed.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][ValidatePattern('^[a-z_][a-z0-9_]*$')][string] $Name,
        [Parameter(Mandatory)][AllowEmptyString()][string] $Value
    )
    if ($Value -match '[\r\n]') { throw "$Name can't contain a line break." }
    $escaped = $Value.Replace('\', '\\').Replace('"', '\"').Replace('${', '$${').Replace('%{', '%%{')
    $newLine = "$Name = ""$escaped"""
    $lines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $Path) { $lines.AddRange([string[]]@(Get-Content -LiteralPath $Path)) }
    else { $lines.Add('# Your personal values. Gitignored. Written by the lab scripts; safe to edit by hand.') }

    $pattern = "^\s*$([regex]::Escape($Name))\s*="
    $index = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $pattern) { $index = $i; break } }
    if ($index -ge 0) {
        if ($lines[$index] -eq $newLine) { return $false }
        $lines[$index] = $newLine
    } else {
        $lines.Add($newLine)
    }
    if ($PSCmdlet.ShouldProcess($Path, "Set $Name")) {
        Set-Content -LiteralPath $Path -Value $lines -Encoding utf8NoBOM
        return $true
    }
    $false
}

function Get-LabWorkstationIp {
    <#
    .SYNOPSIS
        Your workstation's public IPv4 address, as Azure sees it.
    .DESCRIPTION
        Asks a public "what is my IP" service. Nothing is sent except the request itself.
        If you're behind a VPN or a proxy, this is the VPN's or proxy's address, which is
        also what Azure will see, so it's the right one for the NSG rule.
    #>
    [CmdletBinding()]
    param([string] $Uri = 'https://api.ipify.org')
    $ip = (Invoke-RestMethod -Uri $Uri -TimeoutSec 15 -MaximumRetryCount 2 -RetryIntervalSec 2).ToString().Trim()
    $parsed = $null
    if (-not [System.Net.IPAddress]::TryParse($ip, [ref]$parsed) -or $parsed.AddressFamily -ne 'InterNetwork') {
        throw "$Uri returned '$ip', which isn't an IPv4 address. Pass -WorkstationIp yourself."
    }
    $ip
}

# ---- Secrets -------------------------------------------------------------------------------

function Get-LabSecretCatalog {
    <#
    .SYNOPSIS
        Every secret the lab keeps in Key Vault: its name, what kind of value, and who uses it.
    .DESCRIPTION
        Two lab credentials are deliberately not here:
          - the Windows agent's local administrator password, which Terraform generates
            (Windows VMs require one at creation; see terraform/core/vms.tf)
          - jenkins-p4-trigger-token, the API token the P4 trigger uses: only Jenkins can
            create it, so Invoke-Configure.ps1 stores it (config/jenkins/new-trigger-token.sh)
    #>
    [CmdletBinding()]
    param()
    @(
        [pscustomobject]@{ Name = 'p4-admin-password'; Kind = 'Password'; UsedBy = 'P4 super user p4admin (you)'; ApplyWith = 'P4 server, by hand: p4 -u p4admin passwd (old password, then the new one twice)' }
        [pscustomobject]@{ Name = 'p4-svc-jenkins-password'; Kind = 'Password'; UsedBy = 'P4 user svc-jenkins (Jenkins syncs with it)'; ApplyWith = 'P4 VM: sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh svc-jenkins; then Jenkins VM: sudo systemctl restart jenkins (it reads secrets at start)' }
        [pscustomobject]@{ Name = 'p4-op-backup-password'; Kind = 'Password'; UsedBy = 'P4 operator user op-backup (checkpoints, journal rotation)'; ApplyWith = 'P4 VM: sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh op-backup' }
        [pscustomobject]@{ Name = 'p4-dev1-password'; Kind = 'Password'; UsedBy = 'P4 user dev1 (sample programmer)'; ApplyWith = 'P4 VM: sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh dev1' }
        [pscustomobject]@{ Name = 'p4-artist1-password'; Kind = 'Password'; UsedBy = 'P4 user artist1 (sample artist)'; ApplyWith = 'P4 VM: sudo /opt/p4lab/config/p4/admin/rotate-p4-password.sh artist1' }
        [pscustomobject]@{ Name = 'jenkins-admin-password'; Kind = 'Password'; UsedBy = 'Jenkins admin user (configuration as code reads it from Key Vault)'; ApplyWith = 'Jenkins VM: sudo systemctl restart jenkins (fetch-secrets.sh reads the new value at start)' }
        [pscustomobject]@{ Name = 'jenkins-agent-ssh-key'; Kind = 'SshKey'; UsedBy = 'Jenkins controller -> Linux agent SSH launcher (public half: jenkins-agent-ssh-pubkey)'; ApplyWith = 'scripts/Invoke-Configure.ps1 -Role agents, jenkins (new public key on the agents, controller restarted)' }
    )
}

function New-LabPassword {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates a value in memory; changes nothing.')]
    <#
    .SYNOPSIS
        A random password from the operating system's cryptographic random number generator.
    .DESCRIPTION
        Letters, digits and - _ . ~ only, so it survives shells, URLs and config files without
        escaping. At least one upper, lower and digit, which satisfies P4's password strength
        rule (security level 3). 24 characters from 66 symbols is about 145 bits.
        Returned as a SecureString: it isn't printed by accident and stays out of transcripts.
    #>
    [CmdletBinding()]
    [OutputType([securestring])]
    param([ValidateRange(16, 128)][int] $Length = 24)
    $upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'; $lower = 'abcdefghijklmnopqrstuvwxyz'; $digit = '0123456789'
    $alphabet = $upper + $lower + $digit + '-_.~'
    while ($true) {
        $chars = [char[]]::new($Length)
        for ($i = 0; $i -lt $Length; $i++) {
            $chars[$i] = $alphabet[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($alphabet.Length)]
        }
        if (($chars | Where-Object { $upper.Contains($_) }) -and ($chars | Where-Object { $lower.Contains($_) }) -and
            ($chars | Where-Object { $digit.Contains($_) })) {
            $secure = [securestring]::new()
            foreach ($c in $chars) { $secure.AppendChar($c) }
            [Array]::Clear($chars, 0, $chars.Length)
            $secure.MakeReadOnly()
            return $secure
        }
    }
}

function Get-LabKeyVaultSecretName {
    <# Names of the secrets in a vault. Lists names only: no secret value leaves the vault. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string] $VaultName)
    @(Invoke-Az keyvault secret list --vault-name $VaultName --query '[].name' --output json -Json)
}

function Set-LabKeyVaultSecret {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Wraps the access token az returns so Invoke-RestMethod -Token accepts it.')]
    <#
    .SYNOPSIS
        Writes a secret version straight to Key Vault's REST API.
    .DESCRIPTION
        The Azure CLI's set command takes the value as an argument (visible to other
        processes on this machine) or as a file (on disk). This sends it in the body of an
        HTTPS request instead, with a token from your az login. The value is never printed,
        and the response (which echoes the value) is discarded except for the version id.
        Needs the Key Vault Secrets Officer role, which the core stack grants you.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string] $VaultName,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-zA-Z-]{1,127}$')][string] $Name,
        [Parameter(Mandatory)][securestring] $Value,
        [string] $ContentType = 'text/plain'
    )
    if (-not $PSCmdlet.ShouldProcess("$VaultName/$Name", 'Write a new secret version')) { return }
    $vaultUri = Invoke-Az keyvault show --name $VaultName --query properties.vaultUri --output tsv
    $token = ConvertTo-SecureString -AsPlainText -Force (Invoke-Az account get-access-token --resource https://vault.azure.net --query accessToken --output tsv)
    $body = @{
        value       = [System.Net.NetworkCredential]::new('', $Value).Password
        contentType = $ContentType
        tags        = @{ managed_by = 'lab-scripts' }
    } | ConvertTo-Json -Compress
    $response = Invoke-RestMethod -Method Put -Uri "$($vaultUri.TrimEnd('/'))/secrets/$($Name)?api-version=7.4" `
        -Authentication Bearer -Token $token -ContentType 'application/json' -Body $body
    $body = $null
    [pscustomobject]@{ Name = $Name; Version = ($response.id -split '/')[-1] }
}

function Get-LabKeyVaultSecretValue {
    <#
    .SYNOPSIS
        Reads a secret's current value from Key Vault's REST API, as a SecureString.
    .DESCRIPTION
        For values the scripts must pass on (the agent's PUBLIC key, which isn't secret, or a
        token checked for existence). Like Set-LabKeyVaultSecret, the value never appears on a
        command line or the console. Returns $null if the secret doesn't exist.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Wraps values returned by Key Vault so callers get a SecureString.')]
    [CmdletBinding()]
    [OutputType([securestring])]
    param(
        [Parameter(Mandatory)][string] $VaultName,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-zA-Z-]{1,127}$')][string] $Name
    )
    $vaultUri = Invoke-Az keyvault show --name $VaultName --query properties.vaultUri --output tsv
    $token = ConvertTo-SecureString -AsPlainText -Force (Invoke-Az account get-access-token --resource https://vault.azure.net --query accessToken --output tsv)
    try {
        $response = Invoke-RestMethod -Method Get -Uri "$($vaultUri.TrimEnd('/'))/secrets/$($Name)?api-version=7.4" -Authentication Bearer -Token $token
    } catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return $null }
        throw
    }
    ConvertTo-SecureString -AsPlainText -Force $response.value
}

function New-LabSecretValue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates values in memory; changes nothing.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Wraps freshly generated key text that only exists in memory.')]
    <#
    .SYNOPSIS
        Generates the value(s) for one catalog entry. Returns name -> @{ Value; ContentType }.
    .DESCRIPTION
        SSH keys come from ssh-keygen, which can only write files: it writes into a new
        folder in your user temp directory, the key is read into memory, and the folder is
        deleted in all cases. That is the only moment a lab secret touches your disk.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Entry)
    switch ($Entry.Kind) {
        'Password' { return @{ $Entry.Name = @{ Value = New-LabPassword; ContentType = 'text/plain' } } }
        'SshKey' {
            $dir = Join-Path ([System.IO.Path]::GetTempPath()) "p4lab-$([guid]::NewGuid().ToString('N'))"
            New-Item -ItemType Directory -Path $dir | Out-Null
            try {
                $keyPath = Join-Path $dir 'key'
                & ssh-keygen -q -t ed25519 -N '' -C "$($Entry.Name)@p4lab" -f $keyPath | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "ssh-keygen failed (exit $LASTEXITCODE)." }
                $private = ConvertTo-SecureString -AsPlainText -Force ((Get-Content -LiteralPath $keyPath -Raw) -replace "`r`n", "`n")
                $public = ConvertTo-SecureString -AsPlainText -Force (Get-Content -LiteralPath "$keyPath.pub" -Raw).Trim()
                return @{
                    $Entry.Name              = @{ Value = $private; ContentType = 'application/x-openssh-private-key' }
                    "$($Entry.Name -replace '-key$', '-pubkey')" = @{ Value = $public; ContentType = 'text/plain' }
                }
            } finally {
                Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        default { throw "Unknown secret kind '$($Entry.Kind)'." }
    }
}

# ---- Exposure rules ------------------------------------------------------------------------

function Test-LabPrivateAddress {
    <# True for RFC 1918 private IPv4 prefixes. #>
    param([Parameter(Mandatory)][string] $Prefix)
    $ip = ($Prefix -split '/')[0]
    $parsed = $null
    if (-not [System.Net.IPAddress]::TryParse($ip, [ref]$parsed)) { return $false }
    $b = $parsed.GetAddressBytes()
    ($b[0] -eq 10) -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168)
}

function Get-LabNsgRuleFinding {
    <#
    .SYNOPSIS
        Judges one NSG rule (as returned by `az network nsg show`) against the lab's exposure
        policy. Returns nothing if the rule is fine, otherwise one finding per problem.
    .DESCRIPTION
        Policy: an inbound Allow rule may come from
          - an application security group, the VirtualNetwork tag or a private address, or
          - a single public address (/32), which must be on the allowed list (your workstation)
        and nothing public may ever reach port 8080 (Jenkins' web UI goes through SSH).
        Everything else (Any, *, Internet, 0.0.0.0/0, a public range wider than /32,
        an unknown address) is a finding.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Rule,
        [string] $NsgName = '',
        [string[]] $AllowedPublicIp = @()
    )
    if ($Rule.direction -ne 'Inbound' -or $Rule.access -ne 'Allow') { return }

    $sources = @(@($Rule.sourceAddressPrefix) + @($Rule.sourceAddressPrefixes) | Where-Object { $_ })
    $ports = @(@($Rule.destinationPortRange) + @($Rule.destinationPortRanges) | Where-Object { $_ })
    $hasAsg = @($Rule.sourceApplicationSecurityGroups | Where-Object { $_ }).Count -gt 0
    if (-not $sources -and $hasAsg) { return }

    $touches8080 = $false
    foreach ($p in $ports) {
        if ($p -eq '*') { $touches8080 = $true; continue }
        $lo, $hi = $p -split '-', 2
        if (-not $hi) { $hi = $lo }
        if ([int]$lo -le 8080 -and [int]$hi -ge 8080) { $touches8080 = $true }
    }

    foreach ($s in $sources) {
        $problem = $null
        if ($s -in '*', 'Any', 'Internet', '0.0.0.0/0', '0.0.0.0') { $problem = "open to the whole internet (source '$s')" }
        elseif ($s -eq 'VirtualNetwork' -or $s -eq 'AzureLoadBalancer' -or (Test-LabPrivateAddress $s)) { continue }
        elseif ($s -match '^\d+\.\d+\.\d+\.\d+(/32)?$') {
            $ip = $s -replace '/32$', ''
            if ($touches8080) { $problem = "public address $s can reach port 8080 (Jenkins is SSH-tunnel only)" }
            elseif ($ip -notin $AllowedPublicIp) { $problem = "public address $s isn't your workstation ($($AllowedPublicIp -join ', '))" }
        }
        elseif ($s -match '^\d+\.\d+\.\d+\.\d+/\d+$') { $problem = "public range $s is wider than one address" }
        else { $problem = "source '$s' is a service tag or value the lab doesn't use" }

        if ($problem) {
            [pscustomobject]@{ Nsg = $NsgName; Rule = $Rule.name; Priority = $Rule.priority; Ports = ($ports -join ','); Problem = $problem }
        }
    }
}

# ---- Cost model ----------------------------------------------------------------------------

function Get-LabVmPrice {
    <# Hourly price of a VM size from the snapshot. Windows prices include the license. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Snapshot, [Parameter(Mandatory)][string] $VmSize, [switch] $Windows)
    $items = @($Snapshot.queries.items | Where-Object {
            $_.armSkuName -eq $VmSize -and $_.unitOfMeasure -eq '1 Hour' -and
            (($_.productName -like '*Windows*') -eq [bool]$Windows) -and $_.meterName -notlike '*Spot*' -and $_.meterName -notlike '*Low Priority*'
        })
    if (-not $items) {
        $os = if ($Windows) { 'Windows' } else { 'Linux' }
        throw "The pricing snapshot has no $os price for $VmSize. Add a query for it to scripts/Update-PricingSnapshot.ps1 and run it."
    }
    [pscustomobject]@{ Price = [double]($items | Sort-Object { [double]$_.retailPrice } -Descending | Select-Object -First 1).retailPrice; Unit = '1 Hour' }
}

function Get-LabSnapshotPrice {
    <#
    .SYNOPSIS
        One unit price from reference/pricing-snapshot.json: the first priced tier of the
        named meter (a free first tier, like Log Analytics' 5 GB, is skipped); if several
        items share that tier, the highest price (conservative).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Snapshot,
        [Parameter(Mandatory)][string] $Id,
        [Parameter(Mandatory)][string] $Meter
    )
    $query = @($Snapshot.queries | Where-Object id -EQ $Id)
    if (-not $query) { throw "The pricing snapshot has no query '$Id'. Run scripts/Update-PricingSnapshot.ps1." }
    $items = @($query[0].items | Where-Object { $_.meterName -eq $Meter -and [double]$_.retailPrice -gt 0 })
    if (-not $items) { throw "No priced '$Meter' meter in snapshot query '$Id'." }
    $best = $items | Sort-Object { [double]$_.tierMinimumUnits }, @{ Expression = { [double]$_.retailPrice }; Descending = $true } | Select-Object -First 1
    [pscustomobject]@{ Price = [double]$best.retailPrice; Unit = $best.unitOfMeasure }
}

function Get-LabCostModel {
    <#
    .SYNOPSIS
        Line items for what the lab bills, from the pricing snapshot. Pure: no Azure calls.
    .DESCRIPTION
        Core resources exist only during a session (Remove-Lab -Mode Session deletes them),
        so they're priced per session hour. Disk and DNS zone prices are monthly; they're
        prorated to hours (730 per month), which is how Azure bills disks that exist for
        part of a month. Persist storage is billed all month.

        Left out, and why:
          - Disk "Mount" and "Operations" meters (meaning of Mount unverified; operations
            are a fraction of a cent at lab volume)
          - Key Vault operations (a few hundred per session: well under a cent)
          - Internet egress (the price list's first 100 GB tier is $0; the lab moves megabytes)
          - Log Analytics: shown as a separate upper bound, because the daily cap stops
            ingestion at log_daily_cap_gb, and actual use is usually far below it
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Snapshot,
        [string] $VmSize = 'Standard_B2s',
        [string] $WindowsVmSize = 'Standard_B2s',
        [ValidateRange(1, 10)][int] $LinuxVmCount = 3,
        [switch] $IncludeWindowsAgent,
        [ValidateRange(0, 1000)][int] $DataDiskCount = 1,
        [ValidateRange(0, 10000)][double] $StoredGb = 5,
        [ValidateRange(0, 100)][double] $LogDailyCapGb = 0.5
    )
    $hoursPerMonth = 730
    $linux = Get-LabVmPrice -Snapshot $Snapshot -VmSize $VmSize
    $windows = if ($IncludeWindowsAgent) { Get-LabVmPrice -Snapshot $Snapshot -VmSize $WindowsVmSize -Windows }
    $ip = Get-LabSnapshotPrice $Snapshot 'public-ip-standard' 'Standard IPv4 Static Public IP'
    $disk = Get-LabSnapshotPrice $Snapshot 'disk-ssd-e4' 'E4 LRS Disk'
    $zone = Get-LabSnapshotPrice $Snapshot 'private-dns-zone' 'Private Zone'
    $blob = Get-LabSnapshotPrice $Snapshot 'blob-hot-lrs' 'Hot LRS Data Stored'
    $logs = Get-LabSnapshotPrice $Snapshot 'log-analytics' 'Analytics Logs Data Ingestion'

    $vmCount = $LinuxVmCount + [int][bool]$IncludeWindowsAgent
    $items = [System.Collections.Generic.List[object]]::new()
    function Add-CostLine($Name, $Qty, $UnitPrice, $Unit, $PerHour, $PerMonth, $Tier) {
        $items.Add([pscustomobject]@{ Item = $Name; Quantity = $Qty; UnitPrice = $UnitPrice; Unit = $Unit; PerSessionHour = [math]::Round($PerHour, 4); PerMonthFixed = [math]::Round($PerMonth, 4); Tier = $Tier })
    }
    Add-CostLine "Linux VM $VmSize" $LinuxVmCount $linux.Price $linux.Unit ($LinuxVmCount * $linux.Price) 0 'core'
    if ($IncludeWindowsAgent) { Add-CostLine "Windows VM $WindowsVmSize (license included)" 1 $windows.Price $windows.Unit $windows.Price 0 'core' }
    Add-CostLine 'Standard public IPv4' $vmCount $ip.Price $ip.Unit ($vmCount * $ip.Price) 0 'core'
    Add-CostLine 'Standard SSD E4 (OS + data disks)' ($vmCount + $DataDiskCount) $disk.Price $disk.Unit (($vmCount + $DataDiskCount) * $disk.Price / $hoursPerMonth) 0 'core'
    Add-CostLine 'Private DNS zone' 1 $zone.Price $zone.Unit ($zone.Price / $hoursPerMonth) 0 'core'
    Add-CostLine "Blob storage Hot LRS ($StoredGb GB)" $StoredGb $blob.Price $blob.Unit 0 ($StoredGb * $blob.Price) 'persist'

    [pscustomobject]@{
        Items                 = $items
        CorePerHour           = [math]::Round(($items | Where-Object Tier -EQ 'core' | Measure-Object PerSessionHour -Sum).Sum, 4)
        PersistPerMonth       = [math]::Round(($items | Where-Object Tier -EQ 'persist' | Measure-Object PerMonthFixed -Sum).Sum, 4)
        LogsUpperBoundPerDay  = [math]::Round($LogDailyCapGb * $logs.Price, 4)
        LogIngestionPricePerGb = $logs.Price
        HoursPerMonth         = $hoursPerMonth
    }
}

# ---- SSH to the lab VMs --------------------------------------------------------------------

function Get-LabSshArgument {
    <# Common ssh/scp options. accept-new trusts a VM's host key the first time only. #>
    param([Parameter(Mandatory)][string] $KeyPath, [string] $Jump, [string] $User)
    $a = @('-i', $KeyPath, '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', '-o', 'StrictHostKeyChecking=accept-new')
    if ($Jump) { $a += @('-J', "$User@$Jump") }
    $a
}

function Invoke-LabSsh {
    <#
    .SYNOPSIS
        Runs a command on a lab VM over SSH. Returns exit code and output; throws only with -Check.
    .PARAMETER InputText
        Sent to the remote command's standard input (for non-secret content such as config).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $User,
        [Parameter(Mandatory)][string] $KeyPath,
        [Parameter(Mandatory)][string] $Target,
        [Parameter(Mandatory)][string] $Command,
        [string] $Jump,
        [string] $InputText,
        [switch] $Check,
        [switch] $Stream
    )
    $sshArgs = (Get-LabSshArgument -KeyPath $KeyPath -Jump $Jump -User $User) + "$User@$Target" + $Command
    if ($Stream) {
        # Show output live (long installs) instead of collecting it.
        if ($PSBoundParameters.ContainsKey('InputText')) { $InputText | & ssh @sshArgs 2>&1 | Out-Host } else { & ssh @sshArgs 2>&1 | Out-Host }
        $out = ''
    } elseif ($PSBoundParameters.ContainsKey('InputText')) {
        $out = $InputText | & ssh @sshArgs 2>&1 | Out-String
    } else {
        $out = & ssh @sshArgs 2>&1 | Out-String
    }
    $exit = $LASTEXITCODE
    if ($Check -and $exit -ne 0) { throw "ssh $User@$Target '$Command' failed (exit $exit). $($out.Trim())" }
    [pscustomobject]@{ Exit = $exit; Output = $out.Trim() }
}

function Copy-LabDirectory {
    <# Copies a local folder to a VM (scp -r). The remote parent folder must exist. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $User,
        [Parameter(Mandatory)][string] $KeyPath,
        [Parameter(Mandatory)][string] $Target,
        [Parameter(Mandatory)][string] $LocalPath,
        [Parameter(Mandatory)][string] $RemotePath,
        [string] $Jump
    )
    $scpArgs = (Get-LabSshArgument -KeyPath $KeyPath -Jump $Jump -User $User) + @('-q', '-r', $LocalPath, "${User}@${Target}:$RemotePath")
    & scp @scpArgs
    if ($LASTEXITCODE -ne 0) { throw "scp of $LocalPath to ${Target}:$RemotePath failed (exit $LASTEXITCODE)." }
}

function Get-LabVm {
    <# The lab VMs in the core resource group, by name: power state, public and private IP, FQDN. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Names)
    $vms = @(Invoke-Az vm list --resource-group $Names.CoreResourceGroup --show-details `
            --query '[].{name:name, power:powerState, publicIp:publicIps, privateIp:privateIps, fqdn:fqdns}' --output json -Json)
    $byName = @{}
    foreach ($vm in $vms) { $byName[$vm.name] = $vm }
    $byName
}
