#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Offline checks for the configuration under config/ (P4 Server). Needs no Azure and no P4
# server: these check syntax, structure and the rules the lab depends on (license budget,
# secrets in Key Vault only). The scripts themselves run on the VM.
#   Invoke-Pester ./tests

BeforeDiscovery {
    $script:root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    # Git for Windows' bash, or any bash on PATH.
    $bash = @('C:\Program Files\Git\bin\bash.exe', (Get-Command bash -ErrorAction SilentlyContinue).Source) |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    $script:shellScripts = @(@(Get-ChildItem (Join-Path $script:root 'config') -Recurse -Filter *.sh) + @(Get-ChildItem (Join-Path $script:root 'tests') -Recurse -Filter *.sh) + @(Get-ChildItem (Join-Path $script:root 'phases') -Recurse -Filter *.sh) |
            ForEach-Object { @{ Name = [System.IO.Path]::GetRelativePath($script:root, $_.FullName) -replace '\\', '/'; Path = $_.FullName; Bash = $bash } })
}

BeforeAll {
    $script:repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:p4 = Join-Path $script:repo 'config' 'p4'
    $script:specs = Join-Path $script:p4 'specs'
    . (Join-Path $script:repo 'scripts' 'lib' 'LabCommon.ps1')

    function Read-SpecField([string] $File, [string] $Field) {
        # Value of a one-line field ("User:<tab>dev1") or the indented lines under a block field.
        $lines = Get-Content $File
        $out = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match "^${Field}:\s*(.*)$") {
                if ($Matches[1]) { return $Matches[1].Trim() }
                for ($j = $i + 1; $j -lt $lines.Count -and $lines[$j] -match '^\s+\S'; $j++) { $out.Add($lines[$j].Trim()) }
                return $out.ToArray()
            }
        }
        $null
    }
}

Describe 'Shell script <Name>' -ForEach $script:shellScripts {
    It 'has a bash shebang and Unix line endings' {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        [System.Text.Encoding]::ASCII.GetString($bytes, 0, 19) | Should -Be '#!/usr/bin/env bash'
        $bytes -contains 13 | Should -BeFalse -Because 'a CR breaks bash on the VM'
    }
    It 'parses (bash -n)' {
        if (-not $Bash) { Set-ItResult -Skipped -Because 'no bash found'; return }
        $out = & $Bash -n ($Path -replace '\\', '/') 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
    }
    It 'passes shellcheck (when installed)' -Skip:(-not (Get-Command shellcheck -ErrorAction SilentlyContinue)) {
        $out = & shellcheck -x -S warning $Path 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
    }
}

Describe 'P4 spec files' {
    It 'have Unix line endings and tab-indented continuation lines' {
        foreach ($f in Get-ChildItem $script:specs -File) {
            [System.IO.File]::ReadAllBytes($f.FullName) -contains 13 | Should -BeFalse -Because $f.Name
            foreach ($line in Get-Content $f.FullName) {
                if ($line -match '^\s' -and $line.Trim()) { $line | Should -Match '^\t' -Because "$($f.Name): '$line'" }
            }
        }
    }
    It 'start with the field each spec type needs' {
        $want = @{ 'user-' = 'User'; 'group-' = 'Group'; 'protect' = 'Protections'; 'depot-' = 'Depot'; 'stream-' = 'Stream'; 'typemap' = 'TypeMap'; 'triggers' = 'Triggers' }
        foreach ($f in Get-ChildItem $script:specs -Filter *.txt | Where-Object Name -NE 'configurables.txt') {
            $key = $want.Keys | Where-Object { $f.Name.StartsWith($_) }
            $key | Should -Not -BeNullOrEmpty -Because "$($f.Name) needs a known prefix"
            Read-SpecField $f.FullName $want[$key] | Should -Not -BeNullOrEmpty -Because $f.Name
        }
    }
    It 'stay inside the free tier: at most 5 standard users' {
        $standard = @(Get-ChildItem $script:specs -Filter 'user-*.txt' | Where-Object { (Read-SpecField $_.FullName 'Type') -eq 'standard' })
        $standard.Count | Should -BeLessOrEqual 5
    }
    It 'give every user a password secret in the Key Vault catalog and in lib.sh' {
        $catalog = (Get-LabSecretCatalog).Name
        $lib = Get-Content (Join-Path $script:p4 'lib.sh') -Raw
        foreach ($f in Get-ChildItem $script:specs -Filter 'user-*.txt') {
            $user = Read-SpecField $f.FullName 'User'
            $lib | Should -Match "(?m)^\s+$([regex]::Escape($user))\) echo (\S+) ;;" -Because "secret_for_user must map $user"
            $catalog | Should -Contain ([regex]::Match($lib, "(?m)^\s+$([regex]::Escape($user))\) echo (\S+) ;;").Groups[1].Value)
        }
    }
    It 'only name users and groups that exist' {
        $users = @(Get-ChildItem $script:specs -Filter 'user-*.txt' | ForEach-Object { Read-SpecField $_.FullName 'User' })
        $groups = @(Get-ChildItem $script:specs -Filter 'group-*.txt' | ForEach-Object { Read-SpecField $_.FullName 'Group' })
        foreach ($f in Get-ChildItem $script:specs -Filter 'group-*.txt') {
            foreach ($u in @(Read-SpecField $f.FullName 'Users') + @(Read-SpecField $f.FullName 'Owners')) { $users | Should -Contain $u -Because $f.Name }
        }
        foreach ($line in Read-SpecField (Join-Path $script:specs 'protect.txt') 'Protections') {
            $level, $kind, $name = $line -split '\s+'
            if ($name -eq '*') { continue }
            if ($kind -eq 'user') { $users | Should -Contain $name } else { $groups | Should -Contain $name }
        }
    }
    It 'end the protections table with the super user, so no later line can lock p4admin out' {
        (Read-SpecField (Join-Path $script:specs 'protect.txt') 'Protections')[-1] | Should -Be 'super user p4admin * //...'
    }
    It 'create each stream after its parent, inside the game depot' {
        foreach ($f in Get-ChildItem $script:specs -Filter 'stream-*.txt') {
            Read-SpecField $f.FullName 'Stream' | Should -Match '^//game/[a-z]+$'
            $parent = Read-SpecField $f.FullName 'Parent'
            if ($parent -ne 'none') { (Get-ChildItem $script:specs -Filter 'stream-*.txt' | ForEach-Object { Read-SpecField $_.FullName 'Stream' }) | Should -Contain $parent }
        }
    }
    It 'point every trigger at a script that exists in config/p4/triggers' {
        foreach ($line in Read-SpecField (Join-Path $script:specs 'triggers.txt') 'Triggers') {
            $line | Should -Match '"[^"]*/p4/triggers/([\w.-]+)'
            Test-Path (Join-Path $script:p4 'triggers' ([regex]::Match($line, '/p4/triggers/([\w.-]+)').Groups[1].Value)) | Should -BeTrue
        }
    }
    It 'list configurables as name=value' {
        foreach ($line in Get-Content (Join-Path $script:specs 'configurables.txt') | Where-Object { $_ -and $_ -notmatch '^#' }) {
            $line | Should -Match '^[A-Za-z][\w.]*=\S+$'
        }
    }
}

Describe 'P4 settings and services' {
    It 'p4lab.env pins the package and key recorded in verified-facts, and holds no secrets' {
        $envText = Get-Content (Join-Path $script:p4 'p4lab.env') -Raw
        $facts = Get-Content (Join-Path $script:repo 'reference' 'verified-facts.md') -Raw
        $version = [regex]::Match($envText, 'P4_SERVER_PACKAGE_VERSION=(\S+)').Groups[1].Value
        $facts | Should -Match ([regex]::Escape($version))
        $fpr = [regex]::Match($envText, 'P4_REPO_KEY_FINGERPRINT=(\S+)').Groups[1].Value
        ($facts -replace '\s', '') | Should -Match $fpr
        ($envText -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n" | Should -Not -Match '(?i)(password|passwd|secret|token)\s*='
    }
    It 'systemd units have the sections systemd needs' {
        foreach ($f in 'p4d.service', 'backup/p4-backup.service') {
            $t = Get-Content (Join-Path $script:p4 $f) -Raw
            $t | Should -Match '\[Unit\]' -Because $f
            $t | Should -Match '\[Service\][\s\S]*ExecStart=' -Because $f
        }
        Get-Content (Join-Path $script:p4 'backup/p4-backup.timer') -Raw | Should -Match '\[Timer\][\s\S]*OnCalendar='
        Get-Content (Join-Path $script:p4 'p4d.service') -Raw | Should -Match 'ExecStart=@P4D@ '
    }
    It 'never passes a password as a command-line argument' {
        foreach ($f in Get-ChildItem $script:p4 -Recurse -Include *.sh, *.py) {
            (Get-Content $f.FullName -Raw) | Should -Not -Match 'passwd\s+-[OP]\s' -Because $f.Name
        }
    }
}

Describe 'Submit trigger unit tests' -Skip:(-not (Get-Command python -ErrorAction SilentlyContinue)) {
    It 'pass (python -m unittest)' {
        $out = & python -m unittest discover -s (Join-Path $script:repo 'tests') -p 'test_*.py' 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
    }
}

Describe 'Jenkins configuration' {
    BeforeAll {
        $script:jk = Join-Path $script:repo 'config' 'jenkins'
        function Read-EnvKeys([string] $File) { @(Get-Content $File | Where-Object { $_ -match '^[A-Z_][A-Z0-9_]*=' } | ForEach-Object { ($_ -split '=', 2)[0] }) }
        function Read-EnvValue([string] $File, [string] $Key) { (Get-Content $File | Where-Object { $_ -match "^$Key=" } | Select-Object -First 1) -replace "^$Key=", '' }
    }
    It 'plugins.txt pins every plugin exactly once (dependencies too)' {
        $lines = @(Get-Content (Join-Path $script:jk 'plugins.txt') | Where-Object { $_ -and $_ -notmatch '^#' })
        $lines.Count | Should -BeGreaterThan 12
        foreach ($l in $lines) { $l | Should -Match '^[a-z0-9-]+:[A-Za-z0-9._-]+$' }
        $ids = $lines | ForEach-Object { ($_ -split ':')[0] }
        ($ids | Select-Object -Unique).Count | Should -Be $ids.Count
        foreach ($id in 'p4', 'configuration-as-code', 'job-dsl', 'ssh-slaves', 'matrix-auth') { $ids | Should -Contain $id }
    }
    It 'JCasC files are valid YAML' -Skip:(-not (Get-Command python -ErrorAction SilentlyContinue)) {
        foreach ($f in Get-ChildItem (Join-Path $script:jk 'casc') -Filter *.yaml) {
            & python -c "import sys, yaml; yaml.safe_load(open(sys.argv[1], encoding='utf-8'))" $f.FullName 2>&1 | Out-Null
            $LASTEXITCODE | Should -Be 0 -Because $f.Name
        }
    }
    It 'every ${NAME} in JCasC is a fetched secret, a setting in jenkins.env, or one Invoke-Configure.ps1 adds' {
        $lib = Get-Content (Join-Path $script:jk 'lib.sh') -Raw
        $secrets = @([regex]::Match($lib, 'JENKINS_SECRETS=\(([^)]*)\)').Groups[1].Value -split '\s+' | Where-Object { $_ }) + 'p4-trigger-unusable-password'
        $settings = (Read-EnvKeys (Join-Path $script:jk 'jenkins.env')) + 'KEY_VAULT_NAME', 'STORAGE_ACCOUNT', 'P4_TRUST_FINGERPRINT', 'WINDOWS_AGENT_HOST', 'JENKINS_HOME'
        foreach ($f in Get-ChildItem (Join-Path $script:jk 'casc') -Filter *.yaml) {
            $code = (Get-Content $f.FullName | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"   # not comments
            foreach ($m in [regex]::Matches($code, '\$\{([A-Za-z0-9_.-]+)(:-[^}]*)?\}')) {
                if ($m.Groups[2].Success) { continue }   # has a default
                ($secrets + $settings) | Should -Contain $m.Groups[1].Value -Because "$($f.Name) uses `${$($m.Groups[1].Value)}"
            }
        }
    }
    It 'the P4 trigger sends the same p4port as the Jenkins credential uses (the plugin builds only on a match)' {
        Read-EnvValue (Join-Path $script:p4 'p4lab.env') 'P4PORT_PUBLISHED' | Should -Be (Read-EnvValue (Join-Path $script:jk 'jenkins.env') 'P4_HOSTPORT')
        Read-EnvValue (Join-Path $script:jk 'jenkins.env') 'P4_HOSTPORT' | Should -Not -Match '^ssl:' -Because 'the credential takes host:port; its ssl block turns TLS on'
    }
    It 'the job script named in JCasC exists, and the Jenkinsfile uses the credential JCasC defines' {
        $casc = Get-Content (Join-Path $script:jk 'casc' 'jenkins.yaml') -Raw
        $job = [regex]::Match($casc, 'casc/jobs/([\w.-]+\.groovy)').Groups[1].Value
        Test-Path (Join-Path $script:jk 'jobs' $job) | Should -BeTrue
        $cred = [regex]::Match($casc, '(?s)p4PasswordImpl:.*?id: ([\w-]+)').Groups[1].Value
        Get-Content (Join-Path $script:repo 'game' 'Jenkinsfile') -Raw | Should -Match "credential: '$cred'"
        Get-Content (Join-Path $script:jk 'jobs' $job) -Raw | Should -Match "credential\('$cred'\)"
    }
    It 'the controller runs no builds and has no inbound agent port' {
        $casc = Get-Content (Join-Path $script:jk 'casc' 'jenkins.yaml') -Raw
        $casc | Should -Match '(?m)^  numExecutors: 0'
        $casc | Should -Match '(?m)^  slaveAgentPort: -1'
    }
}

Describe 'PowerShell files' {
    It 'every .ps1 in scripts/ and config/ parses (the analyzer skips files that do not)' {
        foreach ($f in @(Get-ChildItem (Join-Path $script:repo 'scripts'), (Join-Path $script:repo 'config') -Recurse -Filter *.ps1)) {
            $errs = $null
            [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs) | Out-Null
            @($errs).Count | Should -Be 0 -Because "$($f.Name): $(@($errs | ForEach-Object Message) -join '; ')"
        }
    }
    It 'config/windows-agent has no PSScriptAnalyzer warnings' -Skip:(-not (Get-Module -ListAvailable PSScriptAnalyzer)) {
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $script:repo 'config' 'windows-agent') -Recurse -Severity Warning, Error
        ($findings | ForEach-Object { "$($_.ScriptName):$($_.Line) $($_.RuleName)" }) | Should -BeNullOrEmpty
    }
}
