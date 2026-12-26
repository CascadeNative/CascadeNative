# Releases

One folder per version: `releases/<version>/release.json`, the record that `scripts/validate.ps1` step E8
writes into the release folder, copied here.

| `status` | Meaning |
|---|---|
| `candidate` | validated, not approved: `scripts/publish-check.ps1` refuses it |
| `superseded` | a candidate replaced by a later candidate before any approval; `supersededBy` names it. Never published |
| `approved` | the maintainer read the packages and approved these exact files (SHA-256); set by a commit of the maintainer only |
| `published` | on nuget.org, with the sources archive at the same place |
| `deprecated` | unlisted and deprecated on nuget.org; the record says which version to use |

A record is never deleted. [docs/RELEASING.md](../docs/RELEASING.md) describes the procedure.
