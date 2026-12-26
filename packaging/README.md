# $id$ $version$

**Open CASCADE Technology (OCCT) $occt$** for **Windows x64**, built and packaged by CascadeNative.

CascadeNative is an independent software project maintained by HorsTheCode.

CascadeNative is an independent project. It is not an official product of Open CASCADE and does not imply
affiliation with or endorsement by Open CASCADE.

| | |
|---|---|
| Package | `$id$` |
| CascadeNative version | `$version$` |
| OCCT | $occt$ (upstream tag `$tag$`, unchanged source) |
| Configuration | `$config$` |
| ABI line | `$line$`: every DLL is named `<library>$suffix$.dll` |
| `abiKey` | `$abiKey$` |
| Project, source code, problems | <https://github.com/CascadeNative/CascadeNative> |
| Platform | Windows 10 and 11, x64 only (runtime identifier `win-x64`) |
| Compiler | MSVC $toolset$ (v145), `/MD`, C++20, Release |

Files in this package: `README.md` (this file), `PACKAGE-CONTENTS.md` (every file, generated from the build),
`SUPPORTED-FEATURES.md` (what works, what was tested, what is excluded), `THIRD-PARTY-NOTICES.md`,
`LICENSE.txt`, the folder `licenses`, `cascadenative.manifest.json` (origin, options and SHA-256 of every
binary and resource) and `sbom.cdx.json` (CycloneDX 1.5).

## SDK and Runtime

| Package | For | Contains |
|---|---|---|
| `CascadeNative.Runtime.win-x64` | applications and native libraries at run time | the DLLs and the resources; build targets that copy the resources and check the architecture |
| `CascadeNative.SDK.win-x64` | developers who compile C++ against OCCT | headers, import libraries, CMake package files, the same DLLs and resources |

Both are built from one build: the DLLs of the two packages are the same files (same SHA-256).

<!-- runtime -->
## This package: the Runtime

It contains the $dllCount$ DLLs in `runtimes/win-x64/native` and the OCCT resources in
`resources/$resources$`. It has no .NET assembly, no .NET API and no package dependency.

Use it as a dependency of a native library ("kit") that you ship in a NuGet package, or directly in an
application:

```xml
<PackageReference Include="$id$" Version="[$version$]" />
```

NuGet and the build targets of this package then put, once, into the output and the publish folder:

| Project | DLLs | Resources |
|---|---|---|
| no `RuntimeIdentifier` (AnyCPU or x64) | `runtimes/win-x64/native/` | `runtimes/win-x64/native/$resources$/` |
| `RuntimeIdentifier` `win-x64` | output root | `$resources$/` |
| another architecture or OS | none, and warning `CN0001` | none |

Properties: `CascadeNativeCopyResources=false` leaves the resources out; `CascadeNativeCheckArchitecture=false`
or `NoWarn` `CN0001` silences the architecture warning.

Your native library must be compiled with the SDK package of the **same ABI line** (`$line$`). Give the exact
version of a preview: a range such as `[$occt$.1, $occt$.100)` does not contain `$occt$.1-preview.N`, because NuGet
orders a preview before its release.

**Upgrade, downgrade, removal.** The build targets make the files exact: every DLL and resource has the content of
the referenced version, compared by SHA-256, and what an earlier version left is deleted. The record of what the
package put into a folder is `cascadenative-$line$.files.txt`, beside the DLLs. Only files of that record are ever
deleted. No `clean` is needed. Exceptions:

- Removing the package reference: the next build and the next publish delete the files, from the records that .NET
  keeps in `obj`. If `obj` was deleted before, the files stay: nothing of this package runs any more.
- `8.0.2.1-preview.1` and `preview.2` had no record and no such targets. Coming from them, files that only they had stay;
  every file that both versions have is corrected. **Going back to them**, nothing corrects the files: delete `bin`, `obj`
  **and every publish folder of your own** (`-o`, `PublishDir`) before the build.

A file that is not in the record (put there by another package, a script, a person) is never deleted, also when its name
looks like one of OCCT. If a folder has files from before the record, empty it once.

| Message | Meaning |
|---|---|
| `CN0001` | the project cannot load win-x64 files |
| `CN0002` | a file of an earlier version was changed by somebody, so it was not deleted |
| `CN0003` (error) | the package folder of NuGet is damaged: delete it and restore again |
| `CN0004` | another project put another version of this package into the same output or publish folder: the last one wins |
| `CN0005` | another package has a native DLL of the same name: which one is copied is not defined |
| `CN0006` | files of this version had been changed or deleted in the output, and were put back |
| `CN0007` (error) | the folder could not be made exact: a file is in use, or another process builds into it |

**Not supported, and why it matters.** A wrong mixture of DLLs can start and give wrong results.

- *Several builds at the same time into one folder*, from separate processes (two `dotnet build`, or the IDE and a
  command line). Projects of one solution in one parallel build, each with its own output folder, are fine, and so are
  different output folders. There is no lock: a process can fail with an error (`CN0007`, `MSB3061`, `MSB3954`) and leave the
  folder incomplete. The next single build repairs it.
- *Two versions of this package in one output or publish folder*, from two projects. The last build wins. `CN0004` says so,
  but only from the second build of a project on; the first one gives only a message with the two versions. Use one
  version, or two folders. A change of the version in one project, one build after the other, is normal and gives no warning.
- *Another package with a native DLL of the same name* (`CN0005`). NuGet and .NET choose one of them. After the build, the
  targets make the files those of this package. Files that a program copies in another way are not seen.

**Your own build of an OCCT library** (LGPL-2.1). Copy it over the file of the same name in an installed or published
application: nothing of this package runs there, and the file stays. In a .NET project, the next build or publish puts
the file of the package back, usually without a message; copy yours after each build with a target of your own.
`THIRD-PARTY-NOTICES.md` and `docs/REPLACING-A-LIBRARY.md` of the sources file say how.
<!-- /runtime -->
<!-- sdk -->
## This package: the SDK

It is a development package (`developmentDependency`): it gives nothing to the output of a .NET project.
Unpack it, or restore it and read it from the NuGet folder. Everything is under `sdk/`:

| Folder | Content |
|---|---|
| `sdk/include` | the public headers of OCCT; in `cascadenative`, a compiler check and a runtime check |
| `sdk/third-party/include` | the headers of RapidJSON, which two public headers of OCCT include |
| `sdk/lib` | the import libraries `TK*.lib` (they name the `$suffix$` DLLs) |
| `sdk/bin` | the $dllCount$ DLLs, the same files as in the Runtime package |
| `sdk/share/opencascade` | the CMake package `OpenCASCADE` |
| `sdk/$resources$` | the OCCT resources |

With CMake:

```cmake
# -DCMAKE_PREFIX_PATH=<folder of the package>/sdk
find_package(OpenCASCADE $occt$ EXACT CONFIG REQUIRED)
target_link_libraries(my_library PRIVATE TKernel TKMath TKBRep TKPrim)
```

The targets keep the OCCT names (`TKernel`); the files they point to have the suffix. Compile with MSVC v14x
for x64 (toolset $toolset$ or newer; the toolset that built the package is the safest), `/MD`, C++20.
Ship your library with the Runtime package of the same line.

| Your build | |
|---|---|
| Release, RelWithDebInfo, MinSizeRel, or no build type, with `/MD` | supported; same macros and same sizes of the standard types, tested |
| Debug with the Release runtime: `CMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL` | supported, tested |
| Debug with `/MDd` or `/MTd`, and `/MT` | **refused** by `cascadenative/abi_check.h`: another C++ runtime, other layouts of the standard types |
| `_ITERATOR_DEBUG_LEVEL` other than 0 | **refused** |
| Not MSVC v14x, or not x64 | **refused** |

CMake adds that check to every C++ file that uses an OCCT target. Without CMake, include
`cascadenative/abi_check.h` first, and define the macros that `CascadeNativeSdk.cmake` lists.

Some public headers of OCCT do not compile when they are included alone; this is so in OCCT itself. The list is
`header-exceptions.txt` in the configuration of the sources file.

`cascadenative/runtime_check.h` tells a program which OCCT is loaded: line, version, folder of the DLLs, a second
OCCT in the process and, in strict mode, the SHA-256 of every file. Header only, no other dependency.

`freetype.lib` and the FreeType headers are not in the SDK on purpose: FreeType is shipped only as a
dependency of OCCT (`freetype$suffix$.dll`), not as a library to program against.
<!-- /sdk -->

## Requirements

| | |
|---|---|
| Operating system | Windows 10 or 11, x64. Tested on Windows 11 x64 only |
| Process | x64. .NET AnyCPU runs as x64 on x64 Windows; x86 and ARM64 processes cannot load these DLLs |
| Visual C++ runtime | Microsoft Visual C++ v14 Redistributable for x64, **$toolset$ or newer**. Not in this package: install it, or deploy it with your application |
| Other DLLs | only DLLs of Windows; the measured list is in `PACKAGE-CONTENTS.md`, section "What the DLLs import" |
| 3D views | an OpenGL driver of the graphics card (not needed for modelling or data exchange). The tests ran with one driver; the lowest OpenGL version was not measured |
| Development (SDK) | MSVC v14x for x64; CMake 3.25 or newer for `find_package` |
| .NET (Runtime) | NuGet `PackageReference` with `buildTransitive`; tested with .NET 8 and .NET 10 |

## OCCT modules

$modules$

Not built: $excludedModules$. `SUPPORTED-FEATURES.md` gives the reasons.

## External dependencies

$dependencies$

Optional OCCT dependencies that are **not** included: TBB, FreeImage, FFmpeg, OpenVR, VTK, OpenGL ES/ANGLE,
and the Draw test harness with Tcl/Tk. Without them OCCT uses its own thread pool, reads images through
Windows (WIC), and has no video recording, no VR view, no VTK bridge and no test console.
`SUPPORTED-FEATURES.md` gives the reasons and the conditions to reconsider each one.

## Main features

Modelling (primitives, booleans, fillets, chamfers, offsets, sweeps, features), geometry and topology, shape
healing, hidden line removal, triangulation, data exchange (STEP, IGES, STL, OBJ, glTF with Draco, PLY,
VRML, BRep), OCAF and XCAF documents (assemblies, names, colours), units, text with FreeType, and 3D
visualization with OpenGL (AIS, V3d, MeshVS, D3DHost). `SUPPORTED-FEATURES.md` says for each feature whether
it is **tested**, **available but not verified**, **partial**, **not included** or **not supported**.

Validation: 30 functional checks ran on the files of these packages (modelling, booleans, fillets, healing,
triangulation, nine file formats, OCAF and XCAF documents, units, text, OpenGL rendering, MeshVS, D3DHost,
resources), on one Windows 11 x64 computer; `SUPPORTED-FEATURES.md` lists them with their results. OCCT's own
test suite was not run on this build.

## Resources

$resourcesTable$

Not included: $excludedResources$.

Some resource files are also compiled into the DLLs and work without the folder: `PACKAGE-CONTENTS.md`
lists them, as measured in the DLLs.

**A resource in the package does not mean that every feature that uses it is supported.** Measured: the
predefined textures of OCCT are SGI `.rgb` images. Without FreeImage, OCCT finds them but cannot decode them,
so the predefined textures (`Graphic3d_NameOfTexture2D`) are not drawn. Use PNG, JPEG or BMP files, which
OCCT reads through Windows.

### How OCCT finds its resources

OCCT does not look beside its DLLs. It reads **environment variables of the process**. Your code sets them
**before the first use of OCCT**, for its own process only (`_wputenv_s` or `SetEnvironmentVariableW`), never
for the user or the computer:

| Variable | Folder |
|---|---|
| `CSF_MDTVTexturesDirectory` | `$resources$/Textures` |
| `CSF_ShadersDirectory` | `$resources$/Shaders` |
| `CSF_StandardDefaults`, `CSF_StandardLiteDefaults`, `CSF_PluginDefaults`, `CSF_XCAFDefaults`, `CSF_TObjDefaults` | `$resources$/StdResource` |
| `CSF_CurrentUnitsDefaults`, `CSF_MDTVCurrentUnitsDefaults` | `$resources$/UnitsAPI` |
| `CSF_XmlOcafResource` | `$resources$/XmlOcafResource` |
| `CSF_IGESDefaults`, `CSF_STEPDefaults` | `$resources$/XSTEPResource` |
| `CSF_SHMessage`, `CSF_XSMessage`, `CSF_TObjMessage` | `$resources$/SHMessage`, `XSMessage`, `TObj` |

`$resources$` is beside `TKernel$suffix$.dll`: find the folder of that module (`GetModuleHandleW`,
`GetModuleFileNameW`) and build the paths from it. Measured or read in the OCCT source:

- The texture folder is read once, at the first texture, and kept: set the variable before.
- Use `CSF_CurrentUnitsDefaults`, not `CSF_CurrentUnits`: OCCT reads the value of the latter as a resource
  *name*.
- An XML OCAF document stores `<CSF_XmlOcafResource>/XmlOcaf.xsd` in `xsi:schemaLocation`: **a saved XML
  document contains a path of the computer**. A non-ASCII path is written one character reference per UTF-8
  byte, which XML tools read as other characters.
- `StdResource/Plugin` of this package names the suffixed libraries, so OCCT loads the document drivers of
  this build and never those of another OCCT.

**Several OCCT in one process.** The suffix keeps the DLLs apart; this was tested with another OCCT loaded
before, after and between. The environment is shared: two OCCT distributions in one process read the same
`CSF_*` and `CASROOT` variables. Set them only if they are not set yet. The isolation of the resources of two
distributions is **not tested** and not guaranteed.

## ABI

- Every DLL, its internal name and every import has the suffix `$suffix$`. A DLL named `TKernel.dll` (another
  OCCT) is never loaded by these DLLs.
- **The line `$line$` is the promise.** Code compiled with an SDK of the line works with every later Runtime of the
  same line. One OCCT version has one line; another line has another suffix and needs a rebuild. Before a release,
  its files are compared with the last published version of the line: exported symbols, headers, compiler, and
  programs that were compiled with the older SDK.
- The `abiKey` is a **fingerprint** of the inputs that decide the binary interface (OCCT source, public headers,
  compiler family, CRT, C++ standard, macros). A different key means "compare", not "incompatible"; an equal key
  is not a proof.
- C++: MSVC v14x only, x64, `/MD`, C++17 or C++20; C++20 is what the package was built with.

## Known limitations

- Windows x64 only; tested on one Windows 11 computer. A clean Windows, Windows 10 and a computer without the
  Visual C++ runtime were not tested.
- Predefined SGI textures are not decoded (above).
- D3DHost: the driver is created in the tests; drawing into a real WPF `D3DImage` was not verified.
- PLY: OCCT writes it and has no reader. VRML: only writing was tested.
- Resources of two OCCT distributions in one process: not tested.
- No debug symbols (PDB) are published.

## Licenses

**This package is not under one license.**

| Component | License | Text |
|---|---|---|
| Open CASCADE Technology, with its resources | LGPL-2.1-only WITH OCCT-exception-1.0 | `licenses/opencascade.txt` |
| FreeType | FreeType License (FTL) | `licenses/freetype.txt` |
| Draco | Apache-2.0 | `licenses/draco.txt` |
| RapidJSON | MIT, BSD-3-Clause | `licenses/rapidjson.txt` |
| code of others inside OCCT and FreeType (parsers, a font, zlib and more; the list is in `THIRD-PARTY-NOTICES.md`) | their own licenses | `licenses/embedded.txt`, `licenses/freetype-embedded.txt` |
| the files written by CascadeNative: `README.md`, `PACKAGE-CONTENTS.md`, `SUPPORTED-FEATURES.md`, the manifest, the SBOM, the build targets, `include/cascadenative` | MIT | `LICENSE.txt` |

The MIT license applies **only** to the files that CascadeNative wrote and HorsTheCode holds the rights to.
OCCT, its resources and fonts, and every other component keep their licenses and copyright notices.
`THIRD-PARTY-NOTICES.md` says what was changed, where the complete corresponding source code is published
(`cascadenative-$version$-sources.zip`, at the same place as this package) and how to replace an OCCT
library. The FreeType License asks the documentation of a product that uses FreeType to credit it. These
documents are not legal advice.

## Maintainer

Maintainer: HorsTheCode
Problems and questions: <https://github.com/CascadeNative/CascadeNative/issues>
Contact: horsthecode@gmail.com (security reports only there: write "CascadeNative security" in the subject)
