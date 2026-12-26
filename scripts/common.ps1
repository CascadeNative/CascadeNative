# Functions that several scripts need. Dot-source this file: it only defines functions.
# Everything that reads a binary needs dumpbin: run scripts/enter-msvc.ps1 first.

$ProjectRoot = Split-Path $PSScriptRoot

# --- Configurations and pinned values ------------------------------------------------------------
# One folder of configs/ is one ABI line: its vcpkg files are the recipe, its config.json the rest.
# Each value is written once, in the file that vcpkg reads or in config.json. The scripts read it from there.

function Get-Project { Get-Content -LiteralPath "$ProjectRoot\project.json" -Raw | ConvertFrom-Json }

function Get-ConfigNames { @(Get-ChildItem -LiteralPath "$ProjectRoot\configs" -Directory | Where-Object { Test-Path -LiteralPath "$($_.FullName)\config.json" } | ForEach-Object Name) }

# The folder of a configuration. An unknown name is refused, never replaced by another one.
function Get-ConfigFolder([string]$Config) {
    if (-not $Config) { $Config = (Get-Project).defaultConfig }
    $known = Get-ConfigNames
    if ($known -cnotcontains $Config) { throw "Unknown configuration '$Config'. Known: $($known -join ', ')." }
    "$ProjectRoot\configs\$Config"
}

function Get-FirstMatch([string]$File, [string]$Pattern) {
    $match = [regex]::Match([IO.File]::ReadAllText((Join-Path $ProjectRoot $File)), $Pattern)
    if (-not $match.Success) { throw "$File does not contain '$Pattern'." }
    $match.Groups[1].Value
}

function Get-Pins([string]$Config) {
    $folder = Get-ConfigFolder $Config
    $name = Split-Path $folder -Leaf
    $settings = Get-Content -LiteralPath "$folder\config.json" -Raw | ConvertFrom-Json
    if ($settings.name -cne $name) { throw "configs\$name\config.json names '$($settings.name)'." }
    $relative = "configs/$name"
    $port = "$relative/ports/opencascade"
    $list = (Get-FirstMatch "$port/portfile.cmake" 'set\(CN_OCCT_TOOLKITS\s([^)]*)\)') -replace '(?m)#.*$', ''
    $pins = [pscustomobject]@{
        Config        = $name
        ConfigFolder  = $folder
        Settings      = $settings
        Version       = Get-FirstMatch "$relative/vcpkg.json" '"version-string": "([^"]+)"'
        Triplet       = $settings.triplet
        Rid           = $settings.rid
        MsvcToolset   = Get-FirstMatch "$relative/triplets/$($settings.triplet).cmake" 'VCPKG_PLATFORM_TOOLSET_VERSION ([\d.]+)'
        WindowsSdk    = $settings.windowsSdk   # vcpkg has no option for it, so the scripts check it instead
        VcpkgCommit   = Get-FirstMatch "$relative/vcpkg-configuration.json" '"baseline": "([0-9a-f]{40})"'
        VcpkgTool     = $settings.vcpkgTool
        Freetype      = Get-FirstMatch "$relative/vcpkg.json" '"freetype", "version": "([^"]+)"'
        Rapidjson     = (Get-FirstMatch "$relative/vcpkg.json" '"rapidjson", "version": "([^"]+)"') + '#' +
                        (Get-FirstMatch "$relative/vcpkg.json" '"rapidjson".*"port-version": (\d+)')
        Draco         = Get-FirstMatch "$relative/vcpkg.json" '"draco", "version": "([^"]+)"'
        # The date that the files changed by the build give (LGPL-2.1, section 2a): the day this configuration was made.
        ChangedOn     = $settings.changedOn
        OcctVersion   = Get-FirstMatch "$port/vcpkg.json" '"version": "([^"]+)"'
        OcctTag       = Get-FirstMatch "$port/portfile.cmake" 'REF (\S+)'
        OcctSha512    = Get-FirstMatch "$port/portfile.cmake" 'SHA512 ([0-9a-f]{128})'
        Suffix        = Get-FirstMatch "$port/portfile.cmake" 'BUILD_SHARED_LIBRARY_NAME_POSTFIX=(\S+)'
        # Every library of the build. OCCT adds TKService and TKV3d itself.
        Libraries     = @($list -split '\s+' | Where-Object { $_ }) + 'TKService', 'TKV3d', 'freetype'
        Resources     = @($settings.resources.shipped)
        # Files of the source of OCCT that its public headers include and that it does not install.
        ExtraHeaders  = @($settings.sdk.extraHeaders | Where-Object { $_ })
        # Linked into an OCCT library by the triplet: a .lib in the installed tree, never shipped.
        StaticLibraries = @($settings.libraries.static)
    }
    # The values written twice must agree: config.json and the recipe.
    if ($pins.OcctVersion -ne $settings.occt) { throw "$name : the port builds OCCT $($pins.OcctVersion), config.json says $($settings.occt)." }
    if ($pins.Suffix -cne "-$($settings.abiLine)") { throw "$name : the port uses the suffix $($pins.Suffix), config.json the line $($settings.abiLine)." }
    if ($pins.Libraries.Count -ne $settings.libraries.count) { throw "$name : the port builds $($pins.Libraries.Count) libraries, config.json says $($settings.libraries.count)." }
    $freetypeName = [IO.File]::ReadAllText("$folder\freetype-name.cmake")
    if ($freetypeName -cnotmatch "RUNTIME_OUTPUT_NAME freetype-$([regex]::Escape($settings.abiLine))\)") { throw "$name : freetype-name.cmake does not give the name freetype-$($settings.abiLine)." }
    if ("$($settings.changedOn)" -notmatch '^\d{4}-\d\d-\d\d$') { throw "$name : config.json needs changedOn, a date such as 2026-12-25." }
    if ($settings.abiKey -and $settings.abiKey -cnotmatch '^[0-9a-f]{64}$') { throw "$name : abiKey is not a SHA-256." }
    foreach ($other in Get-ConfigNames | Where-Object { $_ -cne $name }) {
        if ((Get-Content -LiteralPath "$ProjectRoot\configs\$other\config.json" -Raw | ConvertFrom-Json).abiLine -eq $settings.abiLine) { throw "$name and $other have one ABI line, $($settings.abiLine): each configuration needs its own." }
    }
    if (-not $pins.Version.StartsWith("$($pins.OcctVersion)."))  { throw "$name : the version $($pins.Version) does not start with OCCT $($pins.OcctVersion)." }
    $pins
}

# --- SHA-256 -------------------------------------------------------------------------------------

function Get-Sha256([byte[]]$Bytes) {
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($algorithm.ComputeHash($Bytes)).Replace('-', '').ToLowerInvariant() }
    finally { $algorithm.Dispose() }
}

function Get-TextSha256([string]$Text) { Get-Sha256 ([Text.Encoding]::UTF8.GetBytes($Text)) }

function Get-FileSha256([string]$Path) { Get-Sha256 ([IO.File]::ReadAllBytes($Path)) }

# One SHA-256 for a table "name -> SHA-256". Ordinal order: the culture of the computer must not change it.
function Get-TableSha256([hashtable]$Table) {
    $names = [string[]]@($Table.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    Get-TextSha256 (($names | ForEach-Object { "$_ $($Table[$_])`n" }) -join '')
}

# The files that decide what vcpkg builds (the folder of the configuration), or with -WithScripts also what
# the scripts make of it. Documents (*.md) decide nothing: the public copy of the port has another README.
function Get-RecipeSha256([string]$Config, [switch]$WithScripts) {
    $folders = @("configs\$(Split-Path (Get-ConfigFolder $Config) -Leaf)") + $(if ($WithScripts) { 'scripts', 'project.json' })
    $files = @($folders | ForEach-Object { Get-Item -LiteralPath "$ProjectRoot\$_" } | ForEach-Object { if ($_.PSIsContainer) { Get-ChildItem -LiteralPath $_.FullName -Recurse -File | Where-Object Extension -ne '.md' } else { $_ } })
    $table = @{}
    foreach ($file in $files) {
        $table[$file.FullName.Substring($ProjectRoot.Length + 1).Replace('\', '/')] = Get-FileSha256 $file.FullName
    }
    Get-TableSha256 $table
}

# --- The source archives and the code of others inside them --------------------------------------

function Get-FileSha512([string]$Path) {
    $algorithm = [Security.Cryptography.SHA512]::Create(); $stream = [IO.File]::OpenRead($Path)
    try { [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() } finally { $stream.Dispose(); $algorithm.Dispose() }
}

# The source archive of each component of one configuration, by the SHA-512 of its port: the downloads of vcpkg may hold
# the archives of several OCCT versions. Component -> Port, Sha512, File ($null when it was not downloaded yet).
function Get-SourceArchives($Pins, [string]$Vcpkg) {
    $versions = [ordered]@{ occt = $Pins.OcctVersion; freetype = $Pins.Freetype; draco = $Pins.Draco; rapidjson = $Pins.Rapidjson }
    $hashes = @{}
    foreach ($file in Get-ChildItem -LiteralPath "$Vcpkg\downloads" -File -Filter *.tar.gz -ErrorAction SilentlyContinue) { $hashes[(Get-FileSha512 $file.FullName)] = $file.FullName }
    $archives = [ordered]@{}
    foreach ($name in $versions.Keys) {
        $port = if ($name -eq 'occt') { "$($Pins.ConfigFolder)\ports\opencascade" } else { "$Vcpkg\ports\$name" }
        # The recipe in the vcpkg clone must be the one of the pinned version, or another archive would be taken.
        if ($name -ne 'occt') {
            $text = [IO.File]::ReadAllText("$port\vcpkg.json"); $revision = [regex]::Match($text, '"port-version":\s*(\d+)').Groups[1].Value
            $version = [regex]::Match($text, '"version(?:-\w+)?":\s*"([^"]+)"').Groups[1].Value
            if ($version -ne ($versions[$name] -split '#')[0] -or ($name -eq 'rapidjson' -and "$version#$(if ($revision) { $revision } else { 0 })" -ne $versions[$name])) { throw "the port $name of the vcpkg clone is $version, $($Pins.Config) needs $($versions[$name]): choose a vcpkg commit whose ports have the pinned versions" }
        }
        $sha512 = [regex]::Match([IO.File]::ReadAllText("$port\portfile.cmake"), 'SHA512\s+([0-9a-f]{128})').Groups[1].Value
        if (-not $sha512) { throw "no SHA-512 in the port $name" }
        $archives[$name] = [pscustomobject]@{ Port = $port; Sha512 = $sha512; File = $hashes[$sha512] }
    }
    $archives
}

# packaging/licenses/components.json for one configuration: an entry with "configs" belongs only to those.
function Get-KnownComponents([string]$Config, [string]$List = "$ProjectRoot\packaging\licenses\components.json") {
    $all = Get-Content -LiteralPath $List -Raw -Encoding UTF8 | ConvertFrom-Json
    $take = { param($entries) @($entries | Where-Object { $_ -and (-not $_.configs -or @($_.configs) -ccontains $Config) }) }
    [pscustomobject]@{ components = @(& $take $all.components); review = @(& $take $all.review) }
}

# --- The public files ----------------------------------------------------------------------------

# public-files.txt: path in the public copy -> file of the project that gives its content.
function Get-PublicFiles {
    $names = @(Get-ChildItem -LiteralPath $ProjectRoot -File) + @(Get-ChildItem -LiteralPath $ProjectRoot -Directory | Where-Object Name -notin 'out', '.git', 'vcpkg_installed' | Get-ChildItem -Recurse -File) |
        ForEach-Object { $_.FullName.Substring($ProjectRoot.Length + 1).Replace('\', '/') } | Where-Object { $_ -notmatch '(^|/)(bin|obj)/' }
    $public = @{}
    foreach ($line in [IO.File]::ReadAllLines("$ProjectRoot\public-files.txt") | Where-Object { $_ -and -not $_.StartsWith('#') }) {
        $pattern, $source = $line -split ' = ', 2
        if ($source) {
            if (-not $public.ContainsKey($pattern) -or -not (Test-Path -LiteralPath "$ProjectRoot\$source")) { throw "public-files.txt: '$line' names a file that does not exist" }
            $public[$pattern] = $source; continue
        }
        $regex = '^' + [regex]::Escape($pattern).Replace('\*\*', '.+').Replace('\*', '[^/]*') + '$'
        $found = @($names | Where-Object { $_ -cmatch $regex })
        if (-not $found) { throw "public-files.txt: no file for '$pattern'" }
        foreach ($name in $found) { $public[$name] = $name }
    }
    $public
}

# The inputs of the packages, the tests and the sources archive: public path -> SHA-256 of its content.
function Get-InputTable {
    $public = Get-PublicFiles; $table = @{}
    foreach ($name in $public.Keys) { $table[$name] = Get-FileSha256 "$ProjectRoot\$($public[$name])" }
    $table
}

# What must not be in a public file: an internal word (their list is internal too), or a link to a file that is not public.
function Test-PublicFiles($Public) {
    $words = "$ProjectRoot\docs\internal\internal-words.txt"
    $pattern = if (Test-Path -LiteralPath $words) { (@([IO.File]::ReadAllLines($words) | Where-Object { $_ -and -not $_.StartsWith('#') }) -join '|') }
    foreach ($name in $Public.Keys | Sort-Object) {
        $text = [IO.File]::ReadAllText("$ProjectRoot\$($Public[$name])")
        if ($pattern) { foreach ($match in [regex]::Matches($text, $pattern, 'IgnoreCase') | Select-Object -First 3) { "$name : an internal word, line $($text.Substring(0, $match.Index).Split("`n").Count)" } }
        if ($name -notlike '*.md' -or $name -like 'packaging/*') { continue }
        $folder = if ($name.Contains('/')) { $name.Substring(0, $name.LastIndexOf('/')) } else { '' }
        foreach ($match in [regex]::Matches($text, '\]\(([^)#:\s]+)(#[^)]*)?\)')) {
            $target = [Uri]::UnescapeDataString((New-Object Uri((New-Object Uri("http://x/$folder/")), $match.Groups[1].Value)).AbsolutePath).Trim("/").Replace('\', '/').TrimEnd('/')
            if (-not $Public.ContainsKey($target) -and -not @($Public.Keys | Where-Object { $_.StartsWith("$target/") })) { "$name : a link to $($match.Groups[1].Value), which is not public" }
        }
    }
}

# Writes the public files into a new folder, with a MANIFEST.sha256 of them.
function Export-PublicFiles([string]$To) {
    if (Test-Path -LiteralPath $To) { throw "$To exists already: choose a new folder." }
    $public = Get-PublicFiles
    $problems = @(Test-PublicFiles $public)
    if ($problems) { throw "$($problems.Count) problems in the public files: $(($problems | Select-Object -First 12) -join '; ')" }
    foreach ($name in $public.Keys) {
        New-Item -ItemType Directory -Force (Split-Path "$To\$name") | Out-Null
        Copy-Item -LiteralPath "$ProjectRoot\$($public[$name])" "$To\$name"
    }
    $names = [string[]]@($public.Keys); [Array]::Sort($names, [StringComparer]::Ordinal)
    [IO.File]::WriteAllText("$To\MANIFEST.sha256", (($names | ForEach-Object { "$(Get-FileSha256 "$To\$_")  $_`n" }) -join ''))
    $names.Count
}

# Says whether two reports come from one computer, without saying which one: a hash with a salt that changes with each release.
function Get-ComputerMark([string]$Salt) {
    $id = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography').MachineGuid
    if (-not $id) { throw 'this computer has no MachineGuid' }
    Get-TextSha256 "$Salt $id"
}

# kit.json of the folder for another computer: its files, packages and the mark of this computer. tests/cross-machine.ps1.
function Write-KitPlan([string]$Kit, [string]$Version, [string]$Suffix, [int]$Functions) {
    $runtime = "CascadeNative.Runtime.win-x64.$Version.nupkg"
    $salt = "$Version $(Get-FileSha256 "$Kit\packages\$runtime")"
    Remove-Item -LiteralPath "$Kit\kit.json" -ErrorAction SilentlyContinue
    $list = @(Get-ChildItem -LiteralPath $Kit -Recurse -File | Sort-Object FullName | ForEach-Object { [ordered]@{ name = $_.FullName.Substring($Kit.Length + 1); sha256 = Get-FileSha256 $_.FullName } })
    $packages = @(Get-ChildItem -LiteralPath "$Kit\packages" -File | Sort-Object Name | ForEach-Object { [ordered]@{ name = $_.Name; sha256 = Get-FileSha256 $_.FullName } })
    $value = [ordered]@{ version = $Version; salt = $salt; computer = Get-ComputerMark $salt; runtime = $runtime; library = "TKDEGLTF$Suffix.dll"; functions = $Functions; packages = $packages; files = $list }
    [IO.File]::WriteAllText("$Kit\kit.json", (($value | ConvertTo-Json -Depth 5) + "`n"))
}

# git in the project, "" when it is not a repository: the folder of a sources archive, for example. With "Stop",
# Windows PowerShell makes an exception of each line that a program writes to its error stream.
function Get-GitText([string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $text = @(& git -C $ProjectRoot @Arguments 2>$null)
    if ($LASTEXITCODE -ne 0) { $text = @() }
    $global:LASTEXITCODE = 0
    ($text -join "`n").Trim()
}

# --- Acceptance ----------------------------------------------------------------------------------

# What must have PASSED before a release, one line for each: scripts/validate.ps1 records them, scripts/publish-check.ps1
# refuses a release without one of them. Remove a line only with its test, and write why in CHANGELOG.md.
$RequiredChecks = [ordered]@{
    'E0.self-test'        = 'the scripts and their negative tests'
    'E0.migration-fake'   = 'version changes with packages of the worst case'
    'E0.new-version'      = 'a second configuration, made by scripts/new-config.ps1, changes nothing for the others'
    'E0.origins'          = 'no unknown notice of others in the source archives'
    'E1.freetype'         = 'FreeType and its name'
    'E2.names'            = 'the names inside every DLL and import library'
    'E2.abi-key'          = 'the abiKey is the recorded one'
    'E2.machine-paths'    = 'no path of the build computer in a binary'
    'E3.sdk-moved'        = 'the SDK in another folder, for an independent program'
    'E3.headers'          = 'every public header compiled alone'
    'E3.configurations'   = 'the configurations of a user, and the C++ runtimes that are refused'
    'E4.two-occt'         = 'another OCCT in the same process'
    'E5.packages'         = 'the contents of the candidate packages'
    'E5.consumers'        = 'the candidate in .NET programs, build and publish'
    'E6.refusals'         = 'the wrong combinations are refused'
    'E6.abi-line'         = 'the ABI against the version before it'
    'E7.functions'        = 'the functions of OCCT with the candidate'
    'E7.migration'        = 'version changes with the candidate and the real versions before it'
    'E7.old-consumers'    = 'programs built with an older SDK of the line'
    'E7.runtime-check'    = 'the diagnostic and the faults that it must find'
    'E7.cross-machine-kit' = 'the folder of the tests for another computer works here'
    'E8.pack-twice'       = 'the same bytes when packed again from the sources archive'
    'E8.sources'          = 'the sources archive alone passes E0'
    'E8.gate'             = 'the gate refuses each forged or incomplete release'
}

# The evidence of each check, by name ("*": at least one file). publish-check.ps1 refuses a release when acceptance.json
# does not list it, so a deleted file cannot be hidden by a new acceptance.json without its line.
$RequiredEvidence = [ordered]@{
    'E0.self-test'        = 'E0-self-test.txt', 'E0-files.txt', 'E0-tools.txt', 'E0-plan.txt'
    'E0.migration-fake'   = 'E0-migration-fake.txt', 'E0-migration-fake.json'
    'E0.new-version'      = @('E0-new-version.txt')
    'E0.origins'          = @('E0-origins.txt')
    'E1.freetype'         = 'E1-names.txt', 'E1-sha256.txt'
    'E2.names'            = 'E2-names.txt', 'E2-dll-sha256.txt', 'E2-manifest.json', 'E2-origin.txt', 'E2-compilation.txt'
    'E2.abi-key'          = @('E2-abikey.txt')
    'E2.machine-paths'    = @('E2-machine-paths.txt')
    'E3.sdk-moved'        = 'E3-report.json', 'E3-run.txt', 'E3-paths.txt', 'E3-load.txt', 'E3-portable.txt'
    'E3.headers'          = @('E3-headers.txt')
    'E3.configurations'   = @('E3-configurations.txt')
    'E4.two-occt'         = 'E4-summary.txt', 'E4-control.json', 'E4-std-first.json', 'E4-std-last.json', 'E4-std-between.json'
    'E5.packages'         = 'E5-candidate-sha256.txt', 'E5-packages.txt', 'E5-packages-control.txt'
    'E5.consumers'        = 'E5-summary.txt', 'E5-files.txt', 'E5-sdk.json', 'E5-moved-*.json'
    'E6.refusals'         = 'E6-summary.txt', 'E6-missing.txt', 'E6-abi-changed.txt', 'E6-abi-line-summary.txt'
    'E6.abi-line'         = @('E6-abi-line.txt')
    'E7.functions'        = 'E7-functional.json', 'E7-functional.txt', 'E7-summary.txt'
    'E7.migration'        = 'E7-migration.json', 'E7-migration.txt'
    'E7.old-consumers'    = @('E7-consumer-*.json')
    'E7.runtime-check'    = 'E7-runtime-check.txt', 'E7-runtime-check-*.txt'
    'E7.cross-machine-kit' = 'E7-cross-machine-here.json', 'E7-cross-machine-here.txt'
}

# The first release has nothing to be compared with. These checks, and no others, may then be 'NOT APPLICABLE', never
# 'PASSED'. As soon as a version was published (published or deprecated), they must run: of the same line for the ABI,
# of any line for the change of the version.
$FirstReleaseChecks = @{ 'E6.abi-line' = 'line'; 'E7.old-consumers' = 'line'; 'E7.migration' = 'any' }

# The records of the versions that were published, other than this one.
function Get-PublishedReleases([string]$Except) {
    @(Get-ChildItem -Path "$ProjectRoot\releases\*\release.json" -ErrorAction SilentlyContinue | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json } |
        Where-Object { $_.status -in 'published', 'deprecated' -and $_.version -ne $Except })
}

# The problems of the checks, the steps and the list of the evidence of an acceptance.json.
function Test-AcceptanceChecks($Acceptance, $Published) {
    foreach ($id in $RequiredChecks.Keys) {
        $check = $Acceptance.checks.$id
        if (-not $check) { "$id is missing: $($RequiredChecks[$id])"; continue }
        if ($check.result -ceq 'NOT APPLICABLE' -and $FirstReleaseChecks.ContainsKey($id)) {
            $before = @($Published | Where-Object { $_ -and ($FirstReleaseChecks[$id] -eq 'any' -or $_.abiLine -eq $Acceptance.abiLine) } | ForEach-Object version)
            if ($before) { "$id is 'NOT APPLICABLE', but $($before -join ', ') is published: $($RequiredChecks[$id])" }
            continue
        }
        if ($check.result -cne 'PASSED') { "$id is '$($check.result)', not PASSED: $($RequiredChecks[$id])"; continue }
        foreach ($pattern in $RequiredEvidence[$id]) {
            if (-not @($Acceptance.evidence.PSObject.Properties.Name | Where-Object { $_ -like $pattern })) { "acceptance.json does not list the evidence $pattern of $id" }
        }
    }
    foreach ($step in 'E0', 'E1', 'E2', 'E3', 'E4', 'E5', 'E6', 'E7') {
        $result = $Acceptance.steps.$step
        if ("$($result.result)" -cne 'PASSED') { "$step is '$($result.result)', not PASSED" }
        elseif ($result.inputs -ne $Acceptance.inputs.sha256) { "$step ran with other files of the project" }
        foreach ($name in "$step-result.txt", "$step-checks.json") { if (-not $Acceptance.evidence.$name) { "acceptance.json does not list the evidence $name" } }
    }
}

# --- Binaries ------------------------------------------------------------------------------------

function Get-DllInfo([string]$Path) {
    $text = (& dumpbin /nologo /headers /exports /dependents $Path) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "dumpbin failed on $Path." }
    $first = { param($pattern) $match = [regex]::Match($text, $pattern); if ($match.Success) { $match.Groups[1].Value } }
    $table = $text.IndexOf('ordinal hint RVA')
    $exports = if ($table -ge 0) {
        [regex]::Matches($text.Substring($table), '(?m)^\s+\d+\s+[0-9A-F]+\s+[0-9A-F]{8}\s+(\S+)') | ForEach-Object { $_.Groups[1].Value }
    }
    [pscustomobject]@{
        Machine       = & $first '(?m)^\s+(\S+) machine \('
        LinkerVersion = & $first '(?m)^\s+(\S+) linker version'
        ExportName    = & $first 'exports for (\S+)'
        Exports       = @($exports)
        # The normal and the delay-load dependencies.
        Imports       = @([regex]::Matches($text, '(?mi)^ {4}(\S+\.(?:dll|drv))[ \r]*$') | ForEach-Object { $_.Groups[1].Value })
    }
}

# The DLL that an import library points to. The output is long: stop at the first name.
function Get-LibraryTarget([string]$Path) {
    & dumpbin /nologo /headers $Path | Select-String 'DLL name\s+: (\S+)' | Select-Object -First 1 |
        ForEach-Object { $_.Matches[0].Groups[1].Value }
}

# --- An installed or staged build ----------------------------------------------------------------

# The public OCCT headers: name -> SHA-256. OCCT installs them without subfolders; the folders beside
# them belong to FreeType and RapidJSON.
function Get-HeaderTable([string]$Installed) {
    $table = @{}
    foreach ($file in Get-ChildItem -LiteralPath "$Installed\include" -File | Where-Object Name -ne 'ft2build.h') {
        $table[$file.Name] = if ($file.Name -eq 'Standard_Version.hxx') {
            # OCCT writes the build date in the first line: "// Created on: 2026-12-24".
            Get-TextSha256 ([IO.File]::ReadAllText($file.FullName) -replace '\A// Created on: [^\r\n]*', '')
        } else { Get-FileSha256 $file.FullName }
    }
    if ($table.Count -eq 0) { throw "No header in $Installed\include." }
    $table
}

# The macros and flags that OCCT gives to its users.
function Get-UserDefinition([string]$Installed) {
    @(Get-Content -LiteralPath "$Installed\share\opencascade\OpenCASCADECompileDefinitionsAndFlags-release.cmake" |
        ForEach-Object { ($_ -replace '\s+', ' ').Trim() } | Where-Object { $_ -and $_ -notlike '#*' })
}

# vcpkg's own record of every input of a port: name -> value.
function Get-AbiInfo([string]$Installed, [string]$Port) {
    $table = @{}
    foreach ($line in Get-Content -LiteralPath "$Installed\share\$Port\vcpkg_abi_info.txt") {
        $name, $value = $line -split ' ', 2
        $table[$name] = $value
    }
    $table
}

function Get-PortVersion([string]$Installed, [string]$Port) {
    $spdx = Get-Content -LiteralPath "$Installed\share\$Port\vcpkg.spdx.json" -Raw | ConvertFrom-Json
    $version = @($spdx.packages | Where-Object SPDXID -eq 'SPDXRef-port')[0].versionInfo
    if (-not $version) { throw "No version of $Port in its vcpkg.spdx.json." }
    $version
}

# The tools that really built OCCT: from CMakeCache.txt, not from the current environment.
function Get-BuildTools([string]$CMakeCache) {
    $text = [IO.File]::ReadAllText($CMakeCache)
    $value = {
        param($name)
        $match = [regex]::Match($text, "(?m)^$name`:[A-Z]+=([^\r\n]*)")
        if (-not $match.Success) { throw "$CMakeCache has no $name." }
        $match.Groups[1].Value
    }
    $compiler = & $value 'CMAKE_CXX_COMPILER'
    $ninja = & $value 'CMAKE_MAKE_PROGRAM'
    [pscustomobject]@{
        MsvcToolset  = [regex]::Match($compiler, '/MSVC/([\d.]+)/').Groups[1].Value
        ClVersion    = (Get-Item -LiteralPath $compiler).VersionInfo.FileVersion
        WindowsSdk   = [regex]::Match((& $value 'CMAKE_RC_COMPILER'), '/(10\.[\d.]+)/').Groups[1].Value
        CMake        = ('MAJOR', 'MINOR', 'PATCH' | ForEach-Object { & $value "CMAKE_CACHE_${_}_VERSION" }) -join '.'
        Ninja        = "$(& $ninja --version)"
        CppStandard  = [int]((& $value 'BUILD_CPP_STANDARD') -replace '\D', '')
        Allocator    = & $value 'USE_MMGR_TYPE'
    }
}

# --- Privacy -------------------------------------------------------------------------------------

# The words that must never leave this computer, found on it and never written down: the user's account,
# folder and computer names, and the name and e-mail address of the global Git identity (read, never changed).
# HorsTheCode and the contact address of project.json are public, not private.
function Get-PrivateWords([string[]]$Extra = @()) {
    $words = @($env:USERNAME, $env:COMPUTERNAME, $env:USERPROFILE, (Split-Path $env:USERPROFILE -Leaf)) + $Extra
    if ($env:USERDOMAIN -and $env:USERDOMAIN -ne $env:COMPUTERNAME) { $words += $env:USERDOMAIN }
    if (Get-Command git -ErrorAction SilentlyContinue) {
        foreach ($key in 'user.name', 'user.email') {
            $value = "$(& git config --global --get $key 2>$null)".Trim()
            if (-not $value) { continue }
            $words += $value
            if ($key -eq 'user.email') {
                $domain = $value.Split('@')[-1]
                $words += $domain, $domain.Split('.')[0]
            }
            else { $words += @($value -split '\s+' | Where-Object Length -ge 4) }
        }
    }
    # The public identity and contact are not private, nor a part of them (a public mail domain, for example).
    $project = Get-Project
    $public = "$($project.authors) $($project.contact)".ToLowerInvariant()
    @($words | Where-Object { $_ -and $_.Length -ge 4 -and -not $public.Contains($_.ToLowerInvariant()) } | Sort-Object -Unique)
}

# How many of the words are in these bytes, read as Latin-1 and UTF-16, any case. Never says which.
function Find-PrivateWords([byte[]]$Bytes, [string[]]$Words) {
    $latin = [Text.Encoding]::GetEncoding(28591)
    $texts = @($latin.GetString($Bytes), [Text.Encoding]::Unicode.GetString($Bytes))
    if ($Bytes.Length -gt 1) { $texts += [Text.Encoding]::Unicode.GetString($Bytes, 1, $Bytes.Length - 1) }
    @($Words | Where-Object {
            $word = $_
            @(foreach ($form in @($word, $word.Replace('\', '/'), $word.Replace('\', '\\')) | Select-Object -Unique) { $texts | Where-Object { $_.IndexOf($form, [StringComparison]::OrdinalIgnoreCase) -ge 0 } }).Count
        }).Count
}

# Every file of a folder and every entry of its archives (.nupkg, .zip), except the unchanged third-party
# source archives (.tar.gz), whose SHA-512 is that of the upstream download. Returns the names with a word.
function Test-Privacy([string]$Folder, [string[]]$Words) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($file in Get-ChildItem -LiteralPath $Folder -Recurse -File | Sort-Object FullName) {
        $relative = $file.FullName.Substring($Folder.TrimEnd('\').Length + 1)
        if ($file.Extension -in '.nupkg', '.zip') {
            $zip = [IO.Compression.ZipFile]::OpenRead($file.FullName)
            try {
                foreach ($entry in $zip.Entries | Where-Object { $_.Name -and $_.Name -notlike '*.tar.gz' }) {
                    $stream = $entry.Open()
                    try { $bytes = (New-Object IO.BinaryReader($stream)).ReadBytes([int]$entry.Length) } finally { $stream.Dispose() }
                    if ((Find-PrivateWords $bytes $Words) -gt 0) { "$relative!$($entry.FullName)" }
                }
            }
            finally { $zip.Dispose() }
        }
        elseif ((Find-PrivateWords ([IO.File]::ReadAllBytes($file.FullName)) $Words) -gt 0) { $relative }
    }
}

# --- The files of a Runtime package ---------------------------------------------------------------

# The list of the files of a Runtime package: buildTransitive/cascadenative-<line>.files.txt. Made from the
# manifest, so there is one source. The build targets of the package read it and write it beside the DLLs of an
# output, where it is the record of what the package put there; sdk/include/cascadenative/runtime_check.h and
# Test-RuntimeFolder read it there. One line per file, "dll|<name>|<SHA-256>|<bytes>" or "resource|<path>|...".
function New-RuntimeFileList($Manifest, [string]$Id, [string]$Version) {
    $lines = @('# The files of a CascadeNative Runtime, format 1. Made by scripts/pack.ps1. Do not edit.',
        "package=$Id", "version=$Version", "occt=$($Manifest.abi.occt)", "line=$($Manifest.abi.line)", "abiKey=$($Manifest.abi.key)")
    $lines += @($Manifest.files | ForEach-Object { "dll|$($_.name)|$($_.sha256)|$($_.bytes)" })
    $lines += @($Manifest.resources | Where-Object { $_ } | ForEach-Object { "resource|$($_.path)|$($_.sha256)|$($_.bytes)" })
    # Characters that MSBuild or Windows reads in another way, and names outside the two places of this line.
    $own = "^(dll\|[A-Za-z0-9_.+-]+-$($Manifest.abi.line)\.dll|resource\|resources-$($Manifest.abi.line)/[A-Za-z0-9_./ +-]+)\|[0-9a-f]{64}\|[0-9]+$"
    $bad = @($lines | Select-Object -Skip 6 | Where-Object { $_ -cnotmatch $own -or $_.Contains('..') })
    if ($bad) { throw "a file name that the list of the files cannot hold: $($bad[0])" }
    ($lines -join "`n") + "`n"
}

function Read-RuntimeFileList([string]$Text) {
    $list = [ordered]@{ Files = [ordered]@{} }
    foreach ($line in $Text -split "`r?`n") {
        if ($line -match '^(\w+)=(.*)$') { $list[$Matches[1]] = $Matches[2] }
        elseif ($line -match '^(dll|resource)\|([^|]+)\|([0-9a-f]{64})\|(\d+)$') { $list.Files[$Matches[2]] = $Matches[3] }
        elseif ($line -and -not $line.StartsWith('#')) { throw "not a line of a Runtime file list: $line" }
    }
    foreach ($name in 'package', 'version', 'occt', 'line', 'abiKey') { if (-not $list[$name]) { throw "the Runtime file list has no $name" } }
    if ($list.Files.Count -eq 0) { throw 'the Runtime file list has no file' }
    $list
}

# What a Runtime package holds, measured in its bytes and not read from its list: path beside the DLLs -> SHA-256.
function Get-RuntimePackageTable([string]$Package) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $table = @{}
    $zip = [IO.Compression.ZipFile]::OpenRead($Package)
    try {
        foreach ($entry in $zip.Entries | Where-Object { $_.Name -and $_.FullName -match '^(runtimes/win-x64/native|resources)/' }) {
            $stream = $entry.Open()
            try { $table[($entry.FullName -replace '^(runtimes/win-x64/native|resources)/', '')] = Get-Sha256 ((New-Object IO.BinaryReader($stream)).ReadBytes([int]$entry.Length)) } finally { $stream.Dispose() }
        }
    }
    finally { $zip.Dispose() }
    $table
}

# The problems of the CascadeNative files of a folder: missing, another content, or extra, for every DLL with the
# suffix of a line and every file of a resources-<line> folder. -Expected: the table of the package that must be
# there; without it, the record of the folder itself. -Allow: paths of files that belong to somebody else.
function Test-RuntimeFolder([string]$Folder, [hashtable]$Expected, [string[]]$Allow = @()) {
    $records = @(Get-ChildItem -LiteralPath $Folder -Filter 'cascadenative-*.files.txt' -File -ErrorAction SilentlyContinue)
    if (-not $Expected) {
        if ($records.Count -ne 1) { return "$($records.Count) records cascadenative-<line>.files.txt, expected 1" }
        $Expected = @{}
        $list = Read-RuntimeFileList ([IO.File]::ReadAllText($records[0].FullName))
        foreach ($name in $list.Files.Keys) { $Expected[$name] = $list.Files[$name] }
    }
    $root = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\')
    $found = @{}
    foreach ($file in @(Get-ChildItem -LiteralPath $root -File | Where-Object Name -match '-cn\d+[a-z]?\.dll$') + @(Get-ChildItem -LiteralPath $root -Directory | Where-Object Name -match '^resources-cn\d+[a-z]?$' | Get-ChildItem -Recurse -File)) {
        $found[$file.FullName.Substring($root.Length + 1).Replace('\', '/')] = $file.FullName
    }
    foreach ($name in $Expected.Keys | Sort-Object) {
        if (-not $found.ContainsKey($name)) { "missing: $name" } elseif ((Get-FileSha256 $found[$name]) -ne $Expected[$name]) { "another content: $name" }
    }
    foreach ($name in $found.Keys | Sort-Object) { if (-not $Expected.ContainsKey($name) -and $Allow -notcontains $name) { "extra: $name" } }
}

# --- The documents of a package ------------------------------------------------------------------

# The files of a package that its PACKAGE-CONTENTS.md describes: every file entry except that document and
# the files that NuGet and nuget.org add (the nuspec, _rels, package, [Content_Types].xml, .signature.p7s). Path -> SHA-256.
function Get-PackageFileTable($Zip) {
    $table = @{}
    foreach ($entry in $Zip.Entries) {
        $name = $entry.FullName
        if (-not $entry.Name -or $name -eq 'PACKAGE-CONTENTS.md' -or $name -eq '[Content_Types].xml' -or $name -eq '.signature.p7s' -or $name -match '^(_rels|package)/' -or $name -match '^[^/]+\.nuspec$') { continue }
        $stream = $entry.Open()
        try { $table[$name] = Get-Sha256 ((New-Object IO.BinaryReader($stream)).ReadBytes([int]$entry.Length)) } finally { $stream.Dispose() }
    }
    $table
}

# The problems of the documents of a .nupkg: README.md, SUPPORTED-FEATURES.md and PACKAGE-CONTENTS.md must
# be there; no value of a template left; PACKAGE-CONTENTS.md must describe the files that are really in the
# package (their number and the SHA-256 of their table).
function Test-PackageDocuments([string]$Package) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $problems = @()
    $zip = [IO.Compression.ZipFile]::OpenRead($Package)
    try {
        $texts = @{}
        foreach ($name in 'README.md', 'SUPPORTED-FEATURES.md', 'PACKAGE-CONTENTS.md') {
            $entry = $zip.GetEntry($name)
            if (-not $entry) { $problems += "missing: $name"; continue }
            $reader = New-Object IO.StreamReader($entry.Open())
            try { $texts[$name] = $reader.ReadToEnd() } finally { $reader.Dispose() }
            if ($texts[$name] -match '\$[a-zA-Z]+\$') { $problems += "$name has a value of a template left: $($Matches[0])" }
            if (-not ($texts[$name] -replace '\s+', ' ').Contains('not an official product of Open CASCADE')) { $problems += "$name does not say that it is not an official product of Open CASCADE" }
        }
        if ($texts['PACKAGE-CONTENTS.md']) {
            $match = [regex]::Match($texts['PACKAGE-CONTENTS.md'], '(?s)The table of the ([\d,]+) files.*?has the SHA-256 `([0-9a-f]{64})`')
            $table = Get-PackageFileTable $zip
            if (-not $match.Success) { $problems += 'PACKAGE-CONTENTS.md has no check line' }
            elseif ([int]$match.Groups[1].Value.Replace(',', '') -ne $table.Count) { $problems += "PACKAGE-CONTENTS.md describes $($match.Groups[1].Value) files, the package has $($table.Count)" }
            elseif ($match.Groups[2].Value -ne (Get-TableSha256 $table)) { $problems += 'PACKAGE-CONTENTS.md does not describe the files of the package (another SHA-256 of the table)' }
        }
    }
    finally { $zip.Dispose() }
    $problems
}
