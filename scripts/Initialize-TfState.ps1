#Requires -Version 7.4
<#
.SYNOPSIS
    Creates (or verifies) the storage account that holds Terraform state, and writes the
    backend settings Terraform needs to use it.

.DESCRIPTION
    Terraform keeps its state in Azure Blob Storage, but it can't create the storage account
    that holds its own state. This script is that one bootstrap step, done with the Azure CLI.
    It is the only infrastructure in the lab that Terraform doesn't manage.

    Safe to run again: every step checks before it changes anything, and re-applies the same
    settings if they've drifted. What it creates:

      - Resource group  rg-p4lab-tfstate
      - Storage account stp4labtf<8 hex of the subscription id>   (Standard_LRS, StorageV2)
          * shared key access OFF: Entra ID is the only way in (no account keys to leak)
          * public blob access OFF, TLS 1.2 minimum
          * blob versioning ON, blob soft delete 7 days (undo a bad state write)
      - Container       tfstate
      - Role assignment Storage Blob Data Contributor for YOU on that account
      - terraform/.state-backend.hcl   (gitignored; passed to `terraform init -backend-config`)

    SECURITY: the account keeps a public endpoint. Nobody can use it without an Entra ID
    token and a data-plane role, and shared keys are disabled. State can still contain
    sensitive values, so don't hand out the role. Verify with:
        az storage account show -g rg-p4lab-tfstate -n <account> --query "{key:allowSharedKeyAccess, blob:allowBlobPublicAccess, tls:minimumTlsVersion}"

    It costs a few cents a month. Scripts/Remove-Lab.ps1 -Mode Full deletes it last.

.PARAMETER Location
    Azure region for the state resource group and account. Defaults to eastus2.

.PARAMETER BackendFile
    Where to write the backend settings. Defaults to terraform/.state-backend.hcl.

.PARAMETER RoleWaitSeconds
    How long to wait for the new role assignment to take effect. Role assignments can take
    a few minutes to propagate; the script retries the container creation until then.

.EXAMPLE
    ./scripts/Initialize-TfState.ps1 -WhatIf

.EXAMPLE
    ./scripts/Initialize-TfState.ps1
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [ValidatePattern('^[a-z0-9]+$')]
    [string] $Location = 'eastus2',

    [string] $BackendFile = (Join-Path $PSScriptRoot '..' 'terraform' '.state-backend.hcl'),

    [ValidateRange(30, 900)]
    [int] $RoleWaitSeconds = 300
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$tags = @('project=p4lab', 'purpose=terraform-state', 'lifecycle=persistent')

# 1. Who and where. Fail early and clearly if you aren't signed in.
try {
    $account = Invoke-Az account show --output json -Json
} catch {
    throw "Not signed in to Azure. Run 'az login', pick the subscription with 'az account set --subscription <name>', then run this again. ($_)"
}
$names = Get-LabStateInfo -SubscriptionId $account.id
Write-Output "Subscription : $($account.name)"
Write-Output "State account: $($names.StorageAccount) in $($names.ResourceGroup) ($Location)"

# Role assignment needs your object id. Service principals can't use `ad signed-in-user`.
if ($account.user.type -ne 'user') {
    throw "Signed in as a $($account.user.type). This script grants your own user access to the state account, so sign in as a user ('az login') or grant the role to your principal yourself."
}
$principalId = Invoke-Az ad signed-in-user show --query id --output tsv

# 2. Resource group
$rgExists = (Invoke-Az group exists --name $names.ResourceGroup) -eq 'true'
if (-not $rgExists) {
    if ($PSCmdlet.ShouldProcess($names.ResourceGroup, 'Create resource group')) {
        Invoke-Az group create --name $names.ResourceGroup --location $Location --tags @tags --output none | Out-Null
        Write-Output "Created resource group $($names.ResourceGroup)."
    }
} else {
    Write-Output "Resource group $($names.ResourceGroup) already exists."
}

# 3. Storage account: create if missing, otherwise re-apply the same hardening.
$existing = $null
if ($rgExists) {
    $found = & az storage account show --name $names.StorageAccount --resource-group $names.ResourceGroup --output json 2>$null
    if ($LASTEXITCODE -eq 0 -and $found) { $existing = $found | ConvertFrom-Json }
}

if (-not $existing) {
    $check = Invoke-Az storage account check-name --name $names.StorageAccount --output json -Json
    if (-not $check.nameAvailable) {
        throw "Storage account name $($names.StorageAccount) isn't available ($($check.reason): $($check.message)). It may exist in another subscription or be recently deleted."
    }
    if ($PSCmdlet.ShouldProcess($names.StorageAccount, 'Create storage account')) {
        Invoke-Az storage account create `
            --name $names.StorageAccount --resource-group $names.ResourceGroup --location $Location `
            --sku Standard_LRS --kind StorageV2 --access-tier Hot `
            --allow-shared-key-access false --allow-blob-public-access false `
            --min-tls-version TLS1_2 --https-only true `
            --tags @tags --output none | Out-Null
        Write-Output "Created storage account $($names.StorageAccount)."
    }
} else {
    if ($PSCmdlet.ShouldProcess($names.StorageAccount, 'Re-apply storage account settings')) {
        Invoke-Az storage account update `
            --name $names.StorageAccount --resource-group $names.ResourceGroup `
            --allow-shared-key-access false --allow-blob-public-access false `
            --min-tls-version TLS1_2 --https-only true --output none | Out-Null
        Write-Output "Storage account $($names.StorageAccount) already exists; settings re-applied."
    }
}

if ($PSCmdlet.ShouldProcess($names.StorageAccount, 'Enable blob versioning and 7-day soft delete')) {
    Invoke-Az storage account blob-service-properties update `
        --account-name $names.StorageAccount --resource-group $names.ResourceGroup `
        --enable-versioning true --enable-delete-retention true --delete-retention-days 7 --output none | Out-Null
}

# 4. Your data-plane role. Owner/Contributor on the subscription do NOT grant blob data access.
$accountId = "/subscriptions/$($account.id)/resourceGroups/$($names.ResourceGroup)/providers/Microsoft.Storage/storageAccounts/$($names.StorageAccount)"
$roleName = 'Storage Blob Data Contributor'
if ($PSCmdlet.ShouldProcess($accountId, "Ensure '$roleName' for the signed-in user")) {
    $have = Invoke-Az role assignment list --assignee $principalId --scope $accountId --role $roleName --query 'length(@)' --output tsv
    if ([int]$have -eq 0) {
        Invoke-Az role assignment create --assignee-object-id $principalId --assignee-principal-type User `
            --role $roleName --scope $accountId --output none | Out-Null
        Write-Output "Granted '$roleName' on the state account to you."
    } else {
        Write-Output "You already have '$roleName' on the state account."
    }

    # 5. Container, retrying while the role assignment propagates.
    $deadline = [DateTime]::UtcNow.AddSeconds($RoleWaitSeconds)
    while ($true) {
        try {
            Invoke-Az storage container create --name $names.Container --account-name $names.StorageAccount --auth-mode login --output none | Out-Null
            break
        } catch {
            if ([DateTime]::UtcNow -ge $deadline) {
                throw "Couldn't create container '$($names.Container)' within $RoleWaitSeconds seconds. Role assignments can take a few minutes: run this script again. Last error: $_"
            }
            Write-Output 'Waiting for the role assignment to take effect...'
            Start-Sleep -Seconds 15
        }
    }
    Write-Output "Container $($names.Container) is ready."
}

# 6. Backend settings for `terraform init -backend-config=...`
$backend = @"
# Generated by scripts/Initialize-TfState.ps1 for your subscription. Gitignored. Safe to regenerate.
# Each stack sets its own 'key' in its backend.tf.
tenant_id            = "$($account.tenantId)"
subscription_id      = "$($account.id)"
resource_group_name  = "$($names.ResourceGroup)"
storage_account_name = "$($names.StorageAccount)"
container_name       = "$($names.Container)"
use_azuread_auth     = true
"@
if ($PSCmdlet.ShouldProcess($BackendFile, 'Write backend settings')) {
    $dir = Split-Path -Parent $BackendFile
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    Set-Content -Path $BackendFile -Value $backend -Encoding utf8NoBOM
    Write-Output "Wrote $((Resolve-Path $BackendFile).Path)"
}

[pscustomobject]@{
    ResourceGroup  = $names.ResourceGroup
    StorageAccount = $names.StorageAccount
    Container      = $names.Container
    BackendFile    = $BackendFile
}
