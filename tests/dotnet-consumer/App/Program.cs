// App.exe <report.json>
//
// Uses the kits it was built with, then reads which OCCT and FreeType files the process really uses:
// name, path, SHA-256. Every OCCT file must have the suffix and come from one folder, the folder of the
// native libraries of the kits, and there must be one TKernel. Exit code: the number of failed checks.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text.Json;

namespace CnTest;

internal static class Program
{
    private const string Suffix = CnValues.Suffix;
    private static readonly List<(string Name, bool Passed, string Detail)> Checks = new();

    private static void Check(string name, Func<(bool, string)> body)
    {
        try
        {
            (bool passed, string detail) = body();
            Checks.Add((name, passed, detail));
        }
        catch (Exception error)
        {
            Checks.Add((name, false, $"{error.GetType().Name}: {error.Message}"));
        }
    }

    private static int Main(string[] args)
    {
        if (args.Length != 1)
        {
            Console.Error.WriteLine("Usage: App.exe <report.json>");
            return 100;
        }
        string report = Path.GetFullPath(args[0]);
        string folder = Path.GetDirectoryName(report)!;
        Checks.Add(("framework", true, $"{System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription}, {AppContext.BaseDirectory}"));

#if KIT_A
        Check("a version", () => (KitA.Version() == CnValues.Occt, "KitA uses OCCT " + KitA.Version()));
        Check("a fillet", () =>
        {
            double volume = KitA.FilletVolume(out double expected);
            return (Math.Abs(volume - expected) < 1e-6 * expected, $"volume {volume:F6}, expected {expected:F6}");
        });
#endif
#if KIT_B
        Check("b version", () => (KitB.Version() == CnValues.Occt, "KitB uses OCCT " + KitB.Version()));
        Check("b text", () =>
        {
            (int faces, int wires) = KitB.Text(folder);
            return (faces == 2 && wires == 5, $"\"A8\": {faces} faces, {wires} wires");
        });
        Check("b opengl", () => (KitB.OpenGl(), "driver created, nothing drawn"));
#endif
#if KIT_A && KIT_B
        // A shape of A, meshed by B, freed by A: both use the same OCCT.
        Check("exchange", () =>
        {
            int triangles;
            double volume;
            using (KitA.Shape box = KitA.MakeBox(10, 20, 30))
            {
                triangles = KitB.MeshTriangles(box.Pointer);
                volume = box.Volume;
            }
            int left = KitA.LiveShapes();
            return (triangles == 12 && Math.Abs(volume - 6000) < 1e-6 && left == 0,
                $"a box of A meshed by B: {triangles} triangles, volume {volume:F6}, freed by A, {left} shapes left");
        });
        Check("one tkernel", () =>
        {
            IntPtr a = KitA.TKernel(), b = KitB.TKernel();
            return (a != IntPtr.Zero && a == b, a == b ? "KitA and KitB use the same TKernel" + Suffix + ".dll" : "KitA and KitB use different TKernel modules");
        });
#endif

        var modules = new List<(string Name, string Path, string Sha256, string FileVersion)>();
        foreach (ProcessModule module in Process.GetCurrentProcess().Modules)
        {
            string name = module.ModuleName;
            bool occt = name.StartsWith("TK", StringComparison.OrdinalIgnoreCase) || name.StartsWith("freetype", StringComparison.OrdinalIgnoreCase);
            bool kit = name.StartsWith("cn-kit-", StringComparison.OrdinalIgnoreCase);
            if (!occt && !kit) continue;
            string sha = Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(module.FileName))).ToLowerInvariant();
            modules.Add((name, module.FileName, sha, module.FileVersionInfo.FileVersion ?? ""));
        }

#if KIT_A || KIT_B
        Check("modules", () =>
        {
            var occt = modules.Where(m => !m.Name.StartsWith("cn-kit-", StringComparison.OrdinalIgnoreCase)).ToList();
            var kits = modules.Where(m => m.Name.StartsWith("cn-kit-", StringComparison.OrdinalIgnoreCase)).ToList();
            var folders = occt.Concat(kits).Select(m => Path.GetDirectoryName(m.Path)!.ToLowerInvariant() + Path.DirectorySeparatorChar).Distinct().ToList();
            var wrong = occt.Where(m => !m.Name.EndsWith(Suffix + ".dll", StringComparison.OrdinalIgnoreCase)).Select(m => m.Path).ToList();
            int tkernels = occt.Count(m => m.Name.Equals("TKernel" + Suffix + ".dll", StringComparison.OrdinalIgnoreCase));
            string inside = folders.Count == 1 && folders[0].StartsWith(AppContext.BaseDirectory.ToLowerInvariant()) ? "inside the program" : "NOT inside the program";
            bool passed = occt.Count > 0 && wrong.Count == 0 && tkernels == 1 && folders.Count == 1 && inside == "inside the program";
            return (passed, $"{occt.Count} OCCT and FreeType modules, {tkernels} TKernel{Suffix}.dll, {folders.Count} folder(s) {inside}"
                            + (wrong.Count == 0 ? "" : ", without the suffix: " + string.Join(" ", wrong)));
        });
        Check("file version", () =>
        {
            var tkernel = modules.FirstOrDefault(m => m.Name.Equals("TKernel" + Suffix + ".dll", StringComparison.OrdinalIgnoreCase));
            return (tkernel.FileVersion.StartsWith(CnValues.Occt), "FileVersion of TKernel" + Suffix + ".dll: " + tkernel.FileVersion);
        });
#endif

        using (var stream = File.Create(report))
        using (var json = new Utf8JsonWriter(stream, new JsonWriterOptions { Indented = true }))
        {
            json.WriteStartObject();
            json.WriteStartArray("checks");
            foreach (var check in Checks)
            {
                json.WriteStartObject();
                json.WriteString("name", check.Name);
                json.WriteBoolean("passed", check.Passed);
                json.WriteString("detail", check.Detail);
                json.WriteEndObject();
            }
            json.WriteEndArray();
            json.WriteStartArray("modules");
            foreach (var module in modules)
            {
                json.WriteStartObject();
                json.WriteString("name", module.Name);
                json.WriteString("path", module.Path);
                json.WriteString("sha256", module.Sha256);
                json.WriteEndObject();
            }
            json.WriteEndArray();
            json.WriteEndObject();
        }

        int failures = 0;
        foreach (var check in Checks)
        {
            Console.WriteLine($"{(check.Passed ? "passed  " : "FAILED  ")}{check.Name}: {check.Detail}");
            if (!check.Passed) failures++;
        }
        Console.WriteLine($"{Checks.Count} checks, {failures} failed");
        return failures;
    }
}
