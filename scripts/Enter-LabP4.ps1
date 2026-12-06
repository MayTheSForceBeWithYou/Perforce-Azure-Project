#Requires -Version 7.4
<#
.SYNOPSIS
    Connects this terminal to the lab's P4 server as one of the lab users: sets P4PORT and
    P4USER, trusts the server's TLS fingerprint, and logs in with the password from Key Vault.

.DESCRIPTION
    1. P4PORT = ssl:<the P4 VM's public DNS name>:1666, P4USER = the user you choose. They're
       environment variables of this PowerShell process (and the programs it starts).
    2. Trust: the server's TLS fingerprint is read over SSH, from the server itself (a channel
       you already trust through the VM's SSH host key), then installed with 'p4 trust -i'.
       If what the server presents on 1666 doesn't match, p4 refuses to connect: that's the
       protection against a man in the middle.
    3. Login: the user's password is read from Key Vault and piped to 'p4 login' on standard
       input. It's never printed or put on a command line. The ticket p4 receives is stored
       in %USERPROFILE%\p4tickets.txt and lasts 12 hours (the group's Timeout).

    Switch user any time by running it again with another -User.

    Needs: P4 configured (scripts/Invoke-Configure.ps1 -Role p4), p4.exe on PATH
    (scripts/Install-P4Client.ps1), and your IP allowed (scripts/Update-AccessIp.ps1).

.PARAMETER User
    p4admin (super user), dev1 (programmer) or artist1 (artist).

.EXAMPLE
    ./scripts/Enter-LabP4.ps1 -User dev1
    p4 info
#>
[CmdletBinding()]
param(
    [ValidateSet('p4admin', 'dev1', 'artist1')]
    [string] $User = 'p4admin',

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [string] $AdminUsername = 'p4labadmin',

    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

if (-not (Get-Command p4 -ErrorAction SilentlyContinue)) { throw 'p4 is not on PATH. Run scripts/Install-P4Client.ps1, then open a new terminal.' }
$ctx = Get-LabAzureContext -Environment $Environment
$vm = (Get-LabVm -Names $ctx.Names)[$ctx.Names.Vm.p4]
if (-not $vm -or $vm.power -ne 'VM running') { throw "$($ctx.Names.Vm.p4) isn't running." }

$env:P4PORT = "ssl:$($vm.fqdn):1666"
$env:P4USER = $User

# 1. Trust the fingerprint the server reports about itself, over SSH.
$r = Invoke-LabSsh -User $AdminUsername -KeyPath $SshKeyPath -Target $vm.publicIp -Check `
    -Command 'sudo -u perforce env P4SSLDIR=/p4/ssl "$(systemctl show -p ExecStart p4d | grep -o "path=[^ ;]*" | cut -d= -f2)" -Gf'
$fingerprint = [regex]::Match($r.Output, '([0-9A-F]{2}:){19,}[0-9A-F]{2}').Value
if (-not $fingerprint) { throw 'Could not read the TLS fingerprint from the P4 server. Is P4 configured (Invoke-Configure.ps1 -Role p4)?' }
& p4 trust -i $fingerprint -f | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'p4 trust failed (output above).' }

# 2. Log in with the password from Key Vault.
$secret = @{ p4admin = 'p4-admin-password'; dev1 = 'p4-dev1-password'; artist1 = 'p4-artist1-password' }[$User]
$pw = Get-LabKeyVaultSecretValue -VaultName $ctx.Names.KeyVault -Name $secret
if (-not $pw) { throw "Key Vault has no $secret." }
$out = [System.Net.NetworkCredential]::new('', $pw).Password | & p4 login 2>&1 | Out-String
$pw = $null
if ($LASTEXITCODE -ne 0) { throw "p4 login failed for ${User}: $($out.Trim())" }

[pscustomobject]@{
    P4PORT      = $env:P4PORT
    P4USER      = $env:P4USER
    Fingerprint = $fingerprint
    Result      = ($out.Trim() -split "`n")[-1]
}
