#Requires -Version 7.4
<#
.SYNOPSIS
    Deploys the lab: checks, remote state, both Terraform stacks, secrets, health check.

.DESCRIPTION
    One command for the whole deployment. Each step is safe to repeat, so after a failure
    you fix the cause and run it again.

      1. Preflight          scripts/Test-Preflight.ps1 (tools, sign-in, roles, quota)
      2. Remote state       scripts/Initialize-TfState.ps1 (creates or re-checks it)
      3. Personal values    writes your email, public IP (persist) and SSH public key (core) into each stack's
                            gitignored local.auto.tfvars (no secrets: these aren't secret)
      4. Each stack         init -> fmt -check -> validate -> plan -> YOU CONFIRM -> apply
                            -> plan again, which must show no changes (idempotency)
      5. Secrets            scripts/New-LabSecrets.ps1 (only the missing ones)
      6. Configure          scripts/Invoke-Configure.ps1 (P4 Server from config/p4)
      7. Health             scripts/Test-LabHealth.ps1

    COST: deploying core starts billing for VMs, disks and public IPs until you run
    scripts/Remove-Lab.ps1. Run scripts/Get-LabCostEstimate.ps1 to see how much per hour.

    SECURITY: creates public IPs, NSG rules and firewall rules that admit your workstation's
    public IP (and nothing else from the internet). Verify with scripts/Test-Exposure.ps1.

.PARAMETER Stack
    Which stacks to deploy, in order. Defaults to persist then core. Phase 3 deploys persist
    on its own.

.PARAMETER AlertEmail
    Email for budget and monitoring alerts. Needed the first time; it's saved in
    local.auto.tfvars after that.

.PARAMETER WorkstationIp
    Your public IPv4. Detected if you leave it out.

.PARAMETER SshPublicKeyPath
    Public half of your lab SSH key. Defaults to ~/.ssh/p4lab_ed25519.pub.

.PARAMETER Region
    Region for the preflight checks and the state account. Must match location in lab.tfvars.

.EXAMPLE
    ./scripts/Deploy-Lab.ps1 -AlertEmail you@example.com

.EXAMPLE
    ./scripts/Deploy-Lab.ps1 -Stack persist -WhatIf      # plan only, change nothing

.EXAMPLE
    ./scripts/Deploy-Lab.ps1 -Confirm:$false             # apply without asking (after you've read a plan)
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [ValidateSet('persist', 'core')]
    [string[]] $Stack = @('persist', 'core'),

    [ValidatePattern('^[^@ ]+@[^@ ]+[.][^@ ]+$')]
    [string] $AlertEmail,

    [ValidatePattern('^(\d{1,3}\.){3}\d{1,3}$')]
    [string] $WorkstationIp,

    [string] $SshPublicKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519.pub'),

    [ValidatePattern('^[a-z0-9]+$')]
    [string] $Region = 'eastus2',

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [switch] $SkipPreflight,
    [switch] $SkipConfigure,
    [switch] $SkipHealth
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$repo = Get-LabRepoRoot
$tfRoot = Join-Path $repo 'terraform'
$ordered = @('persist', 'core') | Where-Object { $_ -in $Stack }

function Write-Step([string] $Text) { Write-Information "`n==> $Text" -InformationAction Continue }

# 1. Preflight
if (-not $SkipPreflight) {
    Write-Step 'Preflight checks'
    & (Join-Path $PSScriptRoot 'Test-Preflight.ps1') -Region $Region | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Preflight found problems (FAIL lines above). Fix them and run this again.' }
}

$ctx = Get-LabAzureContext -Environment $Environment
$env:ARM_SUBSCRIPTION_ID = $ctx.Account.id   # the azurerm provider reads the subscription from here

# 2. Remote state
Write-Step 'Remote state'
& (Join-Path $PSScriptRoot 'Initialize-TfState.ps1') -Location $Region | Out-Null

# 3. Personal values
Write-Step 'Personal values (local.auto.tfvars, gitignored)'
if (-not $WorkstationIp) { $WorkstationIp = Get-LabWorkstationIp }
Write-Information "Workstation IP: $WorkstationIp" -InformationAction Continue
foreach ($name in $ordered) {
    $file = Join-Path $tfRoot $name 'local.auto.tfvars'
    if ($AlertEmail) { Set-LabTfvarsValue -Path $file -Name alert_email -Value $AlertEmail | Out-Null }
    elseif (-not (Get-LabTfvarsValue -Path $file -Name alert_email)) {
        throw "No alert email set for the $name stack. Run again with -AlertEmail you@example.com (saved for next time)."
    }
    if ($name -eq 'persist') { Set-LabTfvarsValue -Path $file -Name workstation_ip -Value $WorkstationIp | Out-Null }
    if ($name -eq 'core') {
        if (-not (Test-Path -LiteralPath $SshPublicKeyPath)) {
            throw "No SSH public key at $SshPublicKeyPath. Create the lab key pair with: ssh-keygen -t ed25519 -f `"$HOME/.ssh/p4lab_ed25519`" -C p4lab"
        }
        Set-LabTfvarsValue -Path $file -Name ssh_public_key -Value (Get-Content -LiteralPath $SshPublicKeyPath -Raw).Trim() | Out-Null
    }
}

# 4. Stacks
$results = [ordered]@{}
foreach ($name in $ordered) {
    Write-Step "Stack: $name"
    $path = Join-Path $tfRoot $name
    Initialize-LabStack -StackPath $path
    $results[$name] = Invoke-LabStackApply -StackPath $path
    if ($results[$name] -eq 'Skipped') {
        Write-Information "Stopped before applying $name. Nothing after it was deployed." -InformationAction Continue
        return [pscustomobject]$results
    }
}

if (-not $WhatIfPreference) {
    # 5. Secrets, in the persist stack's vault: only the missing ones, so a redeploy never
    #    changes a password a restored P4 server uses. A new Key Vault role can take a few
    #    minutes to work.
    Write-Step 'Secrets'
    $deadline = [DateTime]::UtcNow.AddMinutes(6)
    while ($true) {
        try { & (Join-Path $PSScriptRoot 'New-LabSecrets.ps1') -Environment $Environment | Out-Host; break }
        catch {
            if ([DateTime]::UtcNow -ge $deadline) { throw }
            Write-Information 'Key Vault not ready for you yet (role assignments take a few minutes). Retrying in 30 seconds...' -InformationAction Continue
            Start-Sleep -Seconds 30
        }
    }

}

if ('core' -in $ordered -and -not $WhatIfPreference) {
    # 6. Configure the VMs' software.
    if (-not $SkipConfigure) {
        Write-Step 'Configure the VMs'
        & (Join-Path $PSScriptRoot 'Invoke-Configure.ps1') -Environment $Environment | Out-Host
    }

    Write-Step 'How to connect'
    Invoke-LabTerraform -StackPath (Join-Path $tfRoot 'core') -Arguments 'output', 'ssh_commands' | Out-Null
}

# 7. Health
if (-not $SkipHealth -and -not $WhatIfPreference) {
    Write-Step 'Health check'
    & (Join-Path $PSScriptRoot 'Test-LabHealth.ps1') -Environment $Environment | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Warning 'Some health checks failed. Right after a deploy, cloud-init may still be installing packages: wait a few minutes and run scripts/Test-LabHealth.ps1 again.'
    }
}

[pscustomobject]$results
