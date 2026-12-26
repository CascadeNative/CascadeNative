# Runs a portfile without vcpkg and writes what it asks for, one item per line. Builds nothing.
#   cmake -DPORTFILE=<portfile.cmake> -DOUTPUT=<file> -DWORK=<empty folder> -P port-options.cmake
set(VCPKG_LIBRARY_LINKAGE dynamic)
set(CURRENT_PACKAGES_DIR "${WORK}/packages")
set(CURRENT_BUILDTREES_DIR "${WORK}/buildtrees")

function(vcpkg_from_github)
    cmake_parse_arguments(PARSE_ARGV 0 arg "" "OUT_SOURCE_PATH;REPO;REF;SHA512;HEAD_REF" "PATCHES")
    file(APPEND "${OUTPUT}" "source ${arg_REPO} ${arg_REF} ${arg_SHA512}\n")
    foreach(patch IN LISTS arg_PATCHES)
        file(APPEND "${OUTPUT}" "patch ${patch}\n")
    endforeach()
    file(MAKE_DIRECTORY "${WORK}/source/resources/UnitsAPI")   # the portfile installs this folder
    set(${arg_OUT_SOURCE_PATH} "${WORK}/source" PARENT_SCOPE)
endfunction()

function(vcpkg_cmake_configure)
    cmake_parse_arguments(PARSE_ARGV 0 arg "" "SOURCE_PATH" "OPTIONS;OPTIONS_RELEASE;OPTIONS_DEBUG;MAYBE_UNUSED_VARIABLES")
    foreach(option IN LISTS arg_OPTIONS)
        if(option MATCHES "^-DBUILD_ADDITIONAL_TOOLKITS=(.*)$")
            string(REPLACE " " ";" toolkits "${CMAKE_MATCH_1}")
            foreach(toolkit IN LISTS toolkits)
                file(APPEND "${OUTPUT}" "toolkit ${toolkit}\n")
            endforeach()
        else()
            file(APPEND "${OUTPUT}" "option ${option}\n")
        endif()
    endforeach()
endfunction()

# These do not change what is compiled.
foreach(name vcpkg_cmake_install vcpkg_copy_pdbs vcpkg_replace_string vcpkg_install_copyright)
    cmake_language(EVAL CODE "function(${name})\nendfunction()")
endforeach()

include("${PORTFILE}")
