# Shared helpers for the phase 14 inject.ps1 / repair.ps1 scripts. Dot-source it:
#   . (Join-Path $PSScriptRoot '..' 'FaultLab.ps1')
# No side effects on load: it only defines functions.

. (Join-Path $PSScriptRoot '..' '..' 'scripts' 'lib' 'LabCommon.ps1')

function Get-FaultLab {
    <#
    .SYNOPSIS
        Everything a fault script needs: the subscription, the lab's resource names, the
        running VMs, and SSH settings. Fails clearly when core isn't deployed.
    #>
    [CmdletBinding()]
    param(
        [string] $Environment = 'lab',
        [string] $AdminUsername = 'p4labadmin',
        [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
    )
    $ctx = Get-LabAzureContext -Environment $Environment
    if ((Invoke-Az group exists --name $ctx.Names.CoreResourceGroup) -ne 'true') {
        throw "$($ctx.Names.CoreResourceGroup) doesn't exist: deploy the lab first (scripts/Deploy-Lab.ps1)."
    }
    [pscustomobject]@{
        Account = $ctx.Account
        Names   = $ctx.Names
        Vms     = Get-LabVm -Names $ctx.Names
        Ssh     = @{ User = $AdminUsername; KeyPath = $SshKeyPath }
    }
}

function Invoke-FaultAction {
    <#
    .SYNOPSIS
        Copies faults.sh to a VM and runs one of its actions as root. Shows the output.
    .PARAMETER Role
        p4, jenkins or agent. The agent has no SSH from the internet, so it's reached
        through the Jenkins VM (ssh -J), as Jenkins itself reaches it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Lab,
        [Parameter(Mandatory)][ValidateSet('p4', 'jenkins', 'agent')][string] $Role,
        [Parameter(Mandatory)][string] $Action,
        [string] $Argument = '',
        # Return the output instead of showing it (for scripts that read the result).
        [switch] $PassThru
    )
    $vm = $Lab.Vms[$Lab.Names.Vm[$Role]]
    if (-not $vm -or $vm.power -ne 'VM running') { throw "$($Lab.Names.Vm[$Role]) isn't running." }
    $ssh = $Lab.Ssh   # splatting needs a plain variable
    $hop = @{}
    $target = $vm.publicIp
    if ($Role -eq 'agent') {
        $hop.Jump = $Lab.Vms[$Lab.Names.Vm.jenkins].publicIp
        $target = $vm.privateIp
    }
    Copy-LabDirectory @ssh @hop -Target $target -LocalPath (Join-Path $PSScriptRoot 'faults.sh') -RemotePath '/tmp/p4lab-faults.sh'
    $quoted = if ($Argument) { " '$($Argument -replace "'", '')'" } else { '' }
    $r = Invoke-LabSsh @ssh @hop -Target $target -Command "sudo bash /tmp/p4lab-faults.sh $Action$quoted"
    if ($PassThru) { $r.Output } else { $r.Output | Out-Host }
    if ($r.Exit -ne 0) { throw "faults.sh $Action failed on $($vm.name) (output above)." }
}

function Repair-LabCoreStack {
    <#
    .SYNOPSIS
        Re-applies the core Terraform stack: Terraform puts back whatever was changed by hand
        (a deleted role assignment, an edited NSG rule). You review and confirm the plan:
        Invoke-LabStackApply asks, and honours -WhatIf/-Confirm from the calling script.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Lab)
    $env:ARM_SUBSCRIPTION_ID = $Lab.Account.id
    $path = Join-Path (Get-LabRepoRoot) 'terraform' 'core'
    Initialize-LabStack -StackPath $path
    Invoke-LabStackApply -StackPath $path
}

function Get-LabRoleAssignmentId {
    <# IDs of the role assignments a principal has for a role at a scope (usually one). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string] $PrincipalId, [Parameter(Mandatory)][string] $Role, [Parameter(Mandatory)][string] $Scope)
    @(Invoke-Az role assignment list --assignee $PrincipalId --role $Role --scope $Scope --query '[].id' --output json -Json)
}

function Write-FaultNext {
    <# Prints the "now go and look" text after an inject or repair. #>
    param([Parameter(Mandatory)][string[]] $Lines)
    Write-Information '' -InformationAction Continue
    foreach ($l in $Lines) { Write-Information $l -InformationAction Continue }
}
