# E6.6: a kit that asks for another OCCT must not configure with this SDK. CMake must stop and name the
# version of the SDK. 9.9.9 is no OCCT version: the test does not depend on the configuration.
cmake_minimum_required(VERSION 3.25)
project(cascadenative_wrong_sdk NONE)
find_package(OpenCASCADE 9.9.9 EXACT CONFIG REQUIRED)
