<#
.SYNOPSIS
    From a build that passed E0 to E3: the packages, the sources archive and the folder for the tests on another computer.

.DESCRIPTION
    For .github/workflows/rebuild.yml: a computer that has only this project makes the packages of a version again and
    writes their SHA-256 (sha256.txt), to compare with the candidate. It is not a candidate: scripts/validate.ps1, all
    steps, makes one. Writes only to <out>\kit and <out>\kit-*. Publishes nothing.

.PARAMETER Candidate
    A folder with release.json and cascadenative.manifest.json of a candidate. The manifest names the build and the
    fingerprint of vcpkg, which are different on every computer. When every DLL and resource made here is the one of the
    candidate, the packages are made with its manifest and must have its SHA-256: then the tests on the other computers
    are tests of the candidate itself. candidate.txt says which case it is. A folder that does not exist is ignored.

.EXAMPLE
    .\scripts\make-kit.ps1 -Config occt-8.0.2 -Build ci -Version 8.0.2.1-preview.5 -Vcpkg <vcpkg>
#>
param([string]$Config, [Parameter(Mandatory = $true)][string]$Build, [Parameter(Mandatory = $true)][string]$Version, [Parameter(Mandatory = $true)][string]$Vcpkg, [string]$Candidate)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$pins = Get-Pins $Config
$out = "$ProjectRoot\out\$($pins.Config)\$Build"
if (-not (Test-Path -LiteralPath "$out\evidence\E3-result.txt") -or [IO.File]::ReadAllText("$out\evidence\E3-result.txt") -cnotmatch '(?m)^PASSED') { throw "$out : E3 did not pass" }
$kit = "$out\kit"; $programs = "$out\kit-programs"
foreach ($path in $kit, "$out\kit-pack", "$out\kit-stage", $programs) { if (Test-Path -LiteralPath $path) { throw "$path exists already" } }
& "$PSScriptRoot\enter-msvc.ps1" -Config $pins.Config | Out-Null
$stage = "$out\stage"; $answer = @('NO CANDIDATE to compare with')
if ($Candidate -and (Test-Path -LiteralPath "$Candidate\cascadenative.manifest.json")) {
    $theirs = Get-Content -LiteralPath "$Candidate\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    $ours = Get-Content -LiteralPath "$stage\runtime\cascadenative.manifest.json" -Raw | ConvertFrom-Json
    $table = { param($m) @($m.files | ForEach-Object { "$($_.sha256)  $($_.name)" }) + @($m.resources | ForEach-Object { "$($_.sha256)  $($_.path)" }) }
    $different = @(Compare-Object (& $table $theirs) (& $table $ours) | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
    if ($ours.abi.key -cne $theirs.abi.key) { $different += "abiKey: $($theirs.abi.key) / $($ours.abi.key)" }
    if ($different) { $answer = @("NOT THE CANDIDATE: $($different.Count) differences of DLLs and resources, <= the candidate, => this build") + $different }
    else {
        Copy-Item -LiteralPath $stage "$out\kit-stage" -Recurse; $stage = "$out\kit-stage"
        foreach ($part in 'runtime', 'sdk') { Copy-Item -LiteralPath "$Candidate\cascadenative.manifest.json" "$stage\$part\cascadenative.manifest.json" -Force }
        $answer = @("$(@($theirs.files).Count) DLLs and $(@($theirs.resources).Count) resources of this build are those of the candidate; packed with its manifest")
    }
}
& "$PSScriptRoot\pack.ps1" -Stage $stage -Installed "$out\installed\$($pins.Triplet)" -Version $Version -Out "$kit\packages" -Work "$out\kit-pack" -Sources $Vcpkg
if ($stage -ne "$out\stage" -and (Test-Path -LiteralPath "$Candidate\release.json")) {
    $wrong = 0
    foreach ($file in (Get-Content -LiteralPath "$Candidate\release.json" -Raw | ConvertFrom-Json).files) {
        $same = (Test-Path -LiteralPath "$kit\packages\$($file.name)") -and (Get-FileSha256 "$kit\packages\$($file.name)") -ceq $file.sha256
        if (-not $same -and $file.name -like '*.nupkg') { $wrong++ }
        $answer += "$(if ($same) { 'the same bytes' } else { 'DIFFERENT     ' })  $($file.name)"
    }
    $answer = @($(if ($wrong) { "NOT THE CANDIDATE: $wrong packages differ" } else { 'THE CANDIDATE: its packages, byte for byte, made again here' })) + $answer
}
$answer
$ErrorActionPreference = 'Continue'
$sdk = "$out\stage\sdk"
cmake -S "$ProjectRoot\tests\functional" -B "$programs\functional" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$sdk" "-DCN_SUFFIX:STRING=$($pins.Suffix)" "-DCN_OCCT_VERSION=$($pins.OcctVersion)"
if ($LASTEXITCODE -eq 0) { cmake --build "$programs\functional" }
if ($LASTEXITCODE -eq 0) { cmake -S "$ProjectRoot\tests\runtime-check" -B "$programs\runtime-check" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DINCLUDE=$sdk\include" }
if ($LASTEXITCODE -eq 0) { cmake --build "$programs\runtime-check" }
if ($LASTEXITCODE -ne 0) { exit 1 }
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory "$kit\programs" | Out-Null
Copy-Item -LiteralPath "$programs\functional\functional.exe", "$programs\runtime-check\runtime-check.exe" "$kit\programs"
[void](Export-PublicFiles "$kit\project")
Copy-Item -LiteralPath "$ProjectRoot\tests\cross-machine.ps1" $kit
# The number of checks: one Check(...) for each in the source, so that a program that stops early is seen.
$functions = [regex]::Matches([IO.File]::ReadAllText("$ProjectRoot\tests\functional\functional.cpp"), '\{"[^"]+", Check\w+\}').Count
Write-KitPlan $kit $Version $pins.Suffix $functions
$lines = @(Get-ChildItem -LiteralPath "$kit\packages" -File | Sort-Object Name | ForEach-Object { "$(Get-FileSha256 $_.FullName)  $($_.Name)" }) +
    @(Get-ChildItem -LiteralPath "$out\stage\runtime" -Filter *.dll | Sort-Object Name | ForEach-Object { "$(Get-FileSha256 $_.FullName)  $($_.Name)" })
[IO.File]::WriteAllText("$kit\sha256.txt", (($lines -join "`n") + "`n"))
[IO.File]::WriteAllText("$kit\candidate.txt", (($answer -join "`n") + "`n"))
$lines | Select-Object -First 3
exit 0
