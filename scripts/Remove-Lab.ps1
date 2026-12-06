#Requires -Version 7.4
<#
.SYNOPSIS
    Tears the lab down and proves nothing billable is left.

.DESCRIPTION
    -Mode Session   (end of every lab session)
        First backs up the P4 Server to Blob storage (checkpoint + depot files), because the
        VM and its data disk are about to be deleted. If the backup fails, nothing is
        destroyed (use -SkipBackup to go ahead anyway and lose what changed since the last one).
        Then destroys the optional exercise stacks and the core stack with Terraform. Keeps the
        persist stack (P4 backups, artifacts, the network skeleton, and the Key Vault, so the
        next session's restored P4 Server finds the same passwords) and the remote state.
        Then checks that only those two resource groups remain.

    -Mode Full      (end of the course, or to start completely fresh)
        Everything in Session, then:
          1. Any rg-p4lab-* group still present (a failed destroy, the persist group) is
             deleted with the Azure CLI, after its delete locks are removed. The persist
             storage account has prevent_destroy in Terraform and a CanNotDelete lock in
             Azure, so `terraform destroy` refuses it on purpose: this is the deliberate
             way past both. YOUR P4 BACKUPS AND THE LAB'S SECRETS ARE DELETED.
          2. Soft-deleted Key Vaults named kv-p4lab-* are purged, so the names are free.
          3. The Terraform state resource group is deleted last, and the local backend
             settings file with it.
        Then checks that nothing named p4lab is left in the subscription.

    Every destructive step asks first. -WhatIf shows the steps and changes nothing.
    It's safe to run again after a failure: each step skips what's already gone.

.PARAMETER Mode
    Session or Full.

.PARAMETER VerifyOnly
    Skip the teardown and only run the check (Test-NoBillableResources.ps1).

.PARAMETER SkipBackup
    Session mode: don't back up P4 before destroying the VM.

.EXAMPLE
    ./scripts/Remove-Lab.ps1 -Mode Session

.EXAMPLE
    ./scripts/Remove-Lab.ps1 -Mode Full -WhatIf

.EXAMPLE
    ./scripts/Remove-Lab.ps1 -Mode Session -VerifyOnly
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Session', 'Full')]
    [string] $Mode,

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [switch] $VerifyOnly,

    [switch] $SkipBackup,

    [string] $AdminUsername = 'p4labadmin',

    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

function Write-Step([string] $Text) { Write-Information "`n==> $Text" -InformationAction Continue }

$tfRoot = Join-Path (Get-LabRepoRoot) 'terraform'
$backendFile = Join-Path $tfRoot '.state-backend.hcl'
$ctx = Get-LabAzureContext -Environment $Environment
$names = $ctx.Names
$env:ARM_SUBSCRIPTION_ID = $ctx.Account.id

if (-not $VerifyOnly -and $Mode -eq 'Session' -and -not $SkipBackup -and -not $WhatIfPreference -and
    (Invoke-Az group exists --name $names.CoreResourceGroup) -eq 'true') {
    # 0. Back up P4 while its VM still exists.
    $p4 = (Get-LabVm -Names $names)[$names.Vm.p4]
    if ($p4 -and $p4.power -eq 'VM running') {
        Write-Step "Back up P4 Server on $($p4.name)"
        $backup = '/opt/p4lab/config/p4/backup/p4-backup.sh'
        $r = Invoke-LabSsh -User $AdminUsername -KeyPath $SshKeyPath -Target $p4.publicIp -Command "test -x $backup || exit 3; sudo $backup"
        if ($r.Exit -eq 3) { Write-Information 'P4 Server was never configured on this VM: nothing to back up.' -InformationAction Continue }
        elseif ($r.Exit -ne 0) { throw "P4 backup failed, so nothing was destroyed:`n$($r.Output)`nFix it, or run again with -SkipBackup to lose the changes since the last backup." }
        else { Write-Information "Backed up: $(($r.Output -split "`n")[-1])" -InformationAction Continue }
    } elseif ($p4) {
        throw "$($p4.name) is $($p4.power). Start it (az vm start -g $($names.CoreResourceGroup) -n $($p4.name)) so it can be backed up, or run again with -SkipBackup."
    }
}

if (-not $VerifyOnly) {
    # 1. Terraform-managed stacks, newest layer first: optional exercises, then core.
    $stackPaths = @(Get-ChildItem (Join-Path $tfRoot 'optional') -Directory -ErrorAction SilentlyContinue |
            Where-Object { Test-Path (Join-Path $_.FullName 'versions.tf') } | ForEach-Object FullName) +
        (Join-Path $tfRoot 'core')

    if (-not (Test-Path $backendFile)) {
        Write-Warning "No remote state settings ($backendFile), so Terraform can't destroy anything. $(if ($Mode -eq 'Full') { 'Falling back to deleting the resource groups.' } else { 'Run Initialize-TfState.ps1, or use -Mode Full.' })"
        if ($Mode -eq 'Session') { exit 1 }
    } else {
        foreach ($path in $stackPaths) {
            Write-Step "terraform destroy: $(Split-Path -Leaf $path)"
            try {
                Initialize-LabStack -StackPath $path
                [pscustomobject]@{ Step = "destroy $(Split-Path -Leaf $path)"; Result = (Invoke-LabStackDestroy -StackPath $path) } | Out-Host
            } catch {
                if ($Mode -eq 'Session') { throw }
                Write-Warning "Terraform couldn't destroy $(Split-Path -Leaf $path): $_. Full mode carries on and deletes its resource group instead."
            }
        }
    }

    if ($Mode -eq 'Full') {
        # 2. Whatever is left in rg-p4lab-* groups (except state, which goes last).
        $groups = @(Invoke-Az group list --query "[?starts_with(name, 'rg-p4lab-')].name" --output json -Json |
                Where-Object { $_ -ne $names.StateResourceGroup })
        foreach ($rg in $groups) {
            $what = if ($rg -eq $names.PersistResourceGroup) { 'Delete the group, its delete locks, the Key Vault and ALL P4 BACKUPS AND ARTIFACTS in it' } else { 'Delete the group and everything in it' }
            if (-not $PSCmdlet.ShouldProcess($rg, $what)) { continue }
            Write-Step "Delete resource group $rg"
            # One group that can't be deleted yet (phase 13's Recovery Services vault keeps
            # soft-deleted backups for 14 days) mustn't stop the others, the vault purge or
            # the state: carry on, and the check at the end reports what's left.
            try {
                foreach ($lockId in @(Invoke-Az lock list --resource-group $rg --query '[].id' --output json -Json)) {
                    Invoke-Az lock delete --ids $lockId | Out-Null
                    Write-Information "Removed lock $lockId" -InformationAction Continue
                }
                Invoke-Az group delete --name $rg --yes | Out-Null
                Write-Information "Deleted $rg" -InformationAction Continue
            } catch {
                Write-Warning "Couldn't delete ${rg}: $_`nCarrying on; the check at the end lists it."
            }
        }

        # 3. Soft-deleted vaults keep their names reserved and can be recovered by anyone with
        #    access to the subscription until purged.
        $deletedVaults = @(Invoke-Az keyvault list-deleted --resource-type vault --query "[?starts_with(name, 'kv-p4lab-')].name" --output json -Json)
        foreach ($kv in $deletedVaults) {
            if ($PSCmdlet.ShouldProcess($kv, 'Purge the soft-deleted Key Vault (permanent)')) {
                Write-Step "Purge soft-deleted Key Vault $kv"
                Invoke-Az keyvault purge --name $kv | Out-Null
            }
        }

        # 4. Remote state, last: nothing above needs it any more.
        if ((Invoke-Az group exists --name $names.StateResourceGroup) -eq 'true' -and
            $PSCmdlet.ShouldProcess($names.StateResourceGroup, 'Delete the Terraform state resource group (all state history)')) {
            Write-Step "Delete resource group $($names.StateResourceGroup)"
            Invoke-Az group delete --name $names.StateResourceGroup --yes | Out-Null
            Remove-Item -LiteralPath $backendFile -ErrorAction SilentlyContinue
        }
    }
}

# 5. Prove it.
Write-Step 'Checking for anything left behind'
$check = @{ Environment = $Environment }
if ($Mode -eq 'Session') { $check.AllowPersistent = $true }
if ($WhatIfPreference) {
    Write-Information 'Skipped under -WhatIf (nothing was removed).' -InformationAction Continue
    return
}
& (Join-Path $PSScriptRoot 'Test-NoBillableResources.ps1') @check
exit $LASTEXITCODE
