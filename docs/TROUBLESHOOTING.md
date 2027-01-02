# Troubleshooting

CascadeNative is an independent software project maintained by HorsTheCode. Something else, or a defect:
<https://github.com/CascadeNative/CascadeNative/issues>. A security problem: [SECURITY.md](../SECURITY.md).

## Using the packages

| Symptom | Cause | What to do |
|---|---|---|
| Warning `CN0001` | the project builds for x86, ARM64 or another RID than `win-x64` | build for x64 (`<PlatformTarget>x64</PlatformTarget>` or `-r win-x64`); AnyCPU is fine on x64 Windows |
| A kit fails to load, error 126 | a DLL is missing: the OCCT DLLs are not beside the program, or the Visual C++ runtime is missing or older than 14.52 | check the output for `TKernel-cn802.dll`; install the Visual C++ v14 Redistributable (x64) |
| A kit fails to load, error 193 | a 32-bit process | see `CN0001` |
| Warning `CN0002` | a file of an earlier version in the output was changed by somebody after the package put it there, so it was not deleted | decide yourself: delete it, or keep it |
| Error `CN0003` | the package in the NuGet cache does not have the files of its own list | delete that version from the NuGet cache and restore |
| Warning `CN0004` | two projects with two versions of the Runtime package write into one output or publish folder; the last one wins | use one version, or one folder for each. The first build of a project gives only a message: look for "files corrected" in the log |
| Warning `CN0005` | another package has a native DLL of the same name | remove one of the packages; two packages must not have the same DLL names |
| Warning `CN0006` | a file of the referenced version was changed or deleted in the output, and was put back. With `8.0.2.1-preview.5`, also a parallel build of a solution | use `8.0.2.1-preview.6` or newer. Otherwise nothing, or find out who changed it. A library that you replaced on purpose: [REPLACING-A-LIBRARY.md](REPLACING-A-LIBRARY.md) |
| Error `CN0007`, or `MSB3061`, `MSB3954`, `MSB3021` on a file of OCCT | a program that uses the file is running, or two processes build into one folder at the same time. The second is not supported, and the folder can be incomplete. With `8.0.2.1-preview.5`, also a parallel build of a solution | use `8.0.2.1-preview.6` or newer; close the program, then build once more, one process only |
| The OCCT library that I built is gone after a build | the build targets put the file of the package back | [REPLACING-A-LIBRARY.md](REPLACING-A-LIBRARY.md) |
| Old `*-cn802.dll` files that no version has | they are not in the record beside the DLLs, so they are never deleted: from a package before `8.0.2.1-preview.3`, or copied by somebody | empty the folder once and build again |
| Strange results or a crash after a change of the version, with a package before `8.0.2.1-preview.3` | those packages could leave old DLLs of the same size in the output | delete `bin`, `obj` and your own publish folders once and build again; newer packages correct this themselves. Going **back** to such a package needs the same |
| Is the right OCCT loaded? | | [RUNTIME-DIAGNOSTICS.md](RUNTIME-DIAGNOSTICS.md) |
| Compiler error of `cascadenative/abi_check.h` | `/MDd`, `/MT` or another iterator level | [SUPPORTED-VERSIONS.md](SUPPORTED-VERSIONS.md), "Applications" |
| `NU1107` between two kits | two kits of two ABI lines | use kits of the same line |
| `Standard_Failure: CSF_MDTVTexturesDirectory and CASROOT are undefined` | a predefined texture was used and the variable is not set | set the variables before the first use of OCCT: `README.md` of the package, "How OCCT finds its resources" |
| `Resource_NoSuchResource: LENGTH` from `UnitsAPI::CurrentUnit` | `CSF_CurrentUnitsDefaults` / `CSF_MDTVCurrentUnitsDefaults` not set | same |
| Saving a document fails, `Could not found the resource definition: BinOcaf.StoragePlugin` | the format is not defined in the application and `CSF_StandardDefaults` / `CSF_PluginDefaults` are not set | call `BinDrivers::DefineFormat` (and the others), or set the variables |
| A texture is found but not drawn | the predefined textures are SGI `.rgb` files; OCCT reads images through Windows (WIC) without FreeImage | use PNG, JPEG or BMP textures |
| `resources-cn802` missing in the output | `CascadeNativeCopyResources` is `false`, or the project does not build for win-x64 | remove the property, or build for win-x64 |
| An XML document names a path of the computer | OCCT writes `xsi:schemaLocation` with the folder of `CSF_XmlOcafResource` | expected, a behaviour of OCCT; see `SUPPORTED-FEATURES.md` of the package, section "Resources" |

## Building

| Symptom | Cause | What to do |
|---|---|---|
| E0: another MSVC toolset or Windows SDK | the pinned tools are not installed | install the exact versions of [SUPPORTED-VERSIONS.md](SUPPORTED-VERSIONS.md); the scripts never use other ones |
| E0: the plan of vcpkg differs | the vcpkg clone is not at the pinned commit, or a dependency changed | `git -C <vcpkg> checkout <commit>` |
| `needs E<n>, and E<n> is: FAILED` | a step starts only after the previous one passed | read `evidence\E<n>-result.txt` and the log it names |
| `the build files changed after E<n> passed` | `configs/<name>` changed | start again with E0 |
| The triplet refuses a folder with a space | `/d1trimfile` cannot take a quoted path in `_CL_` | use a build folder without a space (`-BuildTrees`) |
| E2: `its abiKey is not frozen` | the first build of a new line | [ADDING-OCCT-VERSION.md](ADDING-OCCT-VERSION.md), "The abiKey of a new line" |
| `the port freetype of the vcpkg clone is ...` | the vcpkg commit has another version of a dependency than `vcpkg.json` asks for | choose a commit whose ports have the pinned versions |
| E1 or E2: a package is not in the cache | OCCT is compiled only when asked | `-Rebuild`, or the `-Out` folder of the build that has the cache |
| E2: `nothing says how it was compiled` | the binaries come from the cache of another run | `-BuildFacts`, the evidence folder of the run that compiled them |
| E8: `a file of the project changed after E<n> passed` | the acceptance is for one state of the project | commit first, then all steps from E0 |
| E2: `A4 imports ... new:` | a DLL imports something new | if planned, add it to `baselines.<name>.addedImports` of `config.json`, with the reason |
| `dumpbin` is not found | the MSVC environment is not open | the scripts open it themselves through `scripts/enter-msvc.ps1`; check that the pinned toolset is installed |
