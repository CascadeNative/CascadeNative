foreach(toolkit IN LISTS FIXTURE_TOOLKITS)
    add_library(${toolkit} SHARED ../fixture.c)
    target_compile_definitions(${toolkit} PRIVATE FUNCTION=${toolkit}_Function)
    if(toolkit STREQUAL "TKernel")
        target_compile_definitions(${toolkit} PRIVATE IS_TKERNEL)
    else()
        target_link_libraries(${toolkit} PRIVATE TKernel)
    endif()
    if(toolkit STREQUAL "TKService")
        target_compile_definitions(${toolkit} PRIVATE IS_TKSERVICE)
        target_link_libraries(${toolkit} PRIVATE freetype)
    endif()
    install(TARGETS ${toolkit} RUNTIME DESTINATION bin ARCHIVE DESTINATION lib)
endforeach()

# A TKernel that every check must refuse: a function less, the debug runtime and an unplanned import.
add_library(broken SHARED ../fixture.c)
target_compile_definitions(broken PRIVATE IS_TKERNEL IS_BROKEN)
target_link_libraries(broken PRIVATE version)
set_target_properties(broken PROPERTIES OUTPUT_NAME TKernel MSVC_RUNTIME_LIBRARY MultiThreadedDebugDLL
    RUNTIME_OUTPUT_DIRECTORY broken ARCHIVE_OUTPUT_DIRECTORY broken)
install(TARGETS broken RUNTIME DESTINATION broken)

set(CMAKE_SHARED_LIBRARY_SUFFIX "${FIXTURE_SUFFIX}${CMAKE_SHARED_LIBRARY_SUFFIX}")
