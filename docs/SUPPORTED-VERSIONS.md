# Supported versions

CascadeNative is an independent software project maintained by HorsTheCode.

## Configurations

| Configuration | OCCT | ABI line | Suffix | Versions | Status |
|---|---|---|---|---|---|
| `occt-8.0.2` | 8.0.2 (tag `V8_0_2`) | `cn802` | `-cn802` | `8.0.2.1` to `8.0.2.99` | active; first preview `8.0.2.1-preview.5` published 2026-12-26; newest `8.0.2.1-preview.6` ([CHANGELOG](../CHANGELOG.md)) |

`scripts\list.ps1` prints the configurations from `configs/`. A configuration is never changed in place for
another OCCT version: a new version is a new folder ([ADDING-OCCT-VERSION.md](ADDING-OCCT-VERSION.md)).

## Tools of `occt-8.0.2`

| Tool | Version |
|---|---|
| MSVC toolset | 14.52.37025 (v145), `cl` 19.52.37032 |
| Windows SDK | 10.0.26100.0 |
| vcpkg | commit `e2ed80c4ecc681bdce3db921466e766f11af053a`, tool 2026-11-30 |
| CMake, Ninja | those of vcpkg: 4.4.5, 1.13.2 |
| .NET SDK (tests only) | 10.0, with the .NET 8 and .NET 10 runtimes |

## Applications

| | Supported |
|---|---|
| Operating system | Windows 10 and 11, x64 (tested on Windows 11 x64; without graphics also on Windows Server 2022) |
| Process | x64 only. .NET AnyCPU programs run as x64 on x64 Windows; x86 and ARM64 get warning CN0001 |
| Visual C++ runtime | v14 Redistributable x64, 14.52 or newer, installed or deployed with the application |
| .NET | any version that supports NuGet `PackageReference` and `buildTransitive` (tested: .NET 8, .NET 10) |
| C++ | MSVC v145, `/MD`, C++20: Release, RelWithDebInfo and MinSizeRel. A Debug build only with `/MD` and `_ITERATOR_DEBUG_LEVEL=0`. `/MDd`, `/MT` and `/MTd` are refused when compiling. Another compiler is not supported |

## Support

Only the newest revision of each active line gets fixes. A line ends when no supported kit uses it; the end
is announced one release before in the [CHANGELOG](../CHANGELOG.md).
