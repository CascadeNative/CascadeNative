// A fake kit of another ABI line (a fake OCCT 9.9.9, line cn999). Only its NuGet dependency matters: it is
// never loaded.
namespace CnTest;

public static class KitC
{
    public const string Line = "cn999";
}
