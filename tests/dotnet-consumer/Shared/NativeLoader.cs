// How a kit loads its own native library.
// First the folder of the assembly, then runtimes/win-x64/native under it. LoadLibraryExW searches only the
// folder of the DLL and the safe system folders, never PATH. Its dependencies, the *-cn<line>.dll files of the
// Runtime package, are found beside it.
using System;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;

namespace CnTest;

internal static class NativeLoader
{
    private const uint SearchDllLoadDir = 0x100;
    private const uint SearchDefaultDirs = 0x1000;

    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadLibraryExW(string path, IntPtr file, uint flags);

    public static void Register(Assembly assembly, string library, string suffix) =>
        NativeLibrary.SetDllImportResolver(assembly, (name, owner, _) => name == library ? Load(owner, library, suffix) : IntPtr.Zero);

    private static IntPtr Load(Assembly owner, string library, string suffix)
    {
        string folder = Path.GetDirectoryName(owner.Location) ?? AppContext.BaseDirectory;
        foreach (string candidate in new[] { Path.Combine(folder, library + ".dll"), Path.Combine(folder, "runtimes", "win-x64", "native", library + ".dll") })
        {
            if (!File.Exists(candidate)) continue;
            IntPtr handle = LoadLibraryExW(candidate, IntPtr.Zero, SearchDllLoadDir | SearchDefaultDirs);
            if (handle != IntPtr.Zero) return handle;
            int error = Marshal.GetLastWin32Error();
            throw new DllNotFoundException(
                $"{library}.dll could not be loaded from {candidate}: Windows error {error}. It needs the OCCT of CascadeNative, " +
                $"ABI line {suffix}: TKernel{suffix}.dll and the other *{suffix}.dll files beside it.");
        }
        throw new DllNotFoundException($"{library}.dll is not beside {owner.GetName().Name}. It needs the OCCT of CascadeNative, ABI line {suffix}.");
    }
}
