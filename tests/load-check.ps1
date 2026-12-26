<#
.SYNOPSIS
    Loads every DLL of a folder in a new process, one process for each DLL, without PATH and without C++.

.DESCRIPTION
    Fails if a DLL does not load, if a process uses an OCCT or FreeType module of another folder, or if
    TKernel does not report the expected OCCT version. "It loads" does not prove that the names are right:
    TKernel and FreeType load under any file name. scripts/verify.ps1 checks the names.
    Exit code 0: no problem; 1: at least one.

.EXAMPLE
    .\tests\load-check.ps1 -Bin <sdk>\bin -Suffix '-cn802' -Version 8.0.2
#>
param(
    [Parameter(Mandatory = $true)][string]$Bin,
    [string]$Suffix = '',
    [string]$Version,
    [string]$Loader,   # internal: the helper assembly, for the child process
    [string]$One       # internal: the DLL that the child process loads
)
$ErrorActionPreference = 'Stop'

if ($One) {
    Add-Type -LiteralPath $Loader
    $path = Join-Path $Bin $One
    $code = [CascadeNativeLoader]::Load($path)
    if ($code -ne 0) { "FAILED $One : error $code, $((New-Object ComponentModel.Win32Exception $code).Message)"; exit 1 }
    if ($Version -and $One -eq "TKernel$Suffix.dll") {
        $found = [CascadeNativeLoader]::OcctVersion($path)
        if ($found -eq $Version) { "VERSION $found" } else { "FAILED $One : OCCT version '$found', expected $Version" }
    }
    foreach ($module in (Get-Process -Id $PID).Modules) {
        if ($module.ModuleName -match '^(TK|freetype)' -and (Split-Path $module.FileName) -ne $Bin) {
            "FAILED $One : uses $($module.FileName)"
        }
    }
    exit 0
}

$Bin = (Resolve-Path -LiteralPath $Bin).ProviderPath
$files = @(Get-ChildItem -LiteralPath $Bin -Filter *.dll)
if ($files.Count -eq 0) { throw "No DLL in $Bin." }

# Compiled once, not in every child process.
$Loader = Join-Path ([IO.Path]::GetTempPath()) "cascadenative-loader-$PID.dll"
Add-Type -OutputAssembly $Loader -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class CascadeNativeLoader
{
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr LoadLibraryExW(string path, IntPtr reserved, uint flags);
    [DllImport("kernel32", CharSet = CharSet.Ansi, SetLastError = true)]
    static extern IntPtr GetProcAddress(IntPtr module, string name);
    [DllImport("kernel32")]
    static extern uint SetErrorMode(uint mode);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    delegate IntPtr Text();

    // LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS: the folder of the DLL and the
    // safe system folders. Never PATH.
    static IntPtr Open(string path) { return LoadLibraryExW(path, IntPtr.Zero, 0x1100); }

    public static int Load(string path)
    {
        SetErrorMode(0x8003);   // no dialog box
        return Open(path) == IntPtr.Zero ? Marshal.GetLastWin32Error() : 0;
    }

    public static string OcctVersion(string path)
    {
        IntPtr function = GetProcAddress(Open(path), "OCCT_Version_String_Complete");
        if (function == IntPtr.Zero) return "";
        return Marshal.PtrToStringAnsi(((Text)Marshal.GetDelegateForFunctionPointer(function, typeof(Text)))());
    }
}
'@

$engine = (Get-Process -Id $PID).Path
$savedPath = $env:PATH
try {
    $env:PATH = "$env:SystemRoot\System32"
    $output = @(foreach ($file in $files) {
        # "-Suffix:-cn802": as two arguments, PowerShell takes -cn802 for the name of a parameter.
        $arguments = '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Bin', $Bin, '-One', $file.Name, '-Loader', $Loader
        if ($Suffix) { $arguments += "-Suffix:$Suffix" }
        if ($Version) { $arguments += "-Version:$Version" }
        & $engine @arguments
        if ($LASTEXITCODE -gt 1 -or $LASTEXITCODE -lt 0) { "FAILED $($file.Name) : the process ended with $LASTEXITCODE" }
    })
}
finally {
    $env:PATH = $savedPath
    Remove-Item -LiteralPath $Loader -ErrorAction SilentlyContinue
}

$problems = @($output | Where-Object { $_ -like 'FAILED *' })
if ($Version -and -not $problems -and -not ($output -like 'VERSION *')) { $problems += "FAILED no TKernel$Suffix.dll in $Bin" }
$output | Where-Object { $_ -like 'VERSION *' }
"$($files.Count) DLLs, each in its own process, $($problems.Count) problems"
$problems
exit [int]($problems.Count -gt 0)
