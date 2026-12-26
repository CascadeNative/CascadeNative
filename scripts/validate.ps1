<#
.SYNOPSIS
    Builds one configuration of configs/ and validates it in steps; keeps the evidence and stops at the first
    failure.

.DESCRIPTION
    E0  the tools, the files, the self-test, version changes with fake packages, the notices of others, the plan of vcpkg
    E1  FreeType alone, and the names inside it
    E2  OCCT, its names, the ABI proofs against a reference build (-Reference), no path of the build machine in a
        binary, the SDK and its size
    E3  the SDK in another folder: every header alone, every configuration, an independent program; a copy of the
        project has the same inputs
    E4  with another OCCT in the same process: empty files and NetOcc 8.0.1 with the original names
    E5  the candidate packages of -Release and the sources archive, in two fake kits, .NET 8 and .NET 10
    E6  the wrong combinations: two ABI lines, a forced Runtime, a missing file, x86, another SDK; the ABI of the line
        against an earlier version (-Previous)
    E7  the candidate itself: the functions of OCCT, its resources, upgrades and downgrades from every -Previous,
        programs built with an older SDK, the runtime check with faults
    E8  packed again from the extracted sources archive: the same bytes; the archive alone passes E0; the record
        (acceptance.json) and the gate, with forged and incomplete releases

    The files that E5 packs are the files that a release publishes: no step tests a copy of them with another version.
    E4 to E8 use the binaries of E2 only. OCCT is compiled only with -Rebuild: without it, vcpkg may only restore the
    packages that it built before with the same inputs, and the evidence then says "reused".

    What must pass is listed in scripts/common.ps1 ($RequiredChecks). A step starts only if the
    step before it passed with the same build files. This script installs no tool and changes no setting. It
    writes to -Out, by default out\<configuration>\<build>; vcpkg also writes to its own folder,
    in cn\<configuration>-<build> only: two versions of OCCT never share a build folder. Exit code 0:
    every asked step passed.

.PARAMETER Config
    A folder of configs/, for example occt-8.0.2. An unknown name is refused.

.PARAMETER Build
    The name of this build of the configuration: b1, b2... Each build has its own folder and binary cache.

.PARAMETER BuildTrees
    Another build folder for vcpkg (--x-buildtrees-root); beside it, "-packages", its folder of packages. A second
    build in another path shows that no path of the build machine reaches the binaries.

.PARAMETER Rebuild
    Lets vcpkg compile. Without it, E1 and E2 stop when a package is not in the cache of this build.

.PARAMETER BuildFacts
    The evidence folder of the run that compiled these binaries, for a build from before "facts" existed: checked by
    the fingerprint that vcpkg gives to the package, then kept in <out>\facts.

.PARAMETER Previous
    Earlier packages (.nupkg files, or folders of them), Runtime and SDK, the newest first: for E6 and E7. Every
    published version of the line must be there.

.PARAMETER Vcpkg
    The folder of the vcpkg clone, outside the project, at the pinned commit.

.PARAMETER Reference
    An installed build to compare with in E2, with -ReferenceName, its name in the "baselines" of config.json, and
    -ReferenceFlags, its E2-flags.txt. Without it, E2 writes NOT COMPARED.

.PARAMETER Original
    An installed OCCT with the original names (no suffix), for the control of E4: headers, .lib and CMake files. Any
    8.x version is good: the control only shows that the test sees a wrong dependency.

.PARAMETER NetPacks
    A folder with .nupkg files of the .NET packs that a single-file program needs, for the migration test of E7.
    Without it, that one check is "not run": no test downloads anything from nuget.org.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\validate.ps1 -Config occt-8.0.2 -Build b1 -Step E0 -Vcpkg <vcpkg folder>
#>
param(
    [Parameter(Mandatory = $true)][string[]]$Step,
    [Parameter(Mandatory = $true)][string]$Vcpkg,
    [string]$Config,
    [string]$Build = 'b1',
    [string]$BuildTrees,
    [switch]$Rebuild,
    [string]$BuildFacts,
    [string[]]$Previous = @(),
    [string]$Reference,
    [string]$ReferenceName,
    [string]$ReferenceFlags,
    [string]$Original,
    [string]$NetPacks,
    [string]$Out,
    [string]$Release              # E5 to E8: the version of the candidate, for example 8.0.2.1-preview.1
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
# powershell -File gives "a,b" as one text.
$Step = @($Step | ForEach-Object { $_ -split ',' }); $Previous = @($Previous | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
foreach ($name in $Step) { if ($name -notin 'E0', 'E1', 'E2', 'E3', 'E4', 'E5', 'E6', 'E7', 'E8', 'All') { throw "-Step: E0 to E8 or All, not '$name'" } }
# Variables of the user or the computer that would change a build or a test: cleared for this process only,
# never in the user's settings. VCPKG_ROOT is set later to -Vcpkg.
foreach ($name in 'CMAKE_PREFIX_PATH', 'CMAKE_TOOLCHAIN_FILE', 'CMAKE_GENERATOR', 'VCPKG_DEFAULT_BINARY_CACHE', 'VCPKG_BINARY_SOURCES', 'VCPKG_DOWNLOADS',
    'VCPKG_OVERLAY_PORTS', 'VCPKG_OVERLAY_TRIPLETS', 'VCPKG_INSTALLED_DIR', 'VCPKG_FEATURE_FLAGS', 'VCPKG_DEFAULT_TRIPLET', 'VCPKG_DEFAULT_HOST_TRIPLET', 'CASROOT') {
    Remove-Item "Env:\$name" -ErrorAction SilentlyContinue
}
Get-ChildItem Env: | Where-Object Name -like 'CSF_*' | ForEach-Object { Remove-Item "Env:\$($_.Name)" }
$root = $ProjectRoot
$pins = Get-Pins $Config
$Config = $pins.Config
$triplet = $pins.Triplet
$suffix = $pins.Suffix
$count = $pins.Libraries.Count
if ($Build -notmatch '^[a-z0-9-]+$') { throw "-Build must be a short name such as b1: '$Build'" }
if (-not $Out) { $Out = "$root\out\$Config\$Build" }
New-Item -ItemType Directory -Force "$Out\evidence", "$Out\cache" | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
# The evidence of M1 is frozen (read-only, out\archive\m1-evidence.zip): never write into it.
if ($Out.StartsWith("$root\out\m1\", [StringComparison]::OrdinalIgnoreCase) -or $Out -ieq "$root\out\m1") { throw "$Out is the frozen evidence of M1." }
if (Test-Path -LiteralPath $Vcpkg) { $Vcpkg = (Resolve-Path -LiteralPath $Vcpkg).ProviderPath }
# Now, and not after a long build.
if ($Reference -and -not (Test-Path -LiteralPath "$Reference\share\opencascade\vcpkg_abi_info.txt")) { throw "$Reference is not an installed build of OCCT." }
if ($Reference) {
    $Reference = (Resolve-Path -LiteralPath $Reference).ProviderPath
    if (-not $pins.Settings.baselines.$ReferenceName) { throw "-ReferenceName must be one of the baselines of config.json: $($pins.Settings.baselines.PSObject.Properties.Name -join ', ')" }
    if (-not $ReferenceFlags -or -not (Test-Path -LiteralPath $ReferenceFlags)) { throw '-ReferenceFlags must name the E2-flags.txt of the reference build.' }
    $ReferenceFlags = (Resolve-Path -LiteralPath $ReferenceFlags).ProviderPath
}
if ($Original) {
    if (-not (Test-Path -LiteralPath "$Original\share\opencascade\OpenCASCADEConfig.cmake")) { throw "-Original: $Original is not an installed build of OCCT." }
    $Original = (Resolve-Path -LiteralPath $Original).ProviderPath
}
$evidence = "$Out\evidence"
$installed = "$Out\installed"
$vcpkgExe = "$Vcpkg\vcpkg.exe"
# Own folders for each build of each configuration: a build tree of one OCCT is never read for another. Short, and
# without a space: the compiler gets the path in _CL_.
if (-not $BuildTrees) { $BuildTrees = "$Vcpkg\cn\$Config-$Build" }
$packagesRoot = "--x-packages-root=$BuildTrees-packages"
$compile = @(if (-not $Rebuild) { '--only-binarycaching' })
# An own binary cache: no other build is used, and none is changed. The manifest is the one of the configuration.
$cache = "--binarysource=clear;files,$Out\cache,readwrite"
$manifestRoot = "--x-manifest-root=$($pins.ConfigFolder)"
$treesRoot = "--x-buildtrees-root=$BuildTrees"
# The candidate itself is tested. The packages with -test are never published: scripts/publish-check.ps1.
$testVersion = $Release
$nextVersion = "$($pins.OcctVersion).$([int]$pins.Version.Split('.')[3] + 1)-test"
$cnProperties = @("-p:CnSuffix=$suffix", "-p:CnOcct=$($pins.OcctVersion)", "-p:CnVersion=$testVersion")

# What each step proved, for acceptance.json: the ids of $RequiredChecks.
$checks = [ordered]@{}
function Add-Check([string]$Id, [string]$Note) {
    if (-not $RequiredChecks.Contains($Id)) { throw "unknown check $Id" }
    $checks[$Id] = [ordered]@{ result = 'PASSED'; note = $Note }
}
# Nothing was compared, so nothing passed: only for the checks of $FirstReleaseChecks, and only while nothing is published.
function Add-NotApplicable([string]$Id, [string]$Note) {
    if (-not $FirstReleaseChecks.ContainsKey($Id)) { throw "$Id must run" }
    $checks[$Id] = [ordered]@{ result = 'NOT APPLICABLE'; note = $Note }
}
function Assert-Release {
    if ($Release -notmatch "^$([regex]::Escape($pins.Version))(-(preview|rc)\.\d+)?$") { throw "this step needs -Release $($pins.Version), $($pins.Version)-preview.N or $($pins.Version)-rc.N; it is '$Release'" }
}

# The earlier packages of -Previous: version, Runtime, SDK. A version with a record must be the recorded files.
function Get-Previous {
    $versions = [ordered]@{}
    foreach ($file in $Previous | ForEach-Object { if (Test-Path -LiteralPath $_ -PathType Container) { Get-ChildItem -LiteralPath $_ -Filter 'CascadeNative.*.nupkg' } else { Get-Item -LiteralPath $_ } }) {
        $match = [regex]::Match($file.Name, '^CascadeNative\.(Runtime|SDK)\.win-x64\.(\d+\.\d+\.\d+\.\d+(?:-.+)?)\.nupkg$')
        if (-not $match.Success) { throw "-Previous: not a package of CascadeNative: $($file.Name)" }
        $version = $match.Groups[2].Value
        $record = "$root\releases\$version\release.json"
        if (Test-Path -LiteralPath $record) {
            $listed = @((Get-Content -LiteralPath $record -Raw | ConvertFrom-Json).files | Where-Object name -eq $file.Name)[0]
            if (-not $listed -or $listed.sha256 -ne (Get-FileSha256 $file.FullName)) { throw "-Previous: $($file.Name) is not the file of releases/$version/release.json" }
        }
        if (-not $versions.Contains($version)) { $versions[$version] = @{ Version = $version } }
        $versions[$version][$match.Groups[1].Value] = $file.FullName
    }
    foreach ($record in Get-PublishedReleases $Release) {
        if (-not $versions.Contains($record.version)) { throw "-Previous must have $($record.version): it is published" }
    }
    @($versions.Values)
}

# Several scripts at the same time, each in its own process, with its output in the evidence.
function Start-Job2([string]$Log, [string]$Script, [string[]]$Arguments) {
    $quoted = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Script`"") + @($Arguments | ForEach-Object { "`"$_`"" })
    $process = Start-Process -FilePath (Get-Process -Id $PID).Path -WindowStyle Hidden -PassThru -ArgumentList $quoted -RedirectStandardOutput "$evidence\$Log" -RedirectStandardError "$evidence\$Log.err"
    [void]$process.Handle
    @{ Log = $Log; Process = $process }
}
function Wait-Job2([hashtable[]]$Jobs) {
    $problems = @()
    foreach ($job in $Jobs) {
        $job.Process.WaitForExit()
        $errors = [IO.File]::ReadAllText("$evidence\$($job.Log).err"); Remove-Item -LiteralPath "$evidence\$($job.Log).err"
        [IO.File]::AppendAllText("$evidence\$($job.Log)", "$errors`r`nexit code $($job.Process.ExitCode)`r`n")
        "$($job.Log): exit code $($job.Process.ExitCode); $(@(Get-Content -LiteralPath "$evidence\$($job.Log)" | Where-Object { $_ -match '\d+ (checks|tests|problems|headers)' })[-1])"
        if ($job.Process.ExitCode -ne 0) { $problems += $job.Log }
    }
    if ($problems) { throw "failed: see $($problems -join ', ')" }
}

# === Helpers =====================================================================================

function Write-Evidence([string]$Log, [string[]]$Lines) {
    [IO.File]::WriteAllLines("$evidence\$Log", [string[]]@($Lines))
    $Lines
}

# Runs a command, shows and keeps all its output, and stops if it fails.
function Invoke-Logged([string]$Log, [scriptblock]$Command) {
    $ErrorActionPreference = 'Continue'   # a program may write to its error stream without failing
    $writer = New-Object IO.StreamWriter "$evidence\$Log"
    $writer.AutoFlush = $true
    $problem = $null
    try {
        $writer.WriteLine("> $("$Command".Trim())")
        $global:LASTEXITCODE = 0
        & $Command 2>&1 | ForEach-Object {
            if ($_ -is [Management.Automation.ErrorRecord] -and $_.FullyQualifiedErrorId -notlike 'NativeCommandError*') { $problem = "$_" }
            $writer.WriteLine("$_"); "$_"
        }
    }
    finally { $writer.Dispose() }
    if ($LASTEXITCODE -ne 0) { throw "exit code $LASTEXITCODE, see $Log" }
    if ($problem) { throw "$problem, see $Log" }
}

function Reset-Folder([string]$Path) {
    if (-not $Path.StartsWith("$Out\")) { throw "$Path is not in $Out." }
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
}

function Assert-Equal([string]$Name, [string]$Expected, [string]$Found) {
    if ($Expected -ne $Found) { throw "$Name is '$Found', expected '$Expected'" }
}

# === E0: nothing of OCCT is compiled =============================================================

function Test-Tools {
    $read = { param($body) try { "$(& $body)".Trim() } catch { "NOT AVAILABLE: $($_.Exception.Message)" } }
    $toolset = & $read { & "$PSScriptRoot\enter-msvc.ps1" -Config $Config; $env:VCToolsVersion }
    # A developer environment can point VCPKG_ROOT to the copy inside Visual Studio: always set it here.
    $env:VCPKG_ROOT = $Vcpkg
    $git = { param([string[]]$arguments) "$(& git --no-optional-locks -C $Vcpkg @arguments)" }
    $rows = @(
        # rule, name, expected, found
        , @('stop', 'MSVC toolset', $pins.MsvcToolset, $toolset)
        , @('stop', 'Windows SDK', $pins.WindowsSdk, "$env:WindowsSDKVersion".TrimEnd('\'))
        , @('stop', 'vcpkg commit', $pins.VcpkgCommit, (& $read { & $git 'rev-parse', 'HEAD' }))
        , @('stop', 'vcpkg is a full clone', 'false', (& $read { & $git 'rev-parse', '--is-shallow-repository' }))
        , @('stop', 'vcpkg changed files', '', (& $read { & $git 'status', '--short', '--untracked-files=no' }))
        , @('stop', 'vcpkg tool', (& $read { [regex]::Match([IO.File]::ReadAllText("$Vcpkg\scripts\vcpkg-tool-metadata.txt"), 'VCPKG_TOOL_RELEASE_TAG=(\S+)').Groups[1].Value }),
            (& $read { [regex]::Match("$(& $vcpkgExe version)", 'version (\d{4}-\d{2}-\d{2})').Groups[1].Value }))
        # These variables change OCCT or the compiler options without a trace.
        , @('stop', 'dangerous variables', '', (@(Get-ChildItem env: | Where-Object Name -Match '^(CSF_|MMGT_|CASROOT|CL$|_CL_$|LINK$|_LINK_$|CFLAGS|CXXFLAGS|CPPFLAGS|LDFLAGS|CMAKE_|VCPKG_(OVERLAY|DEFAULT|KEEP|FORCE|FEATURE|INSTALLED))' | ForEach-Object Name) -join ' '))
        , @('report', 'cl.exe', '19.52.37032.0', (& $read { (Get-Item (Get-Command cl).Source).VersionInfo.FileVersion }))
        , @('report', 'CMake', '4.3.1', (& $read { (cmake --version)[0] -replace '^cmake version ' }))
        , @('report', 'Ninja', '1.13.2', (& $read { ninja --version }))
        , @('report', 'VC++ runtime (14.52 or newer)', '', (& $read { (Get-Item "$env:SystemRoot\System32\vcruntime140.dll").VersionInfo.FileVersion }))
        , @('report', 'PowerShell', '', "$($PSVersionTable.PSVersion)")
        , @('report', 'git', '', (& $read { git --version }))
        , @('report', 'long paths (1 is best)', '', (& $read { Get-ItemPropertyValue 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' LongPathsEnabled }))
        , @('report', 'free disk space', '', "$([math]::Round((Get-Item $Out).PSDrive.Free / 1GB)) GB")
    )
    $wrong = @($rows | Where-Object { $_[0] -eq 'stop' -and $_[2] -ne $_[3] } | ForEach-Object { $_[1] })
    Write-Evidence 'E0-tools.txt' (@('{0,-7} {1,-30} {2,-42} {3}' -f 'rule', 'tool', 'expected', 'found') + @($rows | ForEach-Object { '{0,-7} {1,-30} {2,-42} {3}' -f $_[0], $_[1], $_[2], $_[3] }))
    if ($wrong) { throw "not as expected: $($wrong -join ', '). See E0-tools.txt" }
}

function Test-Files {
    if (-not (Test-Path -LiteralPath "$root\MANIFEST.sha256")) { throw 'no MANIFEST.sha256: this folder is not a complete copy of the project' }
    $changed = @(foreach ($line in Get-Content -LiteralPath "$root\MANIFEST.sha256") {
        $hash, $file = $line -split '  ', 2
        if (-not (Test-Path -LiteralPath "$root\$file")) { "missing: $file" } elseif ((Get-FileSha256 "$root\$file") -ne $hash) { "changed: $file" }
    })
    Write-Evidence 'E0-files.txt' $(if ($changed) { @('Different from MANIFEST.sha256:') + $changed } else { 'Every file is the one of MANIFEST.sha256.' })
}

function Test-Plan {
    # An empty install folder: the plan is the whole build, even when the build of this folder exists already.
    Reset-Folder "$Out\plan"
    Invoke-Logged 'E0-plan.txt' { & $vcpkgExe install --dry-run --triplet $triplet $manifestRoot $treesRoot $packagesRoot "--x-install-root=$Out\plan" $cache }
    $plan = @(Get-Content "$evidence\E0-plan.txt" | ForEach-Object {
        if ($_ -match '^\s+(?:\*\s+)?([a-z0-9-]+)(?:\[[^\]]*\])?:([a-z0-9-]+)@(\S+)') { "$($Matches[1])@$($Matches[3]) $($Matches[2])" }
    })
    $expected = "draco@$($pins.Draco) $triplet", "freetype@$($pins.Freetype) $triplet", "opencascade@$($pins.OcctVersion) $triplet", "rapidjson@$($pins.Rapidjson) $triplet"
    # The tool ports of vcpkg are small CMake scripts for the host.
    $libraries = @($plan | Where-Object { $_ -notmatch '^vcpkg-cmake(-config|-get-vars)?@' } | Sort-Object)
    Assert-Equal 'the plan of vcpkg' ($expected -join ', ') ($libraries -join ', ')
}

function Invoke-E0 {
    Test-Tools
    Test-Files
    foreach ($name in 'self-test', 'migration-fake', 'origins', 'nv') { Reset-Folder "$Out\$name" }
    # The first run of a configuration: its source archives are not here yet. Downloaded, nothing is compiled.
    if (@((Get-SourceArchives $pins $Vcpkg).Values | Where-Object { -not $_.File })) {
        Invoke-Logged 'E0-download.txt' { & $vcpkgExe install --only-downloads --triplet $triplet $manifestRoot $treesRoot $packagesRoot "--x-install-root=$Out\plan" '--binarysource=clear' }
    }
    # Fast, and at the same time: nothing of them uses the computer alone for a measurement.
    Wait-Job2 @(
        (Start-Job2 'E0-self-test.txt' "$root\tests\self-test.ps1" @('-Config', $Config, '-Work', "$Out\self-test")),
        (Start-Job2 'E0-migration-fake.txt' "$root\tests\migration.ps1" @('-Work', "$Out\migration-fake", '-Parallel', '6', '-Report', "$evidence\E0-migration-fake.json")),
        (Start-Job2 'E0-origins.txt' "$root\tests\origin-check.ps1" @('-Config', $Config, '-Vcpkg', $Vcpkg, '-Work', "$Out\origins")),
        (Start-Job2 'E0-new-version.txt' "$root\tests\new-version.ps1" @('-Config', $Config, '-Work', "$Out\nv"))
    )
    Test-Plan
    Add-Check 'E0.self-test' 'E0-self-test.txt'
    Add-Check 'E0.migration-fake' 'E0-migration-fake.txt'
    Add-Check 'E0.new-version' 'E0-new-version.txt; the second configuration is simulated, no other OCCT was compiled'
    Add-Check 'E0.origins' 'E0-origins.txt'
}

# === E1: FreeType alone. Its small build tries the renaming and the records of vcpkg before OCCT ==

function Invoke-E1 {
    $tree = "$Out\freetype\$triplet"
    Reset-Folder "$Out\freetype"   # without a manifest, vcpkg keeps an installed port even if its files changed
    Invoke-Logged 'E1-build.txt' { & $vcpkgExe install "freetype[core]:$triplet" --classic "--overlay-triplets=$($pins.ConfigFolder)\triplets" $treesRoot $packagesRoot "--x-install-root=$Out\freetype" @compile $cache }
    Invoke-Logged 'E1-names.txt' { & "$PSScriptRoot\verify.ps1" -Check Names -Bin "$tree\bin" -Lib "$tree\lib" -Suffix $suffix -Expected 'freetype' }
    Assert-Equal 'FreeType' $pins.Freetype (Get-PortVersion $tree 'freetype')
    $abi = (Get-AbiInfo $tree 'freetype')['triplet_abi']
    if ("$abi".Split('-').Count -ne 3) { throw "triplet_abi has another form than expected: '$abi'. scripts/common.ps1 must be adapted before E2." }
    Write-Evidence 'E1-sha256.txt' "$(Get-FileSha256 "$tree\bin\freetype$($pins.Suffix).dll")  freetype$($pins.Suffix).dll"
    Add-Check 'E1.freetype' "FreeType $($pins.Freetype)"
}

# === E2: OCCT ====================================================================================

# What the compilation really used: its CMakeCache.txt and command lines, kept in <out>\facts under the fingerprint
# that vcpkg gives to the package. Taken from the build tree only when this run compiled OCCT; a build tree that was
# there before proves nothing about a package that came from the cache.
function Save-BuildFacts([string]$Tree) {
    $abi = Get-FileSha256 "$Tree\share\opencascade\vcpkg_abi_info.txt"
    $facts = "$Out\facts\$abi"
    $compiled = [bool](Select-String -LiteralPath "$evidence\E2-build.txt" -Pattern 'Building opencascade' -Quiet)
    if ($compiled) {
        $build = "$BuildTrees\opencascade\$triplet-rel"
        Reset-Folder $facts; New-Item -ItemType Directory $facts | Out-Null
        Copy-Item -LiteralPath "$build\CMakeCache.txt" $facts
        [IO.File]::WriteAllLines("$facts\flags.txt", [string[]]@([IO.File]::ReadAllLines("$build\build.ninja") -match '^  (DEFINES|FLAGS|LINK_FLAGS) = ' | Sort-Object -Unique))
        Copy-Item -LiteralPath "$evidence\E2-build.txt" "$facts\build.txt"
        [IO.File]::WriteAllText("$facts\origin.txt", "compiled $(Get-Date -Format s) by scripts/validate.ps1, step E2, build $Config-$Build`n")
    }
    elseif (-not (Test-Path -LiteralPath $facts)) {
        if (-not $BuildFacts) { throw "OCCT came from the cache and $facts does not exist: nothing says how it was compiled. Give -BuildFacts, the evidence of that run, or build again with -Rebuild and another -Build" }
        if ((Get-FileSha256 "$BuildFacts\E2-abi-opencascade.txt") -ne $abi) { throw "$BuildFacts is the evidence of another package of OCCT" }
        if (-not (Select-String -LiteralPath "$BuildFacts\E2-build.txt" -Pattern 'Building opencascade' -Quiet)) { throw "$BuildFacts is not the evidence of a compilation" }
        New-Item -ItemType Directory $facts | Out-Null
        Copy-Item -LiteralPath "$BuildFacts\E2-CMakeCache.txt" "$facts\CMakeCache.txt"
        Copy-Item -LiteralPath "$BuildFacts\E2-flags.txt" "$facts\flags.txt"
        Copy-Item -LiteralPath "$BuildFacts\E2-build.txt" "$facts\build.txt"
        [IO.File]::WriteAllText("$facts\origin.txt", "compiled $((Get-Item -LiteralPath "$BuildFacts\E2-build.txt").LastWriteTime.ToString('s')), from the evidence folder $(Split-Path $BuildFacts -Leaf)`n")
    }
    Copy-Item -LiteralPath "$facts\CMakeCache.txt" "$evidence\E2-CMakeCache.txt"
    Copy-Item -LiteralPath "$facts\flags.txt" "$evidence\E2-flags.txt"
    Copy-Item -LiteralPath "$facts\build.txt" "$evidence\E2-compilation.txt"
    $origin = [IO.File]::ReadAllText("$facts\origin.txt").Trim()
    Write-Evidence 'E2-origin.txt' @($(if ($compiled) { 'COMPILED IN THIS RUN' } else { 'REUSED EXISTING BINARIES: nothing was compiled in this run' }), "package fingerprint of vcpkg: $abi", $origin)
}

# The files of sdk.extraHeaders, from the archive that vcpkg compiled (the SHA-512 of the port).
function Expand-SourceFiles {
    $folder = "$Out\source-files"
    Reset-Folder $folder; New-Item -ItemType Directory $folder | Out-Null
    if (-not $pins.ExtraHeaders) { return $folder }
    $archive = (Get-SourceArchives $pins $Vcpkg)['occt'].File
    if (-not $archive) { throw "no archive of OCCT with the SHA-512 of the port in $Vcpkg\downloads" }
    foreach ($path in $pins.ExtraHeaders) {
        & "$env:SystemRoot\System32\tar.exe" -xzf $archive -C $folder "*/$path"
        if ($LASTEXITCODE -ne 0) { throw "$path is not in $(Split-Path $archive -Leaf)" }
        Move-Item -LiteralPath @(Get-ChildItem -LiteralPath $folder -Recurse -File -Filter (Split-Path $path -Leaf))[0].FullName "$folder\$(Split-Path $path -Leaf)"
    }
    Get-ChildItem -LiteralPath $folder -Directory | Remove-Item -Recurse -Force
    $folder
}

# No path of the build machine and no user name in a shipped binary (the DLLs and the import libraries of the
# SDK): the privacy check of docs/HorsTheCode-Project-Identity-and-Publishing-Standard.md. Searched as ASCII
# and as UTF-16, without case. The evidence names the kind of text, never the text.
function Test-MachinePath([string]$Tree) {
    $patterns = [ordered]@{ 'vcpkg folder' = $Vcpkg; 'build folder' = $BuildTrees; 'project folder' = $root; 'user folder' = $env:USERPROFILE; 'user name' = $env:USERNAME; 'Users folder' = "$(Split-Path $env:USERPROFILE)\" }
    $latin = [Text.Encoding]::GetEncoding(28591)
    $lines = @(); $found = 0
    $shipped = @(Get-ChildItem -LiteralPath "$Tree\bin" -Filter *.dll) + @(Get-ChildItem -LiteralPath "$Tree\lib" -Filter TK*.lib)
    foreach ($file in $shipped | Sort-Object FullName) {
        $bytes = [IO.File]::ReadAllBytes($file.FullName)
        $texts = $latin.GetString($bytes), [Text.Encoding]::Unicode.GetString($bytes), [Text.Encoding]::Unicode.GetString($bytes, 1, $bytes.Length - 1)
        $hits = @(foreach ($kind in $patterns.Keys) {
            foreach ($form in @($patterns[$kind], $patterns[$kind].Replace('\', '/'), $patterns[$kind].Replace('\', '\\')) | Select-Object -Unique) {
                if (@($texts | Where-Object { $_.IndexOf($form, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count) { $kind; break }
            }
        })
        if ($hits) { $found++; $lines += "{0,-40} {1}" -f $file.FullName.Substring($Tree.Length + 1), ($hits -join ', ') }
    }
    $total = $shipped.Count
    Write-Evidence 'E2-machine-paths.txt' (@("$total binaries searched, $found with a path of this computer or the user name") + $lines) | Out-Null
    if ($found) { throw "$found binaries contain a path of this computer, see E2-machine-paths.txt" }
}

function Invoke-E2 {
    $tree = "$installed\$triplet"
    Invoke-Logged 'E2-build.txt' { & $vcpkgExe install --triplet $triplet $manifestRoot $treesRoot $packagesRoot "--x-install-root=$installed" @compile $cache }
    # An installed tree of an earlier run is complete already, and vcpkg then builds nothing: that is "reused" too.
    Save-BuildFacts $tree
    Copy-Item "$tree\share\opencascade\vcpkg_abi_info.txt" "$evidence\E2-abi-opencascade.txt"
    Copy-Item "$tree\share\freetype\vcpkg_abi_info.txt" "$evidence\E2-abi-freetype.txt"
    Copy-Item "$tree\share\draco\vcpkg_abi_info.txt" "$evidence\E2-abi-draco.txt"

    $tools = Get-BuildTools "$evidence\E2-CMakeCache.txt"
    Write-Evidence 'E2-tools.txt' ($tools | Format-List | Out-String).Trim()
    Assert-Equal 'the MSVC toolset of the build' $pins.MsvcToolset $tools.MsvcToolset
    Assert-Equal 'the Windows SDK of the build' $pins.WindowsSdk $tools.WindowsSdk

    Invoke-Logged 'E2-names.txt' { & "$PSScriptRoot\verify.ps1" -Check Names -Bin "$tree\bin" -Lib "$tree\lib" -Suffix $suffix -Expected $pins.Libraries -Static $pins.StaticLibraries }
    Add-Check 'E2.names' "$count DLLs"
    Test-MachinePath $tree
    Add-Check 'E2.machine-paths' 'E2-machine-paths.txt'

    if (-not $Reference) { Write-Evidence 'E2-reference.txt' 'NOT COMPARED: no -Reference' }
    else {
    $compare = @{ Check = 'Compare'; Candidate = $tree; Suffix = $suffix; Reference = $Reference; CandidateNinja = "$evidence\E2-flags.txt" }
    $name = $ReferenceName
    $compare.ReferenceNinja = $ReferenceFlags
    $compare.AddedHeaders = @($pins.Settings.baselines.$name.addedHeaders)
    $compare.AddedMacros = @($pins.Settings.baselines.$name.addedMacros)
    # Draco, linked into TKDEGLTF, uses one more API set of the Windows Universal CRT.
    $compare.AddedImports = @($pins.Settings.baselines.$name.addedImports)
    Write-Evidence 'E2-reference.txt' @("reference $name", $compare.Reference, "flags $ReferenceFlags", "accepted new headers: $($compare.AddedHeaders -join ' ')", "accepted new macros: $($compare.AddedMacros -join ' ')", "accepted new imports: $($compare.AddedImports -join ' ')") | Out-Null
    Invoke-Logged 'E2-compare.txt' { & "$PSScriptRoot\verify.ps1" @compare }
    }

    Reset-Folder "$Out\stage"
    $sourceFiles = Expand-SourceFiles
    Invoke-Logged 'E2-stage.txt' { & "$PSScriptRoot\build.ps1" -StageOnly -Config $Config -From $tree -CMakeCache "$evidence\E2-CMakeCache.txt" -To "$Out\stage" -BuildId "$Config-$Build" -SourceFiles $sourceFiles }
    Copy-Item "$Out\stage\sdk\cascadenative.manifest.json" "$evidence\E2-manifest.json"
    # The abiKey of the line: frozen in config.json by the first build that is published. Never forced.
    $key = (Get-Content "$Out\stage\sdk\cascadenative.manifest.json" -Raw | ConvertFrom-Json).abi.key
    $frozen = $pins.Settings.abiKey
    Write-Evidence 'E2-abikey.txt' @("abiKey of this build: $key", "abiKey of config.json: $(if ($frozen) { $frozen } else { 'not frozen yet' })") | Out-Null
    if ($frozen -and $frozen -ne $key) { throw "the abiKey $key is not the one of the line in config.json, $frozen : its inputs changed. Compare it with the last version of the line (verify.ps1 -Check Abi) before you write a new key" }
    if ($frozen) { Add-Check 'E2.abi-key' $key }
    Write-Evidence 'E2-dll-sha256.txt' @(Get-ChildItem "$Out\stage\runtime\*.dll" | ForEach-Object { "$(Get-FileSha256 $_.FullName)  $($_.Name)" })

    # The zip files are only a measure of the size, not packages.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Write-Evidence 'E2-sizes.txt' @(foreach ($part in 'sdk', 'runtime') {
        Remove-Item "$Out\$part.zip" -ErrorAction SilentlyContinue
        [IO.Compression.ZipFile]::CreateFromDirectory("$Out\stage\$part", "$Out\$part.zip")
        $files = Get-ChildItem "$Out\stage\$part" -Recurse -File
        '{0,-8} {1} files, {2:N0} bytes, zip {3:N0} bytes' -f $part, $files.Count, ($files | Measure-Object Length -Sum).Sum, (Get-Item "$Out\$part.zip").Length
    })
    if (-not $frozen) { throw "the first build of the line $($pins.Settings.abiLine) is complete, and its abiKey is not frozen. Review E2-manifest.json (abi) and E2-names.txt, write `"abiKey`": `"$key`" into configs/$Config/config.json, then start again with E0. OCCT is not compiled again. docs/ADDING-OCCT-VERSION.md, 'The abiKey of a new line'" }
}

# === E3: an independent user of the SDK ==========================================================

# The folders that a test hides, so that an old path cannot help it. After an interruption, all come back.
$hideable = "$Out\installed", "$Out\stage", "$Out\moved sdk", "$Out\dotnet", "$Out\nuget"
# A folder that another process still reads cannot be renamed: the error stops the step.
function Hide-Build([string[]]$Paths) { foreach ($path in $Paths) { Rename-Item -LiteralPath $path "$(Split-Path $path -Leaf)-hidden" } }
function Show-Build { foreach ($path in $hideable) { if (Test-Path -LiteralPath "$path-hidden") { Rename-Item -LiteralPath "$path-hidden" (Split-Path $path -Leaf) } } }

function Test-MovedSdk([string]$Sdk) {
    # Every header alone, and every configuration: the longest part of this step.
    foreach ($name in 'headers', 'configurations') { Reset-Folder "$Out\sdk-$name" }
    Wait-Job2 @(
        (Start-Job2 'E3-headers.txt' "$root\tests\sdk-check.ps1" @('-Check', 'Headers', '-Sdk', $Sdk, '-Work', "$Out\sdk-headers", '-Config', $Config)),
        (Start-Job2 'E3-configurations.txt' "$root\tests\sdk-check.ps1" @('-Check', 'Configurations', '-Sdk', $Sdk, '-Work', "$Out\sdk-configurations", '-Config', $Config))
    )
    Add-Check 'E3.headers' 'E3-headers.txt'
    Add-Check 'E3.configurations' 'E3-configurations.txt'

    # No path of this computer in a text file of the SDK.
    $machinePaths = $root, $Vcpkg, $Out | ForEach-Object { $_; $_.Replace('\', '/'); $_.Replace('\', '\\') }
    $found = @(Get-ChildItem -LiteralPath $Sdk -Recurse -File | Where-Object Extension -notin '.dll', '.lib' | Select-String -SimpleMatch -List -Pattern $machinePaths | ForEach-Object { "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" })
    Write-Evidence 'E3-paths.txt' $(if ($found) { $found } else { 'No path of this computer in the SDK.' })
    if ($found) { throw "$($found.Count) files of the SDK have a path of this computer, see E3-paths.txt" }

    Invoke-Logged 'E3-load.txt' { & "$root\tests\load-check.ps1" -Bin "$Sdk\bin" -Suffix $pins.Suffix -Version $pins.OcctVersion }

    Invoke-Logged 'E3-configure.txt' { cmake -S "$root\tests\sdk-consumer" -B "$Out\consumer" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$Sdk" "-DCN_SUFFIX:STRING=$suffix", "-DCN_OCCT_VERSION=$($pins.OcctVersion)" }
    $package = [regex]::Match([IO.File]::ReadAllText("$Out\consumer\CMakeCache.txt"), '(?m)^OpenCASCADE_DIR:PATH=([^\r\n]*)').Groups[1].Value
    Assert-Equal 'the OCCT package that CMake found' "$Sdk\share\opencascade" $package.Replace('/', '\')
    Invoke-Logged 'E3-build.txt' { cmake --build "$Out\consumer" --verbose }

    $env:PATH = "$env:SystemRoot\System32"
    Invoke-Logged 'E3-run.txt' { & "$Out\consumer\sdk-consumer.exe" "$evidence\E3-report.json" }

    # The files that the process really used are the files of the manifest.
    $files = (Get-Content "$Sdk\cascadenative.manifest.json" -Raw | ConvertFrom-Json).files
    foreach ($module in (Get-Content "$evidence\E3-report.json" -Raw -Encoding UTF8 | ConvertFrom-Json).modules) {
        Assert-Equal "the SHA-256 of $($module.name)" ($files | Where-Object name -eq $module.name).sha256 $module.sha256
    }
    Add-Check 'E3.sdk-moved' 'E3-run.txt'
}

function Test-PortableCopy {
    $copy = "$Out\portable copy"
    Reset-Folder $copy; Reset-Folder "$Out\portable-installed"
    robocopy $root $copy /E /XD "$root\out" "$root\.git" $Out /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed with $LASTEXITCODE" }
    Push-Location -LiteralPath $copy
    # vcpkg finds a cached build by the fingerprint of all its inputs, and here it may not compile: a success
    # proves that the copy has the same inputs.
    try { Invoke-Logged 'E3-portable.txt' { & $vcpkgExe install --triplet $triplet "--x-manifest-root=$copy\configs\$Config" $treesRoot $packagesRoot "--x-install-root=$Out\portable-installed" --only-binarycaching $cache } }
    finally { Pop-Location }
}

function Invoke-E3 {
    $sdk = "$Out\moved sdk"
    Reset-Folder $sdk; Reset-Folder "$Out\consumer"
    Copy-Item -LiteralPath "$Out\stage\sdk" $sdk -Recurse
    $savedPath = $env:PATH
    try {
        # Hidden, so that an old path in the SDK cannot help the test.
        Hide-Build "$Out\installed", "$Out\stage"
        Test-MovedSdk $sdk
    }
    finally { $env:PATH = $savedPath; Show-Build }
    Test-PortableCopy
}

# === E4 to E6: the binaries of E2 only, never a new build of OCCT =================================

$std = "$Out\standard\runtimes\win-x64\native"
# docs/TEST-AND-ACCEPTANCE.md, section 2.4: another OCCT, 8.0.1, with the original names.
$netOcc = @{
    File   = 'NetOcc.runtime.win-x64.8.0.1.1.nupkg'
    Url    = 'https://api.nuget.org/v3-flatcontainer/netocc.runtime.win-x64/8.0.1.1/netocc.runtime.win-x64.8.0.1.1.nupkg'
    Sha256 = 'f9d7a2f863160a0b6d57384cf3950f2e788622fe2cbcc1ee90382df50d6e0dd1'
    Files  = 69
}

function Get-E2Table {
    $table = @{}
    foreach ($line in Get-Content -LiteralPath "$evidence\E2-dll-sha256.txt") { $hash, $name = $line -split '  ', 2; $table[$name] = $hash }
    $table
}

# The *<suffix>.dll files of a folder are the files of E2, byte for byte: no file of an earlier try.
function Assert-Stage([string]$Folder = "$Out\stage\runtime") {
    $expected = Get-E2Table
    $files = @(Get-ChildItem -LiteralPath $Folder -Filter "*$($pins.Suffix).dll")
    $wrong = @($files | Where-Object { $expected[$_.Name] -ne (Get-FileSha256 $_.FullName) } | ForEach-Object Name)
    if ($files.Count -ne $expected.Count -or $wrong) { throw "$Folder does not have the $($expected.Count) DLLs of E2-dll-sha256.txt: $($files.Count) files, different: $wrong" }
}

function Read-Report([string]$Name) { Get-Content -LiteralPath "$evidence\$Name" -Raw -Encoding UTF8 | ConvertFrom-Json }
function Get-Check($Report, [string]$Name) { @($Report.checks | Where-Object name -eq $Name)[0] }

# A new process, PATH only System32, no window. Keeps the command, the output and the exit code.
function Invoke-Clean([string]$Log, [string]$Program, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $saved = $env:PATH; $env:PATH = "$env:SystemRoot\System32"
    try { $output = @(& $Program @Arguments 2>&1 | ForEach-Object { "$_" }); $code = $LASTEXITCODE }
    finally { $env:PATH = $saved }
    [IO.File]::WriteAllLines("$evidence\$Log", [string[]](@("> `"$Program`" $($Arguments -join ' ')", "PATH=$env:SystemRoot\System32") + $output + "exit code $code"))
    $output | Out-Host
    $code
}

# Runs a command that must fail, or not: the exit code and the reason must be the expected ones.
function Invoke-Expecting([string]$Log, [bool]$Success, [string[]]$Texts, [scriptblock]$Command) {
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = 0
    $output = @(try { & $Command 2>&1 | ForEach-Object { "$_" } } catch { "EXCEPTION: $_" })
    $code = if ($output -match '^EXCEPTION: ') { 1 } else { $LASTEXITCODE }
    [IO.File]::AppendAllLines("$evidence\$Log", [string[]](@("> $("$Command".Trim())") + $output + "exit code $code", ''))
    if ($Success -ne ($code -eq 0)) { throw "$Log : exit code $code, expected $(if ($Success) { 'success' } else { 'a failure' })" }
    $text = $output -join "`n"
    foreach ($expected in $Texts) { if (-not $text.Contains($expected)) { throw "$Log : '$expected' is not in the output: it failed for another reason" } }
}

# The results of a reference report, value for value; the program may have more checks.
function Assert-SameAs([string]$Reference, $Report, [string]$What, [string[]]$Skip = @('modules')) {
    foreach ($check in (Read-Report $Reference).checks | Where-Object { $Skip -notcontains $_.name }) {
        $found = Get-Check $Report $check.name
        if (-not $found -or -not $found.passed -or $found.detail -cne $check.detail) { throw "$What : $($check.name) is '$($found.detail)', in $Reference '$($check.detail)'" }
    }
}

# Every *-cn802.dll in the process is a file of E2 and comes from the one expected folder.
function Assert-Modules($Report, [string]$What, [string]$Folder) {
    $expected = Get-E2Table
    $ours = @($Report.modules | Where-Object name -like "*$($pins.Suffix).dll")
    if ($ours.Count -eq 0) { throw "$What : no $($pins.Suffix) module in the process" }
    foreach ($module in $ours) {
        if ($expected[$module.name] -ne $module.sha256) { throw "$What : $($module.path) is not the file of E2" }
        if ((Split-Path $module.path) -ne $Folder) { throw "$What : $($module.name) comes from $($module.path), not from $Folder" }
    }
}

# --- E4 -------------------------------------------------------------------------------------------

function Invoke-E4 {
    Assert-Stage
    if (-not $Original) { throw 'E4 needs -Original, an installed OCCT with the original names, for its control' }

    $file = "$Out\$($netOcc.File)"
    if (-not (Test-Path -LiteralPath $file)) { Invoke-Logged 'E4-standard-download.txt' { curl.exe -fsSL -o $file $netOcc.Url } }
    Write-Evidence 'E4-standard-sha256.txt' "$(Get-FileSha256 $file)  $($netOcc.File)" | Out-Null
    Assert-Equal "the SHA-256 of $($netOcc.File)" $netOcc.Sha256 (Get-FileSha256 $file)
    Reset-Folder "$Out\standard"
    # .NET unpacks it: a tar.exe found on PATH may be another program.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($file, "$Out\standard")
    Assert-Equal 'the files of the standard OCCT' $netOcc.Files @(Get-ChildItem -LiteralPath $std -File).Count

    Reset-Folder "$Out\modules"; Reset-Folder "$Out\modules-ref"; Reset-Folder "$Out\consumer-e4"
    # The program of E3 with its options --preload and --postload, built again with the SDK of E2.
    Invoke-Logged 'E4-consumer-build.txt' {
        cmake -S "$root\tests\sdk-consumer" -B "$Out\consumer-e4" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$Out\stage\sdk" "-DCN_SUFFIX:STRING=$suffix", "-DCN_OCCT_VERSION=$($pins.OcctVersion)"
        if ($LASTEXITCODE -eq 0) { cmake --build "$Out\consumer-e4" }
    }
    Assert-Stage "$Out\consumer-e4"
    Invoke-Logged 'E4-modules-build.txt' {
        cmake -S "$root\tests\native-modules" -B "$Out\modules" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$Out\stage\sdk" "-DCN_SUFFIX:STRING=$suffix", "-DCN_OCCT_VERSION=$($pins.OcctVersion)"
        if ($LASTEXITCODE -eq 0) { cmake --build "$Out\modules" }
    }
    # Module A again, against an OCCT with the original names.
    $originalVersion = [regex]::Match([IO.File]::ReadAllText("$Original\include\Standard_Version.hxx"), 'OCC_VERSION_COMPLETE\s+"([\d.]+)"').Groups[1].Value
    if (-not $originalVersion) { throw "-Original: no version in $Original\include\Standard_Version.hxx" }
    Invoke-Logged 'E4-control-build.txt' {
        cmake -S "$root\tests\native-modules" -B "$Out\modules-ref" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$Original" '-DCN_SUFFIX:STRING=' "-DCN_OCCT_VERSION=$originalVersion" -DCN_ONLY_A=ON
        if ($LASTEXITCODE -eq 0) { cmake --build "$Out\modules-ref" }
    }
    $kit = "$Out\modules\kit"
    Assert-Stage $kit
    Assert-Equal 'the empty DLLs with the original names' $count @(Get-ChildItem -LiteralPath "$Out\modules\fake" -Filter *.dll).Count
    $moduleHost = "$Out\modules\host\module-host.exe"
    $consumer = "$Out\consumer-e4\sdk-consumer.exe"
    $summary = @()

    # E4.0, the control: the test must see a wrong dependency.
    $code = Invoke-Clean 'E4-control.txt' $moduleHost @("$evidence\E4-control.json", "preload=$std", "a=$Out\modules-ref\kit\cn-kit-a.dll", 'run-a')
    $check = Get-Check (Read-Report 'E4-control.json') 'a tkernel'
    if ($code -eq 0 -or $code -eq 100 -or -not $check -or $check.passed -or $check.detail -notlike "*$std\TKernel.dll") {
        throw "E4.0: the control did not see the wrong dependency (exit code $code, '$($check.detail)'). Correct the test first"
    }
    $summary += "E4.0 control   refused as expected, exit code $code; $($check.detail); $((Get-Check (Read-Report 'E4-control.json') 'a version').detail)"

    # E4.1: empty files with the original names first.
    $code = Invoke-Clean 'E4-fake.txt' $consumer @("$evidence\E4-fake.json", '--preload', "$Out\modules\fake")
    $report = Read-Report 'E4-fake.json'
    Assert-Equal 'E4.1, the exit code' 0 $code
    Assert-SameAs 'E3-report.json' $report 'E4.1'
    Assert-Modules $report 'E4.1' "$Out\consumer-e4"
    $fakes = @($report.modules | Where-Object { (Split-Path $_.path) -eq "$Out\modules\fake" }).Count
    if ($fakes -ne $count) { throw "E4.1: $fakes empty files in the process, expected $count" }
    $summary += "E4.1 fake      passed; $count empty files in the process; $((Get-Check $report 'other').detail)"

    # E4.2: the standard OCCT first.
    $code = Invoke-Clean 'E4-std-first.txt' $consumer @("$evidence\E4-std-first.json", '--preload', $std)
    $report = Read-Report 'E4-std-first.json'
    Assert-Equal 'E4.2, the exit code' 0 $code
    Assert-SameAs 'E3-report.json' $report 'E4.2'
    Assert-Modules $report 'E4.2' "$Out\consumer-e4"
    $other = Get-Check $report 'other'
    if ($other.detail -notlike '*TKernel.dll reports 8.0.1*') { throw "E4.2: the other OCCT is not 8.0.1: $($other.detail)" }
    $summary += "E4.2 first     passed; $((Get-Check $report 'version').detail); $($other.detail)"

    # E4.3: the standard OCCT after a first run, then the same checks again.
    $code = Invoke-Clean 'E4-std-last.txt' $consumer @("$evidence\E4-std-last.json", '--postload', $std)
    $report = Read-Report 'E4-std-last.json'
    Assert-Equal 'E4.3, the exit code' 0 $code
    Assert-SameAs 'E3-report.json' $report 'E4.3'
    Assert-Modules $report 'E4.3' "$Out\consumer-e4"
    $summary += "E4.3 last      passed; $((Get-Check $report 'again').detail); $((Get-Check $report 'other').detail)"

    # E4.4: A, then the standard OCCT, then B, which needs libraries that only now are loaded.
    $code = Invoke-Clean 'E4-std-between.txt' $moduleHost @("$evidence\E4-std-between.json", "a=$kit\cn-kit-a.dll", 'run-a', "preload=$std", "b=$kit\cn-kit-b.dll", 'run-b', 'exchange', 'run-a')
    $report = Read-Report 'E4-std-between.json'
    Assert-Equal 'E4.4, the exit code' 0 $code
    Assert-Modules $report 'E4.4' $kit
    if (-not ($report.modules | Where-Object { $_.path -eq "$std\TKernel.dll" })) { throw 'E4.4: the standard OCCT is not in the process' }
    $summary += "E4.4 between   passed; $((Get-Check $report 'one tkernel').detail); $((Get-Check $report 'exchange').detail)"
    Write-Evidence 'E4-summary.txt' $summary
    Add-Check 'E4.two-occt' 'E4-summary.txt'
}

# --- E5 -------------------------------------------------------------------------------------------

$dotnetFolder = "$Out\dotnet"
$feed = "$Out\feed"
$moved = "$Out\moved $([char]0x79FB)$([char]0x52A8)"   # a space and two Chinese characters; the file stays ASCII
$combinations = foreach ($framework in 'net8.0', 'net10.0') {
    foreach ($rid in '', 'win-x64') { [pscustomobject]@{ Framework = $framework; Rid = $rid; Tag = "$framework$(if ($rid) { '-rid' })" } }
}

# Only for the processes of this script: no telemetry, no server that keeps files open, own caches.
function Enter-Dotnet {
    $env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'; $env:DOTNET_NOLOGO = '1'; $env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = '1'
    $env:MSBUILDDISABLENODEREUSE = '1'; $env:DOTNET_CLI_USE_MSBUILD_SERVER = '0'; $env:UseSharedCompilation = 'false'
    $env:NUGET_PACKAGES = "$Out\nuget"; $env:NUGET_HTTP_CACHE_PATH = "$Out\nuget-http"
    # The MSVC environment sets Platform=x64; MSBuild would take it as a property for every project (NETSDK1032 with win-x86).
    Remove-Item Env:\Platform -ErrorAction SilentlyContinue
}

# Runs dotnet in <out>\dotnet: its global.json and nuget.config apply.
function Invoke-Dotnet([string]$Log, [string[]]$Arguments, [switch]$MayFail) {
    $ErrorActionPreference = 'Continue'
    Push-Location -LiteralPath $dotnetFolder
    # Every build, pack or publish knows the configuration under test: tests/dotnet-consumer/Directory.Build.targets.
    if ($Arguments[0] -in 'build', 'pack', 'publish') { $Arguments = $Arguments + $cnProperties }
    try { $output = @(& dotnet @Arguments 2>&1 | ForEach-Object { "$_" }); $code = $LASTEXITCODE }
    finally { Pop-Location }
    [IO.File]::WriteAllLines("$evidence\$Log", [string[]](@("> dotnet $($Arguments -join ' ')") + $output + "exit code $code"))
    if ($code -ne 0 -and -not $MayFail) { throw "dotnet failed with exit code $code, see $Log" }
    [pscustomobject]@{ Code = $code; Text = $output -join "`n" }
}

function New-Kit([string]$Kit, [string]$Version, [string]$Minimum, [string]$Native) {
    # A new copy for each package: the obj folder of one version must not serve another.
    $copy = "$dotnetFolder\kits\$Kit-$Version"
    Copy-Item -LiteralPath "$dotnetFolder\src" $copy -Recurse
    $arguments = @('pack', "$copy\$Kit\$Kit.csproj", '-c', 'Release', '-o', $feed, "-p:Version=$Version")
    if ($Native) { $arguments += "-p:KitNative=$Native" }
    if ($Minimum) { $arguments += "-p:RuntimeMinimum=$Minimum" }
    Invoke-Dotnet "E5-pack-$Kit-$Version.txt" $arguments | Out-Null
}

# The program in a new folder for each scenario: no file of another scenario can be found.
function Build-App([string]$Name, [string[]]$Properties, [string]$Framework, [string]$Rid, [string]$Verb = 'build', [switch]$MayFail) {
    $copy = "$dotnetFolder\$Name"
    Reset-Folder $copy
    Copy-Item -LiteralPath "$dotnetFolder\src" $copy -Recurse
    $arguments = @($Verb, "$copy\App\App.csproj", '-c', 'Release', '-f', $Framework) + @($Properties | ForEach-Object { "-p:$_" })
    if ($Rid) { $arguments += @('-r', $Rid, '--no-self-contained') }
    $result = Invoke-Dotnet "$Name-$Verb.txt" $arguments -MayFail:$MayFail
    # The folder that MSBuild names: "App -> <folder>\App.dll", and for publish "App -> <folder>\".
    $lines = @($result.Text -split "`n" | ForEach-Object { [regex]::Match($_, '^\s*App -> (.+?)\\(App\.dll)?\s*$') } | Where-Object Success)
    $output = if ($lines) { $lines[-1].Groups[1].Value } else { '' }
    [pscustomobject]@{ Code = $result.Code; Text = $result.Text; Output = $output; Folder = $copy }
}

function Get-OcctFile([string]$Folder) {
    @(Get-ChildItem -LiteralPath $Folder -Recurse -File | Where-Object { $_.Name -like 'TK*.dll' -or $_.Name -like 'freetype*.dll' })
}

# Exactly the files of E2, once, in the one folder where NuGet puts them, and the resources beside them.
function Assert-Output([string]$What, [string]$Output, [string]$Rid) {
    $files = Get-OcctFile $Output
    $folders = @($files | ForEach-Object DirectoryName | Sort-Object -Unique)
    $native = if ($Rid) { $Output } else { "$Output\runtimes\win-x64\native" }
    if ($files.Count -ne $count -or $folders.Count -ne 1 -or $folders[0] -ne $native) { throw "$What : $($files.Count) OCCT files in $($folders -join ', ')" }
    Assert-Stage $native
    Assert-Resources $What $native
    $native
}

# The resources of the manifest, byte for byte, in resources-<line> beside the DLLs.
function Assert-Resources([string]$What, [string]$Folder) {
    $manifest = Get-Content -LiteralPath "$evidence\E2-manifest.json" -Raw | ConvertFrom-Json
    $wrong = @($manifest.resources | Where-Object { $path = Join-Path $Folder $_.path; -not (Test-Path -LiteralPath $path) -or (Get-FileSha256 $path) -ne $_.sha256 } | ForEach-Object path)
    $extra = @(Get-ChildItem -LiteralPath "$Folder\$($manifest.resourceFolder)" -Recurse -File -ErrorAction SilentlyContinue).Count - @($manifest.resources).Count
    if ($wrong -or $extra -ne 0) { throw "$What : the resources in $Folder are not those of the manifest: $($wrong.Count) missing or different ($($wrong | Select-Object -First 3)), $extra extra" }
}

function Assert-NoWarning([string]$What, [string]$Text) {
    $warnings = @($Text -split "`n" | Where-Object { $_ -match 'warning (NU|NETSDK)\d+' } | Sort-Object -Unique)
    if ($warnings) { throw "$What : $($warnings[0])" }
}

function Invoke-App([string]$Name, [string]$Output, [string]$Native) {
    $code = Invoke-Clean "$Name.txt" "$Output\App.exe" @("$evidence\$Name.json")
    if ($code -ne 0) { throw "$Name : exit code $code, see $Name.txt" }
    $report = Read-Report "$Name.json"
    Assert-Modules $report $Name $Native
    $report
}

function Read-ZipText($Zip, [string]$Name) {
    $entry = $Zip.GetEntry($Name)
    if (-not $entry) { return $null }
    $reader = New-Object IO.StreamReader($entry.Open())
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}

# What a package must contain: docs/PACKAGE-DESIGN.md, section 3; T12.
function Test-Package([string]$Path, [string]$Id) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $problems = @()
        $entries = @($zip.Entries)
        $dllFolder = if ($Id -like '*.SDK.*') { 'sdk/bin/' } else { 'runtimes/win-x64/native/' }
        $expected = Get-E2Table
        $dlls = @($entries | Where-Object { $_.FullName -like '*.dll' })
        foreach ($dll in $dlls) {
            if (-not $dll.FullName.StartsWith($dllFolder)) { $problems += "a DLL outside $dllFolder : $($dll.FullName)"; continue }
            $stream = $dll.Open()
            try { $hash = Get-Sha256 ((New-Object IO.BinaryReader($stream)).ReadBytes([int]$dll.Length)) } finally { $stream.Dispose() }
            if ($expected[$dll.Name] -ne $hash) { $problems += "not the file of E2: $($dll.FullName)" }
        }
        if ($dlls.Count -ne $count) { $problems += "$($dlls.Count) DLLs, expected $count" }
        [xml]$nuspec = Read-ZipText $zip "$Id.nuspec"
        $metadata = $nuspec.package.metadata
        if ($metadata.dependencies) { $problems += 'the package has dependencies' }
        $development = "$($metadata.developmentDependency)" -eq 'true'
        if ($development -ne ($Id -like '*.SDK.*')) { $problems += "developmentDependency is '$($metadata.developmentDependency)'" }
        $project = Get-Project
        if ($metadata.authors -cne $project.authors) { $problems += "authors is '$($metadata.authors)', not '$($project.authors)'" }
        if ($metadata.owners) { $problems += 'the package names owners' }
        if (-not "$($metadata.description)".Contains('not an official product of Open CASCADE')) { $problems += 'the description does not say that it is not an official product of Open CASCADE' }
        if ("$($metadata.license.type)" -ne 'file' -or "$($metadata.license.'#text')" -ne 'THIRD-PARTY-NOTICES.md') { $problems += "the license is '$($metadata.license.'#text')', not the file THIRD-PARTY-NOTICES.md" }
        if ("$($metadata.repository.url)" -cne $project.repositoryUrl -or ($project.repositoryUrl -and "$($metadata.repository.type)" -ne 'git')) { $problems += "the repository is '$($metadata.repository.url)', not '$($project.repositoryUrl)'" }
        if ($metadata.repository.commit) { $problems += 'the package names a commit: the public repository has other commits than the one of the validation' }
        if ("$($metadata.projectUrl)" -cne $project.projectUrl) { $problems += "the project URL is '$($metadata.projectUrl)', not '$($project.projectUrl)'" }
        # The resources of the manifest, byte for byte, where NuGet copies them.
        $manifest = Get-Content -LiteralPath "$evidence\E2-manifest.json" -Raw | ConvertFrom-Json
        $resourceRoot = if ($Id -like '*.SDK.*') { 'sdk/' } else { 'resources/' }
        foreach ($resource in $manifest.resources) {
            $entry = $zip.GetEntry("$resourceRoot$($resource.path)")
            if (-not $entry) { $problems += "missing resource: $resourceRoot$($resource.path)"; continue }
            $stream = $entry.Open()
            try { $hash = Get-Sha256 ((New-Object IO.BinaryReader($stream)).ReadBytes([int]$entry.Length)) } finally { $stream.Dispose() }
            if ($hash -ne $resource.sha256) { $problems += "not the resource of E2: $($entry.FullName)" }
        }
        $resourceCount = @($entries | Where-Object { $_.FullName.StartsWith("$resourceRoot$($manifest.resourceFolder)/") -and $_.Name }).Count
        if ($resourceCount -ne @($manifest.resources).Count) { $problems += "$resourceCount resource files, the manifest has $(@($manifest.resources).Count)" }
        if ($Id -notlike '*.SDK.*' -and -not $zip.GetEntry("buildTransitive/$Id.targets")) { $problems += "missing: buildTransitive/$Id.targets" }
        $required = [ordered]@{
            'cascadenative.manifest.json' = '"abi"'; 'sbom.cdx.json' = 'CycloneDX'; 'README.md' = 'not an official product'
            'LICENSE.txt' = 'MIT License'; 'licenses/draco.txt' = 'Apache License'
            'THIRD-PARTY-NOTICES.md' = $pins.Suffix; 'licenses/opencascade.txt' = 'OCCT_LGPL_EXCEPTION'; 'licenses/freetype.txt' = 'FTL.TXT'
            'licenses/rapidjson.txt' = 'MIT License'; 'licenses/embedded.txt' = 'Bitstream'; 'licenses/freetype-embedded.txt' = 'zlib'
        }
        if ($Id -like '*.SDK.*') { $required['sdk/include/cascadenative/runtime_check.h'] = 'check_runtime'; $required['sdk/include/cascadenative/abi_check.h'] = '_ITERATOR_DEBUG_LEVEL' }
        else { $required['buildTransitive/cascadenative.sync.proj'] = 'Sync'; $required["buildTransitive/cascadenative$($pins.Suffix).files.txt"] = "line=$($pins.Suffix.TrimStart('-'))" }
        foreach ($name in $required.Keys) {
            $text = Read-ZipText $zip $name
            if (-not $text) { $problems += "missing: $name" } elseif (-not $text.Contains($required[$name])) { $problems += "$name does not contain '$($required[$name])'" }
        }
        # The list that the build targets use is what the package has, measured in its bytes.
        if ($Id -notlike '*.SDK.*') {
            $list = Read-RuntimeFileList (Read-ZipText $zip "buildTransitive/cascadenative$($pins.Suffix).files.txt")
            $listed = @{}; foreach ($name in $list.Files.Keys) { $listed[$name] = $list.Files[$name] }
            if ((Get-TableSha256 $listed) -ne (Get-TableSha256 (Get-RuntimePackageTable $Path))) { $problems += 'the list of the files is not what the package has' }
            if ($list.version -cne [regex]::Match([IO.Path]::GetFileName($Path), 'win-x64\.(.+)\.nupkg$').Groups[1].Value) { $problems += "the list of the files is for $($list.version)" }
        }
        # No path of this computer in a text file.
        $machinePaths = $root, $Vcpkg, $Out, $env:USERPROFILE | ForEach-Object { $_; $_.Replace('\', '/'); $_.Replace('\', '\\') }
        foreach ($entry in $entries | Where-Object { $_.FullName -match '\.(json|md|txt|cmake|nuspec|hxx|h|lxx|gxx|pxx)$' }) {
            $text = Read-ZipText $zip $entry.FullName
            foreach ($machinePath in $machinePaths) { if ($text.IndexOf($machinePath, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $problems += "a path of this computer in $($entry.FullName)"; break } }
        }
        # README.md, SUPPORTED-FEATURES.md and PACKAGE-CONTENTS.md, which must describe the files of the package.
        $problems += @(Test-PackageDocuments $Path)
        $licenses = @($entries | Where-Object FullName -like 'licenses/*' | ForEach-Object FullName) -join ', '
        [pscustomobject]@{
            Summary  = '{0}: {1:N0} bytes, SHA-256 {2}; {3} DLLs; {4} entries; no dependency: {5}; developmentDependency: {6}; {7}' -f
                (Split-Path $Path -Leaf), (Get-Item -LiteralPath $Path).Length, (Get-FileSha256 $Path), $dlls.Count, $entries.Count, (-not $metadata.dependencies), $development, $licenses
            Problems = $problems
        }
    }
    finally { $zip.Dispose() }
}

function Invoke-E5 {
    Assert-Release
    Assert-Stage
    Enter-Dotnet
    foreach ($folder in $dotnetFolder, $feed, "$Out\nuget", "$Out\pack", "$Out\sdk from package", "$Out\consumer-package", $moved) { Reset-Folder $folder }
    New-Item -ItemType Directory $dotnetFolder, $feed | Out-Null
    Copy-Item -LiteralPath "$root\tests\dotnet-consumer" "$dotnetFolder\src" -Recurse
    Move-Item "$dotnetFolder\src\nuget.config", "$dotnetFolder\src\global.json" $dotnetFolder
    Push-Location -LiteralPath $dotnetFolder
    try { Write-Evidence 'E5-tools.txt' (@("dotnet $(dotnet --version)") + @(dotnet --list-runtimes)) | Out-Null } finally { Pop-Location }
    $tree = "$installed\$triplet"
    $summary = @()

    # E5.1: the candidate, made from the stage of E2: the two packages and the sources archive.
    Invoke-Logged 'E5-pack.txt' { & "$PSScriptRoot\pack.ps1" -Stage "$Out\stage" -Installed $tree -Version $testVersion -Out $feed -Work "$Out\pack\$testVersion" -Sources $Vcpkg }
    Write-Evidence 'E5-candidate-sha256.txt' @(Get-ChildItem -LiteralPath $feed -File | Sort-Object Name | ForEach-Object { "$(Get-FileSha256 $_.FullName)  $($_.Name)" })
    $lines = @()
    foreach ($id in 'CascadeNative.Runtime.win-x64', 'CascadeNative.SDK.win-x64') {
        $result = Test-Package "$feed\$id.$testVersion.nupkg" $id
        $lines += $result.Summary
        if ($result.Problems) { Write-Evidence 'E5-packages.txt' ($lines + $result.Problems) | Out-Null; throw "E5.1: $id : $($result.Problems -join '; ')" }
    }
    # Controls: a DLL with one other byte must not be packed; a package without a license must be refused.
    $control = "$Out\pack\control-stage"
    New-Item -ItemType Directory $control | Out-Null
    Copy-Item -LiteralPath "$Out\stage\runtime" "$control\runtime" -Recurse
    $dll = "$control\runtime\TKernel$($pins.Suffix).dll"
    $bytes = [IO.File]::ReadAllBytes($dll); $bytes[1000] = $bytes[1000] -bxor 1; [IO.File]::WriteAllBytes($dll, $bytes)
    Invoke-Expecting 'E5-packages-control.txt' $false @("SHA-256 differs from the manifest: TKernel$($pins.Suffix).dll") {
        & "$PSScriptRoot\pack.ps1" -Stage $control -Installed $tree -Version $testVersion -Out "$Out\pack\control-feed" -Work "$Out\pack\control-work" -Only Runtime
    }
    $copy = "$Out\pack\control-no-license.nupkg"
    Copy-Item "$feed\CascadeNative.Runtime.win-x64.$testVersion.nupkg" $copy
    $zip = [IO.Compression.ZipFile]::Open($copy, 'Update'); try { $zip.GetEntry('licenses/freetype.txt').Delete() } finally { $zip.Dispose() }
    $refused = @((Test-Package $copy 'CascadeNative.Runtime.win-x64').Problems)
    if ($refused -notcontains 'missing: licenses/freetype.txt') { throw "E5.1: the package without a license was not refused: $refused" }
    $lines += 'control: one changed byte in TKernel: refused by pack.ps1 (E5-packages-control.txt)', "control: no licenses/freetype.txt: refused ($($refused -join '; '))"
    Write-Evidence 'E5-packages.txt' $lines | Out-Null
    # The path of the PDB inside each DLL: written down, decided in M2.
    Write-Evidence 'E5-pdb-paths.txt' @(Get-ChildItem "$Out\stage\runtime\*.dll" | ForEach-Object {
        $pdb = [regex]::Match(((& dumpbin /nologo /headers $_.FullName) -join "`n"), 'Format: RSDS, \{[^}]+\}, \d+, ([^\r\n]+)').Groups[1].Value
        '{0,-28} {1}' -f $_.Name, $(if ($pdb) { $pdb } else { 'no PDB path' })
    }) | Out-Null
    $summary += 'E5.1 packages       passed; E5-packages.txt'

    # E5.2: the SDK package, unpacked in a new folder with a space; the build of E2 hidden.
    [IO.Compression.ZipFile]::ExtractToDirectory("$feed\CascadeNative.SDK.win-x64.$testVersion.nupkg", "$Out\sdk from package")
    $sdk = "$Out\sdk from package\sdk"
    # The files of the SDK package are those that E3 tested, no more and no less.
    $table = { param($folder) $files = @{}; foreach ($file in Get-ChildItem -LiteralPath $folder -Recurse -File) { $files[$file.FullName.Substring($folder.Length + 1)] = Get-FileSha256 $file.FullName }; $files.Remove('cascadenative.manifest.json'); $files }
    Assert-Equal 'E5.2, the files of the SDK package' (Get-TableSha256 (& $table "$Out\stage\sdk")) (Get-TableSha256 (& $table $sdk))
    Add-Check 'E5.packages' 'E5-packages.txt'
    try {
        Hide-Build "$Out\installed", "$Out\stage", "$Out\moved sdk"
        Invoke-Logged 'E5-sdk-configure.txt' { cmake -S "$root\tests\sdk-consumer" -B "$Out\consumer-package" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$sdk" "-DCN_SUFFIX:STRING=$suffix", "-DCN_OCCT_VERSION=$($pins.OcctVersion)" }
        $package = [regex]::Match([IO.File]::ReadAllText("$Out\consumer-package\CMakeCache.txt"), '(?m)^OpenCASCADE_DIR:PATH=([^\r\n]*)').Groups[1].Value
        Assert-Equal 'E5.2, the OCCT package that CMake found' "$sdk\share\opencascade" $package.Replace('/', '\')
        Invoke-Logged 'E5-sdk-build.txt' { cmake --build "$Out\consumer-package" }
        $code = Invoke-Clean 'E5-sdk.txt' "$Out\consumer-package\sdk-consumer.exe" @("$evidence\E5-sdk.json")
    }
    finally { Show-Build }
    Assert-Equal 'E5.2, the exit code' 0 $code
    $report = Read-Report 'E5-sdk.json'
    Assert-SameAs 'E3-report.json' $report 'E5.2'
    Assert-Modules $report 'E5.2' "$Out\consumer-package"
    $summary += "E5.2 SDK package    passed; OpenCASCADE_DIR in the unpacked package"

    # The kits. KitB 2.0.0-test and the Runtime $nextVersion come later, for E5.6.
    New-Kit 'KitA' '1.0.0-test' $testVersion "$Out\modules\kit\cn-kit-a.dll"
    New-Kit 'KitB' '1.0.0-test' $testVersion "$Out\modules\kit\cn-kit-b.dll"

    # E5.3: a program that references only the SDK package gets no native file.
    $app = Build-App 'E5-sdk-misuse' @('UseSdk=true') 'net8.0'
    $files = Get-OcctFile "$($app.Folder)\App\bin"
    if ($files) { throw "E5.3: the SDK package put $($files.Count) native files in the program" }
    if (-not [IO.File]::ReadAllText("$($app.Folder)\App\obj\project.assets.json").Contains("CascadeNative.SDK.win-x64/$testVersion")) { throw 'E5.3: the SDK package was not restored' }
    $summary += 'E5.3 SDK misused    passed; restored, 0 TK* and freetype* files in the program'

    # E5.4 and E5.5: one kit, then both, in the four combinations.
    $outputs = @()
    foreach ($kits in @(, @('A')) + @(, @('B')) + @(, @('A', 'B'))) {
        foreach ($combination in $combinations) {
            $name = if ($kits.Count -eq 2) { "E5-$($combination.Tag)" } else { "E5-one-$($kits[0])-$($combination.Tag)" }
            $app = Build-App $name @($kits | ForEach-Object { "UseKit$_=true" }) $combination.Framework $combination.Rid
            Assert-NoWarning $name $app.Text
            $native = Assert-Output $name $app.Output $combination.Rid
            $report = Invoke-App $name $app.Output $native
            $outputs += $app.Output
            $summary += "$(if ($kits.Count -eq 2) { 'E5.5' } else { 'E5.4' }) $($name.PadRight(17)) passed; $((Get-Check $report 'framework').detail.Split(',')[0]); $((Get-Check $report 'modules').detail)"
        }
    }

    # E5.6: two minimums. NuGet must choose the newer Runtime, and only it.
    Invoke-Logged 'E5-pack-next.txt' { & "$PSScriptRoot\pack.ps1" -Stage "$Out\stage" -Installed $tree -Version $nextVersion -Out $feed -Work "$Out\pack\$nextVersion" -Only Runtime }
    New-Kit 'KitB' '2.0.0-test' $nextVersion "$Out\modules\kit\cn-kit-b.dll"
    $app = Build-App 'E5-two-minimums' @('UseKitA=true', 'UseKitB=true', 'KitBVersion=2.0.0-test') 'net8.0'
    Assert-NoWarning 'E5.6' $app.Text
    $assets = Get-Content "$($app.Folder)\App\obj\project.assets.json" -Raw | ConvertFrom-Json
    $runtimes = @($assets.libraries.PSObject.Properties.Name | Where-Object { $_ -like 'CascadeNative.Runtime.win-x64/*' })
    Write-Evidence 'E5-two-minimums-assets.txt' $runtimes | Out-Null
    Assert-Equal 'E5.6, the Runtime that NuGet chose' "CascadeNative.Runtime.win-x64/$nextVersion" ($runtimes -join ', ')
    $native = Assert-Output 'E5.6' $app.Output ''
    Invoke-App 'E5-two-minimums' $app.Output $native | Out-Null
    $outputs += $app.Output
    $summary += "E5.6 two minimums   passed; only CascadeNative.Runtime.win-x64 $nextVersion"

    # E5.7: no OCCT file twice in any output; no OCCT file in a kit package.
    $lines = @(foreach ($output in $outputs) {
        $files = Get-OcctFile $output
        $twice = @($files | Group-Object Name | Where-Object Count -gt 1 | ForEach-Object Name)
        if ($twice) { throw "E5.7: twice in $output : $twice" }
        "$($files.Count) files, each once: $output"
    })
    foreach ($package in Get-ChildItem "$feed\CnTest.*.nupkg") {
        $zip = [IO.Compression.ZipFile]::OpenRead($package.FullName)
        try {
            $own = @($zip.Entries | Where-Object { $_.Name -like 'TK*' -or $_.Name -like 'freetype*' })
            $natives = @($zip.Entries | Where-Object FullName -like 'runtimes/*' | ForEach-Object FullName)
        }
        finally { $zip.Dispose() }
        if ($own) { throw "E5.7: $($package.Name) has OCCT files" }
        $lines += "$($package.Name): no TK* or freetype* file; native: $($natives -join ', ')"
    }
    $control = "$Out\pack\control-duplicate"
    Copy-Item -LiteralPath $outputs[-1] $control -Recurse
    New-Item -ItemType Directory "$control\extra" | Out-Null
    Copy-Item "$control\runtimes\win-x64\native\TKernel$($pins.Suffix).dll" "$control\extra"
    $found = @(Get-OcctFile $control | Group-Object Name | Where-Object Count -gt 1 | ForEach-Object Name)
    if ($found -notcontains "TKernel$($pins.Suffix).dll") { throw 'E5.7: the control with a second TKernel was not found' }
    Write-Evidence 'E5-files.txt' ($lines + "control: a second TKernel$($pins.Suffix).dll in another folder: found") | Out-Null
    $summary += 'E5.7 duplicates     passed; E5-files.txt'

    # E5.8: published, copied to a folder with a space and Chinese, the build folders hidden.
    New-Item -ItemType Directory $moved | Out-Null
    foreach ($combination in $combinations) {
        $app = Build-App "E5-publish-$($combination.Tag)" @('UseKitA=true', 'UseKitB=true') $combination.Framework $combination.Rid 'publish'
        Copy-Item -LiteralPath $app.Output "$moved\$($combination.Tag)" -Recurse
    }
    try {
        Hide-Build $dotnetFolder, "$Out\nuget"
        foreach ($combination in $combinations) {
            $folder = "$moved\$($combination.Tag)"
            $native = if ($combination.Rid) { $folder } else { "$folder\runtimes\win-x64\native" }
            $report = Invoke-App "E5-moved-$($combination.Tag)" $folder $native
            $summary += "E5.8 moved-$($combination.Tag.PadRight(12)) passed; $((Get-Check $report 'modules').detail)"
        }
    }
    finally { Show-Build }
    Write-Evidence 'E5-summary.txt' $summary
    Add-Check 'E5.consumers' 'E5-summary.txt'
}

# The candidate in the feed is the one that E5 made.
function Assert-Candidate {
    foreach ($line in Get-Content -LiteralPath "$evidence\E5-candidate-sha256.txt") {
        $hash, $name = $line -split '  ', 2
        Assert-Equal "the SHA-256 of $name" $hash (Get-FileSha256 "$feed\$name")
    }
}

# --- E6 -------------------------------------------------------------------------------------------

function Invoke-E6 {
    Assert-Release
    Assert-Candidate
    Assert-Stage
    Enter-Dotnet
    $tree = "$installed\$triplet"
    $summary = @()
    foreach ($folder in "$Out\fake-cn999", "$Out\pack\9.9.9.1-test", "$Out\missing", "$Out\sdk-changed", "$Out\wrong-sdk", "$dotnetFolder\kits\KitC-1.0.0-test") { Reset-Folder $folder }
    Remove-Item "$feed\CascadeNative.Runtime.win-x64.9.9.9.1-test.nupkg", "$feed\CnTest.KitC.1.0.0-test.nupkg" -ErrorAction SilentlyContinue
    Remove-Item "$Out\nuget\cascadenative.runtime.win-x64\9.9.9.1-test", "$Out\nuget\cntest.kitc" -Recurse -Force -ErrorAction SilentlyContinue

    # A fake Runtime 9.9.9.1-test of another ABI line: text files named -cn999. No OCCT is built.
    $fake = "$Out\fake-cn999\runtime"
    New-Item -ItemType Directory $fake | Out-Null
    $manifest = Get-Content "$Out\stage\runtime\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    $files = foreach ($entry in $manifest.files) {
        $name = $entry.name.Replace($pins.Suffix, '-cn999')
        [IO.File]::WriteAllText("$fake\$name", "Not a DLL: a fake file of the Runtime 9.9.9.1-test for the test E6.`n")
        [pscustomobject]@{ name = $name; origin = $entry.origin; bytes = (Get-Item "$fake\$name").Length; sha256 = Get-FileSha256 "$fake\$name"; exports = 0 }
    }
    $manifest.version = '9.9.9.1'; $manifest.abi.line = 'cn999'; $manifest.abi.occt = '9.9.9'; $manifest.files = @($files); $manifest.resources = @()
    [IO.File]::WriteAllText("$fake\cascadenative.manifest.json", ($manifest | ConvertTo-Json -Depth 5) + "`n")
    Invoke-Logged 'E6-pack-other-line.txt' { & "$PSScriptRoot\pack.ps1" -Stage "$Out\fake-cn999" -Installed $tree -Version '9.9.9.1-test' -Out $feed -Work "$Out\pack\9.9.9.1-test" -Only Runtime }
    New-Kit 'KitC' '1.0.0-test' '' ''

    # E6.0, the control: without an error, the same steps work.
    $app = Build-App 'E6-control' @('UseKitA=true', 'UseKitB=true') 'net8.0'
    $native = Assert-Output 'E6.0' $app.Output ''
    $report = Invoke-App 'E6-control' $app.Output $native
    Assert-SameAs 'E5-net8.0.json' $report 'E6.0' @('modules', 'framework')
    $summary += 'E6.0 control      passed; the same results as E5-net8.0.json'

    # E6.1: two ABI lines cannot be restored together.
    $app = Build-App 'E6-two-lines' @('UseKitA=true', 'AddKitC=true') 'net8.0' -MayFail
    if ($app.Code -eq 0 -or $app.Text -notmatch 'error NU1107') { throw "E6.1: no NU1107 (exit code $($app.Code))" }
    $summary += 'E6.1 two lines    passed; error NU1107, no program'

    # E6.2: a forced wrong Runtime. NuGet only warns; the kit must then not load, and say why.
    $app = Build-App 'E6-forced' @('UseKitA=true', 'ForceRuntime=9.9.9.1-test') 'net8.0'
    if ($app.Text -notmatch 'warning NU1608') { throw 'E6.2: no NU1608 warning' }
    $files = Get-OcctFile $app.Output
    Write-Evidence 'E6-files.txt' @($files | ForEach-Object { $_.FullName.Substring($app.Output.Length + 1) }) | Out-Null
    if ($files | Where-Object Name -like "*$($pins.Suffix).dll") { throw "E6.2: a $($pins.Suffix) file is in the output" }
    $code = Invoke-Clean 'E6-forced.txt' "$($app.Output)\App.exe" @("$evidence\E6-forced.json")
    $report = Read-Report 'E6-forced.json'
    $check = Get-Check $report 'a version'
    if ($code -eq 0 -or $check.passed -or $check.detail -notmatch 'Windows error 126' -or $check.detail -notlike "*cn-kit-a.dll*$($pins.Suffix)*") {
        throw "E6.2: the kit did not fail for the expected reason (exit code $code): $($check.detail)"
    }
    if ($report.checks | Where-Object { $_.name -eq 'a fillet' -and $_.passed }) { throw 'E6.2: a result was computed' }
    $strict = Build-App 'E6-forced-strict' @('UseKitA=true', 'ForceRuntime=9.9.9.1-test', 'Strict=true') 'net8.0' -MayFail
    if ($strict.Code -eq 0 -or $strict.Text -notmatch 'error NU1608') { throw "E6.2: with Strict, no error NU1608 (exit code $($strict.Code))" }
    $summary += "E6.2 forced       passed; warning NU1608, then: $($check.detail)", 'E6.2 strict       passed; error NU1608'

    # E6.3: a Runtime older than the minimum of a kit.
    $app = Build-App 'E6-downgrade' @('UseKitB=true', 'KitBVersion=2.0.0-test', "ForceRuntime=$testVersion") 'net8.0' -MayFail
    if ($app.Code -eq 0 -or $app.Text -notmatch 'error NU1605') { throw "E6.3: no NU1605 (exit code $($app.Code))" }
    $summary += 'E6.3 downgrade    passed; error NU1605'

    # E6.4: one file missing, the files of the standard OCCT in the same folder.
    $base = (Get-ChildItem -LiteralPath "$dotnetFolder\E5-net8.0-rid\App\bin" -Recurse -Filter App.exe | Where-Object { $_.DirectoryName -notlike '*\publish' })[0].DirectoryName
    $cases = [ordered]@{
        TKernel = @("TKernel$($pins.Suffix).dll"); TKMath = @("TKMath$($pins.Suffix).dll"); freetype = @("freetype$($pins.Suffix).dll")
        all = @((Get-E2Table).Keys)
    }
    $lines = @()
    foreach ($case in $cases.Keys) {
        $folder = "$Out\missing\$case"
        Copy-Item -LiteralPath $base $folder -Recurse
        foreach ($name in $cases[$case]) { Remove-Item -LiteralPath "$folder\$name" }
        Copy-Item "$std\*" $folder
        $code = Invoke-Clean "E6-missing-$case.txt" "$folder\App.exe" @("$evidence\E6-missing-$case.json")
        $report = Read-Report "E6-missing-$case.json"
        $failing = @(if ($case -eq 'freetype') { 'b version' } else { 'a version', 'b version' })
        foreach ($name in $failing) {
            $check = Get-Check $report $name
            if ($check.passed -or $check.detail -notmatch 'Windows error 126' -or $check.detail -notlike "*$($pins.Suffix)*") { throw "E6.4 $case : $name did not fail for the expected reason: $($check.detail)" }
        }
        $standard = @($report.modules | Where-Object { ($_.name -like 'TK*' -and $_.name -notlike "*$($pins.Suffix).dll") -or $_.name -eq 'freetype.dll' })
        if ($code -eq 0 -or $standard) { throw "E6.4 $case : exit code $code; files of the standard OCCT in the process: $($standard.name)" }
        $lines += "$case : exit code $code; $((Get-Check $report $failing[0]).detail)"
    }
    Write-Evidence 'E6-missing.txt' $lines | Out-Null
    $summary += 'E6.4 missing      passed; E6-missing.txt'

    # E6.5: x86 gets no file of ours, and the output shows it.
    $app = Build-App 'E6-x86' @('UseKitA=true', 'UseKitB=true') 'net8.0' 'win-x86'
    $natives = @(Get-ChildItem -LiteralPath $app.Output -Recurse -File | Where-Object { $_.Name -like 'TK*' -or $_.Name -like 'freetype*' -or $_.Name -like 'cn-kit-*' })
    Write-Evidence 'E6-x86.txt' @("$($natives.Count) native files in $($app.Output)") | Out-Null
    if ($natives) { throw "E6.5: x64 files in the x86 output: $($natives.Name)" }
    $summary += 'E6.5 x86          passed; 0 native files'

    # E6.6: a kit that asks for another OCCT (9.9.9) does not configure with this SDK.
    Invoke-Expecting 'E6-find-package.txt' $false @($pins.OcctVersion) {
        cmake -S "$root\tests\wrong-sdk" -B "$Out\wrong-sdk" -G Ninja "-DCMAKE_PREFIX_PATH=$Out\stage\sdk"
    }
    $summary += "E6.6 wrong SDK    passed; CMake stops and names $($pins.OcctVersion)"

    # E6.7: the ABI of the line, against every earlier SDK of the line that was given. Never against itself.
    $sdk = "$Out\stage\sdk"
    Reset-Folder "$Out\previous"
    $line = $pins.Suffix.TrimStart('-')
    $compared = @()
    foreach ($earlier in Get-Previous | Where-Object { $_.SDK }) {
        [IO.Compression.ZipFile]::ExtractToDirectory($earlier.SDK, "$Out\previous\$($earlier.Version)")
        $old = "$Out\previous\$($earlier.Version)\sdk"
        Copy-Item -LiteralPath "$Out\previous\$($earlier.Version)\cascadenative.manifest.json" $old
        if ((Get-Content -LiteralPath "$old\cascadenative.manifest.json" -Raw | ConvertFrom-Json).abi.line -cne $line) { continue }
        Invoke-Expecting 'E6-abi-line.txt' $true @('0 problems') { & "$PSScriptRoot\verify.ps1" -Check Abi -Reference $old -Candidate $sdk }
        $compared += $earlier.Version
    }
    $published = @(Get-PublishedReleases $Release | Where-Object abiLine -eq $line | ForEach-Object version)
    $note = "$(if ($published) { "published versions of the line: $($published -join ', ')" } else { 'NO PUBLISHED VERSION OF THE LINE' }); compared with: $(if ($compared) { $compared -join ', ' } else { 'nothing, this is the first version' })"
    Write-Evidence 'E6-abi-line-summary.txt' $note
    # Controls: the check must see each change.
    New-Item -ItemType Directory "$Out\sdk-changed" | Out-Null
    foreach ($change in 'header', 'lib', 'macro') { Copy-Item -LiteralPath $sdk "$Out\sdk-changed\$change" -Recurse }
    [IO.File]::AppendAllText("$Out\sdk-changed\header\include\gp_Pnt.hxx", "// one changed line`n")
    Remove-Item -LiteralPath "$Out\sdk-changed\lib\lib\TKMath.lib"
    $changed = Get-Content "$Out\sdk-changed\macro\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    $changed.abi.macros.No_Exception = $true
    [IO.File]::WriteAllText("$Out\sdk-changed\macro\cascadenative.manifest.json", ($changed | ConvertTo-Json -Depth 5) + "`n")
    Invoke-Expecting 'E6-abi-changed.txt' $false @('header changed: gp_Pnt.hxx') { & "$PSScriptRoot\verify.ps1" -Check Abi -Reference $sdk -Candidate "$Out\sdk-changed\header" }
    Invoke-Expecting 'E6-abi-changed.txt' $false @('import library missing: TKMath.lib') { & "$PSScriptRoot\verify.ps1" -Check Abi -Reference $sdk -Candidate "$Out\sdk-changed\lib" }
    Invoke-Expecting 'E6-abi-changed.txt' $false @('abiKey: the manifest says', 'No_Exception') { & "$PSScriptRoot\verify.ps1" -Check Abi -Reference $sdk -Candidate "$Out\sdk-changed\macro" }
    New-Item -ItemType Directory "$Out\sdk-changed\symbol" | Out-Null
    foreach ($folder in 'include', 'lib', 'bin') { Copy-Item -LiteralPath "$sdk\$folder" "$Out\sdk-changed\symbol\$folder" -Recurse }
    Copy-Item -LiteralPath "$sdk\cascadenative.manifest.json" "$Out\sdk-changed\symbol"
    Copy-Item -LiteralPath "$sdk\bin\TKHelix$suffix.dll" "$Out\sdk-changed\symbol\bin\TKMath$suffix.dll" -Force
    Invoke-Expecting 'E6-abi-changed.txt' $false @("symbol lost: TKMath$suffix.dll") { & "$PSScriptRoot\verify.ps1" -Check Abi -Reference $sdk -Candidate "$Out\sdk-changed\symbol" }
    if ($compared) { Add-Check 'E6.abi-line' $note } else { Add-NotApplicable 'E6.abi-line' $note }
    $summary += "E6.7 ABI          passed; $note; a changed header, a missing .lib, lost symbols and No_Exception refused"
    Write-Evidence 'E6-summary.txt' $summary
    Add-Check 'E6.refusals' 'E6-summary.txt'
}

# === E7: functions and resources, from the packages of E5 ========================================

# Each "resource ..." check of tests/functional and the folder of resources-<line> that it needs.
$resourceChecks = [ordered]@{ 'resource textures' = 'Textures'; 'resource units' = 'UnitsAPI'; 'resource plugin' = 'StdResource'; 'resource xml schema' = 'XmlOcafResource' }

# Runs functional.exe in a clean process. Every check passes, except exactly the checks of $Failing.
function Invoke-Functional([string]$Name, [string]$Folder, [string[]]$Options = @(), [string[]]$Failing = @()) {
    $code = Invoke-Clean "$Name.txt" "$Folder\functional.exe" (@("$evidence\$Name.json", "$Out\functional\work-$Name") + $Options)
    $report = Read-Report "$Name.json"
    $failed = @($report.checks | Where-Object { -not $_.passed } | ForEach-Object name)
    $wrong = @($failed | Where-Object { $Failing -notcontains $_ }) + @($Failing | Where-Object { $failed -notcontains $_ } | ForEach-Object { "$_ (passed, expected to fail)" })
    if ($wrong -or $code -ne $failed.Count) { throw "$Name : exit code $code; unexpected: $($wrong -join ', '); see $Name.txt" }
    $report
}

# A folder with the files of the Runtime package, as NuGet copies them, and the program beside them.
function New-RunFolder([string]$Folder, [string]$Program) {
    Reset-Folder $Folder
    $zip = [IO.Compression.ZipFile]::OpenRead("$feed\CascadeNative.Runtime.win-x64.$testVersion.nupkg")
    try {
        # The DLLs and the resources, both beside the program, as the build targets of the package put them.
        foreach ($entry in $zip.Entries | Where-Object { $_.FullName -match '^(runtimes/win-x64/native/|resources/|buildTransitive/cascadenative-[^/]+\.files\.txt$)' -and $_.Name }) {
            $path = Join-Path $Folder (($entry.FullName -replace '^(runtimes/win-x64/native|resources|buildTransitive)/', '') -replace '/', '\')
            New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path)
        }
    }
    finally { $zip.Dispose() }
    Copy-Item -LiteralPath $Program $Folder
}

function Invoke-E7 {
    Assert-Release
    Assert-Candidate
    Assert-Stage
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Enter-Dotnet
    $sdk = "$Out\sdk from package\sdk"
    if (-not (Test-Path -LiteralPath "$sdk\share\opencascade")) { throw "E7 needs the SDK package unpacked by E5: $sdk" }
    $manifest = Get-Content -LiteralPath "$evidence\E2-manifest.json" -Raw | ConvertFrom-Json
    $line = $manifest.resourceFolder
    $summary = @()

    # E7.7 starts first, because it is the longest: every change of the version with the candidate itself. Its own
    # folders and NuGet caches; the tests below use other files.
    $earlier = @(Get-Previous)
    Reset-Folder "$Out\migration"
    # Without an earlier package it runs too, from a changed copy of the candidate; that is no proof for the check.
    $arguments = @('-Work', "$Out\migration", '-Parallel', '6', '-Report', "$evidence\E7-migration.json", '-Candidate', "$feed\CascadeNative.Runtime.win-x64.$Release.nupkg")
    $before = @($earlier | Where-Object { $_.Runtime } | ForEach-Object { $_.Runtime })
    if ($before) { $arguments += '-Previous', ($before -join ',') }
    if ($NetPacks) { $arguments += '-NetPacks', (Resolve-Path -LiteralPath $NetPacks).ProviderPath }
    $migration = Start-Job2 'E7-migration.txt' "$root\tests\migration.ps1" $arguments

    # E7.1: the program built with the SDK package, run with the files of the Runtime package, the build hidden.
    Reset-Folder "$Out\functional"
    $program = "$Out\functional\build\functional.exe"
    $run = "$Out\functional\run $([char]0x8D44)$([char]0x6E90)"   # a space and two Chinese characters
    try {
        Hide-Build "$Out\installed", "$Out\stage"
        Invoke-Logged 'E7-build.txt' {
            cmake -S "$root\tests\functional" -B "$Out\functional\build" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$sdk" "-DCN_SUFFIX:STRING=$suffix", "-DCN_OCCT_VERSION=$($pins.OcctVersion)"
            if ($LASTEXITCODE -eq 0) { cmake --build "$Out\functional\build" }
        }
        New-RunFolder $run $program
        Assert-Stage $run
        Assert-Resources 'E7.1' $run
        $report = Invoke-Functional 'E7-functional' $run
    }
    finally { Show-Build }
    $summary += "E7.1 functions     passed; $(@($report.checks).Count) checks with the files of the Runtime package: E7-functional.txt"
    foreach ($check in $report.checks) { $summary += '     {0,-20} {1}' -f $check.name, $check.detail }

    # E7.2: the resources of the SDK package, given with --resources: the same results.
    $report = Invoke-Functional 'E7-sdk-resources' $run @('--resources', "$sdk\$line")
    $summary += "E7.2 SDK resources passed; $(@($report.checks).Count) checks with $line of the SDK package"

    # E7.3: no resource: exactly the resource checks fail, with the reason that OCCT gives.
    $report = Invoke-Functional 'E7-no-resources' $run @('--no-resources') @($resourceChecks.Keys)
    $summary += "E7.3 no resources  passed; only the $($resourceChecks.Count) resource checks failed:"
    foreach ($name in $resourceChecks.Keys) { $summary += '     {0,-20} {1}' -f $name, (Get-Check $report $name).detail }

    # E7.4: one folder of resources removed at a time: only its check fails.
    foreach ($name in $resourceChecks.Keys) {
        $folder = $resourceChecks[$name]
        $copy = "$Out\functional\without-$folder"
        New-RunFolder $copy $program
        Remove-Item -LiteralPath "$copy\$line\$folder" -Recurse
        $report = Invoke-Functional "E7-without-$folder" $copy @() @($name)
        $summary += "E7.4 without $($folder.PadRight(16)) passed; only '$name' failed: $((Get-Check $report $name).detail)"
    }

    # E7.5: a program built with an earlier SDK of the line, run with the DLLs of the candidate, not built again.
    $ran = @()
    foreach ($old in $earlier | Where-Object { $_.SDK }) {
        $oldSdk = "$Out\previous\$($old.Version)\sdk"   # unpacked by E6
        if ((Get-Content -LiteralPath "$oldSdk\cascadenative.manifest.json" -Raw | ConvertFrom-Json).abi.line -cne $pins.Suffix.TrimStart('-')) { continue }
        $tag = $old.Version; $build = "$Out\functional\consumer-$tag"; $copy = "$Out\functional\run-$tag"
        Invoke-Logged "E7-consumer-$tag-build.txt" {
            cmake -S "$root\tests\sdk-consumer" -B $build -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$oldSdk" "-DCN_SUFFIX:STRING=$suffix" "-DCN_OCCT_VERSION=$($pins.OcctVersion)"
            if ($LASTEXITCODE -eq 0) { cmake --build $build }
        }
        New-RunFolder $copy "$build\sdk-consumer.exe"
        Copy-Item -LiteralPath "$build\cn-consumer.dll" $copy
        $code = Invoke-Clean "E7-consumer-$tag.txt" "$copy\sdk-consumer.exe" @("$evidence\E7-consumer-$tag.json")
        Assert-Equal "E7.5, the exit code with the SDK $tag" 0 $code
        $report = Read-Report "E7-consumer-$tag.json"
        Assert-SameAs 'E3-report.json' $report "E7.5 $tag"
        Assert-Modules $report "E7.5 $tag" $copy
        $ran += $tag
        $summary += "E7.5 old consumer  passed; built with the SDK $tag, the same results as E3 with the DLLs of the candidate"
    }
    if (-not $ran) { $summary += 'E7.5 old consumer  no earlier SDK of the line was given' }
    if ($ran) { Add-Check 'E7.old-consumers' "built with the SDK of: $($ran -join ', ')" } else { Add-NotApplicable 'E7.old-consumers' 'no earlier SDK of the line was given' }

    # E7.6: the architecture diagnostic of the Runtime package (buildTransitive), through KitA.
    $cases = @(
        @{ Name = 'anycpu';       Properties = @();                                      Rid = '';          Warning = $false }
        @{ Name = 'win-x64';      Properties = @();                                      Rid = 'win-x64';   Warning = $false }
        @{ Name = 'x86';          Properties = @('PlatformTarget=x86', 'UseAppHost=false'); Rid = '';          Warning = $true }
        @{ Name = 'win-x86';      Properties = @('UseAppHost=false');                    Rid = 'win-x86';   Warning = $true }
        @{ Name = 'linux-x64';    Properties = @('UseAppHost=false');                    Rid = 'linux-x64'; Warning = $true }
        @{ Name = 'x86-silenced'; Properties = @('PlatformTarget=x86', 'UseAppHost=false', 'NoWarn=CN0001'); Rid = '';          Warning = $false }
    )
    foreach ($case in $cases) {
        $app = Build-App "E7-arch-$($case.Name)" (@('UseKitA=true') + $case.Properties) 'net8.0' $case.Rid
        $warned = $app.Text -match 'warning CN0001'
        if ($app.Code -ne 0 -or $warned -ne $case.Warning) { throw "E7.6 $($case.Name): exit code $($app.Code), CN0001 $(if ($warned) { 'given' } else { 'not given' })" }
        $summary += "E7.6 $($case.Name.PadRight(13)) passed; built, CN0001 $(if ($warned) { 'given' } else { 'not given' })"
    }
    $app = Build-App 'E7-arch-publish' @('UseKitA=true') 'net8.0' 'win-x64' 'publish'
    if ($app.Text -match 'warning CN0001') { throw 'E7.6 publish: CN0001 given' }
    Assert-Output 'E7.6 publish' $app.Output 'win-x64' | Out-Null
    $summary += 'E7.6 publish        passed; win-x64, no CN0001, the DLLs and the resources in the publish folder'
    Add-Check 'E7.functions' 'E7-functional.txt'

    # E7.8: the checks that protect a program from mixed files, with the real files. Each fault in its own copy.
    $check = "$Out\functional\runtime-check"
    Invoke-Logged 'E7-runtime-check-build.txt' {
        cmake -S "$root\tests\runtime-check" -B $check -G Ninja -DCMAKE_BUILD_TYPE=Release "-DINCLUDE=$sdk\include"
        if ($LASTEXITCODE -eq 0) { cmake --build $check }
    }
    $table = Get-RuntimePackageTable "$feed\CascadeNative.Runtime.win-x64.$Release.nupkg"
    $math = "TKMath$suffix.dll"; $units = "$line/UnitsAPI/Units.dat"
    # An old DLL of the same name, from an earlier version when there is one; with the time of the new file.
    $oldDll = @($earlier | Where-Object { $_.SDK } | ForEach-Object { "$Out\previous\$($_.Version)\sdk\bin\$math" } | Where-Object { (Test-Path -LiteralPath $_) -and (Get-FileSha256 $_) -ne $table[$math] })[0]
    $faults = [ordered]@{
        'none'             = '', { }
        'an old DLL'       = "another content: $math", { param($d) $time = (Get-Item "$d\$math").LastWriteTimeUtc
            if ($oldDll) { Copy-Item -LiteralPath $oldDll "$d\$math" -Force } else { $b = [IO.File]::ReadAllBytes("$d\$math"); $b[$b.Length - 1] = $b[$b.Length - 1] -bxor 1; [IO.File]::WriteAllBytes("$d\$math", $b) }
            (Get-Item "$d\$math").LastWriteTimeUtc = $time }
        'a missing DLL'    = "missing: TKHelix$suffix.dll", { param($d) Remove-Item -LiteralPath "$d\TKHelix$suffix.dll" }
        'another resource' = "another content: $units", { param($d) $b = [IO.File]::ReadAllBytes("$d\$units"); $b[0] = $b[0] -bxor 1; [IO.File]::WriteAllBytes("$d\$units", $b) }
        'a stale DLL'      = "extra: TKOld$suffix.dll", { param($d) Copy-Item -LiteralPath "$d\$math" "$d\TKOld$suffix.dll" }
        'two folders'      = '', { param($d) New-Item -ItemType Directory "$d\other" | Out-Null; Copy-Item -LiteralPath "$d\freetype$suffix.dll" "$d\other" }
    }
    $lines = @(); $number = 0
    foreach ($fault in $faults.Keys) {
        $folder = "$Out\functional\fault-$($number)"; $number++
        New-RunFolder $folder "$check\runtime-check.exe"
        & $faults[$fault][1] $folder
        $expected = $faults[$fault][0]
        $found = @(Test-RuntimeFolder $folder $table) -join '; '
        if ($found -cne $expected) { throw "E7.8 $fault : the check of the folder says '$found', expected '$expected'" }
        $arguments = @("$folder\TKDEGLTF$suffix.dll"); if ($fault -eq 'two folders') { $arguments = @("$folder\other\freetype$suffix.dll") + $arguments }
        $code = Invoke-Clean "E7-runtime-check-$number.txt" "$folder\runtime-check.exe" (@('strict') + $arguments)
        $text = [IO.File]::ReadAllText("$evidence\E7-runtime-check-$number.txt")
        # A stale file that no process loads is a matter of the folder check, not of the process.
        $good = if ($fault -in 'none', 'a stale DLL') { $code -eq 0 } elseif ($fault -eq 'two folders') { $code -eq 1 -and $text.Contains("freetype$suffix.dll") } else { $code -eq 1 -and $text.Replace('\', '/').Contains(($expected -replace '^[^:]*: ', '')) }
        if (-not $good) { throw "E7.8 $fault : the check in the process gives $code, see E7-runtime-check-$number.txt" }
        $lines += "$($fault.PadRight(18)) folder: $(if ($found) { $found } else { 'no problem' }); process, strict: exit code $code"
    }
    Write-Evidence 'E7-runtime-check.txt' ($lines + "the old DLL: $(if ($oldDll) { 'from an earlier package' } else { 'one other byte' })") | Out-Null
    Add-Check 'E7.runtime-check' 'E7-runtime-check.txt'
    $summary += 'E7.8 runtime check  passed; every fault found: E7-runtime-check.txt'

    # E7.9: the folder for another computer, tried here first, without the migration: E7.7 does that part.
    $kit = "$Out\cross-machine"
    Reset-Folder $kit; Reset-Folder "$Out\cross-machine-work"
    New-Item -ItemType Directory "$kit\packages", "$kit\programs" | Out-Null
    foreach ($file in Get-Content -LiteralPath "$evidence\E5-candidate-sha256.txt" | ForEach-Object { ($_ -split '  ', 2)[1] }) { Copy-Item -LiteralPath "$feed\$file" "$kit\packages" }
    Copy-Item -LiteralPath $program, "$check\runtime-check.exe" "$kit\programs"
    [void](Export-PublicFiles "$kit\project")
    Copy-Item -LiteralPath "$root\tests\cross-machine.ps1" $kit
    $describe = { Write-KitPlan $kit $Release $suffix @((Read-Report 'E7-functional.json').checks).Count }
    & $describe
    Wait-Job2 @(Start-Job2 'E7-cross-machine-here.txt' "$kit\cross-machine.ps1" @('-Report', "$evidence\E7-cross-machine-here.json", '-Work', "$Out\cross-machine-work", '-NoMigration'))
    if ((Read-Report 'E7-cross-machine-here.json').otherComputer -ne $false) { throw 'E7.9: this computer is taken for another one' }
    if ($before) { New-Item -ItemType Directory "$kit\previous" | Out-Null; Copy-Item -LiteralPath $before "$kit\previous"; & $describe }
    Add-Check 'E7.cross-machine-kit' 'E7-cross-machine-here.txt; no other computer was used'
    $summary += "E7.9 kit            passed on this computer only; copy this folder to another one: $kit"

    Wait-Job2 @($migration)
    $report = Read-Report 'E7-migration.json'
    Assert-Equal 'E7.7, the package under test' (Get-FileSha256 "$feed\CascadeNative.Runtime.win-x64.$Release.nupkg") @($report.packages | Where-Object version -eq $Release)[0].sha256
    $summary += "E7.7 migration      passed; $($report.checks) checks; $($report.sequences -join ' | ')"
    $note = "$($report.checks) checks; not run: $(if ($report.notRun) { $report.notRun -join '; ' } else { 'nothing' })"
    if ($before) { Add-Check 'E7.migration' "from: $(@($earlier | Where-Object { $_.Runtime } | ForEach-Object { $_.Version }) -join ', '); $note" } else { Add-NotApplicable 'E7.migration' "no earlier package was given; only from a changed copy of the candidate: $note" }
    Write-Evidence 'E7-summary.txt' $summary
}

# === E8: the release candidate ===================================================================

# Everything that the acceptance of a release depends on: scripts/publish-check.ps1 compares it with the project, the
# packages and the evidence of that moment. Names and SHA-256 only, no path of this computer.
function New-Acceptance([string]$Folder) {
    # ReadAllLines, not Get-Content: ConvertTo-Json would write the provider, the drive and more of each of its strings.
    $all = [ordered]@{}; $steps = [ordered]@{}
    foreach ($step in $order) {
        $results = if ($step -eq 'E8') { $checks } else {
            $lines = [IO.File]::ReadAllLines("$evidence\$step-result.txt"); $steps[$step] = [ordered]@{ result = $lines[0]; inputs = ($lines[2] -replace '^inputs ', ''); finished = $lines[3] }
            $read = [ordered]@{}; foreach ($property in (Get-Content -LiteralPath "$evidence\$step-checks.json" -Raw | ConvertFrom-Json).PSObject.Properties) { $read[$property.Name] = $property.Value }; $read
        }
        foreach ($id in $results.Keys) { $all[$id] = $results[$id] }
    }
    $table = Get-InputTable; $names = [string[]]@($table.Keys); [Array]::Sort($names, [StringComparer]::Ordinal)
    $files = [ordered]@{}; foreach ($name in $names) { $files[$name] = $table[$name] }
    # The evidence of the steps before this one; that of E8 is still being written.
    $proof = [ordered]@{}; foreach ($file in Get-ChildItem -LiteralPath $evidence -File | Where-Object Name -match '^E[0-7]-' | Sort-Object Name) { $proof[$file.Name] = Get-FileSha256 $file.FullName }
    $manifest = Get-Content -LiteralPath "$evidence\E2-manifest.json" -Raw | ConvertFrom-Json
    $origin = [IO.File]::ReadAllLines("$evidence\E2-origin.txt")
    [ordered]@{
        schema    = 1
        version   = $Release; config = $Config; build = $Build; abiLine = $manifest.abi.line; abiKey = $manifest.abi.key
        commit    = Get-GitText 'rev-parse', 'HEAD'
        clean     = [bool](Get-GitText 'rev-parse', 'HEAD') -and -not (Get-GitText 'status', '--porcelain')
        buildFiles = $recipe
        inputs    = [ordered]@{ sha256 = Get-TableSha256 $table; files = $files }
        source    = $manifest.source; dependencies = $manifest.dependencies; toolchain = $manifest.toolchain
        binaries  = [ordered]@{ origin = $origin[0]; package = $origin[1]; compiled = $origin[2] }
        packages  = @(Get-ChildItem -LiteralPath $Folder -File | Where-Object Name -notlike '*.json' | Sort-Object Name | ForEach-Object { [ordered]@{ name = $_.Name; bytes = $_.Length; sha256 = Get-FileSha256 $_.FullName } })
        steps     = $steps
        checks    = $all
        evidence  = $proof
        # Never "passed" here: scripts/publish-check.ps1 asks for them apart.
        notProved = @($(if ($origin[0] -notlike 'COMPILED*') { 'a compilation of OCCT from the source code in this run' }), 'another computer', 'a legal review' | Where-Object { $_ })
    }
}

function Write-Json([string]$Path, $Value) { [IO.File]::WriteAllText($Path, (($Value | ConvertTo-Json -Depth 8) + "`n"), (New-Object Text.UTF8Encoding($false))) }

function Invoke-E8 {
    Assert-Release
    Assert-Candidate
    Assert-Stage
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $project = Get-Project
    $tree = "$installed\$triplet"
    $folder = "$Out\release"
    $summary = @()
    $candidate = @(Get-Content -LiteralPath "$evidence\E5-candidate-sha256.txt")
    if ($candidate.Count -ne 3) { throw "E8: $($candidate.Count) files of the candidate, expected 3" }

    # E8.1: the contents of the sources archive.
    $sources = Get-Item -LiteralPath "$feed\cascadenative-$Release-sources.zip"
    $zip = [IO.Compression.ZipFile]::OpenRead($sources.FullName)
    try {
        $sums = (Read-ZipText $zip 'SHA512SUMS') -split "`n" | Where-Object { $_ }
        foreach ($sum in $sums) {
            $hash, $name = $sum -split '  ', 2
            $stream = $zip.GetEntry($name).Open()
            $algorithm = [Security.Cryptography.SHA512]::Create()
            try { $found = [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() } finally { $stream.Dispose(); $algorithm.Dispose() }
            if ($found -ne $hash) { throw "E8.1: $name in the source archive has another SHA-512 than its port" }
        }
    }
    finally { $zip.Dispose() }
    foreach ($name in 'rebuild', 'rebuild-out', 'release-b', 'pack\release-b') { Reset-Folder "$Out\$name" }
    [IO.Compression.ZipFile]::ExtractToDirectory($sources.FullName, "$Out\rebuild")
    $copy = "$Out\rebuild\cascadenative"
    $public = Get-PublicFiles
    $missing = @($public.Keys | Where-Object { -not (Test-Path -LiteralPath "$copy\$_") -or (Get-FileSha256 "$copy\$_") -ne (Get-FileSha256 "$root\$($public[$_])") })
    $extra = @(Get-ChildItem -LiteralPath $copy -Recurse -File).Count - $public.Count - 1
    if ($missing -or $extra) { throw "E8.1: the archive does not have the public files: $($missing -join ', '); $extra extra" }

    # E8.2: a person who has only this archive: E0 passes in it, and its pack.ps1 gives the same bytes. The binaries
    # come from this build: that they compile again from the archive is another proof, on purpose not claimed here.
    Wait-Job2 @(
        (Start-Job2 'E8-sources-E0.txt' "$copy\scripts\validate.ps1" @('-Step', 'E0', '-Config', $Config, '-Vcpkg', $Vcpkg, '-Out', "$Out\rebuild-out")),
        (Start-Job2 'E8-pack-again.txt' "$copy\scripts\pack.ps1" @('-Stage', "$Out\stage", '-Installed', $tree, '-Version', $Release, '-Out', "$Out\release-b", '-Work', "$Out\pack\release-b", '-Sources', $Vcpkg))
    )
    Assert-Equal 'E8.2, the file check inside the archive' 'Every file is the one of MANIFEST.sha256.' @(Get-Content -LiteralPath "$Out\rebuild-out\evidence\E0-files.txt")[0]
    Add-Check 'E8.sources' "$($public.Count) public files, $($sums.Count) source archives; E0 passes in the extracted archive"
    $again = @(Get-ChildItem -LiteralPath "$Out\release-b" -File | Sort-Object Name | ForEach-Object { "$(Get-FileSha256 $_.FullName)  $($_.Name)" })
    if (($candidate -join "`n") -cne ($again -join "`n")) { throw "E8.2: packed again, not the same bytes: $($candidate -join '; ') / $($again -join '; ')" }
    Add-Check 'E8.pack-twice' 'the three files, packed by the scripts of the extracted archive'
    $summary += "E8.1 sources       passed; $($sums.Count) archives with the SHA-512 of their ports, $($public.Count) public files", 'E8.2 from archive  passed; E0 in the extracted archive; packed again: the same SHA-256 for the 3 files'

    # E8.3: the release folder: the files of E5, never packed again. The gate itself is tested first with a record
    # that already says so; it is written again at the end.
    Reset-Folder $folder
    New-Item -ItemType Directory $folder | Out-Null
    foreach ($line in $candidate) { Copy-Item -LiteralPath "$feed\$(($line -split '  ', 2)[1])" $folder }
    Add-Check 'E8.gate' 'E8-gate.txt'
    $acceptance = New-Acceptance $folder
    Write-Json "$folder\acceptance.json" $acceptance
    $record = [ordered]@{
        version = $Release; config = $Config; occt = $pins.OcctVersion; abiLine = $acceptance.abiLine; abiKey = $acceptance.abiKey
        build = $Build; buildFiles = $recipe; commit = $acceptance.commit; clean = $acceptance.clean
        status = 'candidate'
        acceptance = Get-FileSha256 "$folder\acceptance.json"
        binaries = $acceptance.binaries
        notProved = $acceptance.notProved
        crossMachine = [ordered]@{ status = 'pending'; reports = @() }
        legalReview = [ordered]@{ status = 'pending'; points = [ordered]@{} }
        symbols = 'none: the OCCT port installs no PDB'
        files = $acceptance.packages
    }
    Write-Json "$folder\release.json" $record
    Copy-Item -LiteralPath "$folder\release.json" "$evidence\E8-release.json"
    Copy-Item -LiteralPath "$folder\acceptance.json" "$evidence\E8-acceptance.json"

    # E8.4: the gate. The candidate is refused, only for what a person must still do. Then each fault, in a copy of the
    # release, of the evidence and of the project (the extracted archive): refused for its own reason.
    Reset-Folder "$Out\gate"; New-Item -ItemType Directory "$Out\gate" | Out-Null
    $startGate = {
        param([string]$Project, [string]$Release, [string]$Evidence, [string]$Log)
        $process = Start-Process -FilePath (Get-Process -Id $PID).Path -WindowStyle Hidden -PassThru -RedirectStandardOutput $Log -RedirectStandardError "$Log.err" -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Project\scripts\publish-check.ps1`"", '-Folder', "`"$Release`"", '-Evidence', "`"$Evidence`""
        [void]$process.Handle
        [pscustomobject]@{ Process = $process; Log = $Log }
    }
    $endGate = {
        param($Run)
        $Run.Process.WaitForExit()
        $text = [IO.File]::ReadAllText($Run.Log) + [IO.File]::ReadAllText("$($Run.Log).err")
        [pscustomobject]@{ Code = $Run.Process.ExitCode; Reasons = @($text -split '\r?\n' | Where-Object { $_ -match '^    \[' } | ForEach-Object Trim); Text = $text }
    }
    $lines = @()
    # Beside it, the control of the faults below: the unchanged extracted archive has no technical reason either.
    $first = & $startGate $root $folder $evidence "$Out\gate\candidate.txt"
    $control = & $endGate (& $startGate $copy $folder $evidence "$Out\gate\control.txt")
    if ($control.Code -eq 0 -or -not $control.Reasons -or @($control.Reasons | Where-Object { $_ -like '`[technical`]*' })) { throw "E8.4: the unchanged copy: $($control.Reasons -join '; ')$(if (-not $control.Reasons) { $control.Text })" }
    $result = & $endGate $first
    $technical = @($result.Reasons | Where-Object { $_ -like '`[technical`]*' })
    if ($result.Code -eq 0 -or $technical -or -not $result.Reasons) { throw "E8.4: the candidate: exit code $($result.Code); $($technical -join '; ')$(if (-not $result.Reasons) { $result.Text })" }
    $lines += 'the candidate: refused, no technical reason:'; $lines += $result.Reasons | ForEach-Object { "    $_" }

    $runtimeName = "$($project.packages.runtime).$Release.nupkg"
    $edit = { param($path, $change) $json = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json; & $change $json; Write-Json $path $json }
    # After a change of acceptance.json, a forger also corrects its SHA-256 in release.json.
    $reseal = { param($r) & $edit "$r\release.json" { param($j) $j.acceptance = Get-FileSha256 "$r\acceptance.json" } }
    $approve = { param($p, $r)
        New-Item -ItemType Directory "$p\releases\$Release" | Out-Null
        Copy-Item -LiteralPath "$r\release.json" "$p\releases\$Release"
        & $edit "$p\releases\$Release\release.json" { param($j) $j.status = 'approved' }
    }
    $faults = [ordered]@{
        'the pack script changed'            = 'changed since the acceptance: scripts/pack.ps1', { param($p, $r, $e) [IO.File]::AppendAllText("$p\scripts\pack.ps1", "# changed`n") }
        'a test deleted'                     = 'missing since the acceptance: tests/functional/functional.cpp', { param($p, $r, $e) Remove-Item -LiteralPath "$p\tests\functional\functional.cpp" }
        'a file added to the project'        = 'new since the acceptance: scripts/extra.ps1', { param($p, $r, $e) [IO.File]::WriteAllText("$p\scripts\extra.ps1", '# new') }
        'a package changed'                  = "another SHA-256 than in release.json: $runtimeName", { param($p, $r, $e) $b = [IO.File]::ReadAllBytes("$r\$runtimeName"); $b[2000] = $b[2000] -bxor 1; [IO.File]::WriteAllBytes("$r\$runtimeName", $b) }
        'a package and its record changed'   = "not the accepted file: $runtimeName", { param($p, $r, $e) [IO.File]::AppendAllText("$r\$runtimeName", ' '); & $edit "$r\release.json" { param($j) $f = @($j.files | Where-Object name -eq $runtimeName)[0]; $f.sha256 = Get-FileSha256 "$r\$runtimeName"; $f.bytes++ } }
        'the migration evidence dropped'     = 'does not list the evidence E7-migration.json of E7.migration', { param($p, $r, $e) Remove-Item -LiteralPath "$e\E7-migration.json", "$e\E7-migration.txt"; & $edit "$r\acceptance.json" { param($j) foreach ($n in 'E7-migration.json', 'E7-migration.txt') { $j.evidence.PSObject.Properties.Remove($n) } }; & $reseal $r }
        'a check that must run called not applicable' = "E7.functions is 'NOT APPLICABLE'", { param($p, $r, $e) & $edit "$r\acceptance.json" { param($j) $j.checks.'E7.functions'.result = 'NOT APPLICABLE' }; & $reseal $r }
        'a first release after a published one' = "E6.abi-line is 'NOT APPLICABLE', but 8.0.0.1 is published", { param($p, $r, $e) New-Item -ItemType Directory "$p\releases\8.0.0.1" | Out-Null; Write-Json "$p\releases\8.0.0.1\release.json" ([ordered]@{ version = '8.0.0.1'; status = 'published'; abiLine = $acceptance.abiLine; files = @() }); & $edit "$r\acceptance.json" { param($j) $j.checks.'E6.abi-line'.result = 'NOT APPLICABLE' }; & $reseal $r }
        'the ABI check skipped'              = 'E6.abi-line is missing', { param($p, $r, $e) & $edit "$r\acceptance.json" { param($j) $j.checks.PSObject.Properties.Remove('E6.abi-line') }; & $reseal $r }
        'a test not run'                     = "E7.migration is 'NOT RUN'", { param($p, $r, $e) & $edit "$r\acceptance.json" { param($j) $j.checks.'E7.migration'.result = 'NOT RUN' }; & $reseal $r }
        'acceptance.json changed alone'      = 'acceptance.json is not the one of release.json', { param($p, $r, $e) & $edit "$r\acceptance.json" { param($j) $j.clean = $true; $j.build = 'other' } }
        'a failed step called PASSED'        = 'evidence with another SHA-256 than in acceptance.json: E7-result.txt', { param($p, $r, $e) [IO.File]::WriteAllText("$e\E7-result.txt", "PASSED`n") }
        'evidence deleted'                   = 'evidence missing: E6-abi-line.txt', { param($p, $r, $e) Remove-Item -LiteralPath "$e\E6-abi-line.txt" }
        'the migration of another package'   = 'E7-migration.json tested another package', { param($p, $r, $e) if (-not (Test-Path "$e\E7-migration.json")) { return }; & $edit "$e\E7-migration.json" { param($j) @($j.packages | Where-Object version -eq $Release)[0].sha256 = '0' * 64 }; & $edit "$r\acceptance.json" { param($j) $j.evidence.'E7-migration.json' = Get-FileSha256 "$e\E7-migration.json" }; & $reseal $r }
        'status approved without the proofs' = '[cross-machine] no report', { param($p, $r, $e) & $approve $p $r }
        'a report of this same computer'     = 'comes from the computer that built the release', { param($p, $r, $e) & $approve $p $r; Copy-Item -LiteralPath "$e\E7-cross-machine-here.json" "$p\releases\$Release\here.json"; & $edit "$p\releases\$Release\release.json" { param($j) $j.crossMachine = [pscustomobject]@{ status = 'passed'; reports = @([pscustomobject]@{ name = 'here.json'; sha256 = Get-FileSha256 "$p\releases\$Release\here.json" }) } } }
        'approved without a legal review'    = '[legal] ', { param($p, $r, $e) & $approve $p $r }
        'approved without a commit'          = 'is not a commit', { param($p, $r, $e) & $approve $p $r }
        'an approval of other files'         = "not the approved file: $runtimeName", { param($p, $r, $e) & $approve $p $r; & $edit "$p\releases\$Release\release.json" { param($j) @($j.files | Where-Object name -eq $runtimeName)[0].sha256 = '0' * 64 } }
        'no sources archive'                 = 'no archive of the corresponding source code', { param($p, $r, $e) Remove-Item -Path "$r\*-sources.zip" }
        'a package of the tests'             = 'a package of the tests: CnTest.KitA.1.0.0-test.nupkg', { param($p, $r, $e) Copy-Item -LiteralPath "$feed\CnTest.KitA.1.0.0-test.nupkg" $r }
        'a private word in a package'        = "a private word of this computer in: $runtimeName!notes.txt", { param($p, $r, $e) $z = [IO.Compression.ZipFile]::Open("$r\$runtimeName", 'Update'); try { $w = New-Object IO.StreamWriter($z.CreateEntry('notes.txt').Open()); $w.Write("built in $env:USERPROFILE"); $w.Dispose() } finally { $z.Dispose() } }
    }
    # The other control: in a copy with an invented report, invented decisions and a commit, the gate says yes. Without it,
    # a gate that refuses everything would pass the faults below.
    $case = "$Out\gate\approved"; $approval = "$case\project\releases\$Release"
    New-Item -ItemType Directory $case | Out-Null
    Copy-Item -LiteralPath $copy "$case\project" -Recurse
    & $approve "$case\project" $folder
    $report = Read-Report 'E7-cross-machine-here.json'
    $report.otherComputer = $true; $report.tests | Add-Member migration ([pscustomobject]@{ result = 'PASSED'; note = 'invented for this control' })
    Write-Json "$approval\invented.json" $report
    & $edit "$approval\release.json" { param($j)
        $j.crossMachine = [pscustomobject]@{ status = 'passed'; reports = @([pscustomobject]@{ name = 'invented.json'; sha256 = Get-FileSha256 "$approval\invented.json" }) }
        $points = [ordered]@{}; foreach ($match in [regex]::Matches([IO.File]::ReadAllText("$copy\docs\LEGAL-REVIEW.md"), '(?m)^\| (\d+) \|')) { $points[$match.Groups[1].Value] = 'invented for this control' }
        $j.legalReview = [pscustomobject]@{ status = 'done'; points = $points }
    }
    Invoke-Logged 'E8-approved-control.txt' {
        git -C "$case\project" init -q
        git -C "$case\project" -c core.autocrlf=false -c core.safecrlf=false add -A
        git -C "$case\project" -c "user.name=$($project.authors)" -c "user.email=$($project.contact)" -c commit.gpgsign=false commit -q -m 'An invented approval, only for this control'
    }
    $result = & $endGate (& $startGate "$case\project" $folder $evidence "$case\gate.txt")
    if ($result.Code -ne 0 -or -not $result.Text.Contains('PUBLISH CHECK PASSED')) { throw "E8.4: a complete approval is refused: $($result.Text)" }
    $lines += 'a complete approval, invented in a copy: accepted'
    Reset-Folder $case

    # Five at a time: each has its own copy, and each searches all packages.
    $names = @($faults.Keys)
    for ($start = 0; $start -lt $names.Count; $start += 5) {
        $runs = @(foreach ($number in $start..([math]::Min($start + 4, $names.Count - 1))) {
            $case = "$Out\gate\$number"
            New-Item -ItemType Directory "$case\release", "$case\evidence" | Out-Null
            Copy-Item -LiteralPath $copy "$case\project" -Recurse
            Copy-Item -Path "$folder\*" "$case\release"
            Get-ChildItem -LiteralPath $evidence -File | Copy-Item -Destination "$case\evidence"
            [void](& $faults[$names[$number]][1] "$case\project" "$case\release" "$case\evidence")
            [pscustomobject]@{ Fault = $names[$number]; Folder = $case; Run = (& $startGate "$case\project" "$case\release" "$case\evidence" "$case\gate.txt") }
        })
        foreach ($run in $runs) {
            $fault = $run.Fault; $expected = $faults[$fault][0]; $result = & $endGate $run.Run
            if ($fault -eq 'the migration of another package' -and -not (Test-Path -LiteralPath "$evidence\E7-migration.json")) { $lines += "$fault : not possible, there is no earlier version"; continue }
            $hit = @($result.Reasons | Where-Object { $_.Contains($expected) })
            if ($result.Code -eq 0 -or -not $hit) { throw "E8.4: $fault : not refused for '$expected' (exit code $($result.Code)): $($result.Reasons -join '; ')$(if (-not $result.Reasons) { $result.Text })" }
            $lines += "$($fault.PadRight(36)) refused: $($hit[0])"
        }
        foreach ($run in $runs) { Reset-Folder $run.Folder }
    }
    Write-Evidence 'E8-gate.txt' $lines
    $summary += "E8.3 record        passed; $Release, commit $($record.commit)$(if (-not $record.clean) { ' WITH UNCOMMITTED CHANGES' })", "E8.4 gate          passed; the candidate has no technical reason; $($faults.Count) forged or incomplete releases refused: E8-gate.txt", "     the release folder: $folder"
    Write-Evidence 'E8-summary.txt' $summary
}

# === Steps =======================================================================================

$order = 'E0', 'E1', 'E2', 'E3', 'E4', 'E5', 'E6', 'E7', 'E8'
$recipe = Get-RecipeSha256 $Config
$inputs = Get-TableSha256 (Get-InputTable)

function Assert-Before([string]$Name) {
    $index = [array]::IndexOf($order, $Name)
    if ($index -eq 0) { return }
    $before = $order[$index - 1]
    $file = "$evidence\$before-result.txt"
    $result = if (Test-Path -LiteralPath $file) { @(Get-Content -LiteralPath $file) } else { @('NOT RUN', '') }
    if ($result[0] -ne 'PASSED') { throw "$Name needs $before, and $before is: $($result[0])" }
    if ($result[1] -ne "build files $recipe") { throw "the build files changed after $before passed: start again with E0" }
    # While the project is worked on, a step may run after a change of a script. E8 accepts a release only when no file changed.
    if ($Name -eq 'E8') { foreach ($step in $order[0..7]) { $lines = @(Get-Content -LiteralPath "$evidence\$step-result.txt"); if ($lines[2] -ne "inputs $inputs") { throw "a file of the project changed after $step passed: start again with E0" } } }
}

# The evidence of an earlier try is kept, never deleted. The later steps used the old result, so they move too.
function Move-OldEvidence([string]$Name) {
    $names = $order[[array]::IndexOf($order, $Name)..($order.Count - 1)]
    $old = @(Get-ChildItem -LiteralPath $evidence -File | Where-Object { $names -contains ($_.Name -split '-')[0] })
    if ($old.Count -eq 0) { return }
    $folder = "$evidence\before-$(Get-Date -Format yyyyMMdd-HHmmss)"
    New-Item -ItemType Directory -Force $folder | Out-Null
    $old | Move-Item -Destination $folder
}

function Invoke-Step([string]$Name) {
    Assert-Before $Name
    Move-OldEvidence $Name
    $result = 'PASSED'
    $checks.Clear()
    try {
        Write-Host "=== $Name ==="
        if ($Name -ne 'E0') { & "$PSScriptRoot\enter-msvc.ps1" -Config $Config; $env:VCPKG_ROOT = $Vcpkg }
        & "Invoke-$Name" | Out-Host
        $absent = @($RequiredChecks.Keys | Where-Object { $_.StartsWith("$Name.") -and -not $checks.Contains($_) })
        if ($absent) { throw "not proved: $($absent -join ', ')" }
        foreach ($id in $checks.Keys | Where-Object { $checks[$_].result -eq 'PASSED' }) { foreach ($pattern in $RequiredEvidence[$id]) { if (-not (Test-Path -Path "$evidence\$pattern")) { throw "$id has no evidence $pattern" } } }
    }
    catch { $result = "FAILED: $_"; Write-Host "$($_.ScriptStackTrace)" }
    # A release folder exists only when all of E8 passed, the test of the gate included.
    if ($Name -eq 'E8' -and $result -ne 'PASSED' -and (Test-Path -LiteralPath "$Out\release")) { Reset-Folder "$Out\release-refused"; Rename-Item -LiteralPath "$Out\release" 'release-refused' }
    [IO.File]::WriteAllLines("$evidence\$Name-result.txt", [string[]]@($result, "build files $recipe", "inputs $inputs", "$(Get-Date -Format s)"))
    [IO.File]::WriteAllText("$evidence\$Name-checks.json", (ConvertTo-Json $checks -Depth 4))
    $sums = Get-ChildItem -LiteralPath $evidence -File | Where-Object Name -ne 'SHA256SUMS' | ForEach-Object { "$(Get-FileSha256 $_.FullName)  $($_.Name)" }
    [IO.File]::WriteAllLines("$evidence\SHA256SUMS", [string[]]@($sums))
    Write-Host "=== $Name $result"
    $result -eq 'PASSED'
}

Show-Build   # after an interrupted E3
Push-Location -LiteralPath $root
try {
    foreach ($name in $(if ($Step -eq 'All') { $order } else { $Step })) {
        if (-not (Invoke-Step $name)) {
            Write-Host "Stopped. The evidence is in $evidence. Do not work around the failure: correct its cause."
            exit 1
        }
    }
    Write-Host "The evidence is in $evidence."
}
finally { Pop-Location }
exit 0
