## 1.1.0

- **Perf (lazy init):** Swift registries now accept `register(factory:)` so `nitrogen link` and plugin templates defer `Impl()` construction until first use, while keeping the eager `register(_ impl:)` overload. Kotlin `registerFactory` pins only the bridge class (`registerClass`) and defers JNI method/struct ID caching to first native use via the pinned class loader; generated Dart bridges share one cached bootstrap per `libName|checksum`.
- **Compatibility (mixed instance ids):** generated Dart impls register/unregister with `layout: NitroInstanceRegistry.packed53Layout` so older 47-bit-local plugins using the legacy layout do not collide in `NitroInstanceRegistry`.
- **Fix (instance ids on dart2js):** generated instance ids now pack `[16-bit module scope][37-bit local id]` instead of 47 local bits, keeping every id inside JavaScript's exact 53-bit integer range. On dart2js the previous 63-bit ids rounded when returned through `dartI64`, so every bridge call looked up an unknown instance and failed with `NotInitialized`. Regenerate modules built with older Nitro versions on the web target.

## 1.0.0

Coordinated 1.0.0 release. Regenerate and re-run `nitrogen link`. This release contains breaking wire/identifier changes and the accumulated transport/codec fixes below.

- **Breaking (`DateTime` wire):** `DateTime` now crosses as `int64_t` microseconds since epoch in every transport and struct slot; Swift conversion range is documented.
- **Breaking (generated C/C++ identifiers):** Foundation-colliding types (`Point`, `Size`, `Rect`, `Style`, `Duration`, …), enum constants, include guards and helper names are module-scoped (`geo_Point`, `NITRO_GEO_STYLE_A`, …). Update hand-written C++ spellings and regenerate.
- **Breaking (custom codecs):** `NitroByteCodec<T>` is the unified contract; `NitroWireCodec<T>` implements it, and `NitroFfiCodec<T>` is the native alias. One codec works on native and web.
- **New:** `@NitroResult` carries every supported value shape (maps, custom types, structs, records, variants, typed data, nullable), including `@nitroNativeAsync` result encoding/unpack and late-completion drop cleanup.
- **New:** non-flat `@HybridStruct` fields — nested struct, `Map<String, V>`, `NitroAnyMap`, `@HybridRecord`, `@NitroVariant` and `@NitroCustomType` — are supported by Dart FFI, web wasm32, Kotlin/Swift codecs, C++ clone/release/inline codecs, and JNI pack/unpack (no nullptr stubs). `TcPayloadBag` integration coverage spans macOS, iOS, Android and both web compilers.
- **New:** `Map`/`NitroAnyMap` properties and stream items, nullable map values for every codec kind, dynamic map JSON parity on native/web, and `Stream<AnyNativeObject>`/nullable/compound struct streams on every backend.
- **New:** open generator target/language registry with per-bundle metadata; CLI discovers targets and output paths from it.
- **Fix (streams):** `Stream<Map<String, V>>` and `Stream<NitroAnyMap>` validate instead of E011, except nested maps (`V` is a `Map`) and non-String-key maps, which remain rejected (E003/E008/E018); framed blobs cross as owned buffers, nullable maps post/receive `kNull` on every backend, map params keep their `Arena`, and JNI skips record-class caches for stream containers. `Stream<AnyNativeObject>` posts the int64 id (Swift protocols use `Int64`/`Int64?`), and nullable/compound struct streams deep-clone per subscriber and release failed posts through the generated release symbol.
- **Fix (ownership/lifetime):** consuming record decoders and `LazyRecordList` own their block without double-free; stream cancel uses an in-flight post barrier; completion drop hooks run on late completions.
- **Fix (validation):** unsupported list/tuple/custom stream items reject with E011; value-returning callbacks on async worker bridges are rejected with E016 while void callback listeners remain allowed.
- **Fix (scoping):** generated headers compile safely after Foundation/UIKit in user `.mm` and CocoaPods files; `verify_record_wire` exercises 26 record families across C++, Swift and Kotlin.
- **Performance:** native dispatch for `@NitroResult`, `@zeroCopy`, `Map`, `NativeHandle`, `AnyNativeObject`, custom types, `timeout` and `@mainThread`; direct Swift async stubs; inline native-async capture; worker-pool spin and web JS-backed buffers.

## 0.9.3

- **Perf (`@nitroAsync`):** more shapes now use the bridge `<sym>_dispatch` twin on every native backend instead of the Dart isolate pool: `@NitroAsync(timeout:)` (Dart-side `.timeout` on the native future; Kotlin also keeps `withTimeout`), `@mainThread`, `Map`/`NitroAnyMap` and `NativeHandle` returns, and `AnyNativeObject`/`@NitroCustomType` parameters. Void callback params are handled in dispatch code too, though the validator still rejects callbacks on `@nitroAsync` (E016). Only raw `Pointer` params/returns (no Kotlin mapping) and value-returning callbacks stay on the isolate pool.
- **Perf (`@nitroAsync`):** `@NitroResult` and typed-data returns (copied or `@zeroCopy` typed data) now use the bridge `<sym>_dispatch` twin on every native backend instead of the Dart isolate pool. For Swift-impl modules on Apple, `<sym>_dispatch` forwards straight to a Swift `_async` `@_cdecl` stub that awaits the impl in `Task.detached` and posts the result (or `@NitroResult` error blob) directly, skipping the C++ worker-pool wrapper and sync Swift stub. `@NitroResult` unpack closures name their `NitroOk`/`NitroErr` type argument so inference is not widened to `Object`.
- **Fix (custom types / callbacks):** dispatched C++ twins copy fixed-size custom-type buffers before enqueueing; Swift stubs pre-decode `[UInt8]` buffers before `Task.detached` and convert callback params; `CppHeaderGenerator` emits callback signatures and the worker dispatcher does not duplicate the callback parameter name.
- **Fix (nullable `Pointer` params):** a Dart `null` for `Pointer<T>?` crosses as the null pointer instead of throwing a type error; generated Kotlin no longer emits `Any??` for a nullable pointer type.
- **Fix (C++ interface):** `AnyNativeObject` params/returns map to `int64_t` in the generated abstract interface, starter impl and mock (was `void*`), matching the C header and bridge dispatch.
- **Fix (Swift, `@nitroAsync`):** nullable returns normalize consistently in the async stub; `@NitroResult` async calls post encoded blobs and surface unregistered implementations as errors; custom-type async returns compile and copy their fixed-size encoded bytes.

## 0.9.2

- **Fix (Swift, #66):** a `@nitroAsync` method that throws completes its Future with a `HybridException`. Before, the bridge dropped the error: a `@HybridStruct` return crashed the app (SIGSEGV at 0x0), and scalar, string, enum, record, variant and date returns resolved to a default or null. Regenerate.
- **Changed (Swift):** with no registered implementation, sync, `@nitroAsync` and `@nitroNativeAsync` calls throw a `HybridException` (`NotRegistered`) naming the fix, where they returned 0, `""`, false or null.
- **Fix (Swift):** a `@nitroAsync` method returning `String?` that returns nil reaches Dart as null, not `""`.
- **Fix (Swift):** `@nitroAsync` methods returning a nullable `@HybridStruct` or `@HybridRecord` compile; the bridge declared a double optional.
- **Fix (Dart, web):** a non-nullable struct, record, variant, map or custom-type async result that arrives as a null pointer throws a `StateError` instead of dereferencing address 0.
- **Fix (Dart):** a sync non-nullable `@HybridRecord`, map or list return that comes back as a null pointer (an unregistered Swift implementation) throws a `StateError` instead of reading address 0.

## 0.9.1

- **Changed:** generated code compiles at Dart 3.7, so a plugin can declare `sdk: ^3.7.0` and run on Flutter 3.29. The generator itself still needs Dart 3.11 (`analyzer`).

## 0.9.0

Breaking release. Move every Nitro plugin in an app to `^0.9.0` together, regenerate, and re-run `nitrogen link`.

- **Breaking (hand-written Swift):** maps are typed. A protocol method takes and returns `[String: Int64]`, `[String: Config]`, or `[String: Any]` for `NitroAnyMap`, where it was `Any`; change your implementation's signatures.
- **Breaking (hand-written Swift):** `NitroRecordWriter.toNative()` empties the writer, and `bytes` is a read-only copy.
- **Breaking (hand-written C++):** `NitroRecordWriter::_buf` is gone and the writer is not copyable; read the payload with `toBuffer()`.
- **Changed (architecture):** the extractor, the validator and the C bridge, web and Swift function generators are one file per concern. The generated output is the same; code that imports `package:nitro_generator/src/…` must follow the moves. See `doc/generator_architecture.md`.
- **New (Swift):** the registry finds the implementation through `<Class>ImplementationProvider` when nothing registered one, as in DartNative, which never calls the plugin's `register(with:)`. It logs once if there is none; before, every call returned a default value silently.
- **Fix (Linux):** a process that had made one async call never exited. The bridge's worker pool was a static object, destroyed at exit while its threads still waited on it, which blocks on glibc. Regenerate.
- **Perf:** typed-data fields of a `@HybridRecord` reach Dart without the Dart-side copy, on every backend and with no annotation. Needs nitro 0.9.0.
- **Perf (C++):** a record or variant is built in the block Dart receives (one copy fewer per return); `List<int>` / `List<double>` fields are one copy each way (5–9× faster); `List<bool>` encodes 3× faster.
- **Perf (Kotlin, measured on ART in an emulator):** scalar records encode 3× and decode 2× faster; lists of records 5× and 2×; `List<int>` / `List<double>` 20× and 9×; typed lists up to 16×; `List<String>` 4× and 2×.
- **Perf (Swift):** scalar records encode 3–4× faster; `List<int>` / `List<double>` 30× faster to write and 10× to read, `List<bool>` 20×; `List<String>` 6× faster to write.
- **Perf (Dart):** maps decode in place; record and variant values no longer allocate per entry.
- **Fix:** `@zeroCopy` typed-data returns stay valid when returned from `Isolate.run` / `compute` (new `<lib>_nitro_adopt` exports). Needs nitro 0.9.0.
- **Fix (Kotlin):** a record with a `String?`, a nullable typed list or a nullable `List` field did not compile.
- **Fix:** a leading U+FEFF was dropped from Swift record strings, and from map keys and values in Dart and Swift.
- **Fix (C++):** the record reader's bounds check could wrap on a corrupt length.
- **New:** `@NitroResult` carries every kind of value on Kotlin, Swift, C++ and web: nullable values, `DateTime`, `uint64`, `List`s of scalars, enums, records or variants, typed data, `@HybridStruct`s, `Map<String, V>` and `NitroAnyMap` (it was scalars and records). The native method returns the value itself; what it cannot carry (a list with nullable items, …) is the new E015 case.
- **New:** a `Map<String, V>` or `NitroAnyMap` works in any position on Kotlin and Swift: a return with no map parameter, any parameter, several maps on one method, and a nullable map both ways. It was one map parameter with a map return.
- **Perf:** map round trips are 3–4× faster on Swift (iPhone 12: 256 `int` entries 138 → 40 µs, 256 records 455 → 113 µs) and take 30–50% less time on Kotlin (emulator).
- **New:** typed data is returned with no annotation, nullable too, from sync, `@nitroAsync` and `@nitroNativeAsync` methods: the implementation returns `ByteArray` / `Data` / `[Float]` / `std::vector<float>` and the bridge copies it. It is the faster return except for large buffers on a C++ implementation, where `@zeroCopy` avoids the copy.
- **New:** `Map<String, @HybridStruct>`, and a `@HybridStruct` returned from a callback, for structs of non-null `int` / `double` / `bool` / `String` fields.
- **Fix (modules implemented in C++ on every platform):** a callback with a `double`, `bool`, `String`, enum or struct argument or return value was called with the wrong ABI or did not compile; it goes through the same adapter as mixed modules now. A `String` callback argument and a record return also compile on desktop.
- **Fix (Swift):** a callback that returns a record, variant or enum trapped when the Dart closure threw (a force-unwrap); the call that invoked it now fails with an error, as on Kotlin and C++.
- **Fix (C++):** a synchronous `NitroAnyMap` return did not compile.
- **Fix (Swift):** an error thrown by an `@nitroAsync` method that returns a map or typed data is reported instead of turning into null.
- New validator error: a `Map` or `NitroAnyMap` property on a Kotlin or Swift implementation (`INVALID_PROPERTY_TYPE`). It generated native code that could not build; use a method.
- **Fix (C++ starter and mock):** `*.impl.g.cpp` and `*.mock.g.h` declare the interface's own signatures (optionals, wrapped results and native-async methods differed).
- **Fix (Swift):** a `DateTime` returned from native lost a millisecond for about half of all values (the conversion truncated); it rounds now, on every path.
- **Fix:** a `@NitroVariant` whose cases each hold at most one `int`/`double`/`bool` could not be decoded from native in a module without a web target (the tag was read from the length prefix: "Unknown tag", or another case).
- **Fix:** a `@NitroResult` of a `@NitroVariant` did not compile (Dart).
- **Fix (Swift):** a `@NitroResult` value encoding to 256 bytes or more (a String of 252) came back as garbage (the length was read from one byte), and every result leaked a block.
- **Fix:** a `@NitroResult` of a `@HybridEnum` did not compile (Dart; Swift).
- **Fix:** a `@NitroResult` call the bridge could not run (an unregistered instance, a throw before the call) returned null and Dart read through it; it is a `NitroErr` now.
- **Fix (C++):** a `@NitroResult` method on a module implemented in C++ on every platform compiles; its definition used the plain return type against a header that declared the result blob.
- New gates `tool/verify_record_wire.dart` (C++, Swift and Kotlin codecs against Dart's bytes) and `tool/verify_record_lend.dart`; `verify_cpp_bridge_compiles.dart` now fails its CI step on a compile error.

## 0.8.8

- **Fix (iOS/macOS archives):** every exported bridge function is now kept by the archive strip; the methods Dart calls were stripped (`Failed to lookup symbol`). Regenerate. Thanks [@JoniDS](https://github.com/JoniDS) (nitro_http#4).
- **Fix (iOS/macOS):** a `@HybridStruct` or `@HybridEnum` named like a Foundation type (`Point`, `Size`, `Style`, …) compiles. Needs `nitrogen link` 0.8.8.
- **Fix (per-platform modules):** macOS-only Swift modules get their Swift bridge; Android-only and Apple-only bridges no longer break the other platform's build; a missing `#if` before `#elif` is fixed.
- **Fix:** a C++ module using a `@NitroVariant` declares it in Swift; generated C enums have include guards (CocoaPods).
- **Fix:** an async method that takes a callback delivers the callback before its future completes. Needs nitro 0.8.8.
- New validator errors: `E021` (a type named `Protocol` or `Nil`) and `E022` (a name Swift reserves, such as `where` or `init`).
- New `tool/verify_release_symbols.dart`: checks a built archive, APK or AAB for every symbol the generated code looks up at runtime.

## 0.8.7

- Coordinated 0.8.7 release; no generator changes.

## 0.8.6

- Coordinated 0.8.6 release; no generator changes.

## 0.8.5

- Coordinated 0.8.5 release; no generator changes.

## 0.8.4

- `@zeroCopy` `TypedData` params now pass a native-backed view (e.g. `NitroBuffer`) straight through by pointer instead of copying; a plain heap list still falls back to the copy. `@zeroCopy` returns register their view for the same pointer-only hand-back.
- Nullable `TypedData` now round-trips null: a `@zeroCopy` `Uint8List?` return and a nullable `TypedData` struct field decode a native null pointer to Dart `null` instead of dereferencing it.

## 0.8.3

- Instance-lookup cache: 32 direct-mapped slots (was 8) — fewer mutex fallbacks when a call loop rotates between many live instances of one hybrid class.

## 0.8.2

- Drop the explanatory comment from the generated Apple strip-survival block; the `.desc` markers are unchanged.

## 0.8.1

- iOS/macOS: mark every `NITRO_EXPORT` function REFERENCED_DYNAMICALLY in the
  generated bridge so Xcode's archive strip (`STRIP_STYLE=all`) keeps the FFI
  entry points — fixes `dlsym … symbol not found` on archived/TestFlight builds,
  with no app-side `STRIP_STYLE`. Thanks [@ndelanou](https://github.com/ndelanou)
  for reporting (nitro_http#3).

## 0.8.0

Experimental — opt-in `@Native` / native-assets FFI path (`--native-assets`), off
by default; the `_dylib` path is unchanged.

- All-C++ modules bind C symbols via top-level `@Native` externals against a code
  asset — the only form that resolves on Android. Wide type coverage: nullable
  prims, uint64, DateTime, enum, struct, record, variant, anyMap, AnyNativeObject,
  NativeHandle params, TypedData, callbacks, async/stream.
- Zero-copy `TypedData` leaf params pass `list.address` (no memcpy); a non-leaf
  call emits a comment naming params that fall back to a copy.
- An ineligible module opting in emits a comment naming the first disqualifier.

## 0.7.12

Changed
- Completion-spin ABI hardened for multi-isolate safety (see nitro 0.7.12):
  `<lib>_nitro_arm` now returns `int32_t` (1 = claimed the shared slot, 0 = not),
  and a new `<lib>_nitro_disarm` export releases a claim whose call threw. The
  Dart binding looks up `arm` as `int Function(int)` and passes `disarm:` to
  `NitroCompletionBatch`. Regenerate native projects (`nitrogen generate` +
  `nitrogen link`) to pick up the new exports.

## 0.7.11

- No change to generated output (byte-identical to 0.7.10). Pinned two
  invariants with tests/docs: a port-posting `@nitroNativeAsync` binding is never
  `isLeaf`, and the GC finalizer does not (cannot) close callback
  `NativeCallable`s — callback-bearing instances must be `dispose()`d. Version
  sync with nitro 0.7.11.

## 0.7.10

Added
- Completion batcher emits two native-only exports (`<lib>_nitro_arm`,
  `<lib>_nitro_poll`) backing the optional `@nitroNativeAsync` completion spin
  (issue #57, `NitroConfig.nativeAsyncSpinUs`). No per-method generated code
  changes; web binds neither symbol.

## 0.7.9

Fixed
- `@nitroFast` error handling is the same everywhere: the call stays bare
  (no `callSync`), and the error slot is read in debug builds only (inside an
  `assert`) — a native throw surfaces as a `HybridException` in development
  and costs nothing in profile/release. Previously native swallowed it in
  every build mode while web always checked. Fast property accessors too.
- Modules whose language differs across platforms build and run: a module C++
  on one Apple platform and Swift on the other gets its `@_cdecl` stubs on
  the Swift one only (`#if os(...)`; protocol, registry and types stay on
  both, so existing impl classes keep compiling); `android: NativeImpl.cpp` in an otherwise
  Swift/Kotlin spec uses direct C++ dispatch instead of JNI; stream emit
  helpers are file-local, so two modules may share a stream name.
- Shared types across `.native.dart` files, in every shape: record fields
  typed with a type from another file (enum, struct, record) encode as that
  type (were read as `int`); a type-only file may build on another type file,
  and owns the Dart codec of its structs (importers reuse it, never
  duplicate), and its Kotlin imports the other file's package; C++ modules
  get imported variants' structs and codecs.
- Callbacks taking a `@HybridRecord` compile: Dart decodes through the
  record's extension, and the C definition matches the header (`void*`).
- Swift and Kotlin: a variant field named `w` no longer shadows the writer.
  Swift: a `Map<String, T>` parameter is passed with its real label (was
  `value:`). Kotlin: a type file declaring a variant carries its own
  `RecordReader`/`RecordWriter`, and a module decodes/encodes an imported
  variant with the owner package's classes.

## 0.7.8

Added
- Method annotations work on getters (`@nitroFast`, `@nitroAsync`,
  `@nitroNativeAsync`, `@mainThread`, `@zeroCopy`, `@nitroOwned`,
  `@nitroResult`); natively they stay properties (Swift `var`, Kotlin `val`,
  C++ `get_x()`). An unannotated `Future` return now hints at `@nitroAsync`.
- Read/write properties take per-accessor `@nitroFast` / `@mainThread`
  (e.g. on both `get volume` and `set volume`).

Fixed
- Shared types across modules (type-only `.native.dart` files) now work with
  web-capable modules and on every backend: the type file takes the web-split
  layout when a web module imports it, split libraries import it, imported
  struct streams decode eagerly, C++ modules get the shared record structs,
  Swift struct shadows are visible to other modules' bridge files, and Kotlin
  imports and JNI class paths name the owning file's package.
- Plugins with two or more C++ modules link on Apple: the per-bridge
  `_nitro_release_instance_streams` helper is file-local (was a duplicate symbol).

## 0.7.7

Fixed
- Nullable typed-data parameters (`Uint8List?`, `Float32List?`, …) compile and
  arrive as `null` on every backend.
- Stream items that are never delivered (cancel mid-burst) are freed instead
  of leaking.
- Typed-data streams (`Stream<Uint8List>`, `Stream<Float32List>`, …) deliver
  their bytes on every backend (they posted `null`, and did not compile on Swift).
- `Stream<DateTime>` on Swift delivers the date instead of `null`.
- Swift `Uint16List` / `Uint32List` parameters map to `[UInt16]` / `[UInt32]`
  (the signed mapping did not compile).
- The async `@zeroCopy` return error suggests a working fix.

Changed
- Every stream is batched by the bridge, whatever its backpressure mode; no
  item dropped or reordered. 256-item `dropLatest` burst: 1209 → 138 µs.
- `Map<String, T>` codec: one-pass encode and ASCII fast path, same wire bytes.
  16-entry echo: 2.71 → 1.66 µs.
- `@nitroAsync` struct and nullable-primitive returns run on bridge dispatch.
- Kotlin/JNI number-only calls skip the per-call local-reference frame.
- Generated instance create/dispose builds its log messages (and the init
  `Stopwatch`) only at verbose logging.
- Generated code encodes `String` params, struct fields and callback results
  with `toNitroUtf8` (ASCII fast path, nitro 0.7.7).

## 0.7.6

Added
- `FutureOr<T>` return types on `@nitroAsync`, `@nitroNativeAsync` and
  `@nitroFast @nitroNativeAsync` methods. The generated method drops the
  `async` wrapper: an inline method returns the value itself (no Future, no
  microtask), a dispatched or native-async method returns the bridge future
  as is. A disposed call then throws synchronously instead of failing the
  future. Native emitters see the inner type, as with `Future<T>`.
  macOS: inline call 0.21 µs (`Future<int>`) → 0.018 µs (`FutureOr<int>`), the
  `@nitroFast` leaf floor.
- `@nitroAsync` dispatches on the bridge on every backend: a `<sym>_dispatch`
  twin runs the unchanged sync export (JNI, Swift shim or C++ virtual
  dispatch) on `NitroWorkerPool`, moves the thread-local error into the call
  and posts by kind through the completion batcher. No isolate hop. Stay on
  the isolate pool: per-method timeouts, `@NitroResult`, `@zeroCopy`,
  typed-data / `@HybridStruct` / nullable-primitive returns, maps,
  `@mainThread`, and function/pointer/`AnyNativeObject`/custom-type
  parameters (`BridgeSpec.dispatchesAsync`). macOS C++: 29.6 → 24.3 µs.
- `@NitroStream(backpressure: Backpressure.batch)` is one mechanism on every
  backend: native posts per item, the stream port is bound to the library's
  completion batcher (`coalesce` at register, `uncoalesce` at release), so
  everything emitted while Dart is busy arrives as one `[item, item, ...]`
  message and Dart acks after each. Every item kind, `@HybridStruct`
  included; `batchMaxSize` is ignored. The Kotlin/Swift accumulators, their
  JNI/shim batch helpers and the `[count, items...]` / string-array / framed
  batch wires are gone, and so is validator E005. 256 ints: 1116 → 110 µs;
  256 structs: 1312 → 283 µs (macOS C++, per burst).
- `@nitroNativeAsync` completions share one port per library
  (`NitroCompletionBatch`); the generated bridge header redirects every
  `Dart_PostCObject_DL` through `<lib>_nitro_post`, Swift posts through it
  too. Bursts of 16/64/256 in-flight calls: 278/1015/3768 → 63/133/531 µs.
- Struct returns are deep-copied (`_nitro_clone_<Struct>`: strdup'd strings,
  copied typed-data fields, `@zeroCopy` fields skipped) at every return site;
  the direct-C++ path used to hand Dart a pointer the impl still owned.

- `@NitroEntryPoint`: per annotated top-level function, a typed
  `run<Name>InBackground(...)`, a `@pragma('vm:entry-point')` wrapper,
  `has<Class>BackgroundHost()` and `active<Class>BackgroundJobs()`. Entries may
  be sync, `Future<T>` or `Stream<T>`; any record-wire type in any parameter
  shape. Errors arrive as `NitroBackgroundException`.
- Headless engine hosts: Android (`FlutterEngineGroup`, job id as entrypoint
  arg) and iOS (`FlutterEngineGroup`, `libraryURI`). macOS/desktop/C++-only
  specs run entries on a spawned isolate; web throws `UnsupportedError`.
- Native-initiated jobs: Kotlin `runInBackground(context, entry, text, onDone)`
  and `runInBackgroundAndWait(...)`, Swift `<Class>Background.run(entry:text:onDone:)`
  and an `async` form, `activeBackgroundEngines()` / `activeEngines`.
- Validator codes `ENTRY_POINT_UNSUPPORTED_TYPE`, `ENTRY_POINT_DUPLICATE`,
  `ENTRY_POINT_NO_NATIVE_TARGET`, `FAST_NOT_SYNC`.
- `<Class>Defaults` mixin: every spec member as `throw UnimplementedError`, for
  hand-written fakes (`class Fake extends Foo with FooDefaults`).
- `@nitroFast` (nitro_annotations): hot-path contract; the `...Fast` name
  suffix still works.
- `@nitroFast` + `@nitroNativeAsync`: the Dart signature stays `Future<T>` but
  the bridge call is synchronous and the future completes inline — no port, no
  post, no isolate wake; native emitters see a plain sync method. macOS
  (profile): 16.2 µs → 0.18 µs per call.
- Entry points take every parameter kind: `void` callbacks with positional
  parameters (proxied back to the submitting isolate over a port; closed when
  the job ends), `NativeHandle`/`Pointer`/`AnyNativeObject` by address or id,
  `@NitroCustomType` through its codec, `int`- and enum-keyed maps.
  `NitroAnyMap` uses its binary codec. New C export `<lib>_bg_post`.

Changed
- Sync calls run their body between `NitroRuntime.syncStart` / `syncEnd`
  instead of a `callSync` closure; `_nitroFree` / `_nitroAlloc` bindings are
  leaf.
- Record/variant `toNative` uses `RecordWriter.acquire()` / `release()`.
- Hot-path methods without arena arguments emit a bare leaf body (no
  `callSync` closure, no error-slot check, no diagnostics). AOT: 175 ns → 19 ns
  per call, level with hand-rolled `isLeaf` FFI (20 ns). (#51)
- Methods with `NativeHandle<T>` parameters bind `isLeaf: true`; handle
  returns stay non-leaf. (#52)

Performance
Same benchmark app before and after this release (`benchmark/example`,
macOS M4, `flutter drive --profile`, quick mode; medians, µs per call or per
burst). The reference rows (raw FFI, `@nitroFast`, MethodChannel) moved within
noise. Mobile uses the same code paths but was not benchmarked on a device.

| case | before | after | speedup |
|---|---:|---:|---:|
| raw `dart:ffi` leaf (floor) | 0.013 | 0.013 | 1.0× |
| `@nitroFast` add | 0.013 | 0.014 | 1.0× |
| checked add (C++) | 0.273 | 0.033 | 8.4× |
| checked add (Swift) | 0.280 | 0.032 | 8.6× |
| checked handle param | 0.259 | 0.024 | 10.9× |
| `String` round-trip | 0.537 | 0.193 | 2.8× |
| `@HybridStruct` round-trip | 0.408 | 0.107 | 3.8× |
| `List<@HybridRecord>` round-trip | 1.574 | 1.186 | 1.3× |
| `Map<String,int>` round-trip | 3.446 | 2.686 | 1.3× |
| `@nitroAsync` scalar / record | 29.6 / 30.5 | 23.8 / 24.4 | 1.2× |
| `@nitroNativeAsync` scalar / record | 13.3 / 29.3 | 11.7 / 23.8 | 1.1× / 1.2× |
| `@nitroFast @nitroNativeAsync` inline (`Future<T>`) | 16.2 | 0.21 | 77× |
| `@nitroFast @nitroNativeAsync` inline (`FutureOr<T>`) | 16.2 | 0.018 | 900× |
| native-async burst, 16 in flight | 278 | 69 | 4.0× |
| native-async burst, 64 in flight | 1,015 | 140 | 7.3× |
| native-async burst, 256 in flight | 3,768 | 560 | 6.7× |
| MethodChannel add | 29.8 | 25.9 | 1.2× |

Stream coalescing is new, so it is measured against per-item posting in the
same run (256 items per burst):

| stream item | per-item | `Backpressure.batch` | speedup |
|---|---:|---:|---:|
| `Stream<int>` | 1,118 | 103 | 10.8× |
| `Stream<@HybridStruct>` | 1,283 | 290 | 4.4× |

Fixed
- Direct C++ bridge (Linux, Windows, macOS/iOS with `NativeImpl.cpp`): a
  returned `@HybridStruct` was copied shallowly, so its `String`, typed-data
  and nested-struct pointer fields still pointed at the caller's arena and
  Dart's `freeFields` freed them — glibc aborts (type-coverage §71 on Linux).
  Every struct return site (sync, `@nitroAsync`, property getter) now hands
  back a deep copy (`_nitro_clone_<Struct>`: `strdup` / `malloc`+`memcpy`).
- `NativeHandle<T>` parameters were passed as the wrapper object instead of
  `.pointer` (compile error in the generated FFI part).
- Direct C++ bridge did not emit `<symbol>_release` for `@NitroOwned` handles
  (symbol lookup failure at runtime).
- Web bridge: `invalid_override` suppression now covers handle/pointer
  parameters, not only returns.

Specs without entry points generate byte-identical output. **Re-run
`nitrogen generate`; plugins with entry points also `nitrogen link`.**

## 0.7.5

Added
- Every generated header carries `spec-sha256: <hash of the spec file>` —
  what `nitrogen generate --check` now compares (#42).

Fixed
- Reproducible output across Flutter SDKs (#50): `dart_style` is pinned to
  3.1.13 instead of floating on `^3.1.7`, so formatting no longer depends on
  which SDK regenerated. This raises the `analyzer` floor to 13.1.

**Re-run `nitrogen generate`.**

## 0.7.4

Changed
- Apple direct-C++ uses the multi-instance registry (was a single `g_impl`);
  a missing impl posts null instead of hanging the `Future`.
- Stream ports are partitioned by instance — no cross-instance events;
  destroying an instance releases its ports.

Fixed
- `destroy_instance(0)` no longer erases the `register_impl` slot — the first
  `dispose()` of a factory-less plugin killed every other instance.

Added
- Web hot-restart safety: `nitro_web_instance_changed()` (EM_JS) claims
  ownership per module instance; stale emitters check
  `__nitroInstances["<lib>"]` and stand down when superseded.

**Re-run `nitrogen generate`.**

## 0.7.3

- Ecosystem sync for `nitrogen_cli` 0.7.3 (web-specific C++ impl, bridge-checksum
  stamp in `build_web.sh`). **Re-run `nitrogen generate`.** No changes to this
  package.

## 0.7.2

Fixed
- The web bridge emitted NAMED parameters as positional, so the generated
  `_XWebImpl` was not a valid override of the spec — any method with a named
  parameter failed to compile on web. **Re-run `nitrogen generate`.**
- `SYNC_RECORD_RETURN` fired on `@NitroNativeAsync` methods returning a
  `@HybridRecord`. The rule ignored `isNativeAsync`, so a method that returns a
  `Future` was reported as a blocking synchronous decode.

## 0.7.1

Added
- Nullable `@HybridStruct` fields. Pointer fields use `nullptr`; scalars and
  enums use a synthesized `<field>HasValue` byte.
- Nullable Map values — `Map<String, int?|double?|bool?|String?>`, null = tag 0.
- Web `@HybridStruct` fields: `String`, TypedData, nested structs.
- `WireKind` — one closed type classification; switches over it are exhaustive.
- E018 (nullable Map value the wire cannot carry), E020 (duplicate
  `@HybridEnum` native values).

Fixed
- Nullable `@HybridStruct` fields generated non-compiling code, leaked
  `String?`, and could never decode a nullable enum to null.
- Android: nullable struct fields need a boxed JNI ctor descriptor; the
  primitive one aborted at plugin registration.
- `DateTime` `@HybridStruct` fields did not compile. Now ms-epoch.
- `@HybridRecord` TypedData fields serialised the whole backing buffer for a
  view; now bounded to the view.
- Imported `@HybridEnum`s lost `rawValues`, mismapping non-contiguous enums
  across modules.
- `replaceFirst('?', '')` stripped the INNER marker in `Map<String, int?>`;
  all uses go through `bareTypeName()`.
- Map wire tags come from one table.
- Swift map decoder read the string wire via `default:`.
- Enum struct fields were packed as int64 while C declares `int32_t`.
- Web struct layout ignored C alignment and `packed`.
- TypedData struct fields carry their element count.
- Struct proxies report `sizeOf<XFfi>()`, not a hardcoded 512.

## 0.7.0

**Web support** — web specs get a `dart:js_interop` bridge over the same
generated C bridge, compiled to WASM by Emscripten. Streams and
`@nitroNativeAsync` supported; W007 retired.

**Regenerate after upgrading.** Web-targeting specs split: the dart:ffi impl
moves from the `.g.dart` part to `generated/native/<file>.ffi.g.dart`, reached
via the new `<file>.platform.g.dart` shim (`create<Class>Instance()` /
`ensure<Class>Ready()`). Non-web specs regenerate byte-identical.
See [migration/0.7.0.md](../../migration/0.7.0.md).

Added
- `#ifdef __EMSCRIPTEN__` C-bridge seam: `nitro_wasm_compat.h` maps
  `Dart_PostCObject_DL` onto the module post callback; new
  `<lib>_nitro_set_post_fn` export.
- Validators W008 (`@nitroAsync` on main thread on web), W009 (`@zeroCopy` is
  a snapshot on web), E017 (unsupported struct field types on web).
- Anti-drift check: FFI library and web bridge bind the same C symbol set.

Changed
- Web callback ABI uses natural C types under Emscripten (`bool`→`int32_t`,
  `double`→`double`, struct→pointer) instead of int64 widening.
- Web `@nitroAsync` methods are declared `async`.

Fixed
- TypedData args passed a byte length where C counts elements — types wider
  than a byte returned `sizeof(T)`x too many elements plus heap garbage.
- Web callbacks aborted with "function signature mismatch".
- `@NitroResult` inferred `NitroErr<Object?>`, failing `callAsync`'s cast.
- Web impl shadowed `HybridObject._disposed`, so `isDisposed` stayed false.
- All-C++ bridge declared nullable-primitive params `void*` in the definition
  but `const uint8_t*` in the header.

## 0.6.1

- **Fixed (Android): sustained `@zeroCopy` TypedData returns fragmented ART's `malloc_space` until a small allocation failed with plenty of free memory ([#48](https://github.com/Shreemanarjun/nitro_ecosystem/issues/48)).** Every such return allocated a fresh direct buffer whose native memory was only reclaimed after Dart's finalizer dropped the JNI global ref *and* the JVM then collected the `ByteBuffer`; at a high call rate that churn fragmented the heap. On a real device a 4 KB return loop died at 40k iterations with ~100 MB free and a 3 KB largest-contiguous block — it now runs 80k with memory being returned.
  - The generated `<Class>JniBridge` gains `acquireZeroCopyBuffer(size)` / `releaseZeroCopyBuffer(buf)`: a bounded pool (8 buffers per exact size class, `ArrayBlockingQueue`) that never blocks a caller and drops overflow instead of growing.
  - `<lib>_release_typed_data_return` returns each buffer to the pool **before** dropping the global ref, so a buffer only becomes reusable after Dart is finished with it and is never aliased by a live view.
  - **Opt-in for impls:** call `acquireZeroCopyBuffer(size)` instead of `ByteBuffer.allocateDirect(size)` in `@zeroCopy` returns. Existing impls keep working unchanged; they just don't get the reuse. **Regenerate** to pick up the pool.
- **Ecosystem sync** — released alongside `nitro` 0.6.1's `NitroCoalescer.dispose()` fix ([#47](https://github.com/Shreemanarjun/nitro_ecosystem/issues/47)).

## 0.6.0

- Sync bridge returns (nullable primitives, `@HybridStruct`, `String`) now return a pointer into a reusable per-thread buffer, and the generated Dart no longer frees it. `@nitroAsync` / `@nitroNativeAsync` keep their own allocation. **Regenerate and re-link**; generated code requires `nitro` ≥ 0.6.0. See [migration/0.6.0.md](../../migration/0.6.0.md).
- The direct-C++ instance cache holds 8 entries instead of 1, so dispatch across several live instances stays lock-free (7–8× faster; 48× under contention).
- `<Class>_createNativeInstance([String key])` takes an optional key for independent native instances. The default key returns the shared singleton.
- `@NitroResult<T>` and `@NitroVariant` returns are no longer treated as C strings — they carry a binary envelope that `strlen` would truncate.

## 0.5.17

- **Multi-instance memory leak fixed.** Generated `_XxxImpl` keyed/multi-instance registries now hold `WeakReference`s plus a non-capturing `Finalizer`, instead of a strong `_instances` map. Previously every `getInstance(key)` was pinned for the process lifetime — a real leak under create → drop churn — and the registry finalizer only removed the map entry, never the native instance or its error slot. Now a dropped-without-`dispose()` instance is GC-collected, and the finalizer destroys the native instance, releases the native lib, and frees the per-instance error slot; `dispose()` detaches the finalizer to avoid a double-free. **Regenerate to pick it up.**
- **`@nitroNativeAsync` per-call error-slot cleanup.** The generated unpack now uses the check-only error path and passes a `cleanup` closure that frees the per-call error slot (`_nitroErr`) on every settle — success, native error, or timeout — pairing with `nitro` 0.5.17's `openNativeAsync` teardown guarantee. **Regenerate.**
- Verified on real devices (Android emulator, iOS simulator, macOS): 499/500 dropped keyed instances GC-collected; RSS bounded across single-instance, multi-instance, stream, and batch-stream soaks. Generator tests updated (multi-instance dispatch, native-async, out-param).

## 0.5.16

- **Faster `Map<String, T>` encode in generated bridges.** The emitted `_nitroEncodeMapBinary*` helper writes `[4B length][payload]` straight into native memory (length prefix via a `ByteData` view, payload copied once with `setRange`) instead of concatenating a spread-built `Uint8List` and copying it again. Same wire format; regenerate to pick it up.
- **Lock-free instance dispatch in the all-C++ direct bridge (`NativeImpl.cpp`).** `_nitro_get_instance` now serves the common single-instance path from an atomic (id → raw `Hybrid*`) cache, skipping the `std::mutex`, the hashmap lookup, and the `shared_ptr` copy on every call — matching React Native Nitro's direct-pointer dispatch. The map + mutex remain the source of truth for create/destroy and invalidate the cache on both, and the borrowed pointer is safe for the call's duration under the Dart-side `NativeFinalizer` (which never frees an instance while a call is in flight). No behavior or wire-format change.
- **Fixed: `Map<String, T>` parameters on the direct C++ bridge no longer emit a conflicting parameter type.** The bridge `.cpp` typed such a param `void*` while the `.h` header typed it `uint8_t*`, causing a "conflicting types" compile error for any all-cpp module taking a map parameter. Both now agree.

## 0.5.15

- **Fixed: generated Swift record `fromReader` initializers no longer emit a trailing comma in the argument list** ([#22](https://github.com/Shreemanarjun/nitro_ecosystem/issues/22)) — trailing commas in argument lists are Swift 6.1+ syntax (SE-0439), so every record constructor failed to parse on Xcode ≤ 16.2 toolchains (including GitHub's `macos-14` runners) with "Unexpected ',' separator", while newer local toolchains accepted it silently. The two emission sites (record `fromReader` and the struct-embedded-in-record RecordExt) now join arguments with commas instead of suffixing every line. A new cross-emitter syntax invariant test generates a maximal spec (records, variants, streams, async flavors, callbacks, maps, handles) and asserts NO comma-before-`)` anywhere in generated Swift **or C++** output — locking out the whole bug class for future emitters, not just these two sites.

## 0.5.14

- **Ecosystem sync** — Released alongside `nitrogen_cli` 0.5.14's fixes for the 0.5.13 SPM umbrella-header regression ([#21](https://github.com/Shreemanarjun/nitro_ecosystem/issues/21)) and the reopened Plugin.kt import drop ([#16](https://github.com/Shreemanarjun/nitro_ecosystem/issues/16)). No functional changes to this package — see `nitrogen_cli`'s changelog and re-run `nitrogen link`.

## 0.5.13

The nitro_webgpu feedback batch ([#13](https://github.com/Shreemanarjun/nitro_ecosystem/issues/13), [#14](https://github.com/Shreemanarjun/nitro_ecosystem/issues/14), [#17](https://github.com/Shreemanarjun/nitro_ecosystem/issues/17), [#18](https://github.com/Shreemanarjun/nitro_ecosystem/issues/18), [#19](https://github.com/Shreemanarjun/nitro_ecosystem/issues/19)) — every item below came out of a real wgpu-native binding project.

- **Fixed: nullable native-async results now accept `Dart_CObject_kNull`** ([#17](https://github.com/Shreemanarjun/nitro_ecosystem/issues/17)) — a C++ impl resolving a `Future<T?>` with kNull crashed the generated unpack with `type 'Null' is not a subtype of type 'int'`; only the undocumented kInt64-0 convention worked. Every nullable unpack (record, variant, struct, enum, custom type, `bool?`/`int?`/`double?`/`uint64?`/`DateTime?`, `AnyNativeObject?`) now decodes BOTH kNull and 0 to Dart `null`, and a non-nullable unpack turns a posted null into a descriptive `StateError` naming the method and the fix instead of the opaque cast error. Both conventions are documented in the generated `.impl.g.cpp` starter comment and `doc/advanced/async.md`.
- **Fixed: all-C++ plugins emitted an uncompilable Swift record bridge** ([#14](https://github.com/Shreemanarjun/nitro_ecosystem/issues/14)) — the cpp-module Swift bridge emitted `public struct X: NitroEncodable` records whose codec types (`NitroEncodable`, `NitroRecordWriter`, `NitroRecordReader`) were only ever declared by a Swift-impl sibling's bridge; with zero Swift-impl modules in the plugin, every Apple build broke on undeclared types. The cpp-module bridge is now SELF-CONTAINED (emits the full codec boilerplate); when a Swift-impl sibling shares the module, nitrogen's existing sync dedup pass keeps exactly one copy of each shared declaration.
- **New: `@NitroOwned(release: 'wgpuBufferRelease')` custom release symbol** ([#13](https://github.com/Shreemanarjun/nitro_ecosystem/issues/13)) — the `<symbol>_release` thunk calls the named `extern "C"` function instead of `free()` (forward-declared with the handle-pointer signature, deduped when several methods share one release function). The wrapper symbol, Dart `NativeFinalizer` bindings, and header declaration are unchanged — fully backward compatible, and the validator rejects non-identifier symbols at generation time.
- **New: `Future<NativeHandle<T>>` on the native-async path** ([#18](https://github.com/Shreemanarjun/nitro_ecosystem/issues/18)) — `@nitroNativeAsync` factories can now return handles: the native side posts the raw pointer address as kInt64 (Kotlin `Long`; Swift `UnsafeMutableRawPointer?`; C++ `(int64_t)(uintptr_t)handle`), and Dart attaches the `NativeFinalizer` + release callback the moment an `@NitroOwned` handle arrives — ownership transfer is atomic, with no un-owned window. Composes with `release:` above: `@nitroNativeAsync @NitroOwned(release: 'wgpuAdapterRelease') Future<NativeHandle<Void>> requestAdapter(...)` is now one annotation pair instead of ~40 lines of hand-rolled address plumbing. Previously this silently generated broken code on all three layers (Dart cast TypeError, Kotlin discard-and-post-null, uncompilable Swift).
- **New: `@mainThread` dispatch** ([#19](https://github.com/Shreemanarjun/nitro_ecosystem/issues/19)) — Kotlin hops through `Dispatchers.Main.immediate` (sync: `runBlocking(...)` around the impl call; async paths: `withContext(...)` inside the existing coroutine, composing with `@NitroAsync(timeout:)`); Swift wraps the whole sync dispatch body in one `_nitroMainSync` hop (`Thread.isMainThread` guard + `DispatchQueue.main.sync`) and marks async protocol requirements `@MainActor` so conforming impls infer main-actor isolation and their bodies genuinely run on main. Re-entrancy safe everywhere — already-on-main callers execute inline, no self-deadlock. New validator warning `MAIN_THREAD_NO_EFFECT` when a C++ impl platform can't honor the annotation.
- **Changed: the Swift bridge's `import <Module>Cpp` (emitted for `@nitroNativeAsync`) is now wrapped in `#if canImport(...)`** — resolves against the module's own SPM C++ target created by `nitrogen link` 0.5.13 (issue [#15](https://github.com/Shreemanarjun/nitro_ecosystem/issues/15)), and keeps the same generated file compiling under CocoaPods where no such Swift module exists.

## 0.5.12

Two fixes for the zero-copy TypedData paths, both in under-exercised configurations:

- **Fixed: the pure-C++-everywhere bridge never DEFINED `<lib>_release_typed_data_return`** — `CppHeaderGenerator` declares the symbol whenever a spec has `@zeroCopy` TypedData returns, and the mixed-platform bridge (JNI / Apple shim / desktop sections) each emit a definition, but the all-platforms-C++ direct path (`cpp_direct_emitter`) emitted none. Generated Dart binds the symbol for its `NativeFinalizer` at startup, so any all-C++ module with a zero-copy return failed at runtime with symbol-not-found. The direct path now emits the same envelope-plus-payload-freeing body as the other three sections (including 0.5.11's payload-release and empty-buffer-sentinel handling).
- **Fixed: Swift struct conversions dropped the synthesized `<field>Length` for `@zeroCopy` TypedData fields** — the `fromSwift`/`toSwift` bridging for a `@HybridStruct` only wired the synthesized length parameter for *non*-zero-copy TypedData fields; zero-copy fields lost their length across the Swift boundary (wrong view length on the other side). Both directions now carry it: `fromSwift` reads the public struct's `<field>Length`, `toSwift` passes it through.

## 0.5.11

- **Locked in: platform-mix independence and no-duplicate-definition guarantees** — no generator changes; a 21-test matrix over 10 platform combinations now pins two user-facing invariants against regression: (1) any subset of platforms can use the C++ backend without affecting the others — e.g. switching only `macos:` to `NativeImpl.cpp` leaves the Kotlin bridge byte-identical, keeps the iOS Swift bridge intact, and routes macOS through C++ dispatch behind `TARGET_OS_OSX` (Dart identical modulo the intentional lockstep checksum); and (2) every generated class/struct/enum is defined exactly once per artifact and referenced elsewhere — C structs behind `NITRO_STRUCT_<NAME>_DEFINED` guards, guard-wrapped `NitroError`/`NitroOpt*` for multi-TU inclusion, the bridge `#include`-ing the interface header rather than re-emitting types, and imported types (`importedTypeFiles`/`isImported`) skipped by every definition emitter so multi-spec plugins keep one canonical definition per user-facing class.
- **Ecosystem sync** — Released alongside `nitrogen_cli` 0.5.11's desktop developer-experience fixes ([#10](https://github.com/Shreemanarjun/nitro_ecosystem/issues/10), [#11](https://github.com/Shreemanarjun/nitro_ecosystem/issues/11), [#12](https://github.com/Shreemanarjun/nitro_ecosystem/issues/12)) — see its changelog.

## 0.5.10

Two memory-safety root causes found by the first CI run whose desktop
builds actually *executed* (earlier runs failed to compile) — one
Windows-only heap corruption, one wire-format corruption on record/variant
streams:

- **Fixed: on Windows, every native-owned pointer freed by generated Dart corrupted the heap** — generated code freed native returns (strings, record/variant/list/map blobs, struct copies, callback args, posted async results, stream items) with package:ffi's `malloc.free`, which on Windows binds to **`CoTaskMemFree`**, while the native side allocates with C-runtime `malloc`/`strdup`. Mismatched allocators are undefined behavior; Windows CI died at exactly its 15th test — `echoString('')`, the *first* call that frees a native pointer from Dart (the 14 preceding int/double/bool tests return scalars). POSIX platforms never noticed because `malloc.free` is plain `free()` there. The generated bridge now unconditionally exports **`<lib>_nitro_free(void*)`** (a plain C-runtime `free`) in every platform section (JNI, Apple shim, desktop C++, pure-C++), and generated Dart binds it once per impl class (`_nitroFree`) and uses it for **all** native-owned frees — including `LazyRecordList`'s finalizer, struct `freeFields(...)` (signature now takes the free function), `toDartStringFreedBy(_nitroFree)` (replacing `toDartStringWithFree()` in generated output), the S8 error-slot string fields (`throwIfOutParamError(_nitroErr, nativeFree: _nitroFree)`), and the struct proxy's `toDartAndRelease()` (which additionally used to leak the struct's string/nested fields by freeing only the shell instead of calling the generated release symbol). Dart-allocated memory (arena params, `calloc`'d error slots, decode scratch buffers) stays with package:ffi's allocators — the rule is simply that memory is freed by the allocator that produced it.
- **Fixed: desktop C++ record/variant *stream* emits double-prefixed the wire payload and leaked the source block** — `emit_<stream>()` for `Stream<@HybridRecord>`/`Stream<@NitroVariant>` items expected a *non-owning payload view* and re-wrapped it in a fresh `[4B len]` prefix, but the natural impl-side call is `emit_x(record.toNativeBuffer())` — a self-describing, already-prefixed heap block (the exact convention record *returns* use). The result on Linux CI was a deterministic `FormatException: Missing extension byte (at offset 33)` on every `configStream` event (Dart's `readString` consumed the inner length prefix as string bytes and choked on `threshold = 0.5`'s `0xE0 0x3F` IEEE-754 tail), a failed §30.1, and a follow-on stream test that hung the job for 33 minutes — plus a per-emit leak of the `toNativeBuffer()` block even when decoding *had* worked. The emit contract is now **ownership transfer, identical to record returns**: pass `record.toNativeBuffer()` (or `nitro_<Variant>_to_native(...)`); the bridge posts the block's address directly (zero copies) and Dart frees it via `<lib>_nitro_free`; the emit itself frees the block when the port is closed or the post fails, and posts `kNull` for a `{nullptr, 0}` item on nullable streams. Verified by a standalone `clang++ -fsanitize=address,undefined` harness replaying the exact §30.1 scenario (seed `"printer"`, `threshold: 0.5`) through the new emit and a byte-faithful reimplementation of Dart's decode — round-trips exactly, no leaks on any path. **Breaking only if your hand-written desktop C++ impl passed a `writer.toBuffer()` view to an `emit_*` helper** — switch it to `writer.toNativeBuffer()`; the generated interface header, starter `.impl.g.cpp`, and `NitroRecordWriter` doc comments now all state the ownership rule explicitly.
- **Dependency floor: `ffi: ^2.2.0`.**

- **Fixed: on Windows, String/record/variant *callback returns* corrupted the heap from the other direction** — the mirror image of the `<lib>_nitro_free` fix: Dart callback trampolines allocated their return values with package:ffi (`toNativeUtf8()` / `toNative(malloc)` — **CoTaskMemAlloc on Windows**) while the native wrapper releases them with C-runtime `free()`. On Windows CI this froze the app solid at the first String-returning callback (§32.2) — reproduced at the identical test in two consecutive runs, and immune to test timeouts because the whole app hangs, not one test. The bridge now also exports **`<lib>_nitro_alloc(size_t)`** (plain C-runtime `malloc`), and generated trampolines allocate these returns through the new `NitroNativeAllocator` (in the `nitro` package) so both directions obey the one rule: *memory is released by the runtime that allocated its allocator pair*.

Three more desktop C++ fixes from the very next CI run — the first ever to get *past* §30.1 on Linux, which immediately exposed three never-executed paths:

- **Fixed: desktop record/variant *callback arguments* had the same double-prefix bug as stream emits** — the generated `std::function` wrapper copy-wrapped the impl's `NitroCppBuffer` in a fresh `[4B len]` prefix, but the natural impl-side call is `handler(nitro_<Variant>_to_native(...))` — an already-prefixed heap block. Dart then read the inner length byte as the variant tag (`ArgumentError: Unknown TcEvent tag: 17`), and the impl's block leaked on every invocation. The wrapper now forwards `item.data` straight through (ownership transfers to Dart, freed via `<lib>_nitro_free`; a `{nullptr,0}` item reaches a nullable callback param as `null`) — one consistent rule everywhere: **every `NitroCppBuffer` crossing into Dart is a self-describing heap block whose ownership transfers.**
- **Fixed: desktop streams supported only ONE subscriber** — the bridge stored a single `int64_t` port per stream, so a second concurrent Dart subscriber overwrote the first, which then received nothing ("multiple subscribers independent" got `[]`). Kotlin/Swift have always kept a port per subscription. The desktop sections (mixed-platform and pure-C++) now share a mutex-guarded per-stream port registry: register appends, release removes, and emits fan out to every subscriber — record/variant/struct items post a fresh heap copy per port (each freed independently by Dart), scalar items re-post the same `Dart_CObject`, and a port whose post fails is dropped from the registry.
- Covered by 16 new/updated tests (`nitro_free_and_stream_emit_test.dart`, `benchmark_spec_test.dart`), plus standalone `clang++ -fsanitize=address,undefined` round-trip harnesses for the emit and map wire formats.

A cluster of desktop C-bridge (Windows/Linux `NativeImpl.cpp`) dispatch
fixes, all found via real builds rather than `dart test` — most via
[#9](https://github.com/Shreemanarjun/nitro_ecosystem/issues/9) and a real
Windows/Linux CI run of `nitro_type_coverage` that followed it. All are
pre-existing bugs in the desktop-C++ dispatch generator, unrelated to
0.5.9's native-async error-propagation work. **No breaking changes** —
regenerate your plugin to pick these up.

- **Fixed: two desktop C-bridge bugs affecting `@NitroResult<record>` and optional record/variant params**:
  - **`@NitroResult<record>` (and enum/variant) desktop dispatch didn't compile**: the interface header correctly declares a record-returning `@NitroResult` method as `virtual NitroCppBuffer fn(...) = 0;` (matching the general "records bridge as `NitroCppBuffer`" convention), but the dispatch's `isResult` branch only special-cased `double`/`int`/`bool` and fell through to `std::string _val = g_impl->fn(...)` for everything else — a genuine `no viable conversion from 'NitroCppBuffer' to 'std::string'` compile error. String `@NitroResult` happened to work by coincidence (the fallback's `std::string` assumption is only correct for that one case), which is why this went unnoticed. Record/variant returns now consume the impl's already-encoded `NitroCppBuffer` directly (prepending the `[1B tag=0]` byte to the existing `[4B len][payload]` block rather than re-encoding through `NitroRecordWriter`, which record/variant impls don't use); enum returns now correctly write the `int64_t` `rawValue`.
  - **Optional record/variant params on `@nitroNativeAsync` desktop dispatch could segfault**: an omitted optional record param (e.g. `PrintSettings?`) arrives as `nullptr` from Dart, but the native-async param-conversion branch unconditionally did `*(int32_t*)ptr` to read the length prefix — a null-pointer deref before the impl ever runs. The sibling *sync*-path param branch in the same file already null-checks correctly (`NitroCppBuffer{ nullptr, 0 }` for the null case); only the native-async branch — in both `cpp_bridge_generator.dart`'s mixed-platform dispatch and `cpp_direct_emitter.dart`'s pure-C++ dispatch — was missing the guard.
  - Covered by 5 new tests (`nitro_result_test.dart`, `native_async_test.dart`) plus standalone `clang++ -fsanitize=address` compiles of the exact generated C++ snippets, confirming both the wire-format round-trip and the null-guard are memory-safe.
- **Fixed: `@nitroNativeAsync` desktop dispatch never wrapped `List<T>`/`Map<K,V>`/callback params correctly** — found the moment `nitro_type_coverage` first got a real Windows/Linux desktop-C++ implementation and its CI actually compiled these code paths for the first time (no existing unit test exercised list/map/callback native-async params together with a Windows/Linux `NativeImpl.cpp` target — every prior fixture used either the JNI or pure-C++-everywhere path). The param-conversion loop's record/variant-detection check (`recordNames.contains(base) || variantNames.contains(base)`) only matched *bare* record/variant type names, so `List<TcConfig>`, `Map<String,int>`, etc. fell through to a raw-pointer passthrough instead of being wrapped in `NitroCppBuffer{ ptr+4, len }` — a hard `cannot convert argument 1 from 'void *' to 'NitroCppBuffer'` compile error. Widened to `p.type.isRecord || variantNames.contains(base)`, matching the already-correct sync-path condition (`p.type.isRecord` is a broader, wire-format-driven flag that's also true for `List`/`Map` regardless of item/value type). Callback params on native-async desktop dispatch had no handling *at all* (no declared type, no `std::function` wrapping) in `cpp_bridge_generator.dart`'s mixed-platform path — added, reusing the same `_callbackParamToC`/`_emitDesktopCallbackWrapper` helpers the working sync path already uses. Fixed in both `cpp_bridge_generator.dart` (mixed-platform dispatch) and `cpp_direct_emitter.dart` (pure-C++ dispatch, list/map only — its callback handling was already correct).
- **Fixed: `@NitroCustomType` params on desktop C-bridge dispatch declared a different C type than the header** — found via an audit prompted by the bug above, not a real crash report: `cpp_header_generator.dart`'s `.h` declaration explicitly special-cases `@NitroCustomType` params as `const uint8_t*`, but neither `cpp_bridge_generator.dart` (sync or native-async) nor `cpp_direct_emitter.dart` had an equivalent check — both fell through to the generic `_typeToC` default of `void*`. Declaring the same `extern "C"` symbol with two different parameter types is a hard MSVC/Clang "conflicting types" compile error, identical in kind to the callback-param bug fixed in 0.5.9. Fixed at all four sites (sync + native-async, both generator files).
- Covered by 11 new tests across `native_async_test.dart` and `nitro_custom_type_test.dart`; all confirmed to fail without the fix and pass with it.

Real error propagation for `@nitroNativeAsync` — previously a thrown native
exception was silently discarded and the `Future` resolved successfully with
`null` (invisible for `Future<void>` methods entirely: `expect(call(),
throwsA(...))` would fail because the call never threw at all — the
native-async unpack for `void` is literally `(_) {}`, ignoring the posted
value). **Breaking for hand-authored C++ desktop (`NativeImpl.cpp`)
native-async implementations only** — see the entry below; Kotlin/Swift/Dart
callers need no source changes, just a regenerate.

- **`@nitroNativeAsync` now propagates thrown exceptions to Dart as a real `HybridException`, instead of silently discarding them** — previously, the Kotlin trampoline's `catch (_: Throwable) { postNullToPort(dartPort) }` and Swift's per-branch `try? await impl.fn(...)` both swallowed a thrown exception and posted a "successful" null/default value. Mirrors the `NitroError*` out-param mechanism sync/`@nitroAsync` already use (see `NitroRuntime.throwIfOutParamError`), but with one difference: native-async calls aren't serialized (several can be in flight concurrently on the same instance), so Dart now allocates a **fresh** `NitroErrorFfi` struct per call — via the new `NitroRuntime.throwIfOutParamErrorAndFree` (in the `nitro` package) — rather than reusing sync's one instance-owned slot. The struct's address is threaded through every native-async signature as a new `NitroError* _nitro_err` param, right before the existing trailing `dart_port` param.
  - **Kotlin**: the shared catch block (and the impl-not-found early-exit) now call a new JNI-exported `reportNativeAsyncError(errPtr, name, message)` before posting, which `strdup`s the exception's class name/message into the struct.
  - **Swift**: every native-async return branch's `try? await impl.fn(...)` (+ its type-specific `?? default` collapsing a throw into a fake success value) is now `try await impl.fn(...)` inside a shared `do { ... } catch { ... }` wrapping the whole dispatch chain — a throw now writes into the error struct via the new `errPtr: Int64` `@_cdecl` param and posts `Dart_CObject_kNull`, instead of silently substituting a default value.
  - **C++ desktop-direct (`NativeImpl.cpp` on Windows/Linux, and macOS-via-C++)** — **breaking**: the generated wrapper now takes a `NitroError* _nitro_err` param and forwards it to your implementation method (after your declared params, before `dart_port`), and wraps the synchronous portion of the call in `try`/`catch` so at least setup-time exceptions are caught automatically. The framework doesn't own your async completion thread on this path, though — truly-async errors still require your own background code to populate `_nitro_err` before posting, exactly like `dart_port` posting is already your responsibility. Existing hand-written/starter-generated native-async C++ impl methods need a trailing `NitroError*` parameter added; regenerate to pick up the updated starter template.
  - Covered by 19 new tests across `native_async_test.dart` (Kotlin/Swift/C++-JNI/C++-desktop-direct/Apple-C++-direct/Dart-FFI) plus a new unit-test group for `NitroRuntime.throwIfOutParamErrorAndFree` in the `nitro` package. Two pre-existing `s8_out_param_test.dart` tests that asserted native-async does *not* receive a `NitroError*` were inverted — that was the exact gap this closes. Verified end-to-end on Android, iOS, and macOS via `nitro_type_coverage`'s `§69` integration test (a `throwNativeNativeAsync` method whose impl throws now correctly rejects with `HybridException` on all three platforms, matching the original bug report).

## 0.5.8

Closes every `@nitroNativeAsync` gap left deferred by 0.5.7 — `Map<String,V>`/
`NitroAnyMap` params on both platforms, bare `@HybridStruct` returns on
Kotlin, and `NitroAnyMap` entirely on Swift (previously unimplemented on
*any* dispatch path, not just native-async). **No breaking changes** —
regenerate your plugin to pick these up.

- **Confirmed, not fixed**: bare `@HybridStruct` *params* on Kotlin already worked correctly with zero changes needed — the JNI bridge already delivers a fully-typed Kotlin object at the `_call` boundary for structs (unlike records/variants/enums, which arrive as raw `ByteArray`/`Long`). Added regression tests to lock this in, since it was easy to miss.
- **`Map<String,V>`/`NitroAnyMap` native-async params (Kotlin + Swift)**: ported the sync path's per-value-type decode (int/double/bool/enum/record/variant/string) into two new native-async-specific decode helpers per platform, with per-param-namespaced temp variables so multiple map params on one function don't collide. Wired into the same `_buildCallParams`/callArgs-closure substitution point 0.5.7's param fixes used.
- **Bare `@HybridStruct` native-async returns on Kotlin**: previously had no wire format at all (structs are plain Kotlin data classes at the JNI boundary, not `ByteArray`-encoded, so nothing in the generic dispatch chain applied). Added a per-struct-type `post${Struct}ToPort` JNI helper (declared only for structs actually used in a native-async return position) that reuses the existing `pack_${Struct}_from_jni` conversion — the same one the sync-return/stream/callback paths already use — and posts the malloc'd result, with the address-0-for-null convention consistent with every other pointer-backed native-async return. The Dart-side unpack for this exact wire shape (`Pointer<${Struct}Ffi>.fromAddress(...)`) already existed and needed no changes.
- **`NitroAnyMap` on Swift — new feature, not a native-async-specific fix**: `isAnyMap` was never referenced anywhere in the Swift emitter before this — no encode, no decode, on sync, `@nitroAsync`, or native-async. Added a new recursive binary codec (`_nitroEncodeAnyMapBinary`/`_nitroDecodeAnyMapBinary` + `_nitroWriteAnyValue`/`_nitroReadAnyValue`) matching the exact wire contract Dart's `NitroAnyValue` and Kotlin's `NitroAnyMapCodec` already use (tags 0–6: null/bool/int64/float64/string/list/object), and wired it into all three dispatch paths' return handling plus native-async param decode. Also fixed `SwiftTypeMapper.cdeclParamType`/`cdeclReturnType`, which had no `isAnyMap` case and fell back to the protocol-level `Any` type — not C-ABI-compatible, so any `@_cdecl` function with an AnyMap param/return wouldn't have compiled even with the codec in place. In the process, found and fixed a latent bug in the *Dart* FFI generator's native-async unpack that affected AnyMap on **both** platforms (not just this Swift work): `isAnyMap` is a separate flag from `isRecord` (spec_extractor never sets both), so `_nativeAsyncUnpack`'s `isRecord` check never matched it and any `@nitroNativeAsync` method returning `NitroAnyMap` — Kotlin included — would have thrown `type 'int' is not a subtype of type 'NitroAnyMap'` the first time it was actually called, despite generating without error. `NSNull()` is used as Swift's in-memory null marker instead of `nil`, since `dict[k] = nil` deletes the key in a `[String: Any]` dictionary rather than storing a null value (Kotlin's `Map<String, Any?>` has no equivalent gotcha).
- Covered by 3 new Kotlin unit tests, 1 new C++ bridge test, and Swift/Dart-FFI tests for the AnyMap param, return, and codec-presence assertions, all in `native_async_test.dart`.
- **Three more bugs found end-to-end building `nitro_type_coverage` for all three platforms** with this batch of fixes wired in (Android/iOS/macOS, `§68` in the example app's integration test) — none reachable from `dart test` alone, same lesson as 0.5.7's real-device pass:
  - `spec_validator.dart`'s E010 "unknown type" check excluded `isRecord`/`isPointer`/`isNativeHandle` but not `isAnyMap`, so *any* function using `NitroAnyMap` — return, param, sync or async, not just native-async — failed generation outright with `unknown return type "NitroAnyMap"`. This is likely why NitroAnyMap saw so little real usage that the Swift gap above went unnoticed for as long as it did.
  - `KotlinTypeMapper.type()` had no `isAnyMap` case (only `retType()` did), so a `NitroAnyMap` *parameter*'s interface type was the generic `Any?` fallback while the *return* type was the more precise `Map<String, Any?>` — an avoidable asymmetry now fixed to match.
  - The C++ bridge's `_typeToC` matched `Map<String,T>` by name prefix for the `uint8_t*` C parameter type but not the literal name `NitroAnyMap`, so it fell to the generic `void*` default — while a *separately*-generated header declaration for the same parameter already correctly used `uint8_t*`, producing a C++ "conflicting types" compile error the moment a real `NitroAnyMap` native-async parameter was compiled.

## 0.5.7

Callback `NativeCallable` memory-leak fix. **No breaking changes** — regenerate
your plugin (`dart run build_runner build`) to pick it up; only the
generator's output changes, plus one small runtime addition
(`NitroRuntime.deferredClose`, used internally by generated code — not
something you call directly).

- **Fixed: every callback-typed parameter leaked a `NativeCallable` on every re-registration (Android, iOS, and desktop C++)** — a callback setter (e.g. `module.onDeviceFound((event) { ... })`) cached its native callback keyed by `(paramName, closure)`; since idiomatic Flutter code almost always passes a fresh closure literal, the cache key never matched a previous entry, so a new `NativeCallable` was allocated and never released on every single call. The generated cache is now a per-`(methodName.paramName)` slot: re-registering replaces the slot and closes the previous `NativeCallable` via the new `NitroRuntime.deferredClose` runtime helper (deferred to a microtask, after native has synchronously switched to the new function pointer). The old Kotlin/JNI-only `_release_$paramName` mechanism — declared but never actually invoked by any generated code — has been removed rather than completed on Swift/direct-C++, since replace-on-reassign leaves no gap for it to fill. A new `E016` validation error rejects a callback param on a plain `@NitroAsync` method (the registering call would run on a different isolate, breaking the ordering guarantee `deferredClose` relies on); `@NitroNativeAsync` and sync methods are unaffected. Covered by rewritten `callback_release_test.dart` and updated `callback_type_test.dart` assertions.
- **`benchmark` package: added a `@nitroNativeAsync` benchmark case and a CI regression gate for both async paths** — there was previously no benchmark coverage for `@nitroNativeAsync` at all. See `nitro`'s changelog for the corrected async performance figures this surfaced.
- **Fixed: `@nitroNativeAsync` methods returning a `@HybridRecord` discarded the result and always posted null (Kotlin and Swift)** — the native-async trampoline's return-type dispatch had no record-aware branch, so it fell through to a generic path: Kotlin ran the impl inside `runBlocking`, threw the result away, and unconditionally called `postNullToPort`; Swift attempted to coerce the record struct through the generic `Int64` branch (`(try? await ...) ?? 0`), which doesn't type-check for a struct. Both platforms now encode the record through the same wire format every other record-returning path uses (`result.encode()` on Kotlin, `result.toNative()` on Swift) and post it — a new native `postBytesToPort` JNI helper mallocs a buffer for the Kotlin `ByteArray` and posts its address; Swift posts the encoded pointer directly. Nullable records post address `0` (not `Dart_CObject_kNull`) on both platforms, since the Dart-side unpack for nullable records always does an unconditional `raw as int` cast before checking for a null pointer. Covered by new fixtures/tests in `native_async_test.dart` (record and nullable-record specs, Kotlin and Swift).
- **Fixed: `@nitroNativeAsync` methods with a non-primitive parameter (enum, `@HybridRecord`/`@NitroTuple`, `@NitroVariant`, `List<T>` of any of those, or a callback) generated Kotlin/Swift that failed to compile** — the record-return fix above surfaced a wider, pre-existing gap: `@NitroNativeAsync`'s trampoline only ever decoded nullable-primitive parameters; every other parameter category was forwarded as its raw undecoded bridge value (a `ByteArray`, `Long`, or raw pointer) into a call site expecting the fully-decoded type. Kotlin now shares the same param-resolution logic (`_buildCallParams`) and decode step (`_emitParamDecodes`) the synchronous/`@nitroAsync` path already used, plus a ported nullable-enum sentinel decode. Swift now pre-decodes records/tuples/variants/structs/lists into owned local values *before* `Task.detached` starts (mirroring the existing nullable-primitive `_dec`-local pattern — the Dart arena backing these pointers is freed synchronously right after the C function returns, before the detached `Task` ever runs) and wires up callback params (`callbackWrapper`) and TypedData params (the decoded local existed but was never referenced — dead code). `Map<String,V>`/`NitroAnyMap` and bare `@HybridStruct` parameters on Kotlin remain unfixed (deferred — architecturally entangled with return-type dispatch and Kotlin's struct-param representation needs its own investigation); Swift struct params are fixed as a side effect of reusing the existing sync-path decode expression. Covered by 21 new tests in `native_async_test.dart` (one consolidated spec covering every parameter category, both generators).
- **Fixed: several more `@nitroNativeAsync` return-type categories were discarded/miscoerced, plus a regression the record-return fix itself introduced** — following up on the return-type dispatch gap above:
  - **Regression fix**: `List<@HybridEnum>` / `List<@NitroVariant>` returns on Kotlin were being routed into the record-return fix's single-record fallback, generating `result.encode()` on a Kotlin `List` (not a member — compile error). They now get their own dedicated encoders mirroring `_emitEnumListBody`/`_emitVariantListBody`.
  - **Kotlin**: bare `@NitroVariant`, `Map<String,V>`, `NitroAnyMap`, and `@NitroCustomType` returns were all discarded and always posted null (no dispatch branch existed). All four now encode via the same wire formats their sync/`@nitroAsync` counterparts use and post via `postBytesToPort`; custom types post the impl's own byte array directly (no generator-side encoding exists for them).
  - **Swift**: bare `@NitroVariant`, bare `@HybridStruct`, `Map<String,V>`, TypedData, and `@NitroCustomType` returns all fell to the generic `(try? await ...) ?? 0` coercion, which doesn't type-check against a non-`Int64`-convertible Swift value (compile failure). All five now encode via their sync-path equivalents and post the resulting pointer as `kInt64` (mirroring the record-return fix's convention: a thrown/absent result posts address `0`, never `Dart_CObject_kNull`). `NitroAnyMap` return is deliberately **not** fixed on Swift — it has no working return-encode path anywhere in the Swift emitter (sync or `@nitroAsync` either), a pre-existing bug unrelated to native-async and out of scope here.
  - **Swift silent bugs** (compiled fine before, but wrong at runtime): `uint64?` returns collapsed a thrown/nil result to `0` via the generic fallback, indistinguishable from an actual `0` value — now uses the same pointer-encode approach as `int?`/`double?`/`DateTime?`. Nullable `AnyNativeObject` returns used `0` instead of the `-1` "no value" sentinel every other `AnyNativeObject` path (params, sync return) already uses.
  - Kotlin struct returns and `Map`/`AnyMap`/struct *parameters* remain open gaps — see the param-fix entry above and the generator's `native_async_test.dart` for what's covered.
  - Covered by 12 new tests in `native_async_test.dart` (one consolidated returns spec, both generators).
- **Fixed three more `@nitroNativeAsync` bugs, found by building and running the fixes above end-to-end** (Android/iOS/macOS) **in a real plugin (`nitro_type_coverage`) rather than only asserting generator-output strings** — the C++/JNI bridge and Dart FFI generator layers had never been exercised for these categories at all:
  - **C++/JNI signature builder crashed the generator outright** for any variant or custom-type native-async param (`Bad state: Unknown JNI signature type "TcEvent"`) — `_jniNativeAsyncSig` never threaded `variantNames`/`customTypeNames` through to `_jniParamSig` (its sync-path counterpart, `_jniSig`, already did). Worse than the Kotlin/Swift gaps above, which at least produced *something*.
  - **C++/JNI per-param marshaling for native-async never learned records, variants, custom types, `NativeHandle`, `AnyNativeObject`, or callbacks** — only `String`/struct/TypedData/`Map`/nullable-prim params were converted to their JNI-expected shape; everything else (including the enum C-parameter *declaration*, which needs `int64_t` not `void*`) was forwarded as a raw pointer/`void*` where the JNI method signature expected a `jbyteArray` or `int64_t`. Ported the exact conversions `_emitJniRegularFuncBody` (the sync/`@nitroAsync` path) already had for these categories.
  - **Dart FFI generator, param side**: a nullable enum native-async parameter was passed as the raw enum object instead of `.nativeValue`/`-1` — the native-async-only `plainCallArgs` helper (a duplicate of the correct arena-based `callArgs` logic) checked `spec.isEnumName(t)` without stripping the type's `?` suffix first, so it silently never matched and fell through to a raw passthrough.
  - **Dart FFI generator, return side**: bare `@NitroVariant` and `uint64?` native-async returns had no `unpack` branch — `raw` (the posted pointer address / packed-struct pointer) was cast directly to the wrong Dart type instead of being decoded. Variant crashed outright (`type 'int' is not a subtype of type 'TcEvent'`); `uint64?` was worse — it silently "succeeded" (since `uint64?` is `int?` under the hood) but returned the raw pointer address as if it were the decoded value.
  - Covered by 11 new tests in `native_async_test.dart` (`CppBridgeGenerator` and `DartFfiGenerator` groups) plus a new `§67` integration-test section in `nitro_type_coverage`'s example app, run and passing on Android, iOS, and macOS.

## 0.5.6

Android zero-copy memory-leak fix. **No breaking changes** — regenerate your
plugin (`dart run build_runner build`) to pick it up; the runtime packages are
unchanged.

- **Fixed: JNI global-reference leak on every zero-copy stream event (Android/Kotlin backends)** — for `@HybridStruct(zeroCopy: [...])` structs delivered through a `@NitroStream`, the generated C++ bridge pinned the backing Kotlin object with `NewGlobalRef` (stored in `g_zero_copy_refs`) so the borrowed buffer stays alive while Dart reads it — but the generated struct release function only `free()`d the C struct and never deleted the global ref. ART's global-reference table (51,200 slots) fills at the stream's frame rate and the process **aborts with `global reference table overflow` after ~25 minutes** of continuous streaming (measured with a 30 fps camera frame stream). The bridge now emits a `<libStem>_zero_copy_release` helper (declared in the JNI prologue) that erases the pinned ref, and the struct release function calls it before freeing. Covered by new `cpp_bridge_generator_test.dart` / `proxy_generation_test.dart` cases asserting the release path deletes the ref exactly once.

## 0.5.5

Desktop C++ (`NativeImpl.cpp` on Windows/Linux) repair release. The desktop
path had never been compiled end-to-end; wiring the full `nitro_type_coverage`
suite through it (with CI) surfaced and fixed the following. **No breaking
changes for published users** — the Kotlin, Swift, JNI, and Dart outputs are
byte-identical (modulo source-line comments); only the desktop C++ artifacts
(`*.native.g.h`, the desktop dispatch in `bridge.g.cpp`, `*.impl.g.cpp`)
changed, and no shipped plugin has a non-stub desktop implementation.

- **Fixed: `@NitroVariant` C++ decoder emitted invalid C++** — `auto x = *reinterpret_cast<...>(ptr), ptr += 8;` does not parse. The codec is rewritten on `NitroRecordReader`/`NitroRecordWriter`, now wire-correct for nullable fields (presence flags), enum fields (Dart `enum.index` — per-enum `nitro_<Enum>_fromIndex/toIndex` helpers are generated), inline record fields, `List<T>` fields, and TypedData fields. `nitro_encode_<V>` is now writer-based, with a `nitro_<V>_to_native` convenience for method returns.
- **Fixed: header/bridge/starter type-mapping drift** — `*.native.g.h`, the desktop dispatch, and `*.impl.g.cpp` were generated from three separate, diverged type mappings (mismatched `emit_*` signatures, raw function pointers vs `std::function`, `void*` vs typed buffers). All C++ artifacts now share `CppInterfaceGenerator`'s public type helpers.
- **Fixed: nullable property getters could not represent null** — `double?` getters returned plain `double`; they now return `std::optional<T>` end-to-end (getter, setter, dispatch encode).
- **Fixed: stream emitters posting `kNull` instead of values** — String, uint64, and all nullable-item streams now post real values (`kString`, `kInt64`, `kDouble`) with `kNull` reserved for `std::nullopt`. Record/variant `emit_*` now take non-owning payload views and the bridge copies into a malloc'd length-prefixed block. Batch streams post the `[count, items…]` kArray shape Dart expects.
- **Fixed: desktop dispatch gaps** — nullable String/enum/struct params and returns (previously crashed on null or failed to compile), `DateTime?`/`uint64?` NitroOpt handling, `Map<String, T>` ABI mismatch (`uint8_t*` vs `void*`), variant returns, `@NitroResult` blob encoding (`[1B tag][4B len][payload]`, impl signals errors by throwing), and `@NitroNativeAsync` nullable-primitive parameter decoding.
- **Fixed: callback ABI wrapping** — the desktop dispatch now adapts raw Dart `NativeCallable` function pointers (everything routed through Int64 registers: double bits, bool 0/1, flattened structs, malloc'd variant blobs, malloc'd Utf8 returns) into clean impl-facing `std::function` signatures (`std::function<std::string(int64_t)>`, `std::function<void(const TcPoint&)>`, …).
- **Fixed: struct-in-record C++ decode** — `@HybridStruct` fields inside records called a non-existent `T::fromReader` on plain C typedefs; free-function codecs (`nitro_<Struct>_fromReader/encodeInto`) are now generated.
- **Added: C++ record encoders** — every generated record struct now has `encodeInto(NitroRecordWriter&)` and `toNativeBuffer()` (mirroring `fromReader`/`fromNative`), so desktop impls can construct records without hand-rolling the wire format. `NitroNullableInt/Double/Bool` C++ structs are now emitted (they exist as library types on other platforms but had no C++ definition). Record structs are emitted in dependency order (by-value embedding compiles).
- **Added: `NitroRecordReader.readInt8` / `NitroRecordWriter.writeInt8/writeBytes/toNativeBuffer`** — required by the variant codec and blob helpers.
- **Fixed: `uint64`/`DateTime` mapped to `void*` in the C++ interface** — now `uint64_t` and `int64_t` (ms-epoch) respectively.
- **Changed (cosmetic, no behavior change): instance-key Utf8 pointer now allocated and freed with `calloc`** instead of `malloc` — `_instanceKey.toNativeUtf8(allocator: calloc)` + `calloc.free(_keyPtr)`. Note for anyone auditing this: `package:ffi`'s `malloc.free`/`calloc.free` both resolve to the same OS-level free (`CoTaskMemFree` on Windows, `free()` elsewhere) regardless of which allocator produced the pointer, so the prior `malloc`/`malloc.free` pairing was never a bug — this is a style-only change (zero-initialized allocation as defense in depth).

## 0.5.4

- **Fixed: `cpp_record_generator.dart` — library record types excluded from C++ forward declarations** — Types in `_nitroLibraryRecordTypes` (`NitroOptInt64`, `NitroOptFloat64`, `NitroOptBool`, `NitroNullableInt`, `NitroNullableDouble`, `NitroNullableBool`) are now filtered out before generating C++ struct forward declarations and definitions. These types are provided as C anonymous typedefs in the generated `bridge.g.h`; re-declaring them as named C++ structs caused a compilation error in multi-spec plugins.
- **Fixed: `swift_record_generator.dart` — library record types skipped in `NativeImpl.cpp` bridges** — When `emitBoilerplate: false` (cpp module bridge path), library record type struct definitions are now omitted. This prevents `NitroNullableInt` and similar types from being defined twice in the same Swift SPM module when a plugin contains both a Swift-backed and a C++-backed spec.
- **Fixed: `cpp_direct_emitter.dart` — Meyers' Singleton prevents static initialization order fiasco** — All C++ registry globals (`g_instances`, `g_instances_mtx`, `g_next_instance_id`, `g_factory`) are now generated as function-local statics accessed via wrapper functions. This guarantees thread-safe initialization before first use, preventing the SIOF crash (`std::__next_prime` abort) that occurred when `__attribute__((constructor))` callbacks fired before the globals were initialized.

## 0.5.3

- **Ecosystem sync** — Aligned with `nitrogen_cli` 0.5.3.

## 0.5.2

- **Ecosystem sync** — Aligned with `nitrogen_cli` 0.5.2.

## 0.5.1

- **New: Generator structural invariant tests for multi-spec Swift deduplication** — `swift_bridge_dedup_invariants_test.dart` (15 tests) verifies that generated Swift bridge files always conform to the structural contract relied upon by `nitrogen_cli`'s `stripSharedSwiftPreamble`: `NitroEncodable` is always emitted, it precedes the `/**` doc-comment that marks the spec-specific boundary, the declaration is unindented (so `line.startsWith(...)` matching works), and the preamble is correctly stripped across 2- and 3-spec plugins.
- **Ecosystem sync** — Aligned with `nitrogen_cli` 0.5.1.

## 0.5.0

- **Fixed: Nullable callback return types silently stripped of `?`** — `spec_extractor.dart` called `returnType.getDisplayString(withNullability: false)` for function (callback) types, silently dropping `?` from nullable return types. This caused three downstream bugs: (1) the generated helper accepted `T Function()` instead of `T? Function()`, producing a type mismatch at the call site; (2) `isNullableRet` was always `false` in `_callbackExceptionalReturn`, so all nullable callback returns used the wrong exceptional-return sentinel (e.g. `0` instead of `-1` for `AnyNativeObject?`); (3) `_callbackReturnExpression` never generated the null-guard wrapper for nullable returns, causing a `Null check operator used on a null value` crash at runtime. Fixed by changing to `getDisplayString()` (nullability preserved).
- **Fixed: Unused local variable `isNullable` warnings** — Removed dead `isNullable` variable declarations in `dart_callback_helpers.dart` (two sites) and `kotlin_callback_emitter.dart` where the variable was computed but never read (the `isNullableNitroPrim` check on the `BridgeType` was used directly instead).
- **Fixed: Local variable lint `no_leading_underscores_for_local_identifiers`** — Renamed `_isOptPrim` → `isOptPrim` and `_isOptPrimNA` → `isOptPrimNA` in `kotlin_function_emitter.dart`.
- **Fixed: Unnecessary string interpolation braces lint** — `'(${fieldTypes})'` → `'($fieldTypes)'` in `dart_record_generator.dart`.
- **Fixed: Unused/redundant imports in test** — Removed shadowed `bridge_spec.dart` import and unused `cpp_bridge_generator.dart` import from `tuple_type_test.dart`.

## 0.4.6

- **New Annotations** — Added generation support for `@NitroVariant`, `@NitroResult`, `@nitroNativeAsync`, `@zeroCopy`, and `@NitroOwned`.

## 0.4.5

- **Fixed: `@NitroOwned` Swift bridge emits `return nil` instead of `return ()`** — `_emitSyncBody` in `swift_function_emitter.dart` now checks `isNativeHandle` before the `isVoid` branch. Previously a `NativeHandle<T>`-returning function fell through to the `void` default and emitted `return ()`, causing a compile-time type error (`cannot convert '()' to 'UnsafeMutableRawPointer'`).
- **Fixed: `@NitroOwned` `_release` symbol compiled on all platforms** — The generated `${lib}_${method}_release` C function is now emitted in the **global section** of `.bridge.g.cpp` (before any `#ifdef __ANDROID__` / `#elif __APPLE__` platform guard). Previously it was inside the Apple-only block, so Android builds failed with `undefined symbol: …_release`. The function body uses an inner `#ifdef __ANDROID__` guard: no-op on Android (Kotlin handle is a `jlong`), `free(handle)` on Apple (Swift allocates via `UnsafeMutableRawPointer.allocate`).
- **Fixed: `@NitroVariant` Swift protocol uses concrete type, not `Any`** — `swift_protocol_registry_emitter.dart` now resolves variant parameter and return types to their concrete Swift enum name via `SwiftTypeMapper._variantNames`, so generated protocols carry `TcEvent` instead of `Any`. The `swift_type_mapper.dart` O(1) lookup set was also extended to cover all registered variant types.
- **Fixed: `@NitroResult` Swift protocol generates `throws -> T`** — Methods annotated with `@NitroResult` now emit a throwing Swift protocol signature (`throws -> InnerType`) rather than returning the raw `NitroResultValue` buffer. The `swift_variant_emitter.dart` extracts the inner type parameter and strips the `NitroResultValue<…>` wrapper for the protocol declaration.
- **Fixed: Duplicate `_release` removed from `swift_shim_emitter.dart`** — The now-redundant Apple-only `_release` emission that was previously added to `_emitSwiftBridgeSection` has been removed to avoid a duplicate-symbol linker error when building for Apple targets.
- **Added: Generator tests for `@NitroVariant`, `@NitroOwned`, and `@NitroResult`** — `nitro_variant_test.dart` gains 9 new test cases covering: concrete variant type in protocol, `@NitroResult` `throws` signature, `@NitroOwned` `return nil` guard, `_release` symbol name/placement/platform guard, and `BridgeType(name: 'NativeHandle<Void>', isNativeHandle: true)` fixture (corrected from the erroneous `name: 'void'`).

## 0.4.4

- **Fixed: `List<@HybridStruct T>` return type wire format mismatch on iOS/macOS** — The Swift bridge now calls `NitroRecordWriter.encodeIndexedList` instead of `encodeList` for struct-list return values. The Dart `LazyRecordList.decode` expects the indexed format (`[int32 count][int64×n offsets][item bytes...]`); the old sequential format caused it to interpret item bytes as offset values, producing a `RangeError: Value not in range` at runtime when accessing any element.
- **Added: `NitroRecordWriter.encodeIndexedList` in the Swift codec template** — `record_generator.dart` now includes `encodeIndexedList` alongside `encodeList` in the `_swiftRecordWriterReader` constant, so every freshly generated Swift bridge has the method available without needing a manual patch.
- **Fixed: Swift generator emits correct call site for struct-list returns** — Both the sync and async `isRecordList` paths in `swift_generator.dart` now emit `encodeIndexedList` for `@HybridStruct`-element lists. Primitive-element lists (`List<int>`, `List<String>`, etc.) continue to use `encodeList` unchanged, since those are decoded by `RecordReader.decodePrimitiveList` (sequential format).
- **Tests: Updated 4 test assertions** — `struct_list_test.dart` (2) and `all_generators_type_coverage_test.dart` (2) updated from `encodeList` to `encodeIndexedList` for struct-list Swift output expectations.

## 0.4.3

- **Fixed: Optional primitive parameters (`int?`, `double?`, `bool?`) across the FFI bridge** — Dart now encodes `null` as a sentinel value (`-1` for `int?`/`bool?`, `NaN` for `double?`) when calling the C bridge, and Kotlin decodes those sentinels back to `null` before forwarding to your implementation. Previously, passing `null` for an optional primitive caused a JVM method descriptor mismatch crash at runtime.
- **Fixed: Nullable struct parameters in JNI bridges** — Null-checks are now emitted before calling `unpack_*_to_jni`, so passing a `null` struct reference no longer causes a segfault.
- **Fixed: Non-zero-copy `TypedData` fields in struct JNI bridges** — Non-ZC typed-data struct fields (e.g. `Uint8List` without `zeroCopy`) now correctly allocate a malloc'd C buffer from the Java array on unpack, and create a Java array from the C buffer on pack, with proper `DeleteLocalRef` cleanup.
- **Fixed: Type-only spec files generate correctly** — Specs that only declare enums/structs (no class bridge) now early-return and produce only type declarations instead of an empty or broken bridge file.
- **Fixed: Enum and record JVM method descriptors** — JNI method descriptor builder now emits `J` for enum params and `[B` for record params, matching what the JVM expects.
- **Fixed: Nullable type stripping in JNI descriptors** — `?` is stripped from type names before struct/enum descriptor lookup so `Point?` maps to the correct `L.../Point;` descriptor.
- **Fixed: Named parameters with default values in Dart FFI signature** — Generated bridge function signatures now include the default literal (e.g. `int copies = 1`) so callers can omit them.
- **Fixed: `StateError` on non-optional null struct/record returns** — A `StateError` is now thrown immediately when a native call returns `nullptr` for a non-nullable struct or record return type, instead of crashing later with a null-dereference.
- **Fixed: Cross-file type includes in C++ header** — When a spec references types from other `.native.dart` files, the generated header now emits the corresponding `#include` directives.
- **New: `specTest` testing API** — New `test/spec_tester.dart` and `test/spec_from_source.dart` helpers let you test any generator against an inline source string in one `specTest(...)` call — no `build_runner` or on-disk spec file needed. Supports per-language checks (`has`, `hasNot`, `before` ordering), `all:` cross-language assertions, `skip:`, and `debugPrint:`.
- **Tests: 65 new edge-case tests** — `spec_tester_test.dart` covers parsing defaults, annotation args, function kinds, parameters, sentinel encoding, properties, streams, enums, structs, error cases, and the specTest harness itself.

## 0.4.2

- **Fixed: Nullable return types in Swift bridge** — `spec_extractor.dart` `_makeBridgeType` now reads `type.nullabilitySuffix == NullabilitySuffix.question` and propagates `isNullable: true` into every returned `BridgeType`. Previously `isNullable` was always `false` for function return types, so methods like `int? maxLevel()` silently generated `return impl.maxLevel()` (invalid Swift — `Int64?` not assignable to `Int64`).
- **Fixed: Swift `@_cdecl` stubs for every nullable return kind** — `swift_generator.dart` now emits correct fallback code for all nullable return types: `int?` → `?? 0`, `double?` → `?? 0.0`, `bool?` → `?? false` then ternary `? 1 : 0`, `String?` → `strdup("") ??` guard, `Enum?` → `?.rawValue ?? 0`, `Struct?` → double-guard pattern (`guard let impl = …, let result = impl.method() else { return nil }`) with bare struct name in `UnsafeMutablePointer`, `Record?` → explicit impl guard + `?.toNative()`.
- **Fixed: Nullable type name stripping for `isString`/`isStruct`/`isRecord` detection** — Strip trailing `?` before matching against type names so nullable return types (e.g., `Point?`, `Reading?`) are routed to the correct generator branch.
- **Fixed: `knownTypeNames` propagation to `_extractFunctions` and `_extractPropertiesAndStreams`** — Struct and enum names are now included in the `knownTypeNames` set passed to `_makeBridgeType`, enabling correct type classification for user-defined return types.
- **Fixed: Swift typed-data pointer conversion** — Replaced the broken `!= nil ? param! …` pattern with the correct `.map { … } ?? fallback` idiom for `UnsafeBufferPointer` typed-data parameters.
- **Fixed: Dart FFI nullable `String?` parameter** — Added `!` null assertion in `toNativeUtf8` call for nullable String params so the generated code compiles correctly.
- **Fixed: JNI bridge class local-ref leak** — `cpp_bridge_generator.dart` `initialize()` now calls `env->DeleteLocalRef(localClass)` after `NewGlobalRef`, preventing a local reference from accumulating in the JNI frame on every re-initialization.
- **Tests: 10 new nullable return type tests** — `swift_generator_test.dart` covers `int?`, `double?`, `bool?`, `String?`, `Enum?`, `Struct?` (nullable + non-nullable), and `Record?` (nullable + non-nullable) return paths.
- **Ecosystem sync** — Aligned with `nitro`, `nitro_annotations`, and `nitrogen_cli` 0.4.2.

## 0.4.1

- **Fixed: Struct size calculation** — `@HybridStruct` field sizes are now computed correctly for nested struct types and aligned to pointer boundaries, preventing silent memory corruption when structs are passed across the FFI boundary.
- **Fixed: Optional parameter support** — Methods with optional positional or named parameters now generate correct Dart FFI signatures and C++ bridge stubs; previously optional params were treated as required, causing compile errors.
- **Fixed: C++ bridge release-mode compilation** — Generated `*.bridge.g.cpp` and `*.bridge.g.h` now include the `NITRO_EXPORT` macro from `nitro.h` unconditionally, fixing linker errors when building in release/archive mode with LTO.
- **Fixed: Mixed Apple platform linking** — Generated C++ bridges now emit correct per-platform `#if TARGET_OS_OSX` / `#else` guards for modules that use different implementation languages on iOS vs macOS (e.g. `ios: NativeImpl.swift` + `macos: NativeImpl.cpp`). Swift protocol generation handles mixed targets without emitting a `HybridXxxProtocol` for the wrong platform.
- **Fixed: Android stabilization** — C++ bridge generator no longer emits duplicate `JNI_OnLoad` registrations on multi-module builds; `build.yaml` input exclusions prevent stale outputs from prior runs.
- **Fixed: Generated code lint** — `_initSw` renamed to `initSw` in the generated Dart FFI impl constructor; eliminates the `no_leading_underscores_for_local_identifiers` warning in every generated `.g.dart` file.
- **Ecosystem sync** — Aligned with `nitro`, `nitro_annotations`, and `nitrogen_cli` 0.4.1.

## 0.4.0

- **New: Mixed Apple platform implementation targets** — A single module can now use different implementation languages per Apple platform. For example, `macos: NativeImpl.cpp` with `ios: NativeImpl.swift` generates a single bridge with `#if TARGET_OS_OSX` / `#else` guards — no manual patching required. Supports all combinations: both Swift, both C++, or mixed.
- **Fixed: Swift `@nitroNativeAsync` protocol signature** — Methods annotated with `@nitroNativeAsync` now correctly declare `async throws` in the generated `HybridXxxProtocol`.
- **SPM and CocoaPods support** — Generated C++ bridges compile correctly under both Swift Package Manager (`.mm` forwarder via `nitrogen link`) and CocoaPods (`ios/Classes/` and `macos/Classes/` forwarders).
- **Ecosystem sync** — Aligned with `nitro`, `nitro_annotations`, and `nitrogen_cli` 0.4.0.

## 0.3.3

- **Fixed: JNI crash (ART abort) with nested `@HybridStruct` fields** — `GetFieldID` was called with `"Ljava/lang/Object;"` for nested struct fields, posting a `NoSuchFieldError` that ART turned into a fatal runtime abort on the next JNI call. Fixed by generating the correct class descriptor (e.g. `Lnitro/nitro_ar_module/Vector3;`) in the constructor signature, `GetFieldID` calls, `pack_*_from_jni`, `unpack_*_to_jni`, and the release function. Both the already-generated file and the generator itself were fixed to prevent regression.
- **New: `@HybridStruct` types usable as `@HybridRecord` list fields** — `@HybridRecord() class PackageBoxes { final List<BoundingBox> boxes; }` now serializes correctly end-to-end.
  - `spec_extractor.dart`: `_recordFieldKind` now recognises `@HybridStruct`-annotated types, classifying `List<BoundingBox>` as `listRecordObject` (not `listPrimitive`).
  - `struct_generator.dart` `generateKotlin`: Every Kotlin `data class` for a struct now includes `companion object { decodeFrom(buf) / decode(bytes) }`, `writeFieldsTo(out, buf)`, and `encode(): ByteArray` so structs can be embedded inline in record binary payloads.
  - `record_generator.dart` `generateDartExtensions`: Auto-generates `RecordExt` extensions (with `fromNative`, `fromReader`, `writeFields`, `toNative`) for every `@HybridStruct` type referenced in a record field, including transitive closure for nested struct types.
- **Fixed: Kotlin record list field wire format** — The `writeIndexedList` helper (which discarded list items via `{ _ ->}` and referenced an undefined `it`) has been replaced with a simple `writeInt32(size) + forEach { e -> e.writeFieldsTo(out, buf) }`. The corresponding Kotlin read no longer skips a phantom offset table; both sides now use the same count-then-items format as the Dart codec.
- **Tests: 50 new tests in `struct_in_record_test.dart`** — Cover: Dart `RecordExt` for struct list items, Kotlin struct codec methods, Kotlin record using struct codecs, transitive nested-struct closure, `recordObject` (non-list) struct fields, all primitive field types, wire-format consistency, and negative cases (unreferenced structs produce no `RecordExt`).


## 0.3.2

- **Fixed: Nested struct fields generate typed pointers** — Fields whose type is another `@HybridStruct` now use `Pointer<NestedFfi>` instead of `Pointer<Void>`. `toDart()`, `toNative()`, `freeFields()`, and proxy lazy getters all handle nested pointers correctly.
- **Fixed: Proxy `super()` for nested struct fields** — Zero-value defaults are now generated recursively (e.g. `Vector3(x: 0.0, y: 0.0, z: 0.0)`) instead of `null`, which was invalid for non-nullable types.
- **New: Positional constructor param support** — `BridgeField` gains `isNamed` and `isRequired` flags. The generator emits positional args before named args in `toDart()` and proxy `super()`, matching the struct's actual constructor signature. The spec extractor reads these flags automatically.
- **Fixed: TypedData length-field matching is case-sensitive** — Only exact lowercase names (`length`, `size`, `stride`, `bytelength`, `bytelen`, `len`) match. A field named `Stride` (capital S) now correctly falls back to `asTypedList(0)`.
- **Tests: 135 new tests across 3 files** — `nested_struct_test.dart`, `struct_constructor_params_test.dart`, and `struct_field_types_test.dart` cover nested structs, all constructor styles, String/enum/TypedData fields, `freeFields()` combinations, zeroCopy, nullable stripping, and more.

## 0.3.1
- **New: macOS targeting in `BridgeSpec`** — `BridgeSpec` now accepts an optional `macosImpl` field (`NativeImpl?`) and exposes `targetsMacos` and `targetsAppleCpp` getters. `targetsAppleCpp` is true when either `ios` or `macos` (or both) use `NativeImpl.cpp`, enabling a single `#ifdef __APPLE__` guard in the C++ bridge instead of separate iOS/macOS guards.
- **New: `INVALID_MACOS_IMPL` validator error** — `SpecValidator` emits an error with code `INVALID_MACOS_IMPL` and severity `error` when `macos: NativeImpl.kotlin` is specified, since Kotlin is not a valid native language on macOS.
- **Improved: `isCppImpl` getter** — Updated to account for `macosImpl`; a spec is considered cpp-only when all specified platforms use `NativeImpl.cpp`.
- **Improved: `CppBridgeGenerator` platform guard** — The Apple-platform `#ifdef` block now uses `__APPLE__` (covers both iOS and macOS) instead of `__APPLE__ && TARGET_OS_IOS`, so generated C++ bridges compile correctly in both iOS and macOS targets.
- **New: Edge-case tests in `spec_validator_expansion_test.dart`** — 5 new cyclic struct detection edge cases: struct with no fields, struct with only primitive fields, two independent mutual cycles (each reported exactly once), four-struct transitive cycle, and a struct referencing a primitive type (not treated as cycle).
- **Fixed: stale `DeleteLocalRef` test assertions** — `cpp_bridge_generator_test.dart` and `edge_cases_test.dart` expected explicit `env->DeleteLocalRef(j_param)` calls that are no longer emitted; the generator now wraps every JNI call in `PushLocalFrame(16)` / `PopLocalFrame(nullptr)` which frees all local refs automatically. Tests updated to assert the `PushLocalFrame`/`PopLocalFrame` pattern and guard against regressing to manual `DeleteLocalRef`.
- **Fixed: record-return exception-ordering test snippet size** — the 400-char substring was too small to contain `GetByteArrayRegion` after the extra `PopLocalFrame` error paths were added; extended to 700 chars and added presence guards for both substrings.
- **New: Zero-copy proxy streaming** — `StructGenerator.generateDartProxies` now emits `final class ${Name}Proxy extends ${Name} implements Finalizable`. Every getter is `@override` and reads lazily from a `Pointer<${Name}Ffi>`; super fields are zeroed and never read. Because `Proxy <: ValueType`, `Stream<Proxy>` satisfies `Stream<Value>` via Dart covariant generics — no `.map()` or API change required.
- **New: Generated C release symbols** — `CppBridgeGenerator` emits a `void ${lib}_release_${Struct}(void* ptr)` function for every `@HybridStruct` inside `extern "C"` blocks on both the direct-C++ and JNI+Swift paths.
- **New: `NativeFinalizer` with generated release symbol** — Each proxy's `static NativeFinalizer? _finalizer` is lazily bound to `dylib.lookup('${lib}_release_${Struct}')` via an idempotent `static void _init(DynamicLibrary dylib)`. The impl constructor calls `${Name}Proxy._init(_dylib)` for each struct.
- **New: `isLeaf: true` on sync primitive bindings** — All synchronous FFI bindings with primitive-only return types (including read/write property accessors) are emitted with `.asFunction<...>(isLeaf: true)`, skipping the Dart VM safepoint transition.
- **New: Indexed `@HybridRecord` list encoding** — `DartFfiGenerator` encodes list record params with `RecordWriter.encodeIndexedList` and decodes list record returns with `LazyRecordList.decode`. Kotlin and Swift encode with a `writeIndexedList` helper; the decode path skips the offset table.
- **New: `_superDefault` helper in `StructGenerator`** — Returns a safe zero-value Dart literal for each field type so the proxy's `super(...)` call compiles without touching native data.
- **Breaking fix: struct stream override type** — Generated struct stream overrides now emit `Stream<${ValueType}>` (matching the spec) while using `openStream<${Proxy}>` internally. Previously the impl emitted `Stream<${Proxy}>` which was an invalid override.
- **Fixed: missing struct release symbols on Android** — Struct release functions (used by Dart's `NativeFinalizer`) were previously incorrectly guarded by platform preprocessor blocks in `CppBridgeGenerator`, causing them to be missing from Android builds. They are now generated in a common `extern "C"` block for all platforms.
- **Fixed: memory leaks in struct return paths** — Implemented deep release of heap-allocated native fields (e.g., native strings `char*` allocated via `strdup`) in the struct release functions.
- **Fixed: struct property getter leaks** — Updated the Dart FFI generator to correctly convert and deeply release struct properties, matching the safety logic used for method returns.
- **Fixed: struct release exports in C++ header** — `CppHeaderGenerator` now includes `NITRO_EXPORT` declarations for all struct release functions, ensuring they are correctly exported and visible to the Dart FFI layer.
- **New: `freeFields()` for FFI structs** — Generated FFI struct extensions now include a `freeFields()` method to safely release internal native resources.
- **Improved: memory safety in `toDart()`** — Struct conversion now performs an eager copy of `TypedData` fields (using `Uint8List.fromList`), preventing use-after-free errors when the native buffer is quickly released.
- **Improved: cleaner bridge code** — Struct release functions are now coalesced into a single `extern "C"` block in the generated bridge C++ source.
- **Tests: regression coverage for struct release** — Added unit tests to `cpp_header_generator_test.dart`, `cpp_bridge_generator_test.dart`, and `dart_ffi_generator_test.dart` to verify memory safety and correct symbol generation across all layers.

## 0.3.0

- **New: Direct C++ Implementation support** — Generator produces `*.native.g.h`, `*.mock.g.h`, and `*.test.g.cpp` when `@NitroModule(ios: NativeImpl.cpp, android: NativeImpl.cpp)` is specified.
- **New: Thread-safe bridge** — `CppBridgeGenerator` uses `std::atomic` for `g_impl` and stream port storage; `CppBridgeGenerator` now uses direct virtual dispatch with no platform `#ifdef` blocks.
- **New: `std::optional<T>` for nullable types** — `CppInterfaceGenerator` emits nullable Dart types as `std::optional<T>`.
- **New: Precise `Pointer<T>` C++ mapping** — `Pointer<SomeEnum>` → `SomeEnum*`, `Pointer<SomeStruct>` → `SomeStruct*`, `Pointer<Void>` → `void*`.
- **New: `#ifndef` struct guards** — `generateCStructs` wraps each C struct in an include guard to prevent `typedef redefinition` errors in CocoaPods umbrella builds.
- **New: `BridgeSpec.isCppImpl`** — convenience getter for detecting pure-C++ modules.
- **Improved: FFI memory safety** — `DartFfiGenerator` emits `try { ... } finally { malloc.free(...); }` for all record/struct return paths.
- **Improved: `checkDisposed()` guards** — Added to all generated methods including `Fast` (leaf) functions; annotated `@pragma('vm:prefer-inline')`.
- **Fixed: Builder diagnostics** — `builder.printWarning` now shows actual file paths instead of literal placeholders.

- **New: Single-platform targeting** — `@NitroModule` now accepts optional `ios` and `android` parameters. A module can target iOS only, Android only, or both. Generators skip output for untargeted platforms.
- **New: `BridgeSpec.targetsIos` / `targetsAndroid`** — convenience getters derived from nullable `iosImpl`/`androidImpl`.
- **New: `NO_TARGET_PLATFORM` validation error** — `SpecValidator` emits an error when neither `ios` nor `android` is specified.
- **Improved: `BridgeSpec.isCppImpl`** — correctly handles single-platform C++ specs (`ios: NativeImpl.cpp` with `android` omitted, and vice versa).
- **Improved: `SwiftGenerator`** — returns a placeholder comment when iOS is not targeted instead of generating an empty/broken file.
- **Improved: `KotlinGenerator`** — returns a placeholder comment when Android is not targeted.
- **Improved: `CppBridgeGenerator`** — omits `#ifdef __ANDROID__` / `#elif __APPLE__` / `#endif` platform guards for single-platform specs; routes to the appropriate single-platform code path.
- **Tests: 72 new tests** — platform targeting unit tests, single-platform generator output, `isCppImpl` edge cases, additional validator rules, JNI parameter handling, CMake variable indirection, C++ mock and interface edge cases.
- **Tests: 100+ new regression tests** — Benchmark spec tests, `Pointer<T>` param/return tests, nullable type tests, and stream backpressure isolation tests across all generators.

## 0.2.3

- **Fix: Array<UInt8> to Data mismatch in Swift** — Updated the Swift generator to correctly bridge `Uint8List` parameters as `Data` when matching native Swift signatures, ensuring type-safe binary data transfer without manual casts.
- **Improved: Header Generator** — The generated C++ bridge headers now automatically include `nitro.h`.
- **Improved: Dependency Sync**: Synchronized the Nitro ecosystem to version 0.2.3.

## 0.2.2

- **Fix: stable annotation resolution** — updated `SpecExtractor` to use `TypeChecker.fromRuntime` for all Nitro annotations, ensuring they are correctly identified when re-exported through the `nitro` runtime package. This resolves "No @NitroModule annotated classes found" and "UNKNOWN_RETURN_TYPE" errors for enums/structs in complex specifications.
- **Improved: spec-level type registration** — ensured that all enums and structs defined in a spec library are correctly added to the valid type set before function, property, and stream validation.

## 0.2.1

- **Fix: non-zero-copy TypedData function parameters now produce correct JNI arrays** — previously the raw C pointer (`float*`, `int32_t*`, …) was passed directly as the JNI call argument, causing a crash at runtime. The generator now emits `NewFloatArray` / `NewIntArray` / `SetFloatArrayRegion` / etc. and passes the proper `jarray` reference. A `DeleteLocalRef` is emitted after the call in every return-type path.
- **Fix: removed redundant `env->ExceptionClear()` at JNI call sites** — `nitro_report_jni_exception` already calls `ExceptionClear()` internally; the duplicate call at each call site was a no-op and has been removed.
- **Fix: `_streamJobs` map now uses a composite `Pair<String, Long>` key** — keying only on `dartPort` meant two simultaneous subscriptions on different streams could theoretically overwrite each other's coroutine job if they received the same port value. The key is now `Pair(streamName, dartPort)`.
- **Polish: spec-path attribution in all generated files** — every generated file (Dart, Kotlin, Swift, C++, CMake) now includes `// Generated from: <spec>.native.dart` at the top, making it easy to trace any generated file back to its source spec when working with multiple modules.
- **Polish: `checkDisposed()` annotated `@pragma('vm:prefer-inline')`** — the single-field `_disposed` check is now inlined by the Dart VM/AOT compiler, eliminating the call overhead on every generated method invocation.
- **Performance: single-pass AST extraction in `SpecExtractor`** — `_extractRecordTypes` previously called `library.annotatedWith` twice (once to collect names, once to build types); it now collects class elements in one pass and reuses the list. `_extractProperties` and `_extractStreams` previously made two separate loops over `element.accessors`; they are now merged into a single combined pass.
- Decoupled from the `nitro` runtime package to resolve `pub.dev` platform warnings.
- Now depends on the pure-Dart `nitro_annotations` package.
- This ensures the generator is recognized as a cross-platform Dart package.

# 0.2.0

- **New: `@HybridRecord` Binary Bridge Generator** — Generated extensions now use a compact binary protocol (`uint8_t*` / `Pointer<Uint8>`) instead of UTF-8 JSON strings, significantly reducing serialization overhead.
  - **Breaking:** Extension methods renamed to standard codec names: `fromJson` → `fromNative` / `fromReader`, `toJson` → `writeFields` / `toNative`.
  - Full support for `@HybridRecord` in **Kotlin** (`.bridge.g.kt`) via `@Keep data class` with companion `decode`/`encode` methods. Swift support updated for `toNative` and `RecordReader` integrations.
- **New: Comprehensive Collection Bridging** — Added binary-first support for:
  - `List<primitive>` (int, double, bool, String) via `RecordWriter.encodePrimitiveList`.
  - `Map<String, T>` using the UTF-8 JSON path (dynamic values).
  - Nested lists and nullable record fields.
- **Improved: Swift Stream Stability** — Fixed a compiler error in `_register_*_stream` by heap-allocating `@HybridStruct` items before passing them to the C emit callback.
- **Improved: Code Quality & Lints** — Generated code now follows strict Dart linting rules:
  - Cleaned up unbraced for-loops and unused local variable declarations.
  - Renamed internal variables to follow public naming conventions (e.g., `_rawResult` → `rawResult`).
- **Testing**: Added 28+ regression tests for Kotlin record emission and updated 200+ existing tests to match the binary wire format.

## 0.1.3

- **Swift generator: fixed `@_cdecl` String type crash (`EXC_BAD_ACCESS`)** — `String` parameters now use `UnsafePointer<CChar>?` (C `const char*`) and return values use `UnsafeMutablePointer<CChar>?` (malloc'd `char*`), with `String(cString:)` conversion at the boundary and `strdup()` for returns so Dart's `toDartStringWithFree()` / `free()` pairs correctly.
- Swift generator: async `String`-returning methods use `DispatchSemaphore` + `Task.detached` with a `strdup(result)` return.
- Swift generator: `String` property getters return `strdup`-allocated C strings; setters accept `UnsafePointer<CChar>?` and convert with `String(cString:)`.

## 0.1.2

- Swift generator: replaced `@objc public static func _call_*` pattern with top-level `@_cdecl("_call_*") public func` stubs. Swift structs and Swift-only protocols cannot cross the Objective-C boundary.
- Swift generator: `bool` return type now maps to `Int8` (matching C's `int8_t`) instead of `Bool`.
- Swift generator: struct-returning functions now return `UnsafeMutableRawPointer?` (heap-allocated, caller frees) instead of `Any?`.

## 0.1.1

- Renamed package from `nitrogen` to `nitro_generator` to avoid a naming conflict on `pub.dev`.

## 0.1.0

- Initial release of Nitro code generator.
- Generates Dart FFI, Kotlin, Swift, and C++ bindings.
- Support for `HybridObject`, `HybridStruct`, and `HybridEnum`.
- Support for `@nitroAsync` methods.
- Support for `@NitroStream` with Backpressure strategies.
