# Adding an OCCT version

CascadeNative is an independent software project maintained by HorsTheCode. A new OCCT version is a new
configuration folder. The existing configurations are never changed for it, so their releases can always be
rebuilt. The way was tested with versions that do not exist (`tests/new-version.ps1`); a real second version was not
built yet.

## Steps

1. **Make the configuration.** Take the SHA-512 of the archive of the new tag, then:

   ```powershell
   .\scripts\new-config.ps1 -Occt 8.0.3 -Sha512 <128 hexadecimal digits>
   ```

   It writes `configs/occt-8.0.3` and `packaging/features/occt-8.0.3.md` and changes nothing else. The version, tag, line
   (`cn803`), suffix of the DLLs, name of the FreeType DLL and date are set in every file; a configuration where they
   disagree is refused by every script. The abiKey, baselines, ABI exceptions, header exceptions and tested features are not
   copied: they are measurements of one version.
2. **Compare OCCT** with the version before: CMake options, toolkits, resources, dependencies. Change the port,
   `build-request.txt` (what the port asks for: `tests\self-test.ps1 -Config occt-8.0.3` compares both) and, in `config.json`,
   the libraries, `notBuilt`, `resources` and `sdk.extraHeaders`. Explain each new decision in the `README.md` of the port.
3. **Dependencies and vcpkg**: the overrides of FreeType, Draco and RapidJSON in `vcpkg.json`, and one vcpkg commit in
   `vcpkg-configuration.json` and `config.json` whose ports have exactly these versions. Two configurations may need two
   vcpkg clones, one at each commit.
4. **Toolchain**: another MSVC toolset or Windows SDK is written in the triplet and `config.json` of the new configuration
   only. Keep the trimming block of the triplet.
5. **Notices of others**: `tests\origin-check.ps1 -Config occt-8.0.3 -Vcpkg <vcpkg> -Work <new folder>` reads the archives of
   that version. Each unknown notice needs an entry in `packaging/licenses/components.json`; an entry for code that only
   some versions have gets `"configs": ["occt-8.0.3"]`.
6. **Build and validate**: `scripts\validate.ps1 -Config occt-8.0.3 -Rebuild -Step E0,E1,E2 -Vcpkg <vcpkg>`. E0 downloads
   the source archives if they are not there. The first E2 stops at the abiKey, below.
7. **Headers**: `tests\sdk-check.ps1 -Check Headers -Update` writes `header-exceptions.txt`; review every line. A file that OCCT
   forgot to install belongs to `sdk.extraHeaders` of `config.json`, not to the exceptions.
8. **All steps**, from E0, without `-Rebuild`: `-Step All -Release 8.0.3.1-preview.1 -Previous <packages of the line
   before>`. `-Original` of E4 may be an OCCT 8.x of another version.
9. **Features**: write in `packaging/features/occt-8.0.3.md` what the tests of this build measured. Until then every status is
   "Available, not verified". `pack.ps1` refuses to pack when a library or resource folder is missing there.
10. **Release** by [RELEASING.md](RELEASING.md); the new line starts at revision 1. Validate the other lines again only for
    their own next release.

## The abiKey of a new line

| When | `abiKey` in `config.json` | What the scripts do |
|---|---|---|
| new configuration | empty | everything works up to E2 |
| first complete build | empty | E2 writes the manifest and all its evidence, then stops with the key it computed. Nothing can be packed |
| a person reviews the inputs of the key (`abi` in `E2-manifest.json`: source, headers, compiler, macros) and the names in `E2-names.txt` | the key is written | start again with E0; OCCT is not compiled again, because the key is no input of its build |
| every later build | frozen | E2 stops when the key is another one: [COMPATIBILITY.md](COMPATIBILITY.md) says what to compare |
| before the first release of the line | frozen | E6 has no predecessor of the line: `NOT APPLICABLE`. The migration test starts from the line before |
| every later release | frozen | every published version of the line must be given with `-Previous`, or the validation refuses to start |

## Several lines in one application

Two configurations give two ABI lines with different file names (`TKernel-cn802.dll`,
`TKernel-cn803.dll`). Their DLLs can be in one process. Their resources are in different folders
(`resources-cn802`, `resources-cn803`), but OCCT reads the location of its resources from process-wide
environment variables: see [packaging/features/occt-8.0.2.md](../packaging/features/occt-8.0.2.md),
section "Resources".
