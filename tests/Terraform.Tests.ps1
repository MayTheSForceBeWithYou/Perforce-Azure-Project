#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Offline checks for every Terraform root under terraform/. No Azure sign-in needed:
# `init -backend=false` skips remote state, and each stack's tests/ use a mocked provider.
# The first run downloads providers, so it needs internet access.
#   Invoke-Pester ./tests

BeforeDiscovery {
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    # A root is any folder under terraform/ with a versions.tf, except reusable modules.
    $script:roots = @(Get-ChildItem (Join-Path $repo 'terraform') -Recurse -Filter versions.tf -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '[\\/](modules|\.terraform)[\\/]' } |
            ForEach-Object { @{ Name = [System.IO.Path]::GetRelativePath($repo, $_.DirectoryName) -replace '\\', '/'; Path = $_.DirectoryName } })
    $script:haveTerraform = [bool](Get-Command terraform -ErrorAction SilentlyContinue)
}

Describe 'Terraform formatting' -Skip:(-not $script:haveTerraform) {
    It 'is terraform fmt clean' {
        $repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $out = & terraform fmt -check -recursive (Join-Path $repo 'terraform') 2>&1
        $LASTEXITCODE | Should -Be 0 -Because "these files need 'terraform fmt': $out"
    }
}

Describe 'Terraform root <Name>' -ForEach $script:roots -Skip:(-not $script:haveTerraform) {
    BeforeAll {
        Push-Location $Path
        & terraform init -backend=false -input=false -no-color 2>&1 | Out-Null
        $script:initExit = $LASTEXITCODE
    }
    AfterAll { Pop-Location }

    It 'initializes without a backend' {
        $script:initExit | Should -Be 0
    }
    It 'validates' {
        $out = & terraform validate -no-color 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
    }
    It 'commits a provider lock file' {
        Test-Path (Join-Path $Path '.terraform.lock.hcl') | Should -BeTrue
    }
    It 'passes its terraform tests' {
        if (-not (Test-Path (Join-Path $Path 'tests'))) { Set-ItResult -Skipped -Because 'this root has no tests/ folder'; return }
        $out = & terraform test -no-color 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
    }
}
