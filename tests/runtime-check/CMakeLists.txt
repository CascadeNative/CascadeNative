# The diagnostic of the SDK (cascadenative/runtime_check.h) as a kit would call it. It does not link to OCCT: it
# loads the libraries of the folder that it is given. INCLUDE: the include folder of the SDK.
cmake_minimum_required(VERSION 3.25)
project(cascadenative_runtime_check CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
add_executable(runtime-check main.cpp)
target_include_directories(runtime-check PRIVATE "${INCLUDE}")
target_compile_options(runtime-check PRIVATE /W4 /WX /permissive-)
