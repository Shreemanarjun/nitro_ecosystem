# Native C vs Dart — cost breakdown across platforms

The benchmark harness measures the **same verified algorithm** at every tier,
so the only variable is language/runtime/bridge. Every run checks that all
tiers return the identical FNV-1a 64-bit hash and sieve prime count before
timing anything (a mismatch aborts the run).

- **Pure Dart** — the algorithm in Dart, no bridge, no native call
- **Raw FFI → C** — hand-written `dart:ffi` binding (manual arena copy for FNV)
- **Nitro C++** — generated bridge calling C++ (`NativeImpl.cpp`)
- **Nitro platform** — Swift (`@_cdecl`) on Apple, Kotlin/JNI on Android
- **MethodChannel** — Flutter's standard channel baseline

Run it:

```sh
benchmark/tool/bench.sh -d macos --mode quick    # native matrix + regression gate
# web browser microbench (dart2js + dart2wasm):
cd benchmark && flutter pub run test test/benchmark_cpp_web_perf_test.dart -p chrome
cd benchmark && flutter pub run test test/benchmark_cpp_web_perf_test.dart -p chrome -c dart2wasm
```

## What the numbers say

### macOS — M1 Pro, profile, quick run (fresh, Dec 21 post-fix)

| Tier | FNV-1a (1 KiB × 16) | Sieve (limit 4096) |
|---|---:|---:|
| Pure Dart (no bridge) | 21.22 µs | 13.78 µs |
| Nitro C++ | 21.44 µs | 8.63 µs |
| Nitro Swift | 21.51 µs | 7.98 µs |
| Raw FFI → C | 21.40 µs | 8.76 µs |
| MethodChannel | 50.91 µs | 34.53 µs |

- **Pure compute:** Dart is **1.60×** C++ on sieve. That is Dart AOT vs C on
  identical int/branch/memory work; Swift beats C++ (7.98 vs 8.63 µs) because
  its bounds-check-eliminated `[Bool]` avoids per-call `calloc`/`free`.
- **With payload:** FNV-1a is CPU-chain bound; both sit ~21.2–21.5 µs. The
  1 KiB transfer is ~0.1 µs, so Dart compute (~21.2 µs) ≈ C compute + tiny
  bridge.
- **Bridge tax:** Nitro C++ vs raw FFI is sub-µs on both workloads; the
  generated layer is essentially the FFI floor. MethodChannel's ~25 µs tax
  survives real work (34.53 vs 8.63 µs on sieve).

### iOS — iPhone 12, profile (archived `results/ios-full.json`)

| Tier | Sieve (limit 4096) |
|---|---:|
| Pure Dart | 14.35 µs |
| Raw FFI → C | 8.83 µs |
| Nitro C++ | 9.16 µs |
| Nitro Swift | **8.72 µs** |

Swift matches/beats C++ on sieve (bounds-check-eliminated `[Bool]` vs
per-call `calloc`/`free`), while Dart is ~1.6× C. Sync call latency:
Swift 0.233 µs vs C++ 0.223 µs vs raw FFI 0.009 µs (the ~0.21 µs is the
generated dispatch/error/marshalling layer, not the language).

### Android — emulator arm64, API 34, profile quick (`results/android-quick.json`)

No physical device was attached for the latest pass; the archived
`results/android-full.json` (OnePlus CPH2447, profile) remains the hardware
reference.

| Tier | Sieve (limit 4096) | Sync `add` |
|---|---:|---:|
| Pure Dart | 14.84 µs | — |
| Raw FFI → C | 7.75 µs | 0.038 µs |
| Nitro C++ | 7.69 µs | 0.072 µs |
| Nitro Kotlin (JNI) | **16.50 µs** | 2.609 µs |
| MethodChannel | 169.62 µs | 195.28 µs |

- **Kotlin/JNI compute is ~2.1× C++** on the emulator — the JNI boundary plus
  ART boxing dominates the tiny sieve allocation. Prefer the C++ path for hot
  compute on Android; keep Kotlin for platform APIs.
- Sync calls: C++ is ~36× cheaper than Kotlin on the emulator (0.072 vs
  2.609 µs).
- Async on the emulator after inline-completion capture and native dispatch of
  the former pool shapes: `@nitroAsync` record **24.4 µs**, scalar **19.2 µs**;
  isolate pool **300.6 µs**; `@nitroNativeAsync` record 187.3 µs, same-thread
  inline post **0.82 µs** (was ~137 µs), cross-thread post 281.9 µs, inline
  `@nitroFast @nitroNativeAsync` 0.198 µs and `FutureOr<int>` 0.018 µs. Real
  cross-thread completions still pay Android's scheduler wake — measure on
  real hardware with `tool/bench.sh -d <device>`.

### Web — Chrome 159, dart2js and dart2wasm (profile quick)

Browser microbench (`benchmark_cpp_web_perf_test.dart`, test runner build;
profile archives `results/web-dart2js-quick.json` /
`results/web-dart2wasm-quick.json`, full table in `benchmark/RESULTS.md` §6):

| Measurement | dart2js | dart2wasm |
|---|---:|---:|
| `@nitroAsync` + record | 3.00 µs | 6.58 µs |
| `@nitroAsync` scalar (microtask) | 1.20 µs | 2.95 µs |
| `@nitroNativeAsync` scalar (inline post) | 1.40 µs | 4.35 µs |
| Pure Dart sieve 4096 | 16.40 µs | 13.99 µs |
| C++ via WASM sieve 4096 | 9.80 µs | 9.47 µs |
| Sync `add` (checked) | 0.115 µs | 0.723 µs |
| 16 MiB pinned buffer (Dart heap) | 45,756 MB/s | 269 MB/s |
| 64 KB buffer hash — Dart-allocated (perf test) | 88–91 µs | 334 µs |
| 64 KB buffer hash — JS-backed (`allocateJsBytes`) | 88–91 µs | **96–100 µs** |

The 64-bit pure-Dart FNV-1a hash matches C++ on both dart2wasm and the VM
(`8190020657546715941`); on dart2wasm the perf test verifies this directly.

- `@nitroAsync` used to be pinned by the browser's ~4 ms nested-timer clamp
  (`Future(() => …)` → `setTimeout(0)`). Switching to `Future.sync`
  (microtask) removes it: **~1,000× faster** `@nitroAsync` on web, down to the
  1.20–2.95 µs range above.
- Pure Dart on dart2wasm is ~1.48× C++ on sieve; on dart2js (profile) it is
  16.40 vs 9.80 µs (~1.67×).
- Dart→WASM boundary: `.toDart` is a cast on dart2js but a real copy on
  dart2wasm. Handing a Dart-heap `Uint8List` to native (`bytes.toJS`, which
  both `@zeroCopy` and arena copy-ins emit) is a per-element conversion on
  dart2wasm (~270 MB/s), visible as the 269 MB/s pinned-buffer row. A
  **JS-backed** list is already the JS array, so the same crossing is nearly
  free (~2.4 µs for 64 KB, ~26 GB/s). `allocateJsBytes()`
  (`package:nitro/web_bridge.dart`) returns one; buffers returned from native
  (`readBytes` → `slice().toDart`) are JS-backed already, so passing those
  back is free. `hashBuffer` drops from **334 µs to 96–100 µs** on dart2wasm
  with a JS-backed input (matching dart2js and the C++ compute floor); the
  perf test asserts both hashes agree.

## Async dispatch cost after the optimizations (profile, quick)

| Case | Before (Aug 2026) | macOS M1 Pro (Dec 21) | Android emulator (Dec 21) |
|---|---:|---:|---:|
| `@nitroAsync` + record | 28.13 µs | **2.76 µs** | **24.38 µs** |
| `@nitroNativeAsync` + record | 27.01 µs | 5.29 µs | 187.25 µs |
| `@nitroAsync` scalar | ~18 µs | **3.47 µs** | **19.20 µs** |
| `@nitroAsync` isolate-pool shape | 34.17 µs | 27.18 µs | 300.57 µs |
| `@nitroNativeAsync` scalar (inline post) | 11.76 µs | **0.72 µs** | **0.82 µs** |
| `@nitroFast @nitroNativeAsync` (inline Future) | 0.216 µs | 0.170 µs | 0.198 µs |
| `@nitroFast @nitroNativeAsync` (`FutureOr<int>`) | 0.018 µs | 0.014 µs | 0.018 µs |

**The worker-pool spin and inline completion capture are the big wins:**
`NitroWorkerPool` workers spin briefly (bounded, ~2048 pauses ≈ 10–40 µs)
between jobs before parking on the condition variable, instead of paying a
futex/condvar wake on every back-to-back `@nitroAsync` call. On the Dart side,
`openNativeAsync` now captures a completion posted synchronously *during* the
native call through the shared completion slot even when the busy spin is
disabled (`takeInline`), so same-thread `@nitroNativeAsync` implementations no
longer pay a port wake (~11 → 0.7 µs macOS, ~137 → 0.8 µs emulator). Genuinely
cross-thread completions still park on the port (or spin when enabled) as
before.

Changes behind the async numbers:

- `NitroWorkerPool` (`nitro_worker_pool.h`): lock-free atomic `queued_` spin
  before parking, `spinIdle_` counted as available demand for lazy growth, and
  all job closures still inline (64B) — no per-enqueue heap allocation.
- Bridge dispatch eligibility now covers `@NitroResult`, typed-data returns
  (`@zeroCopy` included), `@NitroAsync(timeout:)` (Dart-side `.timeout`),
  `@mainThread`, typed `Map`/`NitroAnyMap`/`NativeHandle` returns and
  `AnyNativeObject`/`@NitroCustomType` params on every native backend. Only
  raw `Pointer` params/returns (no Kotlin mapping) and value-returning callbacks
  stay on the isolate pool. Callback params on `@nitroAsync` remain rejected
  by E016 in source specs; use `@nitroNativeAsync` or a sync method.
- Swift-impl modules on Apple: bridge-dispatched `@nitroAsync` no longer waits
  on a worker-pool thread holding a `DispatchSemaphore`. The generated C++
  `<sym>_dispatch` wrapper forwards straight to a Swift `_async` `@_cdecl`
  stub that awaits the impl inside `Task.detached` and posts the result (or a
  `@NitroResult` error blob) to Dart — the same transport as
  `@nitroNativeAsync`, one hop instead of three.
- Dart `_openBatched` arms the single-in-flight completion slot for any
  non-callback call and takes an inline completion once after the native call
  returns; `NitroCompletionBatch.takeInline` performs one non-blocking poll
  (no spin loop, no `NitroSpinStats` spin accounting) and parks the slot for
  the port path when the result is not ready.
- Web `callAsync` and web `IsolatePool.dispatch` use `Future.sync` (microtask,
  no timer clamp); web `openNativeAsync` registers directly in `NitroWebPorts`
  instead of allocating a `WebReceivePort` + `StreamController` per call.
  Web sync methods now also run inline between `syncStart`/`syncEnd` (no
  per-call closure) and cache the instance BigInt + error-pointer JS tokens.
- Native completion batch reserves its id/port maps and reuses per-thread
  scratch vectors for message flattening (no 3 heap allocations per batch).
- Dart batched completion removes the `whenComplete` future chain on the
  non-timeout path and runs cleanup directly on completion.
- Kotlin `@nitroAsync` runs `runBlocking` directly on the dedicated worker
  thread (removed the nested `_asyncExecutor.submit(...).get()` hop);
  `_asyncExecutor` remains only for `@nitroNativeAsync` with named daemon
  threads (a blocked bridge pool can no longer keep the JVM alive).

## Where to optimize next per platform

| Platform | Biggest remaining cost | Next lever |
|---|---|---|
| macOS / iOS (Apple) | genuinely cross-thread completion wake (~17–24 µs) and per-call Swift `@_cdecl` shim hops on Swift-impl sync methods | Swift `Task.immediate` inline completion on newer OS/toolchains (evaluated: starts inline but runs synchronous Swift work on the Dart thread, so only safe with an explicit opt-in or protocol sync split); cache/avoid per-call Swift bridge hops |
| Android | JNI/Kotlin compute (~2.1× C++ on emulator) and cross-thread wake (`@nitroAsync` ~19–24 µs, xthread post ~192–282 µs) | measure on physical hardware; C++ hot paths; avoid per-call record `ByteBuffer` copies |
| Web dart2js | JS-call string/property lookups, pure-Dart VM ops | fixed-arity symbol cache (already on dart2wasm), avoid object churn |
| Web dart2wasm | Dart-heap `Uint8List` → JS per-element conversion (~270 MB/s; JS-backed ~26 GB/s) | use `allocateJsBytes()` or pass native-returned (JS-backed) buffers; threaded builds (`NITRO_WEB_THREADS=1`) for CPU work |
| All | raw `Pointer` params/returns and non-void callbacks stay on isolate pool | add Pointer mappings to Kotlin/Swift bridges if those shapes become common; callback support remains blocked on E016 deferred-close safety |

## Reproducing the C-vs-Dart section

`benchmark/tool/format_report.dart` prints this table automatically for every
run (the harness adds `dart_hash`, `dart_sieve`, and `*_dart_over_*` derived
ratios). On dart2js the pure-Dart 64-bit hash case is reported as skipped
because JS numbers are 53-bit doubles; the sieve comparison remains valid.
