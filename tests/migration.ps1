<#
.SYNOPSIS
    The permanent regression test of installing, upgrading, downgrading, changing the line of and removing the
    Runtime package. The criterion is always the list of the files in the output and their SHA-256.

.DESCRIPTION
    A program is built, built again and published after each change of the version, without "clean". After each
    command, every CascadeNative file of the output must be the one of the package, byte for byte, none missing and
    none left over, and the files of another package and of the user must still be there. That the build succeeds or
    that the program runs proves nothing here: in 8.0.2.1-preview.2 both were true with 40 of 53 DLLs of the version
    before.

    Without -Candidate: small fake packages with the real build targets. Same names, same sizes and one time stamp
    for different contents: the worst case. With -Candidate and -Previous: the real packages of a release and of
    every version before it. A package from before the list of files (buildTransitive/cascadenative-<line>.files.txt)
    cannot clean up behind the candidate; its content is then also packed again with the build targets of the
    candidate and the time stamps of the candidate, for the way back.

    Without an earlier version, or without one that has a DLL of the same name, a changed copy of the candidate takes its
    place, so that the faults are always tested.

    Cases, each with and without RuntimeIdentifier:
      direct     one program that references the package
      library    a program, a class library that references the package
      solution   three programs, two of them with one output folder, and two libraries, built in parallel
      shared     two programs with two versions, in one folder and in two; several processes that build into one folder
      requests   two projects ask for the same program in one parallel build, while the step of the package waits
      faults     damaged outputs, a conflicting package, "clean", --no-build, options, hard links, a damaged cache

    Exit code 0: every check passed. -Report gets the result as JSON, with the SHA-256 of the packages.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\migration.ps1 -Work out\migration
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\migration.ps1 -Work out\migration -Candidate <new>.nupkg -Previous <old>.nupkg
#>
param(
    [Parameter(Mandatory = $true)][string]$Work,
    [string]$Candidate,
    [string[]]$Previous = @(),
    [string]$Report,
    [string]$NetPacks,            # a folder of .nupkg files of .NET, for the single-file program
    [string[]]$Only = @('direct', 'library', 'solution', 'shared', 'requests', 'faults'),   # a part of the cases, to share the work
    [int]$Parallel = 4,
    [string]$Targets,             # another buildTransitive folder for the fake packages: to see this test fail
    [string]$Case                 # set by the script itself: one case, in its own process
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$Previous = @($Previous | ForEach-Object { $_ -split ',' } | Where-Object { $_ })   # powershell -File gives "a,b" as one text
. "$root\scripts\common.ps1"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$id = 'CascadeNative.Runtime.win-x64'

# === One case ====================================================================================

if ($Case) {
    $kind, $rid = $Case -split '\+'
    $here = "$Work\$kind-$(if ($rid) { 'rid' } else { 'norid' })"
    $plan = Get-Content -LiteralPath "$Work\plan.json" -Raw | ConvertFrom-Json
    $results = New-Object Collections.ArrayList
    $env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'; $env:DOTNET_NOLOGO = '1'; $env:MSBUILDDISABLENODEREUSE = '1'; $env:DOTNET_CLI_USE_MSBUILD_SERVER = '0'; $env:UseSharedCompilation = 'false'
    # One package folder for each case: a case damages it.
    $env:NUGET_PACKAGES = "$here\packages"; $env:NUGET_HTTP_CACHE_PATH = "$here\http"
    Remove-Item Env:\Platform -ErrorAction SilentlyContinue
    $native = if ($rid) { '' } else { 'runtimes\win-x64\native' }

    function Get-Table([string]$Version) {
        $table = @{}
        if ($Version -ne 'none') { foreach ($property in @($plan.packages | Where-Object version -eq $Version)[0].files.PSObject.Properties) { $table[$property.Name] = $property.Value } }
        $table
    }
    function Add-Result([string]$Name, [string[]]$Problems, [string]$Note = '') {
        [void]$results.Add([pscustomobject]@{ case = $Case; name = $Name; passed = -not $Problems; problems = @($Problems | Select-Object -First 8); note = $Note })
        "$(if ($Problems) { 'FAILED' } else { 'passed' })  $Case  $Name$(if ($Problems) { ": $(@($Problems).Count) problems: $(($Problems | Select-Object -First 4) -join '; ')" })$(if ($Note) { "  ($Note)" })"
    }
    function Invoke-Net([string[]]$Arguments, [switch]$MayFail) {
        $ErrorActionPreference = 'Continue'
        $all = $Arguments + @('-c', 'Release', '-nr:false', '-v:m')
        if ($rid) { $all += "-p:TestRid=$rid" }
        Push-Location -LiteralPath $here
        try { $text = @(& dotnet @all 2>&1 | ForEach-Object { "$_" }) -join "`n"; $code = $LASTEXITCODE } finally { Pop-Location }
        [IO.File]::AppendAllText("$here\log.txt", "> dotnet $($all -join ' ')`n$text`nexit code $code`n`n")
        if ($code -ne 0 -and -not $MayFail) { throw "dotnet $($all -join ' ') failed: $(($text -split "`n" | Where-Object { $_ -match 'error' } | Select-Object -First 2) -join ' ')" }
        [pscustomobject]@{ Code = $code; Text = $text }
    }
    function Write-File([string]$Path, [string]$Text) { New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null; [IO.File]::WriteAllText($Path, $Text) }
    function Write-Project([string]$Name, [string]$Items, [switch]$Program, [string]$Properties = '') {
        Write-File "$here\$Name\$Name.csproj" ("<Project Sdk=`"Microsoft.NET.Sdk`"><PropertyGroup><TargetFramework>$($plan.framework)</TargetFramework>$(if ($Program) { '<OutputType>Exe</OutputType><SelfContained>false</SelfContained><PublishDir>$(MSBuildProjectDirectory)\pub\</PublishDir><RuntimeIdentifier Condition="''$(TestRid)'' != ''''">$(TestRid)</RuntimeIdentifier>' })$Properties</PropertyGroup><ItemGroup>$Items</ItemGroup></Project>")
        Write-File "$here\$Name\Code.cs" $(if ($Program) { 'System.Console.WriteLine(1);' } else { "public class $Name { }" })
    }
    $runtime = "<PackageReference Include=`"$id`" Version=`"[`$(RtV)]`" Condition=`"'`$(RtV)' != 'none'`" />"
    # Another package, with a DLL that has the suffix of the line: never ours to delete.
    $foreign = '<PackageReference Include="CnTest.Foreign" Version="1.0.0" />'
    $conflict = '<PackageReference Include="CnTest.Conflict" Version="1.0.0" Condition="''$(Conflict)'' == ''true''" />'

    New-Item -ItemType Directory -Force $here | Out-Null
    $net = if ($plan.netPacks) { "<add key=`"net`" value=`"$($plan.netPacks)`" />" }
    Write-File "$here\nuget.config" "<configuration><packageSources><clear /><add key=`"feed`" value=`"..\feed`" />$net</packageSources><fallbackPackageFolders><clear /></fallbackPackageFolders></configuration>"
    Copy-Item "$PSScriptRoot\dotnet-consumer\global.json" $here
    Write-File "$here\Directory.Build.props" '<Project />'; Write-File "$here\Directory.Build.targets" '<Project />'
    switch ($kind) {
        'library' {
            Write-Project 'LibA' $runtime
            Write-Project 'App' ('<ProjectReference Include="..\LibA\LibA.csproj" />' + $foreign) -Program
            $target = 'App\App.csproj'; $programs = @{ App = '' }
        }
        'solution' {
            $shared = '<AppendTargetFrameworkToOutputPath>false</AppendTargetFrameworkToOutputPath><AppendRuntimeIdentifierToOutputPath>false</AppendRuntimeIdentifierToOutputPath><OutputPath>..\shared\</OutputPath>'
            Write-Project 'LibA' $runtime
            Write-Project 'LibB' ('<ProjectReference Include="..\LibA\LibA.csproj" />' + $runtime)
            Write-Project 'App' ('<ProjectReference Include="..\LibA\LibA.csproj" /><ProjectReference Include="..\LibB\LibB.csproj" />' + $foreign) -Program
            Write-Project 'One' ('<ProjectReference Include="..\LibB\LibB.csproj" />' + $foreign) -Program -Properties $shared
            Write-Project 'Two' ($runtime + $foreign) -Program -Properties $shared
            Write-File "$here\All.slnx" '<Solution><Project Path="LibA/LibA.csproj" /><Project Path="LibB/LibB.csproj" /><Project Path="App/App.csproj" /><Project Path="One/One.csproj" /><Project Path="Two/Two.csproj" /></Solution>'
            $target = 'All.slnx'; $programs = @{ App = ''; One = 'shared'; Two = 'shared' }
        }
        'shared' {
            $other = $runtime.Replace('RtV', 'RtW')
            $shared = '<AppendTargetFrameworkToOutputPath>false</AppendTargetFrameworkToOutputPath><AppendRuntimeIdentifierToOutputPath>false</AppendRuntimeIdentifierToOutputPath><OutputPath>..\shared\</OutputPath>'
            foreach ($name in 'One', 'Two', 'Three') { Write-Project $name ($(if ($name -eq 'Two') { $other } else { $runtime }) + $foreign) -Program -Properties $shared }
            Write-Project 'OwnA' ($runtime + $foreign) -Program
            Write-Project 'OwnB' ($other + $foreign) -Program
            Write-File "$here\Own.slnx" '<Solution><Project Path="OwnA/OwnA.csproj" /><Project Path="OwnB/OwnB.csproj" /></Solution>'
            $programs = @{ One = 'shared'; Two = 'shared'; Three = 'shared'; OwnA = ''; OwnB = '' }
        }
        'requests' {
            # MSBuild has one instance of App for both requests. While a target of the first one waits, the second one goes on
            # and skips what is finished. "passed" says that a request came to a target that must run after the step.
            Write-Project 'App' ($runtime + $foreign) -Program
            $hold = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File &quot;$here\hold.ps1&quot;"
            $hooks = "<Target Name=`"TestPassed`" AfterTargets=`"`$(TestAfter)`" Condition=`"'`$(TestAfter)' != ''`"><Touch Files=`"$here\passed.txt`" AlwaysCreate=`"true`" /></Target>"
            # A target of the user at the same place as the step of the package, and before it.
            $hooks += "<Target Name=`"TestUser`" AfterTargets=`"CopyFilesToOutputDirectory`" Condition=`"'`$(TestHold)' == 'user'`"><Exec Command=`"$hold`" YieldDuringToolExecution=`"true`" /></Target>"
            $file = "$here\App\App.csproj"; Write-File $file ([IO.File]::ReadAllText($file).Replace('</Project>', "$hooks</Project>"))
            # Two lists of targets, as from a solution and from a project reference: MSBuild joins two equal requests.
            foreach ($name in 'First', 'Second') { Write-File "$here\$name.proj" "<Project><Target Name=`"Ask`"><Touch Files=`"$here\asked-$name.txt`" AlwaysCreate=`"true`" /><MSBuild Projects=`"App\App.csproj`" Targets=`"`$(Verb)$(if ($name -eq 'Second') { ';GetTargetPath' })`" /></Target></Project>" }
            Write-File "$here\Both.proj" '<Project><Target Name="Build"><MSBuild Projects="First.proj;Second.proj" Targets="Ask" BuildInParallel="true" /></Target></Project>'
            # It waits for both requests, then until the second one has passed, or 4 seconds: a correct step does not let it pass.
            Write-File "$here\hold.ps1" ('$d = $PSScriptRoot; $end = (Get-Date).AddSeconds(60)' + "`n" + 'while (-not ((Test-Path "$d\asked-First.txt") -and (Test-Path "$d\asked-Second.txt"))) { if ((Get-Date) -gt $end) { exit 1 }; Start-Sleep -Milliseconds 50 }' + "`n" + '$end = (Get-Date).AddSeconds(4); while (-not (Test-Path "$d\passed.txt") -and (Get-Date) -lt $end) { Start-Sleep -Milliseconds 50 }' + "`n" + '[IO.File]::WriteAllText("$d\held.txt", "$(Test-Path "$d\passed.txt")")')
            $target = 'App\App.csproj'; $programs = @{ App = '' }
        }
        default {
            Write-Project 'App' ($runtime + $foreign + $conflict) -Program
            $target = 'App\App.csproj'; $programs = @{ App = '' }
        }
    }
    function Get-Output([string]$Name, [string]$Verb) {
        if ($Verb -eq 'publish') { "$here\$Name\pub" } elseif ($programs[$Name]) { "$here\$($programs[$Name])" } else { "$here\$Name\bin\Release\$($plan.framework)$(if ($rid) { "\$rid" })" }
    }
    # The files that are not ours: of the other package, and two that a user put there.
    function Get-UserFiles([string]$Folder) { "$Folder\MyOwn-$($plan.line).dll", "$Folder\resources-$($plan.line)\mine\my file.txt" }
    function Add-UserFiles([string]$Folder) { foreach ($file in Get-UserFiles $Folder) { Write-File $file 'of the user' } }
    $allow = @("CnForeign-$($plan.line).dll", "MyOwn-$($plan.line).dll", "resources-$($plan.line)/mine/my file.txt")
    function Test-Output([string]$Output, [string]$Version, [bool]$User) {
        $folder = Join-Path $Output $native
        Test-RuntimeFolder $folder (Get-Table $Version) $allow
        if (-not (Test-Path -LiteralPath "$folder\CnForeign-$($plan.line).dll")) { 'deleted: the DLL of another package' }
        if ($User) { foreach ($file in Get-UserFiles $folder) { if (-not (Test-Path -LiteralPath $file) -or [IO.File]::ReadAllText($file) -ne 'of the user') { "deleted or changed: the file of the user $(Split-Path $file -Leaf)" } } }
        # The record says what is there, and names the version.
        $records = @(Get-ChildItem -LiteralPath $folder -Filter 'cascadenative-*.files.txt')
        $legacy = $Version -ne 'none' -and @($plan.packages | Where-Object version -eq $Version)[0].legacy
        if ($Version -eq 'none') { if ($records) { "the record of a removed package: $($records.Name)" } }
        elseif (-not $legacy) {
            if ($records.Count -ne 1) { "$($records.Count) records" }
            elseif ((Read-RuntimeFileList ([IO.File]::ReadAllText($records[0].FullName))).version -ne $Version) { 'the record names another version' }
        }
        # Nowhere else: a second copy in the output root of a program without RuntimeIdentifier, for example.
        if ($native) { foreach ($problem in Test-RuntimeFolder $Output @{}) { "in the wrong folder, $problem" } }
    }
    function Get-Times([string]$Output) { $times = @{}; Get-ChildItem -LiteralPath $Output -Recurse -File | Where-Object { $_.FullName -match '-cn\d+' } | ForEach-Object { $times[$_.FullName] = "$($_.LastWriteTimeUtc.Ticks) $($_.CreationTimeUtc.Ticks)" }; $times }

    function Get-Warnings([string]$Text) { @([regex]::Matches($Text, '(warning|error) CN\d+: [^\r\n]{0,160}') | ForEach-Object Value | Sort-Object -Unique) }

    try {
        if ($kind -eq 'shared') {
            $old, $new = $plan.pair
            if (-not $old) { Add-Result 'shared' @() 'NOT RUN: every earlier version has the same DLLs as the candidate'; throw 'no pair' }
            # Two versions, two folders, one parallel build: no project touches the other one.
            for ($round = 1; $round -le 2; $round++) {
                $a, $b = if ($round -eq 1) { $old, $new } else { $new, $old }
                foreach ($verb in 'build', 'publish') {
                    $text = (Invoke-Net @($verb, 'Own.slnx', "-p:RtV=$a", "-p:RtW=$b", '-m')).Text
                    Add-Result "two versions, two folders, round $round, $verb" (@(Test-Output (Get-Output 'OwnA' $verb) $a $false) + @(Test-Output (Get-Output 'OwnB' $verb) $b $false) + @(Get-Warnings $text))
                }
            }
            # Two versions, one folder: the last build decides, all its files are of one version, and from the second
            # build of a project on it says so. A change of the version of all of them is no conflict.
            $output = "$here\shared"
            $steps = @(
                @('One', $old, $false), @('Two', $new, $false), @('One', $old, $true), @('Two', $new, $true),
                @('One', $new, $false), @('Two', $new, $false), @('One', $old, $false), @('Two', $old, $false), @('One', $old, $false)
            )
            $number = 0
            foreach ($step in $steps) {
                $number++
                $name, $version, $conflict = $step
                $warnings = @(Get-Warnings (Invoke-Net @('build', "$name\$name.csproj", "-p:RtV=$version", "-p:RtW=$version")).Text)
                $problems = @(Test-Output $output $version $false)
                if ($conflict -and -not @($warnings -like 'warning CN0004*')) { $problems += 'no warning CN0004' }
                if (-not $conflict) { $problems += $warnings } else { $problems += @($warnings -notlike 'warning CN0004*') }
                Add-Result "one folder $number, $name with $version$(if ($conflict) { ', the conflict is named' })" $problems
            }
            # The same for the publish folder.
            $to = "-p:PublishDir=$here\pubshared\"
            foreach ($step in @(, @('One', $old, $false)) + @(, @('Two', $new, $false)) + @(, @('One', $old, $true))) {
                $name, $version, $conflict = $step
                $warnings = @(Get-Warnings (Invoke-Net @('publish', "$name\$name.csproj", "-p:RtV=$version", "-p:RtW=$version", $to)).Text)
                $named = [bool]@($warnings | Where-Object { $_ -match 'CN0004.*into the publish folder' })
                Add-Result "one publish folder, $name with $version$(if ($conflict) { ', the conflict is named' })" (@(Test-Output "$here\pubshared" $version $false) + @(if ($named -ne $conflict) { "CN0004 for the publish folder: $named" }))
            }
            # Several processes at once into one folder are not supported. What must hold: a folder that is not exact has
            # a process that failed, and the next build alone repairs it.
            foreach ($name in 'One', 'Two', 'Three') { [void](Invoke-Net @('build', "$name\$name.csproj", "-p:RtV=$old", "-p:RtW=$old")) }
            $hit = 0
            for ($round = 1; $round -le 4; $round++) {
                $version = if ($round % 2) { $new } else { $old }
                $runs = @(foreach ($name in 'One', 'Two', 'Three') {
                    $arguments = @('build', "$name\$name.csproj", "-p:RtV=$version", "-p:RtW=$version", '-c', 'Release', '-nr:false', '-v:m'); if ($rid) { $arguments += "-p:TestRid=$rid" }
                    $run = Start-Process dotnet -ArgumentList $arguments -WorkingDirectory $here -WindowStyle Hidden -PassThru -RedirectStandardOutput "$here\process-$round-$name.txt" -RedirectStandardError "$here\process-$round-$name.err"
                    [void]$run.Handle; $run
                })
                foreach ($run in $runs) { $run.WaitForExit() }
                $bad = @($runs | Where-Object ExitCode -ne 0).Count
                if ($bad) { $hit++ }
                $left = @(Test-Output $output $version $false)
                Add-Result "three processes at once, round $round : never a wrong folder without an error" @(if ($left -and -not $bad) { $left }) "$bad processes failed, $($left.Count) problems in the folder"
                [void](Invoke-Net @('build', 'One\One.csproj', "-p:RtV=$version", "-p:RtW=$version"))
                Add-Result "three processes at once, round $round : the next build repairs" @(Test-Output $output $version $false)
            }
        }
        elseif ($kind -eq 'requests') {
            # Without the correction, the second request deleted the resources of the build before, because the step had not
            # recorded them yet (IncrementalClean), or went on with a folder that was not exact yet.
            # What waits: a target of the user before the step, or the step itself for the output folder, for the list of files to
            # publish, for the publish folder.
            foreach ($try in @(, @('build', 'user', $plan.pair[1])) + @(, @('build', 'output', $plan.held)) + @(, @('publish', 'list', $plan.held)) + @(, @('publish', 'folder', $plan.held))) {
                $verb, $where, $version = $try
                $output = Get-Output 'App' $verb; $folder = Join-Path $output $native
                $after = if ($verb -eq 'build') { 'IncrementalClean' } else { 'ComputeAndCopyFilesToPublishDirectory' }
                # Twice: the removal of old files needs the list of the build before.
                foreach ($round in 1, 2) { [void](Invoke-Net @($verb, $target, "-p:RtV=$version")) }
                Add-UserFiles $folder
                foreach ($round in 1, 2) {
                    Remove-Item "$here\asked-*.txt", "$here\passed.txt", "$here\held.txt" -ErrorAction SilentlyContinue
                    $result = Invoke-Net @('build', 'Both.proj', '-m:4', "-p:RtV=$version", "-p:TestHold=$where", "-p:TestAfter=$after", "-p:TestHoldScript=$here\hold.ps1", "-p:Verb=$verb", '-p:Configuration=Release') -MayFail
                    $problems = @(Test-Output $output $version $true) + @(Get-Warnings $result.Text)
                    if ($result.Code) { $problems += "exit code $($result.Code)" }
                    if (-not (Test-Path -LiteralPath "$here\held.txt")) { $problems += 'this test did not hold the step' }
                    elseif ($where -ne 'user' -and [IO.File]::ReadAllText("$here\held.txt") -eq 'True') { $problems += 'the second request passed the step before its end' }
                    Add-Result "two requests, $verb $round, waiting: $where, $version" $problems
                }
                if ($verb -eq 'build') {
                    [void](Invoke-Net @('clean', $target, "-p:RtV=$version"))
                    Add-Result "two requests, clean after $where, $version" @(Get-ChildItem -LiteralPath $folder -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match '-cn\d+' -and $_.Name -notin 'my file.txt', "MyOwn-$($plan.line).dll" } | ForEach-Object { "still there: $($_.Name)" })
                }
            }
        }
        elseif ($kind -ne 'faults') {
            $number = 0
            foreach ($version in $plan.sequence) {
                $number++
                $step = "$number $version"
                foreach ($verb in 'build', 'publish') {
                    $text = (Invoke-Net @($verb, $target, "-p:RtV=$version", '-m')).Text
                    # A change of the version is normal work: no warning.
                    Add-Result "$step $verb without a warning" @(Get-Warnings $text)
                    $legacy = $version -ne 'none' -and @($plan.packages | Where-Object version -eq $version)[0].legacy
                    foreach ($name in $programs.Keys) {
                        $output = Get-Output $name $verb
                        $problems = @(Test-Output $output $version ($number -gt 1))
                        # A package from before the list of files, first in the sequence, is only the start.
                        if ($legacy) { Add-Result "$step $verb $name" @() "start, from before the list of files; $($problems.Count) problems" } else { Add-Result "$step $verb $name" $problems }
                        if ($number -eq 1) { Add-UserFiles (Join-Path $output $native) }
                    }
                    # The same command again writes nothing.
                    if (-not $legacy) {
                        $times = @{}; foreach ($name in $programs.Keys) { $times[$name] = Get-Times (Get-Output $name $verb) }
                        [void](Invoke-Net @($verb, $target, "-p:RtV=$version", '-m'))
                        foreach ($name in $programs.Keys) {
                            $after = Get-Times (Get-Output $name $verb)
                            Add-Result "$step $verb again $name" @($times[$name].Keys | Where-Object { $after[$_] -ne $times[$name][$_] } | ForEach-Object { "written again: $(Split-Path $_ -Leaf)" })
                        }
                    }
                }
                # A class library has nothing in its output; the .NET SDK does put the DLLs into its publish folder.
                foreach ($library in Get-ChildItem -LiteralPath $here -Directory -Filter 'Lib*') {
                    $bin = "$($library.FullName)\bin\Release\$($plan.framework)"
                    $found = @(Get-ChildItem -LiteralPath $bin -Recurse -File | Where-Object { $_.FullName -match '-cn\d+' -and $_.FullName -notlike "$bin\publish\*" })
                    # 8.0.2.1-preview.2 did that: as a start it is not judged, but the next version must clean it up.
                    if ($legacy) { Add-Result "$step output of $($library.Name)" @() "start, from before the list of files; $($found.Count) files" }
                    else { Add-Result "$step output of $($library.Name)" @(if ($found) { "$($found.Count) files in the output of a class library" }) }
                    if ($kind -eq 'solution' -and -not $legacy) { Add-Result "$step publish of $($library.Name)" @(Test-RuntimeFolder "$bin\publish\runtimes\win-x64\native" (Get-Table $version)) }
                }
            }
        }
        else {
            $old, $new = $plan.pair
            if (-not $old) { Add-Result 'faults' @() 'NOT RUN: every earlier version has the same DLLs as the candidate'; throw 'no pair' }
            $oldTable = Get-Table $old; $newTable = Get-Table $new
            $output = Get-Output 'App' 'build'; $folder = Join-Path $output $native; $publish = Get-Output 'App' 'publish'
            $build = { param([string[]]$more) Invoke-Net (@('build', $target, "-p:RtV=$new") + $more) }
            $cache = "$here\packages\$($id.ToLowerInvariant())"
            [void](Invoke-Net @('build', $target, "-p:RtV=$old")); [void](& $build)
            Add-UserFiles $folder
            Add-Result 'start' @(Test-Output $output $new $true)
            # A DLL that both versions have with another content, and a resource.
            $sizeOf = { param($version, $name) (Get-Item -LiteralPath "$cache\$version\runtimes\win-x64\native\$name").Length }
            $dll = @($newTable.Keys | Where-Object { $_ -like '*.dll' -and $oldTable[$_] -and $oldTable[$_] -ne $newTable[$_] -and (& $sizeOf $old $_) -eq (& $sizeOf $new $_) } | Sort-Object)[0]
            $resource = @($newTable.Keys | Where-Object { $_ -like 'resources-*' } | Sort-Object)[0]

            # Each fault: the check finds it, then the next build repairs it.
            $faults = [ordered]@{
                "an old $dll with the time of the new one" = "another content: $dll", {
                    $time = (Get-Item -LiteralPath "$folder\$dll").LastWriteTimeUtc
                    Copy-Item -LiteralPath "$cache\$old\runtimes\win-x64\native\$dll" "$folder\$dll" -Force
                    (Get-Item -LiteralPath "$folder\$dll").LastWriteTimeUtc = $time
                }
                "no $dll" = "missing: $dll", { Remove-Item -LiteralPath "$folder\$dll" }
                "one other byte in $resource, the same size and time" = "another content: $resource", {
                    $file = Get-Item -LiteralPath "$folder\$resource"; $time = $file.LastWriteTimeUtc
                    $bytes = [IO.File]::ReadAllBytes($file.FullName); $bytes[0] = $bytes[0] -bxor 1; [IO.File]::WriteAllBytes($file.FullName, $bytes)
                    (Get-Item -LiteralPath $file.FullName).LastWriteTimeUtc = $time
                }
            }
            foreach ($fault in $faults.Keys) {
                $expected, $damage = $faults[$fault]
                & $damage
                $found = @(Test-RuntimeFolder $folder $newTable $allow); $byRecord = @(Test-RuntimeFolder $folder $null $allow)
                Add-Result "found: $fault" @(if (($found -join '|') -ne $expected -or ($byRecord -join '|') -ne $expected) { "the check says '$($found -join '; ')', with the record '$($byRecord -join '; ')'" })
                $text = (& $build).Text
                # The .NET SDK itself puts a missing DLL back, before the targets of the package run.
                $silent = $fault -notlike 'no *' -and $text -notmatch "warning CN0006: 1 files .*$([regex]::Escape((Split-Path ($expected -replace '^[^:]*: ', '') -Leaf)))"
                Add-Result "repaired and said: $fault" (@(Test-Output $output $new $true) + @(if ($silent) { 'no warning CN0006 with the name of the file' }))
            }
            Add-Result 'nothing to repair, nothing said' @(Get-Warnings (& $build).Text)

            # A file that a program holds: an error that says what to do, then the next build repairs.
            & $faults["an old $dll with the time of the new one"][1]
            $held = [IO.File]::Open("$folder\$dll", 'Open', 'Read', 'Read')
            try { $result = Invoke-Net @('build', $target, "-p:RtV=$new") -MayFail } finally { $held.Dispose() }
            Add-Result 'a file in use is an error that says what to do' @(if ($result.Code -eq 0 -or $result.Text -notmatch 'error CN0007') { "exit code $($result.Code), no CN0007" })
            [void](& $build)
            Add-Result 'the next build repairs it' @(Test-Output $output $new $true)

            # A file that an earlier version recorded and that somebody changed since: it stays, with a warning.
            $record = "$folder\cascadenative-$($plan.line).files.txt"
            $stale = "TKStale-$($plan.line).dll", "TKChanged-$($plan.line).dll"
            foreach ($name in $stale) { [IO.File]::WriteAllText("$folder\$name", 'old') }
            $outside = "$here\outside-$($plan.line).dll"; [IO.File]::WriteAllText($outside, 'old')
            $up = '../' * 9
            $hash = Get-TextSha256 'old'
            [IO.File]::AppendAllText($record, (($stale | ForEach-Object { "dll|$_|$hash|3`n" }) -join '') + "dll|${up}outside-$($plan.line).dll|$hash|3`nresource|resources-$($plan.line)/../CnForeign-$($plan.line).dll|$(Get-FileSha256 "$folder\CnForeign-$($plan.line).dll")|3`n")
            [IO.File]::WriteAllText("$folder\$($stale[1])", 'new')
            $text = (& $build).Text
            $problems = @(if (Test-Path -LiteralPath "$folder\$($stale[0])") { 'the unchanged stale file is still there' })
            if (-not (Test-Path -LiteralPath "$folder\$($stale[1])")) { $problems += 'the changed file was deleted' } elseif ($text -notmatch "warning CN0002: .*$($stale[1])") { $problems += 'no warning CN0002' }
            if (-not (Test-Path -LiteralPath $outside)) { $problems += 'a file outside the folder was deleted' }
            Remove-Item -LiteralPath "$folder\$($stale[1])" -ErrorAction SilentlyContinue
            Add-Result 'a stale file goes; a changed one, one outside the folder and one of another package stay' ($problems + @(Test-Output $output $new $true))

            # Another package with a DLL of the same name.
            $text = (& $build '-p:Conflict=true').Text
            Add-Result 'another package with a DLL of the same name' (@(Test-Output $output $new $true) + @(if ($text -notmatch "warning CN0005: The package CnTest\.Conflict 1\.0\.0 also has [^\r\n]*-$($plan.line)\.dll") { 'no warning CN0005 with the name of the package' }))
            $text = (Invoke-Net @('publish', $target, "-p:RtV=$new", '-p:Conflict=true')).Text
            Add-Result 'the same for publish' (@(Test-Output $publish $new $false) + @(if ($text -notmatch 'warning CN0005') { 'no warning CN0005' }))
            [void](& $build)

            # The options, and back.
            [void](& $build '-p:CascadeNativeCopyResources=false')
            Add-Result 'without the resources' @(Get-ChildItem -LiteralPath "$folder\resources-$($plan.line)" -Recurse -File | Where-Object Name -ne 'my file.txt' | ForEach-Object { "still there: $($_.Name)" })
            [void](& $build)
            Add-Result 'with the resources again' @(Test-Output $output $new $true)

            # No record of MSBuild: the obj folder is gone, as after "git clean" or in a restored CI cache.
            [void](Invoke-Net @('build', $target, "-p:RtV=$old"))
            Remove-Item -LiteralPath "$here\App\obj" -Recurse -Force
            [void](& $build)
            Add-Result 'an upgrade after the obj folder was deleted' @(Test-Output $output $new $true)

            # Hard links: an upgrade must not write through a link into the package folder.
            # Only the files of one size and time in both versions, which .NET leaves to this package: with this switch
            # .NET itself writes through the link for the others.
            # An older .NET SDK does not delete a file before it copies over it; this switch of MSBuild brings that back.
            Remove-Item -LiteralPath $output -Recurse -Force
            $env:MSBUILDCOPYWITHOUTDELETE = '1'
            $oldSizes = @{}; Get-ChildItem -LiteralPath "$cache\$old\runtimes\win-x64\native" -File | ForEach-Object { $oldSizes[$_.Name] = $_.Length }
            $links = '-p:CreateHardLinksForCopyLocalIfPossible=true'
            [void](Invoke-Net @('build', $target, "-p:RtV=$old", $links))
            $linked = @(& fsutil.exe hardlink list "$folder\$dll").Count
            [void](& $build)
            $problems = @(if ($linked -lt 2) { 'this test made no hard link' }) + @(foreach ($version in $old, $new) { $table = Get-Table $version; foreach ($name in $table.Keys | Where-Object { $_ -like '*.dll' -and (Test-Path -LiteralPath "$cache\$old\runtimes\win-x64\native\$_") -and (Test-Path -LiteralPath "$cache\$new\runtimes\win-x64\native\$_") -and $oldSizes[$_] -eq (Get-Item -LiteralPath "$cache\$new\runtimes\win-x64\native\$_").Length }) { if ((Get-FileSha256 "$cache\$version\runtimes\win-x64\native\$name") -ne $table[$name]) { "changed in the package folder: $version $name" } } })
            Remove-Item Env:\MSBUILDCOPYWITHOUTDELETE
            Remove-Item -LiteralPath "$cache\$old", "$cache\$new" -Recurse -Force   # restored again by the next command
            Add-Result 'an upgrade with hard links' ($problems + @(Test-Output $output $new $false))

            # Publish without a build, over the old version.
            [void](Invoke-Net @('publish', $target, "-p:RtV=$old"))
            [void](& $build)
            [void](Invoke-Net @('publish', $target, "-p:RtV=$new", '--no-build'))
            Add-Result 'publish --no-build over the old version' @(Test-Output $publish $new $false)

            # The same without a record of MSBuild: only the record of the package knows the old files.
            $first, $second = $plan.rising
            [void](Invoke-Net @('publish', $target, "-p:RtV=$first"))
            Remove-Item -LiteralPath "$here\App\obj" -Recurse -Force
            [void](Invoke-Net @('publish', $target, "-p:RtV=$second"))
            Add-Result 'publish an upgrade after the obj folder was deleted' @(Test-Output $publish $second $false)
            [void](& $build)

            # A single-file program: the DLLs beside it. Needs a pack of .NET that may not be on the computer.
            if ($rid) {
                $result = Invoke-Net @('publish', $target, "-p:RtV=$new", '-p:PublishSingleFile=true', "-p:PublishDir=$here\single\") -MayFail
                if ($result.Code -eq 0) { Add-Result 'a single-file program' @(Test-Output "$here\single" $new $false) }
                elseif ($result.Text -match 'NU1101|NU1100|NETSDK1094') { Add-Result 'a single-file program' @() 'NOT RUN: a pack of .NET is not in the feed' }
                else { Add-Result 'a single-file program' @('publish failed') }
                [void](& $build)
            }

            [void](Invoke-Net @('clean', $target, "-p:RtV=$new"))
            Add-Result 'clean' @(Get-ChildItem -LiteralPath $output -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match '-cn\d+' } | ForEach-Object { "still there: $($_.Name)" })

            # A damaged package folder of NuGet: an error, never a silent copy.
            $source = "$cache\$new\runtimes\win-x64\native\$dll"
            Copy-Item -LiteralPath "$cache\$old\runtimes\win-x64\native\$dll" $source -Force
            $result = Invoke-Net @('build', $target, "-p:RtV=$new") -MayFail
            Add-Result 'a damaged package folder is refused' @(if ($result.Code -eq 0 -or $result.Text -notmatch 'error CN0003' -or $result.Text -match 'CN0007') { "exit code $($result.Code), not only CN0003" })
        }
    }
    catch { if ("$_" -ne 'no pair') { Add-Result 'the case ran to its end' @("$_") } }
    [IO.File]::WriteAllText("$here\result.json", (ConvertTo-Json @($results) -Depth 4))
    exit 0
}

# === All cases ===================================================================================

if (Test-Path -LiteralPath $Work) { throw "$Work exists already: choose a new folder." }
New-Item -ItemType Directory -Force "$Work\feed" | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
$worst = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)

# A .nupkg from entries (name -> bytes), every entry with one time.
function Write-Package([string]$PackageId, [string]$Version, $Entries, [DateTimeOffset]$Time = $worst) {
    $path = "$Work\feed\$PackageId.$Version.nupkg"
    $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
        $all = [ordered]@{ "$PackageId.nuspec" = [Text.Encoding]::UTF8.GetBytes("<?xml version=`"1.0`"?><package xmlns=`"http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd`"><metadata><id>$PackageId</id><version>$Version</version><authors>CascadeNative tests</authors><description>A package of the tests. Never published.</description></metadata></package>") }
        foreach ($name in $Entries.Keys) { $all[$name] = $Entries[$name] }
        foreach ($name in $all.Keys) {
            $entry = $zip.CreateEntry($name, 'Fastest'); $entry.LastWriteTime = $Time
            $stream = $entry.Open(); try { $stream.Write($all[$name], 0, $all[$name].Length) } finally { $stream.Dispose() }
        }
    }
    finally { $zip.Dispose() }
    $path
}
# The entries of a Runtime package with the build targets of this project, from its files (path beside the DLLs -> bytes).
function New-RuntimeEntries([string]$Version, [string]$Line, $Files, [string]$TargetsFrom) {
    $manifest = [pscustomobject]@{ abi = [pscustomobject]@{ occt = ($Version -split '\.')[0..2] -join '.'; line = $Line; key = '0' * 64 }; files = @(); resources = @() }
    $entries = [ordered]@{}
    foreach ($name in $Files.Keys) {
        $item = [pscustomobject]@{ name = $name; path = $name; sha256 = Get-Sha256 $Files[$name]; bytes = $Files[$name].Length }
        if ($name -like '*.dll') { $manifest.files += $item; $entries["runtimes/win-x64/native/$name"] = $Files[$name] } else { $manifest.resources += $item; $entries["resources/$name"] = $Files[$name] }
    }
    $entries["buildTransitive/$id.targets"] = [IO.File]::ReadAllBytes("$TargetsFrom\$id.targets")
    $entries['buildTransitive/cascadenative.sync.proj'] = [IO.File]::ReadAllBytes("$TargetsFrom\cascadenative.sync.proj")
    $entries["buildTransitive/cascadenative-$Line.files.txt"] = [Text.Encoding]::UTF8.GetBytes((New-RuntimeFileList $manifest $id $Version))
    $entries
}
function Get-Bytes([string]$Text, [int]$Size) { [Text.Encoding]::ASCII.GetBytes(($Text * [math]::Ceiling($Size / $Text.Length)).Substring(0, $Size)) }
# Small files with the names of a line; the contents of "same" are equal in both versions, "equal" has one size.
function Get-FakeFiles([int]$Number, [string]$Line) {
    $r = "resources-$Line"
    if ($Number -eq 1) {
        [ordered]@{ "TKEqual-$Line.dll" = Get-Bytes 'one!' 4096; "TKSame-$Line.dll" = Get-Bytes 'same' 4096; "TKGrow-$Line.dll" = Get-Bytes 'one!' 4096; "TKRemoved-$Line.dll" = Get-Bytes 'gone' 4096; "TKOldName-$Line.dll" = Get-Bytes 'name' 4096
            "$r/Set/Equal" = Get-Bytes 'one' 3; "$r/Set/Same" = Get-Bytes 'same' 4; "$r/Set/Removed" = Get-Bytes 'gone' 4; "$r/Old/Name" = Get-Bytes 'name' 4 }
    }
    else {
        [ordered]@{ "TKEqual-$Line.dll" = Get-Bytes 'two!' 4096; "TKSame-$Line.dll" = Get-Bytes 'same' 4096; "TKGrow-$Line.dll" = Get-Bytes 'two!' 8192; "TKAdded-$Line.dll" = Get-Bytes 'more' 4096; "TKNewName-$Line.dll" = Get-Bytes 'name' 4096
            "$r/Set/Equal" = Get-Bytes 'two' 3; "$r/Set/Same" = Get-Bytes 'same' 4; "$r/Set/Added" = Get-Bytes 'more' 4; "$r/New/Name" = Get-Bytes 'name' 4 }
    }
}

$packages = @(); $tested = @()
$source = if ($Targets) { (Resolve-Path -LiteralPath $Targets).ProviderPath } else { "$root\packaging\buildTransitive" }
function Add-Package([string]$Path, [string]$Version, [bool]$Legacy) {
    $script:packages += [ordered]@{ version = $Version; legacy = $Legacy; sha256 = Get-FileSha256 $Path; files = Get-RuntimePackageTable $Path }
}
if (-not $Candidate) {
    $line = 'cn802'
    foreach ($item in @(, @('8.0.2.1', 1, 'cn802')) + @(, @('8.0.2.2', 2, 'cn802')) + @(, @('8.0.3.1', 2, 'cn803'))) {
        Add-Package (Write-Package $id $item[0] (New-RuntimeEntries $item[0] $item[2] (Get-FakeFiles $item[1] $item[2]) $source)) $item[0] $false
    }
    # The same contents with a later time for the later version, as real packages have: then the .NET SDK copies the
    # new record over the old one, and what the old one says must have been used before.
    foreach ($item in @(, @('8.0.2.11', 1)) + @(, @('8.0.2.12', 2))) {
        Add-Package (Write-Package $id $item[0] (New-RuntimeEntries $item[0] $line (Get-FakeFiles $item[1] $line) $source) $worst.AddYears($item[1])) $item[0] $false
    }
    $sequences = @(, @('8.0.2.1', '8.0.2.2', '8.0.2.1', '8.0.3.1', '8.0.2.2', 'none')) + @(, @('8.0.2.11', '8.0.2.12', '8.0.2.11', '8.0.2.12', 'none'))
    # Two old kinds of package: one from before the list of files, and one whose targets do not know the marks in obj.
    # The first has no file that the next one lacks: such a file stays, a limit that the README of the package names.
    $first = Get-FakeFiles 1 $line; $second = Get-FakeFiles 2 $line
    foreach ($name in @($first.Keys | Where-Object { -not $second.Contains($_) })) { $first.Remove($name) }
    $entries = New-RuntimeEntries '8.0.2.21' $line $first $source
    foreach ($name in @($entries.Keys | Where-Object { $_ -like 'buildTransitive/*' })) { $entries.Remove($name) }
    Add-Package (Write-Package $id '8.0.2.21' $entries) '8.0.2.21' $true
    $oldTargets = "$Work\old-targets"; Copy-Item -LiteralPath $source $oldTargets -Recurse
    [IO.File]::WriteAllText("$oldTargets\$id.targets", ([IO.File]::ReadAllText("$source\$id.targets") -replace 'cascadenative\.(build|publish)\.txt', 'other.$1.txt'))
    Add-Package (Write-Package $id '8.0.2.22' (New-RuntimeEntries '8.0.2.22' $line (Get-FakeFiles 1 $line) $oldTargets)) '8.0.2.22' $false
    $sequences += , @('8.0.2.21', '8.0.2.2', '8.0.2.22', '8.0.2.2', 'none')
    $pair = '8.0.2.1', '8.0.2.2'; $rising = '8.0.2.11', '8.0.2.12'
}
else {
    # The build targets of the candidate itself, not those of the repository.
    $source = "$Work\candidate-targets"; New-Item -ItemType Directory $source | Out-Null
    $read = {
        param($path)
        $files = [ordered]@{}; $listed = $false; $time = $worst
        $zip = [IO.Compression.ZipFile]::OpenRead($path)
        try {
            foreach ($entry in $zip.Entries | Where-Object Name) {
                if ($entry.FullName -match '^buildTransitive/cascadenative-.*\.files\.txt$') { $listed = $true; $time = $entry.LastWriteTime }
                if ($entry.FullName -notmatch '^(runtimes/win-x64/native|resources)/') { continue }
                $stream = $entry.Open()
                try { $files[($entry.FullName -replace '^(runtimes/win-x64/native|resources)/', '')] = (New-Object IO.BinaryReader($stream)).ReadBytes([int]$entry.Length) } finally { $stream.Dispose() }
            }
        }
        finally { $zip.Dispose() }
        [pscustomobject]@{ Files = $files; Listed = $listed; Time = $time }
    }
    $getVersion = { param($path) $name = Split-Path $path -Leaf; if (-not $name.StartsWith("$id.")) { throw "not a Runtime package: $name" }; $name.Substring($id.Length + 1) -replace '\.nupkg$', '' }
    $new = & $getVersion $Candidate
    $content = & $read $Candidate
    if (-not $content.Listed) { throw "the candidate has no list of its files: $Candidate" }
    $line = [regex]::Match(@($content.Files.Keys)[0], 'cn\d+[a-z]?').Value
    $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Candidate).ProviderPath)
    try { foreach ($name in "$id.targets", 'cascadenative.sync.proj') { [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry("buildTransitive/$name"), "$source\$name") } } finally { $zip.Dispose() }
    Copy-Item -LiteralPath $Candidate "$Work\feed"
    Add-Package "$Work\feed\$(Split-Path $Candidate -Leaf)" $new $false
    $sequences = @(); $number = 0; $pair = $null
    # A line that does not exist, to leave the real one and come back: small files.
    $other = Write-Package $id '9.9.9.1' (New-RuntimeEntries '9.9.9.1' 'cn999' (Get-FakeFiles 2 'cn999') $source)
    Add-Package $other '9.9.9.1' $false
    foreach ($path in $Previous) {
        $number++
        $version = & $getVersion $path
        $before = & $read $path
        Copy-Item -LiteralPath $path "$Work\feed"
        Add-Package "$Work\feed\$(Split-Path $path -Leaf)" $version (-not $before.Listed)
        $back = $version
        if (-not $before.Listed) {
            $back = "$(($new -split '-')[0])-repacked.$number"
            Add-Package (Write-Package $id $back (New-RuntimeEntries $back $line $before.Files $source) $content.Time) $back $false
        }
        $sequences += , @($version, $new, $back, $new, '9.9.9.1', $new, 'none')
        # The faults need an old DLL that differs, best with the same size: only its content says that it is old.
        $same = @($before.Files.Keys | Where-Object { $_ -like '*.dll' -and $content.Files.Contains($_) -and $before.Files[$_].Length -eq $content.Files[$_].Length -and (Get-Sha256 $before.Files[$_]) -ne (Get-Sha256 $content.Files[$_]) })
        if (-not $pair -and $same) { $pair = $back, $new; $rising = $pair }
    }
    # No earlier package has a DLL of the same name with another content (the first version, or the first of a new line):
    # then a changed copy of the candidate is the old one, so the faults are tested in every release.
    if (-not $pair) {
        $altered = [ordered]@{}; foreach ($name in $content.Files.Keys) { $altered[$name] = $content.Files[$name] }
        foreach ($name in @(@($altered.Keys | Where-Object { $_ -like '*.dll' })[0], @($altered.Keys | Where-Object { $_ -notlike '*.dll' })[0])) { $bytes = [byte[]]$altered[$name].Clone(); $bytes[$bytes.Length - 1] = $bytes[$bytes.Length - 1] -bxor 1; $altered[$name] = $bytes }
        $altered["TKGone-$line.dll"] = Get-Bytes 'gone' 4096
        $back = "$(($new -split '-')[0])-altered.1"
        Add-Package (Write-Package $id $back (New-RuntimeEntries $back $line $altered $source) $content.Time) $back $false
        $pair = $back, $new; $rising = $pair
        $sequences += , @($back, $new, $back, $new, '9.9.9.1', $new, 'none')
    }
}
# The files of the newer package, with a step that waits where the script of the case "requests" says: only for that case.
$heldTargets = "$Work\held-targets"; Copy-Item -LiteralPath $source $heldTargets -Recurse
$text = [IO.File]::ReadAllText("$source\cascadenative.sync.proj")
$wait = '<PropertyGroup><TestPlace>output</TestPlace><TestPlace Condition="''$(Folder)'' == ''''">list</TestPlace><TestPlace Condition="$(Folder.Contains(''\pub\''))">folder</TestPlace></PropertyGroup><Target Name="TestHold" BeforeTargets="Files" Condition="''$(TestHold)'' == ''$(TestPlace)''"><Exec Command="powershell.exe -NoProfile -ExecutionPolicy Bypass -File &quot;$(TestHoldScript)&quot;" YieldDuringToolExecution="true" /></Target>'
[IO.File]::WriteAllText("$heldTargets\cascadenative.sync.proj", $text.Replace('</Project>', "$wait</Project>"))
$held = if ($Candidate) { "$(($new -split '-')[0])-held.1" } else { '8.0.2.31' }
Add-Package (Write-Package $id $held (New-RuntimeEntries $held $line $(if ($Candidate) { $content.Files } else { Get-FakeFiles 2 $line }) $heldTargets)) $held $false
[void](Write-Package 'CnTest.Foreign' '1.0.0' ([ordered]@{ "runtimes/win-x64/native/CnForeign-$line.dll" = Get-Bytes 'other' 2048 }))
$common = @($packages | Where-Object { $_.version -eq $pair[1] })[0].files.Keys | Where-Object { $_ -like '*.dll' } | Sort-Object | Select-Object -First 1
[void](Write-Package 'CnTest.Conflict' '1.0.0' ([ordered]@{ "runtimes/win-x64/native/$common" = Get-Bytes 'conflict' 2048 }))

$framework = 'net10.0'
$Only = @($Only | ForEach-Object { $_ -split ',' })
$jobs = @()
for ($i = 0; $i -lt $sequences.Count; $i++) {
    $folder = "$Work\$i"; New-Item -ItemType Directory $folder | Out-Null
    [IO.File]::WriteAllText("$folder\plan.json", ([ordered]@{ line = $line; framework = $framework; sequence = $sequences[$i]; pair = $pair; rising = $rising; held = $held; netPacks = $(if ($NetPacks) { (Resolve-Path -LiteralPath $NetPacks).ProviderPath }); packages = $packages } | ConvertTo-Json -Depth 6))
    # The feed of every sequence is the same: a junction would do, a relative path does not need one.
    foreach ($rid in '', 'win-x64') { foreach ($kind in 'direct', 'library', 'solution', 'shared', 'requests', 'faults' | Where-Object { $_ -in $Only } | Where-Object { $i -eq 0 -or ($_ -notin 'faults', 'shared', 'requests' -and ($Candidate -or $_ -eq 'direct' -or ($_ -eq 'solution' -and $i -eq 2))) }) { $jobs += [pscustomobject]@{ Folder = $folder; Case = "$kind+$rid"; Process = $null } } }
    Copy-Item -LiteralPath "$Work\feed" "$folder\feed" -Recurse
}
$queue = New-Object Collections.Queue (, $jobs); $running = @(); $watch = [Diagnostics.Stopwatch]::StartNew()
while ($queue.Count -or $running) {
    while ($queue.Count -and $running.Count -lt $Parallel) {
        $job = $queue.Dequeue()
        $log = "$($job.Folder)\$($job.Case.Replace('+', '-')).log"
        $job.Process = Start-Process -FilePath (Get-Process -Id $PID).Path -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err" -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Work', "`"$($job.Folder)`"", '-Case', $job.Case
        [void]$job.Process.Handle
        $running += $job
    }
    Start-Sleep -Milliseconds 300
    $running = @($running | Where-Object { -not $_.Process.HasExited })
}
$all = @(foreach ($job in $jobs) {
    $kind, $rid = $job.Case -split '\+'
    $file = "$($job.Folder)\$kind-$(if ($rid) { 'rid' } else { 'norid' })\result.json"
    $sequence = Split-Path $job.Folder -Leaf
    if (Test-Path -LiteralPath $file) { foreach ($result in (Get-Content -LiteralPath $file -Raw | ConvertFrom-Json)) { $result | Add-Member sequence $sequence -PassThru } }
    else { [pscustomobject]@{ case = $job.Case; name = 'the case ran'; passed = $false; problems = @("no result: $(Get-Content -LiteralPath "$($job.Folder)\$($job.Case.Replace('+', '-')).log.err" -Raw)"); note = ''; sequence = $sequence } }
})
$failed = @($all | Where-Object { -not $_.passed }); $notRun = @($all | Where-Object { $_.note -like 'NOT RUN*' }); $start = @($all | Where-Object { $_.note -like 'start,*' })
foreach ($result in $all) { "$(if ($result.passed) { 'passed' } else { 'FAILED' })  $($result.sequence) $($result.case)  $($result.name)$(if ($result.problems) { ": $(@($result.problems) -join '; ')" })$(if ($result.note) { "  ($($result.note))" })" }
''
foreach ($package in $packages) { "$($package.version): $(@($package.files.Keys).Count) files, package SHA-256 $($package.sha256)$(if ($package.legacy) { '; from before the list of files' })" }
foreach ($sequence in $sequences) { "sequence: $($sequence -join ' -> ')" }
"$($all.Count) checks, $($failed.Count) failed, $($notRun.Count) not run, $($start.Count) only a start; $([int]$watch.Elapsed.TotalSeconds) s"
if ($Report) {
    $record = [ordered]@{ real = [bool]$Candidate; cases = $Only; candidate = $(if ($Candidate) { $new }); checks = $all.Count; failed = $failed.Count; notRun = @($notRun | ForEach-Object { "$($_.case) $($_.name): $($_.note)" })
        sequences = @($sequences | ForEach-Object { $_ -join ' -> ' }); packages = @($packages | ForEach-Object { [ordered]@{ version = $_.version; sha256 = $_.sha256 } }); results = $all }
    [IO.File]::WriteAllText($Report, (($record | ConvertTo-Json -Depth 6) + "`n"))
}
exit [int]($failed.Count -gt 0 -or $all.Count -eq 0)
