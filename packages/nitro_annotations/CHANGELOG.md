## 1.0.1

- Coordinated 1.0.1 release; no annotation API changes.

## 1.0.0

- Coordinated 1.0.0 release; no annotation API changes.

## 0.9.3

- Coordinated 0.9.3 release; no changes.

## 0.9.2

- Coordinated 0.9.2 release; no changes.

## 0.9.1

- The SDK floor is Dart 3.7 (was 3.11.3).

## 0.9.0

- Coordinated 0.9.0 release; no changes.

## 0.8.8

- Coordinated 0.8.8 release; no changes.

## 0.8.7

- Coordinated 0.8.7 release; no changes.

## 0.8.6

- Coordinated 0.8.6 release; no changes.

## 0.8.5

- Coordinated 0.8.5 release; no changes.

## 0.8.4

- Coordinated 0.8.4 release; no changes.

## 0.8.3

- Coordinated 0.8.3 release; no changes.

## 0.8.2

- Coordinated 0.8.2 release; no changes.

## 0.8.1

- Coordinated 0.8.1 release; no changes.

## 0.8.0

- Coordinated 0.8.0 release (no annotation API changes).

## 0.7.12

- Version sync with nitro_generator 0.7.12 (no annotation changes).

## 0.7.11

- Version sync with nitro_generator 0.7.11 (no annotation changes).

## 0.7.10

- Version sync with nitro_generator 0.7.10 (no annotation changes).

## 0.7.9

- `@nitroFast` docs: the error slot is now read in debug builds (a native
  throw surfaces during development); profile/release stay a bare call.

## 0.7.8

- Version sync with nitro_generator 0.7.8.

## 0.7.7

- Sync with `nitro_generator` 0.7.7. **Re-run `nitrogen generate`.**
- Docs: `Backpressure` modes describe the Kotlin/Swift producer buffer.

## 0.7.6

Added
- `FutureOr<T>` is accepted where `Future<T>` was: on `@nitroAsync`,
  `@nitroNativeAsync` and `@nitroFast @nitroNativeAsync` methods. The generated
  method returns the value (inline) or the bridge future directly, without an
  `async` wrapper.
- `NitroStream.batchMaxSize` is ignored: `Backpressure.batch` now coalesces
  whatever native emits while Dart is busy, on every backend. The field stays
  for source compatibility.
- `@nitroFast`: synchronous hot-path method — leaf binding, bare body, no
  error-slot check. Supersedes the `...Fast` name suffix (still accepted).
  Composes with `@nitroNativeAsync`: `Future<T>` signature, sync native
  implementation, inline completion without a port.
- `@NitroEntryPoint` / `@nitroEntryPoint`: top-level function runnable in a
  headless engine or spawned isolate; sync, `Future<T>`, `Stream<T>` or `void`.
  Parameters: any by-value type, `void` callbacks, handles/pointers by address,
  custom types.

## 0.7.5

- Ecosystem sync for `nitro_generator` 0.7.5 (spec-hash header stamp, pinned
  formatter). **Re-run `nitrogen generate`.** No changes to this package.

## 0.7.4

- Ecosystem sync for `nitro_generator` 0.7.4 (multi-instance Apple dispatch,
  instance-partitioned streams, web hot-restart helpers).
  **Re-run `nitrogen generate`.** No changes to this package.

## 0.7.3

- Ecosystem sync for `nitrogen_cli` 0.7.3 (web-specific C++ impl, bridge-checksum
  stamp in `build_web.sh`). **Re-run `nitrogen generate`.** No changes to this
  package.

## 0.7.2

- Ecosystem sync for `nitro_generator` 0.7.2. **Re-run `nitrogen generate`.**
  No changes to this package.

## 0.7.1

- Ecosystem sync for `nitro_generator` 0.7.1. **Re-run `nitrogen generate`** —
  the web struct layout changed. No changes to this package.

## 0.7.0

- Version-aligned with the 0.7.0 web release. `WebNativeImpl.wasm` — present
  since 0.5 — is now fully implemented end to end.

# 0.6.1

- **Ecosystem sync** — released alongside `nitro` 0.6.1's `NitroCoalescer.dispose()` fix ([#47](https://github.com/Shreemanarjun/nitro_ecosystem/issues/47)). No changes to this package.

# 0.6.0

- Ecosystem sync for `nitro` 0.6.0. No changes to this package; regenerate to pick up the new bridges.

# 0.5.17

- **Ecosystem sync** — Released alongside `nitro` 0.5.17 and `nitro_generator` 0.5.17 (instance-lifecycle memory-leak fixes: multi-instance weak-cache + GC finalizer, `@nitroNativeAsync` opt-in timeout + guaranteed teardown, iOS/macOS `releaseLib` crash fix). No changes to this package.

# 0.5.16

- **Ecosystem sync** — Released alongside `nitro` 0.5.16 (FFI runtime hot-path performance: faster `List<@HybridRecord>`/string marshalling, fewer per-call allocations; [#31](https://github.com/Shreemanarjun/nitro_ecosystem/issues/31)–[#37](https://github.com/Shreemanarjun/nitro_ecosystem/issues/37)) and `nitro_generator` 0.5.16 (faster `Map<String,T>` encode, lock-free all-C++ instance dispatch, map-parameter type fix). No changes to this package.

# 0.5.15

- **Ecosystem sync** — Released alongside `nitro_generator` 0.5.15 (Swift record initializers no longer use Swift 6.1+-only trailing commas — Xcode ≤ 16.2 compatible, [#22](https://github.com/Shreemanarjun/nitro_ecosystem/issues/22)) and `nitrogen_cli` 0.5.15 (hand-added desktop `pluginClass` entries preserved, [#23](https://github.com/Shreemanarjun/nitro_ecosystem/issues/23)). No functional changes to this package — regenerate and re-link to pick them up.

# 0.5.14

- **Ecosystem sync** — Released alongside `nitrogen_cli` 0.5.14's fixes for the 0.5.13 SPM umbrella-header regression ([#21](https://github.com/Shreemanarjun/nitro_ecosystem/issues/21)) and the reopened Plugin.kt import drop ([#16](https://github.com/Shreemanarjun/nitro_ecosystem/issues/16)). No functional changes to this package — see `nitrogen_cli`'s changelog and re-run `nitrogen link`.

# 0.5.13

The nitro_webgpu feedback batch — two new annotations for handle-heavy FFI libraries:

- **New: `@NitroOwned(release: 'wgpuBufferRelease')`** ([#13](https://github.com/Shreemanarjun/nitro_ecosystem/issues/13)) — pass the owning library's release function and the generated `<symbol>_release` thunk calls it instead of `free()`. Library-owned handles (wgpu, sqlite, …) can now be `@NitroOwned` without corrupting the library's allocator; the bare `@nitroOwned` shorthand keeps the `free()` default. Requirements: the symbol must be an `extern "C"` function taking the handle pointer as its single argument, linked on every platform the module builds for.
- **New: `@mainThread`** ([#19](https://github.com/Shreemanarjun/nitro_ecosystem/issues/19)) — runs the Kotlin/Swift implementation of a method on the platform main/UI thread (Android `SurfaceView`, UIKit, `CAMetalLayer`, …). Re-entrancy safe on both platforms; on a sync method the calling Dart thread blocks until the main thread finishes, so prefer pairing with `@nitroAsync`/`@nitroNativeAsync`. No effect on C++ impls (validator warns). See `nitro_generator`'s changelog for the per-platform dispatch mechanics.

# 0.5.12

- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.12's zero-copy TypedData fixes. No changes to this package — see `nitro_generator`'s changelog.

# 0.5.11

- **Ecosystem sync** — Aligned with `nitrogen_cli` 0.5.11 and `nitro_generator` 0.5.11. No changes to this package — see their changelogs.

# 0.5.10

- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.10's desktop C-bridge fixes ([#9](https://github.com/Shreemanarjun/nitro_ecosystem/issues/9)). No functional changes to this package — see `nitro_generator`'s changelog, and regenerate your plugin to pick it up.
- **Doc update, no code change**: documented `nitrogen link`'s new meaning for the `WindowsNativeImpl.cpp`/`LinuxNativeImpl.cpp` marker types vs. the generic `NativeImpl.cpp` shorthand (see `nitrogen_cli`'s changelog) — writing the platform-specific marker is now also an explicit signal for that platform to get its own implementation file. `NativeImpl.windows` and `WindowsNativeImpl.cpp` (same for Linux) remain `identical()` at the Dart type level, exactly as before; this is purely a `nitrogen`-tooling convention read from your annotation's source text, with no bearing on type-checking behavior.

# 0.5.9

- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.9's `@nitroNativeAsync` error-propagation fix. No functional changes to this package — see `nitro_generator`'s changelog, and regenerate your plugin to pick it up.

# 0.5.8

- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.8's `@nitroNativeAsync` fixes (`Map<String,V>`/`NitroAnyMap` params on Kotlin and Swift, bare `@HybridStruct` returns on Kotlin, and `NitroAnyMap` support on Swift). No functional changes to this package — see `nitro_generator`'s changelog, and regenerate your plugin to pick it up.

# 0.5.7

- **Doc fix** — Corrected a stale doc-comment on `@nitroNativeAsync` quoting the long-outdated "~930 µs → ~146 µs" async overhead figures; see `nitro`'s changelog for the corrected, measured numbers. No functional changes to this package.
- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.7's callback `NativeCallable` leak fix — see its changelog, and regenerate your plugin to pick it up.

# 0.5.6

- **Ecosystem sync** — Aligned with the 0.5.6 release. No changes to this package; the 0.5.6 fix (a JNI global-reference leak on Android zero-copy stream events that aborted the process after ~25 minutes of continuous streaming) is entirely in `nitro_generator`'s generated C++ bridge — see its changelog, and regenerate your plugin to pick it up.

# 0.5.5

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.5.5. No changes to this package; the 0.5.5 fixes are entirely in the desktop C++ (`NativeImpl.cpp` on Windows/Linux) generator path and the `nitrogen link`/`nitrogen doctor` CLI — see `nitro_generator`'s and `nitrogen_cli`'s changelogs for details.

# 0.5.4

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.5.4.

# 0.5.3

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.5.3.

# 0.5.2

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.5.2.

# 0.5.1

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.5.1.

# 0.5.0

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.5.0.

# 0.4.6

- **New Annotations** — Added `@NitroVariant`, `@NitroResult`, `@nitroNativeAsync`, `@zeroCopy`, and `@NitroOwned`.

# 0.4.5

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.4.5.

# 0.4.4

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.4.4.

# 0.4.3

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.4.3.

# 0.4.2

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.4.2.

# 0.4.1

- **Ecosystem sync** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.4.1.

# 0.4.0

- **Ecosystem sync to 0.4.0** — Aligned with `nitro`, `nitro_generator`, and `nitrogen_cli` 0.4.0.

# 0.3.3

- **Improved: Ecosystem Sync** — Synchronized to version 0.3.3.

# 0.3.2

- **Improved: Ecosystem Sync** — Synchronized to version 0.3.2.

# 0.3.1

- **Improved: Ecosystem Sync** — Synchronized to version 0.3.1.
- **New: `macos` field on `@NitroModule`** — `NitroModule` now accepts an optional `macos` parameter (`NativeImpl?`) for macOS platform targeting. Valid values are `NativeImpl.swift` and `NativeImpl.cpp`; `NativeImpl.kotlin` is rejected by `SpecValidator` with `INVALID_MACOS_IMPL`. Omitting `macos` means no macOS bridge is generated (existing behaviour unchanged).

# 0.3.0

- **Improved: Ecosystem Sync**: Synchronized all Nitro packages to version 0.3.0.
- **New: Optional platform targeting in `@NitroModule`** — `ios` and `android` parameters are now optional (`NativeImpl?`). Omitting a platform means no bridge is generated for it, enabling single-platform modules (iOS-only or Android-only).

# 0.2.3

- **Dependency Sync**: Synchronized the Nitro ecosystem to version 0.2.3.

# 0.2.2

- Standardized annotation class metadata for Nitrogen 0.2.2's stable code generation.

# 0.2.1

- Created `nitro_annotations` package to house all Nitro annotations.
- This allows `nitro_generator` to remain a pure Dart package without transitive Flutter dependencies.
