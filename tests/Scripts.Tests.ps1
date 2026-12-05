#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Offline tests for the workstation scripts. Needs no Azure access.
#   Invoke-Pester ./tests

BeforeAll {
    $script:repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path $script:repo 'scripts' 'lib' 'LabCommon.ps1')

    # Builds a throwaway repository from a hashtable of relative path -> content, runs
    # Test-Docs.ps1 against it in a child process, and returns exit code and output.
    function Invoke-DocsCheck {
        param([hashtable] $Files, [switch] $CheckOrphans)
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        foreach ($rel in $Files.Keys) {
            $path = Join-Path $root $rel
            New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
            Set-Content -LiteralPath $path -Value $Files[$rel] -Encoding utf8NoBOM
        }
        $args = @('-NoProfile', '-File', (Join-Path $script:repo 'scripts' 'Test-Docs.ps1'), '-Root', $root)
        if ($CheckOrphans) { $args += '-CheckOrphans' }
        $out = & pwsh @args 2>&1 | Out-String
        [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
    }
}

Describe 'Get-LabStateInfo' {
    It 'derives a valid, deterministic storage account name' {
        $id = '11111111-2222-3333-4444-555555555555'
        $a = Get-LabStateInfo -SubscriptionId $id
        $b = Get-LabStateInfo -SubscriptionId $id.ToUpperInvariant()
        $a.StorageAccount | Should -Be $b.StorageAccount
        $a.StorageAccount | Should -Match '^stp4labtf[0-9a-f]{8}$'
        $a.StorageAccount.Length | Should -BeLessOrEqual 24
    }
    It 'gives different subscriptions different accounts' {
        (Get-LabStateInfo -SubscriptionId '11111111-2222-3333-4444-555555555555').StorageAccount |
            Should -Not -Be (Get-LabStateInfo -SubscriptionId '11111111-2222-3333-4444-555555555556').StorageAccount
    }
    It 'rejects something that is not a subscription id' {
        { Get-LabStateInfo -SubscriptionId 'not-a-guid' } | Should -Throw
    }
}

Describe 'Test-Docs.ps1' {
    It 'passes a clean repository' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# Title`n`nSee [other](docs/a.md#heading-one).`n"; 'docs/a.md' = "# Heading one`n" }
        $r.ExitCode | Should -Be 0
        $r.Output | Should -Match '0 problem'
    }
    It 'reports a broken relative link with file and line' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# T`n`n[x](missing.md)`n" }
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'README\.md:3: broken link'
    }
    It 'reports a broken anchor' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# T`n[x](a.md#nope)`n"; 'a.md' = "# Real`n" }
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'broken anchor'
    }
    It 'resolves GitHub-style anchors for headings with punctuation and code' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# T`n[x](a.md#5-tutorial-structure-phases)`n"; 'a.md' = "## 5. Tutorial structure (``phases/``)`n" }
        $r.ExitCode | Should -Be 0
    }
    It 'ignores links inside code fences and inline code' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# T`n``[x](nope.md)```n`n``````text`n[y](nope2.md)`n```````n" }
        $r.ExitCode | Should -Be 0
    }
    It 'flags placeholder text on learner-facing pages only' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# T`nTODO write this`n"; 'SPEC.md' = "# S`nTODO is fine here`n" }
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'README\.md:2: placeholder'
        $r.Output | Should -Not -Match 'SPEC\.md'
    }
    It 'allows YOU SUPPLY markers' {
        $r = Invoke-DocsCheck @{ 'README.md' = "# T`nSet <<YOU SUPPLY: your email>> first.`n" }
        $r.ExitCode | Should -Be 0
    }
    It 'accepts an excerpt that matches its source, ignoring whitespace' {
        $r = Invoke-DocsCheck @{
            'README.md'  = "# T`n`n<!-- excerpt: src/a.txt -->`n``````text`nalpha   beta`n```````n"
            'src/a.txt' = "x`nalpha beta`ny`n"
        }
        $r.ExitCode | Should -Be 0
    }
    It 'reports an excerpt that has drifted from its source' {
        $r = Invoke-DocsCheck @{
            'README.md'  = "# T`n`n<!-- excerpt: src/a.txt -->`n``````text`nalpha gamma`n```````n"
            'src/a.txt' = "alpha beta`n"
        }
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'excerpt no longer matches'
    }
    It 'matches excerpt pieces separated by ... independently' {
        $r = Invoke-DocsCheck @{
            'README.md'  = "# T`n`n<!-- excerpt: src/a.txt -->`n``````text`nfirst`n...`nlast`n```````n"
            'src/a.txt' = "first`nmiddle`nlast`n"
        }
        $r.ExitCode | Should -Be 0
    }
    It 'requires the course map to link every phase lesson in order' {
        $files = @{
            'README.md'              = "# T`n[one](phases/p01-a/LESSON.md)`n"
            'phases/p01-a/LESSON.md' = "# One`n"
            'phases/p02-b/LESSON.md' = "# Two`n"
        }
        $r = Invoke-DocsCheck $files
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match "course map doesn't link phases/p02-b"
    }
    It 'finds unlinked lab files only with -CheckOrphans' {
        $files = @{ 'README.md' = "# T`n"; 'scripts/do.ps1' = '1'; 'scripts/linked.ps1' = '2' }
        $files['README.md'] = "# T`n[s](scripts/linked.ps1)`n"
        (Invoke-DocsCheck $files).ExitCode | Should -Be 0
        $r = Invoke-DocsCheck $files -CheckOrphans
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'scripts/do\.ps1'
        $r.Output | Should -Not -Match 'linked\.ps1:'
    }
}

Describe 'cloud-init files' {
    BeforeAll {
        $script:cloudInit = @(Get-ChildItem (Join-Path $script:repo 'cloud-init') -Filter *.yaml)
        $script:python = Get-Command python -ErrorAction SilentlyContinue
    }
    It 'exist' {
        $script:cloudInit.Count | Should -BeGreaterThan 0
    }
    It 'start with #cloud-config and stay under the 64 KB customData limit once base64-encoded' {
        foreach ($f in $script:cloudInit) {
            $text = Get-Content $f.FullName -Raw
            $text | Should -Match '^#cloud-config' -Because $f.Name
            [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)).Length | Should -BeLessThan 65536 -Because $f.Name
        }
    }
    It 'contain no secrets (customData is readable through the VM model)' {
        foreach ($f in $script:cloudInit) {
            # Only comment lines may mention these words.
            $code = (Get-Content $f.FullName | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
            $code | Should -Not -Match '(?i)(password|passwd|secret|token|BEGIN [A-Z ]*PRIVATE KEY)' -Because $f.Name
        }
    }
    It 'parse as YAML' -Skip:(-not (Get-Command python -ErrorAction SilentlyContinue)) {
        foreach ($f in $script:cloudInit) {
            & python -c "import sys, yaml; yaml.safe_load(open(sys.argv[1], encoding='utf-8'))" $f.FullName 2>&1 | Out-Null
            $LASTEXITCODE | Should -Be 0 -Because "$($f.Name) must be valid YAML (needs PyYAML)"
        }
    }
}

Describe 'Repository hygiene' {
    It 'passes Test-Docs.ps1 on this repository' {
        & pwsh -NoProfile -File (Join-Path $script:repo 'scripts' 'Test-Docs.ps1') | Out-Null
        $LASTEXITCODE | Should -Be 0
    }
    It 'ignores Terraform state, plans and the generated backend file' {
        $ignore = Get-Content (Join-Path $script:repo '.gitignore') -Raw
        foreach ($pattern in '*.tfstate', '.terraform/', 'terraform/.state-backend.hcl', '*.pem') {
            $ignore | Should -Match ([regex]::Escape($pattern))
        }
    }
    It 'has no PSScriptAnalyzer warnings or errors in scripts/' -Skip:(-not (Get-Module -ListAvailable PSScriptAnalyzer)) {
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $script:repo 'scripts') -Recurse -Severity Warning, Error
        ($findings | ForEach-Object { "$($_.ScriptName):$($_.Line) $($_.RuleName)" }) | Should -BeNullOrEmpty
    }
}
