# Which OCCT did a process load?

CascadeNative is an independent software project maintained by HorsTheCode. This document is for the native library of
a kit built with the SDK.

Two DLLs of different versions can have the same name, the same size and the same date, and a program with a mixture of
them can start and even give correct results for a while. Three checks exist, each at its own moment:

| When | What | Cost |
|---|---|---|
| every build and publish of a .NET project | the build targets of the Runtime package compare the SHA-256 of each file with the package, correct the output, and keep a record beside the DLLs (`cascadenative-cn802.files.txt`) | part of the build |
| the first use of OCCT in a process | `cascadenative::check_runtime()` | about a millisecond |
| on demand: a support report, a diagnostic command, a test of an installer | `check_runtime(RuntimeLevel::strict)` | reads every file: 0.1 to 1.3 s measured |

## In a kit

The header `cascadenative/runtime_check.h` of the SDK is the whole feature. It adds no DLL to a program and does nothing
until it is called.

```cpp
#include <cascadenative/runtime_check.h>

// Once for each process, after the first OCCT library is loaded.
const cascadenative::RuntimeReport report = cascadenative::check_runtime();
if (!report.ok()) { fail(report.text()); }
```

| Rule | Why |
|---|---|
| Call it once, for example behind `std::call_once` in the initialisation of the kit | the loaded DLLs do not change afterwards |
| Never in a geometry function | it would cost more than most of them |
| Offer the strict level as an explicit function or option of the kit | it reads about 60 MB |
| Give `report.text()` to the user in the error | it names the files and what is wrong with them |
| Do not try to repair, load or replace a DLL | the build targets or the installer own the files |
| A report about another OCCT (`other_occt`) is information, not an error | another OCCT with other names may live in the process |

## What it checks

`loaded`: `TKernel` of this line is loaded and says the OCCT version of the SDK; every loaded library of the line comes
from one folder and has the size of the record; the record is of this line. `strict`: also the presence and the SHA-256
of every DLL and resource of the record.

The report has the OCCT version, the package version, the ABI line, the `abiKey`, the folder and the full path of every
loaded library. The `abiKey` is information: another key is not an incompatibility ([COMPATIBILITY.md](COMPATIBILITY.md)).

## What it does not check

- A stale file that no process loads: `strict` does not list the folder. The build targets remove a stale file only when it
  is in their record; a file from a package before `8.0.2.1-preview.3`, or that somebody copied, stays until a person
  deletes it.
- Whether a different file is wrong. A user may replace an OCCT library ([REPLACING-A-LIBRARY.md](REPLACING-A-LIBRARY.md)):
  `strict` then reports it, and the application should let the user continue.
- Files changed on purpose together with the record: it protects against mistakes, not against an attacker.
- An application that puts OCCT into one executable or renames files: without the record, the check says so.

`tests/runtime-check` is the program that tests it, with an old DLL, a missing DLL, a changed resource and DLLs from two
folders (step E7 of `scripts/validate.ps1`).
