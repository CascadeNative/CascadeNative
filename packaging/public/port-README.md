# opencascade overlay port (CascadeNative)

This port builds **Open CASCADE Technology 8.0.2** exactly as CascadeNative ships it, for the configuration `configs/occt-8.0.2`. It replaces the `opencascade` port of the vcpkg registry, which vcpkg does only when this folder is listed in `overlay-ports` (`vcpkg-configuration.json` of the configuration).

What the port asks for (source, options, toolkits, no patch) is recorded in `build-request.txt` of the configuration; `tests/self-test.ps1` fails if the port asks for anything else.

## Why not another port

| Port | Version | Why it cannot be used |
|---|---|---|
| vcpkg registry `ports/opencascade` | 8.0.1 | Leaves `BUILD_RELEASE_DISABLE_EXCEPTIONS` at OCCT's default `ON`, so Release defines `No_Exception`; C++17; all modules built |
| OCCT `adm/vcpkg/ports/opencascade` | 8.0.0 | Same exception problem; Tcl on by default |

With `No_Exception`, OCCT drops its range and null checks in Release: bad input crashes the process instead of raising `Standard_Failure`.

## Source

| Item | Value |
|---|---|
| Repository | `Open-Cascade-SAS/OCCT` on GitHub |
| Tag | `V8_0_2` |
| SHA512 of the tag archive | in `portfile.cmake` |

## Options

Every option is explicit, so a change of an OCCT default never changes this build silently. Three rules matter most:

- `BUILD_RELEASE_DISABLE_EXCEPTIONS=OFF`. **Never change it.** It keeps `Standard_Failure` and OCCT's checks in Release.
- `BUILD_LIBRARY_TYPE=Shared`. LGPL-2.1: users must be able to replace the OCCT libraries. The port refuses a static triplet.
- `BUILD_SHARED_LIBRARY_NAME_POSTFIX=-cn802` is the name of the ABI line. The rules of the line: `docs/COMPATIBILITY.md`.

`BUILD_ADDITIONAL_TOOLKITS` is separated by spaces, because OCCT reads it with `separate_arguments()`. OCCT adds `TKService` and `TKV3d` itself. The result is 52 OCCT libraries.

The FreeType DLL gets its suffix from the triplet, not from this port: `freetype-name.cmake` of the configuration. The triplet also links Draco statically and removes the build paths from the binaries (`/d1trimfile`, `/PDBALTPATH`, `/Brepro`).

## Post-install fix

`OpenCASCADEConfig.cmake` keeps a branch for use from OCCT's build tree, with absolute paths of the build machine. The installed file never takes it (`if (TRUE)`), but the paths make the file differ between machines and trigger vcpkg's absolute-path check, so `portfile.cmake` replaces them with inert markers.

## Patches

**None.** A patch would need its own configuration review: `docs/ADDING-OCCT-VERSION.md`.

## This README is a build input

vcpkg hashes every file of this folder into the package ABI, this README included. Editing any of them rebuilds OCCT, so group such changes. All files here use LF line endings, for the same reason.
