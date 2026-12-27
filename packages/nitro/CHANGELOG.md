## 1.1.0

- **New (`NitroWarmup`):** opt-in `NitroWarmup.schedule(tasks, delay: ...)` schedules module warmup tasks after the specified timer delay (not tied to a frame; callers that need first-frame ordering should schedule from a post-frame callback); the returned handle cancels pending work, and synchronous or asynchronous task failures are isolated and logged at verbose level.
- **Fix (mixed instance-id layouts):** `NitroInstanceRegistry` keeps legacy 47-bit-local and packed 53-bit registrations in separate layout slots, so old and newly generated plugins can coexist safely when numeric IDs collide. New generated impls tag `packed53Layout`.
- **Perf (shared lazy bootstrap):** generated Dart bridges call `NitroRuntime.ensureBridgeInitialized` so a module's Dart API DL init, ABI check and checksum check run once per `libName|checksum` instead of per instance; failed checks remain retryable and `releaseLib` clears the cache. Web keeps the same runtime surface.

## 1.0.0

Coordinated 1.0.0 release. Regenerate with `nitro_generator` 1.0.0 and re-run `nitrogen link`; see the generator changelog for wire and generated-C++ migration notes.

- **Breaking (wire):** `DateTime` crosses the bridge as `int64_t` **microseconds since epoch** everywhere (sync, `@nitroAsync`, `@nitroNativeAsync`, callbacks, streams, struct fields, native and web). Swift `Date` conversion uses documented ±2^32 s exact range with deterministic rounding/clamping outside it. Update hand-written native implementations that read or write raw `int64_t` dates.
- **Breaking (C++ / Swift / web generated symbols):** Foundation-colliding C/C++ type names (`Point`, `Size`, `Rect`, `Style`, `Duration`, …) are module-prefixed (`geo_Point`, `geo_Style`, …) with module-scoped include guards, enum constants and helper names. Generated headers can follow Foundation/UIKit imports.
- **New (`@NitroCustomType`):** one `NitroByteCodec<T>` contract (`encode`/`decode`) is implemented by `NitroWireCodec<T>`; `NitroFfiCodec<T>` remains the native alias extending `NitroWireCodec`, so one codec works across native FFI and web.
- **New (`@NitroResult`, maps, containers):** `@NitroResult` carries maps, custom types, structs, records, variants, typed data and nullable values; `Map<String, V>` and `NitroAnyMap` work as properties and stream items on all backends, including nullable/dynamic values and native-async completion.
- **New (`AnyNativeObject`):** instance ids are packed as `[16-bit module scope][47-bit local id]` with `-1` preserved for null, reducing cross-module registry collisions (the 16-bit scope is a truncated module hash, so distinct modules can still share a scope).
- **New (streams / structs):** `Stream<Map<String, V>>`, `Stream<NitroAnyMap>`, `Stream<AnyNativeObject>` and nullable/compound `Stream<@HybridStruct>` round-trip on Dart FFI, web, Swift and Kotlin/JNI; non-flat `@HybridStruct` fields (nested struct, map, `NitroAnyMap`, record, variant, custom type) are cloned/released correctly and packed/unpacked by JNI.
- **Fix (ownership):** `LazyRecordList` and other consuming decoders own their record buffers without double-freeing; late completion results invoke the drop hook and free owned resources; Swift struct shadows free owned fields on failed stream posts.
- **Fix (concurrent release):** stream `uncoalesce` waits for an in-flight synchronous post before releasing, so an owned item is never delivered after the release sentinel.
- **Performance:** worker-pool async dispatch, native `@nitroResult`/`@zeroCopy`/map/NativeHandle/AnyNativeObject/custom-type dispatch, direct Swift async stubs, inline same-thread `@nitroNativeAsync` capture, Kotlin executor/batching reductions, and web JS-backed zero-copy buffers cut async/FFI latency across platforms; benchmark harness now includes pure-Dart reference tiers and verified cross-tier hashes.

## 0.9.3

- **Perf (native async):** synchronous completions posted during the native call are captured inline through the completion slot (`takeInline`), even when `nativeAsyncSpinUs` is `0`. Same-thread `@nitroNativeAsync` calls now skip the port message and isolate wake entirely (macOS ~11 → ~0.7 µs, Android emulator ~137 → ~0.8 µs); a busy-spin window is still opt-in for genuinely asynchronous completions. No busy-loop is added.
- **Changed (Android, #68):** `src/native/dart_api_dl.c` defines `__cxa_demangle` on Android, which keeps libc++'s name demangler (about 170 KB per ABI) out of a plugin library built by the native-assets hook. It hands the name back unchanged, so an uncaught C++ exception aborts with the mangled type name in the log. Compile with `-DNITRO_KEEP_DEMANGLER` to opt out. Plugins built with CMake get the same through `nitrogen link` (nitrogen_cli 0.9.3).

## 0.9.2

- **Perf:** the bridge's worker pool starts a thread when queued work finds no idle one (up to the same cap of 4) instead of all of them on the first async call. A module's first async call is 25% faster on macOS and 3× faster on an Android emulator (C++: 495 → 169 µs). Re-run `nitrogen link` to refresh the vendored header.
- **Fix:** `Pointer<NitroOptInt64/Float64/Bool>.decoded` returns null for a null pointer instead of reading address 0.

## 0.9.1

- **Fix:** runs from Dart 3.7 / Flutter 3.29 (was 3.11.3 / 3.35). `meta` is `^1.16.0`, which Flutter 3.29–3.35 pin, so those apps can add Nitro. Generating still needs Dart 3.11.

## 0.9.0

- Released with nitro_generator 0.9.0, which has breaking changes for hand-written Swift and C++ (see its changelog). Move every Nitro plugin in an app to `^0.9.0` together and regenerate.
- **New (Dart-only macOS):** `NitroRuntime.loadLib` opens `lib<name>.dylib` when the bridge is not linked into the process, so `dart run`, `dart test` and `dart compile exe` work on macOS as on Linux and Windows.
- **Perf:** a typed-data field (`Uint8List`, `Float32List`, …) of a returned `@HybridRecord` is a view of the record's buffer, not a copy, from 8 KiB up: 1 MiB `Uint8List` 192 → 51 µs, peak memory 4× → 2× (AOT, macOS). Regenerate with nitro_generator 0.9.0.
- **Perf:** ASCII string fields decode 3× faster and encode 30% faster; `List<int>` / `List<double>` / `List<bool>` fields encode 2.7× faster and decode 1.3–1.9× faster. Regenerate for the list gains.
- **Fix:** a `@zeroCopy` typed-data return that was the result of `Isolate.run` / `compute` pointed at freed memory. Regenerate.
- **Fix:** a record string field starting with U+FEFF lost it on decode.
- `RecordWriter` no longer keeps a scratch buffer over 4 MiB between records.
- New `RecordReader.fromNative(ptr, adopt:)`, `readBlobView()`, `RecordReader.keptAlive`, `RecordReader.lendMinBytes` (8 KiB), and whole-list `writeIntList` / `writeDoubleList` / `writeBoolList` / `readIntList` / `readDoubleList` / `readBoolList`.

## 0.8.8

- **Fix (Android):** an async call could never complete, or complete with the wrong value (a Dart VM bug with compressed pointers). Re-run `nitrogen link`.
- **Fix:** a callback invoked inside an async method could arrive after its future completed (since 0.7.10). Needs nitro_generator 0.8.8.

## 0.8.7

- Coordinated 0.8.7 release; no changes.

## 0.8.6

- Coordinated 0.8.6 release; no changes.

## 0.8.5

- **Fix (#61):** the vendored `dart_api_dl.c` now defines its `Dart_*_DL` symbols and `Dart_InitializeApiDL` weakly (MSVC-guarded). Two or more nitro plugins in one iOS/macOS Swift Package Manager app previously failed to link with "duplicate symbol" errors; the linker now coalesces the identical copies. Android/Linux (separate shared libraries) and Windows (separate DLLs) were unaffected. Re-run `nitrogen link` to pick it up.

## 0.8.4

- **Add `NitroBuffer`** — a reusable native-backed buffer (web twin included). Build a per-frame payload into its `bytes` / `view(n)` and hand it to a `@zeroCopy` `TypedData` parameter: it crosses the bridge by pointer, no copy, on every path. A native-owned `@zeroCopy` return is pointer-only too. A plain Dart-heap `Uint8List` is still copied as before. A/B through the real runtime (AOT, 4 MB param): ~114 µs copied → ~0.7 µs pass-through. See `tool/zero_copy_param_bench.dart`.
- **Worker pool** now stores jobs in a move-only inline callable instead of `std::function`, removing a heap allocation per `@nitroAsync` dispatch. Under concurrent dispatch (where the producer allocates and a worker frees, defeating per-thread allocator caches) pool throughput is ~1.5–2× higher; single-call latency is unchanged.

## 0.8.3

- `@nitroAsync` isolate pool is now automatic and adaptive: a central work-queue over workers that start at one, grow (demand-proportionally) toward the CPU count under load, and shrink back to one after an idle period. One call in flight per worker — no head-of-line blocking, and a cold concurrent burst fans out across workers as they spawn — so it matches a hand-sized `cores`-worker pool on both cold and warm bursts with instant startup, then releases the extra isolates when idle. `NitroConfig.isolatePoolSize` and `NitroRuntime.init(isolatePoolSize:)` are deprecated and ignored.
- Removed the dead `android/ios/macos/windows/linux` plugin scaffold; the pure-Dart runtime vendors native headers from `src/native`.
- Documented `NitroRuntime.loadLib`'s per-platform loader contract (Apple `process()`, Android bare-name) so plugins reuse it instead of hand-rolling.
- Documented the single-in-flight concurrency ceiling in `NitroConfig.nativeAsyncSpinUs`.
- Froze the shared wire codec's absolute byte layout with golden vectors; added `doc/wire_format.md`.

## 0.8.2

- Coordinated 0.8.2 release; no changes to this package.

## 0.8.1

- Coordinated 0.8.1 release; no changes to this package.

## 0.8.0

- Now a pure-Dart package: dropped the `flutter` SDK constraint and the
  `flutter.plugin` (ffiPlugin) block, so `dart pub add nitro` works in
  non-Flutter projects. nitro ships no native build of its own; consumers vendor
  its `src/` headers via `nitrogen link` (unchanged for existing plugins).
- Fix (#58): a relaxed load before the completion-spin CAS (test-then-CAS)
  removes a concurrent-load throughput regression from 0.7.12 (ThreadSanitizer-
  verified, no ABI change).

## 0.7.12

Fixed
- Thread safety: the single-in-flight spin (issue #57) shared one native slot
  across every isolate using a library (the batch is one process-global), but
  the single-in-flight guard is per-isolate — two isolates could drive the slot
  at once, a data race that could deliver one isolate's result to another
  (confirmed with ThreadSanitizer). `arm()` now CAS-claims the slot and returns
  whether it won; an isolate that doesn't claim never spins (it uses the port).
  The reader (`poll`) releases the claim after copying the payload — not the
  worker — so the next isolate can't overwrite the slot mid-read. A call that
  throws before dispatching a worker releases its claim via `disarm()`.
  Single-isolate behaviour and performance are unchanged. Requires regenerating
  native projects (new `<lib>_nitro_arm`/`disarm` ABI — see nitro_generator).

## 0.7.11

Fixed
- Native leak: the single-in-flight spin's read-buffer (`calloc`'d, never freed
  by `dispose()`) is now released on GC — `NitroCompletionBatch` is `Finalizable`
  with a `NativeFinalizer` on the buffer.

Changed
- `NitroSpinStats.spins` is a derived getter (`hits + misses`) instead of a
  separate counter — no behaviour change.
- Internal spin tidy-up: `spinPoll` decomposed, and the native
  `nitro_completion_batch.h` hot path uses `noexcept` + `memcpy` (no aliasing
  cast). No API or wire change.

## 0.7.10

Added
- Single-in-flight completion spin for `@nitroNativeAsync` (issue #57): a lone
  native-async completion is picked off a shared slot with no port message and
  no OS wake. Measured: macOS 23→4.5 µs, Android 139→25 µs (~97-100% hit). Works
  around `Dart_PostCObject_DL` latency (dart-lang/sdk#53156); supersedable by
  `Isolate.onEvent` (sdk#64229). `NitroSpinStats.instance` reports
  `hitRate`/`avgHitUs`/`avgMissUs`.

Changed
- **Spin is on by default, auto-sized per platform**: `NitroConfig
  .nativeAsyncSpinUs` defaults to `null` = auto (≈ the OS wake: ~20 µs desktop /
  ~40 µs iOS / ~100 µs Android). Zero-config for end users; web ignores it. Cheap to leave on —
  break-early (the cap bounds only misses), a circuit breaker that disables it
  when the native side is slower than the cap (and now also trips on a
  near-full-window hit), the single-in-flight guard, and a duty-cycle cap that
  bounds the busy-wait to ≤25% of wall-clock — so a tight native-async loop
  (e.g. under a profiler / `flutter_driver`) can't starve the event loop, with
  no flag and no production cost (a lone call spins µs, far under the budget).
  Set an explicit µs cap, or `0` to disable entirely.

## 0.7.9

- No runtime changes; released alongside nitro_generator / nitrogen_cli 0.7.9.

## 0.7.8

- Version sync with nitro_generator 0.7.8.

## 0.7.7

- `openStream(coalesced:)`: a message carries a list of items, each unpacked
  on its own.
- `NitroCompletionBatch::coalesce(port, freeItem)` frees stream items that are
  never delivered.
- Web: typed-data posts send the byte length, not the element count.
- `String.toNitroUtf8(allocator:)`: `toNativeUtf8` with an ASCII fast path
  (writes straight into native memory; same bytes). 1.7× at 5 chars, 2.9× at 256.
- Native → Dart string decode finds the NUL 8 bytes at a time: 2–8× faster
  length scan.
- Verbose log messages are no longer built when verbose logging is off: per
  stream item, per stream open/close, and per call with a slow-call threshold.
  256-item int stream burst: 125 → 90 µs.

## 0.7.6

Performance: the before/after table for this release (checked sync call
0.273 → 0.033 µs, 64-call native-async burst 1015 → 140 µs, coalesced
streams 4–11×) is in the nitro_generator 0.7.6 changelog.

Changed
- `RecordWriter.acquire()` / `release()` reuse one scratch writer per isolate
  and `toNative` copies the framed payload without a typed-data view;
  `withArena` hands out a bump allocator (64 KiB block, malloc fallback) at
  depth 0. Sync call with a record list: 1.57 → 1.05 µs; map: 3.45 → 3.05 µs.
- `openStream(ack:)`: called after every delivered message on a
  `Backpressure.batch` stream (see nitro_generator: the port is bound to the
  completion batcher on every backend).
- `NitroConfig.slowCallThresholdUs` defaults to 0 (was 16 ms). Timing a
  call costs two clock reads (~150 ns in a Flutter build), more than the
  checked sync call itself, so slow-call detection is now opt-in via
  `NitroConfig.instance.enable()` or the setter. Generated sync calls run
  their body inline between `NitroRuntime.syncStart`/`syncEnd` instead of a
  `callSync` closure; `throwIfOutParamError(methodName:)` logs the `threw:`
  line the closure used to.

Added
- `NitroBackground`: `runEntry`, `runStreamEntry`, `openStream`, `spawnFallback`,
  `jobIdOf` — runtime side of `@NitroEntryPoint`. Web twin throws
  `UnsupportedError`.
- `NitroBackgroundException` (extends `HybridException`): `entry`, `message`,
  remote `stackTrace`, `jobId`, `isStartFailure`.
- `nitro_background.h`: process-wide job table (submit / take-by-id /
  complete / fail / cancel / `activeCount`); `postBlob` is public for the
  `<lib>_bg_post` export (callback-parameter proxies).
- `NitroBackground.callbackPort` (caller-side proxy for an entry point's
  callback parameter) and `openStream(onClose:)`.
- `NitroCompletionBatch` + `nitro_completion_batch.h`: one shared port per
  library for `@nitroNativeAsync` completions and `@nitroAsync` bridge
  dispatch; results that arrive while Dart is still handling the previous
  message travel together (`[id, value, ...]`), acked with `<lib>_nitro_ack`.
  A stream port registered with `coalesce(port)` is its own batch target
  (`[item, item, ...]`). 64 concurrent completions: 1015 → 133 µs on macOS.
- `nitro_worker_pool.h`: lazy pool (≤4 threads) the generated
  `<sym>_dispatch` exports run on. `NitroRuntime.openNativeAsync(batch:)`.
- `NitroRuntime.syncStart` / `syncEnd`: the instrumentation half of a
  generated sync call; `-1` and a no-op when nothing is enabled.

## 0.7.5

- Ecosystem sync for `nitro_generator` 0.7.5 (spec-hash header stamp, pinned
  formatter). **Re-run `nitrogen generate`.** No changes to this package.

## 0.7.4

Added
- `nitro_wasm_compat.h`: in a `-pthread` web build, posts from worker threads
  copy their payload and are delivered on the main runtime thread (the JS post
  callback exists only there). Unthreaded builds are unchanged.
- dart2wasm calls dispatch through a per-symbol `JSFunction` cache with
  fixed-arity invocation (~1.2–1.5× faster sync calls); dart2js keeps its
  varargs path, which its compiler optimises better.

- Ecosystem sync for `nitro_generator` 0.7.4 (multi-instance Apple dispatch,
  instance-partitioned streams, web hot-restart helpers).
  **Re-run `nitrogen generate`.**

## 0.7.3

- Ecosystem sync for `nitrogen_cli` 0.7.3 (web-specific C++ impl, bridge-checksum
  stamp in `build_web.sh`). **Re-run `nitrogen generate`.** No changes to this
  package.

## 0.7.2

- Ecosystem sync for `nitro_generator` 0.7.2 (web named-parameter fix).
  **Re-run `nitrogen generate`.** No changes to this package.

## 0.7.1

- Ecosystem sync for `nitro_generator` 0.7.1. **Re-run `nitrogen generate`** —
  the web struct layout changed.

Fixed
- `IsolatePool`: a worker whose reply could not be sent died, hanging its
  in-flight calls forever. It now always replies, and the pool fails a dead
  worker's calls.
- `loadWebModule`: failed loads stayed cached (retries replayed the rejection)
  and concurrent callers shared one refcount.
- `RecordReader` trusted the length prefix and could read past the allocation.
- `RecordWriterBase(0)` hung; growth doubled from zero.
- `readCString` spun forever on an unterminated pointer.
- `NitroCoalescer.submit` leaked its pending slot when the call threw.
- `NitroInstanceRegistry`: the GC finalizer evicted a live entry on id reuse.

## 0.7.0

**Web support** — compiles and runs under `flutter build web` (dart2js) and
`--wasm` (dart2wasm).
**Regenerate after upgrading:** `nitrogen generate && nitrogen link`.
See [migration/0.7.0.md](../../migration/0.7.0.md).

Added
- Web runtime: WASM module loading, port registry, `NitroError` slot in linear
  memory, streams, `@nitroNativeAsync`.
- `NitroWireCodec<T>` for `@NitroCustomType` on web.
- `NitroRuntime.retainLib` — per-instance web module refcount.

Changed
- Record/variant wire codecs share a platform-neutral core between FFI and web.
- `@nitroAsync` runs inline on web (no isolates); `@zeroCopy` is one bulk copy.
- API moves: `NitroAnyMap.fromNative` → `nitroAnyMapFromNative`,
  `NitroNullable*.fromNative` → top-level functions, default log sink is now
  zone-aware `print`.
- `NitroWasmModule.removeFunction` no-ops when the module lacks the export.

Fixed
- `jsI64`/`dartI64` rounded above 2^53; `Int64.max` returned `Int64.min`. Now
  exact over the full int64 range on dart2wasm (dart2js stays 53-bit).
- Disposing one hybrid instance evicted the shared WASM module for the others.

## 0.6.1

- **Fixed: `NitroCoalescer.dispose()` discarded results that were already posted, so the `Future` hung forever ([#47](https://github.com/Shreemanarjun/nitro_ecosystem/issues/47)).** A native post only enqueues on the port — delivery needs an event-loop turn — and `dispose()` is normally called in that same turn, so results that already existed were thrown away. `dispose()` now drains already-posted batches (bounded, exits as soon as nothing is pending) and completes anything genuinely lost with a `StateError` instead of dropping it. Stopping the native side first no longer has to be enough on its own.
- `dispose()` is idempotent, and `submit()` after disposal throws instead of returning a future that could never complete.
- Android `@zeroCopy` TypedData returns no longer fragment the JVM heap under sustained load — the fix is generator-side, so **regenerate** to pick it up, and see `nitro_generator` 0.6.1 ([#48](https://github.com/Shreemanarjun/nitro_ecosystem/issues/48)).
- **Behavior note:** because pending calls now fail rather than vanish, a `submit()` result that is never awaited surfaces as an unhandled error. Await the futures (or `.ignore()` deliberately dropped ones).

## 0.6.0

Sync bridge returns no longer allocate: native lends Dart a reusable per-thread
buffer instead of a fresh `malloc`/`strdup`, and Dart no longer frees it.
`@nitroAsync` / `@nitroNativeAsync` are unchanged.

**Regenerate after upgrading** — `nitrogen generate && nitrogen link`. Generated
code and the runtime changed together. See [migration/0.6.0.md](../../migration/0.6.0.md).

- Nullable primitives (`int?` / `double?` / `bool?` / `DateTime?` / `uint64?`): 15.0 ns → 0.2 ns per call.
- `@HybridStruct` returns: 16.1 ns → 1.0 ns. Inner fields are still owned and freed.
- `String` returns: 27.8 ns → 9.9 ns (32 B). New `toDartStringBorrowed()`.
- Multi-instance dispatch: the instance cache holds 8 entries instead of 1, so loops across several live instances stay lock-free — 7–8× faster, 48× under thread contention. Single-instance is unchanged.
- New `NitroCoalescer`: opt-in batching of concurrent `@nitroNativeAsync` completions over one port. A 64-in-flight burst drops 559 µs → ~99 µs ([#39](https://github.com/Shreemanarjun/nitro_ecosystem/issues/39)).
- A busy-spin completion path was tried and rejected: **+35 % latency**, because the spinning isolate starves the thread producing the result.

Verified on macOS, iOS and Android (679 integration tests per platform, 4342 generator tests).

## 0.5.17

- **Memory-leak & robustness fixes for instance lifecycle and native-async.** Verified on real devices (Android emulator, iOS simulator, macOS): under create → drop → GC churn, 499/500 keyed instances are collected and RSS stays bounded across single-instance, multi-instance, stream, and batch-stream soaks.
  - **`NitroRuntime.releaseLib` no longer throws on iOS/macOS.** `DynamicLibrary.process()`/`.executable()` (static linking) cannot be closed — `close()` throws `Bad state: ... can't be closed`. The close is now skipped on iOS/macOS (only the ref-counted cache entry is dropped). This was a latent crash on the instance-teardown path — the GC finalizer and `dispose()`.
  - **`@nitroNativeAsync` gained an opt-in timeout: `NitroConfig.nativeAsyncTimeoutMs`** (default `0` = wait forever, unchanged behavior). When `> 0`, a native impl that crashes or never posts a result now completes the `Future` with a `TimeoutException` and releases the `ReceivePort` + per-call error slot, instead of hanging and leaking both. `openNativeAsync` now guarantees teardown (port close + error-slot free via a `cleanup` callback) on **every** terminal path — success, native error, or timeout.
  - New tests: `native_async_leak_test.dart` (via [`ffi_leak_tracker`](https://pub.dev/packages/ffi_leak_tracker)) and `native_async_timeout_test.dart`.
- Released alongside `nitro_generator` 0.5.17 (generated multi-instance registries switched to a weak cache + GC finalizer that frees native memory on drop — **regenerate to pick it up**). See its changelog.

## 0.5.16

- **Runtime hot-path performance — allocation and copy reductions across the FFI marshalling layer.** All changes are internal (no API, no wire-format changes); regenerate is not required for the runtime wins. Measured on the macOS C++ bridge, 5 independent benchmark runs averaged (non-overlapping ranges):
  - **`List<@HybridRecord>` encode: −55.9%** (3.78 → 1.67 µs, 16-item list). `RecordWriter.encodeIndexedList` no longer builds one 256-byte `RecordWriter` per item and copies each item twice — a single writer reserves the offset table, writes each item once, and backpatches the offsets. Paired with `RecordWriter.toNative` now copying the payload once over a single typed-list view instead of taking a sublist and copying twice ([#34](https://github.com/Shreemanarjun/nitro_ecosystem/issues/34)).
  - **FFI string decode: −18.4%** (0.64 → 0.53 µs). `_decodeUtf8NoBomStrip` uses the VM-native `Utf8Decoder` (with `allowMalformed: true`) after stripping any leading BOM, instead of a per-byte code-point loop; the NUL scan uses an indexed load rather than allocating a `Pointer` per byte ([#31](https://github.com/Shreemanarjun/nitro_ecosystem/issues/31)).
  - **Fewer per-call allocations** (GC-pressure relief; not separately timeable in a tight loop): `ZeroCopy*Buffer` cache their typed-list view instead of rebuilding it on every `.bytes`/`.values` access ([#32](https://github.com/Shreemanarjun/nitro_ecosystem/issues/32)); `callAsync` and `openNativeAsync` gained the error-level fast path that skips the `Stopwatch` and tag-string allocation, mirroring `callSync` ([#33](https://github.com/Shreemanarjun/nitro_ecosystem/issues/33)); the error handlers cache the `errPtr.ref` struct view once instead of rebuilding it 12+ times on the throw path ([#37](https://github.com/Shreemanarjun/nitro_ecosystem/issues/37)); `_log`'s level check is an O(1) enum-index compare instead of two `indexOf` scans; `NitroPromise` allocates its listener lists lazily ([#36](https://github.com/Shreemanarjun/nitro_ecosystem/issues/36)).
- **Two proposed micro-optimizations were deliberately NOT adopted**, each because it changed observable behavior (new regression tests lock both):
  - A strict `utf8.decode()` fast path would have thrown `FormatException` on malformed bytes that bridge strings (raw data, not text) may contain; the lenient `allowMalformed: true` decoder is kept.
  - `Completer.sync()` in `NitroPromise` (#36) and `Error.throwWithStackTrace` in `IsolatePool` (#35) both deliver a rejection synchronously before its handler is attached — surfacing un-awaited rejections as unhandled errors, and throwing into `IsolatePool.dispose()`. The async-completer / `Future.error` forms are kept.
- Credit to the community performance report ([#31](https://github.com/Shreemanarjun/nitro_ecosystem/issues/31)–[#37](https://github.com/Shreemanarjun/nitro_ecosystem/issues/37)) and PR #38 for surfacing these hot paths. New tests: `indexed_list_codec_test.dart`, `string_decode_test.dart`, `nitro_promise_test.dart` (21 cases; the package's first NitroPromise coverage).

## 0.5.15

- **Ecosystem sync** — Released alongside `nitro_generator` 0.5.15 (Swift record initializers no longer use Swift 6.1+-only trailing commas — Xcode ≤ 16.2 compatible, [#22](https://github.com/Shreemanarjun/nitro_ecosystem/issues/22)) and `nitrogen_cli` 0.5.15 (hand-added desktop `pluginClass` entries preserved, [#23](https://github.com/Shreemanarjun/nitro_ecosystem/issues/23)). No functional changes to this package — regenerate and re-link to pick them up.

## 0.5.14

- **Ecosystem sync** — Released alongside `nitrogen_cli` 0.5.14's fixes for the 0.5.13 SPM umbrella-header regression ([#21](https://github.com/Shreemanarjun/nitro_ecosystem/issues/21)) and the reopened Plugin.kt import drop ([#16](https://github.com/Shreemanarjun/nitro_ecosystem/issues/16)). No functional changes to this package — see `nitrogen_cli`'s changelog and re-run `nitrogen link`.

## 0.5.13

- **Ecosystem sync** — Released alongside the nitro_webgpu feedback batch (issues [#13](https://github.com/Shreemanarjun/nitro_ecosystem/issues/13)–[#20](https://github.com/Shreemanarjun/nitro_ecosystem/issues/20)): `@NitroOwned(release:)`, `Future<NativeHandle>` native-async, `@mainThread`, nullable native-async kNull support, self-contained all-C++ Swift bridges, per-module SPM targets, user-owned Plugin.kt, and build_runner symlink-cycle guards. No functional changes to this package — see the `nitro_generator` and `nitrogen_cli` changelogs, and regenerate your plugin to pick them up.

## 0.5.12

- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.12's zero-copy TypedData fixes (missing `release_typed_data_return` definition on the pure-C++ path; Swift struct conversions dropping the synthesized length for `@zeroCopy` fields). No functional changes to this package — see `nitro_generator`'s changelog, and regenerate your plugin to pick them up.

## 0.5.11

- **Ecosystem sync** — Aligned with `nitrogen_cli` 0.5.11's desktop developer-experience fixes ([#10](https://github.com/Shreemanarjun/nitro_ecosystem/issues/10): pubspec `pluginClass` on FFI-only desktop platforms, [#11](https://github.com/Shreemanarjun/nitro_ecosystem/issues/11): example app-runner CMakeLists portability, [#12](https://github.com/Shreemanarjun/nitro_ecosystem/issues/12): per-platform separation transition) and `nitro_generator` 0.5.11's platform-matrix/no-duplicate-definition test lock. No functional changes to this package — run `nitrogen link` (with the updated CLI) to pick up the project-file repairs.

## 0.5.10

- **Windows heap-corruption fix (runtime side): native-owned memory is now freed by the native allocator, never by package:ffi's `malloc.free`** — package:ffi's `malloc`/`free` bind to `CoTaskMemAlloc`/`CoTaskMemFree` on Windows, but every pointer the native bridge hands to Dart (strdup'd strings, record blobs, struct copies, posted async results, stream items, the S8 error-slot's string fields) is allocated with C-runtime `malloc` — freeing those with `CoTaskMemFree` is undefined behavior and crashed the very first string-returning call on Windows. `nitro_generator` 0.5.10's regenerated bridges now export a `<lib>_nitro_free` symbol and route all such frees through it; this package adds the runtime halves:
  - `Pointer<Utf8>.toDartStringFreedBy(nativeFree)` — like `toDartStringWithFree()` (which remains, unchanged, for package:ffi-allocated strings) but releases via the caller-supplied free function.
  - `NitroRuntime.throwIfOutParamError` / `throwIfOutParamErrorAndFree` gained an optional `nativeFree:` parameter for the error struct's native strdup'd string fields (the struct itself stays `calloc`-allocated/freed by Dart, which is correct on every platform). Omitting it preserves the old behavior.
  - `LazyRecordList.decode` gained an optional `nativeFree:` finalizer parameter (a `Pointer<NativeFinalizerFunction>`) so lazily-decoded record-list buffers are also released by the native allocator when the list is GC'd; one `NativeFinalizer` is cached per module.
  All additions are backward-compatible optional parameters — previously generated code keeps compiling and behaving as before (on POSIX, where the old behavior was already correct).
- **Added: `NitroNativeAllocator`** — an [Allocator] backed by a module's exported `<lib>_nitro_alloc`/`<lib>_nitro_free` (plain C-runtime `malloc`/`free`). The reverse direction of the same Windows rule: values Dart produces that NATIVE code frees (String/record/variant *callback returns*, which the native wrapper releases with `free()`) must not come from package:ffi's CoTaskMem-backed allocators. Regenerated bridges pass it to `toNativeUtf8(allocator:)`/`toNative(...)` in callback trampolines; on Windows the old code froze the app at the first String-returning callback.
- **Dependency floor: `ffi: ^2.2.0`.**
- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.10's desktop C-bridge fixes: [#9](https://github.com/Shreemanarjun/nitro_ecosystem/issues/9) (`@NitroResult<record>` compile error, nullable record/variant param segfault on `@nitroNativeAsync`), plus a further cluster found via a real Windows/Linux CI build — `@nitroNativeAsync` desktop dispatch mishandling `List<T>`/`Map<K,V>`/callback params, a `@NitroCustomType` param declaration mismatch between the generated header and the dispatch body, the Windows allocator mismatch above, and a desktop record/variant stream-emit wire-format fix (double length prefix + leak). Also aligned with `nitrogen_cli` 0.5.10's new opt-in per-platform (Windows/Linux) native-implementation separation and its Android `consumer-rules.pro` generation (R8 `includedescriptorclasses` keep rules for the JNI bridge, so release-mode builds no longer risk stripping/renaming types referenced only from native code). See `nitro_generator`'s and `nitrogen_cli`'s changelogs, and regenerate/re-link your plugin to pick these up.

## 0.5.9

- **Added: `NitroRuntime.throwIfOutParamErrorAndFree`** — checks and frees a fresh-per-call `NitroErrorFfi` out-param slot, throwing a `HybridException` if it carries an error. Used internally by `nitro_generator`'s regenerated `@nitroNativeAsync` call sites to propagate a thrown native exception back to Dart, which previously was silently discarded (a `Future<void>` native-async method's thrown exception was completely invisible — the call always "succeeded"). Differs from the existing `throwIfOutParamError` (used by sync calls, which reuse one instance-owned slot safe only because sync calls on an isolate are serialized): native-async calls aren't serialized, so each call gets its own `calloc`'d struct, and this variant also frees the struct itself either way (the sync variant doesn't, since the instance-owned slot outlives every call). Not typically called directly by plugin authors.
- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.9's `@nitroNativeAsync` error-propagation fix. See `nitro_generator`'s changelog, and regenerate your plugin to pick it up.

## 0.5.8

- **Ecosystem sync** — Aligned with `nitro_generator` 0.5.8's `@nitroNativeAsync` fixes (`Map<String,V>`/`NitroAnyMap` params on Kotlin and Swift, bare `@HybridStruct` returns on Kotlin, and `NitroAnyMap` support on Swift). No functional changes to this package — see `nitro_generator`'s changelog, and regenerate your plugin to pick it up.

## 0.5.7

- **Added: `NitroRuntime.deferredClose`** — closes a replaced callback `NativeCallable` on the next microtask turn, after native has synchronously switched over to its replacement. Used internally by `nitro_generator`'s regenerated callback-setter helpers to fix a leak where every re-registration of a callback-typed parameter (e.g. a listener setter called with a fresh closure) allocated a new `NativeCallable` that was never released. Not typically called directly by plugin authors.
- **`IsolatePool` worker: cache `getError`/`clearError` `.asFunction()` bindings** — `_workerMain` was rebinding a fresh Dart closure around the same unchanged `Pointer<NativeFunction<...>>` on every single `@nitroAsync` dispatch. Now cached by pointer address inside each worker. Low-risk internal change; no API impact.
- **Corrected long-stale async performance figures across READMEs and `doc/advanced/async.md`** — the oft-repeated "`@nitroAsync` ~930 µs, `@nitroNativeAsync` ~146 µs" numbers predated the "Isolate Pool 2.0" persistent-reply-port optimization (0.3.1) and were never updated afterward. Measured current numbers (macOS, `benchmark` package): `@nitroAsync` ~28 µs, `@nitroNativeAsync` ~27 µs — both roughly at parity with a Flutter method channel round-trip (~27 µs). `doc/advanced/async.md`'s claim that `IsolatePool` defaults to `Platform.numberOfProcessors` workers was also wrong — the real default is `1`; a bigger pool only helps concurrent throughput, not single-call latency, since the least-busy-worker scheduler is O(1) regardless of pool size. The `benchmark` package now has a dedicated `nitro_native_async_record` case (there was previously no benchmark coverage for `@nitroNativeAsync` at all) and a CI regression gate comparing both async paths against the method-channel baseline.
- **Ecosystem sync** — Also aligned with `nitro_generator` 0.5.7's callback `NativeCallable` leak fix (entirely in its generated Dart/Kotlin/C++ output — see its changelog, and regenerate your plugin to pick up both fixes).

## 0.5.6

- **Ecosystem sync** — Aligned with the 0.5.6 release. No changes to this package; the 0.5.6 fix (a JNI global-reference leak on Android zero-copy stream events that aborted the process after ~25 minutes of continuous streaming) is entirely in `nitro_generator`'s generated C++ bridge — see its changelog, and regenerate your plugin to pick it up.

## 0.5.5

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.5.5. No changes to this package's runtime code; the 0.5.5 fixes are entirely in the desktop C++ (`NativeImpl.cpp` on Windows/Linux) generator path and the `nitrogen link`/`nitrogen doctor` CLI — see `nitro_generator`'s and `nitrogen_cli`'s changelogs for details.

## 0.5.4

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.5.4.

## 0.5.3

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.5.3.

## 0.5.2

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.5.2.

## 0.5.1

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.5.1.

## 0.5.0

- **Fixed: `ReceivePort` available in generated `part` files without extra imports** — `nitro.dart` now re-exports `ReceivePort` and `SendPort` from `dart:isolate` (conditionally, with a web stub). Generated `.g.dart` files are `part of` the user's spec file and cannot have their own `import` directives; they use `ReceivePort` for the callback-release port. Previously, specs that used callbacks required an explicit `import 'dart:isolate'` in the spec file.
- **New: `lib/src/isolate_stub.dart`** — Web stub for `ReceivePort`/`SendPort` used by the conditional `dart:isolate` re-export.

## 0.4.6

- **Ecosystem sync** — Updated annotations and generator support.

## 0.4.5

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.4.5.

## 0.4.4

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.4.4.

## 0.4.3

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.4.3.

## 0.4.2

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.4.2.

## 0.4.1

- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.4.1.
- **Improved: `build_runner` constraint** — Updated dev dependency to `^2.15.0` for compatibility with the upgraded `analyzer` and `source_gen` used by `nitro_generator` 0.4.1.

## 0.4.0

- **New: `NitroRuntime.callSync` observability** — `callSync` now has the same developer experience as `callAsync`: verbose call/completion logs, slow-call warnings, error logs with stack traces, and a zero-allocation fast path when logging is disabled.
- **SPM and CocoaPods support** — The runtime library is compatible with both Swift Package Manager and CocoaPods. Plugins built with `nitrogen link` work in either build system with no code changes.
- **Ecosystem sync** — Aligned with `nitro_annotations`, `nitro_generator`, and `nitrogen_cli` 0.4.0.

## 0.3.3
- **Improved: Ecosystem Sync** — Synchronized to version 0.3.3.



## 0.3.2

- **Improved: Ecosystem Sync** — Synchronized to version 0.3.2.
- **Improved: Nested `@HybridStruct` integration** — Works seamlessly with `nitro_generator` 0.3.2, which now generates correct `Pointer<NestedFfi>` types, recursive `freeFields()`, and typed `toNative()`/`toDart()` for nested struct fields.
- **Improved: Struct constructor styles** — Generated FFI extensions respect positional and named constructor parameters as declared in your `.native.dart` spec, so `toDart()` calls always match the actual constructor signature.

## 0.3.1

- **Improved: `IsolatePool` — persistent reply port** — replaced per-call `ReceivePort` allocation with a single pool-level port kept alive for the pool's lifetime. Each call is tagged with a monotonically-increasing `callId`; a `Map<int, Completer>` demuxes responses without any OS port operation per call.
- **Improved: `IsolatePool` — least-busy scheduling** — replaced round-robin with a per-worker in-flight counter; the dispatcher always picks the worker with the fewest pending calls, preventing a slow JNI/FFI call from blocking the next task.
- **Improved: `IsolatePool` — `Completer.sync()`** — reply completers use `Completer.sync()` to deliver values in the same microtask as the port message, removing one extra microtask hop per async call.
- **Improved: `IsolatePool.dispose()`** — now idempotent; in-flight calls are completed with `StateError` so awaiting code never hangs; the reply port is closed and worker shutdown is signalled gracefully.
- **New: `IsolatePool` tests** — 21 tests covering pool creation, return values, error propagation, callId uniqueness, least-busy scheduling, dispose idempotency, in-flight cancellation, and stress scenarios.

- **New: `LazyRecordList<T>`** — `record_codec.dart` gains a `ListBase<T>` implementation backed by a raw `Pointer<Uint8>` and a pre-parsed offset table. Items are decoded on first access and cached; a `NativeFinalizer` backed by `malloc.nativeFree` frees the buffer on GC.
- **New: `RecordWriter.encodeIndexedList<T>`** — serialises a list of records into the indexed wire format: `[int32 count | int64[count] byte_offsets | item_blobs...]`, enabling O(1) random access by the Dart reader.
- **New: `RecordWriter.encodeIndexedPrimitiveList<T>`** — same indexed format for primitive-typed lists.
- **New: `RecordReader.fromPayloadOffset(Pointer<Uint8>, int)`** — constructs a reader at an arbitrary byte offset within an existing payload, used by `LazyRecordList` to decode individual items on demand.

## 0.3.0

- **Breaking: C++ Interface Pointer Generation** — The C++ bridge generator now generates `void*` interface pointers instead of concrete class pointers for `HybridObject` types.
  - **Impact**: Existing C++ code that directly casts these pointers to concrete types will break and require updates.
  - **Benefit**: This change ensures compatibility with the new C++ build system and allows for more flexible native module integration.
- **Improved: Memory Safety**: FFI generated code now uses `try-finally` blocks for all async and sync record/struct return paths, ensuring `malloc.free` is called even if decoding fails.
- **Improved: Thread Safety**: The `HybridObject` implementation now enforces `checkDisposed()` guards on all native methods, including `Fast` variants, to prevent use-after-dispose crashes.
- **Fixed: Fail-Fast Initialization**: `NitroRuntime` now explicitly validates return codes from native initialization (e.g., `Dart_InitializeApiDL`). If initialization fails, a `StateError` is thrown immediately instead of failing silently later.

## 0.2.3

- **Improved: Native Visibility Visibility**: Updated `nitro.h` to include `NITRO_EXPORT` macros by default, ensuring all native symbols are correctly exported for FFI across iOS, Android, macOS, and Windows.
- **Improved: Dependency Sync**: Synchronized the Nitro ecosystem to version 0.2.3.

## 0.2.2

- **Improved: annotation compatibility** — verified full compatibility with Nitrogen 0.2.2's stable annotation resolution system, ensuring re-exported `@NitroModule`, `@HybridStruct`, and `@HybridEnum` annotations are correctly identified by the code generator.
- Added explicit `void` support in return types for all `HybridObject` methods.

## 0.2.1

- Moved all annotations to the separate `nitro_annotations` package to improve generator platform compatibility.
- Re-exported `nitro_annotations` for backward compatibility.
- Added explicit support for `macos`, `windows`, and `linux` to the plugin configuration to resolve `pub.dev` platform detection warnings.

# 0.2.0

- **New: Binary `RecordWriter` and `RecordReader` Codec** — Compact little-endian protocol for `@HybridRecord` types, replacing JSON text serialization with direct binary field access over raw `uint8_t*` buffers.
  - Wire format: `int64` (8B), `float64` (8B), `bool` (1B), `String` (4-byte length + UTF-8), nullable (1-byte tag), and `list` (4-byte count).
  - High-performance `encodeList` / `decodeList` for collections of records or primitives.
  - Retains `dart:convert` re-exports for `Map<String, T>` which still uses the JSON path.
- **New: `IsolatePool` & `NitroRuntime.init()`** — Fixed-size pool of persistent worker isolates with round-robin dispatch. Pre-warmed by `init()` to eliminate the ~1–5 ms `Isolate.spawn` overhead on every `callAsync`.
- **New: `NitroConfig` Runtime Singleton** — Configurable runtime behavior:
  - `debugMode`: Enables verbose logging of bridge calls, streams, isolates, and lifecycles.
  - `logLevel`: Granular control (`none`, `error`, `warning`, `verbose`).
  - `logHandler`: Custom sink for logs (e.g., Firebase, Sentry, Crashlytics).
  - `slowCallThresholdUs`: Configurable warning threshold for long-running async calls (default 16ms).
- **Improved: `NitroRuntime` Robustness** — Stream unpack errors are now always logged at `error` level with stack traces, ensuring they are never silently swallowed. Added `debugLabel` to streams for easier debugging.
- **Fix: Style & Linting** — Renamed internal state variables (e.g., `_released` → `released`) to follow Dart conventions for local variables.

## 0.1.0

- Initial release of Nitro runtime.
- Support for `HybridObject`, `HybridStruct`, and `HybridEnum`.
- Support for synchronous and asynchronous bridge calls.
- Unified FFI bridge support for Android and iOS.
