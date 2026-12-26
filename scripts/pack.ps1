<#
.SYNOPSIS
    Makes the local NuGet packages CascadeNative.Runtime.win-x64 and CascadeNative.SDK.win-x64 from a stage
    folder of scripts/build.ps1, and with -Sources the archive of the corresponding source code. Publishes
    nothing.

.DESCRIPTION
    Before packing, it refuses:
    - a DLL or a resource file that is not the one of the manifest (count, name, SHA-256);
    - a missing license: OCCT, FreeType, Draco and RapidJSON from the copyright files that vcpkg installed,
      the code inside them from packaging/licenses, and LICENSE (MIT) of the project;
    - a path of a computer in a text file that this script writes.
    NuGet's own pack makes the packages: dotnet pack on packaging/*.nuspec, in a work folder. Then every
    entry gets the same time stamp, so the same inputs give the same bytes. The metadata come from
    project.json; an empty value there (a URL) is left out, never invented.

.PARAMETER Installed
    The installed tree of vcpkg that the stage came from: its share\<port>\copyright files.

.PARAMETER Sources
    Also make cascadenative-<version>-sources.zip: the unchanged source archives that vcpkg downloaded
    (checked against the SHA-512 of their ports), the vcpkg ports, and the configuration of the project.
    Give the vcpkg folder.

.EXAMPLE
    .\scripts\pack.ps1 -Stage <stage> -Installed <installed tree> -Version 8.0.2.1-preview.1 -Out <feed> -Work <new folder> -Sources <vcpkg>
#>
param(
    [Parameter(Mandatory = $true)][string]$Stage,
    [Parameter(Mandatory = $true)][string]$Installed,
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$Out,
    [Parameter(Mandatory = $true)][string]$Work,
    [ValidateSet('Both', 'Runtime')][string]$Only = 'Both',
    [string]$Sources
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
if (Test-Path -LiteralPath $Work) { throw "$Work exists already: choose a new folder." }
New-Item -ItemType Directory -Force $Work, $Out | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
$project = Get-Project
# Every entry of every package and archive gets one time that depends on the version only: the same inputs give the
# same bytes, and two versions never have the same time. The second is only a second protection: the build targets
# of the Runtime package compare the content (packaging/buildTransitive).
$parsed = [regex]::Match($Version, '^\d+\.\d+\.\d+\.(\d+)(?:-(preview|rc)\.(\d+)|(-.+))?$')
if (-not $parsed.Success) { throw "not a version: $Version" }
$rank = switch ("$($parsed.Groups[2].Value)$($parsed.Groups[4].Value)") { 'preview' { 0 } 'rc' { 1 } '' { 2 } default { 3 } }
$label = if ($parsed.Groups[3].Success) { [int]$parsed.Groups[3].Value } else { 0 }
if ([int]$parsed.Groups[1].Value -gt 9999 -or $label -gt 9999) { throw "the revision or the label of $Version is above 9999" }
$fixedTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero).AddDays([int]$parsed.Groups[1].Value).AddSeconds(2 * ($rank * 10000 + $label))   # a zip counts in steps of 2 seconds

$manifestText = [IO.File]::ReadAllText("$Stage\runtime\cascadenative.manifest.json")
$manifest = $manifestText | ConvertFrom-Json
$suffix = "-$($manifest.abi.line)"
$occt = $manifest.abi.occt
$dependency = { param($name) @($manifest.dependencies | Where-Object name -eq $name)[0].version }
$freetype = & $dependency 'freetype'
$rapidjson = & $dependency 'rapidjson'
$draco = & $dependency 'draco'
$resourceFolder = $manifest.resourceFolder
$config = Get-Content -LiteralPath "$(Get-ConfigFolder $manifest.config)\config.json" -Raw | ConvertFrom-Json
# Written by hand for each configuration: what was tested. Checked below against the build.
$featuresFile = "$ProjectRoot\packaging\features\$($manifest.config).md"
if (-not (Test-Path -LiteralPath $featuresFile)) { throw "no packaging\features\$($manifest.config).md: write what this configuration supports and what was tested" }
if (-not (Get-Command dumpbin -ErrorAction SilentlyContinue)) { & "$PSScriptRoot\enter-msvc.ps1" -Config $manifest.config | Out-Null }   # the imports of the DLLs

# --- Checks ---------------------------------------------------------------------------------------

function Assert-Dll([string]$Folder, [string]$ResourceRoot) {
    $files = @(Get-ChildItem -LiteralPath $Folder -Filter *.dll)
    $problems = @()
    if ($files.Count -ne @($manifest.files).Count) { $problems += "$($files.Count) DLLs, the manifest has $(@($manifest.files).Count)" }
    foreach ($entry in $manifest.files) {
        $file = Join-Path $Folder $entry.name
        if (-not (Test-Path -LiteralPath $file)) { $problems += "missing: $($entry.name)" }
        elseif ((Get-FileSha256 $file) -ne $entry.sha256) { $problems += "SHA-256 differs from the manifest: $($entry.name)" }
    }
    foreach ($entry in $manifest.resources) {
        $file = Join-Path $ResourceRoot $entry.path
        if (-not (Test-Path -LiteralPath $file)) { $problems += "missing: $($entry.path)" }
        elseif ((Get-FileSha256 $file) -ne $entry.sha256) { $problems += "SHA-256 differs from the manifest: $($entry.path)" }
    }
    $extra = if ($resourceFolder -and (Test-Path -LiteralPath "$ResourceRoot\$resourceFolder")) { @(Get-ChildItem -LiteralPath "$ResourceRoot\$resourceFolder" -Recurse -File).Count - @($manifest.resources).Count } else { 0 }
    if ($extra -gt 0) { $problems += "$extra resource files that the manifest does not list" }
    if ($problems) { throw "$Folder is not the build of the manifest: $($problems -join '; ')" }
}

# Each license file and a text that proves it is the right one.
$licenses = [ordered]@{
    'opencascade.txt' = @("$Installed\share\opencascade\copyright", 'GNU LESSER GENERAL PUBLIC LICENSE', 'OCCT_LGPL_EXCEPTION')
    'freetype.txt'    = @("$Installed\share\freetype\copyright", 'FREETYPE LICENSES', 'FTL.TXT')
    'rapidjson.txt'   = @("$Installed\share\rapidjson\copyright", 'RapidJSON', 'MIT License')
}
# The code of others inside the components: one list for the notices, the SBOM and tests/origin-check.ps1.
$inside = @((Get-KnownComponents $manifest.config).components | Where-Object { $draco -or $_.inside -ne 'draco' })
foreach ($group in $inside | Group-Object text) {
    if ($licenses.Contains($group.Name)) { $licenses[$group.Name] = @($licenses[$group.Name]) + @($group.Group | ForEach-Object proof) }
    else { $licenses[$group.Name] = @("$ProjectRoot\packaging\licenses\$($group.Name)") + @($group.Group | ForEach-Object proof) }
}
if ($draco) { $licenses['draco.txt'] = @("$Installed\share\draco\copyright", 'Apache License', 'Version 2.0') }
$licenses['../LICENSE.txt'] = @("$ProjectRoot\LICENSE", 'MIT License', $project.authors)
foreach ($name in $licenses.Keys) {
    $source, $texts = $licenses[$name]
    if (-not $texts) { throw "no text proves the license $name" }
    if (-not (Test-Path -LiteralPath $source)) { throw "missing license: $name, no file $source" }
    $content = [IO.File]::ReadAllText($source)
    foreach ($text in $texts) { if (-not $content.Contains($text)) { throw "the license $name does not contain '$text': $source" } }
}

Assert-Dll "$Stage\runtime" "$Stage\runtime"
if ($Only -eq 'Both') { Assert-Dll "$Stage\sdk\bin" "$Stage\sdk" }

# --- What the documents say, from the build -------------------------------------------------------

# The OCCT modules and their toolkits, from the CMake files of OCCT; only the toolkits of this build.
$toolkits = @($manifest.files | Where-Object origin -eq 'occt' | ForEach-Object { $_.name.Substring(0, $_.name.Length - $suffix.Length - 4) })
$modules = [ordered]@{}
foreach ($file in Get-ChildItem -LiteralPath "$Installed\share\opencascade" -Filter 'OpenCASCADE*Targets.cmake' | Sort-Object Name) {
    $names = @([regex]::Matches([IO.File]::ReadAllText($file.FullName), 'add_library\((\w+) ') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $toolkits -contains $_ })
    if ($names) { $modules[$file.Name -replace '^OpenCASCADE(\w+)Targets\.cmake$', '$1'] = $names }
}
$moduleOf = @{}
foreach ($module in $modules.Keys) { foreach ($name in $modules[$module]) { $moduleOf[$name] = $module } }
$missing = @($toolkits | Where-Object { -not $moduleOf[$_] })
if ($missing) { throw "toolkits in no module of the OCCT CMake files: $($missing -join ', ')" }

# The DLLs that each DLL imports, outside this build (dumpbin /dependents).
$ownNames = @($manifest.files | ForEach-Object name)
$imports = [ordered]@{}
foreach ($entry in $manifest.files) {
    $text = (& dumpbin /nologo /dependents "$Stage\runtime\$($entry.name)") -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "dumpbin failed on $($entry.name)" }
    foreach ($name in [regex]::Matches($text, '(?mi)^ {4}(\S+\.dll)[ \r]*$') | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() }) {
        if ($ownNames -contains $name) { continue }
        if (-not $imports[$name]) { $imports[$name] = @() }
        $imports[$name] += $entry.name
    }
}

# The resource files that are also compiled into a DLL: the longest line of the text file found in the bytes
# of the DLL. A measurement, not a promise of OCCT.
$dllText = [ordered]@{}
foreach ($entry in $manifest.files) { $dllText[$entry.name] = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes("$Stage\runtime\$($entry.name)")) }
$embedded = [ordered]@{}
foreach ($entry in $manifest.resources) {
    $bytes = [IO.File]::ReadAllBytes("$Stage\runtime\$($entry.path)")
    if ([Array]::IndexOf($bytes, [byte]0) -ge 0) { continue }   # not a text file
    $line = @([Text.Encoding]::GetEncoding(28591).GetString($bytes) -split "\r?\n" | ForEach-Object Trim | Sort-Object Length -Descending)[0]
    if ($line.Length -lt 24) { continue }
    $found = @($dllText.Keys | Where-Object { $dllText[$_].IndexOf($line, [StringComparison]::Ordinal) -ge 0 })
    if ($found) { $embedded[$entry.path] = $found }
}
$dllText = $null

# Only the fake line of the tests may have another OCCT than its configuration.
if ($occt -ne $config.occt -and $Version -notlike '*-test') { throw "the manifest is of OCCT $occt, the configuration $($manifest.config) of $($config.occt)" }
# The hand-written document of the features must name what the build has and what it leaves out.
$featuresText = [IO.File]::ReadAllText($featuresFile)
$named = @($toolkits) + @($manifest.dependencies | ForEach-Object name) + @($config.resources.shipped) + @($config.resources.notShipped.PSObject.Properties.Name) + "OCCT $($config.occt)" + 'not an official product of Open CASCADE'
$named += @($config.libraries.notBuilt.PSObject.Properties.Name | ForEach-Object { ($_ -split ' ')[0] })
$flat = $featuresText -replace '\s+', ' '
$absent = @($named | Where-Object { $flat.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -lt 0 })
if ($absent) { throw "packaging\features\$($manifest.config).md does not name: $($absent -join ', ')" }

function Format-Size([long]$Bytes) { if ($Bytes -ge 1MB) { '{0:N1} MB' -f ($Bytes / 1MB) } elseif ($Bytes -ge 1KB) { '{0:N1} KB' -f ($Bytes / 1KB) } else { "$Bytes bytes" } }

# --- Contents -------------------------------------------------------------------------------------

# What a package says about the code of others: RapidJSON's own msinttypes is only in the SDK.
$partNames = @{ occt = 'OCCT'; freetype = 'FreeType'; draco = 'Draco'; rapidjson = 'RapidJSON' }
function Get-Inside([string]$Id) { @($inside | Where-Object { $Id -like '*.SDK.*' -or -not $_.shipped.StartsWith('SDK') }) }

function Expand-Template([string]$File, [string]$Id) {
    $values = [ordered]@{
        id = $Id; version = $Version; occt = $occt; suffix = $suffix; tag = $manifest.source.tag; sha512 = $manifest.source.sha512
        freetype = $freetype; freetypeTag = "VER-$($freetype.Replace('.', '-'))"; rapidjson = $rapidjson; draco = $draco
        toolset = $manifest.toolchain.msvcToolset; resources = $resourceFolder
        config = $manifest.config; line = $manifest.abi.line; abiKey = $manifest.abi.key; dllCount = @($manifest.files).Count
        modules = (@('| Module | Toolkits |', '|---|---|') + @($modules.Keys | ForEach-Object { "| $_ | $($modules[$_] -join ', ') |" })) -join "`n"
        excludedModules = (@($config.libraries.notBuilt.PSObject.Properties | ForEach-Object { "$($_.Name): $($_.Value)" }) -join '; ')
        dependencies = (@('| Dependency | Version | How |', '|---|---|---|') + @($manifest.dependencies | ForEach-Object { "| $($_.name) | $($_.version) | $($_.linkage) |" })) -join "`n"
        resourcesTable = (@("| Folder of ``$resourceFolder`` | Files |", '|---|---|') + @($manifest.resources | Group-Object { ($_.path -split '/')[1] } | Sort-Object Name | ForEach-Object { "| ``$($_.Name)`` | $($_.Count) |" })) -join "`n"
        insideTable = (@('| Component | Inside | License | Files | Full text |', '|---|---|---|---|---|') + @(Get-Inside $Id | ForEach-Object { "| $($_.name) | $($partNames[$_.inside]) | $($_.license) | $($_.shipped) | ``licenses/$($_.text)`` |" })) -join "`n"
        sdkAdditions = (@($manifest.sdkAdditions | ForEach-Object { "- ``sdk/$($_ -replace ':.*$', '')``:$($_ -replace '^[^:]*:', '')." })) -join "`n"
        excludedResources = (@($config.resources.notShipped.PSObject.Properties | ForEach-Object { "``$($_.Name)`` ($($_.Value))" }) -join '; ')
    }
    $text = [IO.File]::ReadAllText("$ProjectRoot\packaging\$File")
    # The parts for the other package go: <!-- runtime --> ... <!-- /runtime -->, <!-- sdk --> ... <!-- /sdk -->.
    $other = if ($Id -like '*.SDK.*') { 'runtime' } else { 'sdk' }
    $text = [regex]::Replace($text, "(?s)<!-- $other -->.*?<!-- /$other -->\r?\n", '')
    $text = [regex]::Replace($text, '(?m)^<!-- /?(runtime|sdk) -->\r?\n', '')
    foreach ($key in $values.Keys) { $text = $text.Replace("`$$key`$", "$($values[$key])") }
    if ($text -match '\$[a-zA-Z]+\$') { throw "packaging\$File has an unknown value: $($Matches[0])" }
    $text
}

# CycloneDX 1.5: the components, the files of the package, and the source archives.
function New-Sbom([string]$Id) {
    $components = @(
        [ordered]@{ type = 'library'; name = 'Open CASCADE Technology'; version = $occt; supplier = @{ name = 'Open Cascade SAS' }
            licenses = @(@{ expression = 'LGPL-2.1-only WITH OCCT-exception-1.0' })
            hashes = @(@{ alg = 'SHA-512'; content = $manifest.source.sha512 })
            externalReferences = @(@{ type = 'vcs'; url = 'https://github.com/Open-Cascade-SAS/OCCT' }) }
        [ordered]@{ type = 'library'; name = 'FreeType'; version = $freetype; licenses = @(@{ expression = 'FTL' })
            externalReferences = @(@{ type = 'vcs'; url = 'https://gitlab.freedesktop.org/freetype/freetype' }) }
        [ordered]@{ type = 'library'; name = 'RapidJSON'; version = $rapidjson; licenses = @(@{ expression = 'MIT' })
            externalReferences = @(@{ type = 'vcs'; url = 'https://github.com/Tencent/rapidjson' }) }
    )
    if ($draco) {
        $components += [ordered]@{ type = 'library'; name = 'Draco'; version = $draco; licenses = @(@{ expression = 'Apache-2.0' })
            externalReferences = @(@{ type = 'vcs'; url = 'https://github.com/google/draco' }) }
    }
    # The code of others inside them, as parts of the component that has it.
    foreach ($component in $components) {
        $part = @($partNames.Keys | Where-Object { $partNames[$_] -eq $component.name })[0]; if (-not $part) { $part = 'occt' }
        $nested = @(Get-Inside $Id | Where-Object inside -eq $part | ForEach-Object {
            [ordered]@{ type = 'library'; name = $_.name; copyright = $_.copyright; licenses = @(@{ expression = $_.license }); properties = @([ordered]@{ name = 'cascadenative:shipped'; value = $_.shipped }, [ordered]@{ name = 'cascadenative:licenseText'; value = "licenses/$($_.text)" }) } })
        if ($nested) { $component.components = $nested }
    }
    $components += @($manifest.files | ForEach-Object { [ordered]@{ type = 'file'; name = $_.name; hashes = @(@{ alg = 'SHA-256'; content = $_.sha256 }) } })
    $components += @($manifest.resources | ForEach-Object { [ordered]@{ type = 'file'; name = $_.path; hashes = @(@{ alg = 'SHA-256'; content = $_.sha256 }) } })
    $author = [ordered]@{ name = $project.authors }
    if ($project.contact) { $author.email = $project.contact }
    [ordered]@{
        bomFormat = 'CycloneDX'; specVersion = '1.5'; version = 1
        metadata = [ordered]@{
            authors = @($author)
            component = [ordered]@{ type = 'library'; name = $Id; version = $Version; licenses = @(@{ license = @{ name = 'Several licenses: see THIRD-PARTY-NOTICES.md' } }) }
        }
        components = $components
    } | ConvertTo-Json -Depth 10
}

function Write-Text([string]$Path, [string]$Text) {
    New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
    [IO.File]::WriteAllText($Path, $Text.Replace("`r`n", "`n"))
}

function New-Content([string]$Id, [string]$Folder) {
    Write-Text "$Folder\cascadenative.manifest.json" $manifestText
    Write-Text "$Folder\sbom.cdx.json" "$(New-Sbom $Id)`n"
    Write-Text "$Folder\README.md" (Expand-Template 'README.md' $Id)
    Write-Text "$Folder\THIRD-PARTY-NOTICES.md" (Expand-Template 'THIRD-PARTY-NOTICES.md' $Id)
    Write-Text "$Folder\SUPPORTED-FEATURES.md" $featuresText
    foreach ($name in $licenses.Keys) { Write-Text "$Folder\licenses\$name" ([IO.File]::ReadAllText($licenses[$name][0])) }
    # Nothing of this computer in what this script writes.
    $found = @(Get-ChildItem -LiteralPath $Folder -File -Recurse | Where-Object Extension -in '.json', '.md', '.txt', '.targets', '.proj' |
        Select-String -Pattern '\b[A-Za-z]:[\\/]' | ForEach-Object { "$($_.Path):$($_.LineNumber)" })
    if ($found) { throw "a path of a computer in the package: $($found -join ', ')" }
}

# Every entry again, in the same order, with one time stamp and "/" in its name. The compressed bytes come from one library
# (.NET's zlib), so the same files give the same archive.
function Set-FixedTime([string]$Path) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $copy = "$Path.tmp"
    $source = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $stream = [IO.File]::Create($copy)
        $target = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($entry in $source.Entries) {
                # Windows PowerShell's ZipFile.CreateFromDirectory writes "\" in entry names; the zip format wants "/".
                $new = $target.CreateEntry($entry.FullName.Replace('\', '/'), [IO.Compression.CompressionLevel]::Optimal)
                $new.LastWriteTime = $fixedTime
                $in = $entry.Open(); $out = $new.Open()
                try { $in.CopyTo($out) } finally { $out.Dispose(); $in.Dispose() }
            }
        }
        finally { $target.Dispose(); $stream.Dispose() }
    }
    finally { $source.Dispose() }
    Move-Item -LiteralPath $copy $Path -Force
}

$parts = [ordered]@{ "$($project.packages.runtime)" = 'runtime' }
if ($Only -eq 'Both') { $parts["$($project.packages.sdk)"] = 'sdk' }

# PACKAGE-CONTENTS.md: generated from the manifest, the configuration and the files in the folder of the
# package. Its last line gives the SHA-256 of the table of these files; Test-PackageDocuments checks it in
# the .nupkg.
function New-PackageContents([string]$Id, [string]$Folder) {
    $files = @(Get-ChildItem -LiteralPath $Folder -Recurse -File | ForEach-Object {
        [pscustomobject]@{ Path = $_.FullName.Substring($Folder.Length + 1).Replace('\', '/'); Bytes = $_.Length; Sha256 = Get-FileSha256 $_.FullName }
    } | Sort-Object Path)
    $table = @{}
    foreach ($file in $files) { $table[$file.Path] = $file.Sha256 }
    $total = ($files | Measure-Object Bytes -Sum).Sum
    $sdk = $Id -like '*.SDK.*'
    $dllFolder = if ($sdk) { 'sdk/bin' } else { 'runtimes/win-x64/native' }
    $resourceRoot = if ($sdk) { "sdk/$resourceFolder" } else { "resources/$resourceFolder" }
    $t = @()
    $t += "# Contents of $Id $Version", ''
    $t += 'Generated by `scripts/pack.ps1` of CascadeNative from the build manifest (`cascadenative.manifest.json`), the'
    $t += "configuration ``$($manifest.config)`` and the files of this package. Do not edit: build the package again."
    $t += 'CascadeNative is an independent project maintained by HorsTheCode. It is not an official product of Open CASCADE'
    $t += 'and does not imply affiliation with or endorsement by Open CASCADE.', ''
    $t += '## Summary', '', '| | |', '|---|---|'
    $t += "| Package | ``$Id`` $Version |"
    $t += "| OCCT | $occt, tag ``$($manifest.source.tag)``, source SHA-512 ``$($manifest.source.sha512.Substring(0, 16))...`` (full value in the manifest), no patch |"
    $t += "| Configuration, build | ``$($manifest.config)``, ``$($manifest.buildId)`` |"
    $t += "| ABI line, suffix | ``$($manifest.abi.line)``, ``$suffix`` |"
    $t += "| ``abiKey`` | ``$($manifest.abi.key)`` |"
    $t += "| Toolchain | MSVC $($manifest.toolchain.msvcToolset) (cl $($manifest.toolchain.clVersion)), Windows SDK $($manifest.toolchain.windowsSdk), CMake $($manifest.toolchain.cmake), vcpkg ``$($manifest.toolchain.vcpkgCommit.Substring(0, 12))`` |"
    $t += "| Visual C++ runtime needed | $($manifest.minimumVcRedist) or newer, x64 |"
    $t += "| Files | $($files.Count + 1) files with this one; $(Format-Size $total) without this one, unpacked |"
    $t += '', 'The size of the `.nupkg` itself is in the release record (`release.json`) beside it: a file cannot contain its own size.'
    $t += '', '## Folders', '', '| Folder | Files | Size |', '|---|---:|---:|'
    $groups = $files | Group-Object { $p = $_.Path; if ($p -like "$resourceRoot/*") { "$resourceRoot/" + ($p.Substring($resourceRoot.Length + 1) -split '/')[0] } elseif ($p -like 'sdk/*') { ($p -split '/')[0..1] -join '/' } elseif ($p -like "$dllFolder/*") { $dllFolder } elseif ($p.Contains('/')) { ($p -split '/')[0] } else { '(root)' } }
    foreach ($group in $groups | Sort-Object Name) { $t += "| ``$($group.Name)`` | $($group.Count) | $(Format-Size ($group.Group | Measure-Object Bytes -Sum).Sum) |" }

    $t += '', '## OCCT modules', '', 'From the CMake files of OCCT, for the toolkits of this build.', '', '| Module | Toolkits |', '|---|---|'
    foreach ($module in $modules.Keys) { $t += "| $module | $($modules[$module] -join ', ') |" }
    $t += '', 'Not built:', ''
    foreach ($item in $config.libraries.notBuilt.PSObject.Properties) { $t += "- $($item.Name): $($item.Value)." }

    $t += '', "## DLLs ($(@($manifest.files).Count))", '', "In ``$dllFolder``. Size, number of exported symbols and SHA-256 as measured in the build (the manifest).", ''
    $t += '| DLL | Module or origin | Size | Exports | SHA-256 |', '|---|---|---:|---:|---|'
    foreach ($entry in $manifest.files) {
        $base = $entry.name.Substring(0, $entry.name.Length - $suffix.Length - 4)
        $origin = if ($moduleOf[$base]) { $moduleOf[$base] } else { $entry.origin }
        $t += "| ``$($entry.name)`` | $origin | $(Format-Size $entry.bytes) | $($entry.exports) | ``$($entry.sha256)`` |"
    }
    $t += '', '### What the DLLs import', '', 'Measured with `dumpbin /dependents`. Imports between the DLLs of this package are left out.', ''
    $t += '| DLL | Provided by | Imported by |', '|---|---|---|'
    foreach ($name in $imports.Keys | Sort-Object) {
        $by = if ($name -match '^(msvcp|vcruntime)') { "Visual C++ runtime $($manifest.minimumVcRedist) or newer (not in the package)" } elseif ($name -like 'api-ms-win-crt-*') { 'Universal CRT (Windows 10 and 11)' } else { 'Windows' }
        $users = @($imports[$name]); $who = if ($users.Count -gt 6) { "$($users.Count) DLLs" } else { $users -join ', ' }
        $t += "| ``$name`` | $by | $who |"
    }

    $t += '', '## External dependencies', '', '| Name | Version | How it is shipped | License text |', '|---|---|---|---|'
    foreach ($dependency in $manifest.dependencies) { $t += "| $($dependency.name) | $($dependency.version) | $($dependency.linkage) | ``licenses/$($dependency.name).txt`` |" }
    $static = (@($config.libraries.static) | ForEach-Object { "``$_``" }) -join ', '
    $t += '', "FreeType is shipped as a DLL for OCCT only: its headers and import library are not in the SDK. Static libraries inside the DLLs: $static."

    if ($sdk) {
        $headers = @($files | Where-Object { $_.Path -match '^sdk/include/[^/]+$' })
        $third = @($files | Where-Object { $_.Path -like 'sdk/third-party/*' })
        $t += '', "## Headers ($($headers.Count))", ''
        $t += "In ``sdk/include``: $(Format-Size ($headers | Measure-Object Bytes -Sum).Sum). By extension: " + ((@($headers | Group-Object { [IO.Path]::GetExtension($_.Path) } | Sort-Object Name | ForEach-Object { "``$($_.Name)`` $($_.Count)" })) -join ', ') + '.'
        $t += "They are the public headers of OCCT $occt, unchanged; their table (name and SHA-256, ``Standard_Version.hxx`` without its first line, which holds the build date) has the SHA-256 ``$($manifest.abi.headersSha256)``, an input of the ``abiKey``."
        $t += '', '### Added to the files that OCCT installs', ''
        $t += @($manifest.sdkAdditions | ForEach-Object { "- ``sdk/$($_ -replace ':.*$', '')``:$($_ -replace '^[^:]*:', '')." })
        $t += '', "RapidJSON: $($third.Count) files, $(Format-Size ($third | Measure-Object Bytes -Sum).Sum). Files of CascadeNative:", '', '| File | Size | SHA-256 |', '|---|---:|---|'
        foreach ($file in $files | Where-Object { $_.Path -like 'sdk/include/cascadenative/*' }) { $t += "| ``$($file.Path)`` | $(Format-Size $file.Bytes) | ``$($file.Sha256)`` |" }
        $libs = @($files | Where-Object { $_.Path -like 'sdk/lib/*' })
        $t += '', "## Import libraries ($($libs.Count))", '', 'In `sdk/lib`. Each names the DLL with the suffix (measured with `dumpbin /headers`).', ''
        $t += '| Library | DLL | Size | SHA-256 |', '|---|---|---:|---|'
        foreach ($lib in $libs) { $t += "| ``$(Split-Path $lib.Path -Leaf)`` | ``$(Get-LibraryTarget "$Folder\$($lib.Path)")`` | $(Format-Size $lib.Bytes) | ``$($lib.Sha256)`` |" }
        $cmake = @($files | Where-Object { $_.Path -like 'sdk/share/*' })
        $t += '', "## CMake package ($($cmake.Count) files)", '', "In ``sdk/share/opencascade``: ``find_package(OpenCASCADE $occt EXACT CONFIG)``.", ''
        $t += '| File | Size | SHA-256 |', '|---|---:|---|'
        foreach ($file in $cmake) { $t += "| ``$(Split-Path $file.Path -Leaf)`` | $(Format-Size $file.Bytes) | ``$($file.Sha256)`` |" }
    }

    $t += '', "## Resources ($(@($manifest.resources).Count) files)", '', "In ``$resourceRoot``. Changed from OCCT: $(@($manifest.resourceChanges) -join '; ').", ''
    $t += '| File | Size | Also compiled into | SHA-256 |', '|---|---:|---|---|'
    foreach ($entry in $manifest.resources) {
        $in = if ($embedded[$entry.path]) { (@($embedded[$entry.path]) | ForEach-Object { "``$_``" }) -join ', ' } else { '' }
        $t += "| ``$($entry.path.Substring($resourceFolder.Length + 1))`` | $(Format-Size $entry.bytes) | $in | ``$($entry.sha256)`` |"
    }
    $t += '', '"Also compiled into": the longest line of the text file was found in the bytes of that DLL. OCCT then uses its compiled copy when the folder is not found; a file without a mark is needed in the folder. Binary files (images) are not searched.'
    $t += '', 'Not included:', ''
    foreach ($item in $config.resources.notShipped.PSObject.Properties) { $t += "- ``$($item.Name)``: $($item.Value)." }

    $t += '', '## Documents and licenses', '', '| File | Size | SHA-256 |', '|---|---:|---|'
    foreach ($file in $files | Where-Object { $_.Path -notlike 'sdk/*' -and $_.Path -notlike "$dllFolder/*" -and $_.Path -notlike "$resourceRoot/*" }) { $t += "| ``$($file.Path)`` | $(Format-Size $file.Bytes) | ``$($file.Sha256)`` |" }
    $t += '| `PACKAGE-CONTENTS.md` | | this file |'

    $t += '', '## Check', ''
    $t += "The table of the $($files.Count) files of this package other than this one and the files that NuGet adds (``*.nuspec``, ``_rels``, ``package``, ``[Content_Types].xml``): one line ``<path> <SHA-256>`` per file, paths in ordinal order, has the SHA-256 ``$(Get-TableSha256 $table)``. ``scripts/pack.ps1`` and ``scripts/publish-check.ps1`` compute it again from the ``.nupkg``."
    Write-Text "$Folder\PACKAGE-CONTENTS.md" (($t -join "`n") + "`n")
}

$runtimeFolder = "$Work\runtime"
$native = "$runtimeFolder\runtimes\win-x64\native"
New-Item -ItemType Directory -Force $native, "$runtimeFolder\buildTransitive" | Out-Null
Get-ChildItem -LiteralPath "$Stage\runtime" -Filter *.dll | Copy-Item -Destination $native
# The resources are not native assets (NuGet would flatten their folders for a RuntimeIdentifier): the build
# targets copy them beside the DLLs. packaging/buildTransitive.
if ($resourceFolder -and @($manifest.resources).Count) {
    New-Item -ItemType Directory "$runtimeFolder\resources" | Out-Null
    Copy-Item -LiteralPath "$Stage\runtime\$resourceFolder" "$runtimeFolder\resources\$resourceFolder" -Recurse
}
Copy-Item "$ProjectRoot\packaging\buildTransitive\CascadeNative.Runtime.win-x64.targets" "$runtimeFolder\buildTransitive\$($project.packages.runtime).targets"
Copy-Item "$ProjectRoot\packaging\buildTransitive\cascadenative.sync.proj" "$runtimeFolder\buildTransitive"
Write-Text "$runtimeFolder\buildTransitive\cascadenative-$($manifest.abi.line).files.txt" (New-RuntimeFileList $manifest $project.packages.runtime $Version)
New-Content $project.packages.runtime $runtimeFolder
New-PackageContents $project.packages.runtime $runtimeFolder

if ($Only -eq 'Both') {
    $sdkFolder = "$Work\sdk"
    New-Item -ItemType Directory -Force "$sdkFolder\sdk" | Out-Null
    foreach ($folder in 'include', 'lib', 'bin', 'share', 'third-party', $resourceFolder) { Copy-Item -LiteralPath "$Stage\sdk\$folder" "$sdkFolder\sdk\$folder" -Recurse }
    New-Content $project.packages.sdk $sdkFolder
    New-PackageContents $project.packages.sdk $sdkFolder
}

# --- Pack -----------------------------------------------------------------------------------------

New-Item -ItemType Directory -Force "$Work\project", "$Work\nuspec" | Out-Null
Copy-Item "$ProjectRoot\packaging\pack.csproj" "$Work\project"
Copy-Item "$ProjectRoot\tests\dotnet-consumer\global.json" "$Work\project"   # the same .NET SDK as the tests
foreach ($id in $parts.Keys) {
    # The URLs of project.json only when they exist.
    $nuspec = [IO.File]::ReadAllText("$ProjectRoot\packaging\$id.nuspec")
    $links = @()
    if ($project.projectUrl) { $links += "    <projectUrl>$($project.projectUrl)</projectUrl>" }
    if ($project.repositoryUrl) { $links += "    <repository type=`"git`" url=`"$($project.repositoryUrl)`" />" }
    if ($links) { $nuspec = $nuspec.Replace('    <tags>', (($links -join "`n") + "`n    <tags>")) }
    [IO.File]::WriteAllText("$Work\nuspec\$id.nuspec", $nuspec)

    $global:LASTEXITCODE = 0
    # From the work folder: dotnet reads global.json from the current folder.
    Push-Location -LiteralPath "$Work\project"
    try {
        & dotnet pack pack.csproj -c Release --nologo -nr:false "-p:NuspecFile=$Work\nuspec\$id.nuspec" "-p:NuspecBasePath=$Work\$($parts[$id])" `
            "-p:CnVersion=$Version" "-p:CnOcct=$occt" "-p:CnSuffix=$suffix" "-p:CnAuthors=$($project.authors)" "-p:CnStatement=$($project.statement)" -o $Out 2>&1 | ForEach-Object { "$_" }
    }
    finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "dotnet pack failed for $id" }
    $package = "$Out\$id.$Version.nupkg"
    Set-FixedTime $package
    $problems = @(Test-PackageDocuments $package)
    if ($problems) { throw "$(Split-Path $package -Leaf): $($problems -join '; ')" }
    '{0}: {1:N0} bytes, SHA-256 {2}' -f (Split-Path $package -Leaf), (Get-Item -LiteralPath $package).Length, (Get-FileSha256 $package)
}

# --- Corresponding source code ----------------------------------------------------------------------

if ($Sources) {
    $pins = Get-Pins $manifest.config
    $folder = "$Work\sources"
    New-Item -ItemType Directory -Force "$folder\archives", "$folder\vcpkg-ports" | Out-Null
    # The archive of each port, found by the SHA-512 that its portfile gives.
    $archives = Get-SourceArchives $pins $Sources
    $lines = @()
    foreach ($name in $archives.Keys) {
        $archive = $archives[$name]
        if (-not $archive.File) { throw "no archive with the SHA-512 of the port $name in $Sources\downloads" }
        Copy-Item -LiteralPath $archive.File "$folder\archives"
        $lines += "$($archive.Sha512)  archives/$(Split-Path $archive.File -Leaf)"
        if ($name -ne 'occt') { Copy-Item -LiteralPath $archive.Port "$folder\vcpkg-ports\$name" -Recurse }
    }
    # What a rebuild needs: the public files of the project (public-files.txt), with their own MANIFEST.sha256.
    [void](Export-PublicFiles "$folder\cascadenative")
    Write-Text "$folder\SHA512SUMS" (($lines -join "`n") + "`n")
    Write-Text "$folder\README.md" @"
# Corresponding source code of CascadeNative $Version

- ``archives``: the unchanged source archives of OCCT $occt, FreeType $freetype, Draco $draco and RapidJSON
  $rapidjson, as vcpkg downloaded them. Their SHA-512 in ``SHA512SUMS`` are those of the vcpkg ports.
- ``vcpkg-ports``: the vcpkg recipes of FreeType, Draco and RapidJSON at vcpkg commit $($pins.VcpkgCommit).
- ``cascadenative``: the recipe of OCCT (``configs/$($pins.Config)``), the scripts and the packaging files of
  CascadeNative, with their tests and the public documents: complete and checked by ``MANIFEST.sha256``.
  ``cascadenative/docs/RELEASING.md`` explains how to build again, and how to replace OCCT with another build.

CascadeNative is an independent project maintained by HorsTheCode. It is not an official product of Open
CASCADE and does not imply affiliation with or endorsement by Open CASCADE.
"@
    $zip = "$Out\cascadenative-$Version-sources.zip"
    if (Test-Path -LiteralPath $zip) { throw "$zip exists already." }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($folder, $zip)
    Set-FixedTime $zip
    '{0}: {1:N0} bytes, SHA-256 {2}' -f (Split-Path $zip -Leaf), (Get-Item $zip).Length, (Get-FileSha256 $zip)
}
