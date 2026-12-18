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
| Pure Dart (no bridge) | 21.54 µs | 13.34 µs |
| Nitro C++ | 21.16 µs | 8.44 µs |
| Nitro Swift | 21.22 µs | 8.24 µs |
| Raw FFI → C | 21.56 µs | 8.75 µs |
| MethodChannel | 51.29 µs | 35.28 µs |

- **Pure compute:** Dart is **1.58×** C++ on sieve. That is Dart AOT vs C on
  identical int/branch/memory work.
- **With payload:** FNV-1a is CPU-chain bound; both sit ~21 µs. The 1 KiB
  transfer is ~0.1 µs, so Dart compute (~21.5 µs) ≈ C compute + tiny bridge.
- **Bridge tax:** Nitro C++ vs raw FFI is sub-µs on both workloads; the
  generated layer is essentially the FFI floor. MethodChannel's ~30 µs tax
  survives real work (35.28 vs 8.44 µs on sieve).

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

### Android — OnePlus CPH2447, profile (archived `results/android-full.json`)

| Tier | Sieve (limit 4096) | Sync `add` |
|---|---:|---:|
| Pure Dart | 12.26 µs | — |
| Raw FFI → C | 8.24 µs | 0.016 µs |
| Nitro C++ | 8.47 µs | 0.054 µs |
| Nitro Kotlin (JNI) | **16.69 µs** | 0.551 µs |
| MethodChannel | 176.92 µs | 189.73 µs |

- **Kotlin/JNI compute is ~2× C++** on Android — the JNI boundary plus ART
  boxing dominates the tiny sieve allocation. Prefer the C++ path for hot
  compute on Android; keep Kotlin for platform APIs.
- Sync calls: C++ is ~10× cheaper than Kotlin (0.054 vs 0.551 µs).
- Async was the largest platform gap: `@nitroAsync` scalar/record ~205–206 µs,
  `@nitroAsync` isolate pool 469 µs, `@nitroNativeAsync` 162 µs, inline
  `@nitroFast @nitroNativeAsync` 0.22 µs. The Kotlin generator used to wrap
  `@nitroAsync` in `_asyncExecutor.submit { runBlocking { … } }.get()` — an
  extra executor thread hop on top of the bridge worker thread. That hop is now
  removed (direct `runBlocking` on the already-dedicated worker thread); expect
  Android `@nitroAsync` to move toward the iOS completion-wake floor. Measure
  on a device with `tool/bench.sh -d <device>`.

### Web — Chrome, dart2js and dart2wasm

Browser microbench (`benchmark_cpp_web_perf_test.dart`, test runner build;
profile numbers in `results/web-*.json`):

| Measurement | dart2js | dart2wasm |
|---|---:|---:|
| `@nitroAsync` scalar round-trip (before) | 4,776 µs | 4,705 µs |
| `@nitroAsync` scalar round-trip (after) | **~3.7–4.1 µs** | **~4.1–4.5 µs** |
| `@nitroNativeAsync` scalar round-trip | 4.8–5.1 µs | 6.0–6.2 µs |
| Pure Dart sieve 4096 | 69–71 µs | 14.4–15.0 µs |
| C++ via WASM sieve 4096 | 9.2 µs | 10.2–10.6 µs |
| 64 KB buffer hash — Dart-allocated | 90 µs | 334 µs |
| 64 KB buffer hash — JS-backed (`allocateJsBytes`) | 88 µs | **99.8 µs** |
| Sync `add` (profile archive) | 0.28 µs | 1.34 µs |

The 64-bit pure-Dart FNV-1a hash matches C++ on both dart2wasm and the VM
(`8190020657546715941`); on dart2wasm the perf test verifies this directly.

- The before number was the browser's ~4 ms nested-timer clamp: web `callAsync`
  used `Future(() => …)` (event queue → `setTimeout(0)`). Switching to
  `Future.sync` (microtask) removes it: **~1,100× faster** `@nitroAsync` on web.
- Pure Dart on dart2wasm is ~1.4× C++ on sieve; dart2js test builds are slower
  (`List<bool>` on JS objects; release profile archived: 16.59 vs 9.45 µs =
  ~1.76×).
- Dart→WASM boundary: `.toDart` is a cast on dart2js but a real copy on
  dart2wasm — profile buffer throughput 32,058 MB/s vs 722 MB/s.
- **The dart2wasm typed-data crossing is a conversion, not a view**: handing a
  Dart-heap `Uint8List` to native (`bytes.toJS`, which both `@zeroCopy` and
  arena copy-ins emit) costs ~250 µs for 64 KB (~270 MB/s). A **JS-backed**
  list is already the JS array, so the same crossing is a no-op: ~2.4 µs
  (~26 GB/s), ~100× faster. `allocateJsBytes()` (`package:nitro/web_bridge.dart`)
  returns one; buffers returned from native (`readBytes` → `slice().toDart`)
  are JS-backed already, so passing those back is free. `hashBuffer` drops from
  **334 µs to 99.8 µs** on dart2wasm with a JS-backed input (matching dart2js
  and the C++ compute floor); the perf test asserts both hashes agree.

## Async dispatch cost after the optimizations (macOS, quick profile)

| Case | Baseline | After round 1 | After worker-pool spin |
|---|---:|---:|---:|
| `@nitroAsync` + record | 28.13 µs | 16.87 µs | **2.45 µs** |
| `@nitroNativeAsync` + record | 27.01 µs | 19.55 µs | 15.27 µs |
| `@nitroAsync` scalar | ~18 µs | 17.05 µs | **6.56 µs** |
| `@nitroAsync` isolate-pool shape | — | 34.17 µs | 36.23 µs |
| `@nitroNativeAsync` scalar (inline post) | 11.76 µs | 11.40 µs | 11.76 µs |
| `@nitroFast @nitroNativeAsync` (inline Future) | 0.216 µs | 0.204 µs | 0.226 µs |
| `FutureOr<int>` inline (no Future) | 0.018 µs | 0.018 µs | 0.018 µs |

**The worker-pool spin is the biggest win so far:** `NitroWorkerPool`
workers now spin briefly (bounded, ~2048 pauses ≈ 10–40 µs) between jobs
before parking on the condition variable, instead of paying a futex/condvar
wake on every back-to-back `@nitroAsync` call. The same C++ pool backs the
`<sym>_dispatch` twin for Swift, Kotlin and C++ implementations on every native
platform, so this lowers dispatch latency cross-platform. `@nitroAsync` is now
~11× faster than MethodChannel on macOS and ~5× faster than the Dart isolate
pool path. A standalone C++ serial handshake over the pool measures
**0.23 µs/call** warm vs. the multi-µs condvar wake it replaces.

Changes behind the async numbers:

- `NitroWorkerPool` (`nitro_worker_pool.h`): lock-free atomic `queued_` spin
  before parking, `spinIdle_` counted as available demand for lazy growth, and
  all job closures still inline (64B) — no per-enqueue heap allocation.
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
| macOS / iOS (Apple) | cross-thread completion wake (~15–25 µs) and Swift `Task.detached` + semaphore | inline synchronous completion capture for native-async; avoid `Task.detached` + semaphore for sync Swift impls |
| Android | JNI/Kotlin compute (~2× C++) and coroutine/JNI post overhead | worker-pool spin now removes the condvar wake on `@nitroAsync` (measure on device); C++ hot paths; avoid per-call record `ByteBuffer` copies |
| Web dart2js | JS-call string/property lookups, pure-Dart VM ops | fixed-arity symbol cache (already on dart2wasm), avoid object churn |
| Web dart2wasm | Dart-allocated `Uint8List` → JS conversion (~270 MB/s; JS-backed is ~26 GB/s) | use `allocateJsBytes()` or pass native-returned (JS-backed) buffers; threaded builds (`NITRO_WEB_THREADS=1`) for CPU work |
| All | `@nitroAsync` shapes still on isolate pool (~36 µs vs ~2–7 µs bridge dispatch) | extend native `<sym>_dispatch` to timeout/@NitroResult/@zeroCopy/callback shapes |

## Reproducing the C-vs-Dart section

`benchmark/tool/format_report.dart` prints this table automatically for every
run (the harness adds `dart_hash`, `dart_sieve`, and `*_dart_over_*` derived
ratios). On dart2js the pure-Dart 64-bit hash case is reported as skipped
because JS numbers are 53-bit doubles; the sieve comparison remains valid.
