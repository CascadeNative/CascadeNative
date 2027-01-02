# CascadeNative

CascadeNative builds **Open CASCADE Technology (OCCT)** for Windows x64 and ships it as two NuGet packages:
a **Runtime** (the DLLs and their resources) and an **SDK** (headers, import libraries, CMake files, DLLs and
resources). Several native libraries ("kits") built with the same SDK then share one copy of OCCT in a
process, and that copy cannot be confused with another OCCT that the process may also load.

CascadeNative is an independent software project maintained by HorsTheCode.
It is not an official product of Open CASCADE and does not imply affiliation with or endorsement by Open
CASCADE.

Maintainer: HorsTheCode
Contact: horsthecode@gmail.com
Project: <https://github.com/CascadeNative/CascadeNative>, problems and questions: <https://github.com/CascadeNative/CascadeNative/issues>

> **Status: preview.** `8.0.2.1-preview.6` corrects parallel builds of a solution, which could fail with `preview.5`, the first
> public version. The published versions are on nuget.org: [Runtime](https://www.nuget.org/packages/CascadeNative.Runtime.win-x64) and
> [SDK](https://www.nuget.org/packages/CascadeNative.SDK.win-x64); the source code and the known limits of each are in the
> [GitHub releases](https://github.com/CascadeNative/CascadeNative/releases).
> Names, options and content may still change. See [CHANGELOG.md](CHANGELOG.md).

## What it is

| | |
|---|---|
| OCCT | 8.0.2, unchanged source, built with vcpkg |
| Platform | Windows x64 only (`win-x64`), MSVC v145, `/MD`, C++20 |
| Libraries | 53 DLLs: 52 OCCT toolkits and FreeType, every DLL renamed with the suffix `-cn802` |
| Inside | FreeType 2.15.0 (DLL), Draco 1.5.9 (static, in `TKDEGLTF`), RapidJSON (header-only) |
| Resources | textures, shaders, unit tables, OCAF/XCAF/TObj resources, XML schemas, messages: `resources-cn802` |
| Packages | `CascadeNative.Runtime.win-x64` (24.3 MB), `CascadeNative.SDK.win-x64` (37.4 MB); each has its own `README.md`, `SUPPORTED-FEATURES.md` and `PACKAGE-CONTENTS.md` |

The suffix is the important part. `TKernel-cn802.dll` imports `TKMath-cn802.dll`, never `TKMath.dll`, so an
application can load another OCCT with the original names (or another CascadeNative line) in the same
process without one replacing the other. The suffix is also the **ABI line**: a kit built with any SDK of
the line `cn802` works with every Runtime of that line.

CascadeNative contains no .NET API, no C API and no loader. It is the native base for other projects.

## Use it

A kit (a native DLL with its own .NET package) is built with the SDK and depends on the Runtime:

```cmake
# CMAKE_PREFIX_PATH=<unpacked SDK package>/sdk
find_package(OpenCASCADE 8.0.2 EXACT CONFIG REQUIRED)
target_link_libraries(my_kit PRIVATE TKernel TKBRep TKPrim)
```

```xml
<PackageReference Include="CascadeNative.Runtime.win-x64" Version="[8.0.2.1-preview.6, 8.0.2.100)" />
```

A minimum of `8.0.2.1` would leave the previews out. After a change of the version, no "clean" is needed: the package
compares its files in the output by SHA-256, corrects them, and leaves every other file alone. Two processes that build
into one folder at the same time, or two versions in one folder, are not supported
([docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)).

NuGet then puts the DLLs and `resources-cn802` once into the output of every application that uses one or
more kits. OCCT reads its resources only through environment variables; the kit sets them for its own process
before it first uses OCCT. The `README.md` of the packages ([template](packaging/README.md)) lists the
variables; [packaging/features/occt-8.0.2.md](packaging/features/occt-8.0.2.md) says what was tested.

A program needs the Visual C++ v14 Redistributable for x64, version 14.52 or newer.

## Build it

Everything is done by PowerShell scripts, without a global setting and without a manual step:

```powershell
.\scripts\list.ps1                                   # the configurations
.\scripts\validate.ps1 -Config occt-8.0.2 -Step All -Vcpkg <own vcpkg clone> -Release 8.0.2.1-preview.6 -Previous <earlier packages>
.\scripts\compare.ps1 -A out\occt-8.0.2\b1 -B out\occt-8.0.2\b2
.\scripts\publish-check.ps1 -Folder out\occt-8.0.2\b1\release
```

[docs/RELEASING.md](docs/RELEASING.md) explains the steps E0 to E8, what each one proves and how a version is
released, deprecated or rebuilt. [docs/ADDING-OCCT-VERSION.md](docs/ADDING-OCCT-VERSION.md) explains how to
add another OCCT version, with `scripts\new-config.ps1`.

## Documents

| Document | Content |
|---|---|
| [docs/SUPPORTED-VERSIONS.md](docs/SUPPORTED-VERSIONS.md) | OCCT versions, ABI lines, tools |
| [docs/SUPPORTED-FEATURES.md](docs/SUPPORTED-FEATURES.md) | the supported features of each configuration: tested, not verified, partial, not included, not supported |
| [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) | ABI lines, `abiKey`, several OCCT in one process |
| [docs/MAINTENANCE.md](docs/MAINTENANCE.md) | the permanent rules: what every release must prove, several OCCT versions side by side |
| [docs/VERSIONING.md](docs/VERSIONING.md) | version numbers, preview, release candidate, stable |
| [docs/RELEASING.md](docs/RELEASING.md) | validation, packing, the publication gate, rollback |
| [docs/ADDING-OCCT-VERSION.md](docs/ADDING-OCCT-VERSION.md) | a new configuration |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | common problems |
| [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) | the components and their licenses |
| [SECURITY.md](SECURITY.md), [CONTRIBUTING.md](CONTRIBUTING.md), [CHANGELOG.md](CHANGELOG.md) | |
| [docs/RUNTIME-DIAGNOSTICS.md](docs/RUNTIME-DIAGNOSTICS.md) | which OCCT a process loaded: the runtime check for native libraries |
| [docs/REPLACING-A-LIBRARY.md](docs/REPLACING-A-LIBRARY.md) | your own build of an OCCT library in place of ours (LGPL-2.1) |
| [docs/LEGAL-REVIEW.md](docs/LEGAL-REVIEW.md) | what a person must still decide about licenses |

## License

The code of CascadeNative itself (scripts, build recipes, tests, packaging files, documents) is under the
[MIT license](LICENSE). **The packages are not under one license**: OCCT is under LGPL-2.1 with the Open
CASCADE exception, FreeType under the FreeType License, Draco under Apache-2.0, RapidJSON under MIT, and some
small components inside OCCT under their own terms. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md),
which also says where the corresponding source code is and how to replace an OCCT library.
