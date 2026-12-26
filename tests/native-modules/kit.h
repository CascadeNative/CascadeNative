// The C contract of the two test modules: what a kit exposes to its own .NET code or to a native host.
// Only pointers and numbers cross it. A shape made by A may be given to B, and is freed by A.
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#ifdef CN_KIT_BUILD
#define CN_KIT_API __declspec(dllexport)
#else
#define CN_KIT_API __declspec(dllimport)
#endif

// Module A, cn-kit-a.dll: modelling.
CN_KIT_API const char* cn_kit_a_version(void);           // OCCT_Version_String_Complete() of the TKernel it uses
CN_KIT_API const char* cn_kit_a_error(void);             // the last error of this thread, or ""
CN_KIT_API double cn_kit_a_fillet_volume(double* expected); // a box with rounded edges; < 0 on error
CN_KIT_API void* cn_kit_a_make_box(double x, double y, double z); // a new shape, or 0 on error
CN_KIT_API double cn_kit_a_volume(const void* shape);
CN_KIT_API void cn_kit_a_free(void* shape);
CN_KIT_API int cn_kit_a_live_shapes(void);               // shapes made and not freed yet
CN_KIT_API void* cn_kit_a_tkernel(void);                 // the module handle of the TKernel it uses

// Module B, cn-kit-b.dll: text with FreeType, mesh and the OpenGL driver.
CN_KIT_API const char* cn_kit_b_version(void);
CN_KIT_API const char* cn_kit_b_error(void);
CN_KIT_API int cn_kit_b_text(const char* folder, int* faces, int* wires); // "A8" as shapes; 0 on error
CN_KIT_API int cn_kit_b_mesh_triangles(const void* shape); // meshes a shape of A; < 0 on error
CN_KIT_API int cn_kit_b_opengl(void);                    // 1: the driver was created, nothing drawn
CN_KIT_API void* cn_kit_b_tkernel(void);

#ifdef __cplusplus
}
#endif
