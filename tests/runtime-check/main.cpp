// runtime-check <loaded|strict> <DLL to load>...   Exit code 0: no problem; 1: problems; 2: a DLL did not load.
#include <cascadenative/runtime_check.h>

#include <chrono>
#include <cstdio>

int wmain(int count, wchar_t** arguments)
{
    for (int i = 2; i < count; ++i)
    {
        if (!LoadLibraryExW(arguments[i], nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS))
        {
            std::printf("error %lu for argument %d\n", GetLastError(), i);
            return 2;
        }
    }
    const auto start = std::chrono::steady_clock::now();
    const auto report = cascadenative::check_runtime(std::wstring(arguments[1]) == L"strict" ? cascadenative::RuntimeLevel::strict : cascadenative::RuntimeLevel::loaded);
    const double time = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
    std::printf("%s\nabiKey %s, other OCCT libraries %zu, %.1f ms\n", report.text().c_str(), report.abi_key.c_str(), report.other_occt.size(), time);
    return report.ok() ? 0 : 1;
}
