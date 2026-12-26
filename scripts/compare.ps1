<#
.SYNOPSIS
    Compares two builds of CascadeNative, from the evidence of their step E2. Changes nothing.

.DESCRIPTION
    Four questions, answered apart, because a yes to one says nothing about the next:
    1. The same configuration: the same recipe, source, dependencies, features and tools.
    2. ABI compatible: the same abiKey (public headers, compile definitions, line). docs/COMPATIBILITY.md.
    3. The same functions: the same DLL names, the same exported symbols and imports in each DLL.
    4. The same bytes: the SHA-256 of every DLL and resource file.
    Exit code 0 when 1 to 3 hold; 4 is reported, and is required only with -Exact.
    An abiKey is never copied from one build to another to make them equal.

.EXAMPLE
    .\scripts\compare.ps1 -A out\occt-8.0.2\b1 -B out\occt-8.0.2\b2
#>
param(
    [Parameter(Mandatory = $true)][string]$A,
    [Parameter(Mandatory = $true)][string]$B,
    [switch]$Exact
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$A = (Resolve-Path -LiteralPath $A).ProviderPath; $B = (Resolve-Path -LiteralPath $B).ProviderPath

function Read-Manifest([string]$Out) {
    $path = Join-Path $Out 'evidence\E2-manifest.json'
    if (-not (Test-Path -LiteralPath $path)) { throw "$Out has no E2-manifest.json: run its step E2 first." }
    Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}
$ma = Read-Manifest $A; $mb = Read-Manifest $B
& "$PSScriptRoot\enter-msvc.ps1" -Config $ma.config | Out-Null   # dumpbin, for the exports and imports
$failed = $false
function Write-Answer([string]$Question, [string[]]$Differences, [string]$Same) {
    if ($Differences) {
        '{0,-24} NO, {1} differences' -f $Question, $Differences.Count
        $Differences | Select-Object -First 20 | ForEach-Object { "    $_" }
        if ($Differences.Count -gt 20) { "    ... $($Differences.Count - 20) more" }
    }
    else { '{0,-24} yes; {1}' -f $Question, $Same }
}

# 1. Configuration.
$identity = @()
foreach ($name in 'config', 'version', 'rid', 'recipeSha256', 'minimumVcRedist') { if ("$($ma.$name)" -ne "$($mb.$name)") { $identity += "${name}: $($ma.$name) / $($mb.$name)" } }
foreach ($name in 'source', 'dependencies', 'features', 'toolchain') {
    $ja = $ma.$name | ConvertTo-Json -Depth 5 -Compress; $jb = $mb.$name | ConvertTo-Json -Depth 5 -Compress
    if ($ja -ne $jb) { $identity += "${name}: $ja / $jb" }
}
Write-Answer '1. configuration' $identity "$($ma.config), recipe $($ma.recipeSha256.Substring(0, 16))..., $($ma.toolchain.msvcToolset), SDK $($ma.toolchain.windowsSdk)"
if ($identity) { $failed = $true }

# 2. ABI.
$abi = @()
if ($ma.abi.line -ne $mb.abi.line) { $abi += "line: $($ma.abi.line) / $($mb.abi.line)" }
if ($ma.abi.key -ne $mb.abi.key) { $abi += "abiKey: $($ma.abi.key) / $($mb.abi.key)" }
Write-Answer '2. ABI compatible' $abi "line $($ma.abi.line), abiKey $($ma.abi.key)"
if ($abi) { $failed = $true }

# 3. Functions: names, exports and imports of the DLLs, from the stage of each build.
$functions = @()
$fa = @{}; foreach ($file in $ma.files) { $fa[$file.name] = $file }
$fb = @{}; foreach ($file in $mb.files) { $fb[$file.name] = $file }
foreach ($name in $fa.Keys) { if (-not $fb.ContainsKey($name)) { $functions += "only in A: $name" } }
foreach ($name in $fb.Keys) { if (-not $fa.ContainsKey($name)) { $functions += "only in B: $name" } }
$symbols = 0
foreach ($name in $fa.Keys | Where-Object { $fb.ContainsKey($_) } | Sort-Object) {
    $da = Get-DllInfo (Join-Path $A "stage\runtime\$name"); $db = Get-DllInfo (Join-Path $B "stage\runtime\$name")
    $symbols += $da.Exports.Count
    if (($da.Exports -join "`n") -cne ($db.Exports -join "`n")) { $functions += "exports differ: $name" }
    if ((($da.Imports | Sort-Object) -join "`n") -ne (($db.Imports | Sort-Object) -join "`n")) { $functions += "imports differ: $name" }
}
Write-Answer '3. same functions' $functions "$($fa.Count) DLLs, $symbols exported symbols, the same imports"
if ($functions) { $failed = $true }

# 4. Bytes.
$bytes = @()
foreach ($name in $fa.Keys | Where-Object { $fb.ContainsKey($_) } | Sort-Object) { if ($fa[$name].sha256 -ne $fb[$name].sha256) { $bytes += "DLL: $name" } }
$ra = @{}; foreach ($resource in $ma.resources) { $ra[$resource.path] = $resource.sha256 }
foreach ($resource in $mb.resources) { if ($ra[$resource.path] -ne $resource.sha256) { $bytes += "resource: $($resource.path)" } }
if (@($ma.resources).Count -ne @($mb.resources).Count) { $bytes += "resources: $(@($ma.resources).Count) / $(@($mb.resources).Count) files" }
Write-Answer '4. same bytes' $bytes "$($fa.Count) DLLs and $(@($ma.resources).Count) resource files, SHA-256 for SHA-256"
if ($Exact -and $bytes) { $failed = $true }

if ($failed) { exit 1 }
exit 0
