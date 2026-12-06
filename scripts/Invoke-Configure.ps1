#Requires -Version 7.4
<#
.SYNOPSIS
    Configures the software on the lab VMs from config/: copies the scripts over SSH and runs
    them. Safe to run again: every remote script is idempotent.

.DESCRIPTION
    Roles run in this order (dependencies first):

    p4       vm-p4-01
               copies config/p4, config/common and game/ to /opt/p4lab, adds this deployment's
               values (Key Vault, storage account, public FQDN), then
               install-p4d.sh   apt repository, pinned package, TLS, systemd, backup timer
               p4-restore.sh    on a NEW server only: the latest backup from p4-backups, so
                                you continue where the last session ended (-FreshP4 skips it)
               seed-p4.sh       users, groups, protections, depot, streams, typemap, triggers
               seed-game.sh     imports game/ into //game/main (only if the stream is empty)

    agents   vm-agent-lx-01 (through the controller: the agent has no SSH from the internet)
               setup-agent-linux.sh: a 'jenkins' account that accepts the controller's key
             vm-agent-win-01 (only if deployed), through Azure Run Command:
               config/windows-agent/install-agent.ps1 (OpenSSH, jenkins account, JDK, Python)
             Only the PUBLIC agent key (Key Vault: jenkins-agent-ssh-pubkey) is sent.

    jenkins  vm-jenkins-01
               copies config/jenkins and config/common, adds this deployment's values (Key
               Vault, storage account, the P4 server's TLS fingerprint, the Windows agent if
               any), runs install-jenkins.sh, then creates the P4 trigger's API token if Key
               Vault doesn't have one yet (straight into Key Vault, never displayed).

    Prints the P4 server's TLS fingerprint. Before you 'p4 trust' it on your workstation,
    compare it with this output: that comparison is what protects you from a man in the middle.

    Needs: core deployed, secrets in Key Vault (New-LabSecrets.ps1), your IP allowed.

.PARAMETER Role
    What to configure: p4, agents, jenkins. Defaults to all three, in that order.

.PARAMETER FreshP4
    Don't restore the latest P4 backup on a new server: start from the seed instead.

.EXAMPLE
    ./scripts/Invoke-Configure.ps1

.EXAMPLE
    ./scripts/Invoke-Configure.ps1 -Role agents, jenkins     # after rotating the agent SSH key
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Wraps the trigger token Jenkins just created, on its way to Key Vault; it is never displayed.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('p4', 'agents', 'jenkins')]
    [string[]] $Role = @('p4', 'agents', 'jenkins'),

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [string] $AdminUsername = 'p4labadmin',

    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519'),

    # Start P4 from the seed instead of restoring the latest backup.
    [switch] $FreshP4
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$repo = Get-LabRepoRoot
$ctx = Get-LabAzureContext -Environment $Environment
$names = $ctx.Names
if ((Invoke-Az group exists --name $names.CoreResourceGroup) -ne 'true') { throw "$($names.CoreResourceGroup) doesn't exist. Deploy core first (Deploy-Lab.ps1)." }
if (-not (Test-Path -LiteralPath $SshKeyPath)) { throw "No SSH private key at $SshKeyPath." }
$vms = Get-LabVm -Names $names
$ssh = @{ User = $AdminUsername; KeyPath = $SshKeyPath }
function Write-Step([string] $Text) { Write-Information "==> $Text" -InformationAction Continue }

function Get-RunningVm([string] $RoleName) {
    $vm = $vms[$names.Vm[$RoleName]]
    if (-not $vm -or $vm.power -ne 'VM running') {
        throw "$($names.Vm[$RoleName]) isn't running. Start it: az vm start -g $($names.CoreResourceGroup) -n $($names.Vm[$RoleName])"
    }
    $vm
}

# Copies folders under config/ (and optionally game/) to /opt/p4lab on a VM, replacing what's there.
function Copy-LabConfig($Target, [string[]] $ConfigFolders, [switch] $Game, [string] $Jump) {
    $hop = @{}; if ($Jump) { $hop.Jump = $Jump }
    Invoke-LabSsh @ssh @hop -Target $Target -Command 'cloud-init status --wait >/dev/null; rm -rf /tmp/p4lab-stage && mkdir -p /tmp/p4lab-stage/config' -Check | Out-Null
    foreach ($folder in $ConfigFolders) {
        Copy-LabDirectory @ssh @hop -Target $Target -LocalPath (Join-Path $repo 'config' $folder) -RemotePath '/tmp/p4lab-stage/config/'
    }
    if ($Game) { Copy-LabDirectory @ssh @hop -Target $Target -LocalPath (Join-Path $repo 'game') -RemotePath '/tmp/p4lab-stage/' }
    $move = @('set -e', 'sudo install -d -m 755 /opt/p4lab/config')
    foreach ($folder in $ConfigFolders) { $move += "sudo rm -rf /opt/p4lab/config/$folder && sudo mv /tmp/p4lab-stage/config/$folder /opt/p4lab/config/$folder" }
    if ($Game) { $move += 'sudo rm -rf /opt/p4lab/game && sudo mv /tmp/p4lab-stage/game /opt/p4lab/game && sudo rm -rf /opt/p4lab/game/assets /opt/p4lab/game/out' }
    $move += 'sudo chown -R root:root /opt/p4lab', 'sudo find /opt/p4lab -name "*.sh" -exec chmod 755 {} +'
    Invoke-LabSsh @ssh @hop -Target $Target -Command ($move -join "`n") -Check | Out-Null
}

# Appends this deployment's values to a settings file on the VM. Values aren't secret.
function Add-LabSetting($Target, [string] $File, [string[]] $Lines) {
    $text = (@('', '# Added by scripts/Invoke-Configure.ps1 for this deployment.') + $Lines) -join "`n"
    # stdin from Windows may end in CRLF: strip it on the way in.
    Invoke-LabSsh @ssh -Target $Target -Command "tr -d '\r' | sudo tee -a $File >/dev/null" -InputText $text -Check | Out-Null
}

function Invoke-Remote($Target, [string] $Command, [string] $What) {
    Invoke-LabSsh @ssh -Target $Target -Command $Command -Stream | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "$What failed (output above)." }
}

function Get-P4Fingerprint {
    $vm = Get-RunningVm 'p4'
    $r = Invoke-LabSsh @ssh -Target $vm.publicIp -Command 'sudo -u perforce env P4SSLDIR=/p4/ssl "$(systemctl show -p ExecStart p4d | grep -o "path=[^ ;]*" | cut -d= -f2)" -Gf' -Check
    $fp = [regex]::Match($r.Output, '([0-9A-F]{2}:){19,}[0-9A-F]{2}').Value
    if (-not $fp) { throw "Couldn't read the P4 server's TLS fingerprint. Configure the p4 role first." }
    $fp
}

$results = [System.Collections.Generic.List[object]]::new()

# ---- p4 ------------------------------------------------------------------------------------------
if ('p4' -in $Role) {
    $vm = Get-RunningVm 'p4'
    if ($PSCmdlet.ShouldProcess("$($vm.name) ($($vm.publicIp))", 'Install and configure P4 Server from config/p4')) {
        Write-Step "$($vm.name): copying config/p4, config/common and game/"
        Copy-LabConfig $vm.publicIp -ConfigFolders 'common', 'p4' -Game
        Add-LabSetting $vm.publicIp '/opt/p4lab/config/p4/p4lab.env' @(
            "KEY_VAULT_NAME=$($names.KeyVault)", "STORAGE_ACCOUNT=$($names.StorageAccount)", "P4_FQDN=$($vm.fqdn)")
        Write-Step "$($vm.name): install-p4d.sh"
        Invoke-Remote $vm.publicIp 'sudo P4LAB_ENV=/opt/p4lab/config/p4/p4lab.env /opt/p4lab/config/p4/install-p4d.sh' 'install-p4d.sh'
        if ($FreshP4) {
            Write-Information '-FreshP4: not restoring any backup.' -InformationAction Continue
        } else {
            # A new server (new VM, new data disk) gets the latest backup, so you continue where
            # the last session's Remove-Lab backup left off. Does nothing on a server that
            # already holds lab data, or when there's no backup yet.
            Write-Step "$($vm.name): restore the latest backup, if this is a new server"
            Invoke-Remote $vm.publicIp 'sudo /opt/p4lab/config/p4/backup/p4-restore.sh latest --yes --if-new-server' 'p4-restore.sh'
        }
        Write-Step "$($vm.name): seed-p4.sh"
        Invoke-Remote $vm.publicIp 'sudo /opt/p4lab/config/p4/seed-p4.sh' 'seed-p4.sh'
        Write-Step "$($vm.name): seed-game.sh"
        Invoke-Remote $vm.publicIp 'sudo /opt/p4lab/config/p4/seed-game.sh /opt/p4lab/game' 'seed-game.sh'
        $results.Add([pscustomobject]@{ Role = 'p4'; Result = "ssl:$($vm.fqdn):1666"; Fingerprint = (Get-P4Fingerprint); NextStep = "p4 -p ssl:$($vm.fqdn):1666 trust   (compare the fingerprint first)" })
    }
}

# ---- agents --------------------------------------------------------------------------------------
if ('agents' -in $Role) {
    $jenkins = Get-RunningVm 'jenkins'
    $agent = Get-RunningVm 'agent'
    $pub = Get-LabKeyVaultSecretValue -VaultName $names.KeyVault -Name 'jenkins-agent-ssh-pubkey'
    if (-not $pub) { throw 'Key Vault has no jenkins-agent-ssh-pubkey. Run scripts/New-LabSecrets.ps1 first.' }
    $pubText = [System.Net.NetworkCredential]::new('', $pub).Password   # a PUBLIC key: not secret
    if ($PSCmdlet.ShouldProcess("$($agent.name) (via $($jenkins.name))", 'Create the jenkins account for the SSH agent')) {
        Write-Step "$($agent.name): setup-agent-linux.sh (through $($jenkins.name))"
        Copy-LabConfig $agent.privateIp -ConfigFolders 'jenkins' -Jump $jenkins.publicIp
        $r = Invoke-LabSsh @ssh -Jump $jenkins.publicIp -Target $agent.privateIp -Command 'sudo /opt/p4lab/config/jenkins/setup-agent-linux.sh' -InputText $pubText
        if ($r.Exit -ne 0) { throw "setup-agent-linux.sh failed: $($r.Output)" }
        $results.Add([pscustomobject]@{ Role = 'agent-linux'; Result = ($r.Output -split "`n")[-1] })
    }
    $win = $vms[$names.Vm.agent_windows]
    if ($win -and $PSCmdlet.ShouldProcess($win.name, 'Install OpenSSH, the jenkins account, JDK 21 and Python (Run Command)')) {
        Write-Step "$($win.name): install-agent.ps1 (Azure Run Command; takes several minutes)"
        $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($pubText.Trim()))
        $out = Invoke-Az vm run-command invoke --resource-group $names.CoreResourceGroup --name $win.name --command-id RunPowerShellScript `
            --scripts "@$(Join-Path $repo 'config' 'windows-agent' 'install-agent.ps1')" --parameters "PublicKeyBase64=$b64" --output json -Json
        $messages = ($out.value | ForEach-Object message) -join "`n"
        if ($messages -match '(?m)^(Exception|.*Error)') { throw "install-agent.ps1 reported an error:`n$messages" }
        $results.Add([pscustomobject]@{ Role = 'agent-windows'; Result = ($messages -split "`n" | Where-Object { $_ -match 'ready' } | Select-Object -First 1) })
    }
}

# ---- jenkins -------------------------------------------------------------------------------------
if ('jenkins' -in $Role) {
    $vm = Get-RunningVm 'jenkins'
    if ($PSCmdlet.ShouldProcess("$($vm.name) ($($vm.publicIp))", 'Install and configure Jenkins from config/jenkins')) {
        $fingerprint = Get-P4Fingerprint
        Write-Step "$($vm.name): copying config/jenkins and config/common"
        Copy-LabConfig $vm.publicIp -ConfigFolders 'common', 'jenkins'
        $settings = @("KEY_VAULT_NAME=$($names.KeyVault)", "STORAGE_ACCOUNT=$($names.StorageAccount)", "P4_TRUST_FINGERPRINT=$fingerprint")
        if ($vms[$names.Vm.agent_windows]) { $settings += "WINDOWS_AGENT_HOST=$($names.Vm.agent_windows).p4lab.internal" }
        Add-LabSetting $vm.publicIp '/opt/p4lab/config/jenkins/jenkins.env' $settings
        Write-Step "$($vm.name): install-jenkins.sh"
        Invoke-Remote $vm.publicIp 'sudo P4LAB_ENV=/opt/p4lab/config/jenkins/jenkins.env /opt/p4lab/config/jenkins/install-jenkins.sh' 'install-jenkins.sh'

        # The P4 trigger's token. The vault outlives Jenkins (a new controller every session),
        # so a stored token may belong to a Jenkins that no longer exists: test it against this
        # one (the token goes to curl on stdin) and create a new one only if it's refused.
        $tokenWorks = $false
        $stored = Get-LabKeyVaultSecretValue -VaultName $names.KeyVault -Name 'jenkins-p4-trigger-token'
        if ($stored) {
            $probe = "user = `"p4-trigger:$([System.Net.NetworkCredential]::new('', $stored).Password)`""
            $check = Invoke-LabSsh @ssh -Target $vm.publicIp -Command 'curl -sf -K - http://localhost:8080/whoAmI/api/json' -InputText $probe
            $tokenWorks = ($check.Exit -eq 0 -and $check.Output -match '"name"\s*:\s*"p4-trigger"')
            $probe = $null; $stored = $null
        }
        if (-not $tokenWorks) {
            Write-Step "$($vm.name): creating the P4 trigger's API token (stored in Key Vault, not shown)"
            $r = Invoke-LabSsh @ssh -Target $vm.publicIp -Command 'sudo /opt/p4lab/config/jenkins/new-trigger-token.sh 2>/dev/null'
            $token = ($r.Output -split "`n")[-1].Trim()
            if ($r.Exit -ne 0 -or $token -notmatch '^[0-9a-f]{32,}$') { throw 'new-trigger-token.sh failed. Run it on the Jenkins VM to see why (it prints a token on success).' }
            Set-LabKeyVaultSecret -VaultName $names.KeyVault -Name 'jenkins-p4-trigger-token' -Value (ConvertTo-SecureString -AsPlainText -Force $token) | Out-Null
            $token = $null; $r = $null
        }
        $results.Add([pscustomobject]@{ Role = 'jenkins'; Result = 'running'; NextStep = "ssh -i $SshKeyPath -L 8080:localhost:8080 $AdminUsername@$($vm.publicIp), then http://localhost:8080 (user admin, password: Key Vault jenkins-admin-password)" })
    }
}

$results
