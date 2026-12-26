# Contributing

CascadeNative is an independent software project maintained by HorsTheCode. It is small on purpose: build
OCCT, check it, pack it. Changes that keep it small are welcome: open an [issue](https://github.com/CascadeNative/CascadeNative/issues) first.

The public repository is written by `scripts/update-public.ps1` from the repository where the project is developed. A pull
request is therefore applied there and comes back with the next update; its author is named in the commit.

## Rules

- **Simple.** No new framework, no loader, no service. The scripts are plain PowerShell 5.1.
- **No machine path, no global setting, no manual step.** Every path comes from a parameter or from the
  folder of the script. Nothing changes the user's or the computer's settings; variables are set for one
  process only. `tests/self-test.ps1` checks this.
- **Pinned tools.** The MSVC toolset, the Windows SDK, the vcpkg commit and the OCCT version of a
  configuration are written in `configs/<name>`. A change of one of them is a new revision or a new
  configuration ([docs/VERSIONING.md](docs/VERSIONING.md)), never a silent update.
- **Evidence.** A change of the build passes `scripts/validate.ps1 -Step All`. The evidence of earlier runs is
  kept, never deleted.
- **Languages.** Public documents in clear English; code, comments, messages and tests in English.
- **Identity.** Authors, publisher and maintainer are HorsTheCode. No other personal data in a
  file, a package or a commit. The copyright notices of third parties are never changed.

## Before a pull request

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\self-test.ps1
```

It runs in a few minutes and needs no OCCT build. A change of `configs/` also needs a full validation run
on a Windows x64 computer with the pinned tools.

## License of contributions

A contribution to the files of CascadeNative is accepted under the MIT license of [LICENSE](LICENSE).
