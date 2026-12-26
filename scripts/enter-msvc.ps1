<#
.SYNOPSIS
    Opens one exact MSVC toolset and Windows SDK in the current PowerShell process.

.DESCRIPTION
    The versions that a configuration pins: -Config, or the default one. Finds the Visual Studio or Build Tools installation that has
    the toolset, runs its vcvars64.bat and copies the environment. It installs nothing and changes no
    setting of the computer. Fails if the exact toolset is missing: another one is never used instead.

.EXAMPLE
    .\scripts\enter-msvc.ps1 -Config occt-8.0.2
#>
param([string]$Config, [string]$Toolset, [string]$WindowsSdk)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$pins = Get-Pins $Config
if (-not $Toolset) { $Toolset = $pins.MsvcToolset }
if (-not $WindowsSdk) { $WindowsSdk = $pins.WindowsSdk }

if ($env:VCToolsVersion -eq $Toolset -and "$env:WindowsSDKVersion".TrimEnd('\') -eq $WindowsSdk -and
    (Get-Command cl, dumpbin -ErrorAction SilentlyContinue).Count -eq 2) { return }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'No Visual Studio installer on this computer: vswhere.exe is missing.' }
$installations = @(& $vswhere -all -prerelease -products * -property installationPath)
$toolsets = @($installations | ForEach-Object { Get-ChildItem "$_\VC\Tools\MSVC" -Directory -ErrorAction SilentlyContinue })
$home_ = $installations | Where-Object { Test-Path -LiteralPath "$_\VC\Tools\MSVC\$Toolset" } | Select-Object -First 1
if (-not $home_) { throw "MSVC $Toolset is not installed. Installed: $(@($toolsets.Name | Sort-Object -Unique) -join ', ')." }

$env:PATH += ";$(Split-Path $vswhere)"   # vcvars64.bat calls vswhere by its name
$variables = & cmd /d /c "call `"$home_\VC\Auxiliary\Build\vcvars64.bat`" $WindowsSdk -vcvars_ver=$Toolset >nul && set"
if ($LASTEXITCODE -ne 0) { throw "vcvars64.bat failed for MSVC $Toolset and Windows SDK $WindowsSdk." }
foreach ($line in $variables) {
    if ($line -match '^([^=]+)=(.*)$') { Set-Item -LiteralPath "env:$($Matches[1])" -Value $Matches[2] }
}
if ($env:VCToolsVersion -ne $Toolset) { throw "vcvars64.bat opened MSVC $env:VCToolsVersion instead of $Toolset." }
if ("$env:WindowsSDKVersion".TrimEnd('\') -ne $WindowsSdk) { throw "vcvars64.bat opened Windows SDK $env:WindowsSDKVersion instead of $WindowsSdk." }
