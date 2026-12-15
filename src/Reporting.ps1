function ConvertTo-ReportHtmlText {
    param([AllowNull()][object]$Value)
    [Net.WebUtility]::HtmlEncode([string]$Value)
}
function ConvertTo-ReportCsvField {
    param([AllowNull()][object]$Value)
    $cell = [string]$Value
    # Guard spreadsheet formula interpretation in untrusted paths/action names.
    if ($cell -match '^[\x00-\x20]*[=+@\-]' -or $cell -match '^[\r\n\t]') { $cell = "'" + $cell }
    '"' + $cell.Replace('"', '""') + '"'
}
function Write-ReportCsv {
    param([IO.Stream]$Stream, [string[]]$Columns, [object[]]$Rows)
    $writer = [IO.StreamWriter]::new($Stream, [Text.UTF8Encoding]::new($true), 4096, $true)
    try {
        $writer.WriteLine((($Columns | ForEach-Object { ConvertTo-ReportCsvField $_ }) -join ','))
        foreach ($row in $Rows) {
            $cells = foreach ($column in $Columns) { ConvertTo-ReportCsvField $row.$column }
            $writer.WriteLine(($cells -join ','))
        }
    } finally { $writer.Dispose() }
}
function ConvertTo-ReportRows {
    param([object[]]$Rows, [string[]]$Columns)
    foreach ($row in $Rows) {
        $cells = foreach ($column in $Columns) { '<td>' + (ConvertTo-ReportHtmlText $row.$column) + '</td>' }
        '<tr>' + ($cells -join '') + '</tr>'
    }
}
function Write-ReadinessReport {
    param(
        [object[]]$Findings, [object[]]$Coverage, [object[]]$RootMap,
        [System.Collections.IDictionary]$Stats,
        [string]$OutputDirectory, [bool]$Demo = $false
    )
    $findCols = @('Root', 'Path', 'Category', 'Evidence', 'Recommendation')
    $covCols = @('Root', 'Path', 'Status', 'Detail')
    $encoding = [Text.UTF8Encoding]::new($false)
    $dirPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
    $directory = [IO.Directory]::CreateDirectory($dirPath)
    $names = @('readiness-report.html', 'readiness-findings.csv', 'readiness-coverage.csv')
    $targets = @($names | ForEach-Object { Join-Path $directory.FullName $_ })
    foreach ($target in $targets) {
        if (Test-Path -LiteralPath $target) { throw "Report already exists. Choose a new output directory. File: $target" }
    }
    $findingRows = (ConvertTo-ReportRows $Findings $findCols) -join "`n"
    if (-not $findingRows) { $findingRows = '<tr><td colspan="5">No indicators found within the inspected scope.</td></tr>' }
    $coverageRows = (ConvertTo-ReportRows $Coverage $covCols) -join "`n"
    if (-not $coverageRows) { $coverageRows = '<tr><td colspan="4">No scan gaps were recorded. Scope limitations still apply.</td></tr>' }
    $rootRows = (ConvertTo-ReportRows $RootMap @('Root', 'Path')) -join "`n"
    $stamp = [DateTime]::UtcNow.ToString("yyyy-MM-dd HH:mm 'UTC'", [Globalization.CultureInfo]::InvariantCulture)
    $badge = if ($Demo) { 'SYNTHETIC EXAMPLE' } else { 'STATIC INVENTORY' }
    $coverageSummary = if ($Coverage.Count) { 'Review the coverage log before drawing conclusions.' } else { 'No scan gaps recorded for supported files.' }
    $html = @"
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>VBScript Readiness Scanner | Lijane Consulting</title>
<style>
:root{color-scheme:light;--ink:#152638;--mute:#435b6d;--line:#cbd9df;--paper:#f0f5f7;--green:#006454}
*{box-sizing:border-box} body{margin:0;background:var(--paper);color:var(--ink);font:16px/1.5 system-ui,sans-serif}
main{max-width:1220px;margin:auto;padding:30px 22px 48px} header{background:#102838;color:#fff;padding:30px;border-radius:12px;border-top:5px solid #6be4bd}
.brand{font-size:.77rem;letter-spacing:.13em;text-transform:uppercase;font-weight:700;color:#9be9d1}
h1{font-size:clamp(2rem,4vw,3rem);line-height:1.12;margin:.45rem 0}.meta{color:#d5e7ee;margin:0}
.metrics{display:grid;grid-template-columns:repeat(auto-fit,minmax(135px,1fr));gap:10px;margin:18px 0}
.card{background:white;border:1px solid var(--line);border-radius:8px;padding:12px 15px;color:var(--mute)}
.card strong{display:block;color:var(--green);font-size:1.8rem;line-height:1.2}
section{margin-top:22px} h2{margin-bottom:6px} p{margin-top:0}
.note{padding:14px 18px;background:#fff;border-left:4px solid var(--green)}
.table-wrap{overflow:auto;background:white;border:1px solid var(--line);border-radius:8px}
table{width:100%;border-collapse:collapse;font-size:.9rem;text-align:left}
th,td{padding:10px 12px;vertical-align:top;overflow-wrap:anywhere;border-bottom:1px solid #e6eef1}
th{background:#e2edf0} tbody tr:last-child td{border-bottom:0} tbody tr:nth-child(even){background:#f8fafb}
footer{color:var(--mute);font-size:.85rem;margin-top:24px}
@media print{body{background:white}main{padding:0}header{color:#102838;background:white}.brand,.meta{color:#435b6d}.table-wrap{overflow:visible} tr{break-inside:avoid}}
</style>
</head>
<body><main>
<header>
<div class="brand">Lijane Consulting / $badge</div>
<h1>VBScript Readiness Scanner</h1>
<p class="meta">Deployment source inventory &nbsp;&middot;&nbsp; $stamp</p>
</header>
<div class="metrics" aria-label="Scan totals">
<div class="card"><strong>$($Findings.Count)</strong>Indicators</div>
<div class="card"><strong>$($Stats.FilesSeen)</strong>Files encountered</div>
<div class="card"><strong>$($Stats.ScriptFiles)</strong>Script artifacts</div>
<div class="card"><strong>$($Stats.TextScanned)</strong>Text files inspected</div>
<div class="card"><strong>$($Stats.MsiScanned)</strong>MSIs inspected</div>
<div class="card"><strong>$($Coverage.Count)</strong>Coverage entries</div>
</div>
<p class="note"><strong>Interpretation.</strong> Static evidence identifies candidates for review, not runtime usage or confirmed breakage. $coverageSummary</p>
<section><h2>Findings</h2><p>Identify the owner and confirm deployment scope before testing on a pilot.</p>
<div class="table-wrap"><table aria-label="Findings">
<thead><tr><th>Root</th><th>Path</th><th>Category</th><th>Evidence</th><th>Recommended next step</th></tr></thead>
<tbody>$findingRows</tbody></table></div></section>
<section><h2>Coverage</h2><p>Access errors, missed inspection and intentional exclusions.</p>
<div class="table-wrap"><table aria-label="Coverage log">
<thead><tr><th>Root</th><th>Path</th><th>Status</th><th>Detail</th></tr></thead>
<tbody>$coverageRows</tbody></table></div></section>
<section><h2>Scanned roots</h2>
<div class="table-wrap"><table aria-label="Input roots">
<thead><tr><th>ID</th><th>Directory</th></tr></thead><tbody>$rootRows</tbody></table></div></section>
<footer>VBScript Readiness Scanner v1.0.0. Scan reports may include internal names and paths. Review before sharing.</footer>
</main></body></html>
"@
    $streams = [Collections.Generic.List[IO.FileStream]]::new()
    $newFiles = [Collections.Generic.List[string]]::new()
    $success = $false
    try {
        foreach ($target in $targets) {
            $stream = [IO.File]::Open($target, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
            $streams.Add($stream)
            $newFiles.Add($target)
        }
        $bytes = $encoding.GetBytes($html)
        $streams[0].Write($bytes, 0, $bytes.Length)
        Write-ReportCsv -Stream $streams[1] -Columns $findCols -Rows $Findings
        Write-ReportCsv -Stream $streams[2] -Columns $covCols -Rows $Coverage
        foreach ($stream in $streams) { $stream.Flush() }
        $success = $true
    } finally {
        foreach ($stream in $streams) { $stream.Dispose() }
        if (-not $success) {
            foreach ($target in $newFiles) { Remove-Item -LiteralPath $target -ErrorAction SilentlyContinue }
        }
    }
    [pscustomobject][ordered]@{
        Roots = $Stats.Roots; FilesSeen = $Stats.FilesSeen; ScriptFiles = $Stats.ScriptFiles
        TextScanned = $Stats.TextScanned; MsiScanned = $Stats.MsiScanned
        Findings = $Findings.Count; CoverageEntries = $Coverage.Count
        HtmlReport = $targets[0]; FindingsCsv = $targets[1]; CoverageCsv = $targets[2]
    }
}
