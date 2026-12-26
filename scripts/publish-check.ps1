<#
.SYNOPSIS
    The last gate before a publication: says whether a release folder may be published. Publishes nothing.

.DESCRIPTION
    A release folder is made by scripts/validate.ps1, step E8: the packages, the archive of the corresponding source
    code, acceptance.json (what was proved, with which files) and release.json. The check gives every reason to refuse,
    in four groups. No group replaces another one.

    [technical]      a file that is not listed, missing or changed; a package of the tests or without its documents; a
                     check of $RequiredChecks (scripts/common.ps1) that is missing, did not pass, or has no evidence by
                     the names of $RequiredEvidence; a script, a test, a
                     packaging file or a configuration changed, added or deleted since the acceptance; evidence that is
                     missing or changed, or that tested other files; uncommitted changes; a published version of the ABI
                     line that was not tested; a private word of this computer.
    [cross-machine]  no report of tests/cross-machine.ps1 from another computer, for these files.
    [legal]          a point of docs/LEGAL-REVIEW.md without a decision.
    [authorization]  releases/<version>/release.json is not a commit, is not "approved", or approves other files.

    The last three are read from releases/<version>/release.json of the repository, never from the release folder: only
    a person writes there. docs/RELEASING.md describes the whole procedure.

.PARAMETER Evidence
    The evidence of the build. Default: the folder "evidence" beside the release folder.

.EXAMPLE
    .\scripts\publish-check.ps1 -Folder out\occt-8.0.2\b1\release
#>
param(
    [Parameter(Mandatory = $true)][string]$Folder,
    [string]$Evidence,
    [string[]]$PrivateWord = @()
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Folder = (Resolve-Path -LiteralPath $Folder).ProviderPath
if (-not $Evidence) { $Evidence = "$(Split-Path $Folder)\evidence" }
$project = Get-Project
$problems = @()   # technical
$others = @()     # for a person: cross-machine, legal, authorization
$releasePattern = '^\d+\.\d+\.\d+\.\d+(-(preview|rc)\.\d+)?$'

# The packages of a folder, by their file names: <id>.<version>.nupkg.
$files = @(Get-ChildItem -LiteralPath $Folder -File | Where-Object Name -notin 'release.json', 'acceptance.json')
$packages = foreach ($file in $files | Where-Object Extension -eq '.nupkg') {
    $match = [regex]::Match($file.BaseName, '^(?<id>.+?)\.(?<version>\d+\.\d+\.\d+(\.\d+)?(-.+)?)$')
    [pscustomobject]@{ File = $file.Name; Id = $match.Groups['id'].Value; Version = $match.Groups['version'].Value }
}
$known = @($project.packages.runtime, $project.packages.sdk)
foreach ($package in $packages) {
    if ($package.Id -like "$($project.testPackagePrefix).*") { $problems += "a package of the tests: $($package.File)" }
    elseif ($known -notcontains $package.Id) { $problems += "an unknown package ID: $($package.File)" }
    if ($package.Version -notmatch $releasePattern) { $problems += "not a release version: $($package.File)" }
    # Its documents: README.md, SUPPORTED-FEATURES.md, and PACKAGE-CONTENTS.md that describes these files.
    elseif ($known -contains $package.Id) { foreach ($problem in Test-PackageDocuments "$Folder\$($package.File)") { $problems += "$($package.File): $problem" } }
}
$versions = @($packages | ForEach-Object Version | Sort-Object -Unique)
if ($versions.Count -ne 1) { $problems += "$($versions.Count) versions in one release: $($versions -join ', ')" }

# release.json: the list of the files.
$read = { param($path) Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
$recordPath = "$Folder\release.json"; $acceptancePath = "$Folder\acceptance.json"
$record = $null; $acceptance = $null
if (Test-Path -LiteralPath $recordPath) { $record = & $read $recordPath } else { $problems += 'no release.json' }
if ($record) {
    if ($versions.Count -eq 1 -and $record.version -ne $versions[0]) { $problems += "release.json is for $($record.version), the packages are $($versions[0])" }
    foreach ($file in $files) {
        $listed = @($record.files | Where-Object name -eq $file.Name)[0]
        if (-not $listed) { $problems += "not in release.json: $($file.Name)" }
        elseif ($listed.sha256 -ne (Get-FileSha256 $file.FullName)) { $problems += "another SHA-256 than in release.json: $($file.Name)" }
    }
    foreach ($listed in $record.files) { if (-not (Test-Path -LiteralPath "$Folder\$($listed.name)")) { $problems += "missing: $($listed.name)" } }
    foreach ($id in $known) { if (@($packages | Where-Object Id -eq $id).Count -ne 1) { $problems += "not exactly one package $id" } }
    if (-not @($record.files | Where-Object name -like '*-sources.zip')) { $problems += 'no archive of the corresponding source code' }
    elseif (-not @($files | Where-Object Name -like '*-sources.zip')) { $problems += 'no archive of the corresponding source code in the folder' }

    if (-not (Test-Path -LiteralPath $acceptancePath)) { $problems += 'no acceptance.json: nothing says what was tested' }
    elseif ($record.acceptance -ne (Get-FileSha256 $acceptancePath)) { $problems += 'acceptance.json is not the one of release.json' }
    if (Test-Path -LiteralPath $acceptancePath) { $acceptance = & $read $acceptancePath }
}

# acceptance.json: what was proved, and with which project, files and evidence.
if ($acceptance) {
    foreach ($name in 'version', 'config', 'commit', 'abiKey', 'abiLine') { if ("$($acceptance.$name)" -ne "$($record.$name)") { $problems += "acceptance.json and release.json differ: $name" } }
    if ($acceptance.clean -ne $true) { $problems += 'accepted with uncommitted changes: no commit gives these files' }
    if ("$($acceptance.commit)" -notmatch '^[0-9a-f]{40}$') { $problems += 'accepted without a commit' }
    # Every check passed with its evidence, and every step used the same project. "NOT APPLICABLE" only before the first release.
    $published = @(Get-PublishedReleases $record.version)
    $problems += @(Test-AcceptanceChecks $acceptance $published)
    $notApplicable = @($RequiredChecks.Keys | Where-Object { $acceptance.checks.$_.result -ceq 'NOT APPLICABLE' } | ForEach-Object { "$_ ($($acceptance.checks.$_.note))" })
    # The files that were tested are the files of this folder.
    foreach ($file in $files) {
        $tested = @($acceptance.packages | Where-Object name -eq $file.Name)[0]
        if (-not $tested -or $tested.sha256 -ne (Get-FileSha256 $file.FullName)) { $problems += "not the accepted file: $($file.Name)" }
    }
    # The project of now is the project that was accepted: scripts, tests, packaging, configuration, documents.
    $now = Get-InputTable; $then = @{}
    foreach ($property in $acceptance.inputs.files.PSObject.Properties) { $then[$property.Name] = $property.Value }
    foreach ($name in $then.Keys | Sort-Object) {
        if (-not $now.ContainsKey($name)) { $problems += "missing since the acceptance: $name" }
        elseif ($now[$name] -ne $then[$name]) { $problems += "changed since the acceptance: $name" }
    }
    foreach ($name in $now.Keys | Sort-Object) { if (-not $then.ContainsKey($name)) { $problems += "new since the acceptance: $name" } }
    if ($acceptance.inputs.sha256 -ne (Get-TableSha256 $then)) { $problems += 'acceptance.json: the SHA-256 of the inputs is not that of its list' }
    # The evidence is the one that was recorded, and it is about these packages.
    if (-not (Test-Path -LiteralPath $Evidence)) { $problems += 'the evidence folder does not exist' }
    else {
        foreach ($property in $acceptance.evidence.PSObject.Properties) {
            $path = "$Evidence\$($property.Name)"
            if (-not (Test-Path -LiteralPath $path)) { $problems += "evidence missing: $($property.Name)" }
            elseif ((Get-FileSha256 $path) -ne $property.Value) { $problems += "evidence with another SHA-256 than in acceptance.json: $($property.Name)" }
        }
        $runtime = @($packages | Where-Object Id -eq $project.packages.runtime)[0]
        $migration = if (Test-Path -LiteralPath "$Evidence\E7-migration.json") { & $read "$Evidence\E7-migration.json" }
        if ($migration -and $runtime) {
            $tested = @($migration.packages | Where-Object version -eq $record.version)[0]
            if (-not $migration.real -or $migration.failed -ne 0 -or $migration.checks -eq 0 -or -not $tested -or $tested.sha256 -ne (Get-FileSha256 "$Folder\$($runtime.File)")) { $problems += 'E7-migration.json tested another package, or did not pass' }
        }
        # Each published version of the line was a start of the migration and a reference of the ABI check.
        foreach ($earlier in $published | Where-Object abiLine -eq $record.abiLine) {
            $file = @($earlier.files | Where-Object name -like "$($project.packages.runtime).*")[0]
            if (-not $migration -or -not @($migration.packages | Where-Object { $_.version -eq $earlier.version -and $_.sha256 -eq $file.sha256 })) { $problems += "no version change was tested from the published $($earlier.version)" }
            if ("$($acceptance.checks.'E6.abi-line'.note)" -notmatch "compared with:.*(?<![\w.-])$([regex]::Escape($earlier.version))(?![\w.-])") { $problems += "the ABI was not compared with the published $($earlier.version)" }
        }
    }
}

# What only a person can add: a file of the repository, in a commit.
if ($record) {
    $relative = "releases/$($record.version)/release.json"
    $approvalPath = "$ProjectRoot\releases\$($record.version)\release.json"
    $approval = if (Test-Path -LiteralPath $approvalPath) { & $read $approvalPath }
    if (-not $approval) { $others += "[authorization] not approved: $relative does not exist" }
    else {
        if ($approval.status -cne 'approved') { $others += "[authorization] not approved: the status in $relative is '$($approval.status)'" }
        foreach ($listed in $record.files) {
            $approved = @($approval.files | Where-Object name -eq $listed.name)[0]
            if (-not $approved -or $approved.sha256 -ne $listed.sha256) { $others += "[authorization] not the approved file: $($listed.name)" }
        }
        if ($approval.acceptance -ne $record.acceptance) { $others += '[authorization] approved with another acceptance.json' }
        $tracked = Get-GitText 'ls-files', '--', $relative; $changed = Get-GitText 'status', '--porcelain', '--', $relative
        if (-not $tracked -or $changed) { $others += "[authorization] $relative is not a commit" }
    }

    # Another computer: reports of tests/cross-machine.ps1 beside release.json, for these files.
    $reports = @($approval.crossMachine.reports | Where-Object { $_ })
    if (-not $reports) { $others += '[cross-machine] no report of another computer' }
    foreach ($report in $reports) {
        $path = "$ProjectRoot\releases\$($record.version)\$($report.name)"
        if ("$($report.name)" -notmatch '^[\w.-]+\.json$' -or -not (Test-Path -LiteralPath $path) -or (Get-FileSha256 $path) -ne $report.sha256) { $others += "[cross-machine] missing or changed: $($report.name)"; continue }
        $content = & $read $path
        if ($content.result -cne 'PASSED') { $others += "[cross-machine] $($report.name) is '$($content.result)'" }
        if ($content.otherComputer -ne $true) { $others += "[cross-machine] $($report.name) comes from the computer that built the release" }
        foreach ($package in $packages) { if (-not @($content.packages | Where-Object { $_.name -eq $package.File -and $_.sha256 -eq (Get-FileSha256 "$Folder\$($package.File)") })) { $others += "[cross-machine] $($report.name) did not test $($package.File)" } }
    }

    # A computer without the .NET SDK is a good test too, but each test needs one computer that ran it.
    $ran = @($reports | ForEach-Object { $path = "$ProjectRoot\releases\$($record.version)\$($_.name)"; if (Test-Path -LiteralPath $path) { (& $read $path).tests.PSObject.Properties.Name } })
    if ($reports) { foreach ($name in 'functions', 'graphics', 'runtime', 'migration') { if ($ran -notcontains $name) { $others += "[cross-machine] no other computer ran: $name" } } }

    # Every numbered point of docs/LEGAL-REVIEW.md has a decision of a person.
    $points = @([regex]::Matches([IO.File]::ReadAllText("$ProjectRoot\docs\LEGAL-REVIEW.md"), '(?m)^\| (\d+) \|') | ForEach-Object { $_.Groups[1].Value })
    $open = @($points | Where-Object { -not "$($approval.legalReview.points.$_)".Trim() })
    if (-not $points -or $open -or $approval.legalReview.status -cne 'done') { $others += "[legal] the review is '$(if ($approval.legalReview.status) { $approval.legalReview.status } else { 'pending' })'; points of docs/LEGAL-REVIEW.md without a decision: $($open -join ', ')" }
}

# Privacy: the words are found on this computer, never written down.
$words = Get-PrivateWords $PrivateWord
foreach ($name in @(Test-Privacy $Folder $words)) { $problems += "a private word of this computer in: $name" }

"$($files.Count) files, $(@($packages).Count) packages, version $($versions -join ', '); $($words.Count) private words searched"
if (-not $problems) { "technical: accepted. Not proved by it: $(@($acceptance.notProved) -join '; ')" }
if ($notApplicable) { "not applicable, because no version was published before: $($notApplicable -join '; ')" }
$reasons = @($problems | ForEach-Object { "[technical] $_" }) + $others
if ($reasons) {
    "PUBLISH CHECK REFUSED: $($reasons.Count) reasons"
    $reasons | ForEach-Object { "    $_" }
    exit 1
}
'PUBLISH CHECK PASSED: this folder may be published, by docs/RELEASING.md'
exit 0
