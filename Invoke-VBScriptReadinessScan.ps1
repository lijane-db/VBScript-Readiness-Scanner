#Requires -Version 5.1
<#
.SYNOPSIS
    Inventories static VBScript indicators in deployment source folders.
.DESCRIPTION
    Reads files and MSI metadata without running discovered content or installing
    packages. Produces standalone HTML and CSV reports. Findings do not establish use.
.PARAMETER Path
    One or more literal filesystem directory paths, including accessible UNC shares.
.PARAMETER OutputDirectory
    Report destination. Existing report files are never overwritten.
.PARAMETER MaxTextFileMB
    Skip and report supported text files larger than this value. Default is 8.
.PARAMETER SkipMsi
    Intentionally omit MSI inspection. Omitted packages appear in the coverage log.
.PARAMETER Demonstration
    Labels the report as containing synthetic demonstration inputs.
.EXAMPLE
    .\Invoke-VBScriptReadinessScan.ps1 -Path '\\server\Sources\Applications' -OutputDirectory '.\reports'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]]$Path,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [ValidateRange(1, 128)][int]$MaxTextFileMB = 8,
    [switch]$SkipMsi,
    [switch]$Demonstration
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'src/Reporting.ps1')

$textExtensions = @('.cmd', '.bat', '.ps1', '.psm1', '.wsf', '.hta')
$patterns = [ordered]@{
    'Explicit VBScript engine' = '(?i)\b(?:cscript|wscript)(?:\.exe)?\b[^\r\n]*?//E:VBScript\b'
    'Script host with VBS argument' = '(?i)\b(?:cscript|wscript)(?:\.exe)?\b[^\r\n]*?\.vbs(?=$|[\s\x22\x27,;)&|<>])'
    'Script host with encoded VBS argument' = '(?i)\b(?:cscript|wscript)(?:\.exe)?\b[^\r\n]*?\.vbe(?=$|[\s\x22\x27,;)&|<>])'
    'VBScript script element' = '(?i)<script\b[^>]*?\s(?:language|type)\s*=\s*(?:"(?:text/)?vbscript"|\x27(?:text/)?vbscript\x27|(?:text/)?vbscript(?=[\s>]))'
}
# A line may show more than one indicator. Keep one result per matching rule per file.
$regexes = @{}
foreach ($key in $patterns.Keys) {
    $regexes[$key] = [regex]::new($patterns[$key], [Text.RegularExpressions.RegexOptions]::CultureInvariant,
        [TimeSpan]::FromMilliseconds(250))
}
$findings = [Collections.Generic.List[object]]::new()
$coverage = [Collections.Generic.List[object]]::new()
$stats = [ordered]@{ Roots = 0; FilesSeen = 0; TextScanned = 0; MsiScanned = 0; ScriptFiles = 0 }
$roots = [Collections.Generic.List[object]]::new()
$rootIds = [Collections.Generic.HashSet[string]]::new($(if ($env:OS -eq 'Windows_NT') {
    [StringComparer]::OrdinalIgnoreCase
} else { [StringComparer]::Ordinal }))
foreach ($inputPath in $Path) {
    $item = Get-Item -LiteralPath $inputPath -Force
    if ($item -isnot [IO.DirectoryInfo]) { throw "Scan root is not a filesystem directory. Input: $inputPath" }
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Scan root is a reparse point. Input: $inputPath" }
    if ($rootIds.Add($item.FullName)) { $roots.Add($item) }
}
$stats.Roots = $roots.Count

$msiAvailable = $false
$msiUnavailableReason = 'The native Windows Installer reader requires Windows.'
if (-not $SkipMsi -and $env:OS -eq 'Windows_NT') {
    try {
        if (-not ('Lijane.VBScriptReadiness.WindowsInstallerReader' -as [type])) {
            Add-Type -Path (Join-Path $PSScriptRoot 'src/WindowsInstallerReader.cs')
        }
        $msiAvailable = $true
    } catch { $msiUnavailableReason = 'The native reader could not initialize. ' + $_.Exception.Message }
}

function Add-Finding($Root, $RelativePath, $Category, $Evidence, $Recommendation) {
    $findings.Add([pscustomobject][ordered]@{
        Root = $Root; Path = $RelativePath; Category = $Category
        Evidence = $Evidence; Recommendation = $Recommendation
    })
}
function Add-Coverage($Root, $RelativePath, $Status, $Detail) {
    $coverage.Add([pscustomobject][ordered]@{
        Root = $Root; Path = $RelativePath; Status = $Status; Detail = $Detail
    })
}
function Scan-Wrapper($File, $Root, $RelativePath) {
    # Default to UTF-8. StreamReader also detects UTF-8/16/32 BOMs.
    $reader = [IO.StreamReader]::new($File.FullName, [Text.Encoding]::UTF8, $true)
    $found = @{}
    $isMarkup = $File.Extension -in @('.wsf', '.hta')
    try {
        $lineNo = 0
        while ($null -ne ($line = $reader.ReadLine())) {
            $lineNo++
            if ($File.Extension -in @('.bat', '.cmd') -and $line -match '^\s*(?:::|@?\s*rem(?:\s|$))') { continue }
            if ($File.Extension -in @('.ps1', '.psm1') -and $line -match '^\s*#') { continue }
            foreach ($key in $patterns.Keys) {
                if ($found.ContainsKey($key)) { continue }
                if (($key -eq 'VBScript script element') -and -not $isMarkup) { continue }
                if ($regexes[$key].IsMatch($line)) { $found[$key] = $lineNo }
            }
        }
    } finally { $reader.Dispose() }
    foreach ($key in $patterns.Keys) {
        if ($found.ContainsKey($key)) {
            Add-Finding $Root $RelativePath 'Text indicator' ('{0} (line {1})' -f $key, $found[$key]) `
                'Review the call site and verify which deployment or workflow uses it.'
        }
    }
}

for ($index = 0; $index -lt $roots.Count; $index++) {
    $root = $roots[$index]
    $label = 'R{0}' -f ($index + 1)
    $separators = [char[]]@([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    $prefix = $root.FullName.TrimEnd($separators)
    $queue = [Collections.Generic.Queue[IO.DirectoryInfo]]::new()
    $queue.Enqueue($root)
    while ($queue.Count -gt 0) {
        $dir = $queue.Dequeue()
        try {
            $entries = @(Get-ChildItem -LiteralPath $dir.FullName -Force -ErrorAction Stop)
        } catch {
            $where = $dir.FullName.Substring($prefix.Length).TrimStart($separators)
            if (-not $where) { $where = '.' }
            Add-Coverage $label $where 'Error' ('Directory could not be enumerated. ' + $_.Exception.Message)
            continue
        }
        foreach ($entry in $entries) {
            $relative = $entry.FullName.Substring($prefix.Length).TrimStart($separators)
            $relative = $relative.Replace([IO.Path]::DirectorySeparatorChar, [char]'/')
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                Add-Coverage $label $relative 'Skipped' 'Reparse points (including symbolic links and junctions) are not followed.'
                continue
            }
            if ($entry -is [IO.DirectoryInfo]) { $queue.Enqueue($entry); continue }
            if ($entry -isnot [IO.FileInfo]) { continue }
            $stats.FilesSeen++
            $ext = $entry.Extension
            try {
                if ($ext -in @('.vbs', '.vbe')) {
                    $stats.ScriptFiles++
                    Add-Finding $label $relative 'Script artifact' ("{0} file present" -f $ext.ToLowerInvariant()) `
                        'Identify its owner and usage before deciding to retire or replace it.'
                } elseif ($ext -eq '.msi') {
                    if ($SkipMsi) { Add-Coverage $label $relative 'Skipped' 'MSI inspection disabled by -SkipMsi.'; continue }
                    if (-not $msiAvailable) { Add-Coverage $label $relative 'Unavailable' $msiUnavailableReason; continue }
                    $actions = [Lijane.VBScriptReadiness.WindowsInstallerReader]::Read($entry.FullName)
                    $stats.MsiScanned++
                    foreach ($action in $actions) {
                        $baseType = $action.Type -band 0x3f
                        $source = switch ($baseType) { 6 { 'Binary table' } 22 { 'Installed file' } 38 { 'Inline script' } 54 { 'Property' } }
                        $evidence = '{0} (base type {1}, raw type {2}, {3})' -f $action.Name, $baseType, $action.Type, $source
                        Add-Finding $label $relative 'MSI custom action' $evidence `
                            'Check sequencing and conditions. Validate package operations on a pilot without VBScript.'
                    }
                } elseif ($ext -in $textExtensions) {
                    if ($entry.Length -gt ($MaxTextFileMB * 1MB)) {
                        Add-Coverage $label $relative 'Skipped' 'Text file exceeds the configured size limit.'
                        continue
                    }
                    Scan-Wrapper $entry $label $relative
                    $stats.TextScanned++
                }
            } catch {
                Add-Coverage $label $relative 'Error' ('File could not be fully inspected. ' + $_.Exception.Message)
            }
        }
    }
}
$report = @{
    Findings = @($findings.ToArray() | Sort-Object Root, Path, Category, Evidence)
    Coverage = @($coverage.ToArray() | Sort-Object Root, Path, Status, Detail)
    RootMap = @(for ($i = 0; $i -lt $roots.Count; $i++) {
        [pscustomobject]@{ Root = ('R{0}' -f ($i + 1)); Path = $roots[$i].FullName }
    })
    Stats = $stats; OutputDirectory = $OutputDirectory; Demo = $Demonstration.IsPresent
}
Write-ReadinessReport @report
