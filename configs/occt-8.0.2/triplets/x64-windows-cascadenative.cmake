set(VCPKG_TARGET_ARCHITECTURE x64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE dynamic)
set(VCPKG_BUILD_TYPE release)
set(VCPKG_PLATFORM_TOOLSET v145)
set(VCPKG_PLATFORM_TOOLSET_VERSION 14.52.37025)

# FreeType has no option for a DLL name suffix: see freetype-name.cmake.
if(PORT STREQUAL "freetype")
    set(CN_FREETYPE_NAME "${CMAKE_CURRENT_LIST_DIR}/../freetype-name.cmake")
    set(VCPKG_CMAKE_CONFIGURE_OPTIONS "-DCMAKE_PROJECT_freetype_INCLUDE=${CN_FREETYPE_NAME}")
    set(VCPKG_HASH_ADDITIONAL_FILES "${CN_FREETYPE_NAME}")
endif()

# Draco goes inside TKDEGLTF: one DLL less to ship and to rename. It still uses the shared C++ runtime (/MD).
if(PORT STREQUAL "draco")
    set(VCPKG_LIBRARY_LINKAGE static)
endif()

# No path of the build machine in the binaries, and the same bytes from the same inputs.
# cl: /d1trimfile removes the build folder of the port from __FILE__ and from the debug information.
# link: /PDBALTPATH:%_PDB% keeps only the name of the PDB; /Brepro writes no time stamp.
# _CL_ and _LINK_ are read by cl.exe and link.exe themselves, so no CMake or shell quoting changes them.
# vcpkg reads this file in the process that builds the port, after it has set CURRENT_BUILDTREES_DIR.
if(DEFINED CURRENT_BUILDTREES_DIR)
    file(TO_NATIVE_PATH "${CURRENT_BUILDTREES_DIR}" CN_TRIM)
    if(CN_TRIM MATCHES " ")
        message(FATAL_ERROR "The vcpkg folder has a space in its path: _CL_ cannot hold it. Use a path without spaces.")
    endif()
    set(ENV{_CL_} "/d1trimfile:${CN_TRIM}\\ /Brepro")
    set(ENV{_LINK_} "/PDBALTPATH:%_PDB% /Brepro")
endif()
