<#
.SYNOPSIS
    Several OCCT versions side by side: a new configuration works, and changes nothing for the others.

.DESCRIPTION
    In a copy of the public files, scripts/new-config.ps1 makes two configurations of OCCT versions that do not exist
    (9.7.8 and 9.7.9). Then:
    - every file and the fingerprint of the existing configuration are unchanged;
    - each configuration gives its own suffix, FreeType name, MSVC toolset and source archives, also when the downloads
      have the archives of all versions; a notice of others in one archive is a problem of that version only;
    - a version without its suffix, its line or its archive is refused;
    - tests/self-test.ps1 passes for the new and for the existing configuration, in the copy with all of them.
    No OCCT is downloaded or compiled: this proves the scripts, and nothing about a real OCCT version.
    Exit code 0: every test passed.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\new-version.ps1 -Work out\nv
#>
param([string]$Config, [Parameter(Mandatory = $true)][string]$Work)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
. "$root\scripts\common.ps1"
if (Test-Path -LiteralPath $Work) { throw "$Work exists already: choose a new folder." }
New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
$old = Get-Pins $Config
$copy = "$Work\p"
[void](Export-PublicFiles $copy)
$powershell = (Get-Process -Id $PID).Path

$passed = 0; $failed = 0
function Test([string]$Name, [scriptblock]$Body) {
    try { & $Body | Out-Null; $script:passed++; "passed  $Name" } catch { $script:failed++; "FAILED  $Name : $_" }
}
function Assert($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function ExpectError([string]$Text, [scriptblock]$Body) {
    try { & $Body | Out-Null } catch { if ("$_".Contains($Text)) { return }; throw "another error: $_" }
    throw "no error, expected '$Text'"
}
function Get-Hashes { $table = @{}; foreach ($file in Get-ChildItem -LiteralPath $copy -Recurse -File) { $table[$file.FullName.Substring($copy.Length + 1)] = Get-FileSha256 $file.FullName }; $table }
# A script of the copy in its own process: its output and exit code.
function Invoke-Script([string]$Command) {
    $ErrorActionPreference = 'Continue'
    $text = @(& $powershell -NoProfile -ExecutionPolicy Bypass -Command "`$ErrorActionPreference = 'Stop'; try { $Command } catch { `"`$_`"; exit 1 }" 2>&1 | ForEach-Object { "$_" }) -join "`n"
    [pscustomobject]@{ Code = $LASTEXITCODE; Text = $text }
}

# The fake source archive of one version, with one file.
$tar = "$env:SystemRoot\System32\tar.exe"
$vcpkg = "$Work\vcpkg"; New-Item -ItemType Directory "$vcpkg\downloads" | Out-Null
function New-Archive([string]$File, [string]$Path, [string]$Text) {
    $top = "$Work\a\$File"; New-Item -ItemType Directory -Force (Split-Path "$top\x\$Path") | Out-Null
    [IO.File]::WriteAllText("$top\x\$Path", $Text)
    & $tar -czf "$vcpkg\downloads\$File" -C $top x; if ($LASTEXITCODE -ne 0) { throw 'tar' }
    Get-FileSha512 "$vcpkg\downloads\$File"
}
$hash8 = New-Archive 'Open-Cascade-SAS-OCCT-V9_7_8.tar.gz' 'src/a.cxx' "int a8;`n// Copyright (c) 2001 Another Holder`n"
$hash9 = New-Archive 'Open-Cascade-SAS-OCCT-V9_7_9.tar.gz' 'src/a.cxx' 'int a9;'
foreach ($item in @('freetype', $old.Freetype, 'freetype-1.tar.gz', 'src'), @('draco', $old.Draco, 'google-draco-1.tar.gz', 'src'), @('rapidjson', $old.Rapidjson, 'Tencent-rapidjson-1.tar.gz', 'include')) {
    $port, $version, $file, $top = $item
    $hash = New-Archive $file "$top/b.h" "// $port"
    $number, $revision = $version -split '#'
    New-Item -ItemType Directory "$vcpkg\ports\$port" | Out-Null
    [IO.File]::WriteAllText("$vcpkg\ports\$port\vcpkg.json", "{ `"name`": `"$port`", `"version`": `"$number`", `"port-version`": $(if ($revision) { $revision } else { 0 }) }")
    [IO.File]::WriteAllText("$vcpkg\ports\$port\portfile.cmake", "SHA512 $hash")
}

$before = Get-Hashes
$recipe = Get-RecipeSha256 $old.Config
Test 'two new configurations are made, and no file of the project changes' {
    foreach ($item in @('9.7.8', $hash8), @('9.7.9', $hash9)) { $run = Invoke-Script "& '$copy\scripts\new-config.ps1' -From $($old.Config) -Occt $($item[0]) -Sha512 $($item[1])"; Assert ($run.Code -eq 0) $run.Text }
    $after = Get-Hashes
    $changed = @($before.Keys | Where-Object { $after[$_] -ne $before[$_] }); Assert (-not $changed) "changed: $changed"
    $wrong = @($after.Keys | Where-Object { -not $before.ContainsKey($_) -and $_ -notmatch '^(configs\\occt-9\.7\.[89]\\|packaging\\features\\occt-9\.7\.[89]\.md$)' }); Assert (-not $wrong) "written: $wrong"
}
$ProjectRoot = $copy   # from here on, the functions of common.ps1 read the copy
Test 'each configuration has its own names, and nothing of the old one' {
    $pins = Get-Pins 'occt-9.7.9'
    Assert ($pins.Suffix -ceq '-cn979' -and $pins.OcctVersion -eq '9.7.9' -and $pins.OcctTag -ceq 'V9_7_9' -and $pins.Version -eq '9.7.9.1' -and $pins.OcctSha512 -ceq $hash9) "$pins"
    Assert (-not $pins.Settings.abiKey -and $pins.Settings.status -eq 'experimental') 'the abiKey or the status was copied'
    Assert ([IO.File]::ReadAllText("$($pins.ConfigFolder)\freetype-name.cmake").Contains('freetype-cn979')) 'the name of FreeType'
    $left = @(Get-ChildItem -LiteralPath $pins.ConfigFolder -Recurse -File | Select-String -SimpleMatch -Pattern $old.Suffix, $old.OcctVersion, $old.OcctTag, $old.OcctSha512 | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
    Assert (-not $left) "the old version is still in: $left"
    $features = ([IO.File]::ReadAllText("$copy\packaging\features\occt-9.7.9.md") -split '(?m)^## 2\. ', 2)[1]
    Assert ($features -notmatch '\*\*Tested') 'a feature of the new version is called tested'
    Assert ((Get-Pins $old.Config).Suffix -ceq $old.Suffix -and (Get-RecipeSha256 $old.Config) -eq $recipe) 'the old configuration is another one now'
}
Test 'a second configuration of one version, a used line and a wrong name are refused' {
    foreach ($case in @("-Occt 9.7.9 -Sha512 $hash9", 'exists already'), @("-Occt 9.7.7 -Line $($old.Settings.abiLine) -Sha512 $hash9", "belongs to $($old.Config) already"), @('-Occt 9.7.7 -Sha512 abc', '128 hexadecimal')) {
        $run = Invoke-Script "& '$copy\scripts\new-config.ps1' -From $($old.Config) $($case[0])"
        Assert ($run.Code -eq 1 -and $run.Text.Contains($case[1])) "$($case[0]): $($run.Text)"
    }
    $file = "$copy\configs\occt-9.7.9\freetype-name.cmake"; $good = [IO.File]::ReadAllText($file)
    [IO.File]::WriteAllText($file, $good.Replace('cn979', 'cn978'))
    try { ExpectError 'does not give the name freetype-cn979' { Get-Pins 'occt-9.7.9' } } finally { [IO.File]::WriteAllText($file, $good) }
}
Test 'the source archives are those of the configuration, with all versions in one folder' {
    foreach ($version in '9.7.8', '9.7.9') {
        $found = Get-SourceArchives (Get-Pins "occt-$version") $vcpkg
        Assert ((Split-Path $found['occt'].File -Leaf) -eq "Open-Cascade-SAS-OCCT-V$($version.Replace('.', '_')).tar.gz") "$version : $($found['occt'].File)"
        Assert (-not @($found.Values | Where-Object { -not $_.File })) "$version : an archive was not found"
    }
    # The existing version: its archive is not in this folder, and no other one is taken for it.
    Assert ($null -eq (Get-SourceArchives (Get-Pins $old.Config) $vcpkg)['occt'].File) 'another archive was taken'
    $file = "$vcpkg\ports\draco\vcpkg.json"; $good = [IO.File]::ReadAllText($file)
    [IO.File]::WriteAllText($file, $good.Replace("`"$($old.Draco)`"", '"0.0.1"'))
    try { ExpectError 'the port draco of the vcpkg clone is 0.0.1' { Get-SourceArchives (Get-Pins 'occt-9.7.9') $vcpkg } } finally { [IO.File]::WriteAllText($file, $good) }
}
Test 'a notice of others in the source of one version is a problem of that version only' {
    [IO.File]::WriteAllText("$Work\list.json", '{ "components": [ { "name": "only in 9.7.8", "inside": "occt", "files": [ "src/none.*" ], "configs": [ "occt-9.7.8" ] } ], "review": [] }')
    $scan = { param($version, $number) Invoke-Script "& '$copy\tests\origin-check.ps1' -Config occt-$version -Vcpkg '$vcpkg' -Work '$Work\o$number' -List '$Work\list.json'; exit `$LASTEXITCODE" }
    $run = & $scan '9.7.9' 1; Assert ($run.Code -eq 0 -and $run.Text.Contains('0 problems')) $run.Text
    $run = & $scan '9.7.8' 2; Assert ($run.Code -eq 1 -and $run.Text.Contains('Another Holder') -and $run.Text.Contains("no file for the entry 'only in 9.7.8'")) $run.Text
}
Test 'each configuration opens its own MSVC toolset' {
    $file = "$copy\configs\occt-9.7.8\triplets\$($old.Triplet).cmake"; $good = [IO.File]::ReadAllText($file)
    # A toolset that is installed here beside the pinned one, or else one that nobody has: then the error must name it.
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $here = @(if (Test-Path -LiteralPath $vswhere) { & $vswhere -all -prerelease -products * -property installationPath | ForEach-Object { Get-ChildItem "$_\VC\Tools\MSVC" -Directory -ErrorAction SilentlyContinue } | ForEach-Object Name | Where-Object { $_ -ne $old.MsvcToolset } })
    $second = if ($here) { $here[0] } else { '14.99.99999' }
    [IO.File]::WriteAllText($file, $good.Replace($old.MsvcToolset, $second))
    try {
        $run = Invoke-Script "`$env:VCToolsVersion = ''; & '$copy\scripts\enter-msvc.ps1' -Config occt-9.7.8; `$env:VCToolsVersion"
        if ($here) { Assert ($run.Code -eq 0 -and $run.Text.Trim() -eq $second) $run.Text } else { Assert ($run.Code -eq 1 -and $run.Text.Contains("MSVC $second is not installed")) $run.Text }
        Assert ((Get-Pins $old.Config).MsvcToolset -eq $old.MsvcToolset) 'the toolset of the old configuration changed'
    }
    finally { [IO.File]::WriteAllText($file, $good) }
}

# The self-test of both, at the same time, each in its own process.
$runs = foreach ($name in 'occt-9.7.9', $old.Config) {
    $log = "$Work\$name.txt"
    $process = Start-Process -FilePath $powershell -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err" -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$copy\tests\self-test.ps1`"", '-Config', $name, '-Work', "`"$Work\s-$name`""
    [void]$process.Handle; [pscustomobject]@{ Name = $name; Process = $process; Log = $log }
}
foreach ($run in $runs) {
    $run.Process.WaitForExit()
    Test "self-test.ps1 -Config $($run.Name), in the copy with three configurations" {
        $lines = [IO.File]::ReadAllLines($run.Log)
        Assert ($run.Process.ExitCode -eq 0) "exit code $($run.Process.ExitCode): $(($lines -match '^FAILED' | Select-Object -First 5) -join '; ') $([IO.File]::ReadAllText("$($run.Log).err"))"
    }
    "        $(([IO.File]::ReadAllLines($run.Log) | Where-Object { $_ -match '\d+ tests' }) -join '')"
}
''
"$($passed + $failed) tests, $failed failed"
exit [int]($failed -gt 0)
