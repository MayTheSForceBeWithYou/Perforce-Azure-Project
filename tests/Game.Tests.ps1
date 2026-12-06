#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Offline checks for the sample game (game/): its own unit tests, deterministic assets,
# a reproducible build, and that Perforce will store every asset as a locked binary.
#   Invoke-Pester ./tests

BeforeAll {
    $script:repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:game = Join-Path $script:repo 'game'
    function Invoke-Python([string[]] $Arguments) {
        $out = & python -I @Arguments 2>&1 | Out-String
        [pscustomobject]@{ Exit = $LASTEXITCODE; Output = $out }
    }
}

Describe 'Sample game' -Skip:(-not (Get-Command python -ErrorAction SilentlyContinue)) {
    It 'passes its unit tests' {
        Push-Location $script:game
        try { $r = Invoke-Python '-m', 'unittest', 'discover', '-s', 'tests' } finally { Pop-Location }
        $r.Exit | Should -Be 0 -Because $r.Output
    }
    It 'generates assets that match tools/asset-manifest.json' {
        $r = Invoke-Python (Join-Path $script:game 'tools' 'gen_assets.py'), '--check'
        $r.Exit | Should -Be 0 -Because $r.Output
    }
    It 'builds the same package twice from the same inputs, and records the changelist' {
        $copy = Join-Path $TestDrive 'game'
        Copy-Item $script:game $copy -Recurse
        Remove-Item (Join-Path $copy 'assets'), (Join-Path $copy 'out') -Recurse -Force -ErrorAction SilentlyContinue
        $builds = foreach ($n in 1, 2) {
            $out = Join-Path $TestDrive "out$n"
            $r = Invoke-Python (Join-Path $copy 'tools' 'build.py'), '--root', $copy, '--out', $out, '--generate-assets', '--changelist', '42', '--build-number', '7', '--stream', '//game/main'
            $r.Exit | Should -Be 0 -Because $r.Output
            Get-Content (Join-Path $out 'build-info.json') -Raw | ConvertFrom-Json
        }
        $builds[0].result | Should -Be 'SUCCESS'
        $builds[0].changelist | Should -Be '42'
        $builds[0].package | Should -Be 'lantern-keeper-1.0.0-b7-cl42.zip'
        $builds[1].package_sha256 | Should -Be $builds[0].package_sha256
    }
    It 'reports a failed build in build-info.json and exits 1' {
        $copy = Join-Path $TestDrive 'broken'
        Copy-Item $script:game $copy -Recurse
        Add-Content (Join-Path $copy 'src' 'lantern' 'game.py') 'def broken(:'
        $out = Join-Path $TestDrive 'outbroken'
        $r = Invoke-Python (Join-Path $copy 'tools' 'build.py'), '--root', $copy, '--out', $out
        $r.Exit | Should -Be 1
        $info = Get-Content (Join-Path $out 'build-info.json') -Raw | ConvertFrom-Json
        $info.result | Should -Be 'FAILURE'
        $info.failed_step | Should -Be 'compile'
    }
}

Describe 'Game and Perforce agree' {
    It 'stores every asset type as an exclusively locked binary (typemap)' {
        $typemap = Get-Content (Join-Path $script:repo 'config' 'p4' 'specs' 'typemap.txt')
        $manifest = Get-Content (Join-Path $script:game 'tools' 'asset-manifest.json') -Raw | ConvertFrom-Json
        foreach ($ext in $manifest.PSObject.Properties.Name | ForEach-Object { [IO.Path]::GetExtension($_) } | Sort-Object -Unique) {
            # Typemap lines look like:  binary+l //....png
            $pattern = "^\s+binary\+l\S*\s+//\.\.\.\.$([regex]::Escape($ext.TrimStart('.')))$"
            ($typemap -match $pattern) | Should -Not -BeNullOrEmpty -Because "$ext assets must be binary+l"
        }
    }
    It 'keeps generated assets and build output out of Git' {
        $ignore = Get-Content (Join-Path $script:repo '.gitignore') -Raw
        $ignore | Should -Match '(?m)^game/assets/$'
        $ignore | Should -Match '(?m)^out/$'
    }
}
