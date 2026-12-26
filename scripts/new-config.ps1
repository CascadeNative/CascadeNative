<#
.SYNOPSIS
    Makes the configuration of another OCCT version from an existing one. Downloads and compiles nothing.

.DESCRIPTION
    Writes configs/occt-<version> and packaging/features/occt-<version>.md, and changes no other file. The version, the
    tag, the SHA-512 of the source, the ABI line, the suffix of the DLLs and the name of the FreeType DLL are set
    everywhere from the parameters; scripts/common.ps1 (Get-Pins) then refuses a configuration where they disagree.

    What was measured for the old version is not copied: the abiKey, the baselines, the exceptions of the headers, the ABI
    exceptions and the tested features are empty or "not verified". What a person must do next: the list that this script
    prints, and docs/ADDING-OCCT-VERSION.md.

.PARAMETER Sha512
    The SHA-512 of the archive of the tag, https://github.com/Open-Cascade-SAS/OCCT/archive/<tag>.tar.gz.

.PARAMETER Line
    The ABI line. Default: cn and the digits of the version, cn803 for 8.0.3.

.EXAMPLE
    .\scripts\new-config.ps1 -Occt 8.0.3 -Sha512 <128 hexadecimal digits>
#>
param(
    [Parameter(Mandatory = $true)][string]$Occt,
    [Parameter(Mandatory = $true)][string]$Sha512,
    [string]$Tag,
    [string]$Line,
    [string]$From
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$pins = Get-Pins $From
if ($Occt -notmatch '^\d+\.\d+\.\d+$') { throw "-Occt must be a version such as 8.0.3: '$Occt'" }
if (-not $Tag) { $Tag = "V$($Occt.Replace('.', '_'))" }
if (-not $Line) { $Line = "cn$($Occt.Replace('.', ''))" }
if ($Line -cnotmatch '^cn\d+[a-z]?$') { throw "-Line must be cn, digits and at most one letter: '$Line'" }
if ($Sha512 -cnotmatch '^[0-9a-f]{128}$') { throw '-Sha512 must be 128 hexadecimal digits in lower case' }
$name = "occt-$Occt"
$folder = "$ProjectRoot\configs\$name"; $features = "$ProjectRoot\packaging\features\$name.md"
foreach ($path in $folder, $features) { if (Test-Path -LiteralPath $path) { throw "$path exists already: a configuration is never written over" } }
foreach ($other in Get-ConfigNames) { if ((Get-Pins $other).Suffix -ceq "-$Line") { throw "the line $Line belongs to $other already: give -Line" } }

$oldLine = $pins.Suffix.TrimStart('-')
# The longest first: no value is a part of one that is replaced after it.
$values = [ordered]@{ $pins.OcctSha512 = $Sha512; $pins.OcctTag = $Tag; $pins.Config = $name; $oldLine = $Line; $pins.OcctVersion = $Occt }
function Convert-Text([string]$Text) {
    foreach ($old in $values.Keys) { $Text = [regex]::Replace($Text, '(?<![\w.])' + [regex]::Escape($old) + '(?!\d|\.\d+\.)', $values[$old].Replace('$', '$$')) }
    $Text
}
function Write-New([string]$Path, [string]$Text) { New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null; [IO.File]::WriteAllText($Path, $Text) }

foreach ($file in Get-ChildItem -LiteralPath $pins.ConfigFolder -Recurse -File) {
    $relative = $file.FullName.Substring($pins.ConfigFolder.Length + 1)
    if ($relative -in 'abi-exceptions.txt', 'header-exceptions.txt') { continue }   # facts of one OCCT version
    $source = $file.FullName
    # The public text: the README of the first port has a history that belongs to it only.
    if ($relative -eq 'ports\opencascade\README.md') { $source = "$ProjectRoot\packaging\public\port-README.md" }
    $text = Convert-Text ([IO.File]::ReadAllText($source))
    if ($relative -eq 'vcpkg.json') { $text = $text -replace '"version-string": "[^"]*"', "`"version-string`": `"$Occt.1`"" }
    if ($relative -eq 'config.json') {
        $text = $text -replace '"status": "[^"]*"', '"status": "experimental"' -replace '"abiKey": "[^"]*"', '"abiKey": ""' -replace '"changedOn": "[^"]*"', "`"changedOn`": `"$(Get-Date -Format yyyy-MM-dd)`""
        $text = [regex]::Replace($text, '(?s)"baselines": \{.*\}\s*\}\s*$', "`"baselines`": {}`n}`n")
    }
    Write-New "$folder\$relative" $text
}
Write-New "$folder\header-exceptions.txt" "# Not measured yet: tests/sdk-check.ps1 -Check Headers -Config $name -Update writes this file, then a person reviews it.`n"
$text = Convert-Text ([IO.File]::ReadAllText("$ProjectRoot\packaging\features\$($pins.Config).md"))
# In the tables of the features, not in the one that explains the words.
$parts = $text -split '(?m)^(?=## 2\. )', 2
if ($parts.Count -ne 2) { throw "packaging\features\$($pins.Config).md has no section 2" }
$parts[1] = [regex]::Replace($parts[1], '\*\*(Tested, write only|Tested|Partial)\*\*', '**Available, not verified**')
Write-New $features ($parts[0] + $parts[1])

[void](Get-Pins $name)
"configs/$name and packaging/features/$name.md, line $Line, version $Occt.1, from $($pins.Config)"
@'
Next, by a person (docs/ADDING-OCCT-VERSION.md):
  1. compare the CMake options, toolkits and resource folders of the new OCCT with the port and config.json
  2. review build-request.txt; tests/self-test.ps1 compares it with the port
  3. choose the versions of FreeType, Draco and RapidJSON, and a vcpkg commit whose ports have them
  4. write the evidence and the limits of packaging/features again: its texts still describe the old measurements
  5. scripts/validate.ps1 -Rebuild; the first E2 stops and gives the abiKey to freeze
'@
