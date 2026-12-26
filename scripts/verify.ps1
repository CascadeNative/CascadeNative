<#
.SYNOPSIS
    Checks the binaries of an OCCT build. Reads only. Exit code 0: no problem; 1: at least one.

.DESCRIPTION
    -Check Names    The names inside the binaries, not only the file names: N1 to N4 of
                    docs/COMPATIBILITY.md, section 2. Also x64, no debug runtime, no unplanned import,
                    and with -Expected exactly these libraries, none missing and none extra.
    -Check Compare  The five ABI proofs A1 to A5 of scripts/validate.ps1, step E2: the
                    candidate against a reference build. Equal exports alone prove nothing about the
                    layout of a class. "Not compared" is not a success. The only accepted differences are
                    the new headers -AddedHeaders and the new macros -AddedMacros, from config.json.
    -Check Abi      The promise of an ABI line, before a new version is published: a candidate SDK against the SDK of
                    an earlier version of the line, never against itself. Every old header unchanged (new ones are
                    allowed), every old import library, DLL and exported symbol still there, the same compiler
                    family, CRT, iterator level, C++ standard, allocator and macros. With equal headers and options
                    the classes have the same size, members and vtables. A changed header is always a problem: a
                    person compares the layouts first (cl /d1reportAllClassLayout), then lists it with the reason
                    in configs/<config>/abi-exceptions.txt. Another abiKey is only reported: it is a fingerprint.

    Needs dumpbin: run scripts/enter-msvc.ps1 first.

.EXAMPLE
    .\scripts\verify.ps1 -Check Names -Bin <sdk>\bin -Lib <sdk>\lib -Suffix '-cn802'
.EXAMPLE
    .\scripts\verify.ps1 -Check Compare -Reference <reference build> -Candidate <build> -Suffix '-cn802' -AddedHeaders 'OpenGl_*' -AddedMacros HAVE_OPENGL_EXT
.EXAMPLE
    .\scripts\verify.ps1 -Check Abi -Reference <previous sdk folder> -Candidate <new sdk folder>
#>
param(
    [Parameter(Mandatory = $true)][ValidateSet('Names', 'Compare', 'Abi')][string]$Check,
    [string]$Suffix = '',

    # Names
    [string]$Bin,
    [string]$Lib,
    [string[]]$Expected,          # library names without the suffix, for example TKernel
    [string[]]$Static = @(),      # static libraries of the build (no DLL, never shipped), for example draco

    # Compare: two installed trees with bin, include and share. Abi: two SDK folders with cascadenative.manifest.json
    [string]$Reference,
    [string]$Candidate,
    [string]$ReferenceNinja,      # build.ninja of each build: the real command lines
    [string]$CandidateNinja,
    [string[]]$AddedHeaders = @(),   # patterns of the headers that only the candidate has, for example MeshVS_*
    [string[]]$AddedMacros = @(),    # macros that only the candidate defines and that no public header reads
    [string[]]$AddedImports = @()    # imports that only the candidate has, as <library>:<dll>, for example TKDEGLTF:api-ms-win-crt-convert-l1-1-0.dll
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
if (-not (Get-Command dumpbin -ErrorAction SilentlyContinue)) { throw 'dumpbin not found: run scripts/enter-msvc.ps1 first.' }

# What an OCCT library or FreeType may import from outside the build: docs/COMPATIBILITY.md.
# d3d9: TKD3DHost, Direct3D 9, a part of Windows.
$plannedImport = '^(kernel32|user32|gdi32|advapi32|ole32|opengl32|d3d9|psapi|winmm|wsock32|api-ms-win-.+|' +
                 'vcruntime140(_1)?|msvcp140(_1|_2|_atomic_wait|_codecvt_ids)?)\.(dll|drv)$'
$originalName = '^(TK|freetype)'
# The planned differences with the reference: macros that OCCT defines for every library, but that only
# Draw or a few .cxx files read (HAVE_OPENGL_EXT: Draw; HAVE_D3D: Draw; HAVE_DRACO: two files of TKDEGLTF).
$plannedMacro = if ($AddedMacros) { ($AddedMacros | ForEach-Object { [regex]::Escape($_) }) -join '|' } else { '(?!)' }

function Test-Names {
    $files = @(Get-ChildItem -LiteralPath $Bin -Filter *.dll)
    $libraries = @(Get-ChildItem -LiteralPath $Lib -Filter *.lib | Where-Object { $Static -notcontains $_.BaseName })
    if ($files.Count -eq 0 -or $libraries.Count -eq 0) { throw "No DLL in $Bin or no .lib in $Lib." }
    $own = $files.Name
    $problems = @(
        foreach ($name in $Expected) {
            if ($own -notcontains "$name$Suffix.dll") { "missing: $name$Suffix.dll" }
        }
        if ($Expected) {
            foreach ($name in $own) { if (@($Expected | ForEach-Object { "$_$Suffix.dll" }) -notcontains $name) { "not expected: $name" } }
        }
        foreach ($file in $files) {
            $dll = Get-DllInfo $file.FullName
            if (-not $file.BaseName.EndsWith($Suffix, [StringComparison]::Ordinal)) { "N1 file name: $($file.Name)" }
            if ($dll.Machine -ne '8664') { "architecture: $($file.Name) is $($dll.Machine)" }
            if ($dll.ExportName -cne $file.Name) { "N2 export name: $($file.Name) says '$($dll.ExportName)'" }
            foreach ($import in $dll.Imports) {
                if ($own -contains $import) { continue }
                if ($import -match $originalName) { "N4 original name: $($file.Name) -> $import" }
                elseif ($import -notmatch $plannedImport) { "N4 unplanned import: $($file.Name) -> $import" }
            }
        }
        foreach ($library in $libraries) {
            $target = Get-LibraryTarget $library.FullName
            if ($own -cnotcontains $target) { "N3 import library: $($library.Name) -> '$target'" }
        }
        # A static library must really be one: no DLL behind it.
        foreach ($name in $Static) {
            $path = Join-Path $Lib "$name.lib"
            if (-not (Test-Path -LiteralPath $path)) { "missing static library: $name.lib" }
            elseif (Get-LibraryTarget $path) { "not a static library: $name.lib -> '$(Get-LibraryTarget $path)'" }
        }
    )
    "$($files.Count) DLLs, $($libraries.Count) import libraries, $($Static.Count) static libraries, $($problems.Count) problems"
    $problems
    $script:failed = $problems.Count -gt 0
}

function Write-Proof([string]$Name, [string]$Summary, [string[]]$Differences) {
    '{0,-26} {1}; {2} differences' -f $Name, $Summary, $Differences.Count
    $Differences | Select-Object -First 10 | ForEach-Object { "    $_" }
    if ($Differences.Count -gt 0) { $script:failed = $true }
}

# C++ symbols can differ by one capital letter only: Compare-Object would not see that by default.
function Compare-Set([string]$Name, [string[]]$Old, [string[]]$New) {
    $a = New-Object 'Collections.Generic.HashSet[string]' (, [string[]]@($Old)); $b = New-Object 'Collections.Generic.HashSet[string]' (, [string[]]@($New))
    foreach ($item in $a) { if (-not $b.Contains($item)) { "$Name lost: $item" } }
    foreach ($item in $b) { if (-not $a.Contains($item)) { "$Name new: $item" } }
}

# Imports without the suffix, so that the two builds can be compared.
function Get-PlainImport($Dll) {
    $Dll.Imports | ForEach-Object { ($_ -replace "$([regex]::Escape($Suffix))\.dll$", '.dll').ToLowerInvariant() } | Sort-Object -Unique
}

# The different compile and link options of a build.ninja, without the parts that name one library.
# HAVE_OPENGL is a macro of TKOpenGl alone, and that library is new.
function Get-CommandLine([string]$Ninja) {
    [IO.File]::ReadAllLines($Ninja) | Where-Object { $_ -match '^  (DEFINES|FLAGS|LINK_FLAGS) = ' -and $_ -notmatch '-DHAVE_OPENGL(\s|$)' } |
        ForEach-Object { ($_ -replace "\s-D(\w+_EXPORTS|$plannedMacro)(?=\s|$)", '').Trim() } | Sort-Object -Unique
}

function Compare-Builds {
    # A1: every header of the reference is there with the same content. New headers belong to new libraries.
    $old = Get-HeaderTable $Reference; $new = Get-HeaderTable $Candidate
    $differences = @(foreach ($name in $old.Keys) {
        if (-not $new.ContainsKey($name)) { "missing: $name" } elseif ($old[$name] -ne $new[$name]) { "changed: $name" }
    })
    $added = @($new.Keys | Where-Object { -not $old.ContainsKey($_) })
    $differences += @($added | Where-Object { $name = $_; -not @($AddedHeaders | Where-Object { $name -like $_ }) } | ForEach-Object { "not expected: $_" })
    Write-Proof 'A1 headers' "$($old.Count) compared, $($added.Count) new" $differences

    # A2: the third part of triplet_abi is vcpkg's own fingerprint of the compiler.
    $compiler = { param($installed) (Get-AbiInfo $installed 'opencascade')['triplet_abi'].Split('-')[2] }
    $a = & $compiler $Reference; $b = & $compiler $Candidate
    Write-Proof 'A2 compiler' "vcpkg fingerprint $b" @(if (-not $b -or $a -ne $b) { "reference '$a', candidate '$b'" })

    # A3: the macros and flags for the users, then the real command lines.
    $new = Get-UserDefinition $Candidate
    $differences = @(Compare-Set 'line' (Get-UserDefinition $Reference) $new | Where-Object { $_ -notmatch "^line new: .*:($plannedMacro)>\)$" })
    $forbidden = '\b(No_Exception|OCCT_DEBUG)\b|(^|[\s"])[/-](GL|MT|MTd|MDd)(?=[\s"]|$)'
    $differences += @($new | Where-Object { $_ -cmatch $forbidden } | ForEach-Object { "forbidden: $_" })
    Write-Proof 'A3 definitions' "$($new.Count) lines" $differences
    if ($ReferenceNinja -and $CandidateNinja) {
        $new = @(Get-CommandLine $CandidateNinja)
        $differences = @(Compare-Set 'option set' (Get-CommandLine $ReferenceNinja) $new)
        $differences += @($new | Where-Object { $_ -cmatch $forbidden } | ForEach-Object { "forbidden: $_" })
        Write-Proof 'A3 command lines' "$($new.Count) different option sets" $differences
    }
    else { 'A3 command lines           NOT COMPARED: no build.ninja of both builds' }

    # A4, first part: the versions of the dependencies.
    $versions = @{}
    $differences = @(foreach ($port in 'freetype', 'rapidjson') {
        $a = Get-PortVersion $Reference $port; $versions[$port] = Get-PortVersion $Candidate $port
        if ($a -ne $versions[$port]) { "$port : reference $a, candidate $($versions[$port])" }
    })
    # A new dependency of the candidate: its version is shown, there is nothing to compare.
    $added = if (-not (Test-Path -LiteralPath "$Reference\share\draco") -and (Test-Path -LiteralPath "$Candidate\share\draco")) { "; new: Draco $(Get-PortVersion $Candidate 'draco')" }
    Write-Proof 'A4 versions' "FreeType $($versions.freetype), RapidJSON $($versions.rapidjson)$added" $differences

    # A2, A4 and A5 for every DLL of the reference.
    $linkers = @(); $imports = @(); $exports = @(); $symbols = 0
    $files = @(Get-ChildItem -LiteralPath "$Reference\bin" -Filter *.dll | Where-Object Name -Match $originalName)
    if ($files.Count -eq 0) { throw "No OCCT library in $Reference\bin." }
    foreach ($file in $files) {
        # A reference built by CascadeNative has the suffix already: compare with the same name.
        $name = if ($Suffix -and $file.BaseName.EndsWith($Suffix, [StringComparison]::Ordinal)) { $file.BaseName.Substring(0, $file.BaseName.Length - $Suffix.Length) } else { $file.BaseName }
        $path = "$Candidate\bin\$name$Suffix.dll"
        if (-not (Test-Path -LiteralPath $path)) { $exports += "missing: $name$Suffix.dll"; continue }
        $a = Get-DllInfo $file.FullName; $b = Get-DllInfo $path
        $symbols += $a.Exports.Count
        if ($a.LinkerVersion -ne $b.LinkerVersion) { $linkers += "$($file.BaseName) : $($a.LinkerVersion), $($b.LinkerVersion)" }
        $planned = @($AddedImports | Where-Object { $_.StartsWith("${name}:", [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object { "$name$Suffix new: $($_.Substring($name.Length + 1).ToLowerInvariant())" })
        $imports += @(Compare-Set "$name$Suffix" (Get-PlainImport $a) (Get-PlainImport $b) | Where-Object { $planned -notcontains $_ })
        $exports += @(Compare-Set $file.BaseName $a.Exports $b.Exports)
    }
    Write-Proof 'A2 linker' "$($files.Count) DLLs" $linkers
    Write-Proof 'A4 imports' "$($files.Count) DLLs" $imports
    Write-Proof 'A5 exports' "$($files.Count) DLLs, $symbols symbols" $exports
}

# The abiKey from its inputs, in the order of scripts/build.ps1: a manifest cannot change an input and keep the key.
function Get-AbiKey($Manifest) {
    $lines = @("source=$($Manifest.source.sha512)")
    foreach ($property in $Manifest.abi.PSObject.Properties) {
        if ($property.Name -eq 'key') { continue }
        if ($property.Name -eq 'macros') { $lines += @($property.Value.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) }
        else { $lines += "$($property.Name)=$($property.Value)" }
    }
    Get-TextSha256 ($lines -join "`n")
}

function Test-Abi {
    $old = Get-Content -LiteralPath "$Reference\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    $new = Get-Content -LiteralPath "$Candidate\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    $problems = @()
    $key = Get-AbiKey $new
    if ($key -ne $new.abi.key) { $problems += "abiKey: the manifest says $($new.abi.key), its inputs give $key" }
    "abiKey: reference $($old.abi.key), candidate $($new.abi.key)$(if ($new.abi.key -ne $old.abi.key) { ': different inputs, so everything below decides' })"
    if ($new.abi.macros.No_Exception -ne $false) { $problems += 'No_Exception: the candidate is built without exceptions' }
    foreach ($name in 'line', 'occt', 'architecture', 'compilerFamily', 'crt', 'iteratorDebugLevel', 'cppStandard', 'allocator') {
        if ("$($new.abi.$name)" -cne "$($old.abi.$name)") { $problems += "$name : reference $($old.abi.$name), candidate $($new.abi.$name)" }
    }
    foreach ($name in @($old.abi.macros.PSObject.Properties.Name) + @($new.abi.macros.PSObject.Properties.Name) | Sort-Object -Unique) {
        if ("$($new.abi.macros.$name)" -ne "$($old.abi.macros.$name)") { $problems += "macro $name : reference $($old.abi.macros.$name), candidate $($new.abi.macros.$name)" }
    }
    # A shared or static library that OCCT's own classes can show to a program.
    foreach ($library in $old.dependencies) {
        $now = @($new.dependencies | Where-Object name -eq $library.name)[0]
        if (-not $now) { $problems += "dependency lost: $($library.name)" } elseif ($now.version -ne $library.version) { $problems += "dependency $($library.name) : reference $($library.version), candidate $($now.version)" }
    }

    $a = Get-HeaderTable $Reference; $b = Get-HeaderTable $Candidate
    $file = "$ProjectRoot\configs\$($new.config)\abi-exceptions.txt"
    $reviewed = @(if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllLines($file) | Where-Object { $_ -and -not $_.StartsWith('#') } | ForEach-Object { ($_ -split ' ')[0] } })
    $headers = @(foreach ($name in $a.Keys | Where-Object { $reviewed -cnotcontains $_ }) {
        if (-not $b.ContainsKey($name)) { "header missing: $name" } elseif ($a[$name] -ne $b[$name]) { "header changed: $name" }
    })
    if ((Get-TableSha256 $b) -ne $new.abi.headersSha256) { $headers += 'headersSha256: the headers are not the ones of the manifest' }
    $problems += $headers
    "$($a.Count) headers compared, $(@($b.Keys | Where-Object { -not $a.ContainsKey($_) }).Count) new, $($reviewed.Count) reviewed exceptions"

    $libraries = @(Get-ChildItem -LiteralPath "$Reference\lib" -Filter *.lib | Where-Object { -not (Test-Path -LiteralPath "$Candidate\lib\$($_.Name)") } |
        ForEach-Object { "import library missing: $($_.Name)" })
    $problems += $libraries
    "$(@(Get-ChildItem -LiteralPath "$Reference\lib" -Filter *.lib).Count) import libraries compared"

    $symbols = 0
    foreach ($file in Get-ChildItem -LiteralPath "$Reference\bin" -Filter *.dll) {
        $path = "$Candidate\bin\$($file.Name)"
        if (-not (Test-Path -LiteralPath $path)) { $problems += "DLL missing: $($file.Name)"; continue }
        $before = (Get-DllInfo $file.FullName).Exports
        $after = New-Object 'Collections.Generic.HashSet[string]' (, [string[]]@((Get-DllInfo $path).Exports))
        $symbols += $before.Count
        $problems += @($before | Where-Object { -not $after.Contains($_) } | Select-Object -First 5 | ForEach-Object { "symbol lost: $($file.Name) $_" })
    }
    "$symbols exported symbols compared"
    "$($problems.Count) problems"
    $problems
    $script:failed = $problems.Count -gt 0
}

$failed = $false
switch ($Check) { 'Names' { Test-Names } 'Compare' { Compare-Builds } 'Abi' { Test-Abi } }
exit [int]$failed
