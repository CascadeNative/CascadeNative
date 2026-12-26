# A fake OCCT and a fake FreeType for tests/self-test.ps1: the same library names, almost no code.
# They get their DLL names by the same two mechanisms as the real ones, so a wrong mechanism fails here,
# in seconds, and not after a build of OCCT:
#   freetype   the real freetype-name.cmake of a configuration, through CMAKE_PROJECT_freetype_INCLUDE
#   TK*        CMAKE_SHARED_LIBRARY_SUFFIX in the folder of the toolkit, as OCCT does it
# Nothing of this is ever shipped, and it proves nothing about the real libraries.
cmake_minimum_required(VERSION 3.25)
project(freetype C)
enable_language(CXX)   # scripts/build.ps1 reads the C++ compiler from CMakeCache.txt

set(FIXTURE_SUFFIX "" CACHE STRING "Suffix of the TK* DLLs")
set(FIXTURE_VERSION "" CACHE STRING "The OCCT version that TKernel reports")
set(FIXTURE_TOOLKITS "" CACHE STRING "Names of the fake toolkits; TKernel must be one of them")

add_library(freetype SHARED fixture.c)
target_compile_definitions(freetype PRIVATE IS_FREETYPE)
install(TARGETS freetype RUNTIME DESTINATION bin ARCHIVE DESTINATION lib)

add_compile_definitions("FIXTURE_VERSION=\"${FIXTURE_VERSION}\"")
add_subdirectory(toolkits)
