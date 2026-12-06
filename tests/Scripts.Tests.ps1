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

Describe 'Lab resource names' {
    BeforeAll {
        $script:names = Get-LabResourceName -SubscriptionId '11111111-2222-3333-4444-555555555555' -Environment 'lab'
        function Get-TfText([string] $Rel) { Get-Content (Join-Path $script:repo 'terraform' $Rel) -Raw }
    }
    It 'uses the same suffix as the Terraform stacks (sha256 of the lowercase subscription id)' {
        # terraform console: substr(sha256(lower("11111111-2222-3333-4444-555555555555")), 0, 8) = "666ff6cc"
        $script:names.Suffix | Should -Be '666ff6cc'
        Get-LabSuffix -SubscriptionId '11111111-2222-3333-4444-555555555555'.ToUpperInvariant() | Should -Be '666ff6cc'
    }
    It 'computes names the Terraform code also uses' {
        (Get-TfText 'persist/main.tf') | Should -Match ([regex]::Escape('"stp4lab${var.environment}${local.suffix}"'))
        (Get-TfText 'persist/main.tf') | Should -Match ([regex]::Escape('"rg-p4lab-persist-${var.environment}"'))
        (Get-TfText 'persist/main.tf') | Should -Match ([regex]::Escape("`"$($script:names.StorageLock)`""))
        (Get-TfText 'persist/network.tf') | Should -Match ([regex]::Escape('"nsg-p4lab-${each.key}"'))
        (Get-TfText 'core/main.tf') | Should -Match ([regex]::Escape('"rg-p4lab-core-${var.environment}"'))
        (Get-TfText 'persist/keyvault.tf') | Should -Match ([regex]::Escape('"kv-p4lab-${var.environment}-${local.suffix}"'))
        (Get-TfText 'core/monitoring.tf') | Should -Match ([regex]::Escape('"log-p4lab-${var.environment}"'))
        foreach ($vm in $script:names.Vm.Values) { (Get-TfText 'core/vms.tf') | Should -Match ([regex]::Escape("`"$vm`"")) }
        $script:names.StorageAccount | Should -Be 'stp4lablab666ff6cc'
        $script:names.KeyVault.Length | Should -BeLessOrEqual 24
    }
}

Describe 'local.auto.tfvars editing' {
    BeforeEach { $script:file = Join-Path $TestDrive "$([guid]::NewGuid().ToString('N')).tfvars" }
    It 'creates the file and reads the value back' {
        Set-LabTfvarsValue -Path $script:file -Name workstation_ip -Value '203.0.113.7' | Should -BeTrue
        Get-LabTfvarsValue -Path $script:file -Name workstation_ip | Should -Be '203.0.113.7'
    }
    It 'replaces only its own line and keeps comments and other values' {
        Set-Content $script:file "# keep me`nalert_email = `"a@example.com`"`nworkstation_ip = `"198.51.100.1`"`n"
        Set-LabTfvarsValue -Path $script:file -Name workstation_ip -Value '203.0.113.7' | Should -BeTrue
        $text = Get-Content $script:file -Raw
        $text | Should -Match '# keep me'
        $text | Should -Match 'alert_email = "a@example.com"'
        $text | Should -Not -Match '198\.51\.100\.1'
        @(Select-String -Path $script:file -Pattern 'workstation_ip').Count | Should -Be 1
    }
    It 'reports no change when the value is already set' {
        Set-LabTfvarsValue -Path $script:file -Name alert_email -Value 'a@example.com' | Out-Null
        Set-LabTfvarsValue -Path $script:file -Name alert_email -Value 'a@example.com' | Should -BeFalse
    }
    It 'escapes quotes, backslashes and template sequences so HCL reads the literal value' {
        $value = 'ssh-ed25519 AAAA "x" \y ${z} %{w}'
        Set-LabTfvarsValue -Path $script:file -Name ssh_public_key -Value $value | Out-Null
        (Get-Content $script:file -Raw) | Should -Match ([regex]::Escape('"ssh-ed25519 AAAA \"x\" \\y $${z} %%{w}"'))
        Get-LabTfvarsValue -Path $script:file -Name ssh_public_key | Should -Be 'ssh-ed25519 AAAA "x" \y $${z} %%{w}'
    }
    It 'refuses a line break' {
        { Set-LabTfvarsValue -Path $script:file -Name alert_email -Value "a`nb" } | Should -Throw
    }
}

Describe 'Secrets' {
    It 'generates strong passwords with every character class and no repeats between calls' {
        $plain = 1..20 | ForEach-Object { [System.Net.NetworkCredential]::new('', (New-LabPassword)).Password }
        foreach ($p in $plain) {
            $p.Length | Should -Be 24
            $p | Should -Match '^[A-Za-z0-9._~-]+$'
            $p | Should -MatchExactly '[A-Z]'
            $p | Should -MatchExactly '[a-z]'
            $p | Should -Match '[0-9]'
        }
        ($plain | Select-Object -Unique).Count | Should -Be 20
    }
    It 'keeps Rotate-LabSecrets.ps1 -Name in step with the secret catalog' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:repo 'scripts' 'Rotate-LabSecrets.ps1'), [ref]$null, [ref]$null)
        $param = $ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Name' }
        $set = ($param.Attributes | Where-Object { $_.TypeName.Name -eq 'ValidateSet' }).PositionalArguments.Value
        ($set | Sort-Object) -join ',' | Should -Be (((Get-LabSecretCatalog).Name | Sort-Object) -join ',')
    }
    It 'never puts a secret value on a command line or reads one back to the console' {
        foreach ($f in Get-ChildItem (Join-Path $script:repo 'scripts') -Recurse -Filter *.ps1) {
            $text = Get-Content $f.FullName -Raw
            $text | Should -Not -Match 'keyvault secret (set|show|download)' -Because $f.Name
            $text | Should -Not -Match 'ConvertFrom-SecureString\s+-AsPlainText' -Because $f.Name
        }
    }
}

Describe 'NSG exposure policy (Get-LabNsgRuleFinding)' {
    BeforeAll {
        $script:me = '203.0.113.7'
        function New-Rule([hashtable] $Over) {
            $r = @{ name = 'r'; priority = 100; direction = 'Inbound'; access = 'Allow'; sourceAddressPrefix = $null; sourceAddressPrefixes = @()
                destinationPortRange = '22'; destinationPortRanges = @(); sourceApplicationSecurityGroups = $null }
            foreach ($k in $Over.Keys) { $r[$k] = $Over[$k] }
            [pscustomobject]$r
        }
        function Test-Rule([hashtable] $Over) { @(Get-LabNsgRuleFinding -Rule (New-Rule $Over) -AllowedPublicIp $script:me) }
    }
    It 'allows SSH from your workstation only' {
        @(Test-Rule @{ sourceAddressPrefix = $script:me }).Count | Should -Be 0
        @(Test-Rule @{ sourceAddressPrefix = "$($script:me)/32"; destinationPortRange = '1666' }).Count | Should -Be 0
        @(Test-Rule @{ sourceAddressPrefix = '198.51.100.9' }).Count | Should -Be 1
    }
    It 'flags anything open to the internet' {
        foreach ($src in '*', 'Internet', '0.0.0.0/0', 'Any') { @(Test-Rule @{ sourceAddressPrefix = $src }).Count | Should -Be 1 -Because $src }
        @(Test-Rule @{ sourceAddressPrefix = '203.0.113.0/24' }).Count | Should -Be 1
        @(Test-Rule @{ sourceAddressPrefixes = @($script:me, '0.0.0.0/0') }).Count | Should -Be 1
    }
    It 'never lets a public address reach Jenkins on 8080, even yours' {
        @(Test-Rule @{ sourceAddressPrefix = $script:me; destinationPortRange = '8080' }).Count | Should -Be 1
        @(Test-Rule @{ sourceAddressPrefix = $script:me; destinationPortRange = '8000-8100' }).Count | Should -Be 1
        @(Test-Rule @{ sourceAddressPrefix = $script:me; destinationPortRange = '*' }).Count | Should -Be 1
        @(Test-Rule @{ sourceAddressPrefix = $script:me; destinationPortRanges = @('22', '8080') }).Count | Should -Be 1
    }
    It 'accepts inside traffic: ASGs, VirtualNetwork, private ranges' {
        @(Test-Rule @{ sourceApplicationSecurityGroups = @(@{ id = 'asg' }); destinationPortRange = '8080' }).Count | Should -Be 0
        @(Test-Rule @{ sourceAddressPrefix = 'VirtualNetwork' }).Count | Should -Be 0
        @(Test-Rule @{ sourceAddressPrefix = '10.40.2.0/24'; destinationPortRange = '8080' }).Count | Should -Be 0
    }
    It 'ignores deny and outbound rules' {
        @(Test-Rule @{ sourceAddressPrefix = '*'; access = 'Deny' }).Count | Should -Be 0
        @(Test-Rule @{ sourceAddressPrefix = '*'; direction = 'Outbound' }).Count | Should -Be 0
    }
}

Describe 'Cost model' {
    BeforeAll {
        function New-Item2($sku, $product, $meter, $price, $unit, $tier = 0) {
            [pscustomobject]@{ armSkuName = $sku; productName = $product; meterName = $meter; retailPrice = $price; unitOfMeasure = $unit; tierMinimumUnits = $tier }
        }
        $script:snap = [pscustomobject]@{ queries = @(
                [pscustomobject]@{ id = 'vm-linux-b2s'; items = @(New-Item2 'Standard_B2s' 'Virtual Machines BS Series' 'B2s' 0.1 '1 Hour') }
                [pscustomobject]@{ id = 'vm-windows-b2s'; items = @(New-Item2 'Standard_B2s' 'Virtual Machines BS Series Windows' 'B2s' 0.2 '1 Hour') }
                [pscustomobject]@{ id = 'public-ip-standard'; items = @(New-Item2 '' 'IP Addresses' 'Standard IPv4 Static Public IP' 0.01 '1 Hour') }
                [pscustomobject]@{ id = 'disk-ssd-e4'; items = @((New-Item2 '' 'Standard SSD Managed Disks' 'E4 LRS Disk' 7.3 '1/Month'), (New-Item2 '' 'Standard SSD Managed Disks' 'E4 LRS Disk Mount' 1 '1/Month')) }
                [pscustomobject]@{ id = 'private-dns-zone'; items = @((New-Item2 '' 'Azure DNS' 'Private Zone' 0.5 '1'), (New-Item2 '' 'Azure DNS' 'Private Zone' 0.1 '1' 25)) }
                [pscustomobject]@{ id = 'blob-hot-lrs'; items = @(New-Item2 '' 'General Block Blob v2' 'Hot LRS Data Stored' 0.02 '1 GB/Month') }
                [pscustomobject]@{ id = 'log-analytics'; items = @((New-Item2 '' 'Log Analytics' 'Analytics Logs Data Ingestion' 0 '1 GB'), (New-Item2 '' 'Log Analytics' 'Analytics Logs Data Ingestion' 3 '1 GB' 5)) }
            )
        }
    }
    It 'adds VMs, IPs, prorated disks and the DNS zone per session hour' {
        $m = Get-LabCostModel -Snapshot $script:snap -StoredGb 10
        # 3 x 0.1 + 3 x 0.01 + 4 disks x 7.3/730 + 0.5/730
        $m.CorePerHour | Should -Be ([math]::Round(0.3 + 0.03 + 0.04 + 0.5 / 730, 4))
        $m.PersistPerMonth | Should -Be 0.2
    }
    It 'prices the Windows agent at the Windows rate' {
        $with = Get-LabCostModel -Snapshot $script:snap -IncludeWindowsAgent
        $without = Get-LabCostModel -Snapshot $script:snap
        [math]::Round($with.CorePerHour - $without.CorePerHour, 4) | Should -Be ([math]::Round(0.2 + 0.01 + 7.3 / 730, 4))
    }
    It 'skips a free first tier and uses the first priced one' {
        (Get-LabCostModel -Snapshot $script:snap -LogDailyCapGb 1).LogIngestionPricePerGb | Should -Be 3
    }
    It 'fails clearly for a VM size the snapshot does not have' {
        { Get-LabCostModel -Snapshot $script:snap -VmSize 'Standard_D2s_v5' } | Should -Throw '*no Linux price for Standard_D2s_v5*'
    }
    It 'works against the committed pricing snapshot' {
        $real = Get-Content (Join-Path $script:repo 'reference' 'pricing-snapshot.json') -Raw | ConvertFrom-Json
        (Get-LabCostModel -Snapshot $real -IncludeWindowsAgent).CorePerHour | Should -BeGreaterThan 0
    }
}

Describe 'Workstation script conventions' {
    BeforeDiscovery {
        $script:scriptFiles = @(Get-ChildItem (Join-Path $PSScriptRoot '..' 'scripts') -Filter *.ps1 | ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } })
    }
    It '<Name> has help with a synopsis and an example, and requires PowerShell 7.4' -ForEach $script:scriptFiles {
        $text = Get-Content $Path -Raw
        $text | Should -Match '(?m)^#Requires -Version 7\.4'
        $text | Should -Match '\.SYNOPSIS'
        $text | Should -Match '\.EXAMPLE'
    }
    It 'scripts that change Azure or files support -WhatIf and -Confirm' {
        foreach ($name in 'Deploy-Lab', 'Remove-Lab', 'Update-AccessIp', 'New-LabSecrets', 'Rotate-LabSecrets', 'Initialize-TfState') {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:repo 'scripts' "$name.ps1"), [ref]$null, [ref]$null)
            $binding = $ast.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -eq 'CmdletBinding' }
            ($binding.NamedArguments.ArgumentName -contains 'SupportsShouldProcess') | Should -BeTrue -Because $name
        }
    }
    It 'never auto-approves a Terraform apply or destroy' {
        foreach ($f in Get-ChildItem (Join-Path $script:repo 'scripts') -Recurse -Filter *.ps1) {
            (Get-Content $f.FullName -Raw) | Should -Not -Match '-auto-approve' -Because $f.Name
        }
    }
}
