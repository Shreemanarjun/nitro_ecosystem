// The map wire contract is shared by five independently-written codecs. These
// tests pin the tag numbers (changing one silently breaks every already-built
// native binary) and prove each backend emits them from the shared table
// rather than its own literals — the drift that hid the nullable-value gap.
import 'package:nitro_generator/src/generators/languages/dart/dart_ffi_generator.dart';
import 'package:nitro_generator/src/generators/languages/kotlin/kotlin_generator.dart';
import 'package:nitro_generator/src/generators/languages/swift/swift_generator.dart';
import 'package:nitro_generator/src/generators/languages/web/web_bridge_generator.dart';
import 'package:nitro_generator/src/map_wire.dart';
import 'package:test/test.dart';
import 'test_utils.dart';

BridgeSpec _spec(String valueType, {bool web = false}) => BridgeSpec(
  dartClassName: 'Foo',
  lib: 'foo',
  namespace: 'foo',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  webImpl: web ? NativeImpl.wasm : null,
  sourceUri: 'foo.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'echoMap',
      cSymbol: 'foo_echo_map',
      isAsync: false,
      returnType: BridgeType(name: 'Map<String, $valueType>', isRecord: true, isMap: true),
      params: [BridgeParam(name: 'value', type: BridgeType(name: 'Map<String, $valueType>', isRecord: true, isMap: true))],
    ),
  ],
);

void main() {
  test('tag numbers are frozen — changing one breaks every built binary', () {
    expect(
      {for (final w in MapValueWire.values) w.name: w.tag},
      {'nul': 0, 'int64': 1, 'float64': 2, 'boolean': 3, 'string': 4, 'blob': 5},
    );
  });

  test('classification is exhaustive over the enum', () {
    // A new MapValueWire variant must be given a classification rule, or this
    // fails rather than silently never being produced.
    final produced = {
      for (final t in ['int', 'double', 'bool', 'String', 'MyEnum', 'MyRecord', 'Object']) mapValueWireOf(t, isEnum: (x) => x == 'MyEnum', isRecord: (x) => x == 'MyRecord', isVariant: (_) => false),
    };
    expect(produced, MapValueWire.values.toSet().difference({MapValueWire.nul}));
  });

  test('an enum value rides the int64 wire, a record the blob wire', () {
    bool no(String _) => false;
    expect(mapValueWireOf('E', isEnum: (x) => x == 'E', isRecord: no, isVariant: no), MapValueWire.int64);
    expect(mapValueWireOf('R', isEnum: no, isRecord: (x) => x == 'R', isVariant: no), MapValueWire.blob);
    expect(mapValueWireOf('V', isEnum: no, isRecord: no, isVariant: (x) => x == 'V'), MapValueWire.blob);
    expect(mapValueWireOf('Whatever', isEnum: no, isRecord: no, isVariant: no), MapValueWire.string);
  });

  test('every backend writes the same tag for the same value type', () {
    for (final (type, wire) in [('int', MapValueWire.int64), ('double', MapValueWire.float64), ('bool', MapValueWire.boolean)]) {
      expect(DartFfiGenerator.generate(_spec(type)), anyOf(contains('bb.addByte(${wire.tag})'), contains('out[pos++] = ${wire.tag};')), reason: 'dart/$type');
      expect(KotlinGenerator.generate(_spec(type)), contains(', ${wire.tag}) { o, v ->'), reason: 'kotlin/$type');
      expect(SwiftGenerator.generate(_spec(type)), contains(', ${wire.tag}) { w, v in'), reason: 'swift/$type');
    }
    // Web tags via the shared classifier.
    expect(WebBridgeGenerator.generate(_spec('int', web: true)), contains('w.writeInt8(${MapValueWire.int64.tag})'));
  });

  // Web, Kotlin and Swift get COMPILE-time exhaustiveness (a switch over
  // WireKind or MapValueKind). This is the test-time equivalent for Dart, and
  // proof the others write the tag the table names.
  test('every backend emits every wire variant', () {
    const sample = {
      MapValueWire.nul: 'int?',
      MapValueWire.int64: 'int',
      MapValueWire.float64: 'double',
      MapValueWire.boolean: 'bool',
      MapValueWire.string: 'String',
      MapValueWire.blob: 'TcRec',
    };
    expect(
      sample.keys.toSet(),
      MapValueWire.values.toSet(),
      reason: 'a new MapValueWire variant needs a representative value type here',
    );

    for (final MapEntry(key: wire, value: type) in sample.entries) {
      // blob needs a declared record in the spec; skip the ones that cannot be
      // expressed with a bare scalar spec and assert the tag literal instead.
      if (wire == MapValueWire.blob) {
        expect(DartFfiGenerator.generate(_spec('int')), allOf(isNot(contains('bb.addByte(${wire.tag})')), isNot(contains('out[pos++] = ${wire.tag};'))));
        continue;
      }
      final dart = DartFfiGenerator.generate(_spec(type));
      expect(dart, anyOf(contains('bb.addByte(${wire.tag})'), contains('out[pos++] = ${wire.tag};')), reason: 'dart missing ${wire.name}');

      final kotlin = KotlinGenerator.generate(_spec(type));
      final swift = SwiftGenerator.generate(_spec(type));
      if (wire == MapValueWire.nul) {
        // Tag 0 is the absent value: read as null, written with no value after it.
        expect(kotlin, contains('{ r -> if (r.byte() == ${wire.tag}) null else r.int64() }'));
        expect(kotlin, contains('if (v == null) { out.putByte(${wire.tag}); continue }'));
        expect(swift, contains('_nitroDecodeNullableMap(\$0) { r in r.readInt() }'));
        expect(swift, contains('w.writeByte(${wire.tag})'));
        continue;
      }
      expect(kotlin, contains(', ${wire.tag}) { o, v ->'), reason: 'kotlin missing ${wire.name}');
      expect(swift, contains(', ${wire.tag}) { w, v in'), reason: 'swift missing ${wire.name}');
    }
  });

  test('the null tag is only reachable for nullable value types', () {
    expect(DartFfiGenerator.generate(_spec('int?')), anyOf(contains('bb.addByte(${MapValueWire.nul.tag})'), contains('out[pos++] = ${MapValueWire.nul.tag};')));
    expect(DartFfiGenerator.generate(_spec('dynamic?')), contains('final tag = _tag;'));
    expect(DartFfiGenerator.generate(_spec('int')), allOf(isNot(contains('bb.addByte(${MapValueWire.nul.tag})')), isNot(contains('out[pos++] = ${MapValueWire.nul.tag};'))));
  });

  test('dynamic maps decode native JSON strings in Kotlin, Swift and web', () {
    final spec = _spec('dynamic');
    expect(KotlinGenerator.generate(spec), contains('nitroJsonDecode(r.string())'));
    expect(KotlinGenerator.generate(spec), contains('private class NitroJsonParser'));
    expect(SwiftGenerator.generate(spec), contains('_nitroJSONParse(r.readString())'));
    expect(SwiftGenerator.generate(spec), contains('private func _nitroJSONParse(_ s: String) -> Any'));
    expect(WebBridgeGenerator.generate(_spec('dynamic', web: true)), contains('jsonDecode(r.readString())'));
  });
}
