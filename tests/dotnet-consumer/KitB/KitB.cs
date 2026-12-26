// A second fake kit: text with FreeType, mesh, the OpenGL driver. It reads shapes of KitA.
using System;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;

namespace CnTest;

public static class KitB
{
    public const string Suffix = CnValues.Suffix;
    private const string Library = "cn-kit-b";

    [ModuleInitializer]
    internal static void Initialize() => NativeLoader.Register(typeof(KitB).Assembly, Library, Suffix);

    [DllImport(Library)] private static extern IntPtr cn_kit_b_version();
    [DllImport(Library)] private static extern IntPtr cn_kit_b_error();
    [DllImport(Library)] private static extern int cn_kit_b_text([MarshalAs(UnmanagedType.LPUTF8Str)] string folder, out int faces, out int wires);
    [DllImport(Library)] private static extern int cn_kit_b_mesh_triangles(IntPtr shape);
    [DllImport(Library)] private static extern int cn_kit_b_opengl();
    [DllImport(Library)] private static extern IntPtr cn_kit_b_tkernel();

    public static string Version() => Marshal.PtrToStringUTF8(cn_kit_b_version()) ?? "";

    public static (int Faces, int Wires) Text(string folder)
    {
        if (cn_kit_b_text(folder, out int faces, out int wires) != 1) throw new InvalidOperationException(Marshal.PtrToStringUTF8(cn_kit_b_error()));
        return (faces, wires);
    }

    /// <summary>Meshes a shape that another kit made, for example <c>KitA.Shape.Pointer</c>.</summary>
    public static int MeshTriangles(IntPtr shape)
    {
        int count = cn_kit_b_mesh_triangles(shape);
        if (count < 0) throw new InvalidOperationException(Marshal.PtrToStringUTF8(cn_kit_b_error()));
        return count;
    }

    public static bool OpenGl() => cn_kit_b_opengl() == 1;

    public static IntPtr TKernel() => cn_kit_b_tkernel();
}
