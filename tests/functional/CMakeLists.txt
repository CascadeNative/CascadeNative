# functional.exe: the functions of OCCT and its resources, from the files of the packages. See functional.cpp.
# Built with the SDK (find_package), run beside the files of the Runtime package: scripts/validate.ps1, E7.
cmake_minimum_required(VERSION 3.25)
project(cascadenative_functional CXX)

# The configuration under test, given by scripts/validate.ps1: no default.
if(NOT CN_SUFFIX OR NOT CN_OCCT_VERSION)
    message(FATAL_ERROR "Give -DCN_SUFFIX:STRING=<suffix, for example -cn802> and -DCN_OCCT_VERSION=<OCCT version, for example 8.0.2>")
endif()
string(REGEX REPLACE "^-" "" CN_LINE "${CN_SUFFIX}")

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(OpenCASCADE ${CN_OCCT_VERSION} EXACT CONFIG REQUIRED)
message(STATUS "OpenCASCADE from ${OpenCASCADE_DIR}")

add_executable(functional functional.cpp)
target_include_directories(functional PRIVATE "${OpenCASCADE_INCLUDE_DIR}")
target_compile_definitions(functional PRIVATE UNICODE _UNICODE NOMINMAX
    "CN_SUFFIX=\"${CN_SUFFIX}\"" "CN_SUFFIX_W=L\"${CN_SUFFIX}\"" "CN_LINE_W=L\"${CN_LINE}\"")
target_compile_options(functional PRIVATE /utf-8 /EHsc)
# Every library that the checks use. TKMeshVS and TKD3DHost only when the SDK has them.
set(cn_libraries
    TKernel TKMath TKG2d TKG3d TKGeomBase TKBRep TKGeomAlgo TKTopAlgo TKPrim TKBO TKBool TKHLR TKFillet TKOffset
    TKMesh TKShHealing TKCDF TKLCAF TKCAF TKBinL TKBin TKXmlL TKXml TKXCAF TKDE TKXSBase TKDESTEP TKDEIGES TKDESTL
    TKDEVRML TKDEOBJ TKDEGLTF TKDEPLY TKRWMesh TKService TKV3d TKOpenGl)
foreach(optional TKMeshVS TKD3DHost)
    if(TARGET ${optional})
        list(APPEND cn_libraries ${optional})
    endif()
endforeach()
target_link_libraries(functional PRIVATE ${cn_libraries})
