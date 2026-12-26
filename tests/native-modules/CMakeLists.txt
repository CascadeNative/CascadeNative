# The native libraries of two fake kits, a host that loads them, and empty DLLs with the original names.
# Only for the tests E4 to E6 of scripts/validate.ps1. Never published.
#
#   kit/cn-kit-a.dll     modelling (A)
#   kit/cn-kit-b.dll     text with FreeType, mesh, the OpenGL driver (B); libraries that A does not load
#   kit/*.dll            the OCCT of the SDK, beside them, as in the output of a .NET program
#   host/module-host.exe loads A and B; does not link to OCCT
#   fake/*.dll           one empty DLL under each original name, also freetype.dll
#
# With -DCN_ONLY_A=ON and the build of the reference port (original names, CN_SUFFIX empty): only A. That is
# the control of E4.0, which must see a wrong dependency.
cmake_minimum_required(VERSION 3.25)
project(cascadenative_native_modules C CXX)

# The configuration under test, given by scripts/validate.ps1: no default, so that a test never checks a
# version that it was not asked to check.
if(NOT DEFINED CN_SUFFIX OR NOT CN_OCCT_VERSION)
    message(FATAL_ERROR "Give -DCN_SUFFIX:STRING=<suffix, for example -cn802, empty for the reference> and -DCN_OCCT_VERSION=<OCCT version, for example 8.0.2>")
endif()
option(CN_ONLY_A "Build only module A" OFF)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# The host first: the OCCT package adds its macros to every target that comes after it.
if(NOT CN_ONLY_A)
    add_executable(module-host host.cpp)
    target_compile_definitions(module-host PRIVATE UNICODE _UNICODE NOMINMAX "CN_SUFFIX=\"${CN_SUFFIX}\"" "CN_OCCT_VERSION=\"${CN_OCCT_VERSION}\"")
    target_link_libraries(module-host PRIVATE bcrypt)
    set_target_properties(module-host PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/host")
endif()

find_package(OpenCASCADE ${CN_OCCT_VERSION} EXACT CONFIG REQUIRED)
message(STATUS "OpenCASCADE from ${OpenCASCADE_DIR}")

function(cn_module target source)
    add_library(${target} SHARED ${source})
    target_include_directories(${target} PRIVATE "${OpenCASCADE_INCLUDE_DIR}")
    target_compile_definitions(${target} PRIVATE NOMINMAX "CN_SUFFIX=\"${CN_SUFFIX}\"")
    target_link_libraries(${target} PRIVATE ${ARGN})
    set_target_properties(${target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/kit")
    add_custom_command(TARGET ${target} POST_BUILD
        COMMAND "${CMAKE_COMMAND}" -E copy_directory "${OpenCASCADE_BINARY_DIR}" "${CMAKE_BINARY_DIR}/kit"
        VERBATIM)
endfunction()

cn_module(cn-kit-a kit_a.cpp TKernel TKMath TKG2d TKG3d TKGeomBase TKBRep TKTopAlgo TKPrim TKFillet)
if(CN_ONLY_A)
    return()
endif()
cn_module(cn-kit-b kit_b.cpp TKernel TKMath TKG2d TKG3d TKGeomBase TKBRep TKMesh TKService TKV3d TKOpenGl)

# The original names: the files of the SDK without the suffix.
file(GLOB cn_dlls RELATIVE "${OpenCASCADE_BINARY_DIR}" "${OpenCASCADE_BINARY_DIR}/*${CN_SUFFIX}.dll")
list(LENGTH cn_dlls cn_count)
if(cn_count EQUAL 0)
    message(FATAL_ERROR "No *${CN_SUFFIX}.dll in ${OpenCASCADE_BINARY_DIR}")
endif()
foreach(file IN LISTS cn_dlls)
    string(REPLACE "${CN_SUFFIX}.dll" "" name "${file}")
    add_library(fake-${name} SHARED fake.c)
    set_target_properties(fake-${name} PROPERTIES OUTPUT_NAME "${name}"
        RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/fake" ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/fake-lib")
endforeach()
message(STATUS "${cn_count} empty DLLs with the original names")
