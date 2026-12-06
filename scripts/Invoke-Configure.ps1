#Requires -Version 7.4
<#
.SYNOPSIS
    Configures the software on the lab VMs from config/: copies the scripts over SSH and runs
    them. Safe to run again: every remote script is idempotent.

.DESCRIPTION
    P4 server (vm-p4-01):
      1. copies config/p4 to /opt/p4lab/config/p4
      2. writes this deployment's values (Key Vault name, storage account, public FQDN) after
         the settings in p4lab.env. Not secret: the VM reads secrets itself from Key Vault
      3. install-p4d.sh   apt repository, pinned package, TLS, systemd, backup timer
      4. seed-p4.sh       users, groups, protections, depot, streams, typemap, trigger
      5. seed-game.sh     imports game/ into //game/main (code as dev1, assets as artist1),
                          only if the stream is still empty

    Jenkins and the agents are added with the Jenkins phase.

    Then prints the server's TLS fingerprint. Before you trust it on your workstation
    (p4 trust), compare it with this output: that comparison is what protects you from a
    man in the middle.

    Needs: core deployed, secrets in Key Vault (New-LabSecrets.ps1), your IP allowed.

.PARAMETER Role
    What to configure. Only p4 for now.

.EXAMPLE
    ./scripts/Invoke-Configure.ps1

.EXAMPLE
    ./scripts/Invoke-Configure.ps1 -Role p4 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('p4')]
    [string[]] $Role = @('p4'),

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [string] $AdminUsername = 'p4labadmin',

    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$ctx = Get-LabAzureContext -Environment $Environment
$names = $ctx.Names
if ((Invoke-Az group exists --name $names.CoreResourceGroup) -ne 'true') { throw "$($names.CoreResourceGroup) doesn't exist. Deploy core first (Deploy-Lab.ps1)." }
if (-not (Test-Path -LiteralPath $SshKeyPath)) { throw "No SSH private key at $SshKeyPath." }
$vms = Get-LabVm -Names $names
$ssh = @{ User = $AdminUsername; KeyPath = $SshKeyPath }

if ('p4' -in $Role) {
    $vm = $vms[$names.Vm.p4]
    if (-not $vm -or $vm.power -ne 'VM running') { throw "$($names.Vm.p4) isn't running. Start it: az vm start -g $($names.CoreResourceGroup) -n $($names.Vm.p4)" }
    $target = $vm.publicIp
    if ($PSCmdlet.ShouldProcess("$($vm.name) ($target)", 'Install and configure P4 Server from config/p4')) {
        Write-Information "==> $($vm.name): waiting for cloud-init to finish" -InformationAction Continue
        Invoke-LabSsh @ssh -Target $target -Command 'cloud-init status --wait >/dev/null; cloud-init status' -Check | Out-Null

        Write-Information "==> $($vm.name): copying config/p4" -InformationAction Continue
        Invoke-LabSsh @ssh -Target $target -Command 'rm -rf /tmp/p4lab-config && mkdir -p /tmp/p4lab-config' -Check | Out-Null
        Copy-LabDirectory @ssh -Target $target -LocalPath (Join-Path (Get-LabRepoRoot) 'config' 'p4') -RemotePath '/tmp/p4lab-config/'
        Copy-LabDirectory @ssh -Target $target -LocalPath (Join-Path (Get-LabRepoRoot) 'game') -RemotePath '/tmp/p4lab-config/'
        $deployValues = @(
            '', '# Added by scripts/Invoke-Configure.ps1 for this deployment.'
            "KEY_VAULT_NAME=$($names.KeyVault)"
            "STORAGE_ACCOUNT=$($names.StorageAccount)"
            "P4_FQDN=$($vm.fqdn)"
        ) -join "`n"
        $install = @(
            'set -e'
            'sudo install -d -m 755 /opt/p4lab/config'
            'sudo rm -rf /opt/p4lab/config/p4'
            'sudo mv /tmp/p4lab-config/p4 /opt/p4lab/config/p4'
            'sudo rm -rf /opt/p4lab/game && sudo mv /tmp/p4lab-config/game /opt/p4lab/game'
            'sudo rm -rf /opt/p4lab/game/assets /opt/p4lab/game/out'   # generated: never copied from your PC
            'sudo chown -R root:root /opt/p4lab/game'
            'sudo chown -R root:root /opt/p4lab/config/p4'
            'sudo find /opt/p4lab/config/p4 -name "*.sh" -exec chmod 755 {} +'
            "tr -d '
' | sudo tee -a /opt/p4lab/config/p4/p4lab.env >/dev/null"   # stdin from Windows may end in CRLF
        ) -join "`n"
        Invoke-LabSsh @ssh -Target $target -Command $install -InputText $deployValues -Check | Out-Null

        Write-Information "==> $($vm.name): install-p4d.sh" -InformationAction Continue
        Invoke-LabSsh @ssh -Target $target -Command 'sudo P4LAB_ENV=/opt/p4lab/config/p4/p4lab.env /opt/p4lab/config/p4/install-p4d.sh' -Stream | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'install-p4d.sh failed (output above).' }

        Write-Information "==> $($vm.name): seed-p4.sh" -InformationAction Continue
        Invoke-LabSsh @ssh -Target $target -Command 'sudo /opt/p4lab/config/p4/seed-p4.sh' -Stream | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'seed-p4.sh failed (output above).' }

        Write-Information "==> $($vm.name): seed-game.sh" -InformationAction Continue
        Invoke-LabSsh @ssh -Target $target -Command 'sudo /opt/p4lab/config/p4/seed-game.sh /opt/p4lab/game' -Stream | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'seed-game.sh failed (output above).' }

        $fp = Invoke-LabSsh @ssh -Target $target -Command 'sudo -u perforce env P4SSLDIR=/p4/ssl "$(systemctl show -p ExecStart p4d | grep -o "path=[^ ;]*" | cut -d= -f2)" -Gf' -Check
        [pscustomobject]@{
            Role        = 'p4'
            P4PORT      = "ssl:$($vm.fqdn):1666"
            Fingerprint = ($fp.Output -split "`n" | Where-Object { $_ -match 'Fingerprint' } | Select-Object -First 1)
            NextStep    = "p4 -p ssl:$($vm.fqdn):1666 trust   (compare the fingerprint first)"
        }
    }
}
