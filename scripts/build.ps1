<#
.SYNOPSIS
    Makes the SDK folder, the Runtime folder and the manifest from an installed build. Compiles nothing.

.DESCRIPTION
    Today only -StageOnly exists: scripts/validate.ps1 runs vcpkg, checks the result and then calls this
    script. Both folders get the same DLL files and the same
    resources (resources-<line>\<folder>, the folders that config.json lists).

.EXAMPLE
    .\scripts\build.ps1 -StageOnly -Config occt-8.0.2 -From <installed tree> -CMakeCache <CMakeCache.txt of OCCT> -To <new folder>
#>
param(
    [switch]$StageOnly,
    [string]$Config,
    [Parameter(Mandatory = $true)][string]$From,
    [Parameter(Mandatory = $true)][string]$CMakeCache,   # which tools really built it
    [Parameter(Mandatory = $true)][string]$To,
    [string]$SourceFiles,        # a folder with the files of sdk.extraHeaders of config.json, from the source of OCCT
    [string]$BuildId = "$(Get-Date -Format yyyyMMdd)-1"
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
if (-not $StageOnly) { throw 'Only -StageOnly exists. scripts/validate.ps1 builds OCCT.' }
if (Test-Path -LiteralPath $To) { throw "$To exists already: choose a new folder." }
$pins = Get-Pins $Config

# --- Files ---------------------------------------------------------------------------------------
$sdk = "$To\sdk"; $runtime = "$To\runtime"
foreach ($folder in "$sdk\include", "$sdk\lib", "$sdk\bin", "$sdk\share\opencascade", $runtime) {
    New-Item -ItemType Directory -Force $folder | Out-Null
}
$headers = Get-HeaderTable $From
foreach ($name in $headers.Keys) { Copy-Item -LiteralPath "$From\include\$name" "$sdk\include" }
# Files that public headers include and that the install rules of OCCT leave out (a defect of OCCT, not changed there).
foreach ($path in $pins.ExtraHeaders) {
    $source = "$SourceFiles\$(Split-Path $path -Leaf)"
    if (-not $SourceFiles -or -not (Test-Path -LiteralPath $source)) { throw "missing: $path of the source of OCCT (-SourceFiles)" }
    Copy-Item -LiteralPath $source "$sdk\include"
}
$headers = Get-HeaderTable $sdk
# RapidJSON, which two public headers of TKDEGLTF include, in its own folder; and the files of CascadeNative.
New-Item -ItemType Directory -Force "$sdk\third-party\include", "$sdk\include\cascadenative" | Out-Null
Copy-Item -LiteralPath "$From\include\rapidjson" "$sdk\third-party\include\rapidjson" -Recurse
Copy-Item "$ProjectRoot\packaging\sdk\*.h" "$sdk\include\cascadenative"
# No CMake target of OCCT names FreeType, so its .lib and headers stay out.
Get-ChildItem -LiteralPath "$From\lib" -Filter TK*.lib | Copy-Item -Destination "$sdk\lib"
Get-ChildItem -LiteralPath "$From\share\opencascade" -Filter *.cmake | Copy-Item -Destination "$sdk\share\opencascade"
# CMake writes into the files of the targets up to which version of itself it knows the policies: one fixed value, so that
# another CMake at the build gives the same SDK. OCCT 8.0.2 was tested with this one.
foreach ($file in Get-ChildItem -LiteralPath "$sdk\share\opencascade" -Filter 'OpenCASCADE*Targets.cmake') {
    $text = [IO.File]::ReadAllText($file.FullName)
    [IO.File]::WriteAllText($file.FullName, [regex]::Replace($text, '(?m)^(cmake_policy\(VERSION [\d.]+\.\.\.)[\d.]+\)', '${1}4.2)'))
}
# OCCT writes its macros for Release only: packaging/sdk/CascadeNativeSdk.cmake gives them to the other configurations.
$userMacros = @(Get-UserDefinition $From | ForEach-Object { [regex]::Match($_, '\$<\$<CONFIG:Release>:([^>]+)>').Groups[1].Value } | Where-Object { $_ })
if (-not $userMacros) { throw 'OCCT gives no macro for Release: its CMake files changed, and packaging/sdk/CascadeNativeSdk.cmake must follow.' }
$sdkCMake = [IO.File]::ReadAllText("$ProjectRoot\packaging\sdk\CascadeNativeSdk.cmake").Replace('@MACROS@', $userMacros -join ' ')
[IO.File]::WriteAllText("$sdk\share\opencascade\CascadeNativeSdk.cmake", $sdkCMake)
$packageFile = "$sdk\share\opencascade\OpenCASCADEConfig.cmake"
[IO.File]::WriteAllText($packageFile, [IO.File]::ReadAllText($packageFile).TrimEnd() + "`n`n# Added by CascadeNative (HorsTheCode), $($pins.ChangedOn).`ninclude (`"`${CMAKE_CURRENT_LIST_DIR}/CascadeNativeSdk.cmake`")`n")
$dlls = @(Get-ChildItem -LiteralPath "$From\bin" -Filter *.dll | Sort-Object Name)
$dlls | Copy-Item -Destination "$sdk\bin"
$dlls | Copy-Item -Destination $runtime

# The run-time files of OCCT that are not inside its DLLs, in a folder named after the ABI line: another
# OCCT beside it in the same program keeps its own. docs/SUPPORTED-FEATURES.md, section "Resources".
$resourceFolder = "resources-$($pins.Suffix.TrimStart('-'))"
$resources = @()
foreach ($name in $pins.Resources) {
    $source = "$From\share\opencascade\$name"
    if (-not (Test-Path -LiteralPath $source)) { throw "missing resource folder: $source" }
    foreach ($folder in "$sdk\$resourceFolder", "$runtime\$resourceFolder") { Copy-Item -LiteralPath $source "$folder\$name" -Recurse -Force:$false -ErrorAction Stop }
}
# OCCT's plugin mechanism (Plugin::Load) reads the library of a plugin from StdResource/Plugin and loads
# "<name>.dll". The file names the original libraries (TKBin...): with the suffix of this line they would load
# nothing, or the library of another OCCT. So each name of a library of this build gets the suffix, like the
# DLL itself (decision D1). Nothing else of the file changes.
$resourceChanges = @()
foreach ($folder in "$sdk\$resourceFolder", "$runtime\$resourceFolder") {
    $plugin = "$folder\StdResource\Plugin"
    if (-not (Test-Path -LiteralPath $plugin)) { continue }
    $text = [IO.File]::ReadAllText($plugin)
    $renamed = [regex]::Replace($text, '(?m)^([0-9A-Fa-f-]+\.Location:[ \t]*)(\w+)([ \t\r]*)$', {
        param($m) if ($pins.Libraries -ccontains $m.Groups[2].Value) { "$($m.Groups[1].Value)$($m.Groups[2].Value)$($pins.Suffix)$($m.Groups[3].Value)" } else { $m.Value } })
    $missing = @([regex]::Matches($renamed, '(?m)^[0-9A-Fa-f-]+\.Location:[ \t]*(\w+)[ \t\r]*$') | ForEach-Object { $_.Groups[1].Value } | Where-Object { -not $_.EndsWith($pins.Suffix) })
    if ($missing) { throw "StdResource/Plugin names a library that this build does not have: $($missing -join ', ')" }
    # LGPL-2.1 section 2a: the changed file says that it was changed, and when (the date of this change).
    $newline = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $renamed = $renamed.TrimEnd("`r", "`n") + "$newline! Changed by CascadeNative (HorsTheCode), $($pins.ChangedOn): each library name has the suffix $($pins.Suffix).$newline"
    [IO.File]::WriteAllText($plugin, $renamed)
    $resourceChanges = @('StdResource/Plugin: every library name has the suffix of the line')
}
foreach ($file in Get-ChildItem -LiteralPath "$runtime\$resourceFolder" -Recurse -File | Sort-Object FullName) {
    $resources += [ordered]@{ path = $file.FullName.Substring($runtime.Length + 1).Replace('\', '/'); bytes = $file.Length; sha256 = Get-FileSha256 $file.FullName }
}

# --- Manifest ------------------------------------------------------------------------------------
$tools = Get-BuildTools $CMakeCache
$abiInfo = Get-AbiInfo $From 'opencascade'
$definitions = (Get-UserDefinition $From) -join "`n"
$macros = [ordered]@{}
foreach ($macro in 'No_Exception', 'OCCT_DEBUG', 'HAVE_RAPIDJSON', 'HAVE_GLES2', 'HAVE_FREEIMAGE', 'HAVE_XLIB') {
    $macros[$macro] = $definitions -cmatch "\b$macro\b"
}

# The inputs of the ABI fingerprint, in a fixed order: docs/COMPATIBILITY.md, section 3.2.
$abi = [ordered]@{
    line               = $pins.Suffix.TrimStart('-')
    occt               = $pins.OcctVersion
    architecture       = 'x64'
    compilerFamily     = $(if ($tools.MsvcToolset -like '14.*') { 'msvc-v14x' } else { "msvc-$($tools.MsvcToolset)" })
    crt                = [regex]::Match($definitions, 'OpenCASCADE_CXX_FLAGS_RELEASE "[^"]*/(M[DT]d?)\b').Groups[1].Value
    iteratorDebugLevel = 0
    cppStandard        = $tools.CppStandard
    allocator          = $tools.Allocator
    macros             = $macros
    headersSha256      = Get-TableSha256 $headers
}
if ($abi.crt -cne 'MD') { throw "The build uses the C runtime '$($abi.crt)', not /MD." }
$abiText = @("source=$($pins.OcctSha512)") + @($abi.Keys | ForEach-Object {
    if ($_ -eq 'macros') { $macros.Keys | ForEach-Object { "$_=$($macros[$_])" } } else { "$_=$($abi[$_])" }
})
$abi.Insert(1, 'key', (Get-TextSha256 ($abiText -join "`n")))
[IO.File]::WriteAllText("$sdk\include\cascadenative\sdk_version.h", @"
/* CascadeNative (HorsTheCode), MIT license. Made by scripts/build.ps1: which SDK compiled this code. */
#ifndef CASCADENATIVE_SDK_VERSION_H
#define CASCADENATIVE_SDK_VERSION_H
#define CASCADENATIVE_LINE "$($abi.line)"
#define CASCADENATIVE_OCCT "$($pins.OcctVersion)"
#define CASCADENATIVE_ABI_KEY "$($abi.key)"
#endif

"@.Replace("`r`n", "`n"))

$manifest = [ordered]@{
    schema           = 1
    version          = $pins.Version
    rid              = 'win-x64'
    buildId          = $BuildId
    config           = $pins.Config
    recipeSha256     = Get-RecipeSha256 $pins.Config -WithScripts
    source           = [ordered]@{ name = 'occt'; tag = $pins.OcctTag; sha512 = $pins.OcctSha512; patches = @() }
    dependencies     = @(
        [ordered]@{ name = 'freetype'; version = Get-PortVersion $From 'freetype'; linkage = 'shared'; vcpkgAbi = $abiInfo['freetype'] }
        [ordered]@{ name = 'rapidjson'; version = Get-PortVersion $From 'rapidjson'; linkage = 'header-only'; vcpkgAbi = $abiInfo['rapidjson'] }
        [ordered]@{ name = 'draco'; version = Get-PortVersion $From 'draco'; linkage = 'static, inside TKDEGLTF'; vcpkgAbi = $abiInfo['draco'] }
    )
    # Macros that OCCT gives to its users but that no public header reads (measured in the sources of OCCT 8.0.2; check it again for another version):
    # they change no ABI, so they are recorded here and not in the abiKey.
    features         = [ordered]@{ HAVE_FREETYPE = $definitions -cmatch '\bHAVE_FREETYPE\b'; HAVE_DRACO = $definitions -cmatch '\bHAVE_DRACO\b'; HAVE_D3D = $definitions -cmatch '\bHAVE_D3D\b' }
    toolchain        = [ordered]@{
        msvcToolset = $tools.MsvcToolset; clVersion = $tools.ClVersion; windowsSdk = $tools.WindowsSdk
        cmake = $tools.CMake; ninja = $tools.Ninja; vcpkgCommit = $pins.VcpkgCommit; triplet = $pins.Triplet
        occtVcpkgAbi = Get-FileSha256 "$From\share\opencascade\vcpkg_abi_info.txt"
    }
    minimumVcRedist  = $tools.MsvcToolset
    abi              = $abi
    resourceFolder   = $resourceFolder
    resources        = $resources
    resourceChanges  = $resourceChanges
    # What the SDK has beside the installed files of OCCT, and the installed files that are changed.
    sdkAdditions     = @(
        @($pins.ExtraHeaders | ForEach-Object { "include/$(Split-Path $_ -Leaf): from the source of OCCT, $_; public headers include it" })
        'third-party/include/rapidjson: the headers of RapidJSON; public headers of TKDEGLTF include them'
        'include/cascadenative, share/opencascade/CascadeNativeSdk.cmake: of CascadeNative'
        'share/opencascade/OpenCASCADEConfig.cmake: includes CascadeNativeSdk.cmake at its end; the port replaced paths of the build computer'
        'share/opencascade/OpenCASCADE*Targets.cmake: the upper version of cmake_policy is always 4.2, not the one of the CMake of the build'
    )
    files            = @(foreach ($dll in $dlls) {
        [ordered]@{
            name = $dll.Name; origin = $(if ($dll.Name -like 'TK*') { 'occt' } else { 'freetype' }); bytes = $dll.Length
            sha256 = Get-FileSha256 $dll.FullName; exports = (Get-DllInfo $dll.FullName).Exports.Count
        }
    })
}
$json = $manifest | ConvertTo-Json -Depth 5
foreach ($folder in $sdk, $runtime) { [IO.File]::WriteAllText("$folder\cascadenative.manifest.json", "$json`n") }

"$($dlls.Count) DLLs, $($headers.Count) headers, $(@(Get-ChildItem "$sdk\lib").Count) import libraries, $($resources.Count) resource files"
"ABI key $($abi.key)"
