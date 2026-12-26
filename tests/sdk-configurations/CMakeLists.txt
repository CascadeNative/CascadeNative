# One DLL-using program for every configuration and C++ runtime: scripts of tests/sdk-check.ps1 choose them.
# Only find_package and the SDK folder. PCH=ON: with a precompiled header, which also uses /FI.
cmake_minimum_required(VERSION 3.25)
project(cascadenative_sdk_configurations CXX)
if(NOT CXX_STANDARD)
    set(CXX_STANDARD 20)
endif()
set(CMAKE_CXX_STANDARD ${CXX_STANDARD})
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(OpenCASCADE ${CN_OCCT_VERSION} EXACT CONFIG REQUIRED)
# A second call in the same folder, as from a sub-project, must change nothing.
find_package(OpenCASCADE ${CN_OCCT_VERSION} EXACT CONFIG REQUIRED)
add_executable(configuration main.cpp)
target_link_libraries(configuration PRIVATE TKPrim TKBRep TKDEGLTF)
if(PCH)
    target_precompile_headers(configuration PRIVATE <string> <vector>)
endif()
