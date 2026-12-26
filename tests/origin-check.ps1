<#
.SYNOPSIS
    Looks for third-party code in the source archives and fails when packaging/licenses/components.json does not know it.

.DESCRIPTION
    Reads the unchanged archives of OCCT, FreeType, Draco and RapidJSON that the packages are built from. Each text
    file of a part that is built or shipped is searched for a notice of another copyright holder than the project's
    own, for the name of another license, and for a known sentence such as "Numerical Recipes" or "netlib". Each hit
    must belong to an entry of components.json: a component, whose license text is in the package, or a point of the
    list "review", which a person must decide (docs/LEGAL-REVIEW.md). An entry without a file is an error too.

    This finds notices. It cannot find code that was copied without one, and it is not a legal review.
    A new OCCT version needs it before its first package: docs/ADDING-OCCT-VERSION.md. Exit code 0: no problem.

    With -Vcpkg, the archives are those of -Config, found by the SHA-512 of its ports: the downloads may also have
    those of other OCCT versions. -Archives is a folder with one archive for each component.

.EXAMPLE
    .\tests\origin-check.ps1 -Config occt-8.0.2 -Vcpkg <vcpkg> -Work out\origins
#>
param([string]$Config, [string]$Vcpkg, [string]$Archives, [Parameter(Mandatory = $true)][string]$Work, [string]$List)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
. "$root\scripts\common.ps1"
if ([bool]$Vcpkg -eq [bool]$Archives) { throw 'give -Vcpkg or -Archives' }
$pins = Get-Pins $Config
if (-not $List) { $List = "$root\packaging\licenses\components.json" }
if (Test-Path -LiteralPath $Work) { throw "$Work exists already: choose a new folder." }
$known = Get-KnownComponents $pins.Config $List
$sources = if ($Vcpkg) { Get-SourceArchives $pins $Vcpkg }
$parts = [ordered]@{
    # own: the holders and licenses of the component itself. skip: not built and not shipped.
    occt      = @{ Pattern = '*OCCT*.tar.gz';      Folders = 'src', 'resources';              Own = '(?i)Open ?CASCADE|Matra|GNU Lesser General Public License version 2\.1'; Skip = '^src/Draw/|/GTests/|^resources/(DrawResources|XRResources|samples)/' }
    freetype  = @{ Pattern = 'freetype-*.tar.gz';  Folders = 'src', 'include';                Own = 'David Turner|FreeType|^/\*  Copyright \(C\) [\d-]+ by +\*/|Adobe Systems|Google|Codeweavers|suzuki toshiya|Just van Rossum|Masatake|Roberto Alameda|Red Hat K\.K|Gerbrand|Behdad|Antti|Alexei|Copyright \(C\) Y?[\d, -]+ ?by$|Copyright [\d, -]+ by$|Bradley Grainger|ATEAM|Nikhil|Moazin|Anurag|Charlie Jiang|Vincent Torri|Sean McBride|Oliver Taubmann|Dominik|Priyesh|Craig White|Derek|Armin Hasitzka'; Skip = '^src/tools/|^src/.*\.(diff|patch)$' }
    draco     = @{ Pattern = 'google-draco-*.tar.gz'; Folders = 'src';                        Own = 'The Draco Authors|Apache License|Google LLC|Google Inc'; Skip = '^src/draco/(tools|javascript|unity|maya|io/(gltf|tiny_gltf)|texture|scene|material)' }
    rapidjson = @{ Pattern = 'Tencent-rapidjson-*.tar.gz'; Folders = 'include';               Own = 'THL A29 Limited|Tencent|MIT License|licenses/MIT|IBM Corporation'; Skip = '^$' }
}
$notice = [regex]::new('(copyright|\(c\)|\u00A9)[^a-z\r\n]{0,6}(\d{4}|by\b)|copyright:? +\(c\)|\bGNU (Lesser |Library |Affero )?General Public|\bGNU Bison|public domain|\b(MIT|BSD|Apache|Boost Software|Mozilla Public|zlib|UNICODE) LICEN[SC]E|SPDX-License|numerical recipes|graphics gems|netlib|(downloaded|taken|copied|borrowed|adapted|derived) from:? *(https?:|www\.|the book)|stackoverflow|MurmurHash ?\d|smhasher|sedgewick|mathematical handbook', 'IgnoreCase, Compiled')
New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
# The files of a .tar.gz, read in memory: nothing of the archive is written to the disk. -Take: which paths.
function Read-Archive([string]$Path, [scriptblock]$Take, [scriptblock]$Use) {
    $memory = New-Object IO.MemoryStream
    $file = [IO.File]::OpenRead($Path); $gzip = New-Object IO.Compression.GZipStream($file, [IO.Compression.CompressionMode]::Decompress)
    try { $gzip.CopyTo($memory) } finally { $gzip.Dispose(); $file.Dispose() }
    $all = $memory.GetBuffer(); $length = $memory.Length; $ascii = [Text.Encoding]::ASCII; $at = 0; $long = $null
    while ($at + 512 -le $length -and $all[$at] -ne 0) {
        $size = [Convert]::ToInt64($ascii.GetString($all, $at + 124, 11).Trim([char]0, ' '), 8)
        $type = [char]$all[$at + 156]
        $entryName = $ascii.GetString($all, $at, 100).Split([char]0)[0]
        $prefix = $ascii.GetString($all, $at + 345, 155).Split([char]0)[0]; if ($prefix) { $entryName = "$prefix/$entryName" }
        $data = $at + 512
        if ($type -eq 'L') { $long = $ascii.GetString($all, $data, $size).Trim([char]0) }
        elseif ($type -eq 'x') { $path = [regex]::Match([Text.Encoding]::UTF8.GetString($all, $data, $size), '\d+ path=([^\n]+)\n'); if ($path.Success) { $long = $path.Groups[1].Value } }
        elseif ($type -ne 'g') {
            if ($long) { $entryName = $long; $long = $null }
            $relative = $entryName -replace '^[^/]+/', ''
            if (($type -eq '0' -or $type -eq [char]0) -and (& $Take $relative)) { & $Use $relative ([Text.Encoding]::UTF8.GetString($all, $data, $size)) }
        }
        $at = $data + [math]::Ceiling($size / 512) * 512
    }
}
$problems = @(); $watch = [Diagnostics.Stopwatch]::StartNew()
foreach ($name in $parts.Keys) {
    $part = $parts[$name]
    if ($sources) {
        if (-not $sources[$name].File) { throw "no archive of $name with the SHA-512 of its port in $Vcpkg\downloads" }
        $path = $sources[$name].File
    }
    else {
        $archive = @(Get-ChildItem -LiteralPath $Archives -Filter $part.Pattern -File)
        if ($archive.Count -ne 1) { throw "$($archive.Count) archives like $($part.Pattern) in $Archives" }
        $path = $archive[0].FullName
    }
    $own = [regex]::new($part.Own, 'Compiled'); $skip = [regex]::new($part.Skip)
    $entries = @(@($known.components) + @($known.review) | Where-Object inside -eq $name)
    $state = @{ Used = @{}; Hits = 0; Count = 0; Problems = @() }
    $lines = New-Object Collections.ArrayList
    $folders = '^(' + ($part.Folders -join '|') + ')/'
    Read-Archive $path { param($relative) $relative -cmatch $folders -and -not $skip.IsMatch($relative) } {
            param($relative, $text)
            $state.Count++
            foreach ($entry in $entries) { foreach ($pattern in $entry.files) { if ($relative -like $pattern) { $state.Used[$entry.name] = $true } } }
            if (-not $notice.IsMatch($text)) { return }
            $last = -1
            foreach ($match in $notice.Matches($text)) {
                if ($match.Index -lt $last) { continue }   # the same line
                $first = $text.LastIndexOf("`n", $match.Index) + 1
                $last = $text.IndexOf("`n", $match.Index); if ($last -lt 0) { $last = $text.Length }
                $line = $text.Substring($first, $last - $first)
                if ($own.IsMatch($line)) { continue }
                $owner = @($entries | Where-Object { $one = $_; ($one.holder -and $line -match $one.holder) -or @($one.files | Where-Object { $relative -like $_ }).Count })[0]
                if ($owner) { $state.Used[$owner.name] = $true; $state.Hits++ }
                else { $state.Problems += "$name $relative : $($line.Trim().Substring(0, [math]::Min(120, $line.Trim().Length)))" }
                [void]$lines.Add("$relative`t$(if ($owner) { $owner.name } else { 'UNKNOWN' })`t$($line.Trim())")
            }
    }
    $problems += $state.Problems
    if ($state.Count -eq 0) { $problems += "$name : no file was read" }
    foreach ($entry in $entries) { if (-not $state.Used[$entry.name]) { $problems += "$name : no file for the entry '$($entry.name)'" } }
    [IO.File]::WriteAllLines("$Work\$name.txt", [string[]]$lines)
    "$name : $(Split-Path $path -Leaf), $($state.Count) files read, $($state.Hits) notices of $($entries.Count) known entries"
}
"$($problems.Count) problems; $([int]$watch.Elapsed.TotalSeconds) s"
$problems | Select-Object -First 60
exit [int]($problems.Count -gt 0)
