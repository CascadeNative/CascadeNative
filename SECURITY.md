# Security

CascadeNative is an independent project maintained by HorsTheCode. It is not an official product of Open
CASCADE and does not imply affiliation with or endorsement by Open CASCADE.

## Reporting a problem

Send a private e-mail to **horsthecode@gmail.com** with "CascadeNative security" in the subject. Do not open
a [public issue](https://github.com/CascadeNative/CascadeNative/issues) for a security problem. Say which version (the `version` and `buildId` in
`cascadenative.manifest.json` of the package) and, if you can, how to reproduce the problem.

A problem in OCCT, FreeType, Draco or RapidJSON themselves belongs to their own projects; CascadeNative will
release a new revision with the fixed version of the component when one exists.

## What CascadeNative does to stay safe

- No secret, token, password, private key or recovery code is stored in the repository, in a script, in a
  package or in a log. A publication uses short-lived credentials (for example the trusted publishing of
  nuget.org with OpenID Connect) given by the publication pipeline, never a long-lived key in a file.
- Every source archive is checked with the SHA-512 of its vcpkg port; every shipped file has its SHA-256 in
  `cascadenative.manifest.json` and in the release record.
- The binaries contain no path of the build machine (checked in step E2) and the release files contain no
  private word of the build computer (checked by `scripts/publish-check.ps1`).
- A package is published only from a release folder that passed every validation step and that a person
  approved: [docs/RELEASING.md](docs/RELEASING.md).

## Supported versions

Only the newest revision of each supported ABI line receives fixes: [docs/SUPPORTED-VERSIONS.md](docs/SUPPORTED-VERSIONS.md).
