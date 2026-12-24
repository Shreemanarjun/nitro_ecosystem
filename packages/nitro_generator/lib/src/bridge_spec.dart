import 'package:nitro_annotations/nitro_annotations.dart';

import 'apple_system_names.dart';
import 'map_wire.dart';

/// Discriminated kind for a [BridgeType], derived from its boolean flags.
///
/// Use `BridgeType.kind` in switch statements instead of chaining `isRecord &&
/// recordListItemType != null && ...`. Adding a new kind here forces a single
/// `case` in each generator switch, eliminating silent fall-throughs.
enum BridgeTypeKind {
  primitive, // int, double, bool, String, void
  enumValue, // @HybridEnum
  struct_, // @HybridStruct (FFI memory layout)
  record, // @HybridRecord (binary codec, single instance)
  recordList, // List<@HybridRecord>
  primitiveList, // List<int|double|bool|String>
  enumList, // List<@HybridEnum> — [4B len][4B count][8B×N nativeValues]
  variantList, // List<@NitroVariant> — [4B len][4B count][sequential tag+fields]
  typedData, // Uint8List, Float64List, etc.
  map, // Map<String, T>
  anyMap, // NitroAnyMap — heterogeneous typed map (RN Nitro AnyMap equiv.)
  function_, // T Function(...) — callback
  nativeHandle, // NativeHandle<T> — opaque raw pointer
  pointer, // Pointer<T> — explicit FFI pointer
  stream, // Stream<T>
  future, // Future<T>
  variant, // @NitroVariant sealed class
  anyNativeObject, // AnyNativeObject — opaque int64_t instance ID (RN Nitro AnyHybridObject)
  customType, // @NitroCustomType — user-codec uint8_t* type (RN Nitro CustomType<T>)
  tuple, // @NitroTuple positional record — Dart 3 (A, B, C) — same wire as @HybridRecord
}

/// Prefixes every declared C/C++ type name (structs, enums, records, variants)
/// with the module stem using whole-identifier boundaries. Applied to every
/// generated C/C++ artifact so Foundation/global names such as `Point`,
/// `Size`, `Duration` and `Style` never collide across modules.
String scopeCppTypeNames(String source, BridgeSpec spec) {
  final stem = spec.lib.replaceAll('-', '_');
  bool collides(String name) => foundationNamesIos.contains(name) || foundationNamesMacosOnly.contains(name);
  final variants = [
    for (final v in spec.variants)
      if (collides(v.name)) v,
  ];
  final names =
      <String>{
          for (final st in spec.structs)
            if (collides(st.name)) st.name,
          for (final e in spec.enums)
            if (collides(e.name)) e.name,
          for (final r in spec.recordTypes)
            if (collides(r.name)) r.name,
          for (final v in variants) v.name,
          for (final v in variants)
            for (final c in v.cases) c.name,
        }.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  if (names.isEmpty) return source;
  final patterns = [for (final name in names) (name, RegExp('(?<![A-Za-z0-9_])${RegExp.escape(name)}(?![A-Za-z0-9_])'))];
  String renameCode(String code) {
    var r = code;
    for (final (name, re) in patterns) {
      if (name.isEmpty || name.startsWith('${stem}_')) continue;
      r = r.replaceAll(re, '${stem}_$name');
    }
    return r;
  }

  final out = StringBuffer();
  var i = 0;
  var segmentStart = 0;
  while (i < source.length) {
    // Preprocessor lines are left intact: Foundation's rename workaround uses
    // `#define Point NitroSystem_Point`, and guards/macros are not C++ types.
    if (i == 0 || source.codeUnitAt(i - 1) == 10) {
      final lineEnd = source.indexOf('\n', i);
      final end = lineEnd < 0 ? source.length : lineEnd;
      final line = source.substring(i, end);
      if (line.trimLeft().startsWith('#')) {
        if (segmentStart < i) out.write(renameCode(source.substring(segmentStart, i)));
        out.write(line);
        i = end;
        segmentStart = i;
        continue;
      }
    }
    if (source.codeUnitAt(i) == 34 /* " */ ) {
      if (segmentStart < i) out.write(renameCode(source.substring(segmentStart, i)));
      final start = i++;
      while (i < source.length) {
        final c = source.codeUnitAt(i++);
        if (c == 92 /* \ */ && i < source.length) {
          i++;
        } else if (c == 34) {
          break;
        }
      }
      out.write(source.substring(start, i));
      segmentStart = i;
      continue;
    }
    i++;
  }
  if (segmentStart < source.length) out.write(renameCode(source.substring(segmentStart)));
  return out.toString();
}

/// Packed `AnyNativeObject` reference layout: `[16-bit module scope][37-bit
/// local instance id]`, with 0 reserved for legacy slot and -1 for null.
/// Keeping the scope in the same int64 wire avoids adding a new ABI carrier
/// while ensuring references from independently generated modules never
/// collide in the Dart-side registry. The 53-bit packed width stays an exact
/// JS integer on dart2js as well as dart2wasm/native.
const int kNitroScopeBits = 16;
const int kNitroLocalBits = 37;
const int kNitroScopeShift = kNitroLocalBits;
const int kNitroLocalMask = (1 << kNitroLocalBits) - 1;

class BridgeSpec {
  final String dartClassName;
  final String lib;
  final String namespace;
  final NativeImpl? iosImpl;
  final NativeImpl? androidImpl;
  final NativeImpl? macosImpl;
  final NativeImpl? windowsImpl;
  final NativeImpl? linuxImpl;
  final NativeImpl? webImpl;
  final String sourceUri;

  /// Deterministic 16-bit module scope packed into every native instance id
  /// (and therefore into `AnyNativeObject`). Non-zero so `0` stays the legacy
  /// single-instance slot. `nitrogen link` may override this in future; the
  /// derivation already separates independently generated modules.
  int get anyNativeObjectScope {
    var h = 0x811c9dc5;
    for (final c in '$namespace/$lib'.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    final scope = h & 0xFFFF;
    return scope == 0 ? 1 : scope;
  }

  /// Pack a module-local instance id into the global reference space.
  int packInstanceId(int local) => (anyNativeObjectScope << kNitroScopeShift) | (local & kNitroLocalMask);

  /// The pub package the spec lives in (set by the builder, null in tests).
  /// The web bridge bakes it into the default WASM asset URL
  /// (`assets/packages/<assetPackage>/assets/web/<lib>.js`).
  String? assetPackage;

  /// sha256 of the spec file's bytes, stamped into every generated header so
  /// `nitrogen generate --check` can tell a stale output without mtimes or a
  /// cache (#42). Set by the builder; empty when a spec is built by hand.
  String sourceHash = '';

  /// True when iOS is a targeted platform.
  /// Library a headless engine must be started in to find the entry-point
  /// wrappers: the spec library itself (the `.g.dart` is a part of it), or the
  /// standalone dart:ffi library under the web-split layout.
  String get entryPointLibraryUri {
    if (!targetsWeb) return sourceUri;
    final file = sourceUri.split('/').last;
    final stem = file.replaceFirst('.native.dart', '');
    return sourceUri.replaceFirst(RegExp(r'[^/]+$'), 'generated/native/$stem.ffi.g.dart');
  }

  bool get targetsIos => iosImpl != null;

  /// True when Android is a targeted platform.
  bool get targetsAndroid => androidImpl != null;

  /// True when macOS is a targeted platform.
  bool get targetsMacos => macosImpl != null;

  /// True when Windows is a targeted platform.
  bool get targetsWindows => windowsImpl != null;

  /// True when Linux is a targeted platform.
  bool get targetsLinux => linuxImpl != null;

  /// True when Web is a targeted platform.
  bool get targetsWeb => webImpl != null;

  /// A type-only file imported by a web-targeting module (set by the builder,
  /// which sees the package): its dart:ffi pieces must live in the native-only
  /// library so the web build of the importer never compiles them.
  bool typeOnlyForWeb = false;

  /// Dart output uses the web-split layout: codecs in the `.g.dart` part,
  /// dart:ffi in `generated/native/<file>.ffi.g.dart`.
  bool get usesWebSplitDart => targetsWeb || (isTypeOnly && typeOnlyForWeb);

  /// Every targeted native platform is implemented in C++ (direct dispatch).
  bool get allNativeCpp => [iosImpl, androidImpl, macosImpl, windowsImpl, linuxImpl].every((i) => i == null || i is CppImpl);

  /// Opt-in (build.yaml `native_assets: true`): emit the Dart FFI impl using
  /// top-level `@Native` externals resolved against a native-assets code asset
  /// (built by the generated `hook/build.dart`) instead of a runtime
  /// `DynamicLibrary.open`/`process` + `lookupFunction`. This is what makes
  /// `@Native` work on Android (the `RTLD_LOCAL` wall blocks `lookupFunction`
  /// there). Set by the builder from BuilderOptions; false in hand-built specs.
  bool nativeAssets = false;

  /// The native-assets path only applies to an all-C++ module on native
  /// targets — CBuilder compiles C/C++, not the Swift/Kotlin bridges, and the
  /// web build has no dart:ffi. Finer shape guards (streams/callbacks) live in
  /// the Dart emitter where the callback scan is available.
  bool get useNativeAssets => nativeAssets && allNativeCpp && !targetsWeb;

  /// THE single source of truth for "does this spec actually emit the @Native
  /// impl?". Set once by [DartFfiGenerator] (= [useNativeAssets] AND the shape
  /// guard `_nativeAssetsEligible`), and read by BOTH the impl-class dispatch
  /// AND the struct-proxy emitter so they can never disagree. Must be false on
  /// the web-split path. A coarse check ([useNativeAssets]) in one emitter and
  /// the fine shape check in the other caused the proxy `_init()` arity desync
  /// (proxy emitted 0-arg `_init()` while the _dylib impl called `_init(dylib)`).
  bool nativeAssetsEmit = false;

  /// True when the bridge runs [f] on its own thread and posts the result
  /// back (native-async transport): every `@nitroNativeAsync` method, plus
  /// the `@nitroAsync` methods of [dispatchesAsync].
  bool bridgeAsync(BridgeFunction f) => f.isNativeAsync || dispatchesAsync(f);

  /// `@nitroAsync` methods the bridge completes natively instead of on the
  /// Dart isolate pool (28 µs → the native-async floor), on every platform:
  /// the `<sym>_dispatch` twin runs the same sync export (JNI, Swift shim or
  /// C++ virtual dispatch) on the bridge worker pool. Every value shape
  /// qualifies except raw pointers (Kotlin has no pointer mapping): plain and
  /// nullable primitives, strings, records/maps/variants, typed data (copied
  /// or `@zeroCopy`), enums, structs, `NativeHandle`, `AnyNativeObject`,
  /// callbacks, custom types and `@NitroResult` blobs. `@mainThread` hops on
  /// the native side (Kotlin `Dispatchers.Main.immediate`, Swift
  /// `@MainActor`); a per-method timeout is enforced Dart-side on the
  /// returned future (Kotlin also keeps its `withTimeout`).
  bool dispatchesAsync(BridgeFunction f) {
    if (!f.isAsync || f.isNativeAsync) return false;
    if (f.zeroCopyReturn && !f.returnType.isTypedData) return false;
    if (f.isResult && (f.returnType.name == 'void' || resultCarrier(f) is NoCarrier)) return false;
    final rt = f.returnType;
    final base = rt.baseName;
    final retOk =
        f.isResult ||
        rt.name == 'void' ||
        const {'int', 'double', 'bool', 'String', 'DateTime', 'uint64'}.contains(base) ||
        isEnumName(base) ||
        isStructName(base) ||
        isVariantName(base) ||
        isCustomTypeName(base) ||
        rt.isAnyMap ||
        rt.isMap ||
        rt.isTypedData ||
        rt.isNativeHandle ||
        (rt.isRecord && !rt.isMap);
    if (!retOk) return false;
    return f.params.every((p) {
      final t = p.type;
      if (t.isPointer) return false;
      // A void callback is a NativeCallable.listener trampoline (safe from a
      // worker thread). A value-returning callback is isolateLocal and must
      // stay on the caller's isolate/pool path.
      if (t.isFunction) return bareTypeName(t.functionReturnType ?? 'void') == 'void';
      return true;
    });
  }

  /// Fire-and-forget (issue #58): a `void`-returning `@nitroNativeAsync` method.
  /// Inferred from the return type — no extra annotation. The bridge copies the
  /// args, enqueues the work on the pool and returns immediately (`<sym>_fnf`);
  /// no completion port, no wake, no await, so a hot loop of such calls isn't
  /// gated by the single-in-flight completion slot. Errors are best-effort.
  bool fireAndForget(BridgeFunction f) => f.isFireAndForget;

  /// The C symbol the Dart FFI part binds for [f] on native targets.
  String nativeSymbol(BridgeFunction f) =>
      fireAndForget(f)
          ? '${f.cSymbol}_fnf'
          : dispatchesAsync(f)
          ? '${f.cSymbol}_dispatch'
          : f.cSymbol;

  /// True when the iOS platform uses a direct C++ implementation.
  bool get iosIsCpp => iosImpl is CppImpl;

  /// True when the macOS platform uses a direct C++ implementation.
  bool get macosIsCpp => macosImpl is CppImpl;

  /// True when any Apple platform (iOS and/or macOS) is targeted with C++.
  bool get targetsAppleCpp => (iosImpl is CppImpl || macosImpl is CppImpl);

  /// True when any desktop C++ platform (Windows and/or Linux) is targeted.
  bool get targetsDesktopCpp => (windowsImpl is CppImpl || linuxImpl is CppImpl);

  /// True when at least one native platform uses direct C++ (no JNI / Swift
  /// bridge). Web is intentionally excluded — it is never a dart:ffi target.
  ///
  /// Use this to decide whether to emit C++ headers / mocks that are needed
  /// by any C++ platform target, even in mixed-impl modules (e.g. android=kotlin,
  /// ios=cpp).
  bool get hasCppImpl => iosImpl is CppImpl || androidImpl is CppImpl || macosImpl is CppImpl || windowsImpl is CppImpl || linuxImpl is CppImpl;

  /// True when all targeted native platforms use direct C++ (no JNI / Swift
  /// bridge). Web is intentionally excluded — it is never a dart:ffi target.
  bool get isCppImpl =>
      (iosImpl == null || iosImpl is CppImpl) &&
      (androidImpl == null || androidImpl is CppImpl) &&
      (macosImpl == null || macosImpl is CppImpl) &&
      (windowsImpl == null || windowsImpl is CppImpl) &&
      (linuxImpl == null || linuxImpl is CppImpl) &&
      // webImpl intentionally excluded — web is never a dart:ffi C++ target
      (iosImpl != null || androidImpl != null || macosImpl != null || windowsImpl != null || linuxImpl != null);

  /// True when the Web platform is targeted with a WASM (C++/Emscripten)
  /// implementation. Web reuses the direct C++ dispatch bridge compiled with
  /// emcc — it is a C++ target, just not a dart:ffi one.
  bool get webIsWasm => webImpl is WasmImpl;

  /// True when at least one NATIVE (dart:ffi) platform is targeted.
  bool get targetsAnyNative => iosImpl != null || androidImpl != null || macosImpl != null || windowsImpl != null || linuxImpl != null;

  final List<BridgeStruct> structs;
  final List<BridgeEnum> enums;
  final List<BridgeFunction> functions;
  final List<BridgeStream> streams;
  final List<BridgeEntryPoint> entryPoints;
  final List<BridgeProperty> properties;
  final List<BridgeRecordType> recordTypes;
  final List<BridgeVariant> variants;
  final List<BridgeCustomType> customTypes;

  /// True when this spec was extracted from a type-only `.native.dart` file
  /// (no `@NitroModule` annotation). Generators emit only type declarations,
  /// no bridge scaffolding (no `_Impl` class, no FFI method pointers).
  final bool isTypeOnly;

  /// Relative C++ `#include` paths for types imported from other `.native.dart`
  /// files. The C++ generators emit `#include "<path>"` for each entry so that
  /// shared types are not re-declared in every bridge header.
  final List<String> importedTypeFiles;

  /// Other `.native.dart` libraries this spec takes types from. Web-split
  /// Dart outputs are standalone libraries, so they import these explicitly.
  final List<ImportedSpec> importedSpecs;

  /// Imported type name → the lib of the `.native.dart` file that declares it.
  /// Kotlin puts each file's types in `nitro.<lib>_module`, so JNI class paths
  /// for imported structs/records must name the owner's package.
  final Map<String, String> importedTypeLibs;

  /// JNI package (`nitro/<lib>_module`) of [typeName]: its owner's for an
  /// imported type, else this spec's.
  String jniPackageOf(String typeName) => 'nitro/${importedTypeLibs[typeName] ?? lib.replaceAll('-', '_')}_module';

  /// Types defined in THIS file (not imported from another `.native.dart`).
  /// Use for type DECLARATION in generators — imported types must not be
  /// redeclared because they already appear in their own bridge file.
  List<BridgeEnum> get localEnums => enums.where((e) => !e.isImported).toList();
  List<BridgeStruct> get localStructs => structs.where((s) => !s.isImported).toList();
  List<BridgeRecordType> get localRecordTypes => recordTypes.where((r) => !r.isImported).toList();

  /// How [f]'s `@NitroResult` ok value crosses the bridge — the one
  /// classification every emitter and the validator switch over.
  ResultCarrier resultCarrier(BridgeFunction f) {
    final t = f.returnType;
    // A spec built by hand may still carry the declared `NitroResultValue<T>`.
    final name = RegExp(r'^NitroResultValue<(.+)>$').firstMatch(t.name.trim())?.group(1)?.trim() ?? t.name;
    final base = bareTypeName(name);
    final isNullable = t.isNullable || name.endsWith('?');
    final wrapped = _wrappedCarrier(f, base);
    return switch (base) {
      _ when wrapped != null => wrapped,
      _ when isCustomTypeName(base) => CustomCarrier(isNullable: isNullable),
      _ when t.isAnyMap || base == 'NitroAnyMap' => BlockCarrier(BlockKind.anyMap, isNullable: isNullable),
      _ when t.isMap || base.startsWith('Map<') => BlockCarrier(BlockKind.map, isNullable: isNullable),
      _ when t.isVariantList => BlockCarrier(BlockKind.variantList, isNullable: isNullable),
      _ when isVariantName(base) => isNullable ? const BlockCarrier(BlockKind.variant, isNullable: true) : const RecordCarrier(),
      _ when isNullable => const NoCarrier(),
      'int' => const ScalarCarrier(ScalarKind.int64),
      'double' => const ScalarCarrier(ScalarKind.float64),
      'bool' => const ScalarCarrier(ScalarKind.boolean),
      'String' => const ScalarCarrier(ScalarKind.string),
      _ when isEnumName(base) => const ScalarCarrier(ScalarKind.enumValue),
      _ when isRecordName(base) || t.isTuple => const RecordCarrier(),
      _ => const NoCarrier(),
    };
  }

  /// A value with no result encoding of its own that is nevertheless a valid
  /// record FIELD — a nullable value, a list, typed data, a struct — is sent as
  /// a hidden one-field record: a one-field record is encoded exactly as its
  /// field, so every backend reuses the record codec it already has, and Dart
  /// reads the one field back without ever seeing the wrapper.
  ///
  /// [returnBase] is the method's declared value type: `uint64` is a typedef of
  /// `int`, so only the bridge type still says which one it is.
  WrappedCarrier? _wrappedCarrier(BridgeFunction f, String returnBase) {
    final field = f.resultField;
    if (!f.isResult || field == null) return null;
    const scalars = {'int', 'double', 'bool', 'String'};
    final base = bareTypeName(field.dartType);
    // DateTime (milliseconds since the epoch) and uint64 (its bits) travel as
    // an int64, as they do everywhere else on the bridge; each backend
    // converts to its own type at the edge.
    final wire = switch (returnBase) {
      'DateTime' when field.kind == RecordFieldKind.primitive => WrappedWire.dateTime,
      'uint64' when field.kind == RecordFieldKind.primitive => WrappedWire.uint64,
      _ => WrappedWire.asIs,
    };
    final wraps = switch (field.kind) {
      _ when wire != WrappedWire.asIs => true,
      // The record codec has no nullable list items.
      _ when field.dartType.contains('?>') => false,
      RecordFieldKind.primitive => field.isNullable && scalars.contains(base),
      RecordFieldKind.enumValue || RecordFieldKind.recordObject => field.isNullable,
      RecordFieldKind.listPrimitive => scalars.contains(field.itemTypeName),
      RecordFieldKind.listEnumValue || RecordFieldKind.listRecordObject || RecordFieldKind.typedData || RecordFieldKind.struct => true,
      RecordFieldKind.map || RecordFieldKind.listMap || RecordFieldKind.customType || RecordFieldKind.variant => false,
    };
    if (!wraps) return null;
    final method = f.dartName[0].toUpperCase() + f.dartName.substring(1);
    final wireField = wire == WrappedWire.asIs ? field : BridgeRecordField(name: field.name, dartType: field.isNullable ? 'int?' : 'int', kind: RecordFieldKind.primitive, isNullable: field.isNullable);
    return WrappedCarrier(BridgeRecordType(name: '$dartClassName${method}Ok', fields: [wireField]), wire: wire);
  }

  /// The hidden one-field record of a [WrappedCarrier], or null for any other
  /// carrier.
  BridgeRecordType? resultWrapper(BridgeFunction f) => switch (resultCarrier(f)) {
    WrappedCarrier(:final wrapper) => wrapper,
    _ => null,
  };

  /// This module's result wrappers (see [resultWrapper]), one per method that
  /// needs one.
  late final List<BridgeRecordType> resultWrappers = [
    for (final f in functions)
      if (resultWrapper(f) case final w?) w,
  ];

  /// Every record the native codecs declare: this module's own, then its
  /// result wrappers.
  List<BridgeRecordType> get nativeRecordTypes => [...localRecordTypes, ...resultWrappers];
  List<BridgeVariant> get localVariants => variants.where((v) => !v.isImported).toList();

  // ── O(1) type index — lazy, cached ─────────────────────────────────────────
  // Generators historically use `spec.enums.any(e => e.name == name)` in tight
  // loops — O(n) per lookup, O(m×n) total. These lazily-built maps provide
  // O(1) lookup and are computed at most once per BridgeSpec instance.
  late final Map<String, BridgeEnum> _enumIndex = {for (final e in enums) e.name: e};
  late final Map<String, BridgeStruct> _structIndex = {for (final s in structs) s.name: s};
  late final Map<String, BridgeRecordType> _recordIndex = {for (final r in recordTypes) r.name: r};
  late final Map<String, BridgeVariant> _variantIndex = {for (final v in variants) v.name: v};
  late final Map<String, BridgeCustomType> _customTypeIndex = {for (final c in customTypes) c.name: c};

  BridgeEnum? enumByName(String n) => _enumIndex[n];
  BridgeStruct? structByName(String n) => _structIndex[n];
  BridgeRecordType? recordByName(String n) => _recordIndex[n];

  /// True when record [name] has a typed-data field, its own or a nested
  /// record's: decoding it can hand that field out as a view of the record's
  /// buffer, so the buffer may outlive the decode.
  bool recordLendsBytes(String name, [Set<String>? seen]) {
    final record = recordByName(name);
    if (record == null || !(seen ??= {}).add(name)) return false;
    return record.fields.any(
      (f) => switch (f.kind) {
        RecordFieldKind.typedData => true,
        RecordFieldKind.recordObject => recordLendsBytes(bareTypeName(f.dartType), seen),
        RecordFieldKind.listRecordObject => recordLendsBytes(f.itemTypeName ?? '', seen),
        _ => false,
      },
    );
  }

  /// True when any record of this module can lend its buffer: the bridge then
  /// exports `<lib>_nitro_adopt` and Dart routes frees through `keptAlive`.
  late final bool lendsRecordBuffers = recordTypes.any((r) => recordLendsBytes(r.name));

  /// True when a method returns `@zeroCopy` typed data: Dart views native
  /// memory that `<lib>_release_typed_data_return` gives back.
  late final bool hasZeroCopyTypedDataReturn = functions.any((f) => f.zeroCopyReturn && f.returnType.isTypedData);

  /// True when a method returns typed data without `@zeroCopy`: the bridge
  /// copies it into a `[8B byteLength][bytes]` block, and a large one is handed
  /// to Dart as a view of that block instead of being copied a second time.
  late final bool hasCopiedTypedDataReturn = functions.any((f) => !f.zeroCopyReturn && !f.isResult && f.returnType.isTypedData);

  /// True when the bridge exports `<lib>_nitro_adopt`, which gives a native
  /// buffer to the Dart list that views it.
  late final bool exportsAdopt = lendsRecordBuffers || hasCopiedTypedDataReturn;

  /// Struct fields that are carried as a heap-allocated encoded block pointer:
  /// maps, records, variants and custom types.
  bool isHeapStructField(BridgeField f) {
    final base = bareTypeName(f.type.name);
    return f.type.isRecord || f.type.isMap || f.type.isAnyMap || f.type.name.startsWith('Map<') || base == 'NitroAnyMap' || isRecordName(base) || isVariantName(base) || isCustomTypeName(base);
  }

  bool isCustomStructField(BridgeField f) => isCustomTypeName(bareTypeName(f.type.name));

  /// A framed `[4B len][payload]` blob pointer (map/record/variant/any-map).
  bool isFramedStructField(BridgeField f) => isHeapStructField(f) && !isCustomStructField(f);

  /// True when [name] is a `@HybridStruct` every backend can carry as bytes:
  /// each field is a non-null `int`, `double`, `bool` or `String`. Such a
  /// struct can be a map value or a callback's return value; the C++ inline
  /// codec reads no other field kind.
  bool isFlatStruct(String name) => _structIndex[name]?.fields.every((f) => !f.type.isNullable && const {'int', 'double', 'bool', 'String'}.contains(f.type.name)) ?? false;

  /// The `@HybridStruct` value types of the String-key maps this module's
  /// methods and properties carry.
  late final Set<String> mapValueStructs = {
    for (final t in [
      for (final f in functions) ...[f.returnType, for (final p in f.params) p.type],
      for (final p in properties) p.type,
      for (final s in streams) s.itemType,
    ])
      if (t.isMap)
        if (stringMapValueType(t.name) case final value? when isStructName(bareTypeName(value))) bareTypeName(value),
  };

  /// The `@HybridStruct` types this module's callbacks return. A flat one
  /// travels back to native as a `[4B len][fields]` block, like a record.
  late final Set<String> callbackReturnStructs = {
    for (final f in functions)
      for (final p in f.params)
        if (p.type.isFunction)
          if (p.type.functionReturnType case final ret? when isStructName(bareTypeName(ret))) bareTypeName(ret),
  };

  /// Structs that cross as bytes with no record around them, so their byte
  /// codec has to be generated: map values and callback returns.
  late final Set<String> structsCarriedAsBytes = {...mapValueStructs, ...callbackReturnStructs};

  /// The `@HybridStruct` types that need a byte codec (`fromReader` /
  /// `writeFields`) in a generated file: those [records] embed, those that
  /// cross as bytes on their own ([structsCarriedAsBytes]), those a method or
  /// property returns a list of, and every struct nested in one of them.
  /// In first-use order, which is the order the codecs are emitted in.
  Set<String> structsNeedingByteCodec(Iterable<BridgeRecordType> records) {
    final found = <String>{};
    for (final rt in records) {
      for (final f in rt.fields) {
        final name = switch (f.kind) {
          RecordFieldKind.listRecordObject => f.itemTypeName ?? bareTypeName(f.dartType),
          RecordFieldKind.recordObject || RecordFieldKind.struct => bareTypeName(f.dartType),
          _ => null,
        };
        if (name != null && isStructName(name)) found.add(name);
      }
    }
    found.addAll(structsCarriedAsBytes);
    for (final t in [for (final f in functions) f.returnType, for (final p in properties) p.type]) {
      final item = t.recordListItemType;
      if (item != null && !t.recordListItemIsPrimitive && isStructName(item) && !isRecordName(item)) found.add(item);
    }
    void addNested(String name) {
      for (final f in _structIndex[name]?.fields ?? const <BridgeField>[]) {
        final base = bareTypeName(f.type.name);
        if (isStructName(base) && found.add(base)) addNested(base);
      }
    }

    found.toList().forEach(addNested);
    return found;
  }

  /// True when a callback that returns Dart type [name] hands native a
  /// malloc'd `[4B len][payload]` block: a record, a variant or a flat struct.
  bool callbackReturnsBlock(String name) => isRecordName(name) || isVariantName(name) || isFlatStruct(name);

  BridgeVariant? variantByName(String n) => _variantIndex[n];
  BridgeCustomType? customTypeByName(String n) => _customTypeIndex[n];

  bool isEnumName(String n) => _enumIndex.containsKey(n);
  bool isStructName(String n) => _structIndex.containsKey(n);
  bool isRecordName(String n) => _recordIndex.containsKey(n);
  bool isVariantName(String n) => _variantIndex.containsKey(n);
  bool isCustomTypeName(String n) => _customTypeIndex.containsKey(n);

  BridgeSpec({
    required this.dartClassName,
    required this.lib,
    required this.namespace,
    this.iosImpl,
    this.androidImpl,
    this.macosImpl,
    this.windowsImpl,
    this.linuxImpl,
    this.webImpl,
    required this.sourceUri,
    this.structs = const [],
    this.enums = const [],
    this.functions = const [],
    this.streams = const [],
    this.entryPoints = const [],
    this.properties = const [],
    this.recordTypes = const [],
    this.variants = const [],
    this.customTypes = const [],
    this.isTypeOnly = false,
    this.importedTypeFiles = const [],
    this.importedSpecs = const [],
    this.importedTypeLibs = const {},
  });
}

class BridgeType {
  final String name;
  final bool isNullable;
  final bool isFuture;
  final bool isStream;

  /// True when this type requires UTF-8 JSON bridging.
  /// Covers: `@HybridRecord` classes, `List<T>` (primitives or `@HybridRecord`),
  /// and `Map<String, T>`.
  final bool isRecord;

  /// True when the type is a raw FFI `Pointer<T>`
  final bool isPointer;

  /// The inner type of a `Pointer<T>` (e.g. 'Uint8', 'Void')
  final String? pointerInnerType;

  /// Non-null when [isRecord] is true AND the Dart type is `List<T>`.
  /// Holds the item type name T (e.g. 'CameraDevice', 'String', 'int').
  /// Use [recordListItemIsPrimitive] to distinguish primitive vs. record items.
  final String? recordListItemType;

  /// True when [recordListItemType] is a Dart primitive (int, double, bool,
  /// String) rather than a @HybridRecord class.
  final bool recordListItemIsPrimitive;

  /// True when the type is `List<@HybridEnum>` — encoded as [4B len][4B count][8B×N nativeValues].
  /// [recordListItemType] holds the enum class name.
  final bool isEnumList;

  /// True when the type is `List<@NitroVariant>` — encoded as [4B len][4B count][sequential tag+fields].
  /// [recordListItemType] holds the variant class name.
  final bool isVariantList;

  /// True when the list item type is nullable (e.g. `List<Status?>` or `List<GestureEvent?>`).
  /// Only meaningful when [isEnumList] or [isVariantList] is true.
  /// Nullable items use presence-flag wire format: [1B hasValue][value (if hasValue)].
  final bool recordListItemIsNullable;

  /// True when the type is `Map<String, V>` — bridges as a JSON object string.
  final bool isMap;

  /// True when the type is `NitroAnyMap` — bridges as a type-tagged binary buffer.
  /// Like [isMap] but uses the full [NitroAnyValue] variant codec instead of JSON.
  final bool isAnyMap;

  /// True when this type is a `@NitroTuple` positional record typedef.
  /// Wire format is identical to @HybridRecord (4B length prefix + sequential fields).
  /// Dart type is a positional record `(T1, T2, ...)` accessed via `$1`, `$2`, etc.
  /// [isRecord] is also true for tuples — all existing record guards apply.
  final bool isTuple;

  /// The type name with the nullable `?` suffix stripped.
  /// `'int?'.baseName == 'int'`, `'String'.baseName == 'String'`.
  /// Always strips a trailing `?` regardless of the [isNullable] field —
  /// this ensures correct behaviour for BridgeType instances created in tests
  /// where [isNullable] may default to `false` even when the name ends with `?`.
  String get baseName => name.endsWith('?') ? name.substring(0, name.length - 1) : name;

  /// Extracts the key type from a `Map<K, V>` type name string.
  ///
  /// Returns the key type name (e.g. `'int'`, `'int32'`, `'Status'`) or `null`
  /// when [typeName] does not match the `Map<K, V>` pattern.
  ///
  /// Callers use this to detect non-String key types:
  /// ```dart
  /// final key = BridgeType.extractMapKeyType(type.name);
  /// if (key != null && key != 'String') { /* int or enum key */ }
  /// ```
  static String? extractMapKeyType(String typeName) {
    final m = RegExp(r'^Map<(\w+)\s*,').firstMatch(typeName);
    return m?.group(1)?.trim();
  }

  /// True when this is a nullable NitroBridge primitive that crosses the C/JNI
  /// boundary as a NitroOpt* struct (ByteArray in Kotlin, uint8_t* in C).
  ///
  /// Covers: int?, uint64?, double?, bool?, DateTime?.
  /// Use this instead of ad-hoc `['int', 'double', ...].contains(baseName)`
  /// checks in emitters — the authoritative list lives here so adding a new
  /// numeric type (e.g. float32?) requires one change, not eight.
  ///
  /// NOTE: does not cover `isOptional=true` params whose type name lacks `?`.
  /// Emitters that also handle [BridgeParam.isOptional] should check
  /// `p.type.isNullableNitroPrim || (p.isOptional && BridgeType.nitroPrimBases.contains(p.type.baseName))`.
  static const nitroPrimBases = {'int', 'uint64', 'double', 'bool', 'DateTime'};
  bool get isNullableNitroPrim => name.endsWith('?') && nitroPrimBases.contains(baseName);

  /// Discriminated kind — use in switch instead of chained boolean checks.
  ///
  /// Derived purely from the existing flag fields so no existing code breaks.
  /// Enum/struct membership must be checked by the caller against the spec's
  /// name sets (BridgeType itself has no access to the spec).
  /// For enum/struct disambiguation, see [KotlinTypeMapper.type] and [SwiftTypeMapper.swiftType].
  BridgeTypeKind get kind {
    if (isAnyNativeObject) return BridgeTypeKind.anyNativeObject;
    if (isNativeHandle) return BridgeTypeKind.nativeHandle;
    if (isPointer) return BridgeTypeKind.pointer;
    if (isFunction) return BridgeTypeKind.function_;
    if (isStream) return BridgeTypeKind.stream;
    if (isFuture) return BridgeTypeKind.future;
    if (isAnyMap) return BridgeTypeKind.anyMap;
    if (isMap) return BridgeTypeKind.map;
    if (isTuple) return BridgeTypeKind.tuple;
    if (isRecord) {
      if (isEnumList) return BridgeTypeKind.enumList;
      if (isVariantList) return BridgeTypeKind.variantList;
      if (recordListItemType != null) {
        return recordListItemIsPrimitive ? BridgeTypeKind.primitiveList : BridgeTypeKind.recordList;
      }
      return BridgeTypeKind.record;
    }
    if (isTypedData) return BridgeTypeKind.typedData;
    return BridgeTypeKind.primitive; // int, double, bool, String, void — NOT enum/struct
  }

  /// Like [kind] but resolves `primitive` into [BridgeTypeKind.enumValue] or
  /// [BridgeTypeKind.struct_] when the type name is registered in [spec].
  ///
  /// Requires a [BridgeSpec] because enum/struct membership is a spec-level
  /// concept — the type name alone is ambiguous (could be an external class).
  BridgeTypeKind resolvedKind(BridgeSpec spec) {
    final k = kind;
    if (k != BridgeTypeKind.primitive) return k;
    final bare = name.endsWith('?') ? name.substring(0, name.length - 1) : name;
    if (spec.isEnumName(bare)) return BridgeTypeKind.enumValue;
    if (spec.isStructName(bare)) return BridgeTypeKind.struct_;
    if (spec.isVariantName(bare)) return BridgeTypeKind.variant;
    if (spec.isCustomTypeName(bare)) return BridgeTypeKind.customType;
    return BridgeTypeKind.primitive;
  }

  /// True for a named @HybridRecord type — excludes `Map<String, V>` and
  /// NitroAnyMap, which also carry `isRecord` for their framed wire but have
  /// their own codecs and must not use record-class JNI caches.
  bool get isPlainRecord => isRecord && !isMap && !isAnyMap;

  /// True when the type is a Dart TypedData (Uint8List, Float32List, etc.)
  bool get isTypedData =>
      name.startsWith('Uint8List') ||
      name.startsWith('Int8List') ||
      name.startsWith('Int16List') ||
      name.startsWith('Int32List') ||
      name.startsWith('Uint16List') ||
      name.startsWith('Uint32List') ||
      name.startsWith('Float32List') ||
      name.startsWith('Float64List') ||
      name.startsWith('Int64List') ||
      name.startsWith('Uint64List');

  /// True when this type is a function type (callback).
  /// E.g., `void Function(TorchState)` or `Future<void> Function(int)`.
  final bool isFunction;

  /// Return type name for function types (null if not a function).
  final String? functionReturnType;

  /// Parameter types for function types (empty list if not a function).
  final List<BridgeType> functionParams;

  /// True when this type is `NativeHandle<T>` — a raw opaque pointer that
  /// crosses the bridge with zero codec overhead.
  final bool isNativeHandle;

  /// The type parameter T in `NativeHandle<T>` (e.g. 'Void', 'CameraFrame').
  /// Used for documentation only; the wire format is always `void*` / `Long`.
  final String? nativeHandleTypeParam;

  /// True when this type is `AnyNativeObject` — an opaque `int64_t` instance ID
  /// referencing any registered native implementation. RN Nitro equivalent:
  /// `AnyHybridObject`. Wire: same as `int64_t`; nullable uses `-1` as null sentinel.
  final bool isAnyNativeObject;

  BridgeType({
    required this.name,
    this.isNullable = false,
    this.isFuture = false,
    this.isStream = false,
    this.isRecord = false,
    this.isPointer = false,
    this.pointerInnerType,
    this.recordListItemType,
    this.recordListItemIsPrimitive = false,
    this.isEnumList = false,
    this.isVariantList = false,
    this.recordListItemIsNullable = false,
    this.isMap = false,
    this.isAnyMap = false,
    this.isTuple = false,
    this.isFunction = false,
    this.functionReturnType,
    this.functionParams = const [],
    this.isNativeHandle = false,
    this.nativeHandleTypeParam,
    this.isAnyNativeObject = false,
  });

  /// This type without its nullability: `Map<String, int>?` → `Map<String, int>`.
  BridgeType get nonNullable => BridgeType(
    name: name.endsWith('?') ? name.substring(0, name.length - 1) : name,
    isFuture: isFuture,
    isStream: isStream,
    isRecord: isRecord,
    isPointer: isPointer,
    pointerInnerType: pointerInnerType,
    recordListItemType: recordListItemType,
    recordListItemIsPrimitive: recordListItemIsPrimitive,
    isEnumList: isEnumList,
    isVariantList: isVariantList,
    recordListItemIsNullable: recordListItemIsNullable,
    isMap: isMap,
    isAnyMap: isAnyMap,
    isTuple: isTuple,
    isFunction: isFunction,
    functionReturnType: functionReturnType,
    functionParams: functionParams,
    isNativeHandle: isNativeHandle,
    nativeHandleTypeParam: nativeHandleTypeParam,
    isAnyNativeObject: isAnyNativeObject,
  );
}

/// A user-defined type registered with [@NitroCustomType] and encoded via a
/// [NitroFfiCodec] subclass. The generator emits `const [codecClass]().encode()`
/// / `.decode()` on the Dart side; native sides see raw `ByteArray` /
/// `UnsafePointer<UInt8>?` / `uint8_t*`.
class BridgeCustomType {
  /// Dart type name as it appears in the spec file (e.g. `'Color'`).
  final String name;

  /// Name of the [NitroFfiCodec] subclass (e.g. `'ColorCodec'`).
  final String codecClass;

  /// Byte length of the encoded representation — must equal `codec.encodedSize`.
  final int encodedSize;

  /// True when this type was imported from another `.native.dart` file.
  final bool isImported;

  const BridgeCustomType({
    required this.name,
    required this.codecClass,
    required this.encodedSize,
    this.isImported = false,
  });
}

class BridgeStruct {
  final String name;
  final bool packed;
  final List<BridgeField> fields;

  /// True when this struct is defined in another `.native.dart` file.
  /// Generators skip re-declaring it — it appears in the other file's bridge.
  final bool isImported;

  BridgeStruct({
    required this.name,
    required this.packed,
    required this.fields,
    this.isImported = false,
  });
}

class BridgeField {
  final String name;
  final BridgeType type;
  final bool zeroCopy;

  /// True when the matching primary-constructor parameter is a **named**
  /// parameter (`{required this.x}` / `{this.x = val}`).
  /// False for positional parameters (`this.x` / `[this.x = val]`).
  ///
  /// Defaults to `true` so manually constructed specs (and all pre-existing
  /// test helpers) keep the named-arg style without any code changes.
  final bool isNamed;

  /// True when the parameter is required — either a positional required param
  /// or a named param with the `required` keyword.
  ///
  /// False for optional parameters (positional `[this.x]` or named `{this.x = val}`).
  final bool isRequired;

  BridgeField({
    required this.name,
    required this.type,
    this.zeroCopy = false,
    this.isNamed = true,
    this.isRequired = true,
  });
}

class BridgeEnum {
  final String name;
  final int startValue;
  final List<String> values;

  /// Optional explicit native integer values for each enum case.
  /// When set, `rawValues[i]` is the wire value for `values[i]` — allows
  /// non-contiguous mappings (e.g. OS enums with gaps like 0, 50, 100).
  /// When null, values are contiguous starting at [startValue].
  final List<int>? rawValues;

  /// True when this enum is defined in another `.native.dart` file and imported
  /// into the current module. Generators use [localEnums] to skip re-declaring
  /// imported types — they already appear in the other file's bridge output.
  final bool isImported;

  BridgeEnum({
    required this.name,
    required this.startValue,
    required this.values,
    this.rawValues,
    this.isImported = false,
  }) : assert(rawValues == null || rawValues.length == values.length, 'rawValues.length must equal values.length');

  /// Returns the native integer value for the enum case at [index].
  int nativeValueAt(int index) {
    if (rawValues != null) return rawValues![index];
    return startValue + index;
  }
}

class BridgeFunction {
  final String dartName;
  final String cSymbol;
  final bool isAsync;

  /// True when the method is annotated with @NitroNativeAsync.
  ///
  /// Mutually exclusive with [isAsync]: the native side posts the result
  /// directly via Dart_PostCObject_DL — no Dart isolate is ever spawned.
  final bool isNativeAsync;

  final BridgeType returnType;
  final List<BridgeParam> params;

  /// True when the method is annotated with @ZeroCopy and returns TypedData.
  ///
  /// The generated bridge returns a native-backed typed-list view instead of
  /// copying the native buffer into a new Dart list.
  final bool zeroCopyReturn;

  /// 1-based line number of this function in the source .native.dart file.
  /// Populated by the spec extractor; null when constructed manually.
  final int? lineNumber;

  /// True when the function is annotated with @NitroOwned.
  ///
  /// Only valid when [returnType.isNativeHandle] is true. The generator
  /// emits a `NativeFinalizer` that calls `${cSymbol}_release(void*)` when
  /// the returned [NativeHandle] is garbage-collected.
  final bool isOwned;

  /// Hot path (`@nitroFast`, or the legacy `...Fast` name suffix): leaf
  /// binding + bare body, no error-slot check. Sync methods only.
  final bool isFast;

  /// `@nitroFast` on a `@nitroNativeAsync` method: the Dart signature stays
  /// `Future<T>` but the bridge call is synchronous — no port, no post, no
  /// isolate wake; the native implementation is a plain sync function and the
  /// future is completed inline. Native emitters see an ordinary sync method.
  final bool inlineFuture;

  /// The spec declares `FutureOr<T>` instead of `Future<T>`: an inline
  /// ([inlineFuture]) method returns the value itself, a dispatched / native
  /// async method returns the bridge future as is — no `async` wrapper, no
  /// extra microtask. A disposed call then throws synchronously.
  final bool returnsFutureOr;

  /// Custom C release symbol from `@NitroOwned(release: 'wgpuBufferRelease')`.
  /// The `${cSymbol}_release` thunk calls this instead of `free()` — for
  /// handles owned by a native library rather than malloc'd by the impl.
  /// null = release with `free()`. Only meaningful when [isOwned] is true.
  final String? releaseSymbol;

  /// True when annotated with `@mainThread` — the Kotlin/Swift impl call is
  /// dispatched on the platform main/UI thread (re-entrancy safe). No effect
  /// on desktop C++ impls (validator warns).
  final bool mainThread;

  /// Optional timeout in milliseconds from @NitroAsync(timeout: N).
  /// When non-null, the Kotlin/Swift generator wraps the async call in a
  /// timeout block that throws after [asyncTimeout] ms.
  /// Only meaningful when [isAsync] is true.
  final int? asyncTimeout;

  /// True when the method is annotated with `@NitroResult()`.
  ///
  /// The native implementation can write either a success payload or an error
  /// string. The Dart return type is wrapped in [NitroResultValue<T>] — either
  /// [NitroOk<T>] (success) or [NitroErr] (native-side failure).
  ///
  /// Wire format: `[1B tag: 0=ok, 1=err][payload]`
  final bool isResult;

  /// For a `@NitroResult` method: its ok value described as a record field
  /// named `value`, classified as the extractor classifies record fields.
  /// See [BridgeSpec.resultWrapper].
  final BridgeRecordField? resultField;

  /// Declared as a getter (`T get x`) rather than a method. Getters carrying a
  /// method annotation take the method path so every annotation works on them,
  /// but every emitter renders them in property form: Dart `get x`, Swift
  /// `var x`, Kotlin `val x`, C++ `get_x()`.
  final bool isGetter;

  /// Fire-and-forget (issue #58): the method is `@nitroNativeAsync` and its
  /// DECLARED return type is bare `void` (not `Future<void>`). Set by the
  /// extractor from the declared type, since `Future<void>` is unwrapped to
  /// `void` and would otherwise be indistinguishable. See [BridgeSpec.fireAndForget].
  final bool isFireAndForget;

  /// Dart member declaration after the return type: `get x` or `x(params)`.
  String dartMember(String params) => isGetter ? 'get $dartName' : '$dartName($params)';

  /// C++ member name: getters keep the property shape (`get_x`).
  String get cppName => isGetter ? 'get_$dartName' : dartName;

  BridgeFunction({
    required this.dartName,
    required this.cSymbol,
    required this.isAsync,
    this.isNativeAsync = false,
    this.isFireAndForget = false,
    required this.returnType,
    required this.params,
    this.zeroCopyReturn = false,
    this.lineNumber,
    this.isOwned = false,
    this.isFast = false,
    this.inlineFuture = false,
    this.returnsFutureOr = false,
    this.releaseSymbol,
    this.mainThread = false,
    this.asyncTimeout,
    this.isResult = false,
    this.resultField,
    this.isGetter = false,
  });
}

// ── @NitroResult carriers ───────────────────────────────────────────────────

/// How the ok value of a `@NitroResult` method crosses the bridge.
///
/// Wire: `[1B tag][record block]`, tag 0 = ok, 1 = error (the block is the
/// message), 2 = ok and the value is null ([BlockCarrier] only).
sealed class ResultCarrier {
  const ResultCarrier();
}

/// A non-null int, double, bool, String or enum: the value alone in the block.
final class ScalarCarrier extends ResultCarrier {
  const ScalarCarrier(this.kind);
  final ScalarKind kind;
}

enum ScalarKind { int64, float64, boolean, string, enumValue }

/// A `@HybridRecord`, a tuple or a non-null `@NitroVariant`: its own block.
final class RecordCarrier extends ResultCarrier {
  const RecordCarrier();
}

/// A value sent as a hidden one-field record (see [BridgeSpec.resultWrapper]).
final class WrappedCarrier extends ResultCarrier {
  const WrappedCarrier(this.wrapper, {this.wire = WrappedWire.asIs});
  final BridgeRecordType wrapper;
  final WrappedWire wire;
}

/// What a [WrappedCarrier]'s field holds on the wire.
enum WrappedWire {
  /// The value's own record-field encoding.
  asIs,

  /// A `DateTime` as int64 milliseconds since the epoch.
  dateTime,

  /// A `uint64` as the int64 with the same bits.
  uint64,
}

/// A `@NitroCustomType` value. The payload is a framed blob
/// `[4B len][codec bytes]`; Dart reads the blob with the byte codec. Tag 2
/// marks a null nullable custom value.
final class CustomCarrier extends ResultCarrier {
  const CustomCarrier({required this.isNullable});
  final bool isNullable;
}

/// A value whose ordinary return is already a self-describing
/// `[4B len][payload]` block; it goes out behind the tag as it is.
final class BlockCarrier extends ResultCarrier {
  const BlockCarrier(this.kind, {required this.isNullable});
  final BlockKind kind;

  /// A null value is sent as tag 2.
  final bool isNullable;
}

enum BlockKind { map, anyMap, variantList, variant }

/// No backend can carry the value: the validator rejects it (E015).
final class NoCarrier extends ResultCarrier {
  const NoCarrier();
}

class BridgeParam {
  final String name;
  final BridgeType type;
  final bool zeroCopy;

  /// True when the parameter is a named parameter (`{...}`).
  final bool isNamed;

  /// True when the named parameter is optional (no `required` keyword).
  /// Always false for positional parameters.
  final bool isOptional;

  /// The default value literal to emit verbatim in the generated Dart signature,
  /// e.g. `'5'`, `'true'`, `'Quality.normal'`, `'PrintSettings()'`.
  /// When set, the generator emits `{Type name = defaultLiteral}`.
  /// When null on a non-nullable named param, the generated `{Type name}` is
  /// invalid Dart (Bug 5.1). Use nullable types (`int?`) as the workaround.
  final String? defaultLiteral;

  BridgeParam({
    required this.name,
    required this.type,
    this.zeroCopy = false,
    this.isNamed = false,
    this.isOptional = false,
    this.defaultLiteral,
  });
}

/// A top-level `@NitroEntryPoint` function. Any nitro-supported parameter
/// types (positional, optional, named) and any supported return type,
/// optionally wrapped in `Future`/`FutureOr`; `void` allowed.
class BridgeEntryPoint {
  const BridgeEntryPoint({required this.name, required this.params, required this.returnType, required this.isAsync, this.isStream = false});

  final String name;
  final List<BridgeParam> params;

  /// The unwrapped result type (`Future<T>` / `Stream<T>` → `T`); `void` for none.
  final BridgeType returnType;
  final bool isAsync;

  /// `Stream<T>` entry: items are streamed back until done; [returnType] is T.
  final bool isStream;

  bool get returnsVoid => !isStream && returnType.name == 'void';

  /// Name of the generated `@pragma('vm:entry-point')` wrapper native starts at.
  String get wrapperName => 'nitroEntry_$name';

  /// Name of the generated typed API: `runSyncInboxInBackground(...)`.
  String get runnerName => 'run${name[0].toUpperCase()}${name.substring(1)}InBackground';
}

class BridgeStream {
  final String dartName;
  final String registerSymbol;
  final String releaseSymbol;
  final BridgeType itemType;
  final Backpressure backpressure;

  /// Max items per batch when [backpressure] == [Backpressure.batch].
  final int batchMaxSize;
  // true when declared as a method (`Stream<T> name()`), false for a getter.
  final bool isMethodStyle;

  /// True when the stream was explicitly annotated with @NitroStream.
  /// False means default backpressure (dropLatest) was used silently.
  final bool isAnnotated;

  bool get isBatch => backpressure == Backpressure.batch;
  bool get isBufferDrop => backpressure == Backpressure.bufferDrop;
  bool get isBlock => backpressure == Backpressure.block;

  BridgeStream({
    required this.dartName,
    required this.registerSymbol,
    required this.releaseSymbol,
    required this.itemType,
    required this.backpressure,
    this.batchMaxSize = 64,
    this.isMethodStyle = false,
    this.isAnnotated = true,
  });
}

class BridgeProperty {
  final String dartName;
  final BridgeType type;
  final String? getSymbol;
  final String? setSymbol;
  final bool hasGetter;
  final bool hasSetter;

  /// Per-accessor `@nitroFast` / `@mainThread` on a read/write property (a
  /// read-only annotated getter takes the method path instead, see
  /// [BridgeFunction.isGetter]).
  final bool getFast;
  final bool setFast;
  final bool getMainThread;
  final bool setMainThread;

  BridgeProperty({
    required this.dartName,
    required this.type,
    this.getSymbol,
    this.setSymbol,
    this.hasGetter = true,
    this.hasSetter = false,
    this.getFast = false,
    this.setFast = false,
    this.getMainThread = false,
    this.setMainThread = false,
  });
}

// ── @HybridRecord support ─────────────────────────────────────────────────────

/// Describes how a field of a @HybridRecord class maps to/from JSON.
enum RecordFieldKind {
  primitive, // int, double, bool, String (and nullable variants)
  enumValue, // @HybridEnum serialized as its native int value
  recordObject, // another @HybridRecord type
  listPrimitive, // List<primitive>
  listEnumValue, // List<@HybridEnum>
  listRecordObject, // List<@HybridRecord type>
  typedData, // Uint8List, Int8List, Int16List, Int32List, Int64List, Float32List, Float64List
  // Wire: [4B element_count][element_bytes] — same as writeBlob/readBlob
  struct, // @HybridStruct embedded inline — each field written as primitives
  map, // Map<K,V>, encoded as a framed blob (`whitelist` keys and value codec)
  listMap, // List<Map<K,V>>, each map framed as a blob
  customType, // @NitroCustomType, encoded through its byte codec as a blob
  variant, // @NitroVariant, encoded through its generated variant codec as a blob
}

class BridgeRecordField {
  final String name;

  /// Full Dart type string, e.g. "String?", "`List<Resolution>`", "int".
  final String dartType;

  final RecordFieldKind kind;

  /// For listPrimitive / listRecordObject: the T in `List<T>`.
  final String? itemTypeName;

  final bool isNullable;

  BridgeRecordField({
    required this.name,
    required this.dartType,
    required this.kind,
    this.itemTypeName,
    this.isNullable = false,
  });
}

/// Metadata for a @HybridRecord annotated class, used to generate
/// fromJson / toJson extensions in the .g.dart part file.
class BridgeRecordType {
  final String name;
  final List<BridgeRecordField> fields;

  /// True when this record type is defined in another `.native.dart` file.
  /// Generators skip re-declaring it — it appears in the other file's bridge.
  final bool isImported;

  /// True when this is a `@NitroTuple` positional record typedef.
  /// Fields are named `field0`, `field1`, ... (positional, not semantic).
  /// Dart encode/decode uses standalone free functions (not extension methods)
  /// since Dart typedefs cannot have extension methods.
  final bool isTuple;

  BridgeRecordType({required this.name, required this.fields, this.isImported = false, this.isTuple = false});
}

// ── @NitroVariant ─────────────────────────────────────────────────────────────

/// One concrete case of a [@NitroVariant] sealed class.
///
/// [name] is the Dart class name (e.g. `FilterAccepted`).
/// [label] is the camelCase case identifier for Kotlin `sealed class` /
///   Swift `enum` (e.g. `accepted`).
/// [fields] are the fields of the case class — empty for unit cases.
class BridgeVariantCase {
  final String name;
  final String label;
  final List<BridgeRecordField> fields;

  BridgeVariantCase({required this.name, required this.label, required this.fields});

  bool get isUnit => fields.isEmpty;
}

/// IR model for a `@NitroVariant`-annotated sealed class.
///
/// Wire format: `[1B tag 0..N] [optional payload — record codec]`
/// The case at index 0 has tag 0, index 1 has tag 1, etc.
class BridgeVariant {
  final String name;
  final List<BridgeVariantCase> cases;
  final bool isImported;

  BridgeVariant({required this.name, required this.cases, this.isImported = false});

  List<BridgeVariant> get localVariants => isImported ? [] : [this];
}

/// The type name with its nullability marker removed.
///
/// Strips only a TRAILING `?`. `replaceFirst('?', '')` — the idiom this
/// replaces — removes the FIRST one, which for a generic is the INNER type's:
/// `Map<String, int?>` became `Map<String, int>`, silently dropping the value's
/// nullability. That shipped as a real bug on the Kotlin and web backends.
/// Splits a type-argument or parameter list on its top-level commas:
/// `Map<String, int>, void Function(int, int), T` → three entries.
List<String> splitTopLevelTypeArgs(String s) {
  final out = <String>[];
  var depth = 0, start = 0;
  for (var i = 0; i < s.length; i++) {
    switch (s[i]) {
      case '<' || '(':
        depth++;
      case '>' || ')':
        depth--;
      case ',' when depth == 0:
        out.add(s.substring(start, i).trim());
        start = i + 1;
    }
  }
  final last = s.substring(start).trim();
  if (last.isNotEmpty) out.add(last);
  return out;
}

String bareTypeName(String typeName) => typeName.endsWith('?') ? typeName.substring(0, typeName.length - 1) : typeName;

extension GetterCalls on BridgeSpec {
  /// Getters on the method path ([BridgeFunction.isGetter]) take no arguments,
  /// so every emitter's inline `impl.x()` / `_impl->x(` call is rewritten here,
  /// once per generated file, into the property form the native side declares:
  /// `impl.x` (Swift/Kotlin) and `_impl->get_x(` (C++).
  String renderGetterCalls(String code) {
    for (final f in functions) {
      if (!f.isGetter) continue;
      final n = f.dartName;
      code = code.replaceAll('_impl->$n(', '_impl->get_$n(').replaceAll('impl.$n()', 'impl.$n').replaceAll('impl?.$n()', 'impl?.$n');
    }
    return code;
  }
}

/// An imported `.native.dart` library ([uri] as resolved, e.g.
/// `package:pkg/src/shared.native.dart`).
typedef ImportedSpec = ({String uri, String lib, bool isTypeOnly, bool targetsWeb});

extension ImportedSpecImports on ImportedSpec {
  /// Its dart:ffi library when it uses the web-split layout (a type-only file
  /// imported by a web module always does), else null — the part has it all.
  String? ffiLibraryUriFor(BridgeSpec importer) => isTypeOnly && importer.targetsWeb || targetsWeb ? uri.replaceFirstMapped(RegExp(r'([^/]+)\.native\.dart$'), (m) => 'generated/native/${m[1]}.ffi.g.dart') : null;
}
