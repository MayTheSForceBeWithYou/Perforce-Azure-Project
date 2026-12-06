#Requires -Version 7.4
<#
.SYNOPSIS
    Checks that the deployed lab works, end to end, as far as it's been built. Read-only.

.DESCRIPTION
    Each check prints PASS, WARN or FAIL with a fix. Exit 1 if anything FAILs.

      Persist   resource group, storage firewall, the three containers, every lab secret in
                Key Vault
      Access    your current public IP is the one the NSG allows
      Core      (skipped between sessions) VMs running, SSH reachable, cloud-init finished
                on each VM
      P4        port 1666 answers, p4d and the backup timer are running, free-tier usage
      Jenkins   answers on 8080 (checked on the VM), every agent online, trigger token present
      Exposure  scripts/Test-Exposure.ps1


    SSH checks use your lab key and accept each VM's host key the first time
    (StrictHostKeyChecking=accept-new). A changed host key later still fails, which is what
    you want: a rebuilt VM has a new key, so remove its old line from ~/.ssh/known_hosts.

.PARAMETER AdminUsername
    VM admin user. Must match admin_username in the core stack.

.PARAMETER SshKeyPath
    Private half of your lab SSH key.

.PARAMETER SkipSsh
    Skip the checks that log in to the VMs.

.EXAMPLE
    ./scripts/Test-LabHealth.ps1
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [string] $AdminUsername = 'p4labadmin',

    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519'),

    [switch] $SkipSsh
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$results = [System.Collections.Generic.List[object]]::new()
function Add-Result([ValidateSet('PASS', 'WARN', 'FAIL')] $Status, $Name, $Detail = '', $Fix = '') {
    $results.Add([pscustomobject]@{ Status = $Status; Check = $Name; Detail = $Detail; Fix = $Fix })
}

$ctx = Get-LabAzureContext -Environment $Environment
$names = $ctx.Names

# ---- Persist -------------------------------------------------------------------------------
if ((Invoke-Az group exists --name $names.PersistResourceGroup) -ne 'true') {
    Add-Result FAIL 'Persist resource group' "$($names.PersistResourceGroup) not found" 'scripts/Deploy-Lab.ps1 -Stack persist'
} else {
    Add-Result PASS 'Persist resource group' $names.PersistResourceGroup
    $sa = Invoke-Az storage account show --name $names.StorageAccount --resource-group $names.PersistResourceGroup --output json -Json
    if ($sa.networkRuleSet.defaultAction -eq 'Deny') { Add-Result PASS 'Storage firewall' 'default action Deny' }
    else { Add-Result FAIL 'Storage firewall' "default action $($sa.networkRuleSet.defaultAction)" 'Re-apply the persist stack' }

    $containers = @(Invoke-Az storage container-rm list --storage-account $names.StorageAccount --resource-group $names.PersistResourceGroup --query '[].name' --output json -Json)
    $missing = @('p4-backups', 'artifacts', 'build-metadata' | Where-Object { $_ -notin $containers })
    if ($missing) { Add-Result FAIL 'Storage containers' "missing: $($missing -join ', ')" 'Re-apply the persist stack' }
    else { Add-Result PASS 'Storage containers' ($containers -join ', ') }

    # ---- Access ----------------------------------------------------------------------------
    $current = $null
    try { $current = Get-LabWorkstationIp } catch { Add-Result WARN 'Workstation IP' "couldn't detect it: $_" }
    if ($current) {
        $allowed = Invoke-Az network nsg rule show --resource-group $names.PersistResourceGroup --nsg-name $names.NetworkSecurityGroup.p4 --name allow-ssh-from-workstation --query sourceAddressPrefix --output tsv
        if ($allowed -eq $current) { Add-Result PASS 'Workstation IP allowed' $current }
        else { Add-Result FAIL 'Workstation IP allowed' "NSG allows $allowed, you are $current" 'scripts/Update-AccessIp.ps1' }
    }

    # ---- Secrets (the vault is in the persist stack) --------------------------------------
    try {
        $have = Get-LabKeyVaultSecretName -VaultName $names.KeyVault
        $want = @((Get-LabSecretCatalog).Name) + 'jenkins-agent-ssh-pubkey'
        $missing = @($want | Where-Object { $_ -notin $have })
        if ($missing) { Add-Result FAIL 'Key Vault secrets' "missing: $($missing -join ', ')" 'scripts/New-LabSecrets.ps1' }
        else { Add-Result PASS 'Key Vault secrets' "$($want.Count) present" }
        if ('jenkins-p4-trigger-token' -in $have) { Add-Result PASS 'P4 trigger token' 'in Key Vault' }
        else { Add-Result WARN 'P4 trigger token' "not created yet: submits won't start builds" 'scripts/Invoke-Configure.ps1 -Role jenkins' }
    } catch {
        Add-Result FAIL 'Key Vault secrets' "can't list $($names.KeyVault): $_" 'Check your IP (Update-AccessIp.ps1) and your Key Vault Secrets Officer role'
    }
}

# ---- Core ----------------------------------------------------------------------------------
if ((Invoke-Az group exists --name $names.CoreResourceGroup) -ne 'true') {
    Add-Result WARN 'Core resource group' "$($names.CoreResourceGroup) not found: normal between sessions" 'scripts/Deploy-Lab.ps1 to start a session'
} else {
    Add-Result PASS 'Core resource group' $names.CoreResourceGroup
    $vms = @(Invoke-Az vm list --resource-group $names.CoreResourceGroup --show-details --query '[].{name:name, power:powerState, publicIp:publicIps, privateIp:privateIps}' --output json -Json)
    $byName = @{}; foreach ($vm in $vms) { $byName[$vm.name] = $vm }
    foreach ($role in 'p4', 'jenkins', 'agent') {
        $vm = $byName[$names.Vm[$role]]
        if (-not $vm) { Add-Result FAIL "VM $($names.Vm[$role])" 'not found' 'Re-apply the core stack' }
        elseif ($vm.power -ne 'VM running') { Add-Result FAIL "VM $($vm.name)" $vm.power "az vm start -g $($names.CoreResourceGroup) -n $($vm.name)   (auto-shutdown may have stopped it)" }
        else { Add-Result PASS "VM $($vm.name)" "running, public $($vm.publicIp), private $($vm.privateIp)" }
    }

    $p4 = $byName[$names.Vm.p4]; $jenkins = $byName[$names.Vm.jenkins]; $agent = $byName[$names.Vm.agent]
    foreach ($vm in @($p4, $jenkins) | Where-Object { $_ -and $_.publicIp }) {
        if (Test-Connection -TargetName $vm.publicIp -TcpPort 22 -TimeoutSeconds 5 -Quiet) { Add-Result PASS "SSH port $($vm.name)" "$($vm.publicIp):22 open" }
        else { Add-Result FAIL "SSH port $($vm.name)" "$($vm.publicIp):22 not reachable" 'Is your IP current (Update-AccessIp.ps1)? Is the VM running?' }
    }
    if ($p4 -and $p4.publicIp) {
        if (Test-Connection -TargetName $p4.publicIp -TcpPort 1666 -TimeoutSeconds 5 -Quiet) { Add-Result PASS 'P4 port' "$($p4.publicIp):1666 open" }
        else { Add-Result WARN 'P4 port' "$($p4.publicIp):1666 not answering" 'Normal until Invoke-Configure.ps1 has installed P4 Server' }
    }

    if ($SkipSsh) {
        Add-Result WARN 'cloud-init' 'skipped (-SkipSsh)'
    } elseif (-not (Test-Path -LiteralPath $SshKeyPath)) {
        Add-Result WARN 'cloud-init' "no SSH key at $SshKeyPath" 'Pass -SshKeyPath'
    } else {
        $targets = @(
            if ($p4) { @{ Vm = $p4; Address = $p4.publicIp; Jump = $null } }
            if ($jenkins) { @{ Vm = $jenkins; Address = $jenkins.publicIp; Jump = $null } }
            # The agent has no SSH rule from the internet: reach it through Jenkins.
            if ($agent -and $jenkins) { @{ Vm = $agent; Address = $agent.privateIp; Jump = $jenkins.publicIp } }
        )
        foreach ($t in $targets) {
            $r = Invoke-LabSsh -User $AdminUsername -KeyPath $SshKeyPath -Target $t.Address -Command 'cloud-init status' -Jump $t.Jump
            if ($r.Output -match 'status: done') { Add-Result PASS "cloud-init $($t.Vm.name)" 'done' }
            elseif ($r.Output -match 'status: running') { Add-Result WARN "cloud-init $($t.Vm.name)" 'still running' 'Wait a few minutes and run this again' }
            else { Add-Result FAIL "cloud-init $($t.Vm.name)" ($r.Output -split "`n" | Select-Object -Last 1) "ssh in and read /var/log/cloud-init-output.log" }
        }

        # Jenkins (configured by Invoke-Configure.ps1)
        if ($jenkins) {
            $jh = Invoke-LabSsh -User $AdminUsername -KeyPath $SshKeyPath -Target $jenkins.publicIp -Command 'test -x /opt/p4lab/config/jenkins/check-health.sh || exit 3; sudo /opt/p4lab/config/jenkins/check-health.sh'
            if ($jh.Exit -eq 3) { Add-Result WARN 'Jenkins' 'not configured yet' 'scripts/Invoke-Configure.ps1 -Role agents, jenkins' }
            else {
                foreach ($line in $jh.Output -split "`n" | Where-Object { $_ -match '^(PASS|FAIL) ' }) {
                    $status, $what = $line -split ' ', 2
                    Add-Result $status 'Jenkins' $what $(if ($status -eq 'FAIL') { 'scripts/Invoke-Configure.ps1 -Role agents, jenkins' } else { '' })
                }
            }
        }

        # P4 Server (configured by Invoke-Configure.ps1)
        if ($p4) {
            $svc = Invoke-LabSsh -User $AdminUsername -KeyPath $SshKeyPath -Target $p4.publicIp -Command 'test -f /etc/systemd/system/p4d.service || exit 3; systemctl is-active p4d p4-backup.timer'
            if ($svc.Exit -eq 3) { Add-Result WARN 'P4 service' 'not installed yet' 'scripts/Invoke-Configure.ps1 -Role p4' }
            elseif ($svc.Exit -eq 0) { Add-Result PASS 'P4 service' 'p4d and the backup timer are active' }
            elseif ($svc.Output -match 'inactive|unknown|failed') { Add-Result FAIL 'P4 service' ($svc.Output -replace "`n", ', ') 'scripts/Invoke-Configure.ps1   (or: ssh in, journalctl -u p4d -n 50)' }
            else { Add-Result FAIL 'P4 service' $svc.Output 'Check SSH access first' }

            if ($svc.Exit -eq 0) {
                $lic = Invoke-LabSsh -User $AdminUsername -KeyPath $SshKeyPath -Target $p4.publicIp -Command 'sudo /opt/p4lab/config/p4/admin/license-report.sh 2>&1 | head -n 2'
                if ($lic.Exit -eq 0) { Add-Result PASS 'P4 free-tier limits' ($lic.Output -replace '\s+', ' ') }
                else { Add-Result FAIL 'P4 free-tier limits' ($lic.Output -replace '\s+', ' ') 'sudo /opt/p4lab/config/p4/admin/remove-stale-workspaces.sh' }
            }
        }
    }
}

# ---- Exposure ------------------------------------------------------------------------------
if ((Invoke-Az group exists --name $names.PersistResourceGroup) -eq 'true') {
    $exposure = & (Join-Path $PSScriptRoot 'Test-Exposure.ps1') -Environment $Environment 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0) { Add-Result PASS 'Exposure policy' 'only your workstation is allowed in' }
    else { Add-Result FAIL 'Exposure policy' ($exposure.Trim() -split "`n" | Select-Object -Last 1) 'Run scripts/Test-Exposure.ps1 for the details' }
}

$results | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Output
$fails = @($results | Where-Object Status -EQ 'FAIL').Count
Write-Output "$fails failed, $(@($results | Where-Object Status -EQ 'WARN').Count) warning(s), $(@($results | Where-Object Status -EQ 'PASS').Count) passed."
if ($fails) { exit 1 }
exit 0
