// Non-flat @HybridStruct fields (nested struct, custom type, record, variant,
// String map, NitroAnyMap) must have real codecs in Swift/Kotlin and real JNI
// pack/unpack — not nullptr stubs — and C++ struct codecs must compile.
import 'package:nitro_annotations/nitro_annotations.dart';
import 'package:nitro_generator/src/bridge_spec.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_bridge_generator.dart';
import 'package:nitro_generator/src/generators/languages/kotlin/kotlin_generator.dart';
import 'package:nitro_generator/src/generators/record_generator.dart';
import 'package:nitro_generator/src/generators/struct_generator.dart';
import 'package:test/test.dart';

BridgeSpec _spec() => BridgeSpec(
  dartClassName: 'Bag',
  lib: 'bag',
  namespace: 'bag',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'bag.native.dart',
  customTypes: const [BridgeCustomType(name: 'Color', codecClass: 'ColorCodec', encodedSize: 5)],
  enums: [
    BridgeEnum(name: 'Shade', startValue: 0, values: ['light', 'dark']),
  ],
  structs: [
    BridgeStruct(name: 'Inner', packed: false, fields: [BridgeField(name: 'x', type: BridgeType(name: 'int'))]),
    BridgeStruct(
      name: 'Bag',
      packed: false,
      fields: [
        BridgeField(name: 'inner', type: BridgeType(name: 'Inner')),
        BridgeField(name: 'color', type: BridgeType(name: 'Color')),
        BridgeField(name: 'config', type: BridgeType(name: 'Config')),
        BridgeField(name: 'event', type: BridgeType(name: 'Event')),
        BridgeField(name: 'counts', type: BridgeType(name: 'Map<String, int>', isMap: true)),
        BridgeField(name: 'anything', type: BridgeType(name: 'NitroAnyMap', isAnyMap: true)),
        BridgeField(name: 'shadow', type: BridgeType(name: 'Shade')),
      ],
    ),
  ],
  recordTypes: [
    BridgeRecordType(
      name: 'Config',
      fields: [BridgeRecordField(name: 'name', dartType: 'String', kind: RecordFieldKind.primitive)],
    ),
    BridgeRecordType(
      name: 'Holder',
      fields: [BridgeRecordField(name: 'bag', dartType: 'Bag', kind: RecordFieldKind.struct)],
    ),
  ],
  variants: [
    BridgeVariant(name: 'Event', cases: [BridgeVariantCase(name: 'None', label: 'none', fields: [])]),
  ],
  functions: [
    BridgeFunction(
      dartName: 'echoBag',
      cSymbol: 'bag_echo_bag',
      isAsync: false,
      returnType: BridgeType(name: 'Bag'),
      params: [BridgeParam(name: 'value', type: BridgeType(name: 'Bag'))],
    ),
    BridgeFunction(
      dartName: 'echoHolder',
      cSymbol: 'bag_echo_holder',
      isAsync: false,
      returnType: BridgeType(name: 'Holder', isRecord: true),
      params: [BridgeParam(name: 'value', type: BridgeType(name: 'Holder', isRecord: true))],
    ),
  ],
);

void main() {
  test('Kotlin struct codec decodes and writes every non-flat field', () {
    final out = StructGenerator.generateKotlin(_spec());
    expect(out, contains('NitroAnyMapCodec.decode(_b)'));
    expect(out, contains('NitroAnyMapCodec.encode(anything)'));
    expect(out, contains('Config.decode(_b)'));
    expect(out, contains('Event.fromReader(RecordReader(_bb))'));
    expect(out, contains('nitroDecodeMap(_b)'));
    expect(out, contains('nitroEncodeMap(counts'));
    expect(out, contains('writeInt32(_eb.size); out.write(_eb)'));
    expect(out, contains('@JvmStatic fun __nitroEncode_counts(v:'));
    expect(out, contains('@JvmStatic fun __nitroDecode_anything(b: ByteArray)'));
  });

  test('Swift struct codec reads and writes every non-flat field', () {
    final out = RecordGenerator.generateSwift(_spec());
    expect(out, contains('extension Bag {'));
    expect(out, contains('Config.fromReader(NitroRecordReader(ptr: _q))'));
    expect(out, contains('Event.fromReader(NitroRecordReader(ptr: _q))'));
    expect(out, contains('_nitroDecodeAnyMapBinary('));
    expect(out, contains('_nitroEncodeAnyMapBinary('));
    expect(out, contains('writer.writeBlob('));
  });

  test('Swift struct ABI shadow encodes and decodes non-flat fields', () {
    final out = StructGenerator.generateSwift(_spec());
    expect(out, contains('_nitroEncodeAnyMapBinary(s.anything)'));
    expect(out, contains('_nitroDecodeAnyMapBinary(anything!)'));
    expect(out, contains('s.config.toNative()'));
    expect(out, contains('Config.fromReader(NitroRecordReader(ptr: config!))'));
    expect(out, contains('Event.fromReader(NitroRecordReader(ptr: event!))'));
    expect(out, contains('_nitroEncodeMap(s.counts'));
  });

  test('Dart struct FFI proxy decodes variants through the pure reader extension', () {
    final out = StructGenerator.generateDartProxies(_spec());
    expect(
      out,
      contains('EventVariantExt.fromReader(RecordReader.fromNative(_native.ref.event))'),
    );
    expect(out, isNot(contains('VariantExt.fromNative')));
  });

  test('JNI pack/unpack handles heap struct fields instead of nullptr stubs', () {
    final out = CppBridgeGenerator.generate(_spec());
    // Pack: custom byte array copy, map helper call, record encode call.
    expect(out, contains('expected 5 encoded bytes'));
    expect(out, contains('__nitroEncode_counts'));
    expect(out, contains('CallObjectMethod(_j_config, g_mid_Bag_config_enc)'));
    // Unpack: map/record/any-map decode calls and custom byte array copy.
    expect(out, contains('__nitroDecode_anything'));
    expect(out, contains('CallStaticObjectMethod(g_cls_Bag_config, g_mid_Bag_config_dec'));
    expect(out, contains('env->NewByteArray(5)'));
    expect(out, isNot(contains('result.anything = nullptr;\n        continue;')));
    expect(out, isNot(contains('result.counts = nullptr;\n        continue;')));
  });

  test('C++ struct binary codec allocates and frees non-flat pointer fields', () {
    final out = CppBridgeGenerator.generate(_spec());
    // The data-codec helper is in the native C++ interface; check the JNI bridge
    // owns/frees all heap pointers too.
    expect(out, contains('free(st_ptr->anything)'));
    expect(out, contains('free(st_ptr->counts)'));
    expect(out, contains('free(st_ptr->color)'));
    expect(out, contains('free(st_ptr->config)'));
    expect(out, contains('_nitro_clone_Bag'));
    // Struct native-return encode uses the generated inline codec.
    final kotlin = KotlinGenerator.generate(_spec());
    expect(kotlin, contains('__nitroEncode_counts'));
  });
}
