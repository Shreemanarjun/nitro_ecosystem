import '../../../../bridge_spec.dart';
import '../../../../map_wire.dart';
import '../../../type_mapper.dart';

/// Type mapping for Kotlin code generation.
///
/// Constructed once per [BridgeSpec] so enum/struct/record name sets
/// are computed once and reused across all emitters rather than being
/// threaded as parameters through every static call.
///
/// Implements [TypeMapper] so it can be injected into any generator
/// that accepts a generic `TypeMapper`.
class KotlinTypeMapper implements TypeMapper {
  /// Imported type → the lib of the `.native.dart` declaring it; set per
  /// [KotlinGenerator.generate] call (generation is synchronous).
  static Map<String, String> importedTypeLibs = const {};

  /// The `RecordReader` / `RecordWriter` class a variant's codec takes: each
  /// Kotlin package declares its own, so an imported variant needs its owner
  /// package's class (fully qualified), a local one the unqualified name.
  static String codec(String? typeName, String cls) {
    final lib = typeName == null ? null : importedTypeLibs[bareTypeName(typeName)];
    return lib == null ? cls : 'nitro.${lib}_module.$cls';
  }

  final Set<String> enumNames;
  final Set<String> structNames;
  final Set<String> recordNames;
  final Set<String> variantNames;
  final Set<String> customTypeNames;
  final List<BridgeStruct> structs;

  /// Structs a callback may return: they come back as bytes, like a record
  /// (see [BridgeSpec.isFlatStruct]).
  final Set<String> flatStructNames;

  KotlinTypeMapper({
    required this.enumNames,
    required this.structNames,
    required this.recordNames,
    required this.variantNames,
    required this.structs,
    this.customTypeNames = const {},
    this.flatStructNames = const {},
  });

  factory KotlinTypeMapper.fromSpec(BridgeSpec spec) => KotlinTypeMapper(
    enumNames: spec.enums.map((e) => e.name).toSet(),
    structNames: spec.structs.map((s) => s.name).toSet(),
    recordNames: spec.recordTypes.map((r) => r.name).toSet(),
    variantNames: spec.variants.map((v) => v.name).toSet(),
    customTypeNames: spec.customTypes.map((c) => c.name).toSet(),
    structs: spec.structs,
    flatStructNames: {
      for (final s in spec.structs)
        if (spec.isFlatStruct(s.name)) s.name,
    },
  );

  // ── Core type → Kotlin string ───────────────────────────────────────────────

  /// Maps a Dart type name to its Kotlin equivalent.
  ///
  /// Handles primitives, TypedData, function types, enums, structs, and records.
  /// Returns `'Any?'` for unrecognised types.
  String type(String t, {BridgeType? bridgeType}) {
    if (bridgeType?.isNativeHandle == true) return 'Long';
    if (bridgeType?.isAnyNativeObject == true) return 'Long';
    // Matches retType()'s isAnyMap case — without this, a NitroAnyMap
    // *parameter* fell through to the generic 'Any?' default (asymmetric
    // with the return type, which was already 'Map<String, Any?>').
    if (bridgeType?.isAnyMap == true) return 'Map<String, Any?>';
    // Strip only a TRAILING '?': replaceFirst would eat the inner one in
    // 'Map<String, int?>' and silently make the value non-nullable.
    final name = t.endsWith('?') ? t.substring(0, t.length - 1) : t;

    if (bridgeType != null && bridgeType.isFunction) {
      final returnType = bridgeType.functionReturnType ?? 'void';
      final params = bridgeType.functionParams;
      final paramList = params
          .asMap()
          .entries
          .map((e) {
            final cb = e.value;
            final base = bareTypeName(cb.name);
            final nullable = cb.name.endsWith('?');
            if (nullable && base == 'DateTime') return 'p${e.key}: Long?';
            return 'p${e.key}: ${type(cb.name)}';
          })
          .join(', ');
      final nullableDateTimeRet = returnType.endsWith('?') && bareTypeName(returnType) == 'DateTime';
      return '($paramList) -> ${type(returnType)}${nullableDateTimeRet ? '?' : ''}';
    }

    switch (name) {
      case 'int':
        return 'Long';
      case 'uint64':
        // JVM has no unsigned 64-bit primitive; Long holds the same bits.
        return 'Long';
      case 'DateTime':
        return 'Long';
      case 'double':
        return 'Double';
      case 'bool':
        return 'Boolean';
      case 'String':
        return 'String';
      case 'void':
        return 'Unit';
      case 'int8':
        return 'Byte';
      case 'int16':
        return 'Short';
      case 'int32':
        return 'Int';
      case 'uint8':
        return 'Byte'; // unsigned bits preserved in signed Byte
      case 'uint16':
        return 'Short'; // unsigned bits preserved in signed Short
      case 'uint32':
        return 'Int'; // unsigned bits preserved in signed Int
      case 'float':
        return 'Float';
      case 'intptr':
        return 'Long';
      case 'size':
        return 'Long';
      case 'Uint8List':
      case 'Int8List':
        return 'ByteArray';
      case 'Int16List':
      case 'Uint16List':
        return 'ShortArray';
      case 'Int32List':
      case 'Uint32List':
        return 'IntArray';
      case 'Float32List':
        return 'FloatArray';
      case 'Float64List':
        return 'DoubleArray';
      case 'Int64List':
      case 'Uint64List':
        return 'LongArray';
    }
    if (enumNames.contains(name)) return name;
    if (structNames.contains(name)) return name;
    if (recordNames.contains(name)) return name;
    if (variantNames.contains(name)) return name;
    if (customTypeNames.contains(name)) return 'ByteArray';
    // Typed generic collections — parse value/item type for type-safe Kotlin interfaces.
    if (name.startsWith('List<') && name.endsWith('>')) {
      final inner = name.substring(5, name.length - 1).trim();
      return 'List<${type(inner)}>';
    }
    if (name.startsWith('Map<') && name.endsWith('>')) {
      final valueType = stringMapValueType(name);
      if (valueType != null) {
        // type() strips nullability; a nullable VALUE must keep it (tag 0).
        if (valueType.endsWith('?')) {
          return 'Map<String, ${type(valueType.substring(0, valueType.length - 1))}?>';
        }
        return 'Map<String, ${type(valueType)}>';
      }
    }
    return 'Any?';
  }

  // ── Return types ────────────────────────────────────────────────────────────

  /// Return type for use in the **interface** declaration.
  ///
  /// `List<@HybridRecord>` → `List<T>`, `List<primitive>` → `List<KotlinType>`,
  /// `@HybridRecord` → class name, nullable primitives → nullable Kotlin types.
  String retType(BridgeType t) {
    if (t.isNativeHandle) return 'Long';
    if (t.isAnyNativeObject) {
      return t.isNullable ? 'Long?' : 'Long';
    }
    final bareCustom = bareTypeName(t.name);
    if (customTypeNames.contains(bareCustom)) {
      return t.isNullable ? 'ByteArray?' : 'ByteArray';
    }
    if (t.isAnyMap) return t.name.endsWith('?') ? 'Map<String, Any?>?' : 'Map<String, Any?>';
    if (t.isRecord && !t.isMap) {
      if (t.recordListItemType != null && !t.recordListItemIsPrimitive) {
        final nullSuffix = t.recordListItemIsNullable ? '?' : '';
        return 'List<${t.recordListItemType}$nullSuffix>';
      }
      if (t.recordListItemType != null && t.recordListItemIsPrimitive) {
        return 'List<${type(t.recordListItemType!)}>';
      }
      return t.name;
    }
    final base = type(t.name);
    final isNullable = t.name.endsWith('?');
    final baseName = bareTypeName(t.name);
    if (isNullable && baseName == 'bool') return 'Boolean?';
    if (isNullable && baseName == 'int') return 'Long?';
    if (isNullable && baseName == 'uint64') return 'Long?';
    if (isNullable && baseName == 'double') return 'Double?';
    if (isNullable && baseName == 'DateTime') return 'Long?';
    if (isNullable && !base.endsWith('?')) return '$base?';
    return base;
  }

  /// Return type for a function, accounting for `@zeroCopy` TypedData.
  String functionRetType(BridgeFunction func) {
    if (func.zeroCopyReturn && func.returnType.isTypedData) return 'java.nio.ByteBuffer';
    return retType(func.returnType);
  }

  // ── Parameter types ─────────────────────────────────────────────────────────

  /// Parameter type for the **interface** declaration (preserves nullability,
  /// uses `java.nio.ByteBuffer` for zero-copy TypedData params).
  String paramType(BridgeParam p) {
    final isNullable = p.type.name.endsWith('?') || p.isOptional;
    if (p.zeroCopy && p.type.isTypedData) {
      return isNullable ? 'java.nio.ByteBuffer?' : 'java.nio.ByteBuffer';
    }
    final base = type(p.type.name, bridgeType: p.type);
    return isNullable && !base.endsWith('?') ? '$base?' : base;
  }

  /// Parameter type for the **`_call` JNI bridge method**.
  ///
  /// JNI calls from C++ use primitive descriptors (`J`, `Z`, `D`).
  /// Kotlin nullable wrappers (`Long?`, `Boolean?`) have boxed descriptors
  /// (`Ljava/lang/Long;`) that don't match — causing `NoSuchMethodError`.
  /// For `int?`, `bool?`, `double?` we use the non-nullable primitive type;
  /// Kotlin promotes it automatically when forwarding to the interface.
  String bridgeParamType(BridgeParam p) {
    if (p.type.isFunction) return 'Long';
    if (p.type.isAnyNativeObject) {
      return p.type.isNullable ? 'Long' : 'Long';
    }
    final bareCustom = bareTypeName(p.type.name);
    if (customTypeNames.contains(bareCustom)) return 'ByteArray';
    // A null map arrives as a null ByteArray.
    if (p.type.isAnyMap || p.type.isMap) return p.type.name.endsWith('?') || p.isOptional ? 'ByteArray?' : 'ByteArray';
    final isNullableRecord = p.type.isRecord && (p.type.isNullable || p.type.name.endsWith('?'));
    if (p.type.isRecord) return isNullableRecord ? 'ByteArray?' : 'ByteArray';
    // @NitroVariant params arrive as ByteArray [4B len][1B tag][fields]
    if (variantNames.contains(bareTypeName(p.type.name))) return 'ByteArray';

    final isNullable = p.type.name.endsWith('?') || p.isOptional;
    if (!isNullable) {
      final base = bareTypeName(p.type.name);
      if (enumNames.contains(base)) return 'Long';
      return paramType(p);
    }
    if (p.zeroCopy && p.type.isTypedData) return 'java.nio.ByteBuffer?';

    final baseName = bareTypeName(p.type.name);
    // Nullable primitives use NitroNullable ByteArray ([B) for JVM descriptor compatibility.
    // uint64? reuses NitroOptInt64 byte encoding (same 9-byte layout; bits preserved as Long).
    // Also covers isOptional=true params whose type name lacks '?' (same ByteArray encoding).
    if (p.type.isNullableNitroPrim || BridgeType.nitroPrimBases.contains(baseName)) return 'ByteArray';
    if (enumNames.contains(baseName)) return 'Long';
    final base = type(baseName, bridgeType: p.type);
    return base.endsWith('?') ? base : '$base?';
  }

  /// Property type for the interface, preserving nullability.
  String propertyType(String t) {
    final base = type(t);
    if (t.endsWith('?') && !base.endsWith('?')) return '$base?';
    return base;
  }

  // ── Callback helpers ────────────────────────────────────────────────────────

  /// JNI-compatible type for a callback parameter in an `_invoke_*` external method.
  ///
  /// All numeric/bool/enum values encode as `Long` to match the synchronous
  /// NativeCallable fast-path. Records encode as `ByteArray`.
  String callbackParamJni(BridgeType t) {
    final base = bareTypeName(t.name);
    switch (base) {
      case 'double':
        return 'Long'; // IEEE 754 bits via doubleToRawLongBits
      case 'bool':
        return 'Long'; // 1L (true) or 0L (false)
      case 'String':
        return 'String?';
      default:
        if (structNames.contains(base)) return base; // data class
        if (recordNames.contains(base)) return 'ByteArray'; // serialised record
        if (variantNames.contains(base)) return 'ByteArray'; // encoded variant bytes
        return 'Long'; // int, enum rawValue → Long
    }
  }

  /// Kotlin lambda expression that wraps a `Long` function pointer and calls
  /// the C function via a generated `_invoke_*` JNI external method.
  String callbackLambda(BridgeParam p) {
    final cbParams = p.type.functionParams;
    final nativeMethodName = '_invoke_${p.name}';

    // For nullable int/double/bool/DateTime, use nullable Kotlin types
    // (Long?, Double?, Boolean?); DateTime? still crosses JNI as Long.
    String lambdaParamType(BridgeType cbP) {
      final base = bareTypeName(cbP.name);
      final isNullable = cbP.name.endsWith('?');
      if (isNullable && (base == 'int' || base == 'double' || base == 'bool' || base == 'DateTime')) {
        return '${type(base)}?';
      }
      return type(cbP.name);
    }

    final lambdaParams = cbParams.asMap().entries.map((e) => 'p${e.key}: ${lambdaParamType(e.value)}').join(', ');

    final nativeArgs = <String>[p.name];
    for (var i = 0; i < cbParams.length; i++) {
      final cbP = cbParams[i];
      final base = bareTypeName(cbP.name);
      final isNullable = cbP.name.endsWith('?');
      final struct = structs.where((s) => s.name == base).firstOrNull;
      switch (base) {
        case _ when struct != null && isExpandableStruct(struct):
          for (final f in struct.fields) {
            final fBase = bareTypeName(f.type.name);
            if (fBase == 'double') {
              nativeArgs.add('java.lang.Double.doubleToRawLongBits(p$i.${f.name})');
            } else if (fBase == 'bool') {
              nativeArgs.add('if (p$i.${f.name}) 1L else 0L');
            } else {
              nativeArgs.add('p$i.${f.name}.toLong()');
            }
          }
        case _ when isNullable && base == 'int':
          // Nullable int: two-arg (isNull flag, value) to avoid Int64.min sentinel corruption.
          nativeArgs.add('if (p$i == null) 1L else 0L');
          nativeArgs.add('p$i ?: 0L');
        case _ when isNullable && base == 'double':
          nativeArgs.add('if (p$i == null) 1L else 0L');
          nativeArgs.add('if (p$i != null) java.lang.Double.doubleToRawLongBits(p$i) else 0L');
        case _ when isNullable && base == 'bool':
          nativeArgs.add('if (p$i == null) 1L else 0L');
          nativeArgs.add('if (p$i == true) 1L else 0L');
        case _ when isNullable && base == 'DateTime':
          // DateTime? uses the same two-arg (isNull, ms) JNI shape as int?.
          nativeArgs.add('if (p$i == null) 1L else 0L');
          nativeArgs.add('p$i ?: 0L');
        case 'bool':
          nativeArgs.add('if (p$i) 1L else 0L');
        case 'double':
          nativeArgs.add('java.lang.Double.doubleToRawLongBits(p$i)');
        case _ when enumNames.contains(base):
          nativeArgs.add('p$i.nativeValue');
        case _ when recordNames.contains(base):
          nativeArgs.add('p$i.encode()');
        case _ when variantNames.contains(base):
          nativeArgs.add('p$i.encode()');
        default:
          nativeArgs.add('p$i');
      }
    }

    final invocation = '$nativeMethodName(${nativeArgs.join(', ')})';
    final rawReturnType = p.type.functionReturnType ?? 'void';
    final returnType = bareTypeName(rawReturnType);
    final nullableReturn = rawReturnType.endsWith('?');
    final body = switch (returnType) {
      'void' => invocation,
      'bool' => nullableReturn ? 'run { val _r = $invocation; if (_r == -1L) null else _r != 0L }' : '$invocation != 0L',
      'double' => nullableReturn ? 'run { val _r = $invocation; if (_r == 0x7FF8000000000000L) null else java.lang.Double.longBitsToDouble(_r) }' : 'java.lang.Double.longBitsToDouble($invocation)',
      'String' => invocation,
      'DateTime' => nullableReturn ? 'run { val _r = $invocation; if (_r == Long.MIN_VALUE) null else _r }' : invocation,
      final t when enumNames.contains(t) => '$t.fromNative($invocation)',
      // @HybridRecord / flat @HybridStruct return: C JNI returns ByteArray with
      // [4B len][payload]; skip prefix and decode.
      final t when recordNames.contains(t) || flatStructNames.contains(t) =>
        'run { val _b = $invocation; val _bb = java.nio.ByteBuffer.wrap(_b).order(java.nio.ByteOrder.LITTLE_ENDIAN); _bb.getInt(); $t.decodeFrom(_bb) }',
      // @NitroVariant return: same wire format; decode via fromReader.
      final t when variantNames.contains(t) =>
        'run { val _b = $invocation; val _bb = java.nio.ByteBuffer.wrap(_b).order(java.nio.ByteOrder.LITTLE_ENDIAN); _bb.getInt(); $t.fromReader(${codec(t, 'RecordReader')}(_bb)) }',
      _ => invocation,
    };
    return '{ ${lambdaParams.isEmpty ? '' : '$lambdaParams -> '}$body }';
  }

  String callbackReturnJniType(String? dartType) {
    final base = bareTypeName((dartType ?? 'void'));
    if (base == 'void') return 'Unit';
    if (base == 'String') return 'String';
    // @HybridRecord / @NitroVariant: C JNI invoker returns jbyteArray (encoded bytes).
    if (recordNames.contains(base) || variantNames.contains(base) || flatStructNames.contains(base)) return 'ByteArray';
    return 'Long';
  }

  /// Returns `true` when all struct fields are numeric (int/double/bool),
  /// meaning the struct can be expanded to individual `Long` JNI params
  /// for the synchronous NativeCallable.listener fast-path.
  bool isExpandableStruct(BridgeStruct st) {
    const numeric = {'int', 'double', 'bool'};
    return st.fields.every((f) => numeric.contains(bareTypeName(f.type.name)) && !f.type.isTypedData);
  }

  /// Wraps [body] in a `runBlocking { kotlinx.coroutines.withTimeout(N) { ... } }` block when
  /// the function has an [BridgeFunction.asyncTimeout], otherwise just [body].
  ///
  /// `@mainThread` (issue #19) composes here for every coroutine-launched
  /// path (@nitroAsync executor, @nitroNativeAsync): the body hops to
  /// `Dispatchers.Main.immediate` — dispatched to the Android main looper
  /// from a background thread, executed inline when already on it.
  static String runBlockingCall(BridgeFunction func, String body) {
    var inner = body;
    if (func.mainThread) {
      inner = 'kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Main.immediate) { $inner }';
    }
    if (func.asyncTimeout != null) {
      return 'runBlocking { kotlinx.coroutines.withTimeout(${func.asyncTimeout}L) { $inner } }';
    }
    return 'runBlocking { $inner }';
  }

  /// The expression for a direct (sync-path) impl call.
  ///
  /// `@mainThread` (issue #19): hops to the Android main thread and blocks
  /// the calling (Dart/binder) thread until the body finishes. Re-entrancy
  /// safe — `Dispatchers.Main.immediate` runs the block inline when the
  /// caller is already the main thread, so there is no self-deadlock. On a
  /// sync method the block-until-main-runs cost is inherent; the annotation
  /// docs recommend pairing @mainThread with @nitroAsync/@nitroNativeAsync.
  static String syncImplCall(BridgeFunction func, String call) {
    if (!func.mainThread) return call;
    return 'runBlocking(kotlinx.coroutines.Dispatchers.Main.immediate) { $call }';
  }

  // ── TypeMapper interface ─────────────────────────────────────────────────────

  @override
  String forKotlin(BridgeType t, {bool forParam = false}) => forParam ? bridgeParamType(BridgeParam(name: '', type: t)) : type(t.name, bridgeType: t);

  @override
  String forSwift(BridgeType t, {bool forCDecl = false}) => throw UnimplementedError('KotlinTypeMapper does not map Swift types');

  @override
  String forDart(BridgeType t, {bool forNative = false}) => throw UnimplementedError('KotlinTypeMapper does not map Dart FFI types');

  @override
  String forC(BridgeType t) => throw UnimplementedError('KotlinTypeMapper does not map C types');
}
