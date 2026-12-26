<#
.SYNOPSIS
    The SDK for a developer who has only the SDK, MSVC, CMake and the Windows SDK: every public header, every
    configuration, and the C++ runtimes that must be refused.

.DESCRIPTION
    -Check Configurations  tests/sdk-configurations with Release, RelWithDebInfo, MinSizeRel, Debug with /MD, no
        build type, a precompiled header and C++17: builds, runs, and has the same sizes of the standard types.
        Debug with /MDd, /MTd, /MT and _ITERATOR_DEBUG_LEVEL=1 with /MD: refused by cascadenative/abi_check.h with
        its reason.
    -Check Headers  Every header of sdk/include compiled alone (cl /Zs), with the options of the CMake package.
        configs/<config>/header-exceptions.txt lists the headers of OCCT that do not compile alone, with the reason.
        A header that fails and is not in the list is an error; so is a line of the list that is no longer true. The
        list can only shrink, or change with a new OCCT version by review. -Update writes it again.

    Needs the MSVC environment: scripts/enter-msvc.ps1. Exit code 0: no problem.

.EXAMPLE
    .\tests\sdk-check.ps1 -Check Configurations -Sdk <sdk> -Work out\sdk-check
#>
param(
    [Parameter(Mandatory = $true)][ValidateSet('Configurations', 'Headers')][string]$Check,
    [Parameter(Mandatory = $true)][string]$Sdk,
    [Parameter(Mandatory = $true)][string]$Work,
    [string]$Config,
    [int]$Parallel = [math]::Max(2, [Environment]::ProcessorCount - 2),
    [switch]$Update
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
. "$root\scripts\common.ps1"
$pins = Get-Pins $Config
$Sdk = (Resolve-Path -LiteralPath $Sdk).ProviderPath
if (Test-Path -LiteralPath $Work) { throw "$Work exists already: choose a new folder." }
New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
$problems = @()

if ($Check -eq 'Configurations') {
    $md = '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL'
    $cases = [ordered]@{
        'Release'             = @('-DCMAKE_BUILD_TYPE=Release'), ''
        'RelWithDebInfo'      = @('-DCMAKE_BUILD_TYPE=RelWithDebInfo'), ''
        'MinSizeRel'          = @('-DCMAKE_BUILD_TYPE=MinSizeRel'), ''
        'Debug-MD'            = @('-DCMAKE_BUILD_TYPE=Debug', $md), ''
        'no-build-type'       = @($md), ''
        'Release-PCH'         = @('-DCMAKE_BUILD_TYPE=Release', '-DPCH=ON'), ''
        'Release-C++17'       = @('-DCMAKE_BUILD_TYPE=Release', '-DCXX_STANDARD=17'), ''
        'Debug-MDd'           = @('-DCMAKE_BUILD_TYPE=Debug'), '/MDd and /MTd are not compatible'
        'Debug-MDd-PCH'       = @('-DCMAKE_BUILD_TYPE=Debug', '-DPCH=ON'), '/MDd and /MTd are not compatible'
        'Debug-MTd'           = @('-DCMAKE_BUILD_TYPE=Debug', '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDebug'), '/MDd and /MTd are not compatible'
        'Release-MT'          = @('-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded'), '/MT is not compatible'
        'Release-iterators-1' = @('-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_CXX_FLAGS=/D_ITERATOR_DEBUG_LEVEL=1 /EHsc'), '_ITERATOR_DEBUG_LEVEL must be 0'
    }
    $saved = $env:PATH
    $sizes = $null
    foreach ($name in $cases.Keys) {
        $options, $refusal = $cases[$name]
        $build = "$Work\$($name.Replace('+', 'x'))"
        $ErrorActionPreference = 'Continue'
        $output = @(& cmake -S "$PSScriptRoot\sdk-configurations" -B $build -G Ninja "-DCMAKE_PREFIX_PATH=$Sdk" "-DCN_OCCT_VERSION=$($pins.OcctVersion)" @options 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -eq 0) { $output += @(& cmake --build $build 2>&1 | ForEach-Object { "$_" }) }
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        [IO.File]::WriteAllLines("$build.txt", [string[]]$output)
        $text = ($output -join ' ') -replace '\s+', ' '
        if ($refusal) {
            $good = $code -ne 0 -and $text.Contains("CascadeNative: $refusal") -or ($code -ne 0 -and $text.Contains($refusal))
            '{0,-20} {1}' -f $name, $(if ($good) { "refused: $refusal" } elseif ($code -eq 0) { 'NOT REFUSED' } else { "failed for another reason, see $build.txt" })
            if (-not $good) { $problems += $name }
            continue
        }
        if ($code -ne 0) { '{0,-20} DOES NOT BUILD, see {1}.txt' -f $name, $build; $problems += $name; continue }
        $env:PATH = "$Sdk\bin;$env:SystemRoot\System32"
        try { $line = "$(& "$build\configuration.exe")"; $code = $LASTEXITCODE } finally { $env:PATH = $saved }
        $result = try { $line | ConvertFrom-Json } catch { $null }
        $size = "string $($result.string), vector $($result.vector), map $($result.map), function $($result.function), stringstream $($result.stringstream)"
        if (-not $sizes) { $sizes = $size }
        $good = $code -eq 0 -and $result.passed -and $result.iteratorDebugLevel -eq 0 -and $size -eq $sizes
        '{0,-20} {1}; C++ {2}, assert {3}, iterator debug level {4}; {5}' -f $name, $(if ($good) { 'passed' } else { "FAILED ($code)" }), $result.language, $result.asserts, $result.iteratorDebugLevel, $size
        if (-not $good) { $problems += $name }
    }
}
else {
    $include = "$Sdk\include"
    $flags = @('/nologo', '/Zs', '/std:c++20', '/EHsc', '/MD', '/O2', '/DNDEBUG', '/utf-8', '/wd4996', "/I$include", "/external:I$Sdk\third-party\include", '/external:W0', "/FI$include\cascadenative\abi_check.h") +
        @([regex]::Match([IO.File]::ReadAllText("$Sdk\share\opencascade\CascadeNativeSdk.cmake"), 'IN ITEMS ([^)]+)\)').Groups[1].Value -split '\s+' | ForEach-Object { "/D$_" })
    $names = [string[]]@(@(Get-ChildItem -LiteralPath $include -File | Where-Object Extension -in '.hxx', '.h' | ForEach-Object Name) + @(Get-ChildItem -LiteralPath "$include\cascadenative" -File | ForEach-Object { "cascadenative/$($_.Name)" }))
    [Array]::Sort($names, [StringComparer]::Ordinal)
    # One .cpp per header; the compiler gets them in groups, one process for each group.
    $number = 0; $files = @{}
    foreach ($name in $names) { $file = 'h{0:D5}.cpp' -f $number++; $files[$file] = $name; [IO.File]::WriteAllText("$Work\$file", "#include <$name>`n") }
    $groups = @(for ($i = 0; $i -lt $names.Count; $i += 60) { $i })
    $queue = New-Object Collections.Queue (, $groups); $running = @(); $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($queue.Count -or $running) {
        while ($queue.Count -and $running.Count -lt $Parallel) {
            $start = $queue.Dequeue()
            $last = [math]::Min($start + 60, $names.Count) - 1
            [IO.File]::WriteAllLines("$Work\g$start.rsp", [string[]](@($flags | ForEach-Object { "`"$_`"" }) + @($start..$last | ForEach-Object { 'h{0:D5}.cpp' -f $_ })))
            $process = Start-Process cl.exe -ArgumentList "@g$start.rsp" -WorkingDirectory $Work -WindowStyle Hidden -PassThru -RedirectStandardOutput "$Work\g$start.txt" -RedirectStandardError "$Work\g$start.err"
            [void]$process.Handle; $running += $process
        }
        Start-Sleep -Milliseconds 100
        $running = @($running | Where-Object { -not $_.HasExited })
    }
    # cl prints the name of each file, then its messages. Every file must have been compiled.
    $reasons = @{}; $seen = 0
    foreach ($start in $groups) {
        $current = $null
        foreach ($line in [IO.File]::ReadAllLines("$Work\g$start.txt")) {
            if ($line -match '^h\d{5}\.cpp$') { $current = $files[$line]; $seen++ }
            elseif ($line -match '\b(?:fatal )?error (C\d+): (.*)$' -and -not $reasons.ContainsKey($current)) {
                $reasons[$current] = if ($Matches[1] -eq 'C1083' -and $Matches[2] -match "'([^']+)': No such file") { "missing-file $($Matches[1])" } elseif ($Matches[1] -eq 'C1189') { "not-for-this-build $($Matches[1])" } else { "not-self-contained $($Matches[1])" }
            }
        }
    }
    if ($seen -ne $names.Count) { throw "$seen of $($names.Count) headers were compiled: the test did not run completely, see $Work" }
    $listFile = "$($pins.ConfigFolder)\header-exceptions.txt"
    $lines = [string[]]@($reasons.Keys | ForEach-Object { "$_ $($reasons[$_])" }); [Array]::Sort($lines, [StringComparer]::Ordinal)
    if ($Update) {
        $head = "# Public headers of OCCT $($pins.OcctVersion) that do not compile alone: defects of OCCT, not changed by CascadeNative.", '# Written by tests/sdk-check.ps1 -Check Headers -Update, then reviewed. <header> <reason> <first error of MSVC>',
            '#   missing-file         includes a file that OCCT 8 does not have or that belongs to a part that is not built', '#   not-self-contained   needs another header before it (its users in OCCT include that one first)', '#   not-for-this-build   stops by itself: for another platform or compiler mode'
        [IO.File]::WriteAllText($listFile, (($head + $lines) -join "`n") + "`n")
    }
    $listed = @{}
    if (Test-Path -LiteralPath $listFile) { foreach ($line in [IO.File]::ReadAllLines($listFile) | Where-Object { $_ -and -not $_.StartsWith('#') }) { $listed[($line -split ' ')[0]] = $line } }
    foreach ($line in $lines) { if ($listed[($line -split ' ')[0]] -cne $line) { $problems += "does not compile and is not listed so: $line" } }
    foreach ($name in $listed.Keys) { if (-not $reasons.ContainsKey($name)) { $problems += "listed, but it compiles or does not exist: $name" } }
    "$($names.Count) headers compiled alone, $($names.Count - $reasons.Count) without error, $($reasons.Count) not: $(($reasons.Values | ForEach-Object { ($_ -split ' ')[0] } | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', '); $([int]$watch.Elapsed.TotalSeconds) s"
}
"$($problems.Count) problems"
$problems | Select-Object -First 40
exit [int]($problems.Count -gt 0)
