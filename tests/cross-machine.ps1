<#
.SYNOPSIS
    The tests of a candidate on another computer, from the folder "cross-machine" that scripts/validate.ps1 (step E7)
    makes. Needs no compiler, no vcpkg and no repository. Installs nothing.

.DESCRIPTION
    Copy the whole folder to the other computer and run it there. It checks that the packages are the files of the
    candidate, then:
    functions     functional.exe with the DLLs and resources of the package: the same results as on the first computer
    graphics      the three checks of functional.exe that draw. -NoGraphics, for a computer without a suitable driver
                  (a virtual machine, a server): they may fail, the report says "not run", and another computer must do it.
                  A software renderer (OpenGL vendor Microsoft or Mesa) is "not run" too, also when every picture is right
    runtime       runtime-check.exe: the DLLs that Windows really loaded, their folder and their SHA-256
    migration     every change of the version in .NET projects (tests/migration.ps1); needs the .NET 10 SDK, and is
                  "not run" without it or with -NoMigration. The Runtime needs no download; NuGet may ask nuget.org for packs of .NET.

    The report has no name, user or path of the computer: only the version of Windows, the number of processors, the
    vendor of OpenGL, the version of the Visual C++ runtime and whether it is another computer than the one of the build. A person copies it to
    releases/<version>/ and lists it in release.json (crossMachine): docs/RELEASING.md.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File cross-machine.ps1 -Report windows-10.json
#>
param([Parameter(Mandatory = $true)][string]$Report, [string]$Work = "$env:TEMP\cascadenative-cross-machine", [switch]$NoGraphics, [switch]$NoMigration)
$ErrorActionPreference = 'Stop'
$kit = $PSScriptRoot
. "$kit\project\scripts\common.ps1"
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $Work) { throw "$Work exists already: give -Work, a new folder" }
$plan = Get-Content -LiteralPath "$kit\kit.json" -Raw | ConvertFrom-Json
$Report = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Report)
New-Item -ItemType Directory $Work, "$Work\run" | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
$results = [ordered]@{}; $notRun = @(); $graphics = 'rendering', 'meshvs', 'd3dhost'
function Add-Result([string]$Name, [bool]$Passed, [string]$Note) { $results[$Name] = [ordered]@{ result = $(if ($Passed) { 'PASSED' } else { 'FAILED' }); note = $Note }; "$Name : $($results[$Name].result)  $Note" }

# The files that were copied: every one, and no other content.
$bad = @(foreach ($file in $plan.files) { $path = "$kit\$($file.name)"; if (-not (Test-Path -LiteralPath $path)) { "missing: $($file.name)" } elseif ((Get-FileSha256 $path) -ne $file.sha256) { "changed: $($file.name)" } })
Add-Result 'files' (-not $bad) "$(@($plan.files).Count) files$(if ($bad) { ": $($bad -join ', ')" })"
if ($bad) { throw 'the folder is not the one that the build made' }

$runtime = "$kit\packages\$($plan.runtime)"
$zip = [IO.Compression.ZipFile]::OpenRead($runtime)
try {
    foreach ($entry in $zip.Entries | Where-Object { $_.FullName -match '^(runtimes/win-x64/native/|resources/|buildTransitive/cascadenative-[^/]+\.files\.txt$)' -and $_.Name }) {
        $path = Join-Path "$Work\run" (($entry.FullName -replace '^(runtimes/win-x64/native|resources|buildTransitive)/', '') -replace '/', '\')
        New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path)
    }
}
finally { $zip.Dispose() }
Copy-Item -Path "$kit\programs\*.exe" "$Work\run"

# A clean PATH: only Windows and the folder of the program can give a DLL.
$saved = $env:PATH; $env:PATH = "$env:SystemRoot\System32"
try {
    $ErrorActionPreference = 'Continue'
    $text = @(& "$Work\run\functional.exe" "$Work\functional.json" "$Work\functional" 2>&1 | ForEach-Object { "$_" }); $code = $LASTEXITCODE
    $text | Select-Object -Last 5
    $passed = 0; $failed = @('no report'); $drawn = @(); $vendor = 'unknown'
    if (Test-Path -LiteralPath "$Work\functional.json") {
        $checks = @((Get-Content -LiteralPath "$Work\functional.json" -Raw | ConvertFrom-Json).checks)
        $passed = @($checks | Where-Object passed).Count; $failed = @($checks | Where-Object { -not $_.passed } | ForEach-Object name)
        $drawn = @($checks | Where-Object { $_.passed -and $_.name -in $graphics } | ForEach-Object name)
        $vendor = @($checks | Where-Object name -eq 'rendering' | ForEach-Object { [regex]::Match($_.detail, 'OpenGL vendor (.+)$').Groups[1].Value } | Where-Object { $_ }) + 'unknown' | Select-Object -First 1
    }
    $notDrawn = @($failed | Where-Object { $_ -in $graphics }); $failed = @($failed | Where-Object { $_ -notin $graphics })
    if ($drawn.Count -eq $graphics.Count -and $vendor -match '^(microsoft|mesa|unknown)') { $notRun += "graphics: drawn without an error, but not by a graphics card (OpenGL vendor: $vendor)" }
    elseif ($drawn.Count -eq $graphics.Count) { Add-Result 'graphics' $true "$($drawn -join ', '); OpenGL vendor: $vendor" }
    elseif ($NoGraphics) { $notRun += "graphics: failed without a suitable driver: $($notDrawn -join ', ')" }
    else { Add-Result 'graphics' $false "failed: $($notDrawn -join ', ')" }
    Add-Result 'functions' (($code -eq 0) -eq ($notDrawn.Count -eq 0) -and $passed + $notDrawn.Count -eq $plan.functions -and -not $failed) "exit code $code, $($passed - $drawn.Count) of $($plan.functions - $graphics.Count) checks$(if ($failed) { "; failed: $($failed -join ', ')" })"
    $text = @(& "$Work\run\runtime-check.exe" strict "$Work\run\$($plan.library)" 2>&1 | ForEach-Object { "$_" }); $code = $LASTEXITCODE
    Add-Result 'runtime' ($code -eq 0) "exit code $code"
    if ($code -ne 0) { $text }
}
finally { $env:PATH = $saved; $ErrorActionPreference = 'Stop' }

$sdks = @(if (Get-Command dotnet -ErrorAction SilentlyContinue) { & dotnet --list-sdks })
if ($NoMigration) { $notRun += 'migration: -NoMigration' }
elseif (-not ($sdks -match '^10\.')) { $notRun += 'migration: no .NET 10 SDK' }
else {
    # Without an earlier version, migration.ps1 starts from a changed copy of the candidate.
    $earlier = @(if (Test-Path -LiteralPath "$kit\previous") { Get-ChildItem -LiteralPath "$kit\previous" -Filter '*.nupkg' | ForEach-Object FullName }) -join ','
    $previous = @(if ($earlier) { '-Previous', $earlier })
    & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File "$kit\project\tests\migration.ps1" -Work "$Work\migration" -Candidate $runtime @previous -Report "$Work\migration.json" -Parallel 4 | Select-Object -Last 8
    $code = $LASTEXITCODE
    $migration = if (Test-Path -LiteralPath "$Work\migration.json") { Get-Content -LiteralPath "$Work\migration.json" -Raw | ConvertFrom-Json }
    Add-Result 'migration' ($code -eq 0 -and $migration.checks -gt 0) "$($migration.checks) checks, $($migration.failed) failed; not run: $(@($migration.notRun).Count)"
}

$redistributable = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue
$other = (Get-ComputerMark $plan.salt) -ne $plan.computer
$record = [ordered]@{
    schema = 1; version = $plan.version; otherComputer = $other
    result = $(if (@($results.Values | Where-Object result -ne 'PASSED')) { 'FAILED' } else { 'PASSED' })
    windows = [Environment]::OSVersion.Version.ToString(); processors = [Environment]::ProcessorCount
    vcRuntime = "$($redistributable.Version)"; dotnetSdks = @($sdks | ForEach-Object { ($_ -split ' ')[0] })
    packages = $plan.packages; tests = $results; notRun = $notRun; date = (Get-Date -Format s)
}
[IO.File]::WriteAllText($Report, (($record | ConvertTo-Json -Depth 6) + "`n"), (New-Object Text.UTF8Encoding($false)))
"$($record.result)$(if (-not $other) { ', BUT ON THE COMPUTER OF THE BUILD: it does not count as another computer' })$(if ($notRun) { "; not run: $($notRun -join '; ')" })"
"the report: $Report"
exit [int]($record.result -ne 'PASSED')
