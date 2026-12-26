// sdk-consumer.exe <report.json> [--preload <folder> | --postload <folder>]
//
// Loads cn-consumer.dll from its own folder, runs the checks, then reads which OCCT and FreeType files the
// process really uses. Exit code: the number of failed checks, or 100 if the DLL cannot be loaded.
//
// --preload   first loads every TK*.dll and freetype*.dll of another folder, for example another OCCT or
//             empty files with the original names (E4)
// --postload  runs the checks, loads that folder, then runs the checks again: the results must not change
// The files without the suffix may then come from that folder; the files with the suffix never.
#include "consumer.h"

#include <windows.h>
// After windows.h
#include <bcrypt.h>
#include <psapi.h>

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

struct Module
{
    fs::path path;
    std::string sha256;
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

bool IsOcctOrFreeType(const std::wstring& name)
{
    return _wcsnicmp(name.c_str(), L"TK", 2) == 0 || _wcsnicmp(name.c_str(), L"freetype", 8) == 0;
}

std::vector<Module> LoadedOcctModules()
{
    HMODULE handles[1024];
    DWORD size = 0;
    std::vector<Module> modules;
    if (!EnumProcessModules(GetCurrentProcess(), handles, sizeof(handles), &size)) return modules;
    for (DWORD index = 0; index < size / sizeof(HMODULE); ++index)
    {
        wchar_t path[32768];
        if (GetModuleFileNameW(handles[index], path, static_cast<DWORD>(std::size(path))) == 0) continue;
        const fs::path file(path);
        if (IsOcctOrFreeType(file.filename().wstring())) modules.push_back({file, Sha256(file)});
    }
    return modules;
}

// Every OCCT and FreeType file with the suffix of the ABI line comes from the folder of the program. Without
// another folder, every file has the suffix; with one, a file without the suffix comes from there.
Check CheckModules(const std::vector<Module>& modules, const fs::path& folder, const fs::path& other)
{
    const std::string ending = std::string(CN_SUFFIX) + ".dll";
    std::string wrong;
    for (const Module& module : modules)
    {
        std::error_code error;
        const bool suffixed = ToUtf8(module.path.filename().wstring()).ends_with(ending);
        const fs::path& allowed = suffixed ? folder : other;
        if (allowed.empty() || !fs::equivalent(module.path.parent_path(), allowed, error))
            wrong += " " + ToUtf8(module.path.wstring());
    }
    const bool passed = !modules.empty() && wrong.empty();
    return {"modules", passed, std::to_string(modules.size()) + " OCCT and FreeType modules" + (wrong.empty() ? "" : ", wrong:" + wrong)};
}

// Loads the OCCT and FreeType files of another folder. Windows finds their own dependencies beside them.
Check LoadFolder(const fs::path& other)
{
    int loaded = 0;
    std::string failed;
    std::error_code error;
    for (const auto& entry : fs::directory_iterator(other, error))
    {
        const std::wstring name = entry.path().filename().wstring();
        if (!IsOcctOrFreeType(name) || _wcsicmp(entry.path().extension().c_str(), L".dll") != 0) continue;
        if (LoadLibraryExW(entry.path().c_str(), nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS) != nullptr) ++loaded;
        else failed += " " + ToUtf8(name) + ":" + std::to_string(GetLastError());
    }
    // The version of the other OCCT, through its own C function.
    const HMODULE tkernel = GetModuleHandleW(L"TKernel.dll");
    const auto version = tkernel ? reinterpret_cast<const char* (*)()>(GetProcAddress(tkernel, "OCCT_Version_String_Complete")) : nullptr;
    return {"other", loaded > 0 && failed.empty(),
            std::to_string(loaded) + " files of " + ToUtf8(other.wstring()) + ", TKernel.dll "
                + (version ? std::string("reports ") + version() : std::string("has no OCCT version")) + (failed.empty() ? "" : ", failed:" + failed)};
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

void WriteReport(const fs::path& path, const std::vector<Check>& checks, const std::vector<Module>& modules)
{
    std::ofstream file(path, std::ios::binary);
    file << "{\n  \"checks\": [";
    for (size_t index = 0; index < checks.size(); ++index)
        file << (index ? "," : "") << "\n    { \"name\": " << Quote(checks[index].name) << ", \"passed\": "
             << (checks[index].passed ? "true" : "false") << ", \"detail\": " << Quote(checks[index].detail) << " }";
    file << "\n  ],\n  \"modules\": [";
    for (size_t index = 0; index < modules.size(); ++index)
        file << (index ? "," : "") << "\n    { \"name\": " << Quote(ToUtf8(modules[index].path.filename().wstring()))
             << ", \"path\": " << Quote(ToUtf8(modules[index].path.wstring())) << ", \"sha256\": " << Quote(modules[index].sha256) << " }";
    file << "\n  ]\n}\n";
}
} // namespace

int wmain(int argc, wchar_t** argv)
{
    const bool hasOther = argc == 4 && (std::wstring(argv[2]) == L"--preload" || std::wstring(argv[2]) == L"--postload");
    if (argc != 2 && !hasOther)
    {
        std::cerr << "Usage: sdk-consumer.exe <report.json> [--preload <folder> | --postload <folder>]\n";
        return 100;
    }
    const bool preload = hasOther && std::wstring(argv[2]) == L"--preload";
    const fs::path other = hasOther ? fs::absolute(argv[3]) : fs::path();
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX); // no dialog box

    const fs::path report = fs::absolute(argv[1]);
    std::vector<wchar_t> self(32768);
    GetModuleFileNameW(nullptr, self.data(), static_cast<DWORD>(self.size()));
    const fs::path folder = fs::path(self.data()).parent_path();

    std::vector<Check> checks;
    if (preload) checks.push_back(LoadFolder(other));

    // The folder of the DLL and the safe system folders. Never PATH.
    const HMODULE library = LoadLibraryExW((folder / L"cn-consumer.dll").c_str(), nullptr,
                                           LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    if (library == nullptr)
    {
        std::cerr << "FAILED cn-consumer.dll does not load: error " << GetLastError() << "\n";
        return 100;
    }
    const auto run = reinterpret_cast<CnRun>(GetProcAddress(library, CnRunName));
    if (run == nullptr)
    {
        std::cerr << "FAILED cn-consumer.dll has no " << CnRunName << "\n";
        return 100;
    }

    const auto runAll = [&](std::vector<Check>& into)
    {
        run(ToUtf8(report.parent_path().wstring()).c_str(),
            [](void* context, const char* name, bool passed, const char* detail)
            { static_cast<std::vector<Check>*>(context)->push_back({name, passed, detail}); },
            &into);
    };
    const size_t first = checks.size();
    runAll(checks);
    if (hasOther && !preload)
    {
        // The same checks after the other OCCT is in the process: the same results, value for value.
        checks.push_back(LoadFolder(other));
        std::vector<Check> again;
        runAll(again);
        std::string different;
        for (size_t index = 0; index < again.size(); ++index)
        {
            const Check& before = checks[first + index];
            if (before.name != again[index].name || before.passed != again[index].passed || before.detail != again[index].detail)
                different += " " + again[index].name + ": " + again[index].detail;
        }
        const bool same = again.size() == checks.size() - first - 1 && different.empty();
        checks.push_back({"again", same, std::to_string(again.size()) + " checks again after loading" + (same ? ", same results" : ", different:" + different)});
    }
    const std::vector<Module> modules = LoadedOcctModules();
    checks.push_back(CheckModules(modules, folder, other));
    WriteReport(report, checks, modules);

    int failures = 0;
    for (const Check& check : checks)
    {
        std::cout << (check.passed ? "passed  " : "FAILED  ") << check.name << ": " << check.detail << "\n";
        if (!check.passed) ++failures;
    }
    std::cout << checks.size() << " checks, " << failures << " failed\n";
    return failures;
}
