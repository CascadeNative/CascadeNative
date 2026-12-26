// module-host.exe <report.json> <action>...
//
// Loads the test modules like a program loads the native libraries of two kits, in the order of the actions,
// then reads which OCCT and FreeType files the process really uses. It does not link to OCCT or to the modules.
//
//   a=<dll>        load module A (LoadLibraryExW: the folder of the DLL and the system folders, never PATH)
//   b=<dll>        load module B
//   preload=<dir>  load every TK*.dll and freetype*.dll of another folder, for example another OCCT
//   run-a          version, a fillet, a box made and freed
//   run-b          version, text with FreeType, the OpenGL driver
//   exchange       A makes a box, B meshes it, A frees it
//
// At the end: every *<suffix>.dll comes from the folder of A or B, and every file without the suffix from a
// preload folder; one TKernel<suffix>.dll in the process; A and B use the same one.
// Exit code: the number of failed checks, or 100 if a module does not load.
#include <windows.h>
// After windows.h
#include <bcrypt.h>
#include <psapi.h>

#include <cmath>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace
{
struct Check
{
    std::string name;
    bool passed;
    std::string detail;
};

std::string ToUtf8(const std::wstring& text)
{
    if (text.empty()) return {};
    const int length = static_cast<int>(text.size());
    std::string result(WideCharToMultiByte(CP_UTF8, 0, text.data(), length, nullptr, 0, nullptr, nullptr), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.data(), length, result.data(), static_cast<int>(result.size()), nullptr, nullptr);
    return result;
}

std::string Sha256(const fs::path& path)
{
    std::ifstream file(path, std::ios::binary);
    std::vector<char> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
    unsigned char hash[32] = {};
    if (bytes.empty() || BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0, reinterpret_cast<PUCHAR>(bytes.data()),
                                    static_cast<ULONG>(bytes.size()), hash, sizeof(hash)) != 0)
        return {};
    std::string text;
    for (const unsigned char value : hash)
    {
        text += "0123456789abcdef"[value >> 4];
        text += "0123456789abcdef"[value & 15];
    }
    return text;
}

std::string Quote(const std::string& text)
{
    std::string result = "\"";
    for (const char character : text)
    {
        if (character == '"' || character == '\\') result += '\\';
        result += static_cast<unsigned char>(character) < 0x20 ? ' ' : character;
    }
    return result + '"';
}

bool IsOcctOrFreeType(const std::wstring& name)
{
    return _wcsnicmp(name.c_str(), L"TK", 2) == 0 || _wcsnicmp(name.c_str(), L"freetype", 8) == 0;
}

bool SameFolder(const fs::path& a, const fs::path& b)
{
    std::error_code error;
    return fs::equivalent(a, b, error);
}

std::vector<fs::path> LoadedModules()
{
    HMODULE handles[1024];
    DWORD size = 0;
    std::vector<fs::path> modules;
    if (!EnumProcessModules(GetCurrentProcess(), handles, sizeof(handles), &size)) return modules;
    for (DWORD index = 0; index < size / sizeof(HMODULE) && index < std::size(handles); ++index)
    {
        wchar_t path[32768];
        if (GetModuleFileNameW(handles[index], path, static_cast<DWORD>(std::size(path))) != 0) modules.emplace_back(path);
    }
    return modules;
}

HMODULE Load(const fs::path& file)
{
    return LoadLibraryExW(fs::absolute(file).c_str(), nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
}

template <typename T> T Function(HMODULE module, const char* name)
{
    return module == nullptr ? nullptr : reinterpret_cast<T>(GetProcAddress(module, name));
}

class Host
{
public:
    std::vector<Check> checks;
    std::vector<fs::path> ownFolders;
    std::vector<fs::path> otherFolders;
    HMODULE a = nullptr;
    HMODULE b = nullptr;
    fs::path aFolder;
    fs::path bFolder;

    void Add(const std::string& name, bool passed, const std::string& detail) { checks.push_back({name, passed, detail}); }

    bool LoadModule(HMODULE& module, const std::string& name, const fs::path& file)
    {
        module = Load(file);
        if (module == nullptr)
        {
            Add("load " + name, false, ToUtf8(file.filename().wstring()) + ": error " + std::to_string(GetLastError()));
            return false;
        }
        ownFolders.push_back(fs::absolute(file).parent_path());
        (name == "a" ? aFolder : bFolder) = fs::absolute(file).parent_path();
        Add("load " + name, true, ToUtf8(fs::absolute(file).wstring()));
        return true;
    }

    void Preload(const fs::path& folder)
    {
        int loaded = 0;
        std::string failed;
        for (const auto& entry : fs::directory_iterator(folder))
        {
            const std::wstring name = entry.path().filename().wstring();
            if (!IsOcctOrFreeType(name) || _wcsicmp(entry.path().extension().c_str(), L".dll") != 0) continue;
            if (Load(entry.path()) != nullptr) ++loaded;
            else failed += " " + ToUtf8(name) + ":" + std::to_string(GetLastError());
        }
        otherFolders.push_back(fs::absolute(folder));
        const auto version = Function<const char* (*)()>(GetModuleHandleW(L"TKernel.dll"), "OCCT_Version_String_Complete");
        Add("preload", loaded > 0 && failed.empty(),
            std::to_string(loaded) + " files of " + ToUtf8(folder.wstring()) + ", TKernel.dll "
                + (version ? std::string("reports ") + version() : std::string("has no OCCT version")) + (failed.empty() ? "" : ", failed:" + failed));
    }

    void RunA()
    {
        const auto version = Function<const char* (*)()>(a, "cn_kit_a_version");
        const auto error = Function<const char* (*)()>(a, "cn_kit_a_error");
        const auto fillet = Function<double (*)(double*)>(a, "cn_kit_a_fillet_volume");
        if (!version || !error || !fillet)
        {
            Add("run-a", false, "module A is not loaded");
            return;
        }
        Add("a version", std::string(version()) == CN_OCCT_VERSION, std::string("A uses OCCT ") + version());
        double expected = 0;
        const double volume = fillet(&expected);
        Add("a fillet", std::abs(volume - expected) < 1e-6 * expected,
            "volume " + std::to_string(volume) + ", expected " + std::to_string(expected) + (*error() ? std::string(", ") + error() : ""));
    }

    void RunB(const fs::path& folder)
    {
        const auto version = Function<const char* (*)()>(b, "cn_kit_b_version");
        const auto error = Function<const char* (*)()>(b, "cn_kit_b_error");
        const auto text = Function<int (*)(const char*, int*, int*)>(b, "cn_kit_b_text");
        const auto opengl = Function<int (*)()>(b, "cn_kit_b_opengl");
        if (!version || !error || !text || !opengl)
        {
            Add("run-b", false, "module B is not loaded");
            return;
        }
        Add("b version", std::string(version()) == CN_OCCT_VERSION, std::string("B uses OCCT ") + version());
        int faces = 0, wires = 0;
        const bool made = text(ToUtf8(folder.wstring()).c_str(), &faces, &wires) == 1;
        Add("b text", made && faces == 2 && wires == 5,
            "\"A8\": " + std::to_string(faces) + " faces, " + std::to_string(wires) + " wires" + (made ? "" : std::string(", ") + error()));
        Add("b opengl", opengl() == 1, opengl() == 1 ? "driver created, nothing drawn" : std::string("no driver: ") + error());
    }

    void Exchange()
    {
        const auto make = Function<void* (*)(double, double, double)>(a, "cn_kit_a_make_box");
        const auto volume = Function<double (*)(const void*)>(a, "cn_kit_a_volume");
        const auto release = Function<void (*)(void*)>(a, "cn_kit_a_free");
        const auto live = Function<int (*)()>(a, "cn_kit_a_live_shapes");
        const auto mesh = Function<int (*)(const void*)>(b, "cn_kit_b_mesh_triangles");
        if (!make || !volume || !release || !live || !mesh)
        {
            Add("exchange", false, "module A or B is not loaded");
            return;
        }
        void* shape = make(10.0, 20.0, 30.0);
        const int triangles = shape ? mesh(shape) : -1;
        const double measured = shape ? volume(shape) : -1;
        release(shape);
        Add("exchange", triangles == 12 && std::abs(measured - 6000.0) < 1e-6 && live() == 0,
            "a box of A meshed by B: " + std::to_string(triangles) + " triangles, volume " + std::to_string(measured)
                + ", freed by A, " + std::to_string(live()) + " shapes left");
    }

    void CheckTkernel(const std::string& name, HMODULE module, const char* function, const fs::path& folder)
    {
        const auto tkernel = Function<void* (*)()>(module, function);
        if (!tkernel) return;
        wchar_t path[32768] = {};
        const HMODULE used = static_cast<HMODULE>(tkernel());
        if (used != nullptr) GetModuleFileNameW(used, path, static_cast<DWORD>(std::size(path)));
        const fs::path file(path);
        Add(name + " tkernel", used != nullptr && SameFolder(file.parent_path(), folder),
            name + " uses " + (used ? ToUtf8(file.wstring()) : std::string("no TKernel")));
    }

    // Every module with the suffix from the folder of A or B; every module without it from a preload folder.
    void CheckModules(std::vector<fs::path>& occt)
    {
        const std::string ending = std::string(CN_SUFFIX) + ".dll";
        std::string wrong;
        int tkernels = 0;
        for (const fs::path& module : LoadedModules())
        {
            const std::wstring name = module.filename().wstring();
            if (!IsOcctOrFreeType(name)) continue;
            occt.push_back(module);
            const std::string utf8 = ToUtf8(name);
            const bool suffixed = !std::string(CN_SUFFIX).empty() && utf8.ends_with(ending);
            const auto& allowed = suffixed ? ownFolders : otherFolders;
            bool found = false;
            for (const fs::path& folder : allowed) found = found || SameFolder(module.parent_path(), folder);
            if (!found) wrong += " " + ToUtf8(module.wstring());
            if (_wcsicmp(name.c_str(), (L"TKernel" + std::wstring(CN_SUFFIX, CN_SUFFIX + strlen(CN_SUFFIX)) + L".dll").c_str()) == 0) ++tkernels;
        }
        Add("modules", !occt.empty() && wrong.empty(),
            std::to_string(occt.size()) + " OCCT and FreeType modules" + (wrong.empty() ? "" : ", from a wrong folder:" + wrong));
        // The real dependency: the TKernel that each module uses comes from its own folder.
        CheckTkernel("a", a, "cn_kit_a_tkernel", aFolder);
        CheckTkernel("b", b, "cn_kit_b_tkernel", bFolder);
        if (a != nullptr && b != nullptr)
        {
            const auto tkernelA = Function<void* (*)()>(a, "cn_kit_a_tkernel");
            const auto tkernelB = Function<void* (*)()>(b, "cn_kit_b_tkernel");
            const bool same = tkernelA && tkernelB && tkernelA() != nullptr && tkernelA() == tkernelB();
            Add("one tkernel", tkernels == 1 && same,
                std::to_string(tkernels) + " TKernel" + CN_SUFFIX + ".dll in the process, " + (same ? "A and B use the same one" : "A and B use different ones"));
        }
    }
};

void WriteReport(const fs::path& path, const std::vector<Check>& checks, const std::vector<fs::path>& modules)
{
    std::ofstream file(path, std::ios::binary);
    file << "{\n  \"checks\": [";
    for (size_t index = 0; index < checks.size(); ++index)
        file << (index ? "," : "") << "\n    { \"name\": " << Quote(checks[index].name) << ", \"passed\": "
             << (checks[index].passed ? "true" : "false") << ", \"detail\": " << Quote(checks[index].detail) << " }";
    file << "\n  ],\n  \"modules\": [";
    for (size_t index = 0; index < modules.size(); ++index)
        file << (index ? "," : "") << "\n    { \"name\": " << Quote(ToUtf8(modules[index].filename().wstring()))
             << ", \"path\": " << Quote(ToUtf8(modules[index].wstring())) << ", \"sha256\": " << Quote(Sha256(modules[index])) << " }";
    file << "\n  ]\n}\n";
}
} // namespace

int wmain(int argc, wchar_t** argv)
{
    if (argc < 3)
    {
        std::cerr << "Usage: module-host.exe <report.json> <action>...\n";
        return 100;
    }
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX); // no dialog box
    const fs::path report = fs::absolute(argv[1]);
    Host host;
    bool loaded = true;
    for (int index = 2; index < argc; ++index)
    {
        const std::wstring action = argv[index];
        const size_t equal = action.find(L'=');
        const std::wstring verb = action.substr(0, equal);
        const fs::path value = equal == std::wstring::npos ? fs::path() : fs::path(action.substr(equal + 1));
        if (verb == L"a") loaded = host.LoadModule(host.a, "a", value) && loaded;
        else if (verb == L"b") loaded = host.LoadModule(host.b, "b", value) && loaded;
        else if (verb == L"preload") host.Preload(value);
        else if (verb == L"run-a") host.RunA();
        else if (verb == L"run-b") host.RunB(report.parent_path());
        else if (verb == L"exchange") host.Exchange();
        else
        {
            std::cerr << "Unknown action: " << ToUtf8(action) << "\n";
            return 100;
        }
    }
    std::vector<fs::path> modules;
    host.CheckModules(modules);
    WriteReport(report, host.checks, modules);

    int failures = 0;
    for (const Check& check : host.checks)
    {
        std::cout << (check.passed ? "passed  " : "FAILED  ") << check.name << ": " << check.detail << "\n";
        if (!check.passed) ++failures;
    }
    std::cout << host.checks.size() << " checks, " << failures << " failed\n";
    return loaded ? failures : 100;
}
