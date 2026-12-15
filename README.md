# VBScript Readiness Scanner

**Find VBScript hiding in your Windows deployment sources, including inside MSI packages.**

An open-source PowerShell tool from [Lijane Consulting](https://lijaneconsulting.com/) for Digital Workplace, endpoint management, and application packaging teams. Run it against a local packaging directory or a share used for Microsoft Configuration Manager (MECM/SCCM) or Intune application sources.

Microsoft plans to disable VBScript by default in the Windows 11 annual feature update planned for 2027. It remains optional in that phase, before removal in a later release. This scanner helps you decide what to review before piloting that change. See [Microsoft's deprecation FAQ](https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-frequently-asked-questions/4581478).

## Quick start

Download or clone this repository as a folder, then run the following from its root on Windows. The scanner uses the adjacent `src/` directory, so keep it alongside the entry script.

```powershell
.\Invoke-VBScriptReadinessScan.ps1 -Path 'D:\DeploymentSources' -OutputDirectory '.\reports\pilot'
```

Scan multiple roots using the same report. Supply paths literally, with no wildcards.

```powershell
.\Invoke-VBScriptReadinessScan.ps1 `
    -Path '\\server\Sources\Applications', '\\server\Sources\OSD' `
    -OutputDirectory '.\reports\full-scan' `
    -MaxTextFileMB 16
```

- **Windows:** Designed for Windows PowerShell 5.1 and PowerShell 7. MSI inspection uses the built-in Windows Installer API through a small bundled C# reader. No PowerShell modules, administrator rights, or Internet connection are required for normal use. You need read access to the sources and write access to the report directory. If system policy prevents the native reader from compiling, the report records MSI coverage as unavailable. The scanner does not change policy.
- **Other platforms:** PowerShell 7 can inspect text and inventory script files. MSI inspection is marked unavailable.
- Use `-SkipMsi` when you intentionally want a file-and-text-only run. Skipped packages are listed in coverage.
- Use a new output directory for each run. Existing report files are never overwritten.
- The scanner does not run discovered scripts, install packages, change source files, connect to MECM/Intune APIs, or upload results.

## What it finds

| Category | Signal | How to interpret it |
| --- | --- | --- |
| Script artifact | A `.vbs` or `.vbe` file is present | Find its owner and determine whether anything calls it. |
| Text indicator | A same-line `cscript`/`wscript` reference with a `.vbs`/`.vbe` argument or explicit `//E:VBScript` selector in a supported wrapper, or a VBScript script element in WSF/HTA markup | Review the reported line. Static matching cannot determine whether code executes. |
| MSI custom action | A row in the MSI `CustomAction` table declares a VBScript action | Review sequencing, conditions and affected operations before testing the package. |

Text inspection covers `.cmd`, `.bat`, `.ps1`, `.psm1`, `.wsf`, and `.hta`. Identical indicator categories within a file show the first matching line per rule. The default size limit is 8 MiB per text file; the reader defaults to UTF-8 and recognizes common Unicode BOMs. Common full-line CMD and PowerShell comments are ignored, but matches in strings and other comments are possible.

MSI inspection enumerates base types **6** (Binary table), **22** (installed file), **38** (inline text), and **54** (property). It masks out execution flags before classifying and reports both base and raw types. It does not read or expose script bodies. An MSI with no `CustomAction` table is a valid result, while an unreadable package is recorded as a coverage error. See Microsoft's [Custom Action Sources](https://learn.microsoft.com/en-us/windows/win32/msi/custom-action-sources) and [detection strategies](https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-detection-strategies-for-windows/4414325).

## Read the results

| Output | Use it for |
| --- | --- |
| `readiness-report.html` | Share a standalone summary internally. Open it locally. |
| `readiness-findings.csv` | Filter and triage indicators in Excel, Power BI or PowerShell. |
| `readiness-coverage.csv` | Review errors, exclusions and unavailable inspection before interpreting the findings. |

[Download the synthetic example HTML report](examples/readiness-report.html) and open it in a browser. GitHub may show the HTML source instead of rendering it. To generate a fresh copy from the bundled synthetic records:

```powershell
.\examples\New-ExampleReport.ps1 -OutputDirectory '.\reports\demo'
```

The example illustrates the output format. It is not a customer scan or evidence of an installation failure. Actual reports may expose internal filenames, action names and root paths. Review them before sharing outside your team. Finding paths are root-relative, with root IDs mapped to full input paths in HTML. Reports do not include matched source lines or MSI script bodies. For spreadsheet safety, CSV cells that could be interpreted as formulas are prefixed with an apostrophe.

## Limits and next step

- This is a **static source inventory**, not endpoint telemetry or a compatibility certification. No findings does not mean you can disable VBScript safely.
- It does not inspect installed applications, Windows events, registry settings, GPOs, MECM/Intune objects, archives or MSI transforms/patches. It does not unpack EXEs, CABs, ZIPs or `.intunewin` packages. Scan the underlying source directories when available.
- Generated paths, variable-only arguments, multiline commands, indirect COM dependencies, and some encodings may be missed. Windows Script Host references using other languages are not automatically flagged.
- Reparse points are not followed. Identical roots are deduplicated; avoid overlapping roots to prevent counting the same files twice.
- Review the coverage report, identify owners and active deployments, then test affected scenarios on a controlled pilot where VBScript is unavailable. For MSI packages, include installation, repair and uninstall as applicable.

## Tests

```powershell
.\tests\Invoke-Tests.ps1
# On Windows, require the native MSI integration checks:
.\tests\Invoke-Tests.ps1 -RequireWindowsMsi
```

The test suite has no external module dependencies. It covers detection, exclusions, read-only behavior, report escaping, and empty results. The Windows tests generate disposable MSI databases with positive and negative custom actions, including flagged action types, and verify that the scanner leaves the databases unchanged. They do not execute or install the MSI fixtures. GitHub Actions is configured for Windows PowerShell 5.1, PowerShell 7 on Windows, and PowerShell 7 on Linux.

## About

[Lijane Consulting](https://lijaneconsulting.com/) helps Digital Workplace teams assess and modernize Windows endpoint environments. If you need to connect findings to active deployments and prioritize a migration, get in touch through the website.

Released under the [MIT License](LICENSE).
