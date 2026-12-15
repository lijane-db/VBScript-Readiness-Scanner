# Creates a synthetic MSI database using the Windows Installer COM API.
# No installable product or executable sequence is authored.
param(
    [Parameter(Mandatory)][string]$Path,
    [switch]$WithoutCustomActions
)
$ErrorActionPreference = 'Stop'
$folder = [IO.Path]::GetDirectoryName($Path)
$installer = $null
$db = $null
try {
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $invoke = [Reflection.BindingFlags]::InvokeMethod
    $db = $installer.GetType().InvokeMember('OpenDatabase', $invoke, $null, $installer, @($Path, 3))
    $properties = @("Property`tValue", "s72`tl0", "Property`tProperty", "TESTMARKER`tSynthetic")
    [IO.File]::WriteAllLines((Join-Path $folder 'Property.idt'), $properties, [Text.Encoding]::ASCII)
    [void]$db.GetType().InvokeMember('Import', $invoke, $null, $db, @($folder, 'Property.idt'))
    if (-not $WithoutCustomActions) {
        $actions = @(
            "Action`tType`tSource`tTarget"
            "s72`ti2`tS72`tL0"
            "CustomAction`tAction"
            "BinaryVbs`t6`tBinaryMarker`tMain"
            "InstalledVbs`t22`tFileMarker`tMain"
            "InlineVbsDeferred`t1062`t`tRem synthetic fixture"
            "PropertyVbs64`t4150`tSCRIPT`t"
            "InlineJScript`t37`t`t// synthetic fixture"
            "PropertyExe`t50`tPROPERTY`t"
        )
        [IO.File]::WriteAllLines((Join-Path $folder 'CustomAction.idt'), $actions, [Text.Encoding]::ASCII)
        [void]$db.GetType().InvokeMember('Import', $invoke, $null, $db, @($folder, 'CustomAction.idt'))
    }
    [void]$db.GetType().InvokeMember('Commit', $invoke, $null, $db, @())
} finally {
    if ($null -ne $db) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($db) }
    if ($null -ne $installer) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) }
    foreach ($name in @('Property.idt', 'CustomAction.idt')) {
        Remove-Item -LiteralPath (Join-Path $folder $name) -ErrorAction SilentlyContinue
    }
}
