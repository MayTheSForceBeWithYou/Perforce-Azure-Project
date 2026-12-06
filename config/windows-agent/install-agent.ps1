#Requires -Version 5.1
<#
.SYNOPSIS
    Prepares the optional Windows build agent (vm-agent-win-01) for Jenkins.

.DESCRIPTION
    Runs ON the Windows VM, as SYSTEM, through Azure's Run Command (Invoke-Configure.ps1 sends
    it with 'az vm run-command invoke'). Idempotent. Steps:

      1. OpenSSH Server (a Windows Server feature), started automatically. The Jenkins
         controller starts the agent over SSH, exactly as on Linux; no inbound agent port.
      2. A local, non-administrator account 'jenkins' with a random password nobody knows:
         it can only log in with the controller's SSH key.
      3. The controller's PUBLIC key in that account's authorized_keys (the only parameter).
      4. Microsoft Build of OpenJDK 21 and Python 3.13, each installer checked for a valid
         Authenticode signature from the expected publisher before it runs.

    SECURITY: the parameter is a public key, which isn't secret. Run Command parameters are
    stored with the VM's run history, so never pass a secret this way.

.PARAMETER PublicKeyBase64
    The agent public key (Key Vault: jenkins-agent-ssh-pubkey), base64-encoded so it survives
    Run Command's parameter quoting.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'A random password generated here and never stored: the account logs in by SSH key only.')]
param([Parameter(Mandatory)][string] $PublicKeyBase64)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$jdkUrl = 'https://aka.ms/download-jdk/microsoft-jdk-21-windows-x64.msi'
$pythonVersion = '3.13.15'
$pythonUrl = "https://www.python.org/ftp/python/$pythonVersion/python-$pythonVersion-amd64.exe"
$jdkHome = 'C:\Program Files\Microsoft\jdk-21'
$agentRoot = 'C:\jenkins\agent'

function Get-VerifiedInstaller([string] $Url, [string] $Publisher) {
    $file = Join-Path $env:TEMP ([IO.Path]::GetFileName(([uri]$Url).AbsolutePath))
    Invoke-WebRequest -Uri $Url -OutFile $file -UseBasicParsing
    $sig = Get-AuthenticodeSignature -FilePath $file
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch $Publisher) {
        Remove-Item $file -Force
        throw "Installer from $Url isn't validly signed by $Publisher (status $($sig.Status), signer $($sig.SignerCertificate.Subject)). Not installing."
    }
    $file
}

# 1. OpenSSH Server
$cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*'
if ($cap.State -ne 'Installed') { Add-WindowsCapability -Online -Name $cap.Name | Out-Null }
Set-Service sshd -StartupType Automatic
Start-Service sshd
if (-not (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue)) {
    # SECURITY: Windows firewall rule; the Azure NSG still limits port 22 to the controller.
    New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow | Out-Null
}

# 2. The jenkins account
if (-not (Get-LocalUser -Name jenkins -ErrorAction SilentlyContinue)) {
    $bytes = New-Object byte[] 32
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $random = ConvertTo-SecureString ([Convert]::ToBase64String($bytes) + 'Aa1!') -AsPlainText -Force
    New-LocalUser -Name jenkins -Password $random -PasswordNeverExpires -UserMayNotChangePassword -Description 'Jenkins build agent (SSH key login only)' | Out-Null
}

# 3. authorized_keys, readable only by jenkins, SYSTEM and Administrators (sshd checks this)
$key = [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($PublicKeyBase64)).Trim()
if ($key -notmatch '^ssh-(ed25519|rsa) [A-Za-z0-9+/=]+') { throw 'PublicKeyBase64 is not an SSH public key.' }
$sshDir = 'C:\Users\jenkins\.ssh'
New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
Set-Content -Path "$sshDir\authorized_keys" -Value $key -Encoding ascii
& icacls.exe 'C:\Users\jenkins' /setowner jenkins /T /C /Q | Out-Null
& icacls.exe $sshDir /inheritance:r /grant 'jenkins:(OI)(CI)F' 'SYSTEM:(OI)(CI)F' 'Administrators:(OI)(CI)F' /T /C /Q | Out-Null

# 4. Java and Python
if (-not (Test-Path "$jdkHome\bin\java.exe")) {
    $msi = Get-VerifiedInstaller $jdkUrl 'Microsoft Corporation'
    $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i `"$msi`" /qn ADDLOCAL=FeatureMain,FeatureEnvironment,FeatureJavaHome INSTALLDIR=`"$jdkHome`""
    if ($p.ExitCode -ne 0) { throw "JDK install failed (msiexec exit $($p.ExitCode))" }
}
if (-not (Get-Command python.exe -ErrorAction SilentlyContinue)) {
    $exe = Get-VerifiedInstaller $pythonUrl 'Python Software Foundation'
    $p = Start-Process $exe -Wait -PassThru -ArgumentList '/quiet', 'InstallAllUsers=1', 'PrependPath=1', 'Include_test=0'
    if ($p.ExitCode -ne 0) { throw "Python install failed (exit $($p.ExitCode))" }
}

New-Item -ItemType Directory -Force -Path $agentRoot | Out-Null
& icacls.exe 'C:\jenkins' /grant 'jenkins:(OI)(CI)M' /T /C /Q | Out-Null
"Windows agent ready: sshd $((Get-Service sshd).Status), Java $(& "$jdkHome\bin\java.exe" -version 2>&1 | Select-Object -First 1), Python $pythonVersion"
