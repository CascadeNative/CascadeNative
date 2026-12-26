# Using your own build of an OCCT library

CascadeNative is an independent software project maintained by HorsTheCode. OCCT is under the LGPL-2.1: you may change an
OCCT library and use the changed one with any program that uses these packages. Every OCCT library is a separate DLL
for that reason. This page was tried from the sources file alone; it is technical help, not legal advice.

## 1. Build it

Unpack `cascadenative-<version>-sources.zip` and, from its folder `archives`, the OCCT source. Change it. In a developer
prompt of MSVC (the toolset of `docs/SUPPORTED-VERSIONS.md`), with CMake and Ninja, for example only `TKernel`:

```powershell
cmake -S <OCCT source> -B b -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_LIBRARY_TYPE=Shared -DBUILD_CPP_STANDARD=C++20 `
  -DBUILD_SHARED_LIBRARY_NAME_POSTFIX=-cn802 -DUSE_MMGR_TYPE=NATIVE -DBUILD_RELEASE_DISABLE_EXCEPTIONS=OFF -DBUILD_USE_PCH=OFF `
  -DBUILD_MODULE_FoundationClasses=OFF -DBUILD_MODULE_ModelingData=OFF -DBUILD_MODULE_ModelingAlgorithms=OFF `
  -DBUILD_MODULE_Visualization=OFF -DBUILD_MODULE_ApplicationFramework=OFF -DBUILD_MODULE_DataExchange=OFF -DBUILD_MODULE_Draw=OFF `
  -DBUILD_ADDITIONAL_TOOLKITS=TKernel -DUSE_FREETYPE=OFF -DUSE_TK=OFF -DUSE_OPENGL=OFF -DBUILD_RESOURCES=OFF -DINSTALL_DIR_LAYOUT=Vcpkg
cmake --build b --target TKernel
```

The suffix `-cn802` is that of the package; without it the DLL has another name and is never loaded. The complete list of
options, needed for libraries that use FreeType, RapidJSON or Draco, is
`configs/<configuration>/ports/opencascade/portfile.cmake`; `scripts/validate.ps1 -Rebuild` builds everything with it. Keep
the public headers and exports compatible, or build all the libraries that use the changed one.

## 2. Put it in place

| You have | Do |
|---|---|
| an installed or published application | close it and copy your DLL over the one of the same name. Nothing of these packages runs at run time, so the file stays |
| a .NET project that references the Runtime package | copy it **after** each build and publish, with the targets below. Without them the next build or publish puts the file of the package back |

```xml
<Target Name="MyOcctLibrary" AfterTargets="Build">
  <Copy SourceFiles="my\TKernel-cn802.dll" DestinationFolder="$(OutDir)" />
</Target>
<Target Name="MyPublishedOcctLibrary" AfterTargets="Publish">
  <Copy SourceFiles="my\TKernel-cn802.dll" DestinationFolder="$(PublishDir)" />
</Target>
```

(With `RuntimeIdentifier` `win-x64`. Without it, the DLLs are in the folder `runtimes\win-x64\native` of the output.)

The build targets keep the output exactly equal to the referenced package, because a mixture of versions is dangerous.
They cannot know that a file was replaced on purpose. **They put it back, usually without a message**: .NET itself copies the
package file again when the size or the time differs; only a file that looks the same to .NET gives warning `CN0006`.

## 3. What the diagnostics say

`check_runtime(RuntimeLevel::strict)` reports the changed file: "another SHA-256 than in the record". That is true and is
no technical block; the quick check complains only when the size is another one. An application that calls these checks
should let its user continue with a replaced library.

Measured with `8.0.2.1-preview.3`: `TKernel` changed and compiled alone, all 1,619 exports still there, 30 of 30 functional
checks passed with it, and both ways of step 2 kept it.
