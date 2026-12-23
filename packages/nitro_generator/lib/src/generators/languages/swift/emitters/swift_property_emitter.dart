import '../../../../bridge_spec.dart';
import '../../../code_writer.dart';
import 'swift_map_emitter.dart';
import 'swift_type_mapper.dart';

/// Emits `@_cdecl` getter and setter stubs for a single [BridgeProperty].
class SwiftPropertyEmitter {
  static void emit(
    CodeWriter writer,
    BridgeProperty prop,
    BridgeSpec spec,
    SwiftTypeMapper mapper,
  ) {
    if (!prop.getMainThread && !prop.setMainThread) return _emit(writer, prop, spec, mapper);
    // @mainThread accessors: run the whole @_cdecl body inside _nitroMainSync
    // (one hop; every early return stays inside the closure), as sync methods do.
    final raw = CodeWriter();
    _emit(raw, prop, spec, mapper);
    final lines = raw.toString().split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final sig = RegExp(r'^public func _\w+_call_(get|set)_\w+\(.*\)(?: -> (.+))? \{$').firstMatch(line);
      final wrap = sig != null && (sig.group(1) == 'get' ? prop.getMainThread : prop.setMainThread);
      if (!wrap) {
        if (i < lines.length - 1 || line.isNotEmpty) writer.line(line);
        continue;
      }
      final ret = sig.group(2) ?? 'Void';
      writer.line(line);
      writer.line('    ${ret == 'Void' ? '' : 'return '}_nitroMainSync { () -> $ret in');
      for (i++; lines[i] != '}'; i++) {
        writer.line('    ${lines[i]}');
      }
      writer.line('    }');
      writer.line('}');
    }
  }

  static void _emit(
    CodeWriter writer,
    BridgeProperty prop,
    BridgeSpec spec,
    SwiftTypeMapper mapper,
  ) {
    final swiftType = mapper.swiftType(prop.type.name);
    final propTypeName = prop.type.name;
    final propTypeBase = bareTypeName(propTypeName);
    final isNullableProp = propTypeName.endsWith('?');
    final isBool = propTypeBase == 'bool';
    final isDouble = propTypeBase == 'double';
    final isInt = propTypeBase == 'int';
    final isString = propTypeName == 'String' || propTypeName == 'String?';
    final isVariantProp = spec.isVariantName(propTypeBase);
    final isAnyMapProp = prop.type.isAnyMap;
    final isMapProp = prop.type.isMap || isAnyMapProp;

    if (prop.hasGetter) {
      final isEnumProp = spec.isEnumName(propTypeBase);
      final getRetType =
          isVariantProp || isMapProp
              ? 'UnsafeMutablePointer<UInt8>?'
              : isString
              ? 'UnsafeMutablePointer<CChar>?'
              : isBool && isNullableProp
              ? 'UnsafeMutablePointer<UInt8>?'
              : isBool
              ? 'Int8'
              : isEnumProp
              ? 'Int64'
              : (isNullableProp && isDouble)
              ? 'UnsafeMutablePointer<UInt8>?'
              : (isNullableProp && isInt)
              ? 'UnsafeMutablePointer<UInt8>?'
              : swiftType;
      writer.line('@_cdecl("_${spec.namespace}_call_get_${prop.dartName}")');
      writer.line('public func _${spec.namespace}_call_get_${prop.dartName}() -> $getRetType {');
      if (isVariantProp) {
        writer.line('    guard let _vImpl = ${spec.dartClassName}Registry.impl else { return nil }');
        writer.line('    let _vw = NitroRecordWriter()');
        writer.line('    _vImpl.${prop.dartName}.writeFields(to: _vw)');
        writer.line('    return _vw.toNative().map { UnsafeMutablePointer(\$0) }');
      } else if (isMapProp) {
        writer.line('    guard let _vImpl = ${spec.dartClassName}Registry.impl else { return nil }');
        if (isNullableProp) {
          writer.line('    guard let _m = _vImpl.${prop.dartName} else { return nil }');
          writer.line(
            isAnyMapProp ? '    return _nitroEncodeAnyMapBinary(_m)' : '    return ${SwiftMapEmitter.encodeExpr(prop.type, spec, '_m')}',
          );
        } else {
          writer.line(
            isAnyMapProp ? '    return _nitroEncodeAnyMapBinary(_vImpl.${prop.dartName})' : '    return ${SwiftMapEmitter.encodeExpr(prop.type, spec, '_vImpl.${prop.dartName}')}',
          );
        }
      } else if (isString && isNullableProp) {
        writer.line('    guard let v = ${spec.dartClassName}Registry.impl?.${prop.dartName} else { return nil }');
        writer.line('    return _nitroStringToCString(v)');
      } else if (isString) {
        writer.line('    return _nitroStringToCString(${spec.dartClassName}Registry.impl?.${prop.dartName} ?? "")');
      } else if (isBool && isNullableProp) {
        writer.line('    let _v_b = ${spec.dartClassName}Registry.impl?.${prop.dartName}');
        writer.line('    let _p_b = UnsafeMutablePointer<UInt8>.allocate(capacity: 2)');
        writer.line('    _p_b[0] = _v_b != nil ? 1 : 0');
        writer.line('    _p_b[1] = _v_b == true ? 1 : 0');
        writer.line('    return _p_b');
      } else if (isBool) {
        writer.line('    return ${spec.dartClassName}Registry.impl?.${prop.dartName} == true ? 1 : 0');
      } else if (isEnumProp && isNullableProp) {
        writer.line('    return ${spec.dartClassName}Registry.impl?.${prop.dartName}?.rawValue ?? -1');
      } else if (isEnumProp) {
        writer.line('    return ${spec.dartClassName}Registry.impl?.${prop.dartName}.rawValue ?? ${mapper.defaultCDeclValue(propTypeName)}');
      } else if (isNullableProp && isDouble) {
        writer.line('    let _v_d = ${spec.dartClassName}Registry.impl?.${prop.dartName}');
        writer.line('    let _p_d = UnsafeMutablePointer<UInt8>.allocate(capacity: 9)');
        writer.line('    _p_d[0] = _v_d != nil ? 1 : 0');
        writer.line('    if let _dv = _v_d { Swift.withUnsafeBytes(of: _dv) { UnsafeMutableRawPointer(_p_d + 1).copyMemory(from: \$0.baseAddress!, byteCount: 8) } }');
        writer.line('    return _p_d');
      } else if (isNullableProp && isInt) {
        writer.line('    let _v_i = ${spec.dartClassName}Registry.impl?.${prop.dartName}');
        writer.line('    let _p_i = UnsafeMutablePointer<UInt8>.allocate(capacity: 9)');
        writer.line('    _p_i[0] = _v_i != nil ? 1 : 0');
        writer.line('    if let _iv = _v_i { Swift.withUnsafeBytes(of: _iv) { UnsafeMutableRawPointer(_p_i + 1).copyMemory(from: \$0.baseAddress!, byteCount: 8) } }');
        writer.line('    return _p_i');
      } else {
        writer.line('    return ${spec.dartClassName}Registry.impl?.${prop.dartName} ?? ${mapper.defaultCDeclValue(propTypeName)}');
      }
      writer.line('}');
      writer.blankLine();
    }

    if (prop.hasSetter) {
      final isEnumProp = spec.isEnumName(propTypeBase);
      final isStructProp = spec.isStructName(propTypeBase);
      final setParamType =
          isVariantProp || isMapProp
              ? 'UnsafePointer<UInt8>?'
              : isBool && isNullableProp
              ? 'UnsafeMutablePointer<UInt8>?'
              : isBool
              ? 'Int8'
              : isString
              ? 'UnsafePointer<CChar>?'
              : isEnumProp
              ? 'Int64'
              : isStructProp
              ? 'UnsafeRawPointer?'
              : (isNullableProp && isDouble)
              ? 'UnsafeMutablePointer<UInt8>?'
              : (isNullableProp && isInt)
              ? 'UnsafeMutablePointer<UInt8>?'
              : swiftType;
      writer.line('@_cdecl("_${spec.namespace}_call_set_${prop.dartName}")');
      writer.line('public func _${spec.namespace}_call_set_${prop.dartName}(_ value: $setParamType) {');
      if (isVariantProp) {
        writer.line('    guard let v = value else { return }');
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = $propTypeBase.fromReader(NitroRecordReader(ptr: UnsafeMutablePointer(mutating: v)))');
      } else if (isMapProp) {
        if (isNullableProp) {
          writer.line('    if let v = value {');
          writer.line(
            isAnyMapProp
                ? '        ${spec.dartClassName}Registry.impl?.${prop.dartName} = _nitroDecodeAnyMapBinary(UnsafeMutablePointer(mutating: v))'
                : '        ${spec.dartClassName}Registry.impl?.${prop.dartName} = ${SwiftMapEmitter.decodeExpr(prop.type, spec, 'UnsafeMutableRawPointer(mutating: v)')}',
          );
          writer.line('    } else {');
          writer.line('        ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil');
          writer.line('    }');
        } else {
          writer.line('    guard let v = value else { return }');
          writer.line(
            isAnyMapProp
                ? '    ${spec.dartClassName}Registry.impl?.${prop.dartName} = _nitroDecodeAnyMapBinary(UnsafeMutablePointer(mutating: v))'
                : '    ${spec.dartClassName}Registry.impl?.${prop.dartName} = ${SwiftMapEmitter.decodeExpr(prop.type, spec, 'UnsafeMutableRawPointer(mutating: v)')}',
          );
        }
      } else if (isBool && isNullableProp) {
        writer.line('    guard let v = value else { ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil; return }');
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = v[0] != 0 ? v[1] != 0 : nil');
      } else if (isBool) {
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = value != 0');
      } else if (isString && isNullableProp) {
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = _nitroStringOptFromCString(value)');
      } else if (isString) {
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = _nitroStringFromCString(value)');
      } else if (isEnumProp && isNullableProp) {
        writer.line('    if value == -1 { ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil; return }');
        writer.line('    if let actualValue = $propTypeBase(rawValue: value) {');
        writer.line('        ${spec.dartClassName}Registry.impl?.${prop.dartName} = actualValue');
        writer.line('    }');
      } else if (isEnumProp) {
        writer.line('    if let actualValue = $propTypeBase(rawValue: value) {');
        writer.line('        ${spec.dartClassName}Registry.impl?.${prop.dartName} = actualValue');
        writer.line('    }');
      } else if (isStructProp) {
        writer.line('    if let v = value {');
        writer.line('        ${spec.dartClassName}Registry.impl?.${prop.dartName} = v.assumingMemoryBound(to: _${propTypeBase}C.self).pointee.toSwift()');
        writer.line('    }');
      } else if (isNullableProp && isDouble) {
        writer.line('    guard let v = value else { ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil; return }');
        writer.line('    if v[0] == 0 { ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil; return }');
        writer.line('    var _vd: Double = 0; Swift.withUnsafeMutableBytes(of: &_vd) { \$0.baseAddress!.copyMemory(from: UnsafeRawPointer(v + 1), byteCount: 8) }');
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = _vd');
      } else if (isNullableProp && isInt) {
        writer.line('    guard let v = value else { ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil; return }');
        writer.line('    if v[0] == 0 { ${spec.dartClassName}Registry.impl?.${prop.dartName} = nil; return }');
        writer.line('    var _vi: Int64 = 0; Swift.withUnsafeMutableBytes(of: &_vi) { \$0.baseAddress!.copyMemory(from: UnsafeRawPointer(v + 1), byteCount: 8) }');
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = _vi');
      } else {
        writer.line('    ${spec.dartClassName}Registry.impl?.${prop.dartName} = value');
      }
      writer.line('}');
      writer.blankLine();
    }
  }
}
