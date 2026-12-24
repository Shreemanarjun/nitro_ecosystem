// End-to-end generator coverage for the previously unsupported stream item
// shapes: Map<String, V>, NitroAnyMap, AnyNativeObject, and @HybridStruct
// (including nullable and compound-field variants).
//
// The tests deliberately assert the emitted codecs, JNI signatures, C++ emit
// bodies and Swift shim bodies — not just Dart declarations — so a missing
// platform branch fails here instead of only at runtime on a device.

import 'package:nitro_generator/src/bridge_item_kind.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_bridge_generator.dart';
import 'package:nitro_generator/src/generators/languages/cpp_native/cpp_interface_generator.dart';
import 'package:nitro_generator/src/generators/languages/dart/dart_ffi_generator.dart';
import 'package:nitro_generator/src/generators/languages/kotlin/kotlin_generator.dart';
import 'package:nitro_generator/src/generators/languages/swift/swift_generator.dart';
import 'package:nitro_generator/src/generators/languages/web/web_bridge_generator.dart';
import 'package:test/test.dart';
import 'test_utils.dart';

BridgeStream _stream(String name, BridgeType itemType) => BridgeStream(
  dartName: name,
  registerSymbol: 'mod_register_${name}_stream',
  releaseSymbol: 'mod_release_${name}_stream',
  itemType: itemType,
  backpressure: Backpressure.dropLatest,
);

BridgeSpec _mixedSpec(
  String streamName,
  BridgeType itemType, {
  List<BridgeStruct> structs = const [],
}) => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  macosImpl: NativeImpl.cpp,
  webImpl: NativeImpl.wasm,
  sourceUri: 'mod.native.dart',
  structs: structs,
  streams: [_stream(streamName, itemType)],
);

BridgeSpec _swiftSpec(
  BridgeType itemType, {
  List<BridgeStruct> structs = const [],
}) => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  macosImpl: NativeImpl.swift,
  sourceUri: 'mod.native.dart',
  structs: structs,
  streams: [_stream('events', itemType)],
);

BridgeSpec _cppDirectSpec(BridgeType itemType, {List<BridgeStruct> structs = const []}) => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.cpp,
  macosImpl: NativeImpl.cpp,
  windowsImpl: NativeImpl.cpp,
  linuxImpl: NativeImpl.cpp,
  sourceUri: 'mod.native.dart',
  structs: structs,
  streams: [_stream('events', itemType)],
);

final _pointStruct = BridgeStruct(
  name: 'Point',
  packed: false,
  fields: [
    BridgeField(name: 'x', type: BridgeType(name: 'double')),
    BridgeField(name: 'y', type: BridgeType(name: 'double')),
  ],
);

final _compoundStruct = BridgeStruct(
  name: 'Point',
  packed: false,
  fields: [
    BridgeField(name: 'label', type: BridgeType(name: 'String')),
    BridgeField(name: 'bytes', type: BridgeType(name: 'Uint8List')),
  ],
);

final _mapType = BridgeType(
  name: 'Map<String, int>',
  isRecord: true,
  isMap: true,
);

final _nullableMapType = BridgeType(
  name: 'Map<String, int>?',
  isRecord: true,
  isMap: true,
  isNullable: true,
);

final _anyMapType = BridgeType(name: 'NitroAnyMap', isAnyMap: true);
final _nullableAnyMapType = BridgeType(name: 'NitroAnyMap?', isAnyMap: true, isNullable: true);
final _anyObjectType = BridgeType(name: 'AnyNativeObject', isAnyNativeObject: true);
final _nullableAnyObjectType = BridgeType(
  name: 'AnyNativeObject?',
  isAnyNativeObject: true,
  isNullable: true,
);
final _nullablePointType = BridgeType(name: 'Point?', isNullable: true);

String _swiftShimBody(String cpp) {
  final start = cpp.indexOf('static bool _emit_events_to_dart(');
  expect(start, isNot(-1), reason: 'Swift shim emit helper not found');
  final end = cpp.indexOf('\n}\n', start);
  expect(end, isNot(-1), reason: 'Swift shim helper end not found');
  return cpp.substring(start, end + 3);
}

void main() {
  group('Stream item validation & canonical classification', () {
    test('Map<String, V> and NitroAnyMap streams are accepted, nullable included', () {
      for (final item in [_mapType, _nullableMapType, _anyMapType, _nullableAnyMapType]) {
        final issues = SpecValidator.validate(_mixedSpec('events', item));
        expect(issues.where((i) => i.isError), isEmpty, reason: item.name);
        expect(issues.where((i) => i.code == 'E011'), isEmpty, reason: item.name);
        expect(issues.where((i) => i.code == 'W005'), isEmpty, reason: 'stale W005 must be gone');
      }
    });

    test('Map stream validation still enforces E003/E008/E018 rules', () {
      final nested = BridgeType(name: 'Map<String, Map<String, int>>', isRecord: true, isMap: true);
      expect(
        SpecValidator.validate(_mixedSpec('events', nested)).where((i) => i.code == 'E003' && i.isError),
        isNotEmpty,
      );

      final nonFlat = BridgeStruct(
        name: 'Thing',
        packed: false,
        fields: [BridgeField(name: 'b', type: BridgeType(name: 'Uint8List'))],
      );
      final badMap = BridgeType(name: 'Map<String, Thing>', isRecord: true, isMap: true);
      expect(
        SpecValidator.validate(_mixedSpec('events', badMap, structs: [nonFlat])).where((i) => i.code == 'E008' && i.isError),
        isNotEmpty,
      );

      final nullableValueMap = BridgeType(name: 'Map<String, int?>', isRecord: true, isMap: true);
      expect(SpecValidator.validate(_mixedSpec('events', nullableValueMap)).where((i) => i.isError), isEmpty);

      final nullableKeyMap = BridgeType(name: 'Map<String?, int>', isRecord: true, isMap: true);
      final badKeyIssues = SpecValidator.validate(_mixedSpec('events', nullableKeyMap)).where((i) => i.code == 'E011' && i.isError).toList();
      expect(badKeyIssues, isNotEmpty);
      expect(badKeyIssues.single.message, contains('Map<String?, int>'));
    });

    test('flattened struct map values remain valid', () {
      final flat = BridgeStruct(
        name: 'Flat',
        packed: false,
        fields: [BridgeField(name: 'x', type: BridgeType(name: 'double'))],
      );
      final map = BridgeType(name: 'Map<String, Flat>', isRecord: true, isMap: true);
      expect(SpecValidator.validate(_mixedSpec('events', map, structs: [flat])).where((i) => i.isError), isEmpty);
    });

    test('map stream values must have a map codec', () {
      BridgeSpec specFor(String valueType) => BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        enums: [
          BridgeEnum(name: 'Mode', startValue: 0, values: ['a', 'b']),
        ],
        recordTypes: [
          BridgeRecordType(
            name: 'Config',
            fields: [BridgeRecordField(name: 'x', dartType: 'int', kind: RecordFieldKind.primitive)],
          ),
          BridgeRecordType(
            name: 'Pair',
            isTuple: true,
            fields: [BridgeRecordField(name: 'field0', dartType: 'int', kind: RecordFieldKind.primitive)],
          ),
        ],
        variants: [
          BridgeVariant(
            name: 'Payload',
            cases: [
              BridgeVariantCase(
                name: 'Click',
                label: 'click',
                fields: [BridgeRecordField(name: 'x', dartType: 'int', kind: RecordFieldKind.primitive)],
              ),
            ],
          ),
        ],
        structs: [
          BridgeStruct(
            name: 'Flat',
            packed: false,
            fields: [BridgeField(name: 'x', type: BridgeType(name: 'double'))],
          ),
        ],
        streams: [
          _stream('events', BridgeType(name: 'Map<String, $valueType>', isRecord: true, isMap: true)),
        ],
      );

      for (final supported in ['int', 'double', 'bool', 'String', 'dynamic', 'Mode', 'Config', 'Payload', 'Flat']) {
        final issues = SpecValidator.validate(specFor(supported));
        expect(issues.where((i) => i.isError), isEmpty, reason: supported);
      }
      for (final unsupported in ['List<int>', 'Set<int>', 'DateTime', 'Uint8List', 'NitroAnyMap', 'Pair']) {
        final issues = SpecValidator.validate(specFor(unsupported)).where((i) => i.code == 'E011' && i.isError).toList();
        expect(issues, isNotEmpty, reason: unsupported);
        expect(issues.single.message, contains(unsupported), reason: unsupported);
      }
      // Nullable values still ride E018, not a duplicate map-codec error.
      expect(SpecValidator.validate(specFor('Config?')).where((i) => i.code == 'E011'), isEmpty);
    });

    test('Map<String, dynamic> streams encode dynamic values as JSON without changing Map<String, String>', () {
      final dynamicMap = BridgeType(name: 'Map<String, dynamic>', isRecord: true, isMap: true);
      final stringMap = BridgeType(name: 'Map<String, String>', isRecord: true, isMap: true);

      final ktDynamic = KotlinGenerator.generate(_mixedSpec('events', dynamicMap));
      expect(ktDynamic, contains('private fun nitroJsonQuote(s: String)'));
      expect(ktDynamic, contains('private fun nitroJsonEncode(v: Any?)'));
      expect(ktDynamic, contains('private class NitroJsonParser'));
      expect(ktDynamic, contains('nitroEncodeMap(item, 4) { o, v -> o.putString(nitroJsonEncode(v)) }'));
      final ktString = KotlinGenerator.generate(_mixedSpec('events', stringMap));
      expect(ktString, contains('nitroEncodeMap(item, 4) { o, v -> o.putString(v) }'));
      expect(ktString, isNot(contains('nitroJsonEncode')));

      final swiftDynamic = SwiftGenerator.generate(_swiftSpec(dynamicMap));
      expect(swiftDynamic, contains('private func _nitroJSONString(_ v: Any) -> String'));
      expect(swiftDynamic, contains('private func _nitroJSONParse(_ s: String) -> Any'));
      expect(swiftDynamic, contains('JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed])'));
      expect(swiftDynamic, contains('_nitroEncodeMap(item, 4) { w, v in w.writeString(_nitroJSONString(v)) }'));
      final swiftString = SwiftGenerator.generate(_swiftSpec(stringMap));
      expect(swiftString, contains('_nitroEncodeMap(item, 4) { w, v in w.writeString(v) }'));
      expect(swiftString, isNot(contains('_nitroJSONString')));

      final dart = DartFfiGenerator.generateFfiLibrary(_mixedSpec('events', dynamicMap));
      expect(dart, contains('if (tag == 0) { v = null; }'));
      expect(dart, contains('jsonDecode(vs)'));
    });

    test('unsupported stream item shapes are rejected with E011 instead of emitting broken bridges', () {
      final cases = <String, BridgeType>{
        'int-key map': BridgeType(name: 'Map<int, int>'),
        'list': BridgeType(
          name: 'List<int>',
          isRecord: true,
          recordListItemType: 'int',
          recordListItemIsPrimitive: true,
        ),
        'tuple': BridgeType(name: 'Pair', isRecord: true, isTuple: true),
        'custom type': BridgeType(name: 'Color'),
      };
      for (final entry in cases.entries) {
        final spec = BridgeSpec(
          dartClassName: 'Mod',
          lib: 'mod',
          namespace: 'mod',
          iosImpl: NativeImpl.swift,
          androidImpl: NativeImpl.kotlin,
          sourceUri: 'mod.native.dart',
          customTypes: const [BridgeCustomType(name: 'Color', codecClass: 'ColorCodec', encodedSize: 4)],
          streams: [_stream('events', entry.value)],
        );
        expect(
          SpecValidator.validate(spec).where((i) => i.code == 'E011' && i.isError),
          isNotEmpty,
          reason: entry.key,
        );
      }
    });

    test('classifyBridgeItem separates maps, any-maps and AnyNativeObject from records', () {
      final spec = _mixedSpec('events', _mapType);
      expect(classifyBridgeItem(_mapType, spec), BridgeItemKind.map);
      expect(classifyBridgeItem(_nullableMapType, spec), BridgeItemKind.mapNullable);
      expect(classifyBridgeItem(_anyMapType, spec), BridgeItemKind.anyMap);
      expect(classifyBridgeItem(_nullableAnyMapType, spec), BridgeItemKind.anyMapNullable);
      expect(classifyBridgeItem(_anyObjectType, spec), BridgeItemKind.anyNativeObject);
      expect(classifyBridgeItem(_nullableAnyObjectType, spec), BridgeItemKind.anyNativeObjectNullable);
      expect(classifyBridgeItem(_mapType, spec).isNullable, isFalse);
      expect(classifyBridgeItem(_nullableMapType, spec).isNullable, isTrue);
    });
  });

  group('Dart FFI native generation', () {
    test('Map stream emits decoder call and its generated helper definition', () {
      final out = DartFfiGenerator.generateFfiLibrary(_mixedSpec('events', _mapType));
      expect(out, contains('Stream<Map<String, int>> get events'));
      expect(out, contains('return _nitroDecodeMapBinaryInt(rawPtr)'));
      expect(out, contains('Map<String, int> _nitroDecodeMapBinaryInt(Pointer<Uint8> ptr)'));
      expect(out, contains('_nitroFree(rawPtr)'));
    });

    test('nullable Map stream keeps nullable decode and helper emission', () {
      final out = DartFfiGenerator.generateFfiLibrary(_mixedSpec('events', _nullableMapType));
      expect(out, contains('Stream<Map<String, int>?> get events'));
      expect(out, contains('_nitroDecodeMapBinaryInt(rawPtr)'));
      expect(out, contains('Map<String, int> _nitroDecodeMapBinaryInt(Pointer<Uint8> ptr)'));
      expect(out, contains('if (message == null) { return null; }'));
    });

    test('NitroAnyMap stream decodes through nitroAnyMapFromNative and frees', () {
      final out = DartFfiGenerator.generateFfiLibrary(_mixedSpec('events', _anyMapType));
      expect(out, contains('Stream<NitroAnyMap> get events'));
      expect(out, contains('nitroAnyMapFromNative(rawPtr)'));
      expect(out, contains('_nitroFree(rawPtr)'));
      expect(out, isNot(contains('message as NitroAnyMap')));
    });

    test('nullable NitroAnyMap stream null path is explicit', () {
      final out = DartFfiGenerator.generateFfiLibrary(_mixedSpec('events', _nullableAnyMapType));
      expect(out, contains('Stream<NitroAnyMap?> get events'));
      expect(out, contains('if (message == null) { return null; }'));
      expect(out, contains('nitroAnyMapFromNative(rawPtr)'));
    });

    test('nullable struct stream still opens a nullable proxy', () {
      final out = DartFfiGenerator.generateFfiLibrary(_mixedSpec('events', _nullablePointType, structs: [_pointStruct]));
      expect(out, contains('NitroRuntime.openStream<PointProxy?>'));
      expect(out, contains('Stream<Point?> get events'));
    });

    test('Map and NitroAnyMap params still allocate the Arena their encoders use', () {
      final map = BridgeType(name: 'Map<String, int>', isRecord: true, isMap: true);
      final anyMap = BridgeType(name: 'NitroAnyMap', isAnyMap: true);
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        webImpl: NativeImpl.wasm,
        sourceUri: 'mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'echoMap',
            cSymbol: 'mod_echo_map',
            isAsync: false,
            returnType: map,
            params: [BridgeParam(name: 'value', type: map)],
          ),
          BridgeFunction(
            dartName: 'echoAnyMapAsync',
            cSymbol: 'mod_echo_any_map_async',
            isAsync: true,
            returnType: BridgeType(name: 'NitroAnyMap', isAnyMap: true, isFuture: true),
            params: [BridgeParam(name: 'value', type: anyMap)],
          ),
        ],
      );
      final out = DartFfiGenerator.generateFfiLibrary(spec);
      expect(out, contains('_nitroEncodeMapBinaryInt(value, arena)'));
      expect(out, contains('withArena((arena) {'));
      expect(out, contains('value.toNative(arena)'));
      expect(out, contains('final arena = Arena();'));
    });
  });

  group('Web bridge generation', () {
    test('Map stream decodes via generated map helper with isMap preserved', () {
      final out = WebBridgeGenerator.generate(_mixedSpec('events', _mapType));
      expect(out, contains('Stream<Map<String, int>> get events'));
      expect(out, contains('_nitroDecodeMapBytesStringInt(_framed)'));
      expect(out, contains('Map<String, int> _nitroDecodeMapBytesStringInt(Uint8List framed)'));
      expect(out, isNot(contains('Map<String, int>RecordExt')));
    });

    test('NitroAnyMap stream decodes framed NitroAnyMap instead of casting', () {
      final out = WebBridgeGenerator.generate(_mixedSpec('events', _anyMapType));
      expect(out, contains('Stream<NitroAnyMap> get events'));
      expect(out, contains('NitroAnyMap.readFrom(RecordReader.fromFramedBytes(_framed))'));
      expect(out, isNot(contains('message as NitroAnyMap')));
    });

    test('nullable Map / NitroAnyMap streams return null for null event', () {
      for (final entry
          in {
            'map': (_nullableMapType, 'Map<String, int>?'),
            'anymap': (_nullableAnyMapType, 'NitroAnyMap?'),
          }.entries) {
        final out = WebBridgeGenerator.generate(_mixedSpec('events', entry.value.$1));
        expect(out, contains('Stream<${entry.value.$2}> get events'), reason: entry.key);
        expect(out, contains('if (message == null) { return null; }'), reason: entry.key);
      }
    });

    test('struct stream calls generated release symbol instead of freeing only the shell', () {
      final out = WebBridgeGenerator.generate(_mixedSpec('events', BridgeType(name: 'Point'), structs: [_pointStruct]));
      expect(out, contains("_m.call('mod_release_Point', [_ptr.toJS])"));
      expect(out, contains('_nitroReadStructPoint(_m, _ptr)'));
    });
  });

  group('Swift generation', () {
    test('Map stream emits map codec helper, pointer callback and encoder sink', () {
      final out = SwiftGenerator.generate(_swiftSpec(_mapType));
      expect(out, contains('var events: AnyPublisher<[String: Int64], Never> { get }'));
      expect(out, contains('emitCb: @convention(c) (Int64, UnsafeMutablePointer<UInt8>?) -> Bool'));
      expect(out, contains('private func _nitroEncodeMap<V>'));
      expect(out, contains('let raw = _nitroEncodeMap(item, 1) { w, v in w.writeInt(v) }'));
      expect(out, contains('if let raw { free(UnsafeMutableRawPointer(raw)) }'));
      expect(out, isNot(contains('let raw = item.toNative()')));
    });

    test('nullable Map stream guards nil, posts nil and encodes non-null', () {
      final out = SwiftGenerator.generate(_swiftSpec(_nullableMapType));
      expect(out, contains('var events: AnyPublisher<[String: Int64]?, Never> { get }'));
      expect(out, contains('guard let item = item else {'));
      expect(out, contains('emitCb(dartPort, nil)'));
      expect(out, contains('let raw = _nitroEncodeMap(item, 1)'));
    });

    test('NitroAnyMap stream emits any-map codec helper and encoder sink', () {
      final out = SwiftGenerator.generate(_swiftSpec(_anyMapType));
      expect(out, contains('var events: AnyPublisher<[String: Any], Never> { get }'));
      expect(out, contains('private func _nitroEncodeAnyMapBinary'));
      expect(out, contains('let raw = _nitroEncodeAnyMapBinary(item)'));
      expect(out, contains('emitCb: @convention(c) (Int64, UnsafeMutablePointer<UInt8>?) -> Bool'));
    });

    test('nullable NitroAnyMap stream guards nil', () {
      final out = SwiftGenerator.generate(_swiftSpec(_nullableAnyMapType));
      expect(out, contains('var events: AnyPublisher<[String: Any]?, Never> { get }'));
      expect(out, contains('guard let item = item else {'));
    });

    test('AnyNativeObject stream protocol is Int64 / Int64? in Swift and C++ module protocols', () {
      expect(
        SwiftGenerator.generate(_swiftSpec(_anyObjectType)),
        contains('var events: AnyPublisher<Int64, Never> { get }'),
      );
      expect(
        SwiftGenerator.generate(_swiftSpec(_nullableAnyObjectType)),
        contains('var events: AnyPublisher<Int64?, Never> { get }'),
      );
      expect(
        SwiftGenerator.generate(_cppDirectSpec(_anyObjectType)),
        contains('var events: AnyPublisher<Int64, Never> { get }'),
      );
      expect(
        SwiftGenerator.generate(_cppDirectSpec(_nullableAnyObjectType)),
        contains('var events: AnyPublisher<Int64?, Never> { get }'),
      );
    });

    test('nullable struct stream sink guards nil and C++ shim posts kNull for nil pointer', () {
      final swift = SwiftGenerator.generate(_swiftSpec(_nullablePointType, structs: [_pointStruct]));
      expect(swift, contains('var events: AnyPublisher<Point?, Never> { get }'));
      expect(swift, contains('guard let item = item else {'));
      expect(swift, contains('emitCb(dartPort, nil)'));

      final cpp = CppBridgeGenerator.generate(_mixedSpec('events', _nullablePointType, structs: [_pointStruct]));
      final body = _swiftShimBody(cpp);
      expect(body, contains('if (item == nullptr) { obj.type = Dart_CObject_kNull; }'));
      expect(body, contains('else { obj.type = Dart_CObject_kInt64; obj.value.as_int64 = (intptr_t)item; }'));
    });

    test('Swift struct shadow frees owned String, TypedData and nested fields on failed stream post', () {
      final inner = BridgeStruct(
        name: 'Inner',
        packed: false,
        fields: [
          BridgeField(name: 'label', type: BridgeType(name: 'String')),
          BridgeField(name: 'bytes', type: BridgeType(name: 'Uint8List')),
        ],
      );
      final outer = BridgeStruct(
        name: 'Outer',
        packed: false,
        fields: [
          BridgeField(name: 'note', type: BridgeType(name: 'String?', isNullable: true)),
          BridgeField(name: 'child', type: BridgeType(name: 'Inner')),
          BridgeField(name: 'shared', type: BridgeType(name: 'Uint8List'), zeroCopy: true),
        ],
      );
      final swift = SwiftGenerator.generate(_swiftSpec(BridgeType(name: 'Outer'), structs: [inner, outer]));
      String helperBody(String name) {
        final start = swift.indexOf('static func freeOwnedFields(_ ptr: UnsafeMutablePointer<_${name}C>)');
        expect(start, isNot(-1), reason: '$name freeOwnedFields missing');
        return swift.substring(start, swift.indexOf('\n  }', start));
      }

      final outerBody = helperBody('Outer');
      expect(outerBody, contains('if let v = ptr.pointee.note { free(v); ptr.pointee.note = nil }'));
      expect(outerBody, contains('_InnerC.freeOwnedFields(v)'));
      expect(outerBody, contains('v.deallocate()'));
      expect(outerBody, isNot(contains('shared')), reason: 'zero-copy buffers are borrowed, not owned');

      final innerBody = helperBody('Inner');
      expect(innerBody, contains('if let v = ptr.pointee.label { free(v); ptr.pointee.label = nil }'));
      expect(innerBody, contains('if let v = ptr.pointee.bytes { v.deallocate(); ptr.pointee.bytes = nil }'));

      final failStart = swift.indexOf('if !emitCb(dartPort, UnsafeMutableRawPointer(ptr)) {');
      expect(failStart, isNot(-1));
      final failBody = swift.substring(failStart, swift.indexOf('ModRegistry._eventsCancellables', failStart));
      expect(failBody, contains('_OuterC.freeOwnedFields(ptr)'));
      expect(failBody.indexOf('_OuterC.freeOwnedFields(ptr)'), lessThan(failBody.indexOf('ptr.deallocate()')));
    });

    test('Swift shim handles AnyNativeObject non-null / nullable and pointer-backed maps', () {
      final nonNull = _swiftShimBody(CppBridgeGenerator.generate(_mixedSpec('events', _anyObjectType)));
      expect(nonNull, contains('static bool _emit_events_to_dart(int64_t dartPort, int64_t item)'));
      expect(nonNull, contains('obj.type = Dart_CObject_kInt64;'));
      expect(nonNull, contains('obj.value.as_int64 = (int64_t)item;'));

      final nullable = _swiftShimBody(CppBridgeGenerator.generate(_mixedSpec('events', _nullableAnyObjectType)));
      expect(nullable, contains('static bool _emit_events_to_dart(int64_t dartPort, const int64_t* item)'));
      expect(nullable, contains('if (item == nullptr) { obj.type = Dart_CObject_kNull; }'));
      expect(nullable, contains('*item'));

      for (final item in [_mapType, _nullableMapType, _anyMapType, _nullableAnyMapType]) {
        final body = _swiftShimBody(CppBridgeGenerator.generate(_mixedSpec('events', item)));
        expect(body, contains('static bool _emit_events_to_dart(int64_t dartPort, void* item)'), reason: item.name);
        expect(body, contains('obj.type = Dart_CObject_kInt64;'), reason: item.name);
        expect(body, contains('(intptr_t)item'), reason: item.name);
        if (item.isNullable) {
          expect(body, contains('if (item == nullptr) { obj.type = Dart_CObject_kNull; }'), reason: item.name);
        }
      }
    });
  });

  group('Kotlin & JNI generation', () {
    const jniEmit = 'JNIEXPORT jboolean JNICALL Java_nitro_mod_1module_ModJniBridge_emit_1events';

    test('Map stream encodes to ByteArray and emits map codec helpers', () {
      final out = KotlinGenerator.generate(_mixedSpec('events', _mapType));
      expect(out, contains('val events: Flow<Map<String, Long>>'));
      expect(out, contains('external fun emit_events(dartPort: Long, item: ByteArray): Boolean'));
      expect(out, contains('emit_events(dartPort, nitroEncodeMap(item, 1)'));
      expect(out, contains('private inline fun <V : Any> nitroEncodeMap'));
      expect(out, contains('NitroRecordOut'));
    });

    test('nullable Map stream keeps ByteArray? and null-safe encoding', () {
      final out = KotlinGenerator.generate(_mixedSpec('events', _nullableMapType));
      expect(out, contains('val events: Flow<Map<String, Long>?>'));
      expect(out, contains('external fun emit_events(dartPort: Long, item: ByteArray?): Boolean'));
      expect(out, contains('item?.let { nitroEncodeMap(it, 1)'));
    });

    test('Map stream with a local variant value still emits RecordReader/RecordWriter helpers', () {
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        variants: [
          BridgeVariant(
            name: 'Choice',
            cases: [
              BridgeVariantCase(
                name: 'Accepted',
                label: 'accepted',
                fields: [BridgeRecordField(name: 'id', dartType: 'String', kind: RecordFieldKind.primitive)],
              ),
              BridgeVariantCase(name: 'Rejected', label: 'rejected', fields: []),
            ],
          ),
        ],
        streams: [
          _stream('events', BridgeType(name: 'Map<String, Choice>', isRecord: true, isMap: true)),
        ],
      );
      final out = KotlinGenerator.generate(spec);
      expect(out, contains('sealed class Choice'));
      expect(out, contains('val events: Flow<Map<String, Choice>>'));
      expect(out, contains('class RecordReader(val buf: java.nio.ByteBuffer)'));
      expect(out, contains('class RecordWriter {'));
      expect(out, contains('fun fromReader(r: RecordReader): Choice'));
      expect(out, contains('fun writeFields(_nitroW: RecordWriter)'));
    });

    test('NitroAnyMap stream encodes through NitroAnyMapCodec and emits the helper', () {
      final out = KotlinGenerator.generate(_mixedSpec('events', _anyMapType));
      expect(out, contains('val events: Flow<Map<String, Any?>>'));
      expect(out, contains('external fun emit_events(dartPort: Long, item: ByteArray): Boolean'));
      expect(out, contains('emit_events(dartPort, NitroAnyMapCodec.encode(item))'));
      expect(out, contains('private object NitroAnyMapCodec'));

      final nullable = KotlinGenerator.generate(_mixedSpec('events', _nullableAnyMapType));
      expect(nullable, contains('val events: Flow<Map<String, Any?>?>'));
      expect(nullable, contains('external fun emit_events(dartPort: Long, item: ByteArray?): Boolean'));
      expect(nullable, contains('NitroAnyMapCodec.encode(it)'));
    });

    test('AnyNativeObject stream declares Long / Long? and JNI posts int64 / null', () {
      final nonNullKt = KotlinGenerator.generate(_mixedSpec('events', _anyObjectType));
      expect(nonNullKt, contains('val events: Flow<Long>'));
      expect(nonNullKt, contains('external fun emit_events(dartPort: Long, item: Long): Boolean'));

      final nonNullCpp = CppBridgeGenerator.generate(_mixedSpec('events', _anyObjectType));
      expect(nonNullCpp, contains('$jniEmit(JNIEnv* env, jobject thiz, jlong dartPort, jlong item)'));
      final nonNullStart = nonNullCpp.indexOf(jniEmit);
      final nonNullBody = nonNullCpp.substring(nonNullStart, nonNullStart + 500);
      expect(nonNullBody, contains('obj.type = Dart_CObject_kInt64;'));
      expect(nonNullBody, contains('obj.value.as_int64 = (int64_t)item;'));

      final nullableKt = KotlinGenerator.generate(_mixedSpec('events', _nullableAnyObjectType));
      expect(nullableKt, contains('val events: Flow<Long?>'));
      expect(nullableKt, contains('external fun emit_events(dartPort: Long, item: Long?): Boolean'));

      final nullableCpp = CppBridgeGenerator.generate(_mixedSpec('events', _nullableAnyObjectType));
      expect(nullableCpp, contains('$jniEmit(JNIEnv* env, jobject thiz, jlong dartPort, jobject item)'));
      final nullableStart = nullableCpp.indexOf(jniEmit);
      final nullableBody = nullableCpp.substring(nullableStart, nullableStart + 900);
      expect(nullableBody, contains('longValue'));
      expect(nullableBody, contains('Dart_CObject_kNull'));
    });

    test('nullable struct stream emits Point?, packs bare struct name and returns kNull for null', () {
      final kt = KotlinGenerator.generate(_mixedSpec('events', _nullablePointType, structs: [_pointStruct]));
      expect(kt, contains('val events: Flow<Point?>'));
      expect(kt, contains('external fun emit_events(dartPort: Long, item: Point?): Boolean'));

      final cpp = CppBridgeGenerator.generate(_mixedSpec('events', _nullablePointType, structs: [_pointStruct]));
      final start = cpp.indexOf(jniEmit);
      final body = cpp.substring(start, start + 1500);
      expect(body, contains('if (item == nullptr) {'));
      expect(body, contains('Dart_CObject_kNull'));
      expect(body, contains('pack_Point_from_jni(env, item)'));
      expect(body, isNot(contains('pack_Point?_from_jni')));
    });

    test('Map and NitroAnyMap streams do not generate record-class JNI caches', () {
      for (final item in [_mapType, _anyMapType]) {
        final cpp = CppBridgeGenerator.generate(_mixedSpec('events', item));
        for (final forbidden in [
          'g_cls_Map<String, int>',
          'g_mid_Map<String, int>_encode',
          'g_cls_NitroAnyMap',
          'g_mid_NitroAnyMap_encode',
          'FindClass("nitro/mod_module/Map<String, int>")',
        ]) {
          expect(cpp, isNot(contains(forbidden)), reason: '${item.name}: $forbidden');
        }
      }
    });

    test('JNI emits map bytes for Map and NitroAnyMap and supports nullable nulls', () {
      for (final item in [_mapType, _anyMapType]) {
        final cpp = CppBridgeGenerator.generate(_mixedSpec('events', item));
        expect(
          cpp,
          contains('$jniEmit(JNIEnv* env, jobject thiz, jlong dartPort, jbyteArray item)'),
          reason: item.name,
        );
        final start = cpp.indexOf(jniEmit);
        final body = cpp.substring(start, start + 700);
        expect(body, contains('GetByteArrayRegion(item, 0, len, (jbyte*)buf)'), reason: item.name);
        expect(body, contains('obj.value.as_int64 = (intptr_t)buf;'), reason: item.name);
      }
      for (final item in [_nullableMapType, _nullableAnyMapType]) {
        final cpp = CppBridgeGenerator.generate(_mixedSpec('events', item));
        expect(cpp, contains('$jniEmit(JNIEnv* env, jobject thiz, jlong dartPort, jbyteArray item)'), reason: item.name);
        final start = cpp.indexOf(jniEmit);
        final body = cpp.substring(start, start + 600);
        expect(body, contains('if (item == nullptr) {'), reason: item.name);
        expect(body, contains('Dart_CObject_kNull'), reason: item.name);
      }
    });

    test('nullable TypedData stream keeps ByteArray? in Kotlin', () {
      final out = KotlinGenerator.generate(_mixedSpec('events', BridgeType(name: 'Uint8List?', isNullable: true)));
      expect(out, contains('val events: Flow<ByteArray?>'));
      expect(out, contains('external fun emit_events(dartPort: Long, item: ByteArray?): Boolean'));
    });
  });

  group('C++ interface, emit and ownership generation', () {
    test('Map and NitroAnyMap interfaces use NitroCppBuffer and emit as framed buffers', () {
      for (final item in [_mapType, _anyMapType]) {
        final iface = CppInterfaceGenerator.generate(_mixedSpec('events', item));
        expect(iface, contains('void emit_events(NitroCppBuffer item);'), reason: item.name);

        final mixed = CppBridgeGenerator.generate(_mixedSpec('events', item));
        expect(mixed, contains('void HybridMod::emit_events(NitroCppBuffer item)'), reason: item.name);
        expect(mixed, contains('free((void*)item.data)'), reason: item.name);
      }
    });

    test('nullable NitroAnyMap interface/emitter no longer calls has_value on void*', () {
      final iface = CppInterfaceGenerator.generate(_mixedSpec('events', _nullableAnyMapType));
      expect(iface, contains('void emit_events(NitroCppBuffer item);'));
      final mixed = CppBridgeGenerator.generate(_mixedSpec('events', _nullableAnyMapType));
      expect(mixed, contains('void HybridMod::emit_events(NitroCppBuffer item)'));
      expect(mixed, isNot(contains('void HybridMod::emit_events(void* item) {\n    auto _ports = g_ports_events.snapshot(this);\n    if (_ports.empty()) { return; }\n    if (!item.has_value())')));
    });

    test('AnyNativeObject interface/emitter types and emits int64 ids', () {
      final iface = CppInterfaceGenerator.generate(_mixedSpec('events', _anyObjectType));
      expect(iface, contains('void emit_events(int64_t item);'));
      final mixed = CppBridgeGenerator.generate(_mixedSpec('events', _anyObjectType));
      expect(mixed, contains('void HybridMod::emit_events(int64_t item)'));
      final start = mixed.indexOf('void HybridMod::emit_events(int64_t item)');
      final body = mixed.substring(start, start + 500);
      expect(body, contains('obj.type = Dart_CObject_kInt64;'));
      expect(body, contains('obj.value.as_int64 = (int64_t)item;'));

      final nullableIface = CppInterfaceGenerator.generate(_mixedSpec('events', _nullableAnyObjectType));
      expect(nullableIface, contains('void emit_events(std::optional<int64_t> item);'));
      final nullableMixed = CppBridgeGenerator.generate(_mixedSpec('events', _nullableAnyObjectType));
      final nullableStart = nullableMixed.indexOf('void HybridMod::emit_events(std::optional<int64_t> item)');
      final nullableBody = nullableMixed.substring(nullableStart, nullableStart + 800);
      expect(nullableBody, contains('if (!item.has_value())'));
      expect(nullableBody, contains('obj.value.as_int64 = (int64_t)(*item);'));
    });

    test('struct stream deep-clones per subscriber and releases failed posts', () {
      final mixed = CppBridgeGenerator.generate(_mixedSpec('events', BridgeType(name: 'Point'), structs: [_pointStruct]));
      final start = mixed.indexOf('void HybridMod::emit_events(mod_Point item)');
      expect(start, isNot(-1));
      final body = mixed.substring(start, start + 1200);
      expect(body, contains('*st_ptr = _nitro_clone_Point(item);'));
      expect(body, contains('mod_release_Point(st_ptr);'));

      final direct = CppBridgeGenerator.generate(_cppDirectSpec(BridgeType(name: 'Point'), structs: [_pointStruct]));
      final directStart = direct.indexOf('void HybridMod::emit_events(mod_Point item)');
      expect(directStart, isNot(-1));
      final directBody = direct.substring(directStart, directStart + 1200);
      expect(directBody, contains('*st_ptr = _nitro_clone_Point(item);'));
    });

    test('nullable struct direct C++ emitter clones the unwrapped item', () {
      final direct = CppBridgeGenerator.generate(
        _cppDirectSpec(_nullablePointType, structs: [_pointStruct]),
      );
      final start = direct.indexOf('void HybridMod::emit_events(std::optional<mod_Point> item)');
      expect(start, isNot(-1));
      final body = direct.substring(start, start + 1500);
      expect(body, contains('if (!item.has_value())'));
      expect(body, contains('_nitro_clone_Point((*item))'));
    });

    test('compound struct still emits release helper for String/TypedData fields', () {
      final out = CppBridgeGenerator.generate(_mixedSpec('events', BridgeType(name: 'Point'), structs: [_compoundStruct]));
      expect(out, contains('void mod_release_Point(void* ptr)'));
      expect(out, contains('free((void*)st_ptr->label)'));
      expect(out, contains('free(st_ptr->bytes)'));
    });

    test('release frees nullable String fields and releases nested structs on both C++ paths', () {
      final inner = BridgeStruct(
        name: 'Inner',
        packed: false,
        fields: [
          BridgeField(name: 'label', type: BridgeType(name: 'String?', isNullable: true)),
        ],
      );
      final outer = BridgeStruct(
        name: 'Outer',
        packed: false,
        fields: [
          BridgeField(name: 'inner', type: BridgeType(name: 'Inner')),
          BridgeField(name: 'note', type: BridgeType(name: 'String?', isNullable: true)),
        ],
      );
      for (final allCpp in [false, true]) {
        final spec = BridgeSpec(
          dartClassName: 'Mod',
          lib: 'mod',
          namespace: 'mod',
          iosImpl: allCpp ? NativeImpl.cpp : NativeImpl.swift,
          macosImpl: allCpp ? NativeImpl.cpp : NativeImpl.swift,
          androidImpl: allCpp ? NativeImpl.cpp : NativeImpl.kotlin,
          sourceUri: 'mod.native.dart',
          structs: [inner, outer],
        );
        final out = CppBridgeGenerator.generate(spec);
        String releaseBody(String name) {
          final i = out.indexOf('void mod_release_$name(void* ptr)');
          expect(i, isNot(-1), reason: '$name definition missing (allCpp=$allCpp)');
          return out.substring(i, out.indexOf('\n}', i));
        }

        final outerBody = releaseBody('Outer');
        expect(
          outerBody,
          contains('if (st_ptr->inner) { mod_release_Inner(st_ptr->inner); st_ptr->inner = nullptr; }'),
          reason: 'nested struct fields must release the child\'s own fields (allCpp=$allCpp)',
        );
        expect(outerBody, contains('if (st_ptr->note) { free((void*)st_ptr->note); }'));
        expect(releaseBody('Inner'), contains('if (st_ptr->label) { free((void*)st_ptr->label); }'));
      }
    });

    test('JNI struct streams release packed fields on pack failure and post failure', () {
      final packet = BridgeStruct(
        name: 'Packet',
        packed: false,
        fields: [
          BridgeField(name: 'label', type: BridgeType(name: 'String')),
          BridgeField(name: 'note', type: BridgeType(name: 'String?', isNullable: true)),
          BridgeField(name: 'bytes', type: BridgeType(name: 'Uint8List')),
        ],
      );
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        structs: [packet],
        streams: [_stream('events', BridgeType(name: 'Packet?'))],
      );
      final out = CppBridgeGenerator.generate(spec);
      final packCall = out.indexOf('*st_ptr = pack_Packet_from_jni(env, item);');
      expect(packCall, isNot(-1));
      final start = out.lastIndexOf('JNIEXPORT jboolean JNICALL', packCall);
      final end = out.indexOf('\n}\n', packCall);
      final body = out.substring(start, end);
      expect('mod_release_Packet(st_ptr);'.allMatches(body).length, 2);
      expect(body, isNot(contains('free(st_ptr);')));
      final exIdx = body.indexOf('env->ExceptionCheck()');
      expect(exIdx, isNot(-1));
      expect(body.substring(exIdx, body.indexOf('return JNI_FALSE;', exIdx)), contains('mod_release_Packet(st_ptr);'));
      final postIdx = body.indexOf('if (!Dart_PostCObject_DL');
      expect(postIdx, isNot(-1));
      expect(body.substring(postIdx, body.indexOf('return JNI_TRUE;', postIdx)), contains('mod_release_Packet(st_ptr);'));
    });

    test('flat struct used only as a Stream<Map<String, Flat>> value gets byte codecs', () {
      final flat = BridgeStruct(
        name: 'Flat',
        packed: false,
        fields: [
          BridgeField(name: 'label', type: BridgeType(name: 'String')),
          BridgeField(name: 'count', type: BridgeType(name: 'int')),
        ],
      );
      final spec = _mixedSpec(
        'events',
        BridgeType(name: 'Map<String, Flat>', isRecord: true, isMap: true),
        structs: [flat],
      );
      expect(spec.mapValueStructs, {'Flat'});
      final pure = DartFfiGenerator.generate(spec);
      expect(pure, contains('extension FlatRecordExt on Flat'));
      expect(pure, contains('void writeFields(RecordWriterBase writer)'));
      final dart = DartFfiGenerator.generateFfiLibrary(spec);
      expect(dart, contains('extension FlatRecordFfiExt on Flat'));
      expect(dart, contains('FlatRecordFfiExt.fromNative'));
      expect(dart, contains('FlatRecordExt.fromReader'));
      final web = WebBridgeGenerator.generate(spec);
      expect(web, contains('FlatRecordExt.fromReader'));
      final swift = SwiftGenerator.generate(spec);
      expect(swift, contains('extension Flat {\n  public static func fromReader'));
      expect(swift, contains('v.writeFields'));
    });
  });
}
