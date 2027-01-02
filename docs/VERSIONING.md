# Versioning

CascadeNative is an independent software project maintained by HorsTheCode.

## The version number

```
8.0.2.1-preview.6
│ │ │ │ └──────── label: none (stable), -rc.N or -preview.N
│ │ │ └────────── revision of CascadeNative for this OCCT version
└─┴─┴──────────── the OCCT version, unchanged
```

| Revisions | ABI line | DLL suffix | A kit writes |
|---|---|---|---|
| `8.0.2.1` to `8.0.2.99` | `cn802` | `-cn802` | `[8.0.2.N, 8.0.2.100)` |
| `8.0.2.101` to `8.0.2.199` (only if ever needed) | `cn802b` | `-cn802b` | `[8.0.2.N, 8.0.2.200)` |
| `8.0.3.1` to `8.0.3.99` | `cn803` | `-cn803` | `[8.0.3.N, 8.0.3.100)` |

The Runtime and the SDK of one build always have the same version. While only previews exist, a kit writes the preview
as the minimum, `[8.0.2.1-preview.6, 8.0.2.100)`: `[8.0.2.1, ...)` leaves the previews of `8.0.2.1` out.

## What changes the version

| Change | New version | Suffix | Kits |
|---|---|---|---|
| packaging, documents, resources, a fix that changes no ABI input | next revision | same | nothing to do |
| any other change of the build that passes every point of "When a new revision keeps its line" in [COMPATIBILITY.md](COMPATIBILITY.md), for example a new library with new headers | next revision | same | nothing to do |
| a change that fails one of these points | next hundred, a new line | **new** | rebuild |
| a new OCCT version | a new configuration | **new** | rebuild |

Another `abiKey` alone decides nothing: it says that the checks are needed. An `abiKey` is never set by hand to
make two builds look the same.

## Labels and their order

| Label | Meaning | Published to |
|---|---|---|
| `-preview.N` | complete, validated, for early users; may still change | nuget.org, after approval |
| `-rc.N` | release candidate: no known blocking problem; only fixes follow | nuget.org, after approval |
| none | stable | nuget.org, after approval |

A version goes preview → stable, or preview → rc → stable: a release candidate is possible, not required. Each step is a new build only when something changed; otherwise the
same binaries are packed again with the new version. The packages are then new files: they need the whole validation
from E0 (no compilation), because the version is part of the time stamps, the documents and the list of the files.

Labels that are **never** published, and that `scripts/publish-check.ps1` refuses:

| Label or ID | What it is |
|---|---|
| `-test` | the packages with a fake version that `scripts/validate.ps1` makes to test NuGet behaviour |
| `-m1` | the packages of the first build of the project |
| `CnTest.*` | the test kits KitA, KitB and KitC |
| any other label | experiments |

The fake second ABI line of the tests (`cn999`, `9.9.9.1-test`) exists only in the test folders.

## Deprecation and rollback

- A published version is never deleted and never replaced: nuget.org does not allow it, and kits depend on
  it. A bad version is **unlisted** and **deprecated** on nuget.org with a message that names the version
  to use, and a fixed revision is published.
- Rollback for a kit: its range `[8.0.2.N, 8.0.2.100)` lets an application pin any earlier revision of the
  line with a direct `PackageReference`.
- An ABI line is supported while a published kit uses it. Its end is announced in
  [SUPPORTED-VERSIONS.md](SUPPORTED-VERSIONS.md) and in [CHANGELOG.md](../CHANGELOG.md) at least one
  release before.
