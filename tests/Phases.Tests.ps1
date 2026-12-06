#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Structure checks for the hands-on exercises under phases/ (no Azure needed).
#   Invoke-Pester ./tests

BeforeDiscovery {
    $root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:faults = @(Get-ChildItem (Join-Path $root 'phases' 'p14-failure-injection') -Directory | Where-Object Name -Match '^f\d\d-' |
            ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } })
}

BeforeAll {
    $script:repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:p14 = Join-Path $script:repo 'phases' 'p14-failure-injection'
}

Describe 'Phase 14 failure exercises' {
    It 'has at least the five the prompt requires, plus network, identity and storage' {
        $names = (Get-ChildItem $script:p14 -Directory | Where-Object Name -Match '^f\d\d-').Name
        $names.Count | Should -BeGreaterOrEqual 8
        foreach ($topic in 'p4-permissions', 'failed-sync', 'compile', 'test-failure', 'artifact-upload', 'network', 'identity', 'storage') {
            ($names -match $topic) | Should -Not -BeNullOrEmpty -Because "a fault about $topic is required"
        }
    }
    It 'lists every fault in its index README' {
        $index = Get-Content (Join-Path $script:p14 'README.md') -Raw
        foreach ($d in Get-ChildItem $script:p14 -Directory | Where-Object Name -Match '^f\d\d-') { $index | Should -Match ([regex]::Escape("$($d.Name)/README.md")) }
    }
}

Describe 'Fault <Name>' -ForEach $script:faults {
    It 'has README.md, inject.ps1 and repair.ps1' {
        foreach ($f in 'README.md', 'inject.ps1', 'repair.ps1') { Test-Path (Join-Path $Path $f) | Should -BeTrue -Because $f }
    }
    It 'README walks through break, symptoms, where to look, evidence, root cause, repair, verify, explain' {
        $readme = Get-Content (Join-Path $Path 'README.md') -Raw
        foreach ($h in 'Break it', "What you'll see", 'Where to look', 'Evidence to collect', 'Root cause', 'Repair', 'Verify', 'Explain') {
            $readme | Should -Match "(?m)^## $([regex]::Escape($h))" -Because "section '$h'"
        }
        $readme | Should -Match '<details>' -Because 'the root cause stays hidden until the learner has a theory'
    }
    It 'scripts support -WhatIf and only call faults.sh actions that exist' {
        $actions = [regex]::Matches((Get-Content (Join-Path $script:p14 'faults.sh') -Raw), '(?m)^  ([a-z0-9|-]+)\)') |
            ForEach-Object { $_.Groups[1].Value -split '\|' }
        foreach ($s in 'inject.ps1', 'repair.ps1') {
            $text = Get-Content (Join-Path $Path $s) -Raw
            $text | Should -Match 'SupportsShouldProcess' -Because $s
            foreach ($m in [regex]::Matches($text, '-Action ([a-z0-9-]+)')) { $actions | Should -Contain $m.Groups[1].Value -Because "$s calls $($m.Groups[1].Value)" }
        }
    }
}

Describe 'Phase 15 least-privilege probes' {
    It 'only use faults.sh actions that exist, and never print a probed secret' {
        $sh = Get-Content (Join-Path $script:p14 'faults.sh') -Raw
        $actions = [regex]::Matches($sh, '(?m)^  ([a-z0-9|-]+)\)') | ForEach-Object { $_.Groups[1].Value -split '\|' }
        $text = Get-Content (Join-Path $script:repo 'phases' 'p15-security-review' 'Test-LeastPrivilege.ps1') -Raw
        $used = [regex]::Matches($text, "Action = '([a-z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
        $used | Should -Not -BeNullOrEmpty
        foreach ($a in $used) { $actions | Should -Contain $a }
        $probe = [regex]::Match($sh, '(?s)  probe-secret\)(.*?);;').Groups[1].Value
        $probe | Should -Match "-o /dev/null" -Because 'the response body holds the secret value'
    }
}

Describe 'Phase scripts' {
    It 'every .ps1 under phases/ parses' {
        foreach ($f in Get-ChildItem (Join-Path $script:repo 'phases') -Recurse -Filter *.ps1) {
            $errs = $null
            [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs) | Out-Null
            @($errs).Count | Should -Be 0 -Because $f.FullName
        }
    }
    It 'has no PSScriptAnalyzer warnings' -Skip:(-not (Get-Module -ListAvailable PSScriptAnalyzer)) {
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $script:repo 'phases') -Recurse -Severity Warning, Error
        ($findings | ForEach-Object { "$($_.ScriptName):$($_.Line) $($_.RuleName)" }) | Should -BeNullOrEmpty
    }
}
