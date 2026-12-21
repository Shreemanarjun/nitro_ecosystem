// Async (Future<T>) return type tests across all three generators.
//
// Verifies that every Future<T> return type maps to the correct native signature in:
//   - Swift:  `async throws -> SwiftType` in protocol; semaphore-based C bridge stub
//   - Kotlin: `suspend fun name(): KotlinType` in interface
//   - Dart FFI: `Future<DartType> name()` wrapper (via DartFfiGenerator)
//
//   Return types covered: void, bool, int, double, String, @HybridEnum, @HybridStruct

import 'package:nitro_generator/src/generators/languages/swift/swift_generator.dart';
import 'package:nitro_generator/src/generators/languages/kotlin/kotlin_generator.dart';
import 'package:nitro_generator/src/generators/languages/dart/dart_ffi_generator.dart';
import 'package:test/test.dart';
import 'test_utils.dart';

// ── Helpers ───────────────────────────────────────────────────────────────────

BridgeSpec _asyncSpec(
  String returnType, {
  List<BridgeEnum> enums = const [],
  List<BridgeStruct> structs = const [],
}) => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  enums: enums,
  structs: structs,
  functions: [
    BridgeFunction(
      dartName: 'work',
      cSymbol: 'mod_work',
      isAsync: true,
      returnType: BridgeType(name: returnType),
      params: [],
    ),
  ],
);

BridgeSpec _asyncEnumSpec(String enumName) => _asyncSpec(
  enumName,
  enums: [
    BridgeEnum(name: enumName, startValue: 0, values: ['low', 'high']),
  ],
);

BridgeSpec _asyncStructSpec(String structName) => _asyncSpec(
  structName,
  structs: [
    BridgeStruct(
      name: structName,
      packed: false,
      fields: [
        BridgeField(
          name: 'val',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

// ── Swift: protocol async throws return type ──────────────────────────────────

void main() {
  group('SwiftGenerator — async protocol signature', () {
    test('Future<void> → async throws in protocol (no return arrow for void)', () {
      final out = SwiftGenerator.generate(_asyncSpec('void'));
      expect(out, contains('async throws'));
    });

    test('Future<bool> → async throws -> Bool', () {
      final out = SwiftGenerator.generate(_asyncSpec('bool'));
      expect(out, contains('async throws -> Bool'));
    });

    test('Future<int> → async throws -> Int64', () {
      final out = SwiftGenerator.generate(_asyncSpec('int'));
      expect(out, contains('async throws -> Int64'));
    });

    test('Future<double> → async throws -> Double', () {
      final out = SwiftGenerator.generate(_asyncSpec('double'));
      expect(out, contains('async throws -> Double'));
    });

    test('Future<String> → async throws -> String', () {
      final out = SwiftGenerator.generate(_asyncSpec('String'));
      expect(out, contains('async throws -> String'));
    });

    test('Future<@HybridEnum> → async throws -> EnumName', () {
      final out = SwiftGenerator.generate(_asyncEnumSpec('Priority'));
      expect(out, contains('async throws -> Priority'));
    });

    test('Future<@HybridStruct> → async throws -> StructName', () {
      final out = SwiftGenerator.generate(_asyncStructSpec('Reading'));
      expect(out, contains('async throws -> Reading'));
    });
  });

  // ── Swift: C bridge stub posts the result to Dart ─────────────────────────

  group('SwiftGenerator — async C bridge stub posts the result', () {
    test('Future<void> stub posts kNull from Task.detached', () {
      final out = SwiftGenerator.generate(_asyncSpec('void'));
      expect(out, contains('@_cdecl("_mod_call_work_async")'));
      expect(out, contains('Task.detached'));
      expect(out, contains('_null.type = Dart_CObject_kNull'));
      expect(out, contains('_ = mod_nitro_post(dartPort, &_null)'));
      expect(out, isNot(contains('DispatchSemaphore')));
    });

    test('Future<bool> stub posts kBool', () {
      final out = SwiftGenerator.generate(_asyncSpec('bool'));
      expect(out, contains('_obj.type = Dart_CObject_kBool'));
      expect(out, contains('_obj.value.as_bool = _result'));
      expect(out, contains('_ = mod_nitro_post(dartPort, &_obj)'));
    });

    test('Future<int> stub posts kInt64', () {
      final out = SwiftGenerator.generate(_asyncSpec('int'));
      expect(out, contains('_obj.type = Dart_CObject_kInt64'));
      expect(out, contains('_obj.value.as_int64 = Int64(_result)'));
    });

    test('Future<String> stub posts kString from the awaited value', () {
      final out = SwiftGenerator.generate(_asyncSpec('String'));
      expect(out, contains('_result.withCString { cStr in'));
      expect(out, contains('_obj.type = Dart_CObject_kString'));
      expect(out, contains('_obj.value.as_string = cStr'));
    });

    test('Future<String?> stub posts kNull for nil, not an empty string', () {
      final out = SwiftGenerator.generate(_asyncSpec('String?'));
      expect(out, contains('guard let _value = _result ?? nil else {'));
      expect(out, contains('_ = mod_nitro_post(dartPort, &_null)'));
      expect(out, contains('_value.withCString { cStr in'));
      expect(out, isNot(contains('return result.map { _nitroStringToCString')));
    });

    // Issue #66: `try?` dropped the error, so a throw posted a zero/empty value.
    for (final t in ['void', 'int', 'int?', 'double', 'double?', 'bool', 'bool?', 'String', 'String?', 'DateTime', 'DateTime?']) {
      test('Future<$t> stub reports what the impl threw through the error slot', () {
        final out = SwiftGenerator.generate(_asyncSpec(t));
        expect(out, isNot(contains('try?')));
        expect(out, contains('_errPtr.pointee.hasError = 1'));
        expect(out, contains('_nsErr.domain'));
        expect(out, contains('_ = mod_nitro_post(dartPort, &_null)'));
      });
    }

    test('Future<@HybridStruct> stub reports a thrown error through the error slot', () {
      final out = SwiftGenerator.generate(_asyncStructSpec('Sensor'));
      expect(out, isNot(contains('try?')));
      expect(out, contains('let _result: Sensor? = try await impl.work()'));
      expect(out, contains('_errPtr.pointee.hasError = 1'));
      expect(out, isNot(contains('_thrownError')));
    });

    test('Future<@HybridStruct> stub allocates C shadow pointer', () {
      final out = SwiftGenerator.generate(_asyncStructSpec('Sensor'));
      expect(out, contains('UnsafeMutablePointer<_SensorC>.allocate'));
      expect(out, contains('_obj.type = Dart_CObject_kInt64'));
    });

    test('a timeout method dispatches natively and leaves the timeout to Dart', () {
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'work',
            cSymbol: 'mod_work',
            isAsync: true,
            asyncTimeout: 500,
            returnType: BridgeType(name: 'int', isFuture: true),
            params: [],
          ),
        ],
      );
      final out = SwiftGenerator.generate(spec);
      expect(out, contains('@_cdecl("_mod_call_work_async")'));
      expect(out, contains('Task.detached'));
      expect(out, isNot(contains('sema.wait()')));
    });
  });

  // ── Kotlin: interface suspend fun ─────────────────────────────────────────

  group('KotlinGenerator — async interface signature (suspend fun)', () {
    test('Future<void> → suspend fun work(): Unit', () {
      final out = KotlinGenerator.generate(_asyncSpec('void'));
      expect(out, contains('suspend fun work(): Unit'));
    });

    test('Future<bool> → suspend fun work(): Boolean', () {
      final out = KotlinGenerator.generate(_asyncSpec('bool'));
      expect(out, contains('suspend fun work(): Boolean'));
    });

    test('Future<int> → suspend fun work(): Long', () {
      final out = KotlinGenerator.generate(_asyncSpec('int'));
      expect(out, contains('suspend fun work(): Long'));
    });

    test('Future<double> → suspend fun work(): Double', () {
      final out = KotlinGenerator.generate(_asyncSpec('double'));
      expect(out, contains('suspend fun work(): Double'));
    });

    test('Future<String> → suspend fun work(): String', () {
      final out = KotlinGenerator.generate(_asyncSpec('String'));
      expect(out, contains('suspend fun work(): String'));
    });

    test('Future<@HybridEnum> → suspend fun work(): EnumName', () {
      final out = KotlinGenerator.generate(_asyncEnumSpec('Priority'));
      expect(out, contains('suspend fun work(): Priority'));
    });

    test('Future<@HybridStruct> → suspend fun work(): StructName', () {
      final out = KotlinGenerator.generate(_asyncStructSpec('Reading'));
      expect(out, contains('suspend fun work(): Reading'));
    });
  });

  // ── Kotlin: JniBridge _call uses runBlocking ──────────────────────────────

  group('KotlinGenerator — async JniBridge _call uses runBlocking', () {
    test('Future<void> _call uses runBlocking', () {
      final out = KotlinGenerator.generate(_asyncSpec('void'));
      expect(out, contains('runBlocking { impl.work() }'));
    });

    test('Future<int> _call returns via runBlocking', () {
      final out = KotlinGenerator.generate(_asyncSpec('int'));
      expect(out, contains('runBlocking { impl.work() }'));
    });
  });

  // ── Dart FFI: Future<T> wrapper signature ─────────────────────────────────

  group('DartFfiGenerator — async function emits Future<T> wrapper', () {
    test('Future<void> emits Future<void>', () {
      final out = DartFfiGenerator.generate(_asyncSpec('void'));
      expect(out, contains('Future<void>'));
    });

    test('Future<bool> emits Future<bool>', () {
      final out = DartFfiGenerator.generate(_asyncSpec('bool'));
      expect(out, contains('Future<bool>'));
    });

    test('Future<int> emits Future<int>', () {
      final out = DartFfiGenerator.generate(_asyncSpec('int'));
      expect(out, contains('Future<int>'));
    });

    test('Future<double> emits Future<double>', () {
      final out = DartFfiGenerator.generate(_asyncSpec('double'));
      expect(out, contains('Future<double>'));
    });

    test('Future<String> emits Future<String>', () {
      final out = DartFfiGenerator.generate(_asyncSpec('String'));
      expect(out, contains('Future<String>'));
    });

    test('Future<@HybridEnum> emits Future<EnumName>', () {
      final out = DartFfiGenerator.generate(_asyncEnumSpec('Priority'));
      expect(out, contains('Future<Priority>'));
    });

    test('Future<@HybridStruct> emits Future<StructName>', () {
      final out = DartFfiGenerator.generate(_asyncStructSpec('Reading'));
      expect(out, contains('Future<Reading>'));
    });
  });
}
