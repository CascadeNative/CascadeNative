# Compatibility

CascadeNative is an independent project. It is not an official product of Open CASCADE and does not imply
affiliation with or endorsement by Open CASCADE.

## Four different things

| Term | Example | It is | It is not |
|---|---|---|---|
| build fingerprint | the manifest: the SHA-256 of every file, the toolchain, `recipeSha256` | the identity of one build | a statement on compatibility |
| `abiKey` | a SHA-256 | a fingerprint of the ABI inputs: a change means "must be checked" | a proof: another key is not by itself an incompatibility (a new header changes it and breaks nothing), and the same key is not by itself compatibility (it does not see a change of behaviour, the exact compiler or the dependencies) |
| ABI line | `cn802` | a promise: revisions that can replace each other. One line for each OCCT version | a measurement |
| DLL suffix | `-cn802` | the name of the line in every file name, internal name and import table | |

The `abiKey` (in `cascadenative.manifest.json`, field `abi.key`) is computed by `scripts/build.ps1` from:

- the OCCT version and the SHA-512 of its source;
- the SHA-256 of every public header (without the build date line of `Standard_Version.hxx`);
- x64, the MSVC v14x compiler family, `/MD` with `_ITERATOR_DEBUG_LEVEL=0`, C++20;
- the macros that public headers read (`No_Exception`, `OCCT_DEBUG`, `HAVE_RAPIDJSON`, `HAVE_GLES2`,
  `HAVE_FREEIMAGE`, `HAVE_XLIB`) and the `NATIVE` memory allocator.

`config.json` records the key of the line, so step E2 stops when the inputs change without notice. A person then
runs the check of the line below and writes the new key, before the validation of the release. A key is never copied
to make two builds look the same.

## When a new revision keeps its line

Every point is needed. The first published version of a line has no predecessor; it is compared with the builds
before it. When there is nothing at all to compare with, the check says `NOT APPLICABLE`, never `PASSED`: only a first
release may have that ([RELEASING.md](RELEASING.md)).

| Point | Measured by |
|---|---|
| every exported symbol, DLL and import library of the earlier version is still there | `verify.ps1 -Check Abi`, step E6 |
| every earlier public header is unchanged; new headers are allowed | the same |
| the same compiler family, CRT, iterator level, C++ standard, allocator, macros and versions of the dependencies | the same |
| the same size, members and vtables of the public classes | follows from equal headers and options; for a changed header a person compares the layouts (`cl /d1reportAllClassLayout`) and lists it with the reason in `configs/<name>/abi-exceptions.txt` |
| programs built with an earlier SDK run with the new Runtime, not built again | step E7 |

Every published version of the line must take part: `publish-check.ps1` refuses a release that was not compared with
one of them. If a point fails, the revision needs a new line and suffix ([VERSIONING.md](VERSIONING.md)).

## The five ABI proofs

Step E2 compares a build with a reference build when it gets one (`-Reference`), for example the previous build:

| Proof | Checks |
|---|---|
| A1 headers | every header of the reference has the same content; new headers only by plan |
| A2 compiler and linker | the same compiler fingerprint and linker version |
| A3 definitions and command lines | the same compile definitions and the same real command lines (from `build.ninja`) |
| A4 versions and imports | the same dependency versions; the same imports in every DLL, new imports only by plan |
| A5 exports | every exported symbol of every DLL of the reference, unchanged |

The planned differences are written in `config.json` (`baselines`). For `8.0.2.1-preview.1` against the
first build of the project (never published, `m1` in that file), measured: 7,259 headers identical, 36 new (`MeshVS_*`, `D3DHost_*`); the same 49,997
exported symbols in the 51 common DLLs; one new import, `api-ms-win-crt-convert-l1-1-0.dll` of the Windows
Universal CRT in `TKDEGLTF`, used by Draco. A program compiled with the SDK of that first build runs unchanged with the new
Runtime (step E7).

## Several OCCT in one process

Tested in step E4: OCCT 8.0.1 with the original names (`TKernel.dll`) loaded before, after and between the
CascadeNative libraries. Each library always resolves its imports within its own line; the results are the
same. An empty `TKernel.dll` placed first changes nothing either.

What is **shared** by all OCCT in a process: the environment variables. OCCT reads the location of its
resources (`CSF_*`, `CASROOT`) from the process environment, so two OCCT distributions in one process see the
same variables. [packaging/features/occt-8.0.2.md](../packaging/features/occt-8.0.2.md), section "Resources",
says what that means and how a kit should set them. The isolation of the resources of two distributions is
**not tested**.

## Kits

- A kit built with the SDK `8.0.2.N` depends on `CascadeNative.Runtime.win-x64` `[8.0.2.N, 8.0.2.100)`; with a
  preview SDK, on the exact preview as the minimum, for example `[8.0.2.1-preview.5, 8.0.2.100)`: NuGet sorts a
  preview before its stable version, so `[8.0.2.1, ...)` leaves every preview of `8.0.2.1` out.
- Two kits of the same line in one application share one Runtime: NuGet picks the highest minimum, once.
- Two kits of two lines (`cn802` and a fake `cn999`) in one application: NuGet refuses with `NU1107`, a clear error
  (step E6). Their DLLs could live together, but the packages are one ID with two incompatible ranges.
- The Runtime package carries `buildTransitive` targets: they make the DLLs and resources of an output exactly those
  of the package, by SHA-256, after every change of the version; a project that does not build for win-x64 gets
  warning `CN0001`.
- A kit can ask at run time which OCCT was loaded: [RUNTIME-DIAGNOSTICS.md](RUNTIME-DIAGNOSTICS.md).

## The C++ runtime

The DLLs need the Visual C++ v14 Redistributable for x64, version 14.52 or newer (`minimumVcRedist` in the
manifest). It is not in the packages: Microsoft's redistributable installs it, or an application deploys
the files beside itself. An older runtime on the computer can make a DLL fail to load.
