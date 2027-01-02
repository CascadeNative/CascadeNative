# Supported features: OCCT 8.0.2, configuration occt-8.0.2

CascadeNative is an independent project maintained by HorsTheCode. It is not an official product of Open CASCADE
and does not imply affiliation with or endorsement by Open CASCADE.

This document belongs to the configuration `occt-8.0.2` (ABI line `cn802`, 53 DLLs). It is written by hand:
it says what was **tested** on the files of the packages, and nobody can measure that from the build. The
packaging script checks that it names every library and resource folder of the build (`scripts/pack.ps1`).
`PACKAGE-CONTENTS.md`, beside it in each package, is the generated list of the files.

## 1. Status words

| Status | Meaning |
|---|---|
| **Tested** | a test of `scripts/validate.ps1` ran it on the files of this version of the packages, Windows 11 x64, NVIDIA GPU, and compared the result with a value computed without OCCT |
| **Tested, write only** | the file was written and checked; reading it back was not tested |
| **Available, not verified** | the library is in the package and was built with the option; no test ran this feature |
| **Partial** | it works only in part; the limit is measured and written in the row |
| **Not included** | an optional part of OCCT that these packages do not build; it can be added later (section 4) |
| **Not supported** | outside the scope of these packages |

One test run of 30 checks (`tests/functional/functional.cpp`) is not a certification of OCCT: OCCT's own
test suite was not run on this build.

## 2. Features

### Modelling, geometry, topology

| Feature | Toolkits | Status | Evidence |
|---|---|---|---|
| Primitives: box, cylinder, sphere, cone, torus | TKPrim | **Tested** | exact volumes |
| Topology: exploration, validity, properties | TKBRep, TKTopAlgo, TKG2d, TKG3d, TKGeomBase | **Tested** | box: 6 faces, 12 edges, 8 vertices, valid, area 2200 |
| Booleans: fuse, common, cut | TKBO, TKBool | **Tested** | volumes 1875, 125, 875 |
| Fillets | TKFillet | **Tested** | every edge, r = 1: exact volume 5949.834793 |
| Chamfers | TKFillet | **Tested** | every edge, d = 1: valid, 26 faces, removed volume within its bounds |
| Thick solid (hollow) | TKOffset | **Tested** | exact volume 1824 |
| Hidden line removal | TKHLR | **Tested** | 9 visible and 3 hidden edges |
| Shape healing | TKShHealing | **Tested** | `ShapeFix_Shape` keeps a valid box |
| Offsets of faces and shells, sweeps, pipes, lofts, drafts, features (prism, revol, holes) | TKOffset, TKFeat, TKGeomAlgo, TKTopAlgo | **Available, not verified** | |
| Helix curves | TKHelix | **Available, not verified** | |
| Curves and surfaces: interpolation, approximation, projection, intersection | TKGeomAlgo, TKMath | **Available, not verified** (used by the tested algorithms) | |
| Units of measurement conversion | TKernel | **Tested** | 1 in = 25.4 mm, 1 km = 1000 m |

### Triangulation

| Feature | Toolkits | Status | Evidence |
|---|---|---|---|
| Surface triangulation, sequential and parallel | TKMesh | **Tested** | 10,176 triangles, the same in both modes; OCCT's own thread pool (no TBB) |
| Extended mesh algorithms | TKXMesh | **Available, not verified** | |
| Volume meshes for CAE (tetrahedra, hexahedra) | | **Not supported**: not part of OCCT. SMESH, Gmsh or Netgen belong to another package | |

### Data exchange

| Format | Toolkits | Status | Evidence |
|---|---|---|---|
| BRep (OCCT native) | TKBRep | **Tested**, read and write | volume exact after reading back |
| STEP | TKDESTEP, TKXSBase, TKExpress | **Tested**, read and write | volume exact after reading back |
| STEP with XCAF: assembly, names, colours | TKDESTEP, TKXCAF | **Tested**, read and write | two instances, names and a red colour read back |
| IGES | TKDEIGES | **Tested**, read and write | area exact after reading back |
| STL | TKDESTL | **Tested**, read and write | 12 triangles |
| OBJ | TKDEOBJ, TKRWMesh | **Tested**, read and write | 12 triangles |
| glTF 2.0 (`.gltf`, `.glb`) | TKDEGLTF, TKRWMesh, RapidJSON | **Tested**, read and write | 12 triangles |
| glTF with Draco compression (`KHR_draco_mesh_compression`) | TKDEGLTF, Draco | **Tested**, read and write | |
| PLY | TKDEPLY | **Tested, write only** | 12 faces written |
| VRML | TKDEVRML | **Tested, write only** | a VRML file written |
| The data exchange wrapper `DE_Wrapper`, `.xbf` through TKDECascade | TKDE, TKDECascade | **Available, not verified** | |
| Every option of the STEP and IGES interfaces, large models, performance | | **Available, not verified** | |
| JT, Parasolid, ACIS, CATIA, other commercial formats | | **Not supported**: not part of the open source OCCT | |

### Documents: OCAF, XCAF, TObj

| Feature | Toolkits | Status | Evidence |
|---|---|---|---|
| OCAF binary documents | TKLCAF, TKCAF, TKBinL, TKBin, TKCDF | **Tested** | saved and opened |
| OCAF XML documents | TKXmlL, TKXml | **Partial** | saved and opened; the file stores a path of the computer (section 3) |
| XCAF documents, binary (`BinXCAF`), through the plugin resource | TKXCAF, TKBinXCAF | **Tested** | opened without `DefineFormat`; OCCT loaded `TKBinXCAF-cn802.dll` |
| XCAF documents, XML | TKXmlXCAF | **Available, not verified** | |
| Old standard format (`MDTV-Standard`) | TKStdL, TKStd | **Available, not verified** | |
| TObj | TKTObj, TKBinTObj, TKXmlTObj | **Available, not verified** | |
| Visualization attributes of documents | TKVCAF | **Available, not verified** | |

### Text and visualization

| Feature | Toolkits | Status | Evidence |
|---|---|---|---|
| Text as shapes, with FreeType | TKService, FreeType | **Tested** | "A8": 2 faces, 5 wires |
| OpenGL rendering (AIS, V3d) | TKService, TKV3d, TKOpenGl | **Tested** | a shaded box drawn in a hidden window and read back: 8,684 of 30,000 pixels painted |
| MeshVS: display of finite element meshes | TKMeshVS | **Tested** | a triangle drawn: 4,904 pixels |
| D3DHost: creation of the driver | TKD3DHost | **Tested** | driver created; `d3d9.dll` of Windows in the process |
| D3DHost in a real WPF application (`D3DImage`) | TKD3DHost | **Available, not verified** | |
| Predefined textures (`Graphic3d_NameOfTexture2D`) | TKService | **Partial** | folder found; the SGI `.rgb` images are **not decoded** without FreeImage |
| Textures from PNG, JPEG, BMP files (Windows WIC) | TKService | **Available, not verified** | |
| Rendering with the software OpenGL of Windows, remote desktop, virtual machines | | **Available, not verified** | |
| OpenGL ES, ANGLE, Direct3D 11 rendering | TKOpenGles | **Not included** | |
| Virtual reality views | OpenVR | **Not included** | |
| Video recording of a view | FFmpeg | **Not included** | |
| VTK bridge | TKIVtk | **Not included** | |
| Draw test console | TKDraw and others | **Not included** | |

### Platforms and toolchains

| | Status |
|---|---|
| Windows 11 x64 | **Tested** (the computer of the build, NVIDIA graphics; the same DLLs, in `8.0.2.1-preview.5`, also on a second computer with Intel graphics) |
| Windows Server 2022 x64 | **Tested** without graphics (the same DLLs, in `8.0.2.1-preview.5`) |
| Windows 10 x64, a clean Windows without development tools | **Available, not verified** |
| .NET 8 and .NET 10 projects with `PackageReference`, with and without `RuntimeIdentifier` `win-x64`, publish | **Tested** |
| A program compiled with an older SDK of the same line, run with this Runtime | **Tested** (the SDK of the first build of the project, never published) |
| MSVC v14x, `/MD`, C++20, Release, x64 | **Tested** |
| x86, ARM64, Linux, macOS; `/MT`, the Debug runtime, another compiler | **Not supported** (warning `CN0001` for .NET projects that target them) |
| Several OCCT distributions in one process: the DLLs | **Tested** (another OCCT loaded before, after and between) |
| Several OCCT distributions in one process: the resources | **Available, not verified** (section 3) |
| Several threads beyond the parallel triangulation | **Available, not verified** |

## 3. Resources

The packages contain the folder `resources-cn802`: the redistributable resource folders of OCCT, unchanged
except `StdResource/Plugin`.

| Folder | Used by | Status |
|---|---|---|
| `Textures` | predefined textures of `Graphic3d` | **Partial**: found; the SGI images are not decoded without FreeImage |
| `Shaders` | GLSL programs of TKOpenGl | **Tested** (also compiled into TKOpenGl: rendering works without the folder) |
| `StdResource` | OCAF formats and the document drivers (`Plugin`) | **Tested** (plugin) |
| `UnitsAPI` | unit systems of `UnitsAPI` | **Tested** |
| `XmlOcafResource` | XML schemas of OCAF documents | **Tested** (the schema path) |
| `XSTEPResource` | defaults of the IGES and STEP interfaces | **Available, not verified** (the tests use the defaults compiled into the code) |
| `SHMessage`, `XSMessage`, `TObj`, `BOPAlgo` | message texts | **Available, not verified** (also compiled into the DLLs) |

Not included: `DrawResources` (only for Draw, which is not built) and `XRResources` (only for OpenVR, which
is not built).

**A resource in the package does not mean that every feature that uses it works.** The predefined textures
of OCCT are SGI `.rgb` images; OCCT reads images through FreeImage or Windows WIC, and WIC has no SGI
reader. The textures are shipped because the folder is also where an application finds them if it adds an
image reader, and they are under OCCT's license.

How OCCT finds its resources (environment variables of the process, set before the first use of OCCT) is in
`README.md`, section "How OCCT finds its resources". Measured details:

- Without any variable, exactly the four resource checks fail, with OCCT's own messages
  (`CSF_MDTVTexturesDirectory and CASROOT are undefined`, `Resource_NoSuchResource: LENGTH`, document not
  saved, no schema location). With one folder removed, only its check fails.
- The texture folder is read once and cached in the `TKService` DLL.
- An XML OCAF document stores `<CSF_XmlOcafResource>/XmlOcaf.xsd`: the saved file contains a path of the
  computer that wrote it. A non-ASCII path is written one character reference per UTF-8 byte. If only
  `CASROOT` is set, OCCT sets `CSF_XmlOcafResource` itself, for the whole process.
- `StdResource/Plugin` names the suffixed libraries (`TKBin-cn802`), so OCCT loads the document drivers of
  this build, never those of another OCCT. The file ends with a comment line that says so.

**Several OCCT distributions in one process.** The DLLs are kept apart by the suffix. The environment is one
per process: two distributions read the same `CSF_*` and `CASROOT` variables, the first to set them wins, and
each caches its texture folder at its first call. A kit sets the variables only if they are not set yet.
**Not tested**: two OCCT distributions that both use resources in one process, in any order of
initialization, from several threads.

## 4. Libraries and optional dependencies

Principle: every OCCT toolkit that an application can use is shipped, unless it needs a large external
library or is a test tool. Completeness comes before package size.

| Module | Toolkits shipped |
|---|---|
| Foundation classes | TKernel, TKMath |
| Modelling data | TKG2d, TKG3d, TKGeomBase, TKBRep |
| Modelling algorithms | TKGeomAlgo, TKTopAlgo, TKPrim, TKBO, TKBool, TKHLR, TKHelix, TKFillet, TKOffset, TKFeat, TKMesh, TKXMesh, TKShHealing, TKExpress |
| Visualization | TKService, TKV3d, TKOpenGl, TKMeshVS, TKD3DHost |
| Application framework | TKCDF, TKLCAF, TKCAF, TKBinL, TKXmlL, TKBin, TKXml, TKStdL, TKStd, TKTObj, TKBinTObj, TKXmlTObj, TKVCAF |
| Data exchange | TKDE, TKXSBase, TKDESTEP, TKDEIGES, TKDESTL, TKDEVRML, TKDECascade, TKDEOBJ, TKDEGLTF, TKDEPLY, TKXCAF, TKXmlXCAF, TKBinXCAF, TKRWMesh |
| External | freetype (FreeType 2.15.0, DLL); Draco 1.5.9 (static, inside TKDEGLTF); RapidJSON (headers only, inside the data exchange toolkits) |

| Dependency | Gives | Decision | Reason | Reconsider when |
|---|---|---|---|---|
| FreeType | text, fonts | **included** | text in views and as shapes | |
| RapidJSON | glTF | **included** | header-only, MIT | |
| Draco | glTF mesh compression | **included**, static | small, Apache-2.0, no extra DLL | |
| OpenGL, Direct3D 9 | 3D view, WPF hosting | **included** | parts of Windows | |
| TBB | OCCT's parallel loops on Intel TBB | not included | OCCT's own thread pool works (parallel triangulation tested); one more DLL family | a measured speed-up on real workloads (meshing, booleans, CAE) |
| FreeImage | images: SGI, TIFF, EXR and others | not included | WIC reads the usual formats; its license (FIPL or GPL) needs a review; it changes the ABI macros (`HAVE_FREEIMAGE`) | an application needs the predefined textures or formats that WIC does not read |
| FFmpeg | video recording | not included | large; LGPL/GPL build choices need a review | an application records videos |
| OpenVR | VR views | not included | no use case | a VR use case; then `XRResources` too |
| VTK (TKIVtk) | OCCT shapes in VTK | not included | very large | a CAE view in VTK needs OCCT shapes directly |
| OpenGL ES, ANGLE (TKOpenGles) | OpenGL ES rendering | not included | desktop OpenGL covers Windows | a target without desktop OpenGL |
| Draw (TKDraw, TKTopTest, TKViewerTest, TKXSDRAW and others) | the Tcl/Tk test console | not included | a test tool, not a library for applications | a developer package for debugging; then `DrawResources` |
| Eigen | | not needed | not an option of these toolkits | |

Adding or removing a dependency changes the build and the `abiKey`, and needs a new validation; it is a
decision of the maintainer, not of a script.
