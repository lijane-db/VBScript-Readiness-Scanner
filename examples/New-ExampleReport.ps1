#Requires -Version 5.1
# Produces a report from synthetic records, without scanning or installing anything.
[CmdletBinding()]
param([string]$OutputDirectory = (Join-Path $PSScriptRoot 'generated'))
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'src/Reporting.ps1')

$findings = @(
    [pscustomobject]@{
        Root='R1'; Path='Accounting/Deploy.cmd'; Category='Text indicator'
        Evidence='Script host with VBS argument (line 12)'
        Recommendation='Review the call site and verify which deployment or workflow uses it.'
    }
    [pscustomobject]@{
        Root='R1'; Path='Accounting/Scripts/MapShare.vbs'; Category='Script artifact'
        Evidence='.vbs file present'
        Recommendation='Identify its owner and usage before deciding to retire or replace it.'
    }
    [pscustomobject]@{
        Root='R1'; Path='Engineering/LegacyCAD.msi'; Category='MSI custom action'
        Evidence='SetLegacyProfile (base type 38, raw type 1062, Inline script)'
        Recommendation='Check sequencing and conditions. Validate package operations on a pilot without VBScript.'
    }
    [pscustomobject]@{
        Root='R1'; Path='Support/Bootstrap.wsf'; Category='Text indicator'
        Evidence='VBScript script element (line 4)'
        Recommendation='Review the call site and verify which deployment or workflow uses it.'
    }
)
$coverage = @(
    [pscustomobject]@{ Root='R1'; Path='Archive'; Status='Skipped'; Detail='Reparse points (including symbolic links and junctions) are not followed.' }
    [pscustomobject]@{ Root='R1'; Path='Packaging/MissingMedia.msi'; Status='Error'; Detail='File could not be fully inspected. Open database read-only failed (Windows Installer error 1620).' }
)
$stats = @{ Roots=1; FilesSeen=15; ScriptFiles=1; TextScanned=6; MsiScanned=4 }
$roots = @([pscustomobject]@{ Root='R1'; Path='D:\Demo\DeploymentSources' })
Write-ReadinessReport -Findings $findings -Coverage $coverage -RootMap $roots -Stats $stats -OutputDirectory $OutputDirectory -Demo $true
