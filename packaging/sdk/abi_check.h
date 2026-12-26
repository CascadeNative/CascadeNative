/*
  CascadeNative (HorsTheCode), MIT license. Stops the compilation of code that cannot work with these OCCT libraries.

  The libraries are built with MSVC v14x for x64, /MD and _ITERATOR_DEBUG_LEVEL=0. OCCT passes types of the C++
  standard library through its interface. With /MDd, or with another iterator debug level, these types have another
  size (std::string: 40 bytes, not 32) and another heap; such a program compiles, links and often runs until memory
  is damaged. The linker does not see it, because an import library has no record of these options.

  find_package(OpenCASCADE) of the SDK gives this file to every C++ file of a target that links to OCCT (/FI).
  A project without CMake includes it itself, first.
*/
#ifndef CASCADENATIVE_ABI_CHECK_H
#define CASCADENATIVE_ABI_CHECK_H

#if !defined(_MSC_VER)
#error CascadeNative: these OCCT libraries are built with MSVC v14x; this compiler has another C++ ABI.
#elif _MSC_VER < 1900 || _MSC_VER >= 2000
#error CascadeNative: these OCCT libraries are built with MSVC v14x; this compiler is not binary compatible with it.
#endif
#if !defined(_M_X64) || defined(_M_ARM64EC)
#error CascadeNative: these OCCT libraries are for x64 only.
#endif
#if defined(_DEBUG)
#error CascadeNative: /MDd and /MTd are not compatible with these OCCT libraries (/MD). Compile Debug with /MD: set CMAKE_MSVC_RUNTIME_LIBRARY to MultiThreadedDLL.
#endif
#if !defined(_DLL)
#error CascadeNative: /MT is not compatible with these OCCT libraries (/MD): memory of OCCT would be freed on another heap.
#endif
#if defined(__cplusplus)
#include <yvals.h> /* decides _ITERATOR_DEBUG_LEVEL, also from _HAS_ITERATOR_DEBUGGING and _SECURE_SCL */
#if _ITERATOR_DEBUG_LEVEL != 0
#error CascadeNative: _ITERATOR_DEBUG_LEVEL must be 0, as in these OCCT libraries: another value changes the layout of the standard containers.
#endif
#endif

#endif
