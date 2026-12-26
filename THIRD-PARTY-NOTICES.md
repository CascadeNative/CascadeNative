# Third-party notices

CascadeNative is an independent project maintained by HorsTheCode. It is not an official product of Open
CASCADE and does not imply affiliation with or endorsement by Open CASCADE. This file is not legal advice.

## This repository

The files of this repository were written for CascadeNative and are under the MIT license of
[LICENSE](LICENSE), except:

| Path | Origin | License |
|---|---|---|
| `configs/*/ports/opencascade` | the vcpkg port of OCCT, changed for CascadeNative | MIT (vcpkg), see the port's `README.md` |

The repository contains no source code and no binary of OCCT or of its dependencies. The build downloads them
with vcpkg and checks the SHA-512 of each archive.

## The packages

Each package carries its own `THIRD-PARTY-NOTICES.md`, `LICENSE.txt` (MIT, only for the files that
CascadeNative wrote), the folder `licenses` with every full license text, and `sbom.cdx.json` (CycloneDX
1.5). The template is [packaging/THIRD-PARTY-NOTICES.md](packaging/THIRD-PARTY-NOTICES.md).

**A package is not under one license.**

| Component | Version | License | In the packages |
|---|---|---|---|
| Open CASCADE Technology | 8.0.2 | LGPL-2.1-only WITH OCCT-exception-1.0 | `TK*-cn802.dll`, headers, `.lib`, CMake files, `resources-cn802` |
| FreeType | 2.15.0 | FreeType License (FTL), chosen among FTL and GPL-2.0 | `freetype-cn802.dll` |
| Draco | 1.5.9 | Apache-2.0 | compiled into `TKDEGLTF-cn802.dll` |
| RapidJSON | 2025-02-26 | MIT; its `msinttypes` BSD-3-Clause | compiled into `TKDEGLTF-cn802.dll`; its headers in the SDK |
| delabella | inside OCCT | MIT | TKMesh |
| DejaVu Sans (Basic Latin subset) | inside OCCT | Bitstream-Vera | TKService |
| Halton sampler | inside OCCT | MIT | TKOpenGl, headers |
| Khronos OpenGL headers | inside OCCT | MIT | TKOpenGl, headers |
| FlexLexer and flex scanners | inside OCCT | BSD-3-Clause-flex | header FlexLexer.h, TKDESTEP, TKExpress |
| Unicode ConvertUTF (portions) | inside OCCT | LicenseRef-Unicode-V3-as-in-embedded.txt | TKernel, headers |
| strtod (David M. Gay) | inside OCCT | dtoa | TKernel |
| Bison parser skeletons | inside OCCT | GPL-3.0-or-later WITH Bison-exception-2.2 | TKDESTEP, TKExpress |
| TObj and Message, original implementation | inside OCCT | LGPL-2.1-only WITH OCCT-exception-1.0 | TKTObj, TKBinTObj, TKXmlTObj, TKernel, headers |
| BDF and PCF drivers, hash table | inside FreeType | MIT | freetype |
| PCF bitmap functions | inside FreeType | MIT-open-group | freetype |
| zlib | inside FreeType | Zlib | freetype |
| HarfBuzz declarations | inside FreeType | MIT-Modern-Variant | freetype |
| msinttypes | inside RapidJSON | BSD-3-Clause | SDK, third-party/include/rapidjson/msinttypes |
| MD5 (Alexander Peslyak) | inside FreeType | LicenseRef-Public-Domain-as-in-freetype-embedded.txt | source archive only (a debug build of FreeType compiles it) |
| MurmurHash3 | inside FreeType | LicenseRef-Public-Domain-as-in-freetype-embedded.txt | freetype |

The components inside another one come from [packaging/licenses/components.json](packaging/licenses/components.json);
`tests/origin-check.ps1` searches the source archives for notices that this list does not know. This is not a
legal review: [docs/LEGAL-REVIEW.md](docs/LEGAL-REVIEW.md) lists what a person must still decide.

The copyright holders of OCCT, FreeType, Draco, RapidJSON and the other components keep their rights; their
notices are in the full license texts and are never removed.

## Changes to third-party code

- No patch to the source code of OCCT. FreeType, Draco and RapidJSON are built by their vcpkg ports at the
  pinned vcpkg commit, which apply their own small build and platform patches (in the sources archive,
  folder `vcpkg-ports`). Draco is built without its transcoder, so none of its `third_party` code is compiled.
- Every DLL has the suffix of its ABI line (`-cn802`), also in its internal name and in every import table.
- `resources-cn802/StdResource/Plugin`: each library name has the suffix, so that OCCT loads the document
  drivers of this OCCT and not those of another one; a last comment line in the file records the change.
  The other resource files are unchanged copies.
- The SDK adds to the files that OCCT installs: one header of the OCCT source that public headers include
  (`GeomBndLib_InfiniteHelpers.pxx`), the headers of RapidJSON in `third-party/include`, and files of
  CascadeNative (`include/cascadenative`, `share/opencascade/CascadeNativeSdk.cmake`). `OpenCASCADEConfig.cmake`
  is changed: it includes that last file, and the port replaced the paths of the build computer.
- Draco is linked statically into `TKDEGLTF-cn802.dll`.
- Build options: `/d1trimfile`, `/PDBALTPATH:%_PDB%` and `/Brepro` (no path and no time stamp of the build
  machine in the binaries). They change no code.

## Corresponding source code (LGPL-2.1, sections 4 and 6)

Each released version is published together with `cascadenative-<version>-sources.zip`, **at the same place
as its packages**. It contains the unchanged source archives of OCCT, FreeType, Draco and RapidJSON (with
their SHA-512), the vcpkg recipes that built them, and the scripts, recipes, tests and documents of
CascadeNative. `scripts/validate.ps1` step E8 makes it and checks it; [docs/RELEASING.md](docs/RELEASING.md)
explains how to build again from it.

HorsTheCode will also send this source code on request to horsthecode@gmail.com, for at least three years
after the last publication of a version.

## Replacing OCCT (LGPL-2.1, section 6)

Every OCCT library is a separate DLL loaded at run time. A user can build a changed OCCT from the source code
above with the same recipe (it sets the suffix with the OCCT option `BUILD_SHARED_LIBRARY_NAME_POSTFIX`) and
put the changed DLL in place of the file of the same name. [docs/RELEASING.md](docs/RELEASING.md), section
"Rebuilding a version", gives the commands.
