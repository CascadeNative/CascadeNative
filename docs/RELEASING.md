# Releasing

CascadeNative is an independent software project maintained by HorsTheCode. This document is the whole
procedure from a recipe to a published version. Nothing here is automatic past the gate: a person decides.

## Commands

All scripts are PowerShell 5.1, run from the repository root with
`powershell -NoProfile -ExecutionPolicy Bypass -File <script> ...`. None installs a tool or changes a setting
of the user or the computer.

| Command | What it does |
|---|---|
| `scripts\list.ps1 [-Config <name>]` | the configurations of `configs/`, or the details of one |
| `scripts\validate.ps1 -Config <name> -Build <b1> -Step <E0..E8 or All> -Vcpkg <vcpkg> -Release <version> -Previous <packages>` | validates, step by step; the evidence goes to `out\<config>\<build>\evidence`. Compiles OCCT only with `-Rebuild` |
| `scripts\pack.ps1 -Stage ... -Installed ... -Version ... -Out ... -Work ... [-Sources <vcpkg>]` | packs a stage; `validate.ps1` calls it, it is rarely needed alone |
| `scripts\compare.ps1 -A <out folder> -B <out folder> [-Exact]` | compares two builds: configuration, ABI, functions, bytes |
| `scripts\publish-check.ps1 -Folder <release folder>` | the publication gate |
| `scripts\export-public.ps1 -To <new folder>` or `-Check` | the public files of the project ([public-files.txt](../public-files.txt)), and what must not be in them |
| `tests\migration.ps1`, `sdk-check.ps1`, `origin-check.ps1`, `cross-machine.ps1` | the permanent tests that the steps run; each explains itself in its first lines |
| `scripts\update-public.ps1 -Repository <clone> -Message <text>` | the public repository, as one local commit; never pushes (below) |
| `scripts\new-config.ps1 -Occt <version> -Sha512 <hash>` | a configuration for another OCCT version ([ADDING-OCCT-VERSION.md](ADDING-OCCT-VERSION.md)) |
| `scripts\make-kit.ps1` | for the workflow `rebuild`: the packages and the folder for another computer from a build made there |
| `tests\new-version.ps1 -Work <new folder>` | several OCCT versions side by side, simulated |
| `tests\self-test.ps1 [-Config <name>]` | the tests of the scripts themselves, without an OCCT build |

`-Vcpkg` is a vcpkg clone used only by CascadeNative, at the commit of the configuration
(`configs/<name>/vcpkg-configuration.json` and `config.json`). The scripts clear `CMAKE_PREFIX_PATH`,
`VCPKG_ROOT` and the binary cache variables for their own process only, so the user's own vcpkg and CMake
settings play no role.

## The steps

| Step | Proves |
|---|---|
| E0 | the pinned tools; the files; the self-tests; every change of the version with fake packages of the worst case; a second OCCT version, simulated; no unknown notice of others; the vcpkg plan |
| E1 | FreeType alone, and its new name inside the DLL |
| E2 | OCCT: names inside every DLL and import table; the ABI proofs against a reference build; no path of the build machine in a binary; the SDK and the Runtime; the `abiKey` |
| E3 | the SDK in another folder: every header compiled alone, every configuration, an independent program |
| E4 | another OCCT (8.0.1, original names) in the same process changes nothing |
| E5 | the candidate is packed, once; two kits, .NET 8 and .NET 10, build and publish |
| E6 | the wrong combinations are refused with a clear message; the ABI of the line against the earlier versions |
| E7 | the functions of OCCT with the candidate; every upgrade, downgrade, change and removal from every earlier version; programs built with an older SDK; the runtime check with faults; the folder for another computer |
| E8 | the sources archive alone passes E0 and gives the same packages again, byte for byte; `acceptance.json`; the gate, with forged and incomplete releases |

E5 to E8 test the files that will be published, not a copy with another version. `scripts/common.ps1` lists each proof
that a release needs (`$RequiredChecks`) and the evidence files of each proof by name (`$RequiredEvidence`).

| Result of a check | Meaning |
|---|---|
| `PASSED` | it ran and its evidence exists |
| `NOT APPLICABLE` | there was nothing to compare with. Allowed only for `E6.abi-line` and `E7.old-consumers` while no version of the line is published, and for `E7.migration` while no version at all is published |
| missing | it did not run, or failed: no release |

The rule of the **first release**: earlier candidates are given with `-Previous` when they exist, and then the checks run and
say with which versions. **Every later release** must be compared with every published version of its line (`published` or
`deprecated` in `releases/<version>/release.json`); the validation does not start and the gate refuses without them.

A step starts only if the step before passed with the same build files, and E8 only if no public file of the project
changed since E0. A failure stops the run; its evidence is kept, and a new try moves the old evidence to
`before-<time>`. Never work around a failure: correct its cause.

`E2-origin.txt` says whether OCCT was compiled in this run or restored from the cache of an earlier one; the record of
the release repeats it. A release may use restored binaries, but it never calls them compiled.

## Releasing a version

1. **Choose the version** by [VERSIONING.md](VERSIONING.md), for example `8.0.2.1-preview.5`.
2. **Prepare every file first**: the version in `vcpkg.json`, the changelog, the documents, and for a changed `abiKey` the
   check of the line and the new key in `config.json`. Write `MANIFEST.sha256` and commit. Any change after this
   point, a document included, needs all steps again: the acceptance is for one commit.
3. **Validate**:
   `scripts\validate.ps1 -Config occt-8.0.2 -Build b1 -Step All -Vcpkg <vcpkg> -Release <version> -Previous <packages>`.
   `-Previous` names the packages of every published version of the line, and the last ones of the line before.
   For the first release of a line, compile twice (`-Rebuild`, `-Build b2 -BuildTrees <other folder> -Step E0,E1,E2`) and
   run `scripts\compare.ps1 -A ...\b1 -B ...\b2`: the configuration, the ABI and the functions must be the same.
4. **Review** `out\<config>\<build>\release`: `acceptance.json`, `release.json`, the two `.nupkg` files and
   `cascadenative-<version>-sources.zip`. Read inside each package `README.md`, `SUPPORTED-FEATURES.md`,
   `PACKAGE-CONTENTS.md`, `THIRD-PARTY-NOTICES.md` and `licenses`. Check by hand what no script can: the
   statuses of `SUPPORTED-FEATURES.md` match the evidence of E7; the limitations are still true.
5. **Another computer**: copy `out\<config>\<build>\cross-machine` to a computer without the tools of the build, and run
   `powershell -NoProfile -ExecutionPolicy Bypass -File cross-machine.ps1 -Report <name>.json`. One computer needs the .NET 10
   SDK for the migration test; another one should have no developer tool at all. A computer without a suitable graphics
   driver gets `-NoGraphics`: the three drawing tests are then "not run", and one other computer must pass them.
   The workflow `rebuild` (started by hand) compiles everything on a computer of GitHub and runs these tests on two others;
   with the manifest of the candidate in `releases/<version>/` it tests the bytes of the candidate itself. Its computers are
   servers of a data center without a graphics card: what a software renderer draws there is "not run" in the report, and
   they do not replace a test on the Windows of a user.
6. **Approve**: copy `release.json` and the reports to `releases/<version>/`. In `release.json`:
   `crossMachine.reports` lists each report (`name`, `sha256`); `legalReview.status` is `done` and `legalReview.points`
   has a decision for each number of [LEGAL-REVIEW.md](LEGAL-REVIEW.md); `status` is `approved`. Commit it. This commit
   is the approval; only the maintainer makes it. Then
   `scripts\publish-check.ps1 -Folder out\<config>\<build>\release` must say `PUBLISH CHECK PASSED`.
7. **Publish**, each step by the maintainer: the public repository (below) with the tag; a GitHub release `v<version>` of
   <https://github.com/CascadeNative/CascadeNative> with every file of the release folder; when its sources archive can be
   downloaded, the workflow `publish to nuget.org` with the version and the SHA-256 of `release.json`. The source code is
   public before the packages, never after them. The workflow uses the trusted publishing of nuget.org (a short-lived key
   by OpenID Connect) and waits for an approval in the environment `nuget`. Never a key in a file, a script or a log.
8. **Tag** the commit `v<version>`, and set `status` to `published` in `releases/<version>/release.json`: from then on, the
   gate asks for a migration test and an ABI check from this version. Keep its packages: nuget.org adds a signature
   (`.signature.p7s`) to a package, so a downloaded file has another SHA-256 than the approved one.

The packages carry the project and repository URL of `project.json`. They name no commit: the public commit exists only
after the validation, and `update-public.ps1` writes into it which files and which internal commit it comes from.

## The public repository

<https://github.com/CascadeNative/CascadeNative> has its own history and only the files of [public-files.txt](../public-files.txt). Its
content is made, never edited by hand:

```powershell
git clone https://github.com/CascadeNative/CascadeNative.git <a folder outside the project>
.\scripts\export-public.ps1 -Check
.\scripts\update-public.ps1 -Repository <that folder> -Message "CascadeNative <version>" -Version <version> -Release out\<config>\<build>\release
```

The script makes one local commit (and the tag) and stops. It refuses uncommitted changes, internal or private words, a clone
of another repository, and files that are not the validated ones. The last lines of the commit name the commit that it
comes from and the SHA-256 of `MANIFEST.sha256`, so each public version can be traced to its validation: `acceptance.json`
lists the same files. Look at `git show --stat`, then push the branch and the one tag by name; never `--all`, `--mirror` or
`--force`. A correction from outside is applied in the project first and comes back with the next update.

Settings that a person makes once: branch protection for `main`; the environment `nuget` with a required reviewer; the
variable `NUGET_USER` (the user name on nuget.org, not an e-mail address); on nuget.org, the trusted publisher with this
repository, the workflow file `publish-nuget.yml` (only the name) and the environment `nuget`; private vulnerability reporting.

The other way for a first version, without any key: sign in to nuget.org, **Upload**, first the Runtime package, then the SDK
package, each from the release folder that `publish-check.ps1` accepted. Compare the SHA-256 with `release.json` before.

| Workflow | Starts | Does |
|---|---|---|
| `check` | each push and pull request | public files, self-test, version changes with fake packages, several OCCT versions. No OCCT |
| `rebuild` | by hand | OCCT from source with the pinned tools, E0 to E3, the packages, then their tests on two other computers |
| `publish to nuget.org` | by hand, public repository only, with an approval | checks the SHA-256 of the files of a GitHub release and pushes them |

## Package IDs on nuget.org

Checked read-only on 2026-12-25, twice: `CascadeNative.Runtime.win-x64` and `CascadeNative.SDK.win-x64` did not
exist (the flat container answered 404), and no package ID starts with `CascadeNative`. Nothing was reserved.

ID prefix reservation (from the nuget.org documentation, not verified again here): the owner of a nuget.org
account asks nuget.org to reserve a prefix such as `CascadeNative.`; when granted, only that owner can push
new IDs with the prefix, and the packages show a "verified" mark. It needs an existing account, and nuget.org
decides on criteria such as a prefix that clearly names the owner and is not too generic. It is a separate
decision of the maintainer, after the account exists; until then anyone could take the IDs.

## The documents of a package

Each package contains, beside the binaries:

| File | Made from | Checked by |
|---|---|---|
| `README.md` | `packaging/README.md`, a template filled from the manifest and `config.json` (versions, modules, dependencies, resources, exclusions) | `pack.ps1`: no value left; the statement on Open CASCADE |
| `SUPPORTED-FEATURES.md` | `packaging/features/<config>.md`, written by hand for each configuration: what was tested | `pack.ps1`: it names every toolkit, dependency, shipped and excluded resource folder and excluded module of the build |
| `PACKAGE-CONTENTS.md` | generated by `pack.ps1` from the manifest, `config.json`, the OCCT CMake files, `dumpbin` (imports, import libraries) and the files of the package | its last line gives the SHA-256 of the table of the files of the package; `pack.ps1`, step E8 and `publish-check.ps1` compute it again from the `.nupkg` |
| `THIRD-PARTY-NOTICES.md`, `LICENSE.txt`, `licenses/*` | `packaging/` and the copyright files of vcpkg | `pack.ps1` (each license text), step E8 |
| `cascadenative.manifest.json`, `sbom.cdx.json` | the build | `pack.ps1` (every DLL and resource against the manifest) |

A new OCCT version needs its own `packaging/features/<config>.md`; `pack.ps1` refuses to pack without it.

## The publication gate

`scripts\publish-check.ps1` refuses, and gives every reason:

- a file of the folder that `release.json` does not list, or a listed file that is missing or changed;
- a test package (`CnTest.*`), an unknown ID, a test or internal label (`-test`, `-m1`, anything but
  `-preview.N` and `-rc.N`), two versions in one folder;
- a proof of `$RequiredChecks` that is missing or did not pass, a missing evidence file of `$RequiredEvidence`, or
  `NOT APPLICABLE` outside the rule of the first release;
- a script, a test, a configuration, a packaging file or a document that changed since the acceptance, or evidence that
  is missing, changed or about other packages;
- uncommitted changes at the time of the validation;
- a published version of the line without a migration test or an ABI check;
- no sources archive;
- a package without `README.md` or `SUPPORTED-FEATURES.md`, with a value of a template left, or whose
  `PACKAGE-CONTENTS.md` does not describe its files;
- a private word of the build computer in any file or package entry (below);
- no report of another computer, a point of the legal review without a decision, no approval in
  `releases/<version>/release.json`, an approval that is not a commit, or an approval of other files.

Every reason starts with its group: `[technical]`, `[cross-machine]`, `[legal]` or `[authorization]`. A technical success
never stands for one of the others. The gate protects against mistakes and forgotten steps; it cannot stop a person
who can write to the repository and changes everything consistently.

Step E8 runs the gate on the candidate, which must have no technical reason, and on forged or incomplete copies of it,
which must each be refused for their own reason (`E8-gate.txt`).

## Privacy

Before a publication, every file and every entry of every package and archive is searched for the words of
this computer that must never be published: the user account name, the user folder, the computer and domain
names, and the name and e-mail address of the global Git identity. The words are read on the computer at
the time of the check and are never written in a file or a log; the result gives only the file names. The
unchanged third-party source archives (`.tar.gz`, checked by their upstream SHA-512) are not searched.
Step E2 also searches every DLL and import library for the paths of the build. More words can be given with
`-PrivateWord`.

## Rebuilding a version

From the repository at the tag of the version, or from the folder `cascadenative` of its sources archive (without git):

```powershell
git checkout v<version>
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\validate.ps1 -Config occt-8.0.2 -Build rebuild -Rebuild -Step E0,E1,E2 -Vcpkg <vcpkg at the commit of config.json>
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\compare.ps1 -A <out of the release build> -B out\occt-8.0.2\rebuild
```

The sources archive holds the source archives that vcpkg needs; copy them into `<vcpkg>\downloads` first to
build without a network. The tools must be the pinned ones (MSVC toolset, Windows SDK, vcpkg commit); E0
refuses others.

What is the same: every DLL and resource, byte for byte (tried on the computer of the build in another folder and, with
the workflow `rebuild`, on a computer of GitHub). What is different: `cascadenative.manifest.json` names the build and the
fingerprint of vcpkg, `PACKAGE-CONTENTS.md` repeats them, and the first line of the header `Standard_Version.hxx`, a comment
that OCCT writes, has the day of the compilation. `scripts\make-kit.ps1 -Candidate <folder>`, with the `release.json` and the
`cascadenative.manifest.json` of a version, makes its packages again; `candidate.txt` says whether they are the same bytes.

To **replace one OCCT library** (LGPL-2.1 section 6): [REPLACING-A-LIBRARY.md](REPLACING-A-LIBRARY.md).

## Rollback

A published version is never deleted or replaced. If it is bad: unlist and deprecate it on nuget.org with a
message that names the version to use, publish a fixed revision, and record it in the changelog. An
application can pin an earlier revision of the same line with a direct `PackageReference`.
