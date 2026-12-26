// A fake kit: its own native library, cn-kit-a.dll, and the Runtime package as a NuGet dependency.
using System;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;

namespace CnTest;

public static class KitA
{
    public const string Suffix = CnValues.Suffix;
    private const string Library = "cn-kit-a";

    [ModuleInitializer]
    internal static void Initialize() => NativeLoader.Register(typeof(KitA).Assembly, Library, Suffix);

    [DllImport(Library)] private static extern IntPtr cn_kit_a_version();
    [DllImport(Library)] private static extern IntPtr cn_kit_a_error();
    [DllImport(Library)] private static extern double cn_kit_a_fillet_volume(out double expected);
    [DllImport(Library)] private static extern IntPtr cn_kit_a_make_box(double x, double y, double z);
    [DllImport(Library)] private static extern double cn_kit_a_volume(IntPtr shape);
    [DllImport(Library)] private static extern void cn_kit_a_free(IntPtr shape);
    [DllImport(Library)] private static extern int cn_kit_a_live_shapes();
    [DllImport(Library)] private static extern IntPtr cn_kit_a_tkernel();

    public static string Version() => Marshal.PtrToStringUTF8(cn_kit_a_version()) ?? "";

    public static double FilletVolume(out double expected)
    {
        double volume = cn_kit_a_fillet_volume(out expected);
        if (volume < 0) throw new InvalidOperationException(Marshal.PtrToStringUTF8(cn_kit_a_error()));
        return volume;
    }

    /// <summary>A shape of A. Another kit may read it through <see cref="Pointer"/>; A frees it.</summary>
    public sealed class Shape : IDisposable
    {
        public IntPtr Pointer { get; private set; }
        internal Shape(IntPtr pointer) => Pointer = pointer;
        public double Volume => cn_kit_a_volume(Pointer);
        public void Dispose()
        {
            cn_kit_a_free(Pointer);
            Pointer = IntPtr.Zero;
        }
    }

    public static Shape MakeBox(double x, double y, double z)
    {
        IntPtr pointer = cn_kit_a_make_box(x, y, z);
        if (pointer == IntPtr.Zero) throw new InvalidOperationException(Marshal.PtrToStringUTF8(cn_kit_a_error()));
        return new Shape(pointer);
    }

    public static int LiveShapes() => cn_kit_a_live_shapes();

    public static IntPtr TKernel() => cn_kit_a_tkernel();
}
