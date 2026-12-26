<#
.SYNOPSIS
    Lists the configurations of configs/ and, with -Config, the pinned values of one. Reads only.

.EXAMPLE
    .\scripts\list.ps1
.EXAMPLE
    .\scripts\list.ps1 -Config occt-8.0.2
#>
param([string]$Config)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
try {
    if ($Config) {
        $pins = Get-Pins $Config
        $pins | Select-Object Config, Version, OcctVersion, OcctTag, Suffix, Triplet, Rid, MsvcToolset, WindowsSdk, VcpkgCommit, VcpkgTool, Freetype, Rapidjson, Draco |
            Format-List | Out-String | ForEach-Object Trim
        "Status      : $($pins.Settings.status)"
        "abiKey      : $(if ($pins.Settings.abiKey) { $pins.Settings.abiKey } else { 'not frozen yet' })"
        "Libraries   : $($pins.Libraries.Count): $($pins.Libraries -join ' ')"
        "Resources   : $($pins.Resources -join ' ')"
        "Recipe      : $(Get-RecipeSha256 $pins.Config)"
    }
    else {
        $default = (Get-Project).defaultConfig
        '{0,-14} {1,-10} {2,-8} {3,-7} {4,-10} {5}' -f 'configuration', 'status', 'OCCT', 'line', 'version', 'abiKey'
        foreach ($name in Get-ConfigNames) {
            $pins = Get-Pins $name
            '{0,-14} {1,-10} {2,-8} {3,-7} {4,-10} {5}{6}' -f $name, $pins.Settings.status, $pins.OcctVersion, $pins.Suffix.TrimStart('-'), $pins.Version,
                $(if ($pins.Settings.abiKey) { $pins.Settings.abiKey.Substring(0, 12) } else { 'not frozen' }), $(if ($name -eq $default) { '   (default)' })
        }
    }
}
catch { Write-Output "$_"; exit 1 }
