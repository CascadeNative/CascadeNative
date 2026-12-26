# Supported features

CascadeNative is an independent project. It is not an official product of Open CASCADE and does not imply
affiliation with or endorsement by Open CASCADE.

What each configuration supports, and what was tested, is written once per configuration, and the same file
is in both packages as `SUPPORTED-FEATURES.md`:

| Configuration | ABI line | Document |
|---|---|---|
| `occt-8.0.2` | `cn802` | [packaging/features/occt-8.0.2.md](../packaging/features/occt-8.0.2.md) |

Each package also has `PACKAGE-CONTENTS.md`, generated from the build: every DLL, import library, header
count, CMake file and resource file, the measured imports, the resources also compiled into the DLLs, what is
excluded, and the sizes. How the documents are made and checked: [RELEASING.md](RELEASING.md), "The documents
of a package".
