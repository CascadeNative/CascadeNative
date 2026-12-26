# Maintenance rules

CascadeNative is an independent software project maintained by HorsTheCode. These rules are for every release and every
OCCT version, not for 8.0.2 only. Each has a test and a line in `$RequiredChecks` (`scripts/common.ps1`); the
publication gate refuses a release without it.

## No mixed files

In `8.0.2.1-preview.2`, a program that changed the version of the package could keep 40 of 53 old DLLs. It compiled, it
ran, and nothing said so. So:

| # | Rule | Protected by |
|---|---|---|
| 1 | Every Runtime has a list of its files: path, SHA-256, size, version, ABI line. It is made from the manifest, never by hand | `pack.ps1`, `self-test.ps1` |
| 2 | Content decides. Size and time never prove that a file is the right one | `packaging/buildTransitive`, `migration.ps1` |
| 3 | Each file has one owner. The targets change and delete only files of their own record; the files of other packages, of the application and of the user stay | `migration.ps1` puts such files into every output |
| 4 | Install, build again, upgrade, downgrade, change of the line, removal, several projects, parallel builds, clean, publish: permanent tests | `migration.ps1`, E0 with the worst case, E7 with the candidate |
| 5 | A test accepts an output by its list of files and their SHA-256, never because the build succeeds or the program runs | `Test-RuntimeFolder` |
| 6 | Every release is tested from every published version of its line, with the files that will be published | E7, `publish-check.ps1` |
| 7 | A process can say which OCCT it loaded; once for each process, and the full check only on demand | `runtime_check.h`, [RUNTIME-DIAGNOSTICS.md](RUNTIME-DIAGNOSTICS.md) |
| 8 | The checks themselves are tested with faults: an old DLL, a missing DLL, a changed resource, a stale DLL, two folders | E7, `self-test.ps1` |
| 9 | What cannot be protected is refused, named by a warning or documented: `CN0004` to `CN0007`, and "Not supported" in the README of the package. No lock and no task DLL: they could not cover the copy that .NET itself makes | `migration.ps1`, cases `shared` and `faults` |

A change of the build targets starts with a scenario in `migration.ps1` that fails. `-Targets` runs the test with other
targets, to see it fail.

## Several OCCT versions

| What | Where, for each version |
|---|---|
| recipe, options, exceptions, abiKey | `configs/occt-<version>`; never changed for another version |
| feature statuses | `packaging/features/occt-<version>.md` |
| vcpkg build trees and packages | `<vcpkg>\cn\<configuration>-<build>`, `...-packages` |
| cache, evidence, candidates | `out\<configuration>\<build>` |
| facts of a compilation (compiler, command lines) | `out\<configuration>\<build>\facts\<fingerprint of the package>`: a restored package never gets the facts of another one |
| DLL names, resources, file list | the suffix and name of the line |

Scripts, tests and the build targets are common, and take the toolset, the source archives, the names and the notices
from the configuration that they are asked for. `tests/new-version.ps1` (step E0) makes two configurations of versions
that do not exist in a copy of the project, and shows that nothing of the existing one changes. A change of them for one version runs the self-test for every
configuration, and the next release of each line validates it with its own binaries. A maintained version is released
from its own configuration at the present state of the scripts; an old tag stays able to rebuild its own release.

## The life of a revision

1. A new upstream release, a security fix or a defect of the packages gives a reason.
2. New OCCT version: [ADDING-OCCT-VERSION.md](ADDING-OCCT-VERSION.md). Same OCCT version: the next revision
   ([VERSIONING.md](VERSIONING.md)).
3. The ABI is compared with the published versions of the line, never with the build itself
   ([COMPATIBILITY.md](COMPATIBILITY.md)).
4. [RELEASING.md](RELEASING.md), all steps.
5. A line that ends is announced one release before ([SUPPORTED-VERSIONS.md](SUPPORTED-VERSIONS.md)).

A defect of OCCT itself is not corrected here. It gets an entry in the exceptions or the feature list of its
configuration and, when possible, a report upstream.
