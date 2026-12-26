# An independent user of the SDK: only find_package and the unpacked SDK folder, no vcpkg.
#
#   cn-consumer.dll    uses OCCT, like the native library of a kit
#   sdk-consumer.exe   does not link to OCCT: it loads cn-consumer.dll the way a kit is loaded
#
# If the program linked to OCCT, Windows would load OCCT before main() and later tests, which first load
# the files of somebody else, would prove nothing.
cmake_minimum_required(VERSION 3.25)
project(cascadenative_sdk_consumer CXX)

# The configuration under test, given by scripts/validate.ps1: no default, so that a test never checks a
# version that it was not asked to check.
if(NOT DEFINED CN_SUFFIX OR NOT CN_OCCT_VERSION)
    message(FATAL_ERROR "Give -DCN_SUFFIX:STRING=<suffix, for example -cn802> and -DCN_OCCT_VERSION=<OCCT version, for example 8.0.2>")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# The program first: the OCCT package adds its macros to every target that comes after it.
add_executable(sdk-consumer main.cpp)
target_compile_definitions(sdk-consumer PRIVATE UNICODE _UNICODE NOMINMAX "CN_SUFFIX=\"${CN_SUFFIX}\"")
target_link_libraries(sdk-consumer PRIVATE bcrypt)
add_dependencies(sdk-consumer cn-consumer)

find_package(OpenCASCADE ${CN_OCCT_VERSION} EXACT CONFIG REQUIRED)
message(STATUS "OpenCASCADE from ${OpenCASCADE_DIR}")

add_library(cn-consumer SHARED consumer.cpp)
target_include_directories(cn-consumer PRIVATE "${OpenCASCADE_INCLUDE_DIR}")
target_link_libraries(cn-consumer PRIVATE
    TKernel TKMath TKG2d TKG3d TKGeomBase TKBRep       # geometry
    TKTopAlgo TKPrim TKBO TKFillet TKMesh              # modelling
    TKCDF TKLCAF TKCAF TKBinL TKBin                    # OCAF
    TKXCAF TKRWMesh TKDEGLTF                           # glTF
    TKService TKV3d TKOpenGl                           # text and display
)

# Windows finds the dependencies of cn-consumer.dll beside it: same folder as in the output of a .NET program.
add_custom_command(TARGET cn-consumer POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -E copy_directory "${OpenCASCADE_BINARY_DIR}" "$<TARGET_FILE_DIR:cn-consumer>"
    VERBATIM)
