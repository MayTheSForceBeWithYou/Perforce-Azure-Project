#Requires -Version 7.4
<#
.SYNOPSIS
    Opens the Jenkins web UI on your workstation through an SSH tunnel, with the admin
    password on the clipboard for 60 seconds.

.DESCRIPTION
    Jenkins listens on 8080, which no NSG rule opens to the internet (Test-Exposure.ps1 fails
    if one does). You reach it through SSH instead:

      ssh -N -L 8080:localhost:8080 p4labadmin@<Jenkins public IP>

    forwards http://localhost:8080 on this machine to port 8080 on the Jenkins VM, inside the
    encrypted SSH connection your key already authenticates.

    The admin password is read from Key Vault (jenkins-admin-password) and put on the
    clipboard, never on the screen or a command line, and the clipboard is cleared after 60
    seconds. If Windows clipboard history (Win+V) is on, it keeps a copy: clear it there.

    The tunnel stays open until you press Ctrl+C.

    Needs: Jenkins configured (scripts/Invoke-Configure.ps1 -Role jenkins) and your IP allowed
    (scripts/Update-AccessIp.ps1).

.PARAMETER LocalPort
    The port on this machine. Change it if 8080 is already in use here.

.EXAMPLE
    ./scripts/Open-LabJenkins.ps1
    # then browse to http://localhost:8080 and sign in as admin (paste the password)
#>
[CmdletBinding()]
param(
    [ValidateRange(1024, 65535)]
    [int] $LocalPort = 8080,

    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',

    [string] $AdminUsername = 'p4labadmin',

    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'LabCommon.ps1')

$ctx = Get-LabAzureContext -Environment $Environment
$vm = (Get-LabVm -Names $ctx.Names)[$ctx.Names.Vm.jenkins]
if (-not $vm -or $vm.power -ne 'VM running') { throw "$($ctx.Names.Vm.jenkins) isn't running." }

$pw = Get-LabKeyVaultSecretValue -VaultName $ctx.Names.KeyVault -Name 'jenkins-admin-password'
if (-not $pw) { throw 'Key Vault has no jenkins-admin-password. Run scripts/New-LabSecrets.ps1.' }
[System.Net.NetworkCredential]::new('', $pw).Password | Set-Clipboard
$pw = $null

$sshArgs = (Get-LabSshArgument -KeyPath $SshKeyPath) + @('-N', '-L', "${LocalPort}:localhost:8080", "$AdminUsername@$($vm.publicIp)")
Write-Information -InformationAction Continue "Tunnel: http://localhost:$LocalPort -> $($ctx.Names.Vm.jenkins):8080. Sign in as admin; the password is on the clipboard for 60 seconds."
Write-Information -InformationAction Continue 'Press Ctrl+C to close the tunnel.'
# Start-Process joins its arguments with spaces, so quote any that contain one (a key path under
# a profile folder like "C:\Users\First Last").
$quoted = $sshArgs | ForEach-Object { if ($_ -match '\s') { '"{0}"' -f $_ } else { $_ } }
$ssh = Start-Process -FilePath ssh -ArgumentList $quoted -NoNewWindow -PassThru
try {
    if (-not $ssh.WaitForExit(60000)) { Set-Clipboard -Value ' ' }
    $ssh.WaitForExit()
    if ($ssh.ExitCode -ne 0) { throw "ssh exited with $($ssh.ExitCode): is your IP allowed (Update-AccessIp.ps1), and is local port $LocalPort free?" }
} finally {
    Set-Clipboard -Value ' '
    if (-not $ssh.HasExited) { $ssh.Kill() }
}
