/*
  CascadeNative (HorsTheCode), MIT license. Which OCCT did this process really load, and are its files the right ones?

  For the native library of a kit. Header only; it uses kernel32 and, for the strict level only, bcrypt.dll of
  Windows, loaded when it is needed. It loads no OCCT library, changes nothing and does nothing by itself.

      #include <cascadenative/runtime_check.h>
      cascadenative::RuntimeReport report = cascadenative::check_runtime();                                   // loaded
      cascadenative::RuntimeReport report = cascadenative::check_runtime(cascadenative::RuntimeLevel::strict);  // files
      if (!report.ok()) log(report.text());

  loaded   About a millisecond. The TKernel of this line is loaded and reports the OCCT version that the SDK had;
           every loaded library of the record comes from one folder and has the size of the record; the record
           (cascadenative-<line>.files.txt beside the DLLs) is of this line and has the abiKey as information.
           Call it once, after the first use of OCCT, never for each call of a geometry function.
  strict   Also the SHA-256 of every DLL and resource of the record: it reads all files. For a diagnostic command,
           a support report or a test, not for every start.

  The record says what the NuGet package put there. It protects against mixed versions and damaged files, not
  against somebody who changes both the files and the record. docs/RUNTIME-DIAGNOSTICS.md has the rules for kits.
*/
#ifndef CASCADENATIVE_RUNTIME_CHECK_H
#define CASCADENATIVE_RUNTIME_CHECK_H

#include "sdk_version.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#define CASCADENATIVE_UNDEF_LEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#define CASCADENATIVE_UNDEF_NOMINMAX
#endif
#include <windows.h>
#include <psapi.h>
#ifdef CASCADENATIVE_UNDEF_LEAN
#undef WIN32_LEAN_AND_MEAN
#undef CASCADENATIVE_UNDEF_LEAN
#endif
#ifdef CASCADENATIVE_UNDEF_NOMINMAX
#undef NOMINMAX
#undef CASCADENATIVE_UNDEF_NOMINMAX
#endif

#include <string>
#include <vector>

namespace cascadenative
{
enum class RuntimeLevel { loaded, strict };

struct RuntimeReport
{
    std::string line, occt, version, abi_key;  // from the record beside the DLLs; line also when there is no record
    std::string loaded_occt;                   // what the loaded TKernel says
    std::wstring folder;                       // where TKernel was loaded from
    std::vector<std::wstring> modules;         // full paths of the loaded libraries of this line
    std::vector<std::wstring> other_occt;      // loaded TK*.dll with other names: another OCCT, allowed
    std::size_t files_checked = 0;             // strict: files whose SHA-256 was computed
    std::vector<std::string> problems;

    bool ok() const { return problems.empty(); }
    std::string text() const
    {
        std::string result = "CascadeNative " + (version.empty() ? std::string("(no record)") : version) + ", OCCT " + loaded_occt + ", line " + line + ", "
            + std::to_string(modules.size()) + " libraries loaded, " + std::to_string(files_checked) + " files checked, " + std::to_string(problems.size()) + " problems";
        for (const std::string& problem : problems) { result += "\n  " + problem; }
        return result;
    }
};

namespace runtime_check_detail
{
inline std::string utf8(const std::wstring& text)
{
    if (text.empty()) { return {}; }
    const int size = WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
    std::string result(static_cast<std::size_t>(size), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), result.data(), size, nullptr, nullptr);
    return result;
}

inline std::wstring wide(const std::string& ascii) { return std::wstring(ascii.begin(), ascii.end()); }

inline bool same_text(const std::wstring& a, const std::wstring& b)
{
    return CompareStringOrdinal(a.data(), static_cast<int>(a.size()), b.data(), static_cast<int>(b.size()), TRUE) == CSTR_EQUAL;
}

inline std::wstring module_path(HMODULE module)
{
    std::wstring path(512, L'\0');
    for (;;)
    {
        const DWORD size = GetModuleFileNameW(module, path.data(), static_cast<DWORD>(path.size()));
        if (size < path.size()) { path.resize(size); return path; }
        path.resize(path.size() * 2);
    }
}

struct File
{
    HANDLE handle;
    explicit File(const std::wstring& path)
        : handle(CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr)) {}
    ~File() { if (good()) { CloseHandle(handle); } }
    File(const File&) = delete;
    File& operator=(const File&) = delete;
    bool good() const { return handle != INVALID_HANDLE_VALUE; }
    long long size() const { LARGE_INTEGER size{}; return good() && GetFileSizeEx(handle, &size) ? size.QuadPart : -1; }
};

// SHA-256 with the CNG functions of Windows, found at run time: no import library for the kit.
class Sha256
{
    HMODULE library_ = LoadLibraryExW(L"bcrypt.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    void* algorithm_ = nullptr;
    template <class F> F get(const char* name) const { return library_ ? reinterpret_cast<F>(reinterpret_cast<void*>(GetProcAddress(library_, name))) : nullptr; }
    using Open = LONG(WINAPI*)(void**, const wchar_t*, const wchar_t*, ULONG);
    using Close = LONG(WINAPI*)(void*, ULONG);
    using Create = LONG(WINAPI*)(void*, void**, UCHAR*, ULONG, UCHAR*, ULONG, ULONG);
    using Data = LONG(WINAPI*)(void*, UCHAR*, ULONG, ULONG);
    using Destroy = LONG(WINAPI*)(void*);
    Create create_ = get<Create>("BCryptCreateHash");
    Data add_ = get<Data>("BCryptHashData");
    Data finish_ = get<Data>("BCryptFinishHash");
    Destroy destroy_ = get<Destroy>("BCryptDestroyHash");

public:
    Sha256()
    {
        const Open open = get<Open>("BCryptOpenAlgorithmProvider");
        if (!open || !create_ || !add_ || !finish_ || !destroy_ || open(&algorithm_, L"SHA256", nullptr, 0) != 0) { algorithm_ = nullptr; }
    }
    ~Sha256()
    {
        if (algorithm_) { get<Close>("BCryptCloseAlgorithmProvider")(algorithm_, 0); }
        if (library_) { FreeLibrary(library_); }
    }
    Sha256(const Sha256&) = delete;
    Sha256& operator=(const Sha256&) = delete;

    // Empty when the file cannot be read.
    std::string of(const File& file) const
    {
        void* hash = nullptr;
        if (!algorithm_ || !file.good() || create_(algorithm_, &hash, nullptr, 0, nullptr, 0, 0) != 0) { return {}; }
        std::vector<UCHAR> buffer(1 << 20);
        DWORD read = 0;
        bool good = true;
        while ((good = ReadFile(file.handle, buffer.data(), static_cast<DWORD>(buffer.size()), &read, nullptr) != 0) && read != 0) { add_(hash, buffer.data(), read, 0); }
        UCHAR digest[32]{};
        good = finish_(hash, digest, sizeof digest, 0) == 0 && good;
        destroy_(hash);
        std::string text;
        for (const UCHAR byte : digest) { text += "0123456789abcdef"[byte >> 4]; text += "0123456789abcdef"[byte & 15]; }
        return good ? text : std::string();
    }
};

struct Entry { std::wstring path; std::string sha256; long long bytes; };

inline std::vector<Entry> read_record(const std::wstring& path, RuntimeReport& report)
{
    std::vector<Entry> entries;
    const File file(path);
    const long long size = file.size();
    std::string text(size > 0 && size < (1 << 24) ? static_cast<std::size_t>(size) : 0, '\0');
    DWORD read = 0;
    if (text.empty() || !ReadFile(file.handle, text.data(), static_cast<DWORD>(text.size()), &read, nullptr) || read != text.size())
    {
        report.problems.push_back("no record of the files beside the DLLs: " + utf8(path));
        return entries;
    }
    for (std::size_t start = 0; start < text.size();)
    {
        std::size_t end = text.find('\n', start);
        if (end == std::string::npos) { end = text.size(); }
        std::string one = text.substr(start, end - start);
        start = end + 1;
        if (!one.empty() && one.back() == '\r') { one.pop_back(); }
        const std::size_t a = one.find('|'), b = one.find('|', a + 1), c = one.find('|', b + 1), equal = one.find('=');
        if (a != std::string::npos && b != std::string::npos && c != std::string::npos)
        {
            entries.push_back({wide(one.substr(a + 1, b - a - 1)), one.substr(b + 1, c - b - 1), std::strtoll(one.c_str() + c + 1, nullptr, 10)});
        }
        else if (equal != std::string::npos)
        {
            const std::string name = one.substr(0, equal), value = one.substr(equal + 1);
            if (name == "version") { report.version = value; }
            else if (name == "occt") { report.occt = value; }
            else if (name == "line" && value != report.line) { report.problems.push_back("the record is of the line " + value + ", not " + report.line); }
            else if (name == "abiKey") { report.abi_key = value; }
        }
    }
    if (entries.empty()) { report.problems.push_back("the record of the files is empty: " + utf8(path)); }
    return entries;
}
} // namespace runtime_check_detail

// The line and the OCCT version are those of the SDK that compiled the caller.
inline RuntimeReport check_runtime(RuntimeLevel level = RuntimeLevel::loaded)
{
    using namespace runtime_check_detail;
    RuntimeReport report;
    report.line = CASCADENATIVE_LINE;
    const std::wstring suffix = L"-" + wide(report.line) + L".dll";
    const HMODULE kernel = GetModuleHandleW((L"TKernel" + suffix).c_str());
    if (!kernel)
    {
        report.problems.push_back("TKernel-" + report.line + ".dll is not loaded in this process");
        return report;
    }
    const std::wstring kernel_path = module_path(kernel);
    report.folder = kernel_path.substr(0, kernel_path.find_last_of(L"\\/") + 1);
    using Version = const char* (*)();
    const Version version = reinterpret_cast<Version>(reinterpret_cast<void*>(GetProcAddress(kernel, "OCCT_Version_String_Complete")));
    report.loaded_occt = version ? version() : "unknown";
    if (report.loaded_occt != CASCADENATIVE_OCCT) { report.problems.push_back("TKernel is OCCT " + report.loaded_occt + ", this library was compiled with " CASCADENATIVE_OCCT); }

    const std::vector<Entry> entries = read_record(report.folder + L"cascadenative-" + wide(report.line) + L".files.txt", report);
    if (!report.occt.empty() && report.occt != report.loaded_occt) { report.problems.push_back("the record is of OCCT " + report.occt + ", TKernel is " + report.loaded_occt); }

    std::vector<HMODULE> modules(1024);
    DWORD needed = 0;
    while (K32EnumProcessModules(GetCurrentProcess(), modules.data(), static_cast<DWORD>(modules.size() * sizeof(HMODULE)), &needed) && needed > modules.size() * sizeof(HMODULE)) { modules.resize(needed / sizeof(HMODULE) + 64); }
    modules.resize(needed / sizeof(HMODULE));
    for (const HMODULE module : modules)
    {
        const std::wstring path = module_path(module);
        const std::size_t slash = path.find_last_of(L"\\/") + 1;
        const std::wstring name = path.substr(slash);
        const Entry* entry = nullptr;
        for (const Entry& one : entries) { if (same_text(one.path, name)) { entry = &one; break; } }
        const bool ours = name.size() > suffix.size() && same_text(name.substr(name.size() - suffix.size()), suffix);
        const bool occt_name = name.size() > 2 && same_text(name.substr(0, 2), L"TK");
        if (!ours) { if (occt_name) { report.other_occt.push_back(path); } continue; }
        if (!entry && !occt_name) { continue; }  // a library of somebody else with the same suffix
        report.modules.push_back(path);
        if (!same_text(path.substr(0, slash), report.folder)) { report.problems.push_back("loaded from another folder than TKernel: " + utf8(path)); }
        else if (!entry) { if (!entries.empty()) { report.problems.push_back("loaded, but not a file of this version: " + utf8(name)); } }
        else if (File(path).size() != entry->bytes) { report.problems.push_back("another size than in the record: " + utf8(name)); }
    }

    if (level == RuntimeLevel::strict)
    {
        const Sha256 sha256;
        for (const Entry& entry : entries)
        {
            std::wstring path = report.folder + entry.path;
            for (wchar_t& letter : path) { if (letter == L'/') { letter = L'\\'; } }
            const File file(path);
            if (!file.good()) { report.problems.push_back("missing or not readable: " + utf8(entry.path)); continue; }
            if (sha256.of(file) != entry.sha256) { report.problems.push_back("another SHA-256 than in the record: " + utf8(entry.path)); }
            ++report.files_checked;
        }
    }
    return report;
}
} // namespace cascadenative

#endif
