#Requires -Version 7.4
<#
.SYNOPSIS
    Checks the Markdown in this repository: links, anchors, placeholders, quoted excerpts,
    the course map, and (optionally) lab files that no lesson mentions.

.DESCRIPTION
    Lessons link to the real lab files instead of pasting them, so the links have to stay true.
    This script finds what has drifted. It makes no changes and needs no Azure access.

      Links        every relative link in every .md file points at a file or folder that exists
      Anchors      a link like file.md#some-heading points at a heading that exists
      Placeholders no TODO, TBD, FIXME, "insert ... here" or lorem ipsum in learner-facing pages
                   (README.md, phases/, reference/, answers/). Values you must supply are
                   written <<YOU SUPPLY: what>>, and are allowed.
      Excerpts     a fenced code block right after   <!-- excerpt: path/to/file -->   must
                   appear in that file (whitespace-insensitive). A line that is only "..."
                   splits the block into pieces that must each appear.
      Course map   every phases/pNN-*/LESSON.md is linked from README.md, in order
      Orphans      (-CheckOrphans) every file under terraform/, config/, cloud-init/,
                   pipelines/, game/, scripts/ is linked from some learner-facing page

    Links and headings inside fenced code blocks and inline code are ignored.
    External (http, https, mailto) links are not fetched.

    Exits 1 if anything is wrong, printing one line per problem as  file:line: message.

.PARAMETER Root
    Repository root to check. Defaults to this repository.

.PARAMETER CheckOrphans
    Also fail on lab files that no lesson links to. Off by default because early in the
    build, files exist before the lessons that explain them. The final QA step turns it on.

.EXAMPLE
    ./scripts/Test-Docs.ps1

.EXAMPLE
    ./scripts/Test-Docs.ps1 -CheckOrphans
#>
[CmdletBinding()]
param(
    [string] $Root = (Join-Path $PSScriptRoot '..'),
    [switch] $CheckOrphans
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = (Resolve-Path $Root).Path
$problems = [System.Collections.Generic.List[string]]::new()
function Add-Problem([string] $File, [int] $Line, [string] $Message) {
    $rel = [System.IO.Path]::GetRelativePath($Root, $File) -replace '\\', '/'
    $problems.Add("${rel}:${Line}: $Message")
}

function Get-HeadingSlug([string] $Text) {
    # GitHub's anchor rule: lowercase, drop punctuation, spaces to hyphens.
    $t = $Text -replace '`', '' -replace '\[([^\]]*)\]\([^)]*\)', '$1' -replace '[*_]{1,2}([^*_]+)[*_]{1,2}', '$1'
    $t = $t.Trim().ToLowerInvariant() -replace '[^\p{L}\p{N}\s_-]', ''
    return ($t -replace '\s', '-')
}

# Parse a Markdown file into the pieces we check, skipping fenced code.
function Read-Markdown([string] $Path) {
    $lines = Get-Content -LiteralPath $Path -Encoding utf8
    $inFence = $false
    $fenceMark = ''
    $prose = [System.Collections.Generic.List[object]]::new()      # @{ Line; Text } outside code
    $headings = [System.Collections.Generic.List[string]]::new()
    $blocks = [System.Collections.Generic.List[object]]::new()     # fenced blocks
    $current = $null
    $lastNonBlank = ''

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s{0,3}(```+|~~~+)') {
            $mark = $Matches[1].Substring(0, 3)
            if (-not $inFence) {
                $inFence = $true; $fenceMark = $mark
                $excerpt = $null
                if ($lastNonBlank -match '^\s*<!--\s*excerpt:\s*(.+?)\s*-->\s*$') { $excerpt = $Matches[1] }
                $current = @{ Line = $i + 1; Excerpt = $excerpt; Lines = [System.Collections.Generic.List[string]]::new() }
            } elseif ($mark -eq $fenceMark) {
                $inFence = $false
                $blocks.Add($current); $current = $null
            }
            $lastNonBlank = $line
            continue
        }
        if ($inFence) { $current.Lines.Add($line); continue }

        if ($line.Trim()) { $lastNonBlank = $line }
        if ($line -match '^\s{0,3}#{1,6}\s+(.+?)\s*#*\s*$') { $headings.Add($Matches[1]) }
        $prose.Add(@{ Line = $i + 1; Text = $line })
    }
    if ($inFence) { Add-Problem $Path $current.Line 'code fence is never closed' }
    @{ Prose = $prose; Headings = $headings; Blocks = $blocks }
}

$skipDirs = '[\\/](\.git|\.terraform|node_modules|out)[\\/]'
$mdFiles = @(Get-ChildItem -Path $Root -Recurse -File -Filter *.md | Where-Object { $_.FullName -notmatch $skipDirs })
$parsed = @{}
foreach ($f in $mdFiles) { $parsed[$f.FullName] = Read-Markdown $f.FullName }

# Slugs per file, with GitHub's -1, -2 suffixes for repeated headings.
$slugs = @{}
foreach ($f in $mdFiles) {
    $seen = @{}; $set = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($h in $parsed[$f.FullName].Headings) {
        $slug = Get-HeadingSlug $h
        if ($seen.ContainsKey($slug)) { $seen[$slug]++; [void]$set.Add("$slug-$($seen[$slug])") }
        else { $seen[$slug] = 0; [void]$set.Add($slug) }
    }
    $slugs[$f.FullName] = $set
}

# Learner-facing pages: the ones placeholders, orphans and the course map care about.
function Test-LearnerFacing([string] $Path) {
    $rel = [System.IO.Path]::GetRelativePath($Root, $Path) -replace '\\', '/'
    return ($rel -eq 'README.md') -or ($rel -match '^(phases|reference|answers)/')
}

$linkedTargets = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$readmeLessonOrder = [System.Collections.Generic.List[string]]::new()
$placeholderRx = '(?i)\b(TODO|TBD|FIXME)\b|insert [^.\n]{0,40} here|lorem ipsum'

foreach ($f in $mdFiles) {
    $dir = Split-Path -Parent $f.FullName
    $learner = Test-LearnerFacing $f.FullName
    $isReadme = ([System.IO.Path]::GetRelativePath($Root, $f.FullName) -replace '\\', '/') -eq 'README.md'

    foreach ($p in $parsed[$f.FullName].Prose) {
        $text = $p.Text -replace '`[^`]*`', ''   # ignore inline code

        # Links and images
        foreach ($m in [regex]::Matches($text, '!?\[[^\]]*\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)')) {
            $target = $m.Groups[1].Value
            if ($target -match '^(https?:|mailto:|tel:)') { continue }
            $pathPart, $fragment = $target -split '#', 2
            $pathPart = [uri]::UnescapeDataString($pathPart)

            if ($pathPart -eq '') { $resolved = $f.FullName }
            else {
                $resolved = [System.IO.Path]::GetFullPath((Join-Path $dir $pathPart))
                if (-not (Test-Path -LiteralPath $resolved)) {
                    Add-Problem $f.FullName $p.Line "broken link: '$target' (no such file or folder)"
                    continue
                }
            }
            if ($learner) { [void]$linkedTargets.Add($resolved.TrimEnd('\', '/')) }
            if ($isReadme -and $resolved -match '[\\/]phases[\\/](p\d\d-[^\\/]+)[\\/]LESSON\.md$') { $readmeLessonOrder.Add($Matches[1]) }

            if ($fragment -and $resolved -like '*.md') {
                if (-not $slugs.ContainsKey($resolved)) { continue }
                if (-not $slugs[$resolved].Contains($fragment.ToLowerInvariant())) {
                    Add-Problem $f.FullName $p.Line "broken anchor: '$target' (no heading '#$fragment' in that file)"
                }
            }
        }

        if ($learner -and $text -match $placeholderRx) {
            Add-Problem $f.FullName $p.Line "placeholder text: '$($Matches[0])'"
        }
    }

    # Excerpts
    foreach ($b in $parsed[$f.FullName].Blocks) {
        if (-not $b.Excerpt) { continue }
        $src = [System.IO.Path]::GetFullPath((Join-Path $dir $b.Excerpt))
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
            Add-Problem $f.FullName $b.Line "excerpt source not found: '$($b.Excerpt)'"
            continue
        }
        if ($learner) { [void]$linkedTargets.Add($src) }
        $norm = { param($t) ($t -replace '\s+', ' ').Trim() }
        $source = & $norm (Get-Content -LiteralPath $src -Raw -Encoding utf8)
        $pieces = ($b.Lines -join "`n") -split '(?m)^\s*\.\.\.\s*$' | ForEach-Object { & $norm $_ } | Where-Object { $_ }
        foreach ($piece in $pieces) {
            if (-not $source.Contains($piece)) {
                $preview = if ($piece.Length -gt 60) { $piece.Substring(0, 60) + '...' } else { $piece }
                Add-Problem $f.FullName $b.Line "excerpt no longer matches '$($b.Excerpt)': '$preview'"
            }
        }
    }
}

# Course map: every phase lesson linked from README.md, in order.
$lessons = @(Get-ChildItem -Path (Join-Path $Root 'phases') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^p\d\d-' -and (Test-Path (Join-Path $_.FullName 'LESSON.md')) } | Sort-Object Name | ForEach-Object Name)
$readmePath = Join-Path $Root 'README.md'
foreach ($name in $lessons) {
    if ($readmeLessonOrder -notcontains $name) { Add-Problem $readmePath 1 "course map doesn't link phases/$name/LESSON.md" }
}
$ordered = @($readmeLessonOrder | Select-Object -Unique)
if (($ordered -join ',') -ne (($ordered | Sort-Object) -join ',')) {
    Add-Problem $readmePath 1 'course map lists phases out of order'
}

# Orphans
if ($CheckOrphans) {
    $important = 'terraform', 'config', 'cloud-init', 'pipelines', 'game', 'scripts'
    foreach ($top in $important) {
        $topPath = Join-Path $Root $top
        if (-not (Test-Path $topPath)) { continue }
        foreach ($file in Get-ChildItem -Path $topPath -Recurse -File) {
            if ($file.FullName -match $skipDirs) { continue }
            if ($file.Name -in 'README.md', '.terraform.lock.hcl', '.state-backend.hcl') { continue }
            $covered = $linkedTargets.Contains($file.FullName)
            if (-not $covered) {
                $parent = Split-Path -Parent $file.FullName
                while ($parent.Length -gt $Root.Length) {
                    if ($linkedTargets.Contains($parent)) { $covered = $true; break }
                    $parent = Split-Path -Parent $parent
                }
            }
            if (-not $covered) { Add-Problem $file.FullName 1 'no lesson or reference page links to this file' }
        }
    }
}

foreach ($p in $problems) { Write-Output $p }
Write-Output ("{0} Markdown files checked, {1} problem(s)." -f $mdFiles.Count, $problems.Count)
if ($problems.Count -gt 0) { exit 1 }
