# Open CASCADE Technology 8.0.2 for CascadeNative, configuration occt-8.0.2 (ABI line cn802).
# Every option is explicit: nothing is left to an OCCT default. Why each one is set: README.md.

if(NOT VCPKG_LIBRARY_LINKAGE STREQUAL "dynamic")
    message(FATAL_ERROR "CascadeNative ships OCCT as shared libraries (LGPL-2.1). Use the x64-windows-cascadenative triplet.")
endif()

vcpkg_from_github(
    OUT_SOURCE_PATH SOURCE_PATH
    REPO Open-Cascade-SAS/OCCT
    REF V8_0_2
    SHA512 f6ab81a28ea2779c15a7e4d6fca7ee999a82b17bcfab13192b6fe335be9d4c1f5ef074cbca638ca755049d8bfcfef79e4e758a421f592468c5089a70befad3b7
    HEAD_REF master
)

# Every toolkit of the five non-graphical OCCT modules, and of the Visualization module except the two
# that need a large external library: TKOpenGles (EGL and OpenGL ES, for example ANGLE) and TKIVtk (VTK).
# OCCT's CMake adds TKService and TKV3d itself (pulled by TKXCAF). Not built: the Draw test harness.
# The reason of each exclusion: docs/SUPPORTED-FEATURES.md.
set(CN_OCCT_TOOLKITS
    # FoundationClasses
    TKernel TKMath
    # ModelingData
    TKG2d TKG3d TKGeomBase TKBRep
    # ModelingAlgorithms
    TKGeomAlgo TKTopAlgo TKPrim TKBO TKBool TKHLR TKHelix TKFillet TKOffset TKFeat
    TKMesh TKXMesh TKShHealing TKExpress
    # ApplicationFramework
    TKCDF TKLCAF TKCAF TKBinL TKXmlL TKBin TKXml TKStdL TKStd TKTObj TKBinTObj TKXmlTObj TKVCAF
    # DataExchange
    TKDE TKXSBase TKDESTEP TKDEIGES TKDESTL TKDEVRML TKDECascade TKDEOBJ TKDEGLTF TKDEPLY
    TKXCAF TKXmlXCAF TKBinXCAF TKRWMesh
    # Visualization
    TKOpenGl TKMeshVS TKD3DHost
)
# Space-separated: OCCT splits it with separate_arguments(); a ";" would split the vcpkg option list instead.
list(JOIN CN_OCCT_TOOLKITS " " CN_OCCT_TOOLKITS_ARG)

vcpkg_cmake_configure(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        # Library form and language
        -DBUILD_LIBRARY_TYPE=Shared
        -DBUILD_CPP_STANDARD=C++20
        -DBUILD_RELEASE_DISABLE_EXCEPTIONS=OFF
        -DBUILD_OPT_PROFILE=Default
        -DBUILD_USE_PCH=OFF
        -DBUILD_WITH_DEBUG=OFF
        -DBUILD_FORCE_RelWithDebInfo=OFF
        -DBUILD_ENABLE_FPE_SIGNAL_HANDLER=OFF
        # The name of every DLL, also inside the binaries. The .lib files and CMake targets keep their names.
        -DBUILD_SHARED_LIBRARY_NAME_POSTFIX=-cn802
        -DUSE_MMGR_TYPE=NATIVE
        # What is built: no whole module, only the listed toolkits and their dependencies
        -DBUILD_MODULE_FoundationClasses=OFF
        -DBUILD_MODULE_ModelingData=OFF
        -DBUILD_MODULE_ModelingAlgorithms=OFF
        -DBUILD_MODULE_Visualization=OFF
        -DBUILD_MODULE_ApplicationFramework=OFF
        -DBUILD_MODULE_DataExchange=OFF
        -DBUILD_MODULE_Draw=OFF
        "-DBUILD_ADDITIONAL_TOOLKITS=${CN_OCCT_TOOLKITS_ARG}"
        # Third-party products: FreeType (text to shape, font lookup), RapidJSON (glTF, OBJ, PLY) and Draco
        # (compressed glTF meshes, a static library: see the triplet), from this port's dependencies;
        # OpenGL and Direct3D 9 (TKD3DHost) from Windows. Images go through Windows (WIC), not FreeImage.
        -DUSE_FREETYPE=ON
        -DUSE_RAPIDJSON=ON
        -DUSE_OPENGL=ON
        -DUSE_GLES2=OFF
        -DUSE_D3D=ON
        -DUSE_TBB=OFF
        -DUSE_VTK=OFF
        -DUSE_FREEIMAGE=OFF
        -DUSE_FFMPEG=OFF
        -DUSE_OPENVR=OFF
        -DUSE_DRACO=ON
        -DUSE_EIGEN=OFF
        -DUSE_TK=OFF
        -DUSE_XLIB=OFF
        # Not shipped
        -DBUILD_GTEST=OFF
        -DBUILD_RESOURCES=OFF
        -DBUILD_DOC_Overview=OFF
        -DBUILD_YACCLEX=OFF
        -DBUILD_INCLUDE_SYMLINK=OFF
        -DINSTALL_TEST_CASES=OFF
        # OCCT's vcpkg integration: third-party products through find_package (as OCCT's own port)
        -DBUILD_USE_VCPKG=ON
        -DINSTALL_DIR_LAYOUT=Vcpkg
        -DINSTALL_DIR_SCRIPT=share/trash
        -DINSTALL_DIR_DOC=share/trash
    MAYBE_UNUSED_VARIABLES
        BUILD_MODULE_Draw
        USE_XLIB
)

vcpkg_cmake_install()
vcpkg_copy_pdbs()

# OpenCASCADEConfig.cmake keeps a branch for use from the build tree. It is never taken in
# the installed file ("if (TRUE)"), but it holds absolute paths of the build machine:
# replace them so that every machine installs the same file.
set(CN_OCCT_CONFIG "${CURRENT_PACKAGES_DIR}/share/opencascade/OpenCASCADEConfig.cmake")
vcpkg_replace_string("${CN_OCCT_CONFIG}" "${SOURCE_PATH}" "OCCT_SOURCE_TREE_NOT_INSTALLED")
vcpkg_replace_string("${CN_OCCT_CONFIG}" "${CURRENT_BUILDTREES_DIR}" "OCCT_BUILD_TREE_NOT_INSTALLED")

file(REMOVE_RECURSE
    "${CURRENT_PACKAGES_DIR}/share/trash"
    "${CURRENT_PACKAGES_DIR}/share/opencascade/samples"
)

# OCCT installs only Units.dat of UnitsAPI; its other files are the unit tables that UnitsAPI reads at run
# time through CSF_CurrentUnits and CSF_MDTVCurrentUnits. Install the whole folder, like the others.
file(INSTALL "${SOURCE_PATH}/resources/UnitsAPI/" DESTINATION "${CURRENT_PACKAGES_DIR}/share/opencascade/UnitsAPI")

vcpkg_install_copyright(
    FILE_LIST
        "${SOURCE_PATH}/LICENSE_LGPL_21.txt"
        "${SOURCE_PATH}/OCCT_LGPL_EXCEPTION.txt"
)
