# Included by FreeType's own project() call. Only the DLL gets a new name; freetype.lib keeps its name.
cmake_language(DEFER CALL set_target_properties freetype PROPERTIES RUNTIME_OUTPUT_NAME freetype-cn802)
