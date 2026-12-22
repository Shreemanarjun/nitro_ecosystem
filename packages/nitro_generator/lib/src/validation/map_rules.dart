part of '../spec_validator.dart';

// Rules for `Map<K, V>` values, shared by returns, parameters, properties and
// streams (E008, E018).

/// The value type of a `Map<K, V>` type string, or null when it is not a map.
/// Splits on the LAST comma so `Map<String, List<int>>` yields `List<int>`.
String? _mapValueType(String typeName) {
  if (!typeName.startsWith('Map<')) return null;
  final inner = typeName.substring(4, typeName.lastIndexOf('>'));
  final comma = inner.lastIndexOf(',');
  return comma < 0 ? null : inner.substring(comma + 1).trim();
}

/// E008: a `Map<String, @HybridStruct>` whose struct some backend cannot
/// carry as bytes. A flat struct ([BridgeSpec.isFlatStruct]) is fine.
ValidationIssue? _structMapValueIssue(BridgeSpec spec, BridgeType map, String where) {
  final value = bareTypeName(stringMapValueType(map.name) ?? '');
  if (!spec.isStructName(value) || spec.isFlatStruct(value)) return null;
  return ValidationIssue(
    severity: ValidationSeverity.error,
    code: 'E008',
    message:
        '$where — Map<String, @HybridStruct> value type "$value" is not supported: '
        'a struct map value may only have non-null int, double, bool and String fields.',
    hint: 'Use List<$value> instead, or make "$value" a @HybridRecord.',
  );
}

ValidationIssue? _nullableMapValueIssue(BridgeSpec spec, BridgeType t, String where) {
  if (!t.isMap) return null;
  if (_mapValueType(t.name) case final String v when v.endsWith('?')) {
    final bare = v.substring(0, v.length - 1);
    final intKey = !t.name.startsWith('Map<String,');
    if (!intKey && _hasMapValueCodec(spec, bare)) return null;
    return ValidationIssue(
      severity: ValidationSeverity.error,
      code: 'E018',
      message: intKey ? '$where — an int-keyed map cannot have a nullable value type ("$v"); its values carry no type tag.' : '$where — Map value type "$v" is nullable, but "$bare" has no map value codec.',
      hint:
          'Use NitroAnyMap, whose wire format tags each value and already carries nulls; '
          'or Map<..., $bare> omitting absent keys; or a @HybridRecord with a nullable field.',
    );
  }
  return null;
}

/// True when [valueType] has a map value codec on every backend.
///
/// The fallback branch is only safe for `dynamic` (heterogeneous JSON maps);
/// any other undeclared/container type would emit a decoder that cannot be
/// assigned to the declared map value type.
bool _hasMapValueCodec(BridgeSpec spec, String valueType) {
  final base = bareTypeName(valueType.trim());
  // Tuples have standalone codecs, not the RecordExt-based map value codec.
  if (spec.recordByName(base)?.isTuple ?? false) return false;
  return const {'int', 'double', 'bool', 'String', 'dynamic'}.contains(base) || spec.isEnumName(base) || spec.isRecordName(base) || spec.isVariantName(base) || spec.isStructName(base);
}

/// Rejects map value types that have no map value codec (E011).
///
/// Nested maps are left to E003 and nullable unsupported values to E018 (or
/// E018/E008), so one bad value produces one diagnostic.
ValidationIssue? _unsupportedMapValueIssue(
  BridgeSpec spec,
  BridgeType map,
  String where,
) {
  if (!map.isMap) return null;
  final declared = stringMapValueType(map.name);
  if (declared == null) return null;
  // A nullable unsupported value rides E018, so one bad value keeps one diagnostic.
  if (declared.trim().endsWith('?')) return null;
  final base = bareTypeName(declared.trim());
  if (base.startsWith('Map<')) return null;
  if (_hasMapValueCodec(spec, base)) return null;
  return ValidationIssue(
    severity: ValidationSeverity.error,
    code: 'E011',
    message: '$where — map value type "$declared" has no map value codec.',
    hint:
        'Use int, double, bool, String, dynamic, a @HybridEnum, @HybridRecord, '
        '@NitroVariant, or a flat @HybridStruct value; use NitroAnyMap for heterogeneous maps.',
  );
}
