#Requires -Version 7.4
<#
.SYNOPSIS
    Installs the P4 command-line client (p4.exe) for Windows, the same release as the lab's
    server, after checking it against Perforce's published SHA-256.

.DESCRIPTION
    Downloads p4.exe from ftp.perforce.com for the given release, compares its SHA-256 with
    the release's SHA256SUMS file, reports its Authenticode signature, copies it to a folder
    in your profile, and adds that folder to your user PATH (asking first). Nothing needs
    administrator rights.

    Why not winget: the winget package for P4V (which includes p4) was at 2024.2 when this was
    written, older than the lab's 2026.2 server.

.PARAMETER Release
    Perforce release folder, e.g. r26.2.

.PARAMETER Destination
    Where p4.exe goes. Defaults to %LOCALAPPDATA%\Programs\p4lab.

.EXAMPLE
    ./scripts/Install-P4Client.ps1

.EXAMPLE
    ./scripts/Install-P4Client.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidatePattern('^r\d\d\.\d$')]
    [string] $Release = 'r26.2',

    [string] $Destination = (Join-Path $env:LOCALAPPDATA 'Programs' 'p4lab')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$base = "https://ftp.perforce.com/perforce/$Release/bin.ntx64"
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) "p4lab-p4-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $sums = Invoke-RestMethod -Uri "$base/SHA256SUMS" -TimeoutSec 30
    $want = ($sums -split "`n" | Where-Object { $_ -match '\s\*?p4\.exe\s*$' } | Select-Object -First 1) -replace '\s.*$', ''
    if ($want -notmatch '^[0-9a-f]{64}$') { throw "No p4.exe entry in $base/SHA256SUMS." }

    $exe = Join-Path $tmp 'p4.exe'
    Invoke-WebRequest -Uri "$base/p4.exe" -OutFile $exe -TimeoutSec 300
    $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLowerInvariant()
    if ($got -ne $want) { throw "p4.exe SHA-256 is $got, Perforce publishes $want. Not installing." }
    Write-Information "SHA-256 matches $base/SHA256SUMS ($want)." -InformationAction Continue

    $sig = Get-AuthenticodeSignature -FilePath $exe
    if ($sig.Status -eq 'HashMismatch') { throw 'p4.exe has a broken Authenticode signature. Not installing.' }
    Write-Information "Authenticode: $($sig.Status)$(if ($sig.SignerCertificate) { ", signed by $($sig.SignerCertificate.Subject)" })" -InformationAction Continue

    if ($PSCmdlet.ShouldProcess($Destination, 'Install p4.exe')) {
        New-Item -ItemType Directory -Force -Path $Destination | Out-Null
        Copy-Item -LiteralPath $exe -Destination (Join-Path $Destination 'p4.exe') -Force
    }
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (($userPath -split ';') -notcontains $Destination -and $PSCmdlet.ShouldProcess('user PATH', "Add $Destination")) {
        [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ";$Destination"), 'User')
        Write-Information 'Added to your user PATH: open a new terminal to use p4.' -InformationAction Continue
    }
    if (-not $WhatIfPreference) { & (Join-Path $Destination 'p4.exe') -V | Select-String '^Rev\.' }
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
