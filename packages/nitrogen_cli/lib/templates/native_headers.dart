// Canonical `nitro.h` content. Written unconditionally to every location that
// needs it so all translation units share the same typedef with the correct
// `NITRO_ERROR_DEFINED` guard (prevents "Typedef redefinition" errors).
const String nitroHContent = r'''#pragma once

#include <stdint.h>
#include <stdbool.h>

#if _WIN32
#define NITRO_EXPORT __declspec(dllexport)
#else
#define NITRO_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

#ifdef __cplusplus
extern "C" {
#endif

#ifndef NITRO_ERROR_DEFINED
#define NITRO_ERROR_DEFINED
typedef struct {
  int8_t hasError;
  const char* name;
  const char* message;
  const char* code;
  const char* stackTrace;
} NitroError;
#endif

#ifdef __cplusplus
}
#endif
''';

/// Portable self-contained `dart_api_dl.c` for SPM targets.
///
/// This is the complete Dart VM DL API implementation inlined so the SPM
/// target has no dependency on an external path. Header files (dart_api_dl.h,
/// dart_version.h, internal/dart_api_dl_impl.h) must exist in the SPM
/// target's `include/` directory — `nitrogen link` writes them there.
/// Compiled as plain C (not C++) by SPM because of the `.c` extension.
const String bundledDartApiDlContent =
    r'''/*
 * Copyright (c) 2020, the Dart project authors.  Please see the AUTHORS file
 * for details. All rights reserved. Use of this source code is governed by a
 * BSD-style license that can be found in the LICENSE file.
 */

/* Bundled by nitrogen — full self-contained implementation, no external path. */
#include "dart_api_dl.h"               /* NOLINT */
#include "dart_version.h"              /* NOLINT */
#include "internal/dart_api_dl_impl.h" /* NOLINT */

#include <stdio.h>
#include <string.h>

/* Weak: this file is copied into every nitro plugin, and two SPM plugins in one
 * app link their .o files together (GitHub #61). Identical copies coalesce. */
#if defined(_MSC_VER)
#define NITRO_DL_WEAK
#else
#define NITRO_DL_WEAK __attribute__((weak))
#endif

#define DART_API_DL_DEFINITIONS(name, R, A) NITRO_DL_WEAK name##_Type name##_DL = NULL;

DART_API_ALL_DL_SYMBOLS(DART_API_DL_DEFINITIONS)
DART_API_DEPRECATED_DL_SYMBOLS(DART_API_DL_DEFINITIONS)

#undef DART_API_DL_DEFINITIONS

typedef void* DartApiEntry_function;

NITRO_DL_WEAK DartApiEntry_function FindFunctionPointer(const DartApiEntry* entries,
                                          const char* name) {
  while (entries->name != NULL) {
    if (strcmp(entries->name, name) == 0) return entries->function;
    entries++;
  }
  return NULL;
}

DART_EXPORT NITRO_DL_WEAK void Dart_UpdateExternalSize_Deprecated(
    Dart_WeakPersistentHandle object, intptr_t external_size) {
  printf("Dart_UpdateExternalSize is a nop, it has been deprecated\n");
}

DART_EXPORT NITRO_DL_WEAK void Dart_UpdateFinalizableExternalSize_Deprecated(
    Dart_FinalizableHandle object,
    Dart_Handle strong_ref_to_object,
    intptr_t external_allocation_size) {
  printf("Dart_UpdateFinalizableExternalSize is a nop, "
         "it has been deprecated\n");
}

NITRO_DL_WEAK intptr_t Dart_InitializeApiDL(void* data) {
  DartApi* dart_api_data = (DartApi*)data;

  if (dart_api_data->major != DART_API_DL_MAJOR_VERSION) {
    return -1;
  }

  const DartApiEntry* dart_api_function_pointers = dart_api_data->functions;

#define DART_API_DL_INIT(name, R, A)                                           \
  name##_DL =                                                                  \
      (name##_Type)(FindFunctionPointer(dart_api_function_pointers, #name));
  DART_API_ALL_DL_SYMBOLS(DART_API_DL_INIT)
#undef DART_API_DL_INIT

#define DART_API_DEPRECATED_DL_INIT(name, R, A)                                \
  name##_DL = name##_Deprecated;
  DART_API_DEPRECATED_DL_SYMBOLS(DART_API_DEPRECATED_DL_INIT)
#undef DART_API_DEPRECATED_DL_INIT

  return 0;
}

''' +
    androidNoDemangleStub;

/// Tail of every `dart_api_dl.c` copy (nitro's `src/native` one included):
/// keeps libc++abi's demangler out of an Android plugin library (#68).
const String androidNoDemangleStub = r'''
/* Android links libc++ statically into each plugin library, and its default
 * terminate handler is the one caller of __cxa_demangle: that call alone pulls
 * the whole demangler (about 170 KB per ABI) into the library. This definition
 * keeps it out and hands the name back unchanged, in a buffer the caller frees
 * as usual, so a caller that never checks the result still gets a string. The
 * visible change: names stay mangled, e.g. an uncaught C++ exception aborts
 * with St13runtime_error in the log. Build with -DNITRO_KEEP_DEMANGLER if your
 * own native code needs readable names from abi::__cxa_demangle. */
#if defined(__ANDROID__) && !defined(NITRO_KEEP_DEMANGLER)
#include <stdlib.h>
#ifdef __cplusplus
extern "C"
#endif
__attribute__((weak, visibility("hidden"))) char* __cxa_demangle(
    const char* mangled, char* out, size_t* length, int* status) {
  if (mangled == NULL || (out != NULL && length == NULL)) {
    if (status) *status = -3;
    return NULL;
  }
  size_t need = strlen(mangled) + 1;
  if (out == NULL || *length < need) {
    out = (char*)realloc(out, need);
    if (out == NULL) {
      if (status) *status = -1;
      return NULL;
    }
    if (length) *length = need;
  }
  memcpy(out, mangled, need);
  if (status) *status = 0;
  return out;
}
#endif
''';
