<#
.SYNOPSIS
    Brings a clone of the public repository to the public files of the present commit, as one local commit. Never pushes.

.DESCRIPTION
    The project is developed in another repository; the public one has its own history and gets only the files of
    public-files.txt. There is one source: nobody edits a file in the public clone by hand.
    Refused: uncommitted changes here or there, a problem of scripts/export-public.ps1 (an internal word, a private word of
    this computer, a link to a file that is not public), a clone whose origin is not repositoryUrl of project.json, a
    clone that contains a commit of this repository, a clone inside this project.
    A file that is not public any more is removed. The commit has the identity of project.json and these lines at its end:
        Source-Commit: the commit here that the files come from
        Source-Manifest: the SHA-256 of MANIFEST.sha256, the list of the exported files
    With -Version, the files must be those that were validated for that version (acceptance.json of -Release), and the
    commit gets the local tag v<version>. A person looks at the commit, then pushes it: docs/RELEASING.md.

.PARAMETER Repository
    The clone: git clone <repositoryUrl> <a folder outside this project>. An empty repository is good.

.EXAMPLE
    .\scripts\update-public.ps1 -Repository ..\public -Message 'First public version' -Version 8.0.2.1 -Release out\occt-8.0.2\b1\release
#>
param(
    [Parameter(Mandatory = $true)][string]$Repository,
    [Parameter(Mandatory = $true)][string]$Message,
    [string]$Version,
    [string]$Release,
    [string[]]$PrivateWord = @()
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$project = Get-Project
$Repository = (Resolve-Path -LiteralPath $Repository).ProviderPath.TrimEnd('\')
if ("$Repository\".StartsWith("$ProjectRoot\", [StringComparison]::OrdinalIgnoreCase)) { throw 'the public clone must be outside this project' }
if ([bool]$Version -ne [bool]$Release) { throw '-Version and -Release go together' }
function Invoke-Git([string]$Folder, [string[]]$Arguments, [switch]$MayFail) {
    $ErrorActionPreference = 'Continue'
    $text = @(& git -C $Folder @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $script:gitCode = $LASTEXITCODE
    if ($gitCode -ne 0 -and -not $MayFail) { throw "git $($Arguments[0]) in $Folder : $text" }
    $text.Trim()
}
$origin = Invoke-Git $Repository @('remote', 'get-url', 'origin')
if (($origin -replace '\.git$', '') -cne $project.repositoryUrl) { throw "the origin of the clone is $origin, not $($project.repositoryUrl)" }
if ((Invoke-Git $Repository @('rev-parse', '--show-toplevel')).Replace('/', '\') -ne $Repository) { throw "$Repository is not the root of a clone" }
foreach ($folder in $ProjectRoot, $Repository) { $changes = Invoke-Git $folder @('status', '--porcelain'); if ($changes) { throw "uncommitted changes in $folder : $changes" } }
$source = Invoke-Git $ProjectRoot @('rev-parse', 'HEAD')
# Any root of this repository in the clone, on a branch, in a tag or left over: then a push could publish the history.
$roots = @((Invoke-Git $ProjectRoot @('rev-list', '--max-parents=0', '--all')) -split "`n")
if (-not $roots -or @($roots | Where-Object { $_ -notmatch '^[0-9a-f]{40,64}$' })) { throw "no first commit of this repository: $roots" }
if (@($roots | Where-Object { [void](Invoke-Git $Repository @('cat-file', '-e', "$_^{commit}") -MayFail); $gitCode -eq 0 })) { throw 'the clone has the history of this repository: use a clone of the public repository only' }

$powershell = (Get-Process -Id $PID).Path
$check = @(& $powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\export-public.ps1" -Check $(if ($PrivateWord) { '-PrivateWord', ($PrivateWord -join ',') }) 2>&1 | ForEach-Object { "$_" })
if ($LASTEXITCODE -ne 0) { throw "the public files have problems: $($check -join '; ')" }
if ($Version) {
    $record = Get-Content -LiteralPath "$Release\release.json" -Raw | ConvertFrom-Json
    $acceptance = Get-Content -LiteralPath "$Release\acceptance.json" -Raw | ConvertFrom-Json
    if ($record.version -cne $Version) { throw "the release folder is of $($record.version)" }
    if ((Get-FileSha256 "$Release\acceptance.json") -ne $record.acceptance) { throw 'acceptance.json is not the one of release.json' }
    $now = Get-InputTable; $then = @{}; foreach ($entry in $acceptance.inputs.files.PSObject.Properties) { $then[$entry.Name] = $entry.Value }
    $different = @(@($now.Keys) + @($then.Keys) | Sort-Object -Unique | Where-Object { $now[$_] -ne $then[$_] })
    if ($different) { throw "not the files that were validated for $Version : $($different -join ', ')" }
}

$new = Join-Path ([IO.Path]::GetTempPath()) "cn-public-$([Guid]::NewGuid().ToString('N'))"
try {
    $count = Export-PublicFiles $new
    # Only files that git knows are removed: the clone was clean, so every one of them is in its history.
    foreach ($name in (Invoke-Git $Repository @('-c', 'core.quotepath=off', 'ls-files')) -split "`n" | Where-Object { $_ }) { Remove-Item -LiteralPath "$Repository\$name" -Force }
    foreach ($file in Get-ChildItem -LiteralPath $new -Recurse -File) {
        $target = "$Repository\$($file.FullName.Substring($new.Length + 1))"
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item -LiteralPath $file.FullName $target -Force
    }
}
finally { if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force } }
$git = '-c', 'core.autocrlf=false', '-c', 'core.safecrlf=false'
[void](Invoke-Git $Repository ($git + @('add', '-A')))
if (-not (Invoke-Git $Repository @('status', '--porcelain'))) { "the public clone has these files already ($count)"; exit 0 }
$text = "$Message`n`nSource-Commit: $source`nSource-Manifest: $(Get-FileSha256 "$Repository\MANIFEST.sha256")"
$identity = '-c', "user.name=$($project.authors)", '-c', "user.email=$($project.contact)", '-c', 'commit.gpgsign=false'
[void](Invoke-Git $Repository ($identity + @('commit', '-q', '-m', $text)))
if ($Version) { [void](Invoke-Git $Repository ($identity + @('tag', '-a', "v$Version", '-m', "CascadeNative $Version"))) }
"$count files, commit $(Invoke-Git $Repository @('rev-parse', 'HEAD')) in $Repository; nothing was pushed"
Invoke-Git $Repository @('show', '--stat', '--format=%an <%ae>%n%B', 'HEAD') | ForEach-Object { ($_ -split "`n") | Select-Object -First 12 }
exit 0
