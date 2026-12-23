part of '../spec_validator.dart';

// Rules for streams: item types and backpressure modes.

extension _StreamRules on _Rules {
  void streams() {
    // ── Streams ────────────────────────────────────────────────────────────
    for (final stream in spec.streams) {
      final streamNullableMap = _nullableMapValueIssue(spec, stream.itemType, '${spec.dartClassName}.${stream.dartName} stream item');
      if (streamNullableMap != null) issues.add(streamNullableMap);
      // E009 removed: nullable stream item types are now fully supported.
      // Native posts Dart_CObject_kNull when the item is null; Dart's unpack
      // lambda checks `message == null` before decoding the value.
      // Supported nullable types: int?, double?, bool?, String?, @HybridEnum?,
      // @HybridStruct?, @HybridRecord?  (TypedData? remains unsupported — E012).

      final iName = bareTypeName(stream.itemType.name);
      final itemBase = bareTypeName(iName);

      // Nested Map stream items have no wire codec. E003 mirrors the return/
      // parameter rule so the stream path fails with the same diagnostic.
      if (stream.itemType.isMap && stream.itemType.name.contains('Map<String, Map<')) {
        issues.add(
          ValidationIssue(
            severity: ValidationSeverity.error,
            code: 'E003',
            message: '${spec.dartClassName}.${stream.dartName} — nested Map stream item type "${stream.itemType.name}" is not supported.',
            hint: 'Flatten the structure, or annotate a wrapper class with @HybridRecord and stream that instead.',
          ),
        );
      }

      // E008: Map<String, @HybridStruct> stream values must be flat structs,
      // matching the method return/parameter rule.
      if (stream.itemType.isMap) {
        final e008 = _structMapValueIssue(spec, stream.itemType, '${spec.dartClassName}.${stream.dartName} stream item');
        if (e008 != null) issues.add(e008);
        final unsupportedValue = _unsupportedMapValueIssue(spec, stream.itemType, '${spec.dartClassName}.${stream.dartName} stream item');
        if (unsupportedValue != null) issues.add(unsupportedValue);
      }

      // Stream items are intentionally limited to by-value/wire-ready kinds.
      // Containers without a stream codec (List/Set/tuples) and user custom
      // types must be rejected here rather than emitting broken bridges.
      final isStringKeyMap = stream.itemType.isMap && stream.itemType.name.startsWith('Map<String,');
      final hasStreamCodec = isStringKeyMap || stream.itemType.isAnyMap || !(RegExp(r'^(List|Set)<').hasMatch(iName) || stream.itemType.isTuple || spec.isCustomTypeName(itemBase));
      if (!hasStreamCodec || (!isStringKeyMap && !stream.itemType.isAnyMap && !_isKnownType(iName, knownTypes) && !_isKnownType(stream.itemType.name, knownTypes))) {
        issues.add(
          ValidationIssue(
            severity: ValidationSeverity.error,
            code: 'E011',
            message: '${spec.dartClassName}.${stream.dartName} — unknown stream item type "$iName".',
            hint:
                'If "$iName" is a struct, annotate it with @HybridStruct. '
                'If it is an enum, annotate it with @HybridEnum. '
                'If it is a complex/nested type, annotate it with @HybridRecord. '
                'Supported stream items also include Map<String, V>, NitroAnyMap, AnyNativeObject, '
                'TypedData, and nullable variants of supported items.',
          ),
        );
      }

      if (!seenSymbols.add(stream.registerSymbol)) {
        issues.add(
          ValidationIssue(
            severity: ValidationSeverity.error,
            code: 'DUPLICATE_SYMBOL',
            message: '${spec.dartClassName}: duplicate C symbol "${stream.registerSymbol}".',
          ),
        );
      }

      // W004: Stream<T> declared without @NitroStream annotation — backpressure
      // defaults silently to dropLatest which may not be the intended behaviour.
      if (!stream.isAnnotated) {
        issues.add(
          ValidationIssue(
            severity: ValidationSeverity.warning,
            code: 'W004',
            message:
                '${spec.dartClassName}.${stream.dartName} — Stream<T> declared without @NitroStream annotation. '
                'Backpressure defaults to dropLatest silently.',
            hint:
                'Add @NitroStream(backpressure: Backpressure.dropLatest) (or your preferred mode) '
                'to explicitly configure stream backpressure.',
          ),
        );
      }

      // Backpressure.batch: every item kind coalesces through the bridge batcher
      // (E005 used to restrict the item type; it no longer applies).
      if (stream.isBatch) {
        // E006: batchMaxSize must be a positive integer.
        if (stream.batchMaxSize <= 0) {
          issues.add(
            ValidationIssue(
              severity: ValidationSeverity.error,
              code: 'E006',
              message: '${spec.dartClassName}.${stream.dartName} — batchMaxSize must be > 0, got ${stream.batchMaxSize}.',
              hint: 'Set batchMaxSize to a positive integer (e.g. 64).',
            ),
          );
        }
      }
    }
  }
}
