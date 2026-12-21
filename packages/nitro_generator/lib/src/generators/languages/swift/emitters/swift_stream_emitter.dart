import '../../../../bridge_spec.dart';
import '../../../code_writer.dart';
import 'swift_map_emitter.dart';
import 'swift_type_mapper.dart';

/// Emits `@_cdecl` register/release stubs for a single [BridgeStream].
class SwiftStreamEmitter {
  static void emit(
    CodeWriter writer,
    BridgeStream stream,
    BridgeSpec spec,
    SwiftTypeMapper mapper,
  ) {
    // Backpressure.batch posts per item too — the C bridge coalesces the port.
    final cType = _cType(stream, spec, mapper);
    if (stream.isBufferDrop) {
      _emitRegister(writer, stream, spec, cType, mode: _Mode.bufferDrop);
    } else if (stream.isBlock) {
      _emitRegister(writer, stream, spec, cType, mode: _Mode.block);
    } else {
      _emitRegister(writer, stream, spec, cType, mode: _Mode.dropLatest);
    }
  }

  /// C-ABI callback parameter type for one stream item. Pointer-shaped nullable
  /// items use optionals so Swift can pass nil; the C shim posts kNull for null.
  static String _cType(BridgeStream stream, BridgeSpec spec, SwiftTypeMapper mapper) {
    final itemName = bareTypeName(stream.itemType.name);
    final isNullable = stream.itemType.isNullable || stream.itemType.name.endsWith('?');
    if (stream.itemType.isAnyNativeObject && isNullable) {
      return 'UnsafePointer<Int64>?';
    }
    if (stream.itemType.isMap || stream.itemType.isAnyMap) {
      // Map / NitroAnyMap encode to a malloc'd [4B len][payload] block handed to
      // the C shim; nil is the nullable sentinel.
      return 'UnsafeMutablePointer<UInt8>?';
    }
    if (stream.itemType.isRecord || spec.isVariantName(itemName)) {
      return 'UnsafeMutablePointer<UInt8>?';
    }
    if (isNullable && itemName == 'int') return 'UnsafePointer<Int64>?';
    if (isNullable && itemName == 'uint64') return 'UnsafePointer<UInt64>?';
    if (isNullable && itemName == 'double') return 'UnsafePointer<Double>?';
    if (isNullable && itemName == 'bool') return 'UnsafePointer<Int8>?';
    if (isNullable && spec.isEnumName(itemName)) return 'UnsafePointer<Int64>?';
    if (isNullable && itemName == 'DateTime') return 'UnsafePointer<Int64>?';
    if (stream.itemType.isTypedData) {
      // (pointer, element count); a negative count means a null item.
      return 'UnsafeRawPointer?, Int64';
    }
    return mapper.swiftCType(stream.itemType.name);
  }

  static void _emitRegister(
    CodeWriter writer,
    BridgeStream stream,
    BridgeSpec spec,
    String cType, {
    required _Mode mode,
  }) {
    writer.line('@_cdecl("_${spec.namespace}_register_${stream.dartName}_stream")');
    writer.line('public func _${spec.namespace}_register_${stream.dartName}_stream(');
    writer.line('    _ dartPort: Int64,');
    writer.line('    _ emitCb: @convention(c) (Int64, $cType) -> Bool');
    writer.line(') {');
    final publisher = '${spec.dartClassName}Registry.impl?.${stream.dartName}';
    switch (mode) {
      case _Mode.bufferDrop:
        writer.line('    ${spec.dartClassName}Registry._${stream.dartName}Cancellables[dartPort] =');
        writer.line('        $publisher');
        writer.line('            .buffer(size: ${stream.batchMaxSize}, prefetch: .byRequest, whenFull: .dropOldest)');
        writer.line('            .sink { item in');
        _emitSinkBody(writer, stream, spec, indent: '                ');
      case _Mode.block:
        writer.line('    let _serialQ = DispatchQueue(label: "com.nitro.block.${stream.dartName}.(dartPort)", qos: .userInteractive)');
        writer.line('    ${spec.dartClassName}Registry._${stream.dartName}Cancellables[dartPort] =');
        writer.line('        $publisher');
        writer.line('            .buffer(size: ${stream.batchMaxSize}, prefetch: .byRequest, whenFull: .dropNewest)');
        writer.line('            .receive(on: _serialQ)');
        writer.line('            .sink { item in');
        _emitSinkBody(writer, stream, spec, indent: '                ');
      case _Mode.dropLatest:
        writer.line('    ${spec.dartClassName}Registry._${stream.dartName}Cancellables[dartPort] =');
        writer.line('        $publisher.sink { item in');
        _emitSinkBody(writer, stream, spec, indent: '            ');
    }
    writer.line('        }');
    writer.line('}');
    writer.blankLine();
    writer.line('@_cdecl("_${spec.namespace}_release_${stream.dartName}_stream")');
    writer.line('public func _${spec.namespace}_release_${stream.dartName}_stream(_ dartPort: Int64) {');
    writer.line('    ${spec.dartClassName}Registry._${stream.dartName}Cancellables[dartPort]?.cancel()');
    writer.line('    ${spec.dartClassName}Registry._${stream.dartName}Cancellables.removeValue(forKey: dartPort)');
    writer.line('}');
  }

  /// Emits the per-item-type body inside a `.sink { item in ... }` closure.
  static void _emitSinkBody(
    CodeWriter writer,
    BridgeStream stream,
    BridgeSpec spec, {
    required String indent,
  }) {
    final itemName = bareTypeName(stream.itemType.name);
    final isNullable = stream.itemType.isNullable || stream.itemType.name.endsWith('?');
    final isMapItem = stream.itemType.isMap;
    final isAnyMapItem = stream.itemType.isAnyMap;
    final isStructItem = spec.isStructName(itemName);
    final isRecordItem = stream.itemType.isPlainRecord;
    final isEnumItem = spec.isEnumName(itemName);
    final isVariantItem = spec.isVariantName(itemName);
    final cancel = '${spec.dartClassName}Registry._${stream.dartName}Cancellables.removeValue(forKey: dartPort)?.cancel()';
    final ind = indent;

    if (stream.itemType.isTypedData) {
      // Data (Uint8List / Int8List) or a Swift array: pass its storage and
      // element count; the C shim posts it as a Dart typed list.
      final isData = itemName == 'Uint8List' || itemName == 'Int8List';
      if (isNullable) {
        writer.line('${indent}guard let item = item else {');
        writer.line('$indent    if !emitCb(dartPort, nil, -1) { $cancel }');
        writer.line('$indent    return');
        writer.line('$indent}');
      }
      if (isData) {
        writer.line('${ind}item.withUnsafeBytes { buf in');
        writer.line('$ind    if !emitCb(dartPort, buf.baseAddress, Int64(buf.count)) { $cancel }');
        writer.line('$ind}');
      } else {
        writer.line('${ind}item.withUnsafeBufferPointer { buf in');
        writer.line('$ind    if !emitCb(dartPort, UnsafeRawPointer(buf.baseAddress), Int64(buf.count)) { $cancel }');
        writer.line('$ind}');
      }
      return;
    }
    switch (itemName) {
      case _ when isAnyMapItem:
        _emitNilGuard(writer, isNullable, ind, cancel);
        writer.line('${indent}let raw = _nitroEncodeAnyMapBinary(item)');
        _emitFreeIfEmitFailed(writer, ind, cancel);
      case _ when isMapItem:
        _emitNilGuard(writer, isNullable, ind, cancel);
        final raw = SwiftMapEmitter.encodeExpr(stream.itemType, spec, 'item');
        writer.line('${indent}let raw = $raw');
        _emitFreeIfEmitFailed(writer, ind, cancel);
      case _ when isVariantItem:
        _emitNilGuard(writer, isNullable, ind, cancel);
        // @NitroVariant stream: serialize to length-prefixed bytes via toNative(),
        // post the pointer as Int64 (Dart frees via <lib>_nitro_free after decode).
        writer.line('${indent}let raw = item.toNative()');
        _emitFreeIfEmitFailed(writer, ind, cancel);
      case _ when isStructItem:
        _emitNilGuard(writer, isNullable, ind, cancel);
        writer.line('${indent}let ptr = UnsafeMutablePointer<_${itemName}C>.allocate(capacity: 1)');
        writer.line('${indent}ptr.initialize(to: _${itemName}C.fromSwift(item))');
        writer.line('${indent}if !emitCb(dartPort, UnsafeMutableRawPointer(ptr)) {');
        writer.line('$indent    _${itemName}C.freeOwnedFields(ptr)');
        writer.line('$indent    ptr.deinitialize(count: 1)');
        writer.line('$indent    ptr.deallocate()');
        writer.line('$indent    $cancel');
        writer.line('$indent}');
      case _ when isEnumItem:
        if (isNullable) {
          writer.line('${indent}if let v = item {');
          writer.line('$indent    var _rv = v.rawValue');
          writer.line('$indent    if !emitCb(dartPort, &_rv) { $cancel }');
          writer.line('$indent} else {');
          writer.line('$indent    if !emitCb(dartPort, nil) { $cancel }');
          writer.line('$indent}');
        } else {
          writer.line('${indent}if !emitCb(dartPort, item.rawValue) { $cancel }');
        }
      case _ when isRecordItem:
        _emitNilGuard(writer, isNullable, ind, cancel);
        writer.line('${indent}let raw = item.toNative()');
        _emitFreeIfEmitFailed(writer, ind, cancel);
      case _ when itemName == 'bool':
        if (isNullable) {
          writer.line('${indent}if let v = item {');
          writer.line('$indent    var _bv: Int8 = v ? 1 : 0');
          writer.line('$indent    if !emitCb(dartPort, &_bv) { $cancel }');
          writer.line('$indent} else {');
          writer.line('$indent    if !emitCb(dartPort, nil) { $cancel }');
          writer.line('$indent}');
        } else {
          writer.line('${indent}if !emitCb(dartPort, Int8(item ? 1 : 0)) { $cancel }');
        }
      case 'String':
        if (isNullable) {
          writer.line('${indent}if let s = item {');
          writer.line('$indent    s.withCString { ptr in');
          writer.line('$indent        if !emitCb(dartPort, UnsafeMutablePointer(mutating: ptr)) { $cancel }');
          writer.line('$indent    }');
          writer.line('$indent} else {');
          writer.line('$indent    if !emitCb(dartPort, nil) { $cancel }');
          writer.line('$indent}');
        } else {
          writer.line('${indent}item.withCString { ptr in');
          writer.line('$indent    if !emitCb(dartPort, UnsafeMutablePointer(mutating: ptr)) { $cancel }');
          writer.line('$indent}');
        }
      case 'DateTime':
        if (isNullable) {
          writer.line('${indent}if let v = item {');
          writer.line('$indent    var _ms = Int64((v.timeIntervalSince1970 * 1000).rounded())');
          writer.line('$indent    if !emitCb(dartPort, &_ms) { $cancel }');
          writer.line('$indent} else {');
          writer.line('$indent    if !emitCb(dartPort, nil) { $cancel }');
          writer.line('$indent}');
        } else {
          writer.line('${indent}if !emitCb(dartPort, Int64((item.timeIntervalSince1970 * 1000).rounded())) { $cancel }');
        }
      case _ when isNullable:
        // Nullable scalar/AnyNativeObject pointer types: pass nil for null.
        writer.line('${indent}if let v = item {');
        writer.line('$indent    var _v = v');
        writer.line('$indent    if !emitCb(dartPort, &_v) { $cancel }');
        writer.line('$indent} else {');
        writer.line('$indent    if !emitCb(dartPort, nil) { $cancel }');
        writer.line('$indent}');
      default:
        writer.line('${indent}if !emitCb(dartPort, item) { $cancel }');
    }
  }

  static void _emitNilGuard(CodeWriter writer, bool isNullable, String indent, String cancel) {
    if (!isNullable) return;
    writer.line('${indent}guard let item = item else {');
    writer.line('$indent    if !emitCb(dartPort, nil) { $cancel }');
    writer.line('$indent    return');
    writer.line('$indent}');
  }

  static void _emitFreeIfEmitFailed(CodeWriter writer, String indent, String cancel) {
    writer.line('${indent}if !emitCb(dartPort, raw) {');
    writer.line('$indent    if let raw { free(UnsafeMutableRawPointer(raw)) }');
    writer.line('$indent    $cancel');
    writer.line('$indent}');
  }
}

enum _Mode { dropLatest, bufferDrop, block }
