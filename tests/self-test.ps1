<#
.SYNOPSIS
    Tests the project itself, without vcpkg and without OCCT: the files, and that every check can fail.

.DESCRIPTION
    1. Files: JSON, PowerShell and CMake syntax; what the port asks for; the triplet; the public files;
       the configurations; no path of a computer; line endings.
    2. Checks: a fake OCCT (tests/fixture) with the real names of the configuration. Each script must accept
       it, then refuse it with one defect. A check that cannot fail proves nothing.

    The result says that the scripts work. It says nothing about OCCT. Exit code 0: every test passed.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\self-test.ps1
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\self-test.ps1 -Config occt-8.0.2 -Toolset 14.44.35207

    On a computer without the pinned toolset. Only the scripts are tested, so another one is good enough here.
#>
param([string]$Config, [string]$Toolset, [string]$Work)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
. "$root\scripts\common.ps1"
& "$root\scripts\enter-msvc.ps1" -Config $Config -Toolset $Toolset
$pins = Get-Pins $Config
$configFolder = $pins.ConfigFolder
$count = $pins.Libraries.Count
if (-not $Work) { $Work = "$root\out\self-test" }
if (Test-Path -LiteralPath $Work) { Remove-Item -LiteralPath $Work -Recurse -Force }
New-Item -ItemType Directory $Work | Out-Null

$passed = 0; $failed = 0
function Test([string]$Name, [scriptblock]$Body) {
    try { & $Body | Out-Null; $script:passed++; "passed  $Name" }
    catch { $script:failed++; "FAILED  $Name : $_" }
}
function Assert($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }

# Runs a script and expects its exit code and, in its output, every text.
function Expect([int]$ExitCode, [string[]]$Texts, [string]$Script, [hashtable]$Parameters) {
    $global:LASTEXITCODE = 0
    $output = (& "$root\$Script" @Parameters 2>&1) -join "`n"
    if ($LASTEXITCODE -ne $ExitCode) { throw "exit code $LASTEXITCODE, expected $ExitCode : $output" }
    foreach ($text in $Texts) { if (-not $output.Contains($text)) { throw "'$text' is not in: $output" } }
}
function ExpectError([string]$Text, [scriptblock]$Body) {
    try { & $Body | Out-Null } catch { if ("$_".Contains($Text)) { return }; throw "another error: $_" }
    throw "no error, expected '$Text'"
}
# Runs a program and returns its output, also what it writes to its error stream.
function Invoke-Tool([string]$Tool, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $output = @(& $Tool @Arguments 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -ne 0) { throw "$Tool failed: $(($output | Select-Object -Last 15) -join "`n")" }
    $output -join "`n"
}

"MSVC $env:VCToolsVersion$(if ($env:VCToolsVersion -ne $pins.MsvcToolset) { ", not the pinned $($pins.MsvcToolset): only the scripts are tested" })"

# === 1. Files ====================================================================================
$text = @(Get-ChildItem "$root\configs", "$root\scripts", "$root\tests", "$root\packaging" -Recurse -File) + (Get-Item "$root\project.json")

Test 'JSON files are valid' {
    $text | Where-Object Extension -eq '.json' | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json }
}
Test 'PowerShell files have no syntax error' {
    foreach ($file in $text | Where-Object Extension -eq '.ps1') {
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$errors)
        Assert (-not $errors) "$($file.Name): $errors"
    }
}
Test 'no path of a computer in a file' {
    $found = @($text | Select-String -Pattern '\b[A-Za-z]:[\\/]' | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
    Assert (-not $found) "$found"
}
Test 'every file is ASCII or UTF-8 without BOM, with LF' {
    foreach ($file in $text) {
        $bytes = [IO.File]::ReadAllBytes($file.FullName)
        Assert ($bytes -notcontains 13) "$($file.Name) has a CR"
        Assert (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB)) "$($file.Name) has a BOM"
    }
}
Test 'the public files have no internal word and no link to a file that is not public' {
    $problems = @(Test-PublicFiles (Get-PublicFiles))
    Assert (-not $problems) "$(($problems | Select-Object -First 5) -join '; ')"
}
Test 'the export refuses an internal word, a link to an internal file and a missing file' {
    $ProjectRoot = "$Work\public-project"
    New-Item -ItemType Directory "$ProjectRoot\docs\internal", "$ProjectRoot\out" | Out-Null
    [IO.File]::WriteAllText("$ProjectRoot\public-files.txt", "public-files.txt`ndocs/*.md`ndocs/a.md = other.md`n")
    [IO.File]::WriteAllText("$ProjectRoot\docs\internal\internal-words.txt", "SecretKit`n")
    [IO.File]::WriteAllText("$ProjectRoot\docs\internal\note.md", 'internal'); [IO.File]::WriteAllText("$ProjectRoot\out\x.md", 'x')
    [IO.File]::WriteAllText("$ProjectRoot\docs\a.md", 'about SecretKit'); [IO.File]::WriteAllText("$ProjectRoot\other.md", 'nothing'); [IO.File]::WriteAllText("$ProjectRoot\docs\b.md", '[a](a.md)')
    Assert ((Export-PublicFiles "$Work\public-1") -eq 3) 'not 3 files'
    Assert ([IO.File]::ReadAllText("$Work\public-1\docs\a.md") -eq 'nothing') 'the replacement was not used'
    Assert (-not (Test-Path "$Work\public-1\docs\internal")) 'an internal file was exported'
    [IO.File]::WriteAllText("$ProjectRoot\docs\b.md", "x`n[n](internal/note.md) for the secretkit")
    ExpectError 'docs/b.md : an internal word, line 2; docs/b.md : a link to internal/note.md' { Export-PublicFiles "$Work\public-2" }
    [IO.File]::AppendAllText("$ProjectRoot\public-files.txt", "missing.txt`n")
    ExpectError "no file for 'missing.txt'" { Get-PublicFiles }
}

# What a port asks for, sorted.
function Get-PortRequest([string]$Name, [string]$Portfile) {
    New-Item -ItemType Directory "$Work\port-$Name" | Out-Null
    Invoke-Tool cmake "-DPORTFILE=$Portfile", "-DOUTPUT=$Work\port-$Name.txt", "-DWORK=$Work\port-$Name", '-P', "$PSScriptRoot\port-options.cmake" | Out-Null
    Get-Content "$Work\port-$Name.txt" | Sort-Object
}
# 'requests' was missing there once: a case that only the release runs finds a defect late.
Test 'the workflow of every change runs every case of the migration test' {
    $cases = [regex]::Matches([regex]::Match([IO.File]::ReadAllText("$root\tests\migration.ps1"), '\[string\[\]\]\$Only = @\(([^)]*)\)').Groups[1].Value, '[a-z]+') | ForEach-Object Value
    $ran = [regex]::Matches([IO.File]::ReadAllText("$root\.github\workflows\check.yml"), 'migration\.ps1 .*-Only ([a-z,]+)') | ForEach-Object { $_.Groups[1].Value -split ',' }
    Assert ($cases.Count -ge 6) "only $($cases.Count) cases found in migration.ps1"
    Assert (-not (Compare-Object @($cases) @($ran))) "migration.ps1 has: $($cases -join ', '); check.yml runs: $($ran -join ', ')"
}
Test 'the port asks for exactly what the configuration records' {
    # build-request.txt is reviewed with every change of the port: options, toolkits, patches.
    $new = @(Get-PortRequest 'recorded' "$configFolder\ports\opencascade\portfile.cmake")
    $recorded = @([IO.File]::ReadAllLines("$configFolder\build-request.txt") | Where-Object { $_ -and -not $_.StartsWith('#') })
    $differences = @(Compare-Object $recorded $new -CaseSensitive | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
    Assert (-not $differences) "$($differences -join '; ')"
    Assert (@($new -like 'toolkit *').Count -eq $count - 3) "not $($count - 3) toolkits"
    Assert (-not ($new -like 'patch *')) 'the port has a patch'
}
# The recipe that this project started from is internal: it is not in the sources archive.
$reference = @(Get-ChildItem -Path "$root\reference\*\ports" -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Parent.FullName })[0]
# It is of one OCCT version: another configuration is compared with its own build-request.txt only.
if ($reference -and (Get-Content "$reference\ports\opencascade\vcpkg.json" -Raw | ConvertFrom-Json).version -ne $pins.OcctVersion) { $reference = $null }
if (-not $reference) { "not run  the two comparisons with the first recipe: there is no folder reference for OCCT $($pins.OcctVersion)" }
else {
Test 'the port differs from the reference port only by D1 and D4' {
    $old = Get-PortRequest 'reference' "$reference\ports\opencascade\portfile.cmake"
    $new = Get-PortRequest 'project' "$configFolder\ports\opencascade\portfile.cmake"
    $differences = @(Compare-Object $old $new -CaseSensitive | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" } | Sort-Object)
    $agreed = @('<= option -DBUILD_SHARED_LIBRARY_NAME_POSTFIX=', "=> option -DBUILD_SHARED_LIBRARY_NAME_POSTFIX=$($pins.Suffix)",
                '<= option -DUSE_OPENGL=OFF', '=> option -DUSE_OPENGL=ON', '<= option -DUSE_D3D=OFF', '=> option -DUSE_D3D=ON',
                '<= option -DUSE_DRACO=OFF', '=> option -DUSE_DRACO=ON',
                '=> toolkit TKOpenGl', '=> toolkit TKMeshVS', '=> toolkit TKD3DHost') | Sort-Object
    Assert (($differences -join '|') -ceq ($agreed -join '|')) "$($differences -join '; ')"
    Assert (@($new -like 'toolkit *').Count -eq $count - 3) "not $($count - 3) toolkits"
    Assert (-not ($new -like 'patch *')) 'the port has a patch'
}
Test 'the dependencies and the baseline are those of the reference' {
    $read = { param($file) Get-Content $file -Raw | ConvertFrom-Json }
    $a = & $read "$reference\vcpkg.json"; $b = & $read "$configFolder\vcpkg.json"
    # Draco is new (D4, revised): it has no version in the reference, and its own pin here.
    foreach ($override in $b.overrides | Where-Object name -ne 'draco') {
        $other = $a.overrides | Where-Object name -eq $override.name
        Assert ("$($override.version)#$($override.'port-version')" -eq "$($other.version)#$($other.'port-version')") $override.name
    }
    Assert (@($b.overrides | Where-Object name -eq 'draco').Count -eq 1) 'Draco has no pinned version'
    $a = & $read "$reference\vcpkg-configuration.json"; $b = & $read "$configFolder\vcpkg-configuration.json"
    Assert ($a.'default-registry'.baseline -eq $b.'default-registry'.baseline) 'baseline'
    $a = & $read "$reference\ports\opencascade\vcpkg.json"; $b = & $read "$configFolder\ports\opencascade\vcpkg.json"
    Assert ((@($a.dependencies) + 'draco' | ConvertTo-Json) -eq (@($b.dependencies | Where-Object { $_ -ne 'draco' }) + 'draco' | ConvertTo-Json)) 'dependencies of the port'
    Assert (@($b.dependencies | Where-Object { $_ -eq 'draco' }).Count -eq 1) 'no draco dependency'
}
}
Test 'the triplet renames FreeType, links Draco statically and trims the build paths' {
    $script = 'include("${TRIPLET}")
message("${VCPKG_TARGET_ARCHITECTURE} ${VCPKG_CRT_LINKAGE} ${VCPKG_LIBRARY_LINKAGE} ${VCPKG_BUILD_TYPE} [${VCPKG_CMAKE_CONFIGURE_OPTIONS}] cl=[$ENV{_CL_}] link=[$ENV{_LINK_}]")
if(VCPKG_HASH_ADDITIONAL_FILES AND NOT EXISTS "${VCPKG_HASH_ADDITIONAL_FILES}")
    message(FATAL_ERROR "missing ${VCPKG_HASH_ADDITIONAL_FILES}")
endif()'
    [IO.File]::WriteAllText("$Work\triplet.cmake", $script)
    $triplet = "$configFolder/triplets/$($pins.Triplet).cmake"
    $trees = [IO.Path]::GetFullPath("$Work\bt\opencascade")
    foreach ($port in 'freetype', 'opencascade', 'draco') {
        $line = Invoke-Tool cmake "-DPORT=$port", "-DTRIPLET=$triplet", "-DCURRENT_BUILDTREES_DIR=$($trees.Replace('\', '/'))", '-P', "$Work\triplet.cmake"
        $linkage = if ($port -eq 'draco') { 'static' } else { 'dynamic' }
        Assert ($line.Contains("x64 dynamic $linkage release [")) $line
        Assert ($line.Contains('CMAKE_PROJECT_freetype_INCLUDE') -eq ($port -eq 'freetype')) "$port : $line"
        Assert ($line.Contains("cl=[/d1trimfile:$trees\ /Brepro]")) "$port : $line"
        Assert ($line.Contains('link=[/PDBALTPATH:%_PDB% /Brepro]')) "$port : $line"
    }
    # Read outside a build (vcpkg computes the ABI of the triplet so): no flag, no error.
    $line = Invoke-Tool cmake '-DPORT=opencascade', "-DTRIPLET=$triplet", '-P', "$Work\triplet.cmake"
    Assert ($line.Contains('cl=[] link=[]')) $line
    # A build folder with a space cannot be given to cl.exe through _CL_: refused, not ignored.
    ExpectError 'has a space' { Invoke-Tool cmake '-DPORT=opencascade', "-DTRIPLET=$triplet", "-DCURRENT_BUILDTREES_DIR=$Work/a b/opencascade", '-P', "$Work\triplet.cmake" }
}
Test 'the fingerprint of the build files sees the files of the configuration and no other' {
    $ProjectRoot = "$Work\recipe"   # the functions read this variable
    New-Item -ItemType Directory "$ProjectRoot\configs\c1\ports", "$ProjectRoot\configs\c2", "$ProjectRoot\out" | Out-Null
    [IO.File]::WriteAllText("$ProjectRoot\project.json", '{ "defaultConfig": "c1" }')
    foreach ($file in 'configs\c1\config.json', 'configs\c1\vcpkg.json', 'configs\c1\ports\a.cmake', 'configs\c2\config.json') { [IO.File]::WriteAllText("$ProjectRoot\$file", 'a') }
    $first = Get-RecipeSha256 'c1'
    Assert ((Get-RecipeSha256) -eq $first) 'the default configuration is not the one of project.json'
    [IO.File]::WriteAllText("$ProjectRoot\out\vcpkg.json", 'b')
    [IO.File]::WriteAllText("$ProjectRoot\configs\c2\config.json", 'b')
    Assert ((Get-RecipeSha256 'c1') -eq $first) 'a file of another folder changed it'
    [IO.File]::WriteAllText("$ProjectRoot\configs\c1\ports\README.md", 'b')
    Assert ((Get-RecipeSha256 'c1') -eq $first) 'a document changed it'
    [IO.File]::WriteAllText("$ProjectRoot\configs\c1\ports\a.cmake", 'b')
    Assert ((Get-RecipeSha256 'c1') -ne $first) 'a changed build file did not change it'
    ExpectError "Unknown configuration 'c3'" { Get-RecipeSha256 'c3' }
    ExpectError "Unknown configuration 'C1'" { Get-RecipeSha256 'C1' }
}
Test 'an unknown configuration is refused by every script' {
    ExpectError "Unknown configuration 'occt-0.0.0'" { Get-Pins 'occt-0.0.0' }
    Expect 1 "Unknown configuration 'occt-0.0.0'" 'scripts\list.ps1' @{ Config = 'occt-0.0.0' }
}
Test 'a configuration whose config.json disagrees with its recipe is refused' {
    $ProjectRoot = "$Work\mismatch"
    New-Item -ItemType Directory "$ProjectRoot\configs" | Out-Null
    Copy-Item -LiteralPath $configFolder "$ProjectRoot\configs\$($pins.Config)" -Recurse
    Copy-Item "$root\project.json" $ProjectRoot
    $file = "$ProjectRoot\configs\$($pins.Config)\config.json"
    $good = [IO.File]::ReadAllText($file)
    $other = $good -replace '"changedOn": "[^"]*"', '"changedOn": "soon"'
    [IO.File]::WriteAllText($file, $other); ExpectError 'needs changedOn' { Get-Pins $pins.Config }
    [IO.File]::WriteAllText($file, $good)
    $nameFile = "$ProjectRoot\configs\$($pins.Config)\freetype-name.cmake"; $text = [IO.File]::ReadAllText($nameFile)
    [IO.File]::WriteAllText($nameFile, $text.Replace("freetype$($pins.Suffix)", 'freetype-cn999')); ExpectError 'freetype-name.cmake does not give' { Get-Pins $pins.Config }
    [IO.File]::WriteAllText($nameFile, $text)
    [IO.File]::WriteAllText($file, $good.Replace('"abiLine": "' + $pins.Suffix.TrimStart('-') + '"', '"abiLine": "cn999"'))
    ExpectError 'the line cn999' { Get-Pins $pins.Config }
    [IO.File]::WriteAllText($file, $good.Replace('"count": ' + $count, '"count": ' + ($count + 1)))
    ExpectError "says $($count + 1)" { Get-Pins $pins.Config }
}
Test "the configuration names $count different libraries" { Assert (@($pins.Libraries | Sort-Object -Unique).Count -eq $count) $pins.Libraries.Count }

# === 2. Checks ===================================================================================
# Two fake builds: like the port of this project, with every library, and like the reference port. The
# scripts treat each library alone, so the reference and the defects have only a few: this keeps the test short.
function New-FakeBuild([string]$Name, [string]$Suffix, [string[]]$Toolkits, [string[]]$Options) {
    $build = "$Work\$Name-build"; $tree = "$Work\$Name"
    [void](Invoke-Tool cmake (@('-S', "$PSScriptRoot\fixture", '-B', $build, '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Release', "-DCMAKE_INSTALL_PREFIX=$tree",
        "-DFIXTURE_SUFFIX=$Suffix", "-DFIXTURE_VERSION=$($pins.OcctVersion)", "-DFIXTURE_TOOLKITS=$($Toolkits -join ';')", '-DBUILD_CPP_STANDARD:STRING=C++20', '-DUSE_MMGR_TYPE:STRING=NATIVE') + $Options))
    [void](Invoke-Tool cmake '--build', $build, '--target', 'install')

    $macros = @('UNICODE', 'HAVE_FREETYPE', 'HAVE_RAPIDJSON') + $(if ($Suffix) { 'HAVE_OPENGL_EXT' })
    $files = @{
        'include\gp_Pnt.hxx'           = "class gp_Pnt { double x, y, z; };`n"
        'include\Standard_Version.hxx' = "// Created on: $(if ($Suffix) { '2026-12-24' } else { '2026-12-17' })`n#define OCC_VERSION_COMPLETE `"$($pins.OcctVersion)`"`n"
        'share\opencascade\OpenCASCADECompileDefinitionsAndFlags-release.cmake' = "# comment`nset (OpenCASCADE_CXX_FLAGS_RELEASE    `"/MD /O2 /Ob2 /DNDEBUG`")`n" +
            (($macros | ForEach-Object { "set_property(DIRECTORY APPEND PROPERTY COMPILE_DEFINITIONS `$<`$<CONFIG:Release>:$_>)`n" }) -join '')
        'share\opencascade\vcpkg_abi_info.txt' = "draco cccc`nfreetype aaaa`nrapidjson bbbb`ntriplet_abi 11-22-compiler`n"
        'share\draco\vcpkg.spdx.json'   = "{ `"packages`": [ { `"SPDXID`": `"SPDXRef-port`", `"versionInfo`": `"$($pins.Draco)`" } ] }"
        'share\freetype\vcpkg.spdx.json'  = "{ `"packages`": [ { `"SPDXID`": `"SPDXRef-port`", `"versionInfo`": `"$($pins.Freetype)`" } ] }"
        'share\rapidjson\vcpkg.spdx.json' = "{ `"packages`": [ { `"SPDXID`": `"SPDXRef-port`", `"versionInfo`": `"$($pins.Rapidjson)`" } ] }"
        'include\rapidjson\document.h' = "// RapidJSON`n"
        'share\opencascade\OpenCASCADEConfig.cmake' = "# the package file of OCCT`n"
        'share\opencascade\OpenCASCADEFoundationClassesTargets.cmake' = "cmake_policy(PUSH)`ncmake_policy(VERSION 2.8.12...4.9)`n# 4.9`n"
        'build.ninja' = "  DEFINES = -DHAVE_FREETYPE$(if ($Suffix) { ' -DHAVE_OPENGL_EXT' }) -DTKernel_EXPORTS`n  FLAGS = /MD /O2 /EHa`n" +
            $(if ($Suffix) { "  DEFINES = -DHAVE_FREETYPE -DHAVE_OPENGL -DHAVE_OPENGL_EXT -DTKOpenGl_EXPORTS`n" })
    }
    # The resource folders of the configuration, one small file each.
    foreach ($name in $pins.Resources) { $files["share\opencascade\$name\FILES"] = "$name`n" }
    $files['share\opencascade\StdResource\Plugin'] = "! plugins`nad696001-5b34-11d1-b5ba-00a0c9064368.Location: TKernel`n03a56835-8269-11d5-aab2-0050044b1af1.Location: TKMath`n"
    foreach ($name in $files.Keys) {
        New-Item -ItemType Directory -Force (Split-Path "$tree\$name") | Out-Null
        [IO.File]::WriteAllText("$tree\$name", $files[$name])
    }
}
$suffix = $pins.Suffix
$few = 'TKernel', 'TKMath', 'TKService', 'TKHelix', 'freetype'
New-FakeBuild 'new' $suffix @($pins.Libraries -ne 'freetype') @("-DCMAKE_PROJECT_freetype_INCLUDE=$configFolder\freetype-name.cmake")
New-FakeBuild 'ref' '' @($few -ne 'freetype') @()
Copy-Item -LiteralPath "$Work\new" "$Work\few" -Recurse
Get-ChildItem "$Work\few\bin", "$Work\few\lib" | Where-Object { $few -notcontains $_.BaseName.Replace($suffix, '') } | Remove-Item

# A copy of the good small tree with one defect.
function New-Defect([string]$Name, [scriptblock]$Change) {
    $copy = "$Work\defect-$Name"
    Copy-Item -LiteralPath "$Work\few" $copy -Recurse
    & $Change $copy | Out-Null
    $copy
}
function Edit-Text([string]$File, [string]$Old, [string]$New) {
    $content = [IO.File]::ReadAllText($File)
    if (-not $content.Contains($Old)) { throw "$File does not contain '$Old'" }
    [IO.File]::WriteAllText($File, $content.Replace($Old, $New))
}
function Get-NameParameters([string]$Tree, [string[]]$Expected = $few) {
    @{ Check = 'Names'; Bin = "$Tree\bin"; Lib = "$Tree\lib"; Suffix = $suffix; Expected = $Expected }
}
function Get-CompareParameters([string]$Tree) {
    @{ Check = 'Compare'; Reference = "$Work\ref"; Candidate = $Tree; Suffix = $suffix; ReferenceNinja = "$Work\ref\build.ninja"; CandidateNinja = "$Tree\build.ninja"
       AddedHeaders = @('OpenGl_*'); AddedMacros = @('HAVE_OPENGL_EXT') }
}

Test "Names accepts $count libraries renamed by the real mechanisms" {
    Expect 0 "$count DLLs, $count import libraries, 0 static libraries, 0 problems" 'scripts\verify.ps1' (Get-NameParameters "$Work\new" $pins.Libraries)
}
Test 'Names accepts a declared static library and refuses an import library declared static' {
    $tree = New-Defect 'static' { param($t) Copy-Item "$t\lib\TKMath.lib" "$t\lib\notstatic.lib" }
    Expect 1 "not a static library: notstatic.lib -> 'TKMath$suffix.dll'" 'scripts\verify.ps1' ((Get-NameParameters $tree) + @{ Static = @('notstatic') })
    Expect 1 'missing static library: draco.lib' 'scripts\verify.ps1' ((Get-NameParameters $tree) + @{ Static = @('draco') })
}
Test 'Names refuses the original names' {
    Expect 1 'N1 file name: TKernel.dll', "missing: freetype$suffix.dll" 'scripts\verify.ps1' (Get-NameParameters "$Work\ref")
}
Test 'Names refuses files that were renamed by hand' {
    $tree = "$Work\defect-by-hand"
    Copy-Item -LiteralPath "$Work\ref" $tree -Recurse
    Get-ChildItem "$tree\bin" -Filter *.dll | Rename-Item -NewName { "$($_.BaseName)$suffix.dll" }
    Expect 1 "N2 export name: TKernel$suffix.dll says 'TKernel.dll'", "N3 import library: TKernel.lib -> 'TKernel.dll'",
        "N4 original name: TKService$suffix.dll -> freetype.dll" 'scripts\verify.ps1' (Get-NameParameters $tree)
}
Test 'Names refuses a missing and an extra library' {
    $tree = New-Defect 'missing' { param($t) Rename-Item "$t\bin\TKHelix$suffix.dll" "TKIVtk$suffix.dll" }
    Expect 1 "missing: TKHelix$suffix.dll", "not expected: TKIVtk$suffix.dll" 'scripts\verify.ps1' (Get-NameParameters $tree)
}
$broken = New-Defect 'broken' { param($t) Copy-Item "$t\broken\TKernel$suffix.dll" "$t\bin" -Force }
Test 'Names refuses the debug runtime and an unplanned import' {
    Expect 1 "N4 unplanned import: TKernel$suffix.dll -> VERSION.dll", "N4 unplanned import: TKernel$suffix.dll -> VCRUNTIME140D.dll" 'scripts\verify.ps1' (Get-NameParameters $broken)
}

Test 'Compare accepts the planned differences' { Expect 0 'A5 exports', '5 DLLs' 'scripts\verify.ps1' (Get-CompareParameters "$Work\new") }
Test 'Compare finds the libraries of a reference that has the suffix already' {
    $parameters = Get-CompareParameters "$Work\new"
    $parameters.Reference = "$Work\new"; $parameters.ReferenceNinja = "$Work\new\build.ninja"; $parameters.AddedHeaders = @(); $parameters.AddedMacros = @()
    Expect 0 'A5 exports', "$count DLLs", '0 differences' 'scripts\verify.ps1' $parameters
}
$defects = [ordered]@{
    'A1 a changed header'       = 'changed: gp_Pnt.hxx', { param($t) Edit-Text "$t\include\gp_Pnt.hxx" 'x, y, z' 'x, y, z, w' }
    'A1 a missing header'       = 'missing: gp_Pnt.hxx', { param($t) Remove-Item "$t\include\gp_Pnt.hxx" }
    'A1 an unplanned header'    = 'not expected: IVtk_Types.hxx', { param($t) [IO.File]::WriteAllText("$t\include\IVtk_Types.hxx", '//') }
    'A1 a changed version'      = 'changed: Standard_Version.hxx', { param($t) Edit-Text "$t\include\Standard_Version.hxx" $pins.OcctVersion '0.0.0' }
    'A2 another compiler'       = "candidate 'other'", { param($t) Edit-Text "$t\share\opencascade\vcpkg_abi_info.txt" 'compiler' 'other' }
    'A3 No_Exception'           = 'forbidden:', { param($t) Edit-Text "$t\share\opencascade\OpenCASCADECompileDefinitionsAndFlags-release.cmake" ':UNICODE>' ':No_Exception>' }
    'A3 a real option /GL'      = 'forbidden: FLAGS = /MD /O2 /EHa /GL', { param($t) Edit-Text "$t\build.ninja" '/EHa' '/EHa /GL' }
    'A4 another FreeType'       = 'candidate 2.13.3', { param($t) Edit-Text "$t\share\freetype\vcpkg.spdx.json" $pins.Freetype '2.13.3' }
    'A4 and A5 another library' = 'TKernel lost: TKernel_Function', { param($t) Copy-Item "$t\broken\TKernel$suffix.dll" "$t\bin" -Force }
    'A5 a missing library'      = "missing: TKHelix$suffix.dll", { param($t) Remove-Item "$t\bin\TKHelix$suffix.dll" }
}
foreach ($defect in $defects.Keys) {
    Test "Compare refuses $defect" {
        $tree = New-Defect ($defect -replace '\W', '-') $defects[$defect][1]
        Expect 1 $defects[$defect][0] 'scripts\verify.ps1' (Get-CompareParameters $tree)
    }
}

Test 'Compare accepts a declared new import and still refuses an undeclared one' {
    $tree = New-Defect 'planned-import' { param($t) Copy-Item "$t\broken\TKernel$suffix.dll" "$t\bin" -Force }
    $parameters = Get-CompareParameters $tree
    Expect 1 "TKernel$suffix new: version.dll" 'scripts\verify.ps1' $parameters
    $parameters.AddedImports = @('TKernel:VERSION.dll', 'TKernel:vcruntime140d.dll')
    $global:LASTEXITCODE = 0
    $output = (& "$root\scripts\verify.ps1" @parameters 2>&1) -join "`n"
    if ($output.Contains('new: version.dll') -or $output.Contains('new: vcruntime140d.dll') -or -not $output.Contains("TKernel$suffix new: ucrtbased.dll")) { throw "planned imports not accepted, or the others not refused: $output" }
}

Test 'the load check accepts a complete folder' {
    Expect 0 "VERSION $($pins.OcctVersion)", '5 DLLs, each in its own process, 0 problems' 'tests\load-check.ps1' @{ Bin = "$Work\few\bin"; Suffix = $suffix; Version = $pins.OcctVersion }
}
Test 'the load check refuses another OCCT version' {
    Expect 1 "OCCT version '$($pins.OcctVersion)', expected 0.0.0" 'tests\load-check.ps1' @{ Bin = "$Work\few\bin"; Suffix = $suffix; Version = '0.0.0' }
}
Test 'the load check refuses a folder without a dependency' {
    $tree = New-Defect 'load' { param($t) Remove-Item "$t\bin\freetype$suffix.dll" }
    Expect 1 "FAILED TKService$suffix.dll : error 126" 'tests\load-check.ps1' @{ Bin = "$tree\bin"; Suffix = $suffix }
}

$stage = @{ StageOnly = $true; Config = $pins.Config; From = "$Work\new"; CMakeCache = "$Work\new-build\CMakeCache.txt"; BuildId = 'test-1'; SourceFiles = "$Work\source-files" }
New-Item -ItemType Directory "$Work\source-files" | Out-Null
foreach ($path in $pins.ExtraHeaders) { [IO.File]::WriteAllText("$Work\source-files\$(Split-Path $path -Leaf)", "// $path`n") }
$headerCount = 2 + $pins.ExtraHeaders.Count
Test 'the SDK and the Runtime get the same DLLs, the same resources and a correct manifest' {
    Expect 0 "$count DLLs, $headerCount headers, $($count - 1) import libraries, $($pins.Resources.Count + 1) resource files" 'scripts\build.ps1' ($stage + @{ To = "$Work\stage" })
    $manifest = Get-Content "$Work\stage\sdk\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    Assert ($manifest.files.Count -eq $count) 'files'
    Assert ($manifest.config -eq $pins.Config) 'config'
    Assert ($manifest.resourceFolder -eq "resources-$($suffix.TrimStart('-'))") 'resourceFolder'
    foreach ($file in $manifest.resources) {
        foreach ($folder in 'sdk', 'runtime') { Assert ((Get-FileSha256 "$Work\stage\$folder\$($file.path)") -eq $file.sha256) "$folder\$($file.path)" }
    }
    Assert (@($manifest.dependencies | Where-Object name -eq 'draco').version -eq $pins.Draco) 'draco'
    $plugin = [IO.File]::ReadAllText("$Work\stage\runtime\$($manifest.resourceFolder)\StdResource\Plugin")
    Assert ($plugin.Contains("Location: TKernel$suffix`n") -and $plugin.Contains("Location: TKMath$suffix`n") -and $plugin.StartsWith('! plugins') -and $plugin.EndsWith("! Changed by CascadeNative (HorsTheCode), $($pins.ChangedOn): each library name has the suffix $suffix.`n")) "Plugin: $plugin"
    Assert ($manifest.resourceChanges.Count -eq 1) 'resourceChanges'
    foreach ($file in $manifest.files) {
        foreach ($folder in 'sdk\bin', 'runtime') { Assert ((Get-FileSha256 "$Work\stage\$folder\$($file.name)") -eq $file.sha256) "$folder\$($file.name)" }
    }
    Assert ($manifest.toolchain.msvcToolset -eq $env:VCToolsVersion) "toolset $($manifest.toolchain.msvcToolset)"
    Assert ($manifest.toolchain.windowsSdk -eq $pins.WindowsSdk) "Windows SDK $($manifest.toolchain.windowsSdk)"
    Assert ($manifest.abi.line -eq $suffix.TrimStart('-') -and $manifest.abi.crt -eq 'MD' -and $manifest.abi.cppStandard -eq 20) 'abi'
    Assert ($manifest.abi.macros.HAVE_RAPIDJSON -and -not $manifest.abi.macros.No_Exception) 'macros'
    Assert ($manifest.version -eq $pins.Version -and $manifest.source.sha512 -eq $pins.OcctSha512) 'source'
}
Test 'the SDK has the files that OCCT does not install, and the build refuses to go on without them' {
    foreach ($path in $pins.ExtraHeaders) { Assert (Test-Path "$Work\stage\sdk\include\$(Split-Path $path -Leaf)") $path }
    foreach ($file in 'third-party\include\rapidjson\document.h', 'include\cascadenative\abi_check.h', 'include\cascadenative\runtime_check.h', 'include\cascadenative\sdk_version.h', 'share\opencascade\CascadeNativeSdk.cmake') { Assert (Test-Path "$Work\stage\sdk\$file") $file }
    Assert ([IO.File]::ReadAllText("$Work\stage\sdk\share\opencascade\OpenCASCADEConfig.cmake").Contains('CascadeNativeSdk.cmake')) 'the package file does not include CascadeNativeSdk.cmake'
    $targets = [IO.File]::ReadAllText("$Work\stage\sdk\share\opencascade\OpenCASCADEFoundationClassesTargets.cmake")
    Assert ($targets -ceq "cmake_policy(PUSH)`ncmake_policy(VERSION 2.8.12...4.2)`n# 4.9`n") "the version of the CMake of the build is in the targets: $targets"
    $cmake = [IO.File]::ReadAllText("$Work\stage\sdk\share\opencascade\CascadeNativeSdk.cmake")
    foreach ($macro in 'UNICODE', 'HAVE_FREETYPE', 'HAVE_RAPIDJSON') { Assert ($cmake -match "IN ITEMS [^)]*\b$macro\b") "no macro $macro" }
    $parameters = $stage.Clone(); $parameters.Remove('SourceFiles'); $parameters.To = "$Work\stage-source"
    if ($pins.ExtraHeaders) { ExpectError '-SourceFiles' { & "$root\scripts\build.ps1" @parameters } }
}
Test 'the ABI key ignores the build date and sees a changed header' {
    $key = { param($tree, $name) & "$root\scripts\build.ps1" @stage -To "$Work\$name" | Out-Null; (Get-Content "$Work\$name\sdk\cascadenative.manifest.json" -Raw | ConvertFrom-Json).abi.key }
    $stage.From = "$Work\few"
    $first = & $key $stage.From 'stage-1'
    $stage.From = New-Defect 'date' { param($t) Edit-Text "$t\include\Standard_Version.hxx" '2026-12-24' '2027-01-01' }
    Assert ((& $key $stage.From 'stage-2') -eq $first) 'the date changed the key'
    $stage.From = New-Defect 'header' { param($t) Edit-Text "$t\include\gp_Pnt.hxx" 'x, y, z' 'x, y, z, w' }
    Assert ((& $key $stage.From 'stage-3') -ne $first) 'a header did not change the key'
}
Test 'a plugin of a library that the build does not have is refused' {
    $tree = New-Defect 'plugin' { param($t) Add-Content "$t\share\opencascade\StdResource\Plugin" 'ffffffff-0000-0000-0000-000000000000.Location: TKIVtk' }
    $parameters = $stage.Clone(); $parameters.From = $tree; $parameters.To = "$Work\stage-plugin"
    ExpectError 'names a library that this build does not have: TKIVtk' { & "$root\scripts\build.ps1" @parameters }
}
Test 'an existing folder is never overwritten' { ExpectError 'exists already' { & "$root\scripts\build.ps1" @stage -To "$Work\stage" } }

# === The files of a Runtime =======================================================================

# The runtime folder of the fake stage with its list, as an application gets it.
$runtimeManifest = Get-Content "$Work\stage\runtime\cascadenative.manifest.json" -Raw | ConvertFrom-Json
$listName = "cascadenative$suffix.files.txt"
function New-RuntimeCopy([string]$Name) {
    $copy = "$Work\runtime-$Name"
    Copy-Item -LiteralPath "$Work\stage\runtime" $copy -Recurse
    [IO.File]::WriteAllText("$copy\$listName", (New-RuntimeFileList $runtimeManifest 'CascadeNative.Runtime.win-x64' "$($pins.Version)-test"))
    $copy
}
# Each fault: what the check of the folder and the strict check in the process must say. The size and the time never change.
$other = "TKMath$suffix.dll"; $someResource = "$($runtimeManifest.resourceFolder)/StdResource/Plugin"
$runtimeFaults = [ordered]@{
    'an old DLL of the same size and time' = "another content: $other", { param($d) $f = Get-Item "$d\$other"; $time = $f.LastWriteTimeUtc; $b = [IO.File]::ReadAllBytes($f.FullName); $b[$b.Length - 1] = $b[$b.Length - 1] -bxor 1; [IO.File]::WriteAllBytes($f.FullName, $b); (Get-Item $f.FullName).LastWriteTimeUtc = $time }
    'a missing DLL'                        = "missing: $other", { param($d) Remove-Item "$d\$other" }
    'a changed resource'                   = "another content: $someResource", { param($d) $f = "$d\$someResource"; $b = [IO.File]::ReadAllBytes($f); $b[0] = $b[0] -bxor 1; [IO.File]::WriteAllBytes($f, $b) }
    'a stale DLL'                          = "extra: TKOld$suffix.dll", { param($d) Copy-Item "$d\$other" "$d\TKOld$suffix.dll" }
}
Test 'the check of a Runtime folder accepts a good one and finds every fault' {
    $good = New-RuntimeCopy 'good'
    Assert (-not @(Test-RuntimeFolder $good)) "a good folder is refused: $(@(Test-RuntimeFolder $good) -join '; ')"
    foreach ($fault in $runtimeFaults.Keys) {
        $folder = New-RuntimeCopy ($fault -replace '\W', '-')
        & $runtimeFaults[$fault][1] $folder
        $found = @(Test-RuntimeFolder $folder) -join '|'
        Assert ($found -ceq $runtimeFaults[$fault][0]) "$fault : '$found'"
    }
    ExpectError 'a file name that the list' { New-RuntimeFileList ([pscustomobject]@{ abi = $runtimeManifest.abi; files = @([pscustomobject]@{ name = 'TKernel.dll'; sha256 = '0' * 64; bytes = 1 }); resources = @() }) 'x' '1' }
    ExpectError 'not a line' { Read-RuntimeFileList "package=a`ndll|x.dll|zz|1" }
}
Test 'the runtime check of the SDK accepts good files and names each fault' {
    [void](Invoke-Tool cmake @('-S', "$PSScriptRoot\runtime-check", '-B', "$Work\runtime-check", '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Release', "-DINCLUDE=$Work\stage\sdk\include"))
    [void](Invoke-Tool cmake '--build', "$Work\runtime-check")
    $run = { param($level, $folder) $ErrorActionPreference = 'Continue'; $text = (& "$Work\runtime-check\runtime-check.exe" $level "$folder\TKernel$suffix.dll" 2>&1) -join ' '; "$LASTEXITCODE $text" }
    foreach ($level in 'loaded', 'strict') { $text = & $run $level "$Work\runtime-good"; Assert ($text.StartsWith('0 ')) "$level : $text" }
    foreach ($fault in $runtimeFaults.Keys | Where-Object { $_ -ne 'a stale DLL' }) {
        $text = & $run 'strict' "$Work\runtime-$($fault -replace '\W', '-')"
        $name = $runtimeFaults[$fault][0] -replace '^[^:]*: ', ''
        Assert ($text.StartsWith('1 ') -and $text.Replace('\', '/').Contains($name)) "$fault : $text"
    }
}
Test 'the scan for notices of others finds one that the list does not know' {
    $tar = "$env:SystemRoot\System32\tar.exe"
    New-Item -ItemType Directory "$Work\archives" | Out-Null
    $known = Get-Content "$root\packaging\licenses\components.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    $names = @{ occt = 'X-OCCT-1.tar.gz'; freetype = 'freetype-1.tar.gz'; draco = 'google-draco-1.tar.gz'; rapidjson = 'Tencent-rapidjson-1.tar.gz' }
    $make = { param($part, $more)
        $top = "$Work\archive-$part"
        $files = @{ "$(if ($part -eq 'rapidjson') { 'include' } else { 'src' })/own.h" = '// nothing' }
        foreach ($entry in @($known.components) + @($known.review) | Where-Object inside -eq $part) { foreach ($pattern in $entry.files) { $files[$pattern.Replace('*', 'x')] = '// Copyright (c) 1999 Somebody' }; if ($entry.holder) { $files['src/holder.h'] = '// Copyright (C) 1999 RINA S.p.A' } }
        foreach ($key in $more.Keys) { $files[$key] = $more[$key] }
        foreach ($key in $files.Keys) { New-Item -ItemType Directory -Force (Split-Path "$top\$key") | Out-Null; [IO.File]::WriteAllText("$top\$key", $files[$key]) }
        & $tar -czf "$Work\archives\$($names[$part])" -C $Work "archive-$part"; Assert ($LASTEXITCODE -eq 0) 'tar'
    }
    foreach ($part in 'occt', 'freetype', 'draco', 'rapidjson') { & $make $part @{} }
    Expect 0 '0 problems' 'tests\origin-check.ps1' @{ Archives = "$Work\archives"; Work = "$Work\origins-1" }
    & $make 'occt' @{ 'src/new.cxx' = "int a;`n// Copyright (c) 2001 Another Holder`n" }
    Expect 1 '1 problems', 'occt src/new.cxx : // Copyright (c) 2001 Another Holder' 'tests\origin-check.ps1' @{ Archives = "$Work\archives"; Work = "$Work\origins-2" }
}
Test 'the notices, the license texts and the review list agree with components.json' {
    $known = Get-Content "$root\packaging\licenses\components.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    $notices = [IO.File]::ReadAllText("$root\THIRD-PARTY-NOTICES.md"); $review = [IO.File]::ReadAllText("$root\docs\LEGAL-REVIEW.md")
    foreach ($entry in $known.components) {
        Assert ($notices.Contains("| $($entry.name) |")) "THIRD-PARTY-NOTICES.md does not name $($entry.name)"
        if ($entry.text -ne 'rapidjson.txt') { Assert ([IO.File]::ReadAllText("$root\packaging\licenses\$($entry.text)").Contains($entry.proof)) "$($entry.text) has no '$($entry.proof)'" }
    }
    foreach ($entry in $known.review) { Assert ($review.Contains("| $($entry.name) |")) "docs/LEGAL-REVIEW.md does not name $($entry.name)" }
}

# === Publication gate and privacy =================================================================

# A small zip with one text entry: enough for the checks of names, lists and words.
function New-FakePackage([string]$Path, [string]$Text = 'CascadeNative') {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try { $writer = New-Object IO.StreamWriter($zip.CreateEntry('README.md').Open()); $writer.Write($Text); $writer.Dispose() } finally { $zip.Dispose() }
}
Test 'the private words come from this computer and leave out the public identity' {
    $words = @(Get-PrivateWords)
    Assert ($words -contains $env:USERNAME -or $env:USERNAME.Length -lt 4) 'the user name is not a private word'
    Assert ($words -notcontains (Get-Project).authors) 'the public identity is a private word'
    $bytes = [Text.Encoding]::Unicode.GetBytes("x\$env:USERNAME\y")
    Assert ((Find-PrivateWords $bytes $words) -gt 0) 'a UTF-16 user name was not found'
    Assert ((Find-PrivateWords ([Text.Encoding]::ASCII.GetBytes('HorsTheCode CascadeNative')) $words) -eq 0) 'a public text has a private word'
}
Test 'the public repository gets one commit with the public files, and never the history of this one' {
    $folder = "$Work\public"; $dev = "$folder\dev"
    [void](Export-PublicFiles $dev)
    $git = { param([string]$At, [string[]]$Arguments) $ErrorActionPreference = 'Continue'; $text = @(& git -C $At -c core.autocrlf=false -c core.safecrlf=false -c user.name=Test -c user.email=test@example.org -c commit.gpgsign=false @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n"; if ($LASTEXITCODE -ne 0) { throw "git $Arguments : $text" }; $text }
    & $git $dev @('init', '-q'); & $git $dev @('add', '-A'); & $git $dev @('commit', '-q', '-m', 'dev')
    $url = (Get-Project).repositoryUrl
    foreach ($name in 'good', 'wrong', 'changed') { New-Item -ItemType Directory "$folder\$name" | Out-Null; & $git "$folder\$name" @('init', '-q'); & $git "$folder\$name" @('remote', 'add', 'origin', "$url.git") }
    & $git "$folder\wrong" @('remote', 'set-url', 'origin', 'https://example.org/other.git')
    [IO.File]::WriteAllText("$folder\changed\x.txt", 'x')
    & $git $folder @('clone', '-q', $dev, "$folder\history"); & $git "$folder\history" @('remote', 'set-url', 'origin', "$url.git")
    $run = { param([string]$Name) $ErrorActionPreference = 'Continue'; $text = @(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File "$dev\scripts\update-public.ps1" -Repository "$folder\$Name" -Message Test 2>&1 | ForEach-Object { "$_" }) -join ' '; [pscustomobject]@{ Code = $LASTEXITCODE; Text = $text -replace '\s+', ' ' } }
    foreach ($case in @('wrong', 'the origin of the clone is'), @('changed', 'uncommitted changes in'), @('history', 'the clone has the history of this repository')) {
        $result = & $run $case[0]; Assert ($result.Code -eq 1 -and $result.Text.Contains($case[1])) "$($case[0]): $($result.Text)"
    }
    $result = & $run 'good'; Assert ($result.Code -eq 0) $result.Text
    Assert ((& $git "$folder\good" @('rev-list', '--count', '--all')) -eq '1') 'more than one commit'
    Assert ((& $git "$folder\good" @('log', '-1', '--format=%B')).Contains("Source-Commit: $(& $git $dev @('rev-parse', 'HEAD'))")) 'the commit does not name its source'
    Assert ((& $git "$folder\good" @('rev-parse', 'HEAD^{tree}')) -eq (& $git $dev @('rev-parse', 'HEAD^{tree}'))) 'other files'
    $result = & $run 'good'; Assert ($result.Code -eq 0 -and $result.Text.Contains('has these files already')) $result.Text
}
Test 'every check of an acceptance needs its evidence by name, and only a first release may skip a comparison' {
    Assert (-not (Compare-Object @($RequiredChecks.Keys | Where-Object { $_ -notlike 'E8.*' }) @($RequiredEvidence.Keys))) 'a check without a list of its evidence'
    $make = {
        $evidence = [ordered]@{}; foreach ($name in @($RequiredEvidence.Values | ForEach-Object { $_ }) + @('E0', 'E1', 'E2', 'E3', 'E4', 'E5', 'E6', 'E7' | ForEach-Object { "$_-result.txt"; "$_-checks.json" })) { $evidence[$name.Replace('*', 'x')] = 'a' }
        $steps = [ordered]@{}; foreach ($step in 'E0', 'E1', 'E2', 'E3', 'E4', 'E5', 'E6', 'E7') { $steps[$step] = @{ result = 'PASSED'; inputs = 'i' } }
        $checks = [ordered]@{}; foreach ($id in $RequiredChecks.Keys) { $checks[$id] = @{ result = 'PASSED' } }
        @{ abiLine = 'cn1'; inputs = @{ sha256 = 'i' }; steps = $steps; checks = $checks; evidence = $evidence } | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    }
    Assert (-not @(Test-AcceptanceChecks (& $make) @())) 'a complete acceptance is refused'
    $count = 0
    foreach ($id in $RequiredEvidence.Keys) { foreach ($name in $RequiredEvidence[$id]) {
        $value = & $make; $value.evidence.PSObject.Properties.Remove($name.Replace('*', 'x')); $count++
        $found = @(Test-AcceptanceChecks $value @())
        Assert ($found -contains "acceptance.json does not list the evidence $name of $id") "$name : $found"
    } }
    Assert ($count -gt 40) "only $count names"
    $line = [pscustomobject]@{ version = '1'; abiLine = 'cn1' }; $another = [pscustomobject]@{ version = '2'; abiLine = 'cn2' }
    foreach ($id in $RequiredChecks.Keys) {
        foreach ($result in 'NOT RUN', 'NOT APPLICABLE') {
            $value = & $make; $value.checks.$id.result = $result
            $allowed = $result -eq 'NOT APPLICABLE' -and $id -in 'E6.abi-line', 'E7.old-consumers', 'E7.migration'
            Assert ([bool]@(Test-AcceptanceChecks $value @()) -ne $allowed) "$id $result, nothing published"
            Assert (@(Test-AcceptanceChecks $value @($line, $another))) "$id $result, a version of the line published"
            Assert ([bool]@(Test-AcceptanceChecks $value @($another)) -ne ($allowed -and $id -ne 'E7.migration')) "$id $result, a version of another line published"
        }
    }
}
Test 'the publication gate refuses test packages, M1 packages and an unapproved release' {
    $folder = "$Work\gate"
    New-Item -ItemType Directory $folder | Out-Null
    New-FakePackage "$folder\CnTest.KitA.1.0.0-test.nupkg"
    New-FakePackage "$folder\CascadeNative.Runtime.win-x64.8.0.2.1-m1.nupkg"
    Expect 1 'PUBLISH CHECK REFUSED', 'a package of the tests: CnTest.KitA.1.0.0-test.nupkg', 'not a release version: CascadeNative.Runtime.win-x64.8.0.2.1-m1.nupkg', 'no release.json' 'scripts\publish-check.ps1' @{ Folder = $folder }
    $release = "$Work\gate-release"
    New-Item -ItemType Directory $release | Out-Null
    New-FakePackage "$release\CascadeNative.Runtime.win-x64.9.9.9.1-preview.1.nupkg"
    $record = [ordered]@{ version = '9.9.9.1-preview.1'; config = $pins.Config; buildFiles = (Get-RecipeSha256 $pins.Config); evidence = @{ E0 = 'PASSED' }
        files = @([ordered]@{ name = 'CascadeNative.Runtime.win-x64.9.9.9.1-preview.1.nupkg'; sha256 = (Get-FileSha256 "$release\CascadeNative.Runtime.win-x64.9.9.9.1-preview.1.nupkg") }) }
    [IO.File]::WriteAllText("$release\release.json", ($record | ConvertTo-Json -Depth 4))
    New-FakePackage "$release\extra.zip"
    Expect 1 'not in release.json: extra.zip', 'no archive of the corresponding source code', 'no acceptance.json', '[legal] the review is', '[cross-machine] no report', 'not approved: releases/9.9.9.1-preview.1/release.json does not exist' 'scripts\publish-check.ps1' @{ Folder = $release }
}
Test 'the publication gate finds a private word inside a package' {
    $folder = "$Work\gate-private"
    New-Item -ItemType Directory $folder | Out-Null
    New-FakePackage "$folder\CascadeNative.SDK.win-x64.9.9.9.1-preview.1.nupkg" "built in $env:USERPROFILE"
    Expect 1 'a private word of this computer in: CascadeNative.SDK.win-x64.9.9.9.1-preview.1.nupkg!README.md' 'scripts\publish-check.ps1' @{ Folder = $folder }
}
Test 'the documents of a package must describe its files' {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $statement = 'It is not an official product of Open CASCADE.'
    $files = [ordered]@{ 'README.md' = $statement; 'SUPPORTED-FEATURES.md' = $statement; 'runtimes/win-x64/native/a.dll' = 'a' }
    $table = @{}
    foreach ($name in $files.Keys) { $table[$name] = Get-TextSha256 $files[$name] }
    $files['PACKAGE-CONTENTS.md'] = "$statement`nThe table of the 3 files of this package, other than this one, has the SHA-256 ``$(Get-TableSha256 $table)``."
    $files['x.nuspec'] = 'added by NuGet'
    $make = { param($path, $content)
        $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
        try { foreach ($name in $content.Keys) { $writer = New-Object IO.StreamWriter($zip.CreateEntry($name).Open(), (New-Object Text.UTF8Encoding($false))); $writer.Write($content[$name]); $writer.Dispose() } } finally { $zip.Dispose() }
    }
    & $make "$Work\documents-good.nupkg" $files
    $problems = @(Test-PackageDocuments "$Work\documents-good.nupkg")
    Assert ($problems.Count -eq 0) "a correct package refused: $($problems -join '; ')"
    $files['runtimes/win-x64/native/a.dll'] = 'b'
    & $make "$Work\documents-changed.nupkg" $files
    Assert ((Test-PackageDocuments "$Work\documents-changed.nupkg") -match 'does not describe the files') 'a changed file was not found'
    $files['README.md'] = "$statement `$occt`$"
    $files.Remove('SUPPORTED-FEATURES.md')
    & $make "$Work\documents-template.nupkg" $files
    $problems = @(Test-PackageDocuments "$Work\documents-template.nupkg")
    Assert (($problems -match 'missing: SUPPORTED-FEATURES.md') -and ($problems -match 'value of a template')) "not refused: $($problems -join '; ')"
}

''
"$($passed + $failed) tests, $failed failed"
exit [int]($failed -gt 0)
