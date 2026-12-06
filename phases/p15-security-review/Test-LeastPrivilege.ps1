#Requires -Version 7.4
<#
.SYNOPSIS
    Tests what each VM's managed identity can really do, against what the design says it
    should: reads a secret or writes a blob as that VM, and compares the HTTP status.

.DESCRIPTION
    Phase 15. Each probe runs ON a lab VM (over SSH, like the phase 14 faults), so it uses
    that VM's own identity through its instance metadata service: the only honest way to
    test an identity's permissions.

      probe-secret      reads a Key Vault secret and prints only the HTTP status; the value
                        never leaves curl
      probe-blob-write  writes security-probe/<host>.txt and deletes it again if allowed
                        (blob soft delete keeps the deleted probe 7 days; it's 14 bytes)

    Result for each probe:
      as designed  the status is what the design intends
      FINDING      the status is what the deployed design gives, but it's broader than the
                   identity needs: a known, accepted risk the lesson explains
      UNEXPECTED   anything else: the deployment differs from the design. Investigate.

    Writes nothing else. Exit 1 if any probe is UNEXPECTED.

.EXAMPLE
    ./phases/p15-security-review/Test-LeastPrivilege.ps1
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9]{2,6}$')]
    [string] $Environment = 'lab',
    [string] $AdminUsername = 'p4labadmin',
    [string] $SshKeyPath = (Join-Path $HOME '.ssh' 'p4lab_ed25519')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..' 'p14-failure-injection' 'FaultLab.ps1')
$lab = Get-FaultLab -Environment $Environment -AdminUsername $AdminUsername -SshKeyPath $SshKeyPath
$kv = $lab.Names.KeyVault
$sa = $lab.Names.StorageAccount

# Expected: the HTTP status the deployed design gives. Finding: why that's broader than needed.
$probes = @(
    @{ Role = 'agent'; Action = 'probe-secret'; Target = "$kv/jenkins-admin-password"; Expected = 403; Why = 'agents have no Key Vault role' }
    @{ Role = 'agent'; Action = 'probe-blob-write'; Target = "$sa/p4-backups"; Expected = 403; Why = 'agent roles are scoped to two containers' }
    @{ Role = 'agent'; Action = 'probe-blob-write'; Target = "$sa/build-metadata"; Expected = 201; Why = 'publishing build records is its job' }
    @{ Role = 'jenkins'; Action = 'probe-secret'; Target = "$kv/jenkins-admin-password"; Expected = 200; Why = 'its own secret' }
    @{ Role = 'jenkins'; Action = 'probe-secret'; Target = "$kv/p4-admin-password"; Expected = 200; Finding = 'Key Vault Secrets User on the whole vault: Jenkins can read the P4 super user password' }
    @{ Role = 'jenkins'; Action = 'probe-blob-write'; Target = "$sa/artifacts"; Expected = 403; Why = 'the controller never publishes' }
    @{ Role = 'p4'; Action = 'probe-secret'; Target = "$kv/p4-dev1-password"; Expected = 200; Why = 'seeds and rotates P4 passwords' }
    @{ Role = 'p4'; Action = 'probe-secret'; Target = "$kv/jenkins-admin-password"; Expected = 200; Finding = 'Key Vault Secrets User on the whole vault: the P4 VM can read the Jenkins admin password' }
    @{ Role = 'p4'; Action = 'probe-blob-write'; Target = "$sa/p4-backups"; Expected = 201; Why = 'uploads backups' }
    @{ Role = 'p4'; Action = 'probe-blob-write'; Target = "$sa/artifacts"; Expected = 403; Why = 'P4 role is scoped to p4-backups' }
)

$results = foreach ($p in $probes) {
    $out = Invoke-FaultAction -Lab $lab -Role $p.Role -Action $p.Action -Argument $p.Target -PassThru
    $m = [regex]::Match(($out -join "`n"), 'PROBE (\d{3})')
    $status = if ($m.Success) { [int]$m.Groups[1].Value } else { 0 }
    $verdict = if ($status -ne $p.Expected) { 'UNEXPECTED' } elseif ($p.ContainsKey('Finding')) { 'FINDING' } else { 'as designed' }
    [pscustomobject]@{
        Identity = $lab.Names.Vm[$p.Role]
        Tries    = "$($p.Action -replace '^probe-', '') $($p.Target -replace '^[^/]+/', '')"
        Status   = $status
        Expected = $p.Expected
        Result   = $verdict
        Note     = if ($p.ContainsKey('Finding')) { $p.Finding } else { $p.Why }
    }
}

$results | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Output
$unexpected = @($results | Where-Object Result -EQ 'UNEXPECTED').Count
$findings = @($results | Where-Object Result -EQ 'FINDING').Count
Write-Output "$($results.Count) probes: $unexpected unexpected, $findings known finding(s)."
if ($unexpected) { exit 1 }
