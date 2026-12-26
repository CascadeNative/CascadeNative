# CascadeNative (HorsTheCode), MIT license. Included at the end of OpenCASCADEConfig.cmake, after the targets.
#
# 1. OCCT gives its compile definitions only for the configuration Release, the one that it was built with. The same
#    libraries are used by RelWithDebInfo, MinSizeRel, Debug and every other configuration, so its headers need the
#    same definitions there. (No generator expression with CONFIG: for a property of an imported target CMake asks for
#    the configuration of the library, which is always Release.)
# 2. A target that links to OCCT with an incompatible C++ runtime does not compile: cascadenative/abi_check.h.
# 3. Two headers of TKDEGLTF include RapidJSON. Its headers are in their own folder, as system headers: a project
#    that has its own RapidJSON finds its own first.
if(TARGET TKernel)
  get_property(_cn_done TARGET TKernel PROPERTY CASCADENATIVE_SDK)
  if(NOT _cn_done)
    set_property(TARGET TKernel PROPERTY CASCADENATIVE_SDK TRUE)
    foreach(_cn_macro IN ITEMS @MACROS@)
      set_property(TARGET TKernel APPEND PROPERTY INTERFACE_COMPILE_DEFINITIONS "${_cn_macro}")
    endforeach()
    unset(_cn_macro)
    if(MSVC)
      set_property(TARGET TKernel APPEND PROPERTY INTERFACE_COMPILE_OPTIONS "$<$<COMPILE_LANGUAGE:CXX>:/FI${OpenCASCADE_INCLUDE_DIR}/cascadenative/abi_check.h>")
    else()
      message(WARNING "These OCCT libraries are built with MSVC v14x. The compiler ${CMAKE_CXX_COMPILER_ID} is not supported.")
    endif()
  endif()
  unset(_cn_done)
endif()
if(TARGET TKDEGLTF)
  get_filename_component(_cn_rapidjson "${CMAKE_CURRENT_LIST_DIR}/../../third-party/include" ABSOLUTE)
  set_property(TARGET TKDEGLTF APPEND PROPERTY INTERFACE_SYSTEM_INCLUDE_DIRECTORIES "${_cn_rapidjson}")
  set_property(TARGET TKDEGLTF APPEND PROPERTY INTERFACE_INCLUDE_DIRECTORIES "${_cn_rapidjson}")
  unset(_cn_rapidjson)
endif()
