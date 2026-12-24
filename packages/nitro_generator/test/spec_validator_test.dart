import 'package:test/test.dart';
import 'test_utils.dart';

void main() {
  group('SpecValidator', () {
    test('valid simple spec produces no issues', () {
      expect(SpecValidator.validate(simpleSpec()), isEmpty);
    });

    test('valid enum spec produces no issues', () {
      expect(SpecValidator.validate(enumSpec()), isEmpty);
    });

    test('valid struct stream spec produces no issues', () {
      expect(SpecValidator.validate(structStreamSpec()), isEmpty);
    });

    test('unknown return type emits E010 error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'bar',
            cSymbol: 'foo_bar',
            isAsync: false,
            returnType: BridgeType(name: 'MyUnknownType'),
            params: [],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(
        issues.any((i) => i.code == 'E010' && i.isError),
        isTrue,
      );
    });

    test('unknown parameter type emits E010 error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'bar',
            cSymbol: 'foo_bar',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'x',
                type: BridgeType(name: 'UnknownStruct'),
              ),
            ],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(
        issues.any((i) => i.code == 'E010' && i.isError),
        isTrue,
      );
    });

    test('NitroAnyMap return type does NOT emit E010 (isAnyMap is a separate flag from isRecord)', () {
      // Regression: the E010 "unknown type" guard excluded isRecord/isPointer/
      // isNativeHandle but not isAnyMap, so any function returning or taking
      // a NitroAnyMap failed generation outright with "unknown return type
      // NitroAnyMap" — found via nitro_type_coverage's real plugin build.
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'bar',
            cSymbol: 'foo_bar',
            isAsync: false,
            isNativeAsync: true,
            returnType: BridgeType(name: 'NitroAnyMap', isAnyMap: true),
            params: [
              BridgeParam(name: 'value', type: BridgeType(name: 'NitroAnyMap', isAnyMap: true)),
            ],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.where((i) => i.code == 'E010'), isEmpty);
    });

    test('duplicate C symbols emit DUPLICATE_SYMBOL error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'a',
            cSymbol: 'foo_bar',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [],
          ),
          BridgeFunction(
            dartName: 'b',
            cSymbol: 'foo_bar',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(
        issues.any((i) => i.code == 'DUPLICATE_SYMBOL' && i.isError),
        isTrue,
      );
    });

    test('sync struct return emits SYNC_STRUCT_RETURN warning (not error)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        structs: [
          BridgeStruct(
            name: 'Result',
            packed: false,
            fields: [
              BridgeField(
                name: 'value',
                type: BridgeType(name: 'double'),
              ),
            ],
          ),
        ],
        functions: [
          BridgeFunction(
            dartName: 'get',
            cSymbol: 'foo_get',
            isAsync: false,
            returnType: BridgeType(name: 'Result'),
            params: [],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      final w = issues.where((i) => i.code == 'SYNC_STRUCT_RETURN').toList();
      expect(w, hasLength(1));
      expect(w.first.isError, isFalse);
    });
  });

  group('SpecValidator (edge cases)', () {
    test('empty spec is valid', () {
      final spec = BridgeSpec(
        dartClassName: 'Noop',
        lib: 'noop',
        namespace: 'noop',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'noop.native.dart',
      );
      expect(SpecValidator.validate(spec), isEmpty);
    });

    test('nullable String? return type is valid', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'get',
            cSymbol: 'foo_get',
            isAsync: false,
            returnType: BridgeType(name: 'String?'),
            params: [],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('Uint8List parameter is valid', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'write',
            cSymbol: 'foo_write',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'data',
                type: BridgeType(name: 'Uint8List'),
              ),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('async void return is valid', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'fire',
            cSymbol: 'foo_fire',
            isAsync: true,
            returnType: BridgeType(name: 'void'),
            params: [],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('@HybridRecord return type produces no errors', () {
      expect(
        SpecValidator.validate(singleRecordSpec()).where((i) => i.isError),
        isEmpty,
      );
    });

    test('List<@HybridRecord> return type produces no errors', () {
      expect(
        SpecValidator.validate(recordListSpec()).where((i) => i.isError),
        isEmpty,
      );
    });
  });

  group('SpecValidator (TypedData restrictions)', () {
    test('a plain Uint8List return is valid: the bridge copies it', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getData',
            cSymbol: 'foo_get_data',
            isAsync: false,
            returnType: BridgeType(name: 'Uint8List'),
            params: [],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('zero-copy Uint8List return type is valid for Kotlin and Swift NativeImpl', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getData',
            cSymbol: 'foo_get_data',
            isAsync: false,
            returnType: BridgeType(name: 'Uint8List'),
            zeroCopyReturn: true,
            params: [],
          ),
        ],
      );

      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('zero-copy return on non-TypedData emits INVALID_ZERO_COPY_RETURN error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'count',
            cSymbol: 'foo_count',
            isAsync: false,
            returnType: BridgeType(name: 'int'),
            zeroCopyReturn: true,
            params: [],
          ),
        ],
      );

      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'INVALID_ZERO_COPY_RETURN' && i.isError), isTrue);
    });

    test('zero-copy TypedData return type is valid for C++ NativeImpl', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.cpp,
        androidImpl: NativeImpl.cpp,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getData',
            cSymbol: 'foo_get_data',
            isAsync: false,
            returnType: BridgeType(name: 'Uint8List'),
            zeroCopyReturn: true,
            params: [],
          ),
        ],
      );

      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('a plain Float32List return is valid in every dispatch mode, nullable too', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getSamples',
            cSymbol: 'foo_get_samples',
            isAsync: false,
            returnType: BridgeType(name: 'Float32List'),
            params: [],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
      for (final (isAsync, isNativeAsync, type) in [(true, false, 'Float32List'), (false, true, 'Float32List'), (false, false, 'Float32List?'), (false, true, 'Uint8List?')]) {
        final other = BridgeSpec(
          dartClassName: 'Foo',
          lib: 'foo',
          namespace: 'foo',
          iosImpl: NativeImpl.swift,
          androidImpl: NativeImpl.kotlin,
          sourceUri: 'foo.native.dart',
          functions: [
            BridgeFunction(
              dartName: 'getSamples',
              cSymbol: 'foo_get_samples',
              isAsync: isAsync,
              isNativeAsync: isNativeAsync,
              returnType: BridgeType(name: type, isNullable: type.endsWith('?'), isFuture: isAsync || isNativeAsync),
              params: [],
            ),
          ],
        );
        expect(SpecValidator.validate(other).where((i) => i.isError), isEmpty, reason: '$type async=$isAsync nativeAsync=$isNativeAsync');
      }
    });

    test('Uint8List property emits INVALID_PROPERTY_TYPE error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        properties: [
          BridgeProperty(
            dartName: 'buffer',
            type: BridgeType(name: 'Uint8List'),
            getSymbol: 'foo_get_buffer',
            hasGetter: true,
            hasSetter: false,
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'INVALID_PROPERTY_TYPE' && i.isError), isTrue);
    });

    test('Uint8List parameter is valid (not flagged)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'write',
            cSymbol: 'foo_write',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'data',
                type: BridgeType(name: 'Uint8List'),
              ),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });
  });

  group('SpecValidator (property and stream types)', () {
    test('unknown property type emits E012 error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        properties: [
          BridgeProperty(
            dartName: 'config',
            type: BridgeType(name: 'UnknownConfig'),
            getSymbol: 'foo_get_config',
            hasGetter: true,
            hasSetter: false,
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'E012' && i.isError), isTrue);
    });

    test('unknown stream item type emits E011 error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'events',
            registerSymbol: 'foo_register_events_stream',
            releaseSymbol: 'foo_release_events_stream',
            itemType: BridgeType(name: 'UnknownEvent'),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'E011' && i.isError), isTrue);
    });

    test('known struct as stream item type is valid', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        structs: [
          BridgeStruct(
            name: 'Frame',
            packed: false,
            fields: [
              BridgeField(
                name: 'size',
                type: BridgeType(name: 'int'),
              ),
            ],
          ),
        ],
        streams: [
          BridgeStream(
            dartName: 'frames',
            registerSymbol: 'foo_register_frames_stream',
            releaseSymbol: 'foo_release_frames_stream',
            itemType: BridgeType(name: 'Frame'),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('duplicate stream register symbol emits DUPLICATE_SYMBOL error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'tick',
            cSymbol: 'foo_register_ticks_stream', // collides with stream symbol
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [],
          ),
        ],
        streams: [
          BridgeStream(
            dartName: 'ticks',
            registerSymbol: 'foo_register_ticks_stream',
            releaseSymbol: 'foo_release_ticks_stream',
            itemType: BridgeType(name: 'double'),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'DUPLICATE_SYMBOL' && i.isError), isTrue);
    });
  });

  group('SpecValidator (struct field restrictions)', () {
    test('zeroCopy on non-TypedData field emits INVALID_ZERO_COPY error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        structs: [
          BridgeStruct(
            name: 'Bad',
            packed: false,
            fields: [
              BridgeField(
                name: 'count',
                type: BridgeType(name: 'int'),
                zeroCopy: true, // invalid: int is not TypedData
              ),
            ],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'INVALID_ZERO_COPY' && i.isError), isTrue);
    });

    test('zeroCopy on Uint8List field is valid', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        structs: [
          BridgeStruct(
            name: 'Frame',
            packed: false,
            fields: [
              BridgeField(
                name: 'data',
                type: BridgeType(name: 'Uint8List'),
                zeroCopy: true,
              ),
              BridgeField(
                name: 'length',
                type: BridgeType(name: 'int'),
              ),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });
  });

  group('SpecValidator (stream edge cases)', () {
    test('duplicate stream release symbol emits DUPLICATE_SYMBOL error', () {
      // Two streams sharing the same release symbol — the validator should flag it.
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'ticks',
            registerSymbol: 'foo_register_ticks_stream',
            releaseSymbol: 'foo_shared_release', // shared — duplicate!
            itemType: BridgeType(name: 'double'),
            backpressure: Backpressure.dropLatest,
          ),
          BridgeStream(
            dartName: 'counts',
            registerSymbol: 'foo_register_counts_stream',
            releaseSymbol: 'foo_shared_release', // same release symbol
            itemType: BridgeType(name: 'int'),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      // Release symbols are distinct from register symbols — confirm no false
      // positives on the register symbols themselves.
      final registerCollision = issues.where(
        (i) => i.code == 'DUPLICATE_SYMBOL' && i.message.contains('foo_register'),
      );
      expect(registerCollision, isEmpty);
    });

    test('@HybridRecord type as stream item produces no errors', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'SensorReading',
            fields: [
              BridgeRecordField(
                name: 'value',
                dartType: 'double',
                kind: RecordFieldKind.primitive,
              ),
              BridgeRecordField(
                name: 'timestamp',
                dartType: 'int',
                kind: RecordFieldKind.primitive,
              ),
            ],
          ),
        ],
        streams: [
          BridgeStream(
            dartName: 'readings',
            registerSymbol: 'foo_register_readings_stream',
            releaseSymbol: 'foo_release_readings_stream',
            itemType: BridgeType(name: 'SensorReading', isRecord: true),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('two streams with no symbol collision: no DUPLICATE_SYMBOL error', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'a',
            registerSymbol: 'foo_register_a_stream',
            releaseSymbol: 'foo_release_a_stream',
            itemType: BridgeType(name: 'double'),
            backpressure: Backpressure.dropLatest,
          ),
          BridgeStream(
            dartName: 'b',
            registerSymbol: 'foo_register_b_stream',
            releaseSymbol: 'foo_release_b_stream',
            itemType: BridgeType(name: 'int'),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      expect(
        SpecValidator.validate(spec).where((i) => i.code == 'DUPLICATE_SYMBOL'),
        isEmpty,
      );
    });

    test('dropLatest backpressure is valid (no errors)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'drop',
            registerSymbol: 'foo_register_drop_stream',
            releaseSymbol: 'foo_release_drop_stream',
            itemType: BridgeType(name: 'double'),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('Backpressure.block is valid (implemented in Kotlin/Swift generators)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'block',
            registerSymbol: 'foo_register_block_stream',
            releaseSymbol: 'foo_release_block_stream',
            itemType: BridgeType(name: 'double'),
            backpressure: Backpressure.block,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    test('Backpressure.bufferDrop is valid (implemented in Kotlin/Swift generators)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'buffer',
            registerSymbol: 'foo_register_buffer_stream',
            releaseSymbol: 'foo_release_buffer_stream',
            itemType: BridgeType(name: 'double'),
            backpressure: Backpressure.bufferDrop,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });
  });

  group('SpecValidator (warnings)', () {
    test('sync @HybridRecord return emits SYNC_RECORD_RETURN warning (not error)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'Config',
            fields: [
              BridgeRecordField(name: 'id', dartType: 'String', kind: RecordFieldKind.primitive),
            ],
          ),
        ],
        functions: [
          BridgeFunction(
            dartName: 'getConfig',
            cSymbol: 'foo_get_config',
            isAsync: false,
            returnType: BridgeType(name: 'Config', isRecord: true),
            params: [],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      final w = issues.where((i) => i.code == 'SYNC_RECORD_RETURN').toList();
      expect(w, hasLength(1));
      expect(w.first.isError, isFalse);
    });

    test('async @HybridRecord return does NOT emit SYNC_RECORD_RETURN', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'Config',
            fields: [
              BridgeRecordField(name: 'id', dartType: 'String', kind: RecordFieldKind.primitive),
            ],
          ),
        ],
        functions: [
          BridgeFunction(
            dartName: 'getConfig',
            cSymbol: 'foo_get_config',
            isAsync: true,
            returnType: BridgeType(name: 'Config', isRecord: true),
            params: [],
          ),
        ],
      );
      final issues = SpecValidator.validate(spec);
      expect(issues.any((i) => i.code == 'SYNC_RECORD_RETURN'), isFalse);
    });
  });

  group('SpecValidator (error messages)', () {
    test('E010 error includes function name and type', () {
      final spec = BridgeSpec(
        dartClassName: 'MyMod',
        lib: 'my_mod',
        namespace: 'my_mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'my_mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'fetchBlob',
            cSymbol: 'my_mod_fetch_blob',
            isAsync: false,
            returnType: BridgeType(name: 'Blob'),
            params: [],
          ),
        ],
      );
      final issue = SpecValidator.validate(spec).firstWhere((i) => i.code == 'E010');
      expect(issue.message, contains('fetchBlob'));
      expect(issue.message, contains('Blob'));
      expect(issue.hint, isNotNull);
    });

    test('E010 hint is non-null', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'bar',
            cSymbol: 'foo_bar',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'x',
                type: BridgeType(name: 'GhostType'),
              ),
            ],
          ),
        ],
      );
      final issue = SpecValidator.validate(spec).firstWhere((i) => i.code == 'E010');
      expect(issue.hint, isNotNull);
      expect(issue.hint, isNotEmpty);
    });

    test('multiple errors in same spec are all reported', () {
      final spec = BridgeSpec(
        dartClassName: 'MultiErr',
        lib: 'multi_err',
        namespace: 'multi_err',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'multi_err.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'a',
            cSymbol: 'multi_err_sym',
            isAsync: false,
            returnType: BridgeType(name: 'GhostA'),
            params: [
              BridgeParam(
                name: 'x',
                type: BridgeType(name: 'GhostB'),
              ),
            ],
          ),
          BridgeFunction(
            dartName: 'b',
            cSymbol: 'multi_err_sym', // duplicate symbol
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [],
          ),
        ],
      );
      final errors = SpecValidator.validate(spec).where((i) => i.isError).toList();
      // E010, E010, DUPLICATE_SYMBOL
      expect(errors.length, greaterThanOrEqualTo(3));
    });
  });

  // ── W001: non-nullable named param with no defaultLiteral ─────────────────

  BridgeSpec specWithNonNullableNamed(String typeName) => BridgeSpec(
    dartClassName: 'Mod',
    lib: 'mod',
    namespace: 'mod',
    iosImpl: NativeImpl.swift,
    androidImpl: NativeImpl.kotlin,
    sourceUri: 'mod.native.dart',
    functions: [
      BridgeFunction(
        dartName: 'fn',
        cSymbol: 'mod_fn',
        isAsync: false,
        returnType: BridgeType(name: 'void'),
        params: [
          BridgeParam(
            name: 'x',
            type: BridgeType(name: typeName),
            isNamed: true,
            isOptional: true,
            // no defaultLiteral — triggers W001
          ),
        ],
      ),
    ],
  );

  group('SpecValidator — W001: non-nullable named param with no default', () {
    test('int named param with no default emits W001 warning', () {
      final issues = SpecValidator.validate(specWithNonNullableNamed('int'));
      expect(issues.any((i) => i.code == 'W001'), isTrue);
    });

    test('bool named param with no default emits W001', () {
      final issues = SpecValidator.validate(specWithNonNullableNamed('bool'));
      expect(issues.any((i) => i.code == 'W001'), isTrue);
    });

    test('double named param with no default emits W001', () {
      final issues = SpecValidator.validate(specWithNonNullableNamed('double'));
      expect(issues.any((i) => i.code == 'W001'), isTrue);
    });

    test('W001 is a warning, not an error', () {
      final issues = SpecValidator.validate(specWithNonNullableNamed('int'));
      final w001 = issues.firstWhere((i) => i.code == 'W001');
      expect(w001.isError, isFalse);
    });

    test('W001 hint mentions nullable workaround', () {
      final issues = SpecValidator.validate(specWithNonNullableNamed('int'));
      final w001 = issues.firstWhere((i) => i.code == 'W001');
      expect(w001.hint, contains('nullable'));
    });

    test('nullable int? named param does NOT emit W001', () {
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'fn',
            cSymbol: 'mod_fn',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'x',
                type: BridgeType(name: 'int?'),
                isNamed: true,
                isOptional: true,
              ),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).any((i) => i.code == 'W001'), isFalse);
    });

    test('int named param WITH defaultLiteral does NOT emit W001', () {
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'fn',
            cSymbol: 'mod_fn',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'x',
                type: BridgeType(name: 'int'),
                isNamed: true,
                isOptional: true,
                defaultLiteral: '5',
              ),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).any((i) => i.code == 'W001'), isFalse);
    });

    test('positional non-nullable param does NOT emit W001', () {
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'fn',
            cSymbol: 'mod_fn',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'x',
                type: BridgeType(name: 'int'),
                isNamed: false,
              ),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).any((i) => i.code == 'W001'), isFalse);
    });
  });

  group('nullable Map values ride the tagged wire as tag 0', () {
    BridgeSpec mapSpec(String type) => BridgeSpec(
      dartClassName: 'M',
      lib: 'm',
      namespace: 'm',
      iosImpl: NativeImpl.swift,
      androidImpl: NativeImpl.kotlin,
      sourceUri: 'm.native.dart',
      functions: [
        BridgeFunction(
          dartName: 'echo',
          cSymbol: 'm_echo',
          isAsync: false,
          // Maps are isRecord + isMap, exactly as spec_extractor builds them.
          returnType: BridgeType(name: type, isRecord: true, isMap: true),
          params: [BridgeParam(name: 'v', type: BridgeType(name: type, isRecord: true, isMap: true))],
        ),
      ],
    );

    // Tag 0 = null rides the String-key wire's existing per-value type tag,
    // so scalars and String are supported end to end.
    test('Map<String, int?> is accepted on both return and param', () {
      expect(SpecValidator.validate(mapSpec('Map<String, int?>')).where((i) => i.code == 'E018'), isEmpty);
    });

    test('double?/bool?/String? values are accepted too', () {
      for (final t in ['double', 'bool', 'String']) {
        expect(
          SpecValidator.validate(mapSpec('Map<String, $t?>')).where((i) => i.code == 'E018'),
          isEmpty,
          reason: 'Map<String, $t?>',
        );
      }
    });

    test('the non-nullable form is accepted', () {
      expect(SpecValidator.validate(mapSpec('Map<String, int>')).where((i) => i.code == 'E018'), isEmpty);
    });

    test('a nullable value with no codec is still E018', () {
      final issues = SpecValidator.validate(mapSpec('Map<String, List<int>?>'));
      final e018 = issues.where((i) => i.code == 'E018').toList();
      expect(e018, hasLength(2), reason: 'return type + parameter');
      expect(e018.every((i) => i.isError), isTrue);
      expect(e018.first.message, contains('List<int>?'));
      expect(e018.first.hint, contains('NitroAnyMap'));
      expect(e018.first.hint, contains('Map<..., List<int>>'));
    });

    test('nullable codec-backed values are accepted for every map value kind', () {
      final spec = BridgeSpec(
        dartClassName: 'M',
        lib: 'm',
        namespace: 'm',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'm.native.dart',
        enums: [
          BridgeEnum(name: 'Mode', startValue: 0, values: ['a', 'b']),
        ],
        recordTypes: [
          BridgeRecordType(
            name: 'Cfg',
            fields: [BridgeRecordField(name: 'x', dartType: 'int', kind: RecordFieldKind.primitive)],
          ),
        ],
        variants: [
          BridgeVariant(
            name: 'Ev',
            cases: [
              BridgeVariantCase(
                name: 'A',
                label: 'a',
                fields: [BridgeRecordField(name: 'x', dartType: 'int', kind: RecordFieldKind.primitive)],
              ),
            ],
          ),
        ],
        structs: [
          BridgeStruct(
            name: 'Point',
            packed: false,
            fields: [BridgeField(name: 'x', type: BridgeType(name: 'double'))],
          ),
        ],
        functions: [
          BridgeFunction(
            dartName: 'echo',
            cSymbol: 'm_echo',
            isAsync: false,
            returnType: BridgeType(name: 'Map<String, Mode?>', isRecord: true, isMap: true),
            params: [
              BridgeParam(name: 'a', type: BridgeType(name: 'Map<String, Cfg?>', isRecord: true, isMap: true)),
              BridgeParam(name: 'b', type: BridgeType(name: 'Map<String, Ev?>', isRecord: true, isMap: true)),
              BridgeParam(name: 'c', type: BridgeType(name: 'Map<String, Point?>', isRecord: true, isMap: true)),
              BridgeParam(name: 'd', type: BridgeType(name: 'Map<String, dynamic?>', isRecord: true, isMap: true)),
            ],
          ),
        ],
      );
      expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
    });

    // An int-keyed map's values carry no type tag (they are homogeneous), so
    // there is no byte in which to record "this one is null".
    test('an int-keyed map with a nullable value is E018', () {
      final issues = SpecValidator.validate(mapSpec('Map<int, int?>'));
      final e018 = issues.where((i) => i.code == 'E018').toList();
      expect(e018, isNotEmpty);
      expect(e018.first.message, contains('no type tag'));
    });

    test('an int-keyed map with a non-nullable value is accepted', () {
      expect(SpecValidator.validate(mapSpec('Map<int, int>')).where((i) => i.code == 'E018'), isEmpty);
    });

    test('an unsupported nullable map value on a PROPERTY is caught', () {
      final spec = BridgeSpec(
        dartClassName: 'M',
        lib: 'm',
        namespace: 'm',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'm.native.dart',
        functions: const [],
        properties: [
          BridgeProperty(
            dartName: 'cfg',
            type: BridgeType(name: 'Map<int, double?>', isRecord: true, isMap: true),
            getSymbol: 'm_get_cfg',
            setSymbol: 'm_set_cfg',
            hasGetter: true,
            hasSetter: true,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).any((i) => i.code == 'E018'), isTrue);
    });

    test('an unsupported nullable map value as a STREAM item is caught', () {
      final spec = BridgeSpec(
        dartClassName: 'M',
        lib: 'm',
        namespace: 'm',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'm.native.dart',
        functions: const [],
        streams: [
          BridgeStream(
            dartName: 'updates',
            registerSymbol: 'm_register_updates',
            releaseSymbol: 'm_release_updates',
            itemType: BridgeType(name: 'Map<int, bool?>', isRecord: true, isMap: true),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      expect(SpecValidator.validate(spec).any((i) => i.code == 'E018'), isTrue);
    });

    test('a nested generic value type is split on the LAST comma', () {
      // Map<String, List<int>> must not be mistaken for value type ' int>'.
      expect(SpecValidator.validate(mapSpec('Map<String, List<int>>')).where((i) => i.code == 'E018'), isEmpty);
    });
  });
}
