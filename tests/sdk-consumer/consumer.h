// The contract between sdk-consumer.exe and cn-consumer.dll. No OCCT type crosses it.
#pragma once

// Called once for each check. The texts are UTF-8 and valid only during the call.
using CnReport = void (*)(void* context, const char* name, bool passed, const char* detail);

// Runs every check. "folder" is a writable folder for temporary files, in UTF-8.
using CnRun = void (*)(const char* folder, CnReport report, void* context);

inline constexpr const char* CnRunName = "cn_consumer_run";
