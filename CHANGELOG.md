# Changelog

CascadeNative is an independent software project maintained by HorsTheCode. Versions:
[docs/VERSIONING.md](docs/VERSIONING.md).

## 8.0.2.1-preview.6 (2027-01-01)

The same 53 DLLs and the same resources as `8.0.2.1-preview.5`; no OCCT was compiled for it. The build targets of the Runtime
package, their tests and the documents change. A kit that was built with the SDK of `preview.5` needs no new build.

- **Fixed: a parallel build of a solution could fail with `CN0007`, or give the warning `CN0006`.** When two projects asked for
  the same program at the same time, the second request could pass the step of the package while it was still working, and
  MSBuild deleted the resources as old files. Every request now waits for the step. The same order is corrected for
  `publish`, where resources could be missing from the publish folder without an error, and for `clean`, which could leave them.
- `tests/migration.ps1` has the case `requests`, which makes this order happen every time. The workflow `check` runs it on every
  change, and the self-test refuses a workflow that leaves out a case.
- The documents say on which computers the DLLs were tested, that a release candidate is not a required step, and what is known
  about the hash functions of OCCT ([docs/LEGAL-REVIEW.md](docs/LEGAL-REVIEW.md), point 4).

## 8.0.2.1-preview.5 (2026-12-26, first public version)

On nuget.org and as a [GitHub release](https://github.com/CascadeNative/CascadeNative/releases/tag/v8.0.2.1-preview.5).

The same 53 DLLs as `8.0.2.1-preview.4`; no OCCT was compiled for it. The targets of the Runtime package do not change.

- [docs/LEGAL-REVIEW.md](docs/LEGAL-REVIEW.md) says for each of the 13 points what is known, what a person must confirm and a
  proposal. Point 2 has more files of OCCT than before; point 4 has a random number generator too.
- The workflow `rebuild` makes the packages of a recorded candidate again from the source code and tests exactly those bytes;
  the compiled OCCT is kept, so that a later failure needs no second compilation.
- The six CMake files of the targets of OCCT no longer depend on the version of CMake at the build.
- The report of the tests on another computer names the vendor of OpenGL; a software renderer does not count as a test of the graphics.
- The documents name the one line of the SDK that depends on the day of the compilation, and the manual upload to nuget.org.

## 8.0.2.1-preview.4 (candidate, superseded by preview.5, not published)

The same 53 DLLs as `8.0.2.1-preview.3`; no OCCT was compiled for it. The build targets, the documents and the tests change.

- New warnings and errors of the Runtime package, so that a wrong mixture of files is not silent: `CN0004` (two versions in
  one output or publish folder), `CN0005` (another package with a DLL of the same name), `CN0006` (changed or deleted files
  were put back), `CN0007` (error: a file is in use, or two processes build into one folder). A change of the version says in
  a message how many files it corrected.
- The limits are written down: several processes that build into one folder at the same time, and two versions in one
  folder, are not supported; files that are not in the record stay; going back to `preview.2` or earlier needs empty output
  **and publish** folders.
- [docs/REPLACING-A-LIBRARY.md](docs/REPLACING-A-LIBRARY.md): your own build of an OCCT library, tried from the sources file
  alone, and how to keep it in a .NET project.
- Several OCCT versions: `scripts/new-config.ps1` makes a configuration; the toolset, source archives, notices and test
  files are chosen by configuration; `tests/new-version.ps1` proves that a new one changes nothing for the others.
- The gate asks for the evidence of every check by its name. A comparison that did not run is `NOT APPLICABLE`, allowed only
  while nothing is published, and never `PASSED`.
- The packages name the public project, <https://github.com/CascadeNative/CascadeNative>. Workflows for checks, a rebuild on another computer
  and the trusted publishing; `scripts/update-public.ps1` for the public repository.

## 8.0.2.1-preview.3 (candidate, superseded by preview.4, not published)

The same 53 DLLs as `8.0.2.1-preview.2`, byte for byte; no OCCT was compiled. The packages change.

- **Fixed: old DLLs stayed in the output after a change of the version.** .NET copies a file only when its size or time
  differs, and all packages had one time stamp: a change from an earlier package could keep most of the old DLLs. The
  Runtime package now has a list of its files with SHA-256; its build targets correct each output by content, remove the
  files of the version before and never touch another file. Warning `CN0002`, error `CN0003`. A package from before
  this version has no such list: when going back to one, delete `bin`, `obj` and your own publish folders once.
- **Fixed: the SDK was not complete.** It has the headers of RapidJSON with their license, and
  `GeomBndLib_InfiniteHelpers.pxx`, which public headers of OCCT include and OCCT does not install.
  `/MDd`, `/MT` and another iterator level are refused when compiling. The abiKey changed because of the new headers.
- New: `cascadenative/runtime_check.h`, a check of the OCCT that a process really loaded
  ([docs/RUNTIME-DIAGNOSTICS.md](docs/RUNTIME-DIAGNOSTICS.md)).
- **Fixed: missing notices.** The licenses of code inside OCCT and FreeType are listed and in the packages; open points
  are in [docs/LEGAL-REVIEW.md](docs/LEGAL-REVIEW.md).
- The sources archive is complete: it passes E0 alone and gives the same packages.
- The validation tests the candidate files themselves, and the gate refuses a changed script, test, package or
  evidence, and a release without another computer, a legal review or an approval.
- The definitions of build fingerprint, `abiKey` and ABI line ([docs/COMPATIBILITY.md](docs/COMPATIBILITY.md)); a new
  version is compared with the versions before it, never with itself.

## 8.0.2.1-preview.2 (candidate, superseded by preview.3, not published)

The same build as `8.0.2.1-preview.1` (the same 53 DLLs and 95 resource files, byte for byte); only the
documents of the packages change.

- Each package has a `README.md` for developers outside the project: role, versions, requirements, use,
  modules, dependencies, resources and how OCCT finds them, ABI, limitations, licenses, maintainer.
- `SUPPORTED-FEATURES.md` in each package: every feature as tested, tested for writing only, available but
  not verified, partial, not included or not supported.
- `PACKAGE-CONTENTS.md` in each package, generated from the build: every DLL with its module, size, exports
  and SHA-256; the measured imports; the import libraries, headers and CMake files of the SDK; the resources,
  with those also compiled into the DLLs; what is excluded. Its check line is verified against the `.nupkg`
  by the packaging script and the publication gate.

## 8.0.2.1-preview.1 (candidate, superseded by preview.2, not published)

First candidate of the ABI line `cn802`. Built and validated locally (steps E0 to E8); not on nuget.org.

- OCCT 8.0.2, unchanged, 52 toolkits: every toolkit of the foundation, modelling, data exchange,
  application framework and visualization modules, including `TKOpenGl`, `TKMeshVS` and `TKD3DHost`.
  Excluded: `TKOpenGles`, `TKIVtk` and the Draw test harness ([packaging/features/occt-8.0.2.md](packaging/features/occt-8.0.2.md)).
- FreeType 2.15.0 (DLL), Draco 1.5.9 (static, glTF mesh compression), RapidJSON.
- Every DLL renamed with the suffix `-cn802`.
- The redistributable OCCT resources in `resources-cn802`, in both packages, beside the DLLs.
  `StdResource/Plugin` names the suffixed libraries.
- Binaries without path or time stamp of the build machine (`/d1trimfile`, `/PDBALTPATH`, `/Brepro`).
- Reproducible packages: the same build gives byte-identical `.nupkg` files.
- Warning `CN0001` when a .NET project that uses the Runtime does not build for win-x64.
- The archive of the corresponding source code beside the packages.
