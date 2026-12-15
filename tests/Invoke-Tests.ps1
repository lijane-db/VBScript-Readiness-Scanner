#Requires -Version 5.1
[CmdletBinding()]
param([switch]$RequireWindowsMsi)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script:passed = 0
function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "FAIL: $Message" }
    $script:passed++
    Write-Host "PASS: $Message"
}
$repo = Split-Path -Parent $PSScriptRoot
$scanner = Join-Path $repo 'Invoke-VBScriptReadinessScan.ps1'
$reader = Join-Path $repo 'src/WindowsInstallerReader.cs'
if (-not ('Lijane.VBScriptReadiness.WindowsInstallerReader' -as [type])) { Add-Type -Path $reader }
Assert-True ($null -ne ('Lijane.VBScriptReadiness.WindowsInstallerReader' -as [type])) 'Native reader compiles'

$work = Join-Path ([IO.Path]::GetTempPath()) ('vbscan-' + [Guid]::NewGuid().ToString('N'))
$source = Join-Path $work 'sources [scope]'
$nested = Join-Path $source 'App'
[void][IO.Directory]::CreateDirectory($nested)
try {
    [IO.File]::WriteAllText((Join-Path $nested 'Legacy.VBS'), 'Rem inert fixture')
    [IO.File]::WriteAllText((Join-Path $nested 'Encoded.vbe'), '')
    [IO.File]::WriteAllText((Join-Path $source 'Install.cmd'), @'
@REM cscript ignored.vbs
cscript.exe "%~dp0App\Legacy.VBS"
echo unrelated
'@)
    [IO.File]::WriteAllText((Join-Path $source 'Engine.ps1'), @'
# wscript ignored.vbs
& "$env:windir\System32\wscript.exe" '//E:VBScript' $path
'@)
    [IO.File]::WriteAllText((Join-Path $source 'Encoded.cmd'), 'wscript.exe "App\Encoded.vbe"')
    [IO.File]::WriteAllText((Join-Path $source 'Harness.wsf'), '<job><script language="VBScript">Rem inert fixture</script></job>', [Text.Encoding]::Unicode)
    [IO.File]::WriteAllText((Join-Path $source 'Negative.bat'), "@rem cscript no.vbs`n:: wscript.exe no.vbs`ncscript.exe not-a-script.vbs.txt")
    [IO.File]::WriteAllText((Join-Path $source 'Negative.psm1'), '# cscript no.vbs')
    [IO.File]::WriteAllText((Join-Path $source 'Negative.hta'), '<script language="JScript"></script>')
    [IO.File]::WriteAllText((Join-Path $source 'Oversized.ps1'), ('a' * (1MB + 1)))
    [IO.File]::WriteAllText((Join-Path $source 'Ignore.txt'), 'cscript ignored.vbs')
    [IO.File]::WriteAllText((Join-Path $source 'Broken.msi'), 'not an MSI database')
    if ($env:OS -ne 'Windows_NT') {
        New-Item -ItemType SymbolicLink -Path (Join-Path $source 'external-link') -Target $work | Out-Null
    }

    $before = (Get-FileHash -LiteralPath (Join-Path $source 'Install.cmd')).Hash
    $out = Join-Path $work 'report'
    $result = & $scanner -Path @($source, $source) -OutputDirectory $out -MaxTextFileMB 1 -SkipMsi
    $findings = @(Import-Csv -LiteralPath $result.FindingsCsv)
    $coverage = @(Import-Csv -LiteralPath $result.CoverageCsv)
    Assert-True ($result.Roots -eq 1) 'Duplicate literal roots are deduplicated'
    Assert-True ($result.Findings -eq 6) 'Expected six indicators without false positives in the fixture'
    Assert-True ($result.ScriptFiles -eq 2) 'Standalone VBS and VBE are both detected'
    Assert-True (@($findings | Where-Object Path -eq 'App/Legacy.VBS').Count -eq 1) 'Nested paths are portable and case-insensitive extensions are supported'
    Assert-True (@($findings | Where-Object { $_.Evidence -eq 'Script host with VBS argument (line 2)' }).Count -eq 1) 'Wrapper evidence records the right line'
    Assert-True (@($findings | Where-Object { $_.Evidence -like 'Explicit VBScript engine*' }).Count -eq 1) 'Explicit engine selector is reported'
    Assert-True (@($findings | Where-Object { $_.Evidence -like 'Script host with encoded VBS*' }).Count -eq 1) 'Encoded wrapper references are identified'
    Assert-True (@($findings | Where-Object { $_.Evidence -like 'VBScript script element*' }).Count -eq 1) 'UTF-16 markup is detected'
    Assert-True (@($findings | Where-Object { $_.Path -like 'Negative*' }).Count -eq 0) 'Common full-line comments and unrelated engines are ignored'
    Assert-True (@($coverage | Where-Object { $_.Path -eq 'Oversized.ps1' -and $_.Status -eq 'Skipped' }).Count -eq 1) 'Oversized text is listed in coverage'
    Assert-True (@($coverage | Where-Object { $_.Path -eq 'Broken.msi' -and $_.Detail -like '*SkipMsi*' }).Count -eq 1) 'Explicit MSI exclusion is listed in coverage'
    Assert-True ((Get-FileHash -LiteralPath (Join-Path $source 'Install.cmd')).Hash -eq $before) 'Scanner does not modify the source wrapper'
    if ($env:OS -ne 'Windows_NT') {
        Assert-True (@($coverage | Where-Object { $_.Path -eq 'external-link' -and $_.Status -eq 'Skipped' }).Count -eq 1) 'Linked directories are not traversed'
        $other = & $scanner -Path $source -OutputDirectory (Join-Path $work 'nonwindows')
        Assert-True (@(Import-Csv -LiteralPath $other.CoverageCsv | Where-Object Status -eq 'Unavailable').Count -eq 1) 'Non-Windows MSI coverage is explicit'
    }
    $htmlHash = (Get-FileHash -LiteralPath $result.HtmlReport).Hash
    $refused = $false
    try { & $scanner -Path $source -OutputDirectory $out -SkipMsi | Out-Null }
    catch { $refused = $_.Exception.Message -like '*Report already exists*' }
    Assert-True ($refused -and (Get-FileHash -LiteralPath $result.HtmlReport).Hash -eq $htmlHash) 'Existing reports cannot be overwritten'

    $empty = Join-Path $work 'empty'
    [void][IO.Directory]::CreateDirectory($empty)
    $noFindings = & $scanner -Path $empty -OutputDirectory (Join-Path $work 'empty-output')
    Assert-True ($noFindings.Findings -eq 0 -and $noFindings.CoverageEntries -eq 0) 'Empty roots produce valid reports'
    Assert-True ((Get-Content -LiteralPath $noFindings.FindingsCsv -Raw) -match '"Root","Path","Category"') 'Empty CSV includes headers'
    Assert-True ((Get-Content -LiteralPath $noFindings.HtmlReport -Raw) -match 'No indicators found') 'Empty HTML has a clear state'

    . (Join-Path $repo 'src/Reporting.ps1')
    $synthetic = [pscustomobject]@{
        Root='R1'; Path='  =2+2'; Category='Text indicator'; Evidence='<script>no</script>'; Recommendation='Review'
    }
    $summary = @{ Roots=1; FilesSeen=1; TextScanned=1; ScriptFiles=0; MsiScanned=0 }
    $special = Write-ReadinessReport -Findings @($synthetic) -Coverage @() -RootMap @() -Stats $summary `
        -OutputDirectory (Join-Path $work 'escaping') -Demo $true
    $page = Get-Content -LiteralPath $special.HtmlReport -Raw
    Assert-True ($page -match '&lt;script&gt;no&lt;/script&gt;' -and $page -notmatch '<script>') 'HTML escapes dynamic content'
    Assert-True ((Import-Csv -LiteralPath $special.FindingsCsv).Path -eq "'  =2+2") 'CSV neutralizes spreadsheet formulas'
    Assert-True ($page -match 'SYNTHETIC EXAMPLE') 'Demo labeling appears in HTML'

    if ($env:OS -eq 'Windows_NT') {
        $fixture = Join-Path $source 'Synthetic.msi'
        $noActions = Join-Path $source 'NoActions.msi'
        & (Join-Path $PSScriptRoot 'New-TestMsi.ps1') -Path $fixture
        & (Join-Path $PSScriptRoot 'New-TestMsi.ps1') -Path $noActions -WithoutCustomActions
        $msiHash = (Get-FileHash -LiteralPath $fixture).Hash
        $win = & $scanner -Path $source -OutputDirectory (Join-Path $work 'native')
        $msiRows = @(Import-Csv -LiteralPath $win.FindingsCsv | Where-Object Category -eq 'MSI custom action')
        $winCov = @(Import-Csv -LiteralPath $win.CoverageCsv)
        Assert-True ($win.MsiScanned -eq 2 -and $msiRows.Count -eq 4) 'Native inspection detects exactly four VBScript action types'
        foreach ($type in @(6, 22, 38, 54)) {
            Assert-True (@($msiRows | Where-Object Evidence -like "*base type $type,*").Count -eq 1) "MSI base type $type detected"
        }
        Assert-True (@($msiRows | Where-Object Evidence -like '*raw type 1062*').Count -eq 1) 'Deferred flag is masked out for detection'
        Assert-True (@($msiRows | Where-Object Evidence -like '*raw type 4150*').Count -eq 1) '64-bit script flag is masked out for detection'
        Assert-True (@($winCov | Where-Object { $_.Path -eq 'Broken.msi' -and $_.Status -eq 'Error' }).Count -eq 1) 'A malformed MSI yields a coverage error'
        Assert-True (@($winCov | Where-Object Path -eq 'NoActions.msi').Count -eq 0) 'No CustomAction table is a valid result'
        Assert-True ((Get-FileHash -LiteralPath $fixture).Hash -eq $msiHash) 'Native inspection leaves the MSI byte-identical'
    } elseif ($RequireWindowsMsi) {
        throw 'Windows MSI integration is required, but this host is not Windows.'
    } else {
        Write-Host 'SKIP: Native Windows MSI integration (requires Windows).'
    }
    Write-Host "PASS: $script:passed assertions completed."
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
