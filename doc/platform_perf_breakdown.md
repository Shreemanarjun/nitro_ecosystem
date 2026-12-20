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

### macOS — M1 Pro, profile, quick run (fresh)

| Tier | FNV-1a (1 KiB × 16) | Sieve (limit 4096) |
|---|---:|---:|
| Pure Dart (no bridge) | 21.42 µs | 12.81 µs |
| Nitro C++ | 21.68 µs | 8.67 µs |
| Nitro Swift | 21.65 µs | 8.24 µs |
| Raw FFI → C | 21.62 µs | 8.57 µs |
| MethodChannel | 51.34 µs | 33.67 µs |

- **Pure compute:** Dart is **1.48×** C++ on sieve. That is Dart AOT vs C on
  identical int/branch/memory work; Swift beats C++ (8.24 vs 8.67 µs) because
  its bounds-check-eliminated `[Bool]` avoids per-call `calloc`/`free`.
- **With payload:** FNV-1a is CPU-chain bound; both sit ~21.4–21.7 µs. The
  1 KiB transfer is ~0.1 µs, so Dart compute (~21.4 µs) ≈ C compute + tiny
  bridge.
- **Bridge tax:** Nitro C++ vs raw FFI is sub-µs on both workloads; the
  generated layer is essentially the FFI floor. MethodChannel's ~25 µs tax
  survives real work (33.67 vs 8.67 µs on sieve).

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
| Pure Dart | 13.90 µs | — |
| Raw FFI → C | 8.27 µs | 0.026 µs |
| Nitro C++ | 7.76 µs | 0.053 µs |
| Nitro Kotlin (JNI) | **16.44 µs** | 1.021 µs |
| MethodChannel | 165.21 µs | 346.19 µs |

- **Kotlin/JNI compute is ~2.1× C++** on the emulator — the JNI boundary plus
  ART boxing dominates the tiny sieve allocation. Prefer the C++ path for hot
  compute on Android; keep Kotlin for platform APIs.
- Sync calls: C++ is ~19× cheaper than Kotlin on the emulator (0.053 vs
  1.021 µs).
- Async on the emulator after removing the nested `_asyncExecutor.submit`
  hop and adding worker-pool spin: `@nitroAsync` record 112.4 → **73.1 µs**,
  scalar 86.1 → **70.5 µs**; isolate pool 382.4 µs; `@nitroNativeAsync`
  record 202.0 µs, scalar 137.4 µs, inline `@nitroFast @nitroNativeAsync`
  0.192 µs and `FutureOr<int>` 0.024 µs. Android thread wakeups dominate the
  remaining async cost — measure on real hardware with
  `tool/bench.sh -d <device>`.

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

| Case | Before (Aug 2026) | macOS M1 Pro | Android emulator (arm64) |
|---|---:|---:|---:|
| `@nitroAsync` + record | 28.13 µs | **6.20 µs** | **73.09 µs** |
| `@nitroNativeAsync` + record | 27.01 µs | 14.46 µs | 201.97 µs |
| `@nitroAsync` scalar | ~18 µs | **5.10 µs** | **70.51 µs** |
| `@nitroAsync` isolate-pool shape (`@NitroAsync(timeout:)`) | 34.17 µs | 31.72 µs | 382.38 µs |
| `@nitroNativeAsync` scalar (inline post) | 11.76 µs | 11.04 µs | 137.43 µs |
| `@nitroFast @nitroNativeAsync` (inline Future) | 0.216 µs | 0.192 µs | 0.192 µs |
| `@nitroFast @nitroNativeAsync` (`FutureOr<int>`) | 0.018 µs | 0.018 µs | 0.024 µs |

**The worker-pool spin is the biggest win so far:** `NitroWorkerPool`
workers now spin briefly (bounded, ~2048 pauses ≈ 10–40 µs) between jobs
before parking on the condition variable, instead of paying a futex/condvar
wake on every back-to-back `@nitroAsync` call. The same C++ pool backs the
`<sym>_dispatch` twin for Swift, Kotlin and C++ implementations on every native
platform, so this lowers dispatch latency cross-platform. `@nitroAsync` is now
~4–5× faster than MethodChannel on macOS (6.20 vs 25.88 µs) and ~5–6× faster
than the Dart isolate pool path (31.72 µs). A standalone C++ serial handshake
over the pool measures **0.23 µs/call** warm vs. the multi-µs condvar wake it
replaces.

Changes behind the async numbers:

- `NitroWorkerPool` (`nitro_worker_pool.h`): lock-free atomic `queued_` spin
  before parking, `spinIdle_` counted as available demand for lazy growth, and
  all job closures still inline (64B) — no per-enqueue heap allocation.
- Bridge dispatch eligibility now covers `@NitroResult` and typed-data returns
  (including `@zeroCopy` typed data) on every backend, not just plain argument
  and return kinds. Only `timeout:`, `@mainThread`, typed `Map`/`NativeHandle`/
  `Pointer` returns and function/pointer/AnyNativeObject/custom-type parameters
  still fall back to the isolate pool.
- Swift-impl modules on Apple: bridge-dispatched `@nitroAsync` no longer waits
  on a worker-pool thread holding a `DispatchSemaphore`. The generated C++
  `<sym>_dispatch` wrapper forwards straight to a Swift `_async` `@_cdecl`
  stub that awaits the impl inside `Task.detached` and posts the result (or a
  `@NitroResult` error blob) to Dart — the same transport as
  `@nitroNativeAsync`, one hop instead of three.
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
| macOS / iOS (Apple) | cross-thread completion wake (~11–23 µs) and sync Swift shim on Swift-impl modules | inline synchronous completion capture for native-async; cache/avoid per-call Swift bridge hops |
| Android | JNI/Kotlin compute (~2.1× C++ on emulator) and thread wakeup (~70 µs `@nitroAsync`) | measure worker-pool spin on real hardware; C++ hot paths; avoid per-call record `ByteBuffer` copies |
| Web dart2js | JS-call string/property lookups, pure-Dart VM ops | fixed-arity symbol cache (already on dart2wasm), avoid object churn |
| Web dart2wasm | Dart-heap `Uint8List` → JS per-element conversion (~270 MB/s; JS-backed ~26 GB/s) | use `allocateJsBytes()` or pass native-returned (JS-backed) buffers; threaded builds (`NITRO_WEB_THREADS=1`) for CPU work |
| All | `@nitroAsync` shapes still on isolate pool (~32 µs macOS / ~382 µs emulator) | cover `timeout:` / `@mainThread` / typed `Map` / `NativeHandle` / function-parameter shapes natively |

## Reproducing the C-vs-Dart section

`benchmark/tool/format_report.dart` prints this table automatically for every
run (the harness adds `dart_hash`, `dart_sieve`, and `*_dart_over_*` derived
ratios). On dart2js the pure-Dart 64-bit hash case is reported as skipped
because JS numbers are 53-bit doubles; the sieve comparison remains valid.
