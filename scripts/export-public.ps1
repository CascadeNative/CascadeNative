<#
.SYNOPSIS
    Writes the public files of the project (public-files.txt) into a new folder, with a MANIFEST.sha256. Creates no
    repository and publishes nothing.

.DESCRIPTION
    The sources archive of a release has the same files (scripts/pack.ps1). The future public repository starts from
    this folder with a new history; the internal repository and its history stay as they are. Refused, with every
    reason: a file with an internal word, a link to a file that is not public, a private word of this computer.
    -Check writes nothing and only gives the problems. Exit code 0: no problem.

.EXAMPLE
    .\scripts\export-public.ps1 -To out\public
#>
param([string]$To, [switch]$Check, [string[]]$PrivateWord = @())
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
if (-not $Check -and -not $To) { throw 'Give -To, a new folder, or -Check.' }
$public = Get-PublicFiles
$problems = @(Test-PublicFiles $public)
$words = Get-PrivateWords $PrivateWord
foreach ($name in $public.Keys | Sort-Object) { if ((Find-PrivateWords ([IO.File]::ReadAllBytes("$ProjectRoot\$($public[$name])")) $words) -gt 0) { $problems += "$name : a private word of this computer" } }
"$($public.Count) public files, $($problems.Count) problems"
$problems
if ($problems) { exit 1 }
if (-not $Check) { [void](Export-PublicFiles $To); "written to $To" }
exit 0
