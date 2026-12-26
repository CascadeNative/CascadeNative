// One source for every fake library: see CMakeLists.txt.
#if defined(IS_FREETYPE)

__declspec(dllexport) int FT_Init_FreeType(void) { return 0; }

#elif defined(IS_TKERNEL)

__declspec(dllexport) const char* OCCT_Version_String_Complete(void) { return FIXTURE_VERSION; }
#if defined(IS_BROKEN)
__declspec(dllimport) unsigned long __stdcall GetFileVersionInfoSizeW(const unsigned short*, unsigned long*);
__declspec(dllexport) int Other_Function(void) { return (int)GetFileVersionInfoSizeW(L"", 0); }
#else
__declspec(dllexport) int FUNCTION(void) { return 1; }
#endif

#else

__declspec(dllimport) int TKernel_Function(void);
#if defined(IS_TKSERVICE)
__declspec(dllimport) int FT_Init_FreeType(void);
__declspec(dllexport) int FUNCTION(void) { return TKernel_Function() + FT_Init_FreeType(); }
#else
__declspec(dllexport) int FUNCTION(void) { return TKernel_Function(); }
#endif

#endif
