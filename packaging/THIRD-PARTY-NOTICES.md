# Third-party notices: $id$ $version$

This package contains binaries built from the source code below. CascadeNative is an independent project
maintained by HorsTheCode; it is not an official product of Open CASCADE and does not imply affiliation with
or endorsement by Open CASCADE. This file is not legal advice; the licenses themselves are in the folder
`licenses`.

**The package is not under one license.** Each component keeps its own license, below. Only the files that
CascadeNative wrote itself and HorsTheCode holds the rights to (`cascadenative.manifest.json`,
`sbom.cdx.json`, `README.md`, `PACKAGE-CONTENTS.md`, `SUPPORTED-FEATURES.md`, this file, the build targets in
`buildTransitive`, and in the SDK `include/cascadenative` and `CascadeNativeSdk.cmake`) are under the MIT license of `LICENSE.txt`. The OCCT resources, including the changed
`StdResource/Plugin`, the fonts and every other component keep their own licenses and notices.

| Component | Version | License | Files | Full text |
|---|---|---|---|---|
| Open CASCADE Technology | $occt$ (tag `$tag$`) | LGPL-2.1-only WITH OCCT-exception-1.0 | `TK*$suffix$.dll`, headers, `.lib`, CMake files, `$resources$` | `licenses/opencascade.txt` |
| FreeType | $freetype$ | FreeType License (FTL), chosen among FTL and GPL-2.0 | `freetype$suffix$.dll` | `licenses/freetype.txt` |
| Draco | $draco$ | Apache-2.0 | compiled into `TKDEGLTF$suffix$.dll` (static library) | `licenses/draco.txt` |
| RapidJSON | $rapidjson$ | MIT; its `msinttypes` BSD-3-Clause | compiled into `TKDEGLTF$suffix$.dll`; in the SDK also the headers, `sdk/third-party/include/rapidjson` | `licenses/rapidjson.txt` |
| CascadeNative files | $version$ | MIT | see above | `LICENSE.txt` |

The source code of these components contains code of others, with its own notice:

$insideTable$

The list was made by reading the notices in the source archives (`tests/origin-check.ps1`). It is not a legal
review. A few algorithms and images whose origin a person must still check are in `docs/LEGAL-REVIEW.md` of the
sources file.

FreeType: portions of this software are copyright © The FreeType Project (www.freetype.org). All rights
reserved.

## Changes

- No patch to the source code of OCCT. FreeType, Draco and RapidJSON are built by their vcpkg ports, which
  apply their own small build and platform patches; they are in `vcpkg-ports` of the sources file.
- Every library has another file name: the suffix `$suffix$`. The name inside each DLL and in every import
  table is the new one. FreeType is renamed in the same way (`freetype$suffix$.dll`).
- One resource file is changed: in `$resources$/StdResource/Plugin`, every library name has the suffix
  (`TKBin` becomes `TKBin$suffix$`), and a last comment line says so. OCCT loads its document drivers by these
  names; with the original names it would load nothing, or the library of another OCCT. The other resource
  files are unchanged copies.
<!-- sdk -->
- The SDK has files that OCCT does not install, and one CMake file that is changed:

$sdkAdditions$

  The headers of OCCT and of RapidJSON are unchanged copies.
<!-- /sdk -->
- Draco is compiled as a static library and linked into `TKDEGLTF$suffix$.dll`.
- The binaries are built with `/d1trimfile`, `/PDBALTPATH:%_PDB%` and `/Brepro`: no path of the build
  machine, no time stamp. This changes no code.
- Build options and tools: `cascadenative.manifest.json`.

## Corresponding source code (LGPL-2.1, section 4 and 6)

The complete corresponding source code of this version is published **at the same place as this package**,
as the file `cascadenative-$version$-sources.zip`: in the release `v$version$` of <https://github.com/CascadeNative/CascadeNative>, when that
version is public. It contains the unchanged source archives below, the vcpkg
recipes that built them and the build files of CascadeNative:

| Component | Origin | Archive SHA-512 |
|---|---|---|
| OCCT $occt$ | <https://github.com/Open-Cascade-SAS/OCCT>, tag `$tag$` | `$sha512$` |
| FreeType $freetype$ | <https://gitlab.freedesktop.org/freetype/freetype>, tag `$freetypeTag$` | in the sources file |
| Draco $draco$ | <https://github.com/google/draco>, tag `$draco$` | in the sources file |
| RapidJSON $rapidjson$ | <https://github.com/Tencent/rapidjson> | in the sources file |

HorsTheCode will also send this source code on request to horsthecode@gmail.com, for at least three years
after the last publication of this version.

## Replacing a library (LGPL-2.1)

Every OCCT library is a separate DLL, loaded at run time. To use a changed OCCT library instead of this one,
build it from the source code above with the same options (`configs/<configuration>` of the sources file) and
the suffix `$suffix$` (OCCT option `BUILD_SHARED_LIBRARY_NAME_POSTFIX`), then put it in place of the file of
the same name. A file with the original name, such as `TKernel.dll`, is never loaded by these libraries.

Do it in the installed or published application, where nothing of this package runs, or after each build of a .NET
project: the build targets of the Runtime package make the output equal to the package and put its file back.
`docs/REPLACING-A-LIBRARY.md` of the sources file has the commands and a target that keeps your library.
