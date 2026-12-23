// Generated C/C++ identifiers that collide with Apple Foundation names are
// module-scoped so a user's `.mm`/C++ file can import Foundation before a
// generated header without redefining Point, Size, Duration or Style.
import 'package:nitro_annotations/nitro_annotations.dart';
import 'package:nitro_generator/src/bridge_spec.dart';
import 'package:nitro_generator/src/generators/enum_generator.dart';
import 'package:nitro_generator/src/generators/struct_generator.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_bridge_generator.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_header_generator.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_spec_generator.dart';
import 'package:nitro_generator/src/generators/languages/cpp_native/cpp_interface_generator.dart';
import 'package:test/test.dart';

BridgeSpec _spec() => BridgeSpec(
  dartClassName: 'Geo',
  lib: 'geo',
  namespace: 'geo',
  iosImpl: NativeImpl.cpp,
  macosImpl: NativeImpl.cpp,
  sourceUri: 'geo.native.dart',
  structs: [
    BridgeStruct(
      name: 'Point',
      packed: false,
      fields: [BridgeField(name: 'x', type: BridgeType(name: 'double'))],
    ),
  ],
  enums: [
    BridgeEnum(name: 'Style', startValue: 0, values: ['a', 'b']),
  ],
  recordTypes: [
    BridgeRecordType(
      name: 'Size',
      fields: [BridgeRecordField(name: 'w', dartType: 'int', kind: RecordFieldKind.primitive)],
    ),
  ],
  variants: [
    BridgeVariant(
      name: 'Duration',
      cases: [BridgeVariantCase(name: 'Drop', label: 'Drop', fields: [])],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'echo',
      cSymbol: 'geo_echo',
      isAsync: false,
      returnType: BridgeType(name: 'Point'),
      params: [BridgeParam(name: 'p', type: BridgeType(name: 'Point'))],
    ),
  ],
);

void main() {
  test('C header scopes Foundation-colliding typedefs, guards and enum constants', () {
    final header = CppHeaderGenerator.generate(_spec());
    expect(header, contains('} geo_Point;'));
    expect(header, contains('} geo_Style;'));
    expect(header, contains('#ifndef NITRO_GEO_STRUCT_POINT_DEFINED'));
    expect(header, contains('#ifndef NITRO_GEO_ENUM_STYLE_DEFINED'));
    expect(header, contains('NITRO_GEO_STYLE_A = 0'));
    expect(header, contains('NITRO_GEO_STYLE_B = 1'));
    expect(header, isNot(contains('typedef struct {\n  double x;\n} Point;')));
  });

  test('C++ interface scopes Foundation-colliding record/variant/struct types', () {
    final iface = CppInterfaceGenerator.generate(_spec());
    expect(iface, contains('struct geo_Size {'));
    expect(iface, contains('using geo_Duration = std::variant<'));
    expect(iface, contains('inline geo_Point nitro_geo_Point_fromReader('));
    expect(iface, contains('inline void nitro_geo_Point_encodeInto('));
    expect(iface, isNot(contains('struct Size {')));
    expect(iface, isNot(contains('using Duration =')));
  });

  test('C++ spec and bridge emit the scoped names everywhere they are used', () {
    final spec = _spec();
    expect(CppSpecGenerator.generate(spec), contains('enum class geo_Style'));
    final bridge = CppBridgeGenerator.generate(spec);
    expect(bridge, contains('geo_Point'));
    expect(bridge, isNot(contains('struct Point')));
  });

  test('two modules with the same Foundation type get distinct C names', () {
    BridgeSpec module(String lib) => BridgeSpec(
      dartClassName: lib,
      lib: lib,
      namespace: lib,
      iosImpl: NativeImpl.cpp,
      macosImpl: NativeImpl.cpp,
      sourceUri: '$lib.native.dart',
      structs: [
        BridgeStruct(
          name: 'Point',
          packed: false,
          fields: [BridgeField(name: 'x', type: BridgeType(name: 'double'))],
        ),
      ],
    );
    final a = StructGenerator.generateCStructs(module('alpha'));
    final b = StructGenerator.generateCStructs(module('beta'));
    expect(a, contains('alpha_Point'));
    expect(b, contains('beta_Point'));
    expect(a, isNot(contains('beta_Point')));
    expect(b, isNot(contains('alpha_Point')));
  });

  test('non-colliding enum constants stay compatible', () {
    final spec = BridgeSpec(
      dartClassName: 'Plain',
      lib: 'plain',
      namespace: 'plain',
      iosImpl: NativeImpl.cpp,
      macosImpl: NativeImpl.cpp,
      sourceUri: 'plain.native.dart',
      enums: [
        BridgeEnum(name: 'Mode', startValue: 0, values: ['a']),
      ],
    );
    final out = EnumGenerator.generateCEnums(spec);
    expect(out, contains('MODE_A = 0'));
    expect(out, contains('} Mode;'));
  });
}
