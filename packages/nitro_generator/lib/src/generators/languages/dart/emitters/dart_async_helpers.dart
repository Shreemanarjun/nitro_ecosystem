part of '../dart_ffi_generator.dart';

void _emitNativeAsyncBody(
  CodeWriter writer,
  BridgeFunction func,
  BridgeSpec spec,
  String callArgs,
  bool needsArena,
) {
  final unpack = _nativeAsyncUnpack(func, spec);
  final openType = _nativeAsyncOpenType(func, spec);
  final drop = _nativeAsyncDrop(func, spec);
  // Fresh-per-call error slot — unlike sync's one instance-owned slot,
  // native-async calls aren't serialized (multiple can be in flight
  // concurrently on the same instance), so each call gets its own struct.
  // The unpack closure CHECKS the slot (freeing any strdup'd error strings)
  // before decoding the posted value; the slot STRUCT itself is freed by the
  // `cleanup` callback, which openNativeAsync runs on every terminal path
  // (success, native error, OR timeout — so a native side that never posts
  // can't leak the slot).
  final wrappedUnpack = '(raw) { NitroRuntime.throwIfOutParamError(_nitroErr, nativeFree: _nitroFree); return ($unpack)(raw); }';
  // @nitroAsync(timeout: N) — same Dart-side Future.timeout() as the isolate
  // pool path, now on the bridge-dispatched native-async future too (Kotlin
  // also keeps its own withTimeout inside runBlocking).
  final tox =
      func.asyncTimeout == null
          ? ''
          : ".timeout(const Duration(milliseconds: ${func.asyncTimeout!}), onTimeout: () => throw HybridException(name: 'NitroAsyncTimeout', message: '${func.dartName} timed out after ${func.asyncTimeout!}ms'))";

  if (needsArena) {
    writer.line('    final arena = Arena();');
    writer.line('    final _nitroErr = calloc<NitroErrorFfi>();');
    writer.line('    try {');
    // A bridge-dispatched @nitroAsync method is `async` (a disposed call
    // still fails its future, as on the pool); returning the future from
    // inside try/finally would trip unawaited_return_in_try_block, so await
    // it — the arena then outlives the call, which is harmless.
    writer.line('      return ${func.isAsync && !func.returnsFutureOr ? 'await ' : ''}NitroRuntime.openNativeAsync<$openType>(');
    writer.line('        call: (port) => _${func.dartName}Ptr($callArgs, _nitroErr, port),');
    writer.line('        unpack: $wrappedUnpack,');
    if (drop != null) writer.line('        onDrop: $drop,');
    writer.line('        cleanup: () => calloc.free(_nitroErr),');
    writer.line('        batch: _nitroBatch,');
    if (_takesCallback(func)) writer.line('        spin: false,');
    writer.line("        methodName: '${func.dartName}',");
    writer.line('      )$tox;');
    writer.line('    } finally {');
    writer.line('      arena.releaseAll();');
    writer.line('    }');
  } else {
    // [callArgs] is the emitter's single source of truth for argument
    // encoding (enums, AnyNativeObject, NativeHandle, callbacks, ...). It only
    // references `arena` when [needsArena] is true, so it is safe to reuse
    // verbatim here instead of re-deriving a lossy subset.
    writer.line('    final _nitroErr = calloc<NitroErrorFfi>();');
    writer.line('    return NitroRuntime.openNativeAsync<$openType>(');
    writer.line('      call: (port) => _${func.dartName}Ptr($callArgs, _nitroErr, port),');
    writer.line('      unpack: $wrappedUnpack,');
    if (drop != null) writer.line('      onDrop: $drop,');
    writer.line('      cleanup: () => calloc.free(_nitroErr),');
    writer.line('      batch: _nitroBatch,');
    if (_takesCallback(func)) writer.line('      spin: false,');
    writer.line("      methodName: '${func.dartName}',");
    writer.line('    )$tox;');
  }
}

/// A callback the native method invokes before it returns reaches Dart through
/// the event loop. The completion spin reads the result ahead of the event
/// loop, so the future would complete before that callback ran.
bool _takesCallback(BridgeFunction func) => func.params.any((p) => p.type.isFunction);

/// Late-completion drop hook for `@NitroNativeAsync`: when the caller times out
/// or forgets the future, a posted owned block is freed instead of leaking.
/// Returns null for scalar results that need no cleanup.
String? _nativeAsyncDrop(BridgeFunction func, BridgeSpec spec) {
  final rt = func.returnType.name;
  final rtBase = bareTypeName(rt);
  final isNullable = rt.endsWith('?');
  if (rt == 'void') return null;
  if (func.isResult) {
    return '(raw) { if (raw != null && raw != 0) _nitroFree(Pointer<Uint8>.fromAddress(raw as int)); }';
  }
  if (func.returnType.isTypedData && func.zeroCopyReturn) return null;
  if (func.returnType.isTypedData) {
    return '(raw) { if (raw is int && raw != 0) _nitroFree(Pointer<Uint8>.fromAddress(raw)); }';
  }
  if (isNullable && const {'int', 'uint64', 'double', 'bool', 'DateTime'}.contains(rtBase)) {
    return '(raw) { if (raw != null && raw != 0) _nitroFree(Pointer<Uint8>.fromAddress(raw as int)); }';
  }
  if (func.returnType.isAnyMap || func.returnType.isMap || func.returnType.isRecord) {
    // Records (including lazy lists), maps and AnyMap all post a malloc'd
    // framed buffer. On abandonment no Dart object adopted it, so free it raw.
    return '(raw) { if (raw != null && raw != 0) _nitroFree(Pointer<Uint8>.fromAddress(raw as int)); }';
  }
  if (spec.isVariantName(rtBase)) {
    return '(raw) { if (raw != null && raw != 0) _nitroFree(Pointer<Uint8>.fromAddress(raw as int)); }';
  }
  if (spec.isStructName(rtBase)) {
    return '(raw) { if (raw == null || raw == 0) return; final ptr = Pointer<${rtBase}Ffi>.fromAddress(raw as int); ptr.ref.freeFields(_nitroFree); _nitroFree(ptr); }';
  }
  if (spec.isCustomTypeName(rtBase)) {
    return '(raw) { if (raw != null && raw != 0) _nitroFree(Pointer<Uint8>.fromAddress(raw as int)); }';
  }
  return null;
}

/// The Dart type parameter for openNativeAsync`<T>` for this function.
String _nativeAsyncOpenType(BridgeFunction func, BridgeSpec spec) {
  // openNativeAsync<T> returns the unpacked Dart API type. The raw transport
  // shape (kInt64, kDouble, pointer address, etc.) is handled inside `unpack`.
  if (func.isResult) return 'NitroResultValue<${_nitroResultInnerType(func.returnType).name}>';
  final rt = func.returnType.name;
  if (rt == 'void') return 'void';
  return rt;
}

/// Collapses a generated closure to one line for inline `unpack:` fields.
String _oneLineClosure(CodeWriter w) => w.toString().trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');

/// Returns the unpack lambda expression for a @NitroNativeAsync method.
///
/// The native side posts via Dart_PostCObject_DL:
///  • primitives (int/double) → kInt64/kDouble → received as int/double
///  • bool                   → kBool          → received as bool
///  • void                   → kNull           → received as null
///  • String                 → kString         → received as Dart String
///  • record/struct/list     → kInt64 (ptr)    → decode from Pointer`<Uint8>`
///  • enum                   → kInt64          → call .toEnumType()
String _nativeAsyncUnpack(BridgeFunction func, BridgeSpec spec) {
  final rt = func.returnType.name;
  final rtBase = bareTypeName(rt);
  final isNullable = rt.endsWith('?');

  if (rt == 'void') return '(_) {}';

  // @NitroResult — the bridge returns/posts the [1B tag][payload] blob pointer
  // (0/null when the bridge itself failed, which wrappedUnpack reports from the
  // error slot first). Decode exactly as the sync path does.
  if (func.isResult) {
    final w = CodeWriter();
    w.line('(raw) {');
    w.indent(() {
      w.line('final _res = Pointer<Uint8>.fromAddress(raw == null ? 0 : raw as int);');
      _emitResultDecode(w, func, _nitroResultInnerType(func.returnType), '_res', '', spec, typedConstructors: true);
    });
    w.line('}');
    return _oneLineClosure(w);
  }

  // bool / bool?  — non-null: posts kBool; nullable: posts kInt64 (pointer address to NitroOptBool)
  if (rtBase == 'bool') {
    if (isNullable) {
      return '(raw) { if (raw == null || raw == 0) return null; final ptr = Pointer<NitroOptBool>.fromAddress(raw as int); final v = ptr.decoded; _nitroFree(ptr); return v; }';
    }
    return '(raw) => raw as bool';
  }

  // String / String?  — native posts kString or kNull
  if (rtBase == 'String') {
    return isNullable ? '(raw) => raw as String?' : '(raw) => raw as String';
  }

  // Typed data — native posts kInt64 (the address of its
  // `[8B byteLength][bytes]` block; 0 is null), or the list itself as
  // kTypedData / kExternalTypedData, which is what a C++ impl usually does.
  if (func.returnType.isTypedData) {
    // @zeroCopy: the export returns a malloc'd 3×int64 envelope
    // [byteLength, dataAddress, owner]; the view owns the native buffer
    // through `_nitroAdoptTypedDataReturn`, exactly as on the sync path.
    if (func.zeroCopyReturn) {
      final w = CodeWriter();
      w.line('(raw) {');
      w.indent(() {
        w.line('final _res = Pointer<Uint8>.fromAddress(raw == null ? 0 : raw as int);');
        _emitTypedDataDecodeReturn(w, func.returnType, '_res', '', zeroCopy: true, nullable: isNullable);
      });
      w.line('}');
      return _oneLineClosure(w);
    }
    final onNull = isNullable ? 'return null;' : 'throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the list, or make the return type nullable");';
    return '(raw) { if (raw is $rtBase) return raw; if (raw == null || raw == 0) { $onNull } final rawPtr = Pointer<Uint8>.fromAddress(raw as int); ${_typedDataBlockDecode(rtBase, 'rawPtr').join(' ')} }';
  }

  // NitroAnyMap — native posts kInt64 (pointer to binary AnyMap buffer).
  // isAnyMap is a separate flag from isRecord (spec_extractor sets only
  // isAnyMap: true for NitroAnyMap), so the isRecord branch below never
  // matched it — this fell through to the generic `raw as $rt` cast, which
  // would throw (raw is the pointer address, not a NitroAnyMap instance).
  // _decodeRecordExpr already special-cases isAnyMap correctly (reused here
  // verbatim — it's the same helper classifyReturn/_emitReturnDecode use for
  // the sync/@nitroAsync path, where AnyMap has always decoded correctly).
  if (func.returnType.isAnyMap) {
    final decodeExpr = _decodeRecordExpr(func.returnType, 'rawPtr', spec);
    return '(raw) { if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the encoded value, or make the return type nullable"); } final rawPtr = Pointer<Uint8>.fromAddress(raw as int); try { return $decodeExpr; } finally { _nitroFree(rawPtr); } }';
  }

  // @HybridRecord  — native posts kInt64 (pointer to binary buffer)
  if (func.returnType.isRecord) {
    final decodeExpr = _decodeRecordExpr(func.returnType, 'rawPtr', spec, owned: true);
    final isLazy = isLazyRecordListType(func.returnType);
    if (isNullable) {
      if (isLazy) {
        return '(raw) { if (raw == null) return null; final rawPtr = Pointer<Uint8>.fromAddress(raw as int); if (rawPtr == nullptr) return null; return $decodeExpr; }';
      }
      return '(raw) { if (raw == null) return null; final rawPtr = Pointer<Uint8>.fromAddress(raw as int); if (rawPtr == nullptr) return null; try { return $decodeExpr; } finally { _nitroFree(rawPtr); } }';
    }
    if (isLazy) {
      return '(raw) { if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the encoded value, or make the return type nullable"); } final rawPtr = Pointer<Uint8>.fromAddress(raw as int); return $decodeExpr; }';
    }
    return '(raw) { if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the encoded value, or make the return type nullable"); } final rawPtr = Pointer<Uint8>.fromAddress(raw as int); try { return $decodeExpr; } finally { _nitroFree(rawPtr); } }';
  }

  // Bare @NitroVariant  — native posts kInt64 (pointer to [4B len][1B tag][fields]).
  // Mirrors ReturnKind.variant's sync/async decode (dart_async_helpers.dart
  // _emitReturnDecode) — previously unhandled here, so it fell through to the
  // generic `raw as $rt` cast below, which throws (raw is the pointer address,
  // not a TcEvent instance).
  if (spec.isVariantName(rtBase)) {
    return '(raw) { if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the encoded value, or make the return type nullable"); } final rawPtr = Pointer<Uint8>.fromAddress(raw as int); try { return ${_variantDecodeExtName(spec, rtBase)}.fromNative(rawPtr); } finally { _nitroFree(rawPtr); } }';
  }

  // @HybridStruct  — native posts kInt64 (pointer to heap struct)
  if (spec.isStructName(rtBase)) {
    if (isNullable) {
      return '(raw) { if (raw == null) return null; final ptr = Pointer<${rtBase}Ffi>.fromAddress(raw as int); if (ptr == nullptr) return null; try { return ptr.ref.toDart(); } finally { ptr.ref.freeFields(_nitroFree); _nitroFree(ptr); } }';
    }
    return '(raw) { if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the encoded value, or make the return type nullable"); } final ptr = Pointer<${rtBase}Ffi>.fromAddress(raw as int); try { return ptr.ref.toDart(); } finally { ptr.ref.freeFields(_nitroFree); _nitroFree(ptr); } }';
  }

  // @HybridEnum  — native posts kInt64 rawValue
  if (spec.isEnumName(rtBase)) {
    return isNullable ? '(raw) { if (raw == null) return null; final v = raw as int; return v == -1 ? null : v.to$rtBase(); }' : '(raw) => (raw as int).to$rtBase()';
  }

  // int / int?  — non-null: posts kInt64 scalar; nullable: posts kInt64 (pointer address to NitroOptInt64)
  if (rtBase == 'int') {
    if (isNullable) {
      return '(raw) { if (raw == null || raw == 0) return null; final ptr = Pointer<NitroOptInt64>.fromAddress(raw as int); final v = ptr.decoded; _nitroFree(ptr); return v; }';
    }
    return '(raw) => raw as int';
  }

  // uint64 / uint64?  — reuses the NitroOptInt64 wire layout (same 9-byte
  // packed struct as int?; bit pattern is preserved). Not handled by the generic path.
  // here, so nullable uint64? fell through to the generic `raw as $rt` cast
  // below — which "succeeded" (uint64? is just int? under the hood) but
  // silently returned the raw pointer address instead of decoding it.
  if (rtBase == 'uint64') {
    if (isNullable) {
      return '(raw) { if (raw == null || raw == 0) return null; final ptr = Pointer<NitroOptInt64>.fromAddress(raw as int); final v = ptr.decoded; _nitroFree(ptr); return v; }';
    }
    return '(raw) => raw as int';
  }

  // double / double?  — non-null: posts kDouble; nullable: posts kInt64 (pointer address to NitroOptFloat64)
  if (rtBase == 'double') {
    if (isNullable) {
      return '(raw) { if (raw == null || raw == 0) return null; final ptr = Pointer<NitroOptFloat64>.fromAddress(raw as int); final v = ptr.decoded; _nitroFree(ptr); return v; }';
    }
    return '(raw) => raw as double';
  }

  // DateTime / DateTime?  — non-null: posts kInt64 ms; nullable: posts kInt64 (pointer address to NitroOptInt64)
  if (rtBase == 'DateTime') {
    if (isNullable) {
      return '(raw) { if (raw == null || raw == 0) return null; final ptr = Pointer<NitroOptInt64>.fromAddress(raw as int); final ms = ptr.decoded; _nitroFree(ptr); return ms != null ? DateTime.fromMicrosecondsSinceEpoch(ms) : null; }';
    }
    return '(raw) => DateTime.fromMicrosecondsSinceEpoch(raw as int)';
  }

  // AnyNativeObject — posts kInt64 instanceId; nullable uses -1 sentinel
  if (rtBase == 'AnyNativeObject' || func.returnType.isAnyNativeObject) {
    return isNullable ? '(raw) { if (raw == null) return null; final id = raw as int; return id == -1 ? null : AnyNativeObject(id); }' : '(raw) => AnyNativeObject(raw as int)';
  }

  // NativeHandle — native posts kInt64 (the raw pointer address). Owned
  // handles attach the same NativeFinalizer/release-callback pair as the
  // sync path, so async owned factories are ownership-atomic (issue #18).
  if (func.returnType.isNativeHandle) {
    final tp = func.returnType.nativeHandleTypeParam ?? 'Void';
    final nullGuard =
        isNullable
            ? 'if (raw == null || raw == 0) return null; '
            : 'if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the handle address as kInt64, or make the return type nullable"); } ';
    if (func.isOwned) {
      // Placeholder: an @NitroOwned block's size is not in the C ABI.
      return '(raw) { ${nullGuard}final handle = NativeHandle<$tp>.fromAddress(raw as int); _${func.dartName}Finalizer.attach(handle, Pointer<Void>.fromAddress(raw), detach: handle, externalSize: 128); handle.attachReleaseCallback((addr) { _${func.dartName}ReleaseFn(Pointer<Void>.fromAddress(addr)); _${func.dartName}Finalizer.detach(handle); }); return handle; }';
    }
    return '(raw) { ${nullGuard}return NativeHandle<$tp>.fromAddress(raw as int); }';
  }

  // @NitroCustomType — posts kInt64 (pointer to Uint8 buffer)
  if (spec.isCustomTypeName(rtBase)) {
    final ct = spec.customTypeByName(rtBase)!;
    if (isNullable) {
      return '(raw) { if (raw == null) return null; final rawPtr = Pointer<Uint8>.fromAddress(raw as int); if (rawPtr == nullptr) return null; try { return const ${ct.codecClass}().decode(rawPtr.asTypedList(${ct.encodedSize})); } finally { _nitroFree(rawPtr); } }';
    }
    return '(raw) { if (raw == null || raw == 0) { throw StateError("${func.dartName} (native-async): native posted null for a non-nullable $rt result — post the encoded value, or make the return type nullable"); } final rawPtr = Pointer<Uint8>.fromAddress(raw as int); try { return const ${ct.codecClass}().decode(rawPtr.asTypedList(${ct.encodedSize}))!; } finally { _nitroFree(rawPtr); } }';
  }

  // Fallthrough: unknown type — cast directly (should not normally occur).
  return '(raw) => raw as $rt';
}

// S8: always-on error check via the pre-allocated out-param slot.
// This replaces the old assert-gated get_error()/clear_error() pattern.
// Errors are now detected in BOTH debug AND release builds.
String _inlineCheckError() {
  return 'NitroRuntime.throwIfOutParamError(_nitroErr, nativeFree: _nitroFree);';
}

// ── Unified return decode helper ──────────────────────────────────────────
// Single source of truth for decoding raw FFI results into Dart values.
// Replaces four duplicated if/else chains (sync-arena, sync-no-arena,
// async-arena, async-no-arena). Calls existing _decodeRecordExpr /
// _emitTypedDataDecodeReturn so emitted code is byte-for-byte identical.
void _emitReturnDecode(
  CodeWriter writer,
  BridgeType returnType,
  String resVar,
  String indent,
  BridgeSpec spec, {
  bool zeroCopy = false,
  bool isOwned = false,
  String? dartName,
  String nativeHandleTypeParam = 'Void',
  // Set true for @nitroAsync paths: bool is transported as int via callAsync<int>,
  // so emit `!= 0` decode. False for sync: Bool FFI type means resVar is already bool.
  bool asyncBoolAsInt = false,
  // True on sync paths, where native lends a per-thread slot Dart must not free.
  // @nitroAsync stays false: it decodes on another isolate thread and owns its
  // heap memory.
  bool optIsBorrowed = false,
}) {
  final rt = returnType.name;
  final kind = classifyReturn(returnType, spec);
  final base = returnType.baseName;

  switch (kind) {
    case ReturnKind.voidType:
      return;
    case ReturnKind.record:
      final decodeExpr = _decodeRecordExpr(returnType, resVar, spec, owned: true);
      final isLazy = isLazyRecordListType(returnType);
      // Nullable @HybridRecord: C returns nullptr when Kotlin returns null ByteArray?.
      final isNullableRecord = returnType.isNullable || returnType.name.endsWith('?');
      if (isNullableRecord) {
        writer.line('${indent}if ($resVar == nullptr) return null;');
      } else {
        // Backstop: a native side that returns null without reporting an
        // error (a hand-written C++ impl) must not have address 0 decoded.
        writer.line('${indent}if ($resVar == nullptr) throw StateError(\'${dartName ?? rt} returned null\');');
      }
      if (isLazy) {
        writer.line('${indent}return $decodeExpr;');
      } else {
        writer.line('${indent}final $rt decoded;');
        writer.line('${indent}try {');
        writer.line('$indent  decoded = $decodeExpr;');
        writer.line('$indent} finally {');
        writer.line('$indent  _nitroFree($resVar);');
        writer.line('$indent}');
        writer.line('${indent}return decoded;');
      }
    case ReturnKind.typedData:
      _emitTypedDataDecodeReturn(writer, returnType, resVar, indent, zeroCopy: zeroCopy, nullable: returnType.isNullable || returnType.name.endsWith('?'));
    case ReturnKind.struct:
      // Nullable struct (T?): null pointer → Dart null.
      // Non-nullable struct: null pointer → StateError (should never happen).
      if (returnType.isNullable || returnType.name.endsWith('?')) {
        writer.line('${indent}if ($resVar == nullptr) return null;');
      } else {
        writer.line('${indent}if ($resVar == nullptr) {');
        writer.line('$indent  throw StateError(\'${dartName ?? rt} returned null\');');
        writer.line('$indent}');
      }
      writer.line('${indent}final structPtr = Pointer<${base}Ffi>.fromAddress($resVar.address);');
      writer.line('${indent}final $base decoded;');
      writer.line('${indent}try {');
      writer.line('$indent  decoded = structPtr.ref.toDart();');
      writer.line('$indent} finally {');
      // Inner fields (strings, nested structs) are always heap-owned and freed.
      // Only the shell is borrowed on sync paths; @nitroAsync mallocs it.
      writer.line('$indent  structPtr.ref.freeFields(_nitroFree);');
      if (!optIsBorrowed) writer.line('$indent  _nitroFree(structPtr);');
      writer.line('$indent}');
      writer.line('${indent}return decoded;');
    case ReturnKind.nativeHandle:
      if (isOwned && dartName != null) {
        writer.line('${indent}final handle = NativeHandle<$nativeHandleTypeParam>.fromAddress($resVar.address);');
        writer.line('${indent}_${dartName}Finalizer.attach(handle, $resVar.cast(), detach: handle, externalSize: 128);');
        writer.line("${indent}handle.attachReleaseCallback((addr) { _${dartName}ReleaseFn(Pointer<Void>.fromAddress(addr)); _${dartName}Finalizer.detach(handle); });");
        writer.line('${indent}return handle;');
      } else {
        writer.line('${indent}return NativeHandle<$nativeHandleTypeParam>.fromAddress($resVar.address);');
      }
    case ReturnKind.enumType:
      // Nullable enum: -1 sentinel = null; otherwise decode rawValue.
      final isNullableEnum = returnType.isNullable || returnType.name.endsWith('?');
      if (isNullableEnum) {
        writer.line('${indent}return $resVar == -1 ? null : $resVar.to$base();');
      } else {
        writer.line('${indent}return $resVar.to$base();');
      }
    case ReturnKind.boolNonNull:
      // Sync: Bool FFI type → resVar is already Dart bool, return directly.
      // Async: callAsync<int> transports bool as int → need != 0 decode.
      if (asyncBoolAsInt) {
        writer.line('${indent}return $resVar != 0;');
      } else {
        writer.line('${indent}return $resVar;');
      }
    case ReturnKind.boolNullable:
      // res is Pointer<NitroOptBool> (malloc'd) — decode then free.
      writer.line('${indent}final _boolResult = $resVar.decoded;${optIsBorrowed ? '' : ' _nitroFree($resVar);'} return _boolResult;');
    case ReturnKind.stringNonNull:
      // Sync borrows a per-thread native buffer; @nitroAsync owns its string.
      writer.line('${indent}return $resVar.${optIsBorrowed ? 'toDartStringBorrowed()' : 'toDartStringFreedBy(_nitroFree)'};');
    case ReturnKind.stringNullable:
      writer.line('${indent}return $resVar == nullptr ? null : $resVar.${optIsBorrowed ? 'toDartStringBorrowed()' : 'toDartStringFreedBy(_nitroFree)'};');
    case ReturnKind.intNullable:
      // res is Pointer<NitroOptInt64> (malloc'd) — decode then free.
      writer.line('${indent}final _intResult = $resVar.decoded;${optIsBorrowed ? '' : ' _nitroFree($resVar);'} return _intResult;');
    case ReturnKind.doubleNullable:
      // res is Pointer<NitroOptFloat64> (malloc'd) — decode then free.
      writer.line('${indent}final _dblResult = $resVar.decoded;${optIsBorrowed ? '' : ' _nitroFree($resVar);'} return _dblResult;');
    case ReturnKind.variant:
      // @NitroVariant: C returns Pointer<Uint8> = [4B len][1B tag][fields].
      // Dart VariantExt.fromNative reads [4B len] then [tag][fields].
      final vBase = bareTypeName(returnType.name);
      writer.line('${indent}if ($resVar == nullptr) throw StateError(\'$vBase returned null\');');
      writer.line('${indent}final _variant;');
      writer.line('${indent}try {');
      writer.line('$indent  _variant = ${_variantDecodeExtName(spec, vBase)}.fromNative($resVar);');
      writer.line('$indent} finally {');
      writer.line('$indent  _nitroFree($resVar);');
      writer.line('$indent}');
      writer.line('${indent}return _variant;');
    case ReturnKind.dateTime:
      writer.line('${indent}return DateTime.fromMicrosecondsSinceEpoch($resVar);');
    case ReturnKind.dateTimeNullable:
      writer.line('${indent}final _msResult = $resVar.decoded;${optIsBorrowed ? '' : ' _nitroFree($resVar);'} return _msResult != null ? DateTime.fromMicrosecondsSinceEpoch(_msResult) : null;');
    case ReturnKind.anyNativeObject:
      writer.line('${indent}return AnyNativeObject($resVar);');
    case ReturnKind.anyNativeObjectNullable:
      writer.line('${indent}return $resVar == -1 ? null : AnyNativeObject($resVar);');
    case ReturnKind.customType:
      final ctName = base;
      final ct = spec.customTypeByName(ctName)!;
      writer.line('${indent}if ($resVar == nullptr) throw StateError(\'$ctName returned null\');');
      writer.line('${indent}final _ctResult;');
      writer.line('${indent}try {');
      writer.line('$indent  _ctResult = const ${ct.codecClass}().decode($resVar.asTypedList(${ct.encodedSize}))!;');
      writer.line('$indent} finally {');
      writer.line('$indent  _nitroFree($resVar);');
      writer.line('$indent}');
      writer.line('${indent}return _ctResult;');
    case ReturnKind.customTypeNullable:
      final ctNameN = base;
      final ctN = spec.customTypeByName(ctNameN)!;
      writer.line('${indent}if ($resVar == nullptr) return null;');
      writer.line('${indent}final _ctNResult;');
      writer.line('${indent}try {');
      writer.line('$indent  _ctNResult = const ${ctN.codecClass}().decode($resVar.asTypedList(${ctN.encodedSize}));');
      writer.line('$indent} finally {');
      writer.line('$indent  _nitroFree($resVar);');
      writer.line('$indent}');
      writer.line('${indent}return _ctNResult;');
    case ReturnKind.uint64:
      // uint64 is represented as Dart int (bits preserved); raw Uint64 FFI value passes through.
      writer.line('${indent}return $resVar;');
    case ReturnKind.uint64Nullable:
      // uint64? reuses the NitroOptInt64 layout; result is the raw bits.
      // Same borrow rule as the other nullable primitives.
      writer.line('${indent}final _u64Result = $resVar.decoded;${optIsBorrowed ? '' : ' _nitroFree($resVar);'} return _u64Result;');
    case ReturnKind.primitive:
      writer.line('${indent}return $resVar;');
  }
}

/// Variable name used for the raw async result based on return kind.
/// Keeps emitted code readable: `rawPtr` for pointer types, `res` for scalars.
String _asyncResVarName(ReturnKind kind) => switch (kind) {
  ReturnKind.record => 'rawPtr',
  ReturnKind.typedData => 'rawPtr',
  ReturnKind.struct => 'rawPtr',
  ReturnKind.customType => 'rawPtr',
  ReturnKind.customTypeNullable => 'rawPtr',
  ReturnKind.intNullable => 'optPtr',
  ReturnKind.doubleNullable => 'optPtr',
  ReturnKind.boolNullable => 'optPtr',
  ReturnKind.dateTimeNullable => 'optPtr',
  ReturnKind.uint64Nullable => 'optPtr',
  _ => 'res',
};

// Kept for callers that already pass an indent; delegates to the S8 form.
String _assertCheckError(String indent) => '$indent${_inlineCheckError()}';

// ── Leaf / isLeaf helpers ─────────────────────────────────────────────────

/// Returns true when [bt] maps to a plain FFI scalar (int, double, bool, or
/// a known enum) — types that require no arena allocation and no Dart heap
/// object creation on the call boundary.
///
/// Nullable primitives (int?, double?, bool?) also qualify here — their
/// `Pointer<NitroOptXxx>` transport is arena-packed by the caller, which is
/// compatible with an `isLeaf: true` binding (no Dart API use in the C body).
bool _isPrimitiveType(BridgeType bt, BridgeSpec spec) {
  if (bt.isRecord || bt.isTypedData || bt.isPointer || bt.isFunction || bt.isNativeHandle) return false;
  // Custom types always go as Pointer<Uint8> — not scalar.
  if (spec.isCustomTypeName(bt.baseName)) return false;
  final name = bareTypeName(bt.name);
  if (name == 'String' || name == 'void') return false;
  if (spec.isStructName(name)) return false;
  // Nullable primitives count as "primitive-like" for leaf detection purposes.
  // AnyNativeObject — scalar Int64 wire (non-null and nullable both use Int64).
  // int, double, bool, and known enums are all FFI scalars.
  return true;
}

/// Returns true when the function pointer should be bound with `isLeaf: true`.
///
/// `isLeaf: true` skips the Dart VM safepoint transition, shaving ~50–200 ns
/// per call.  It is safe when the C++ body never calls back into Dart and the
/// call is expected to be short-lived (no blocking I/O).
///
/// Conditions:
///  • Not async (async calls dispatch to isolates, irrelevant here).
///  • `@nitroFast` (or the legacy `...Fast` suffix) — a developer contract that the method is hot.
///  • OR all params and the return type are plain scalars (no arena needed).
bool _isLeafCandidate(BridgeFunction func, BridgeSpec spec) {
  if (func.isAsync || func.isNativeAsync) return false;
  if (func.isFast) return true;
  final rt = func.returnType;
  // A void method taking no parameters carries no signature evidence that it is
  // quick: it is typically a lifecycle/barrier call (e.g. stop, resetNative)
  // whose native impl may BLOCK (joining loop threads). isLeaf keeps the VM
  // thread in the Dart-executing state for the whole call with no safepoint, so
  // a blocking leaf call stalls any stop-the-world GC safepoint across the
  // isolate group until it returns. Leaf is a pure speed-up and de-leafing is
  // always safe, so require an explicit @nitroFast to treat such a call as leaf.
  if (rt.name == 'void' && func.params.isEmpty) return false;
  if (!_isPrimitiveType(rt, spec) && rt.name != 'void') return false;
  // On the @Native path (W1), ANY non-callback param is leaf-safe: a TypedData
  // param rides `list.address` and a String/record marshals via the arena in the
  // same call — the dart:ffi contract materializes `.address` just before the
  // call (after sibling args), so an allocating sibling can't invalidate it. A
  // callback param is NOT leaf (native re-enters Dart). The _dylib path keeps
  // the strict {handle, primitive} rule (no `.address` payoff, no behaviour
  // change). NativeHandle param = leaf-safe (#52); NativeHandle return is not.
  return func.params.every((p) {
    if (p.type.isFunction) return false; // callback → native re-enters Dart → not leaf
    if (p.type.isNativeHandle || _isPrimitiveType(p.type, spec)) return true;
    return spec.nativeAssetsEmit; // @Native: any other non-callback param is leaf-safe
  });
}
