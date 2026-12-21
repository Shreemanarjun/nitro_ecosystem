// @nitroAsync shape coverage for bridge-dispatch eligibility: timeout,
// @mainThread, Map/NativeHandle returns, AnyNativeObject/custom-type/callback
// params, and the Pointer param that must stay on the Dart isolate pool.
import 'package:nitro_annotations/nitro_annotations.dart';
import 'package:nitro_generator/src/bridge_spec.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_bridge_generator.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_header_generator.dart';
import 'package:nitro_generator/src/generators/languages/dart/dart_ffi_generator.dart';
import 'package:nitro_generator/src/generators/languages/kotlin/kotlin_generator.dart';
import 'package:nitro_generator/src/generators/languages/swift/swift_generator.dart';
import 'package:test/test.dart';

BridgeSpec _shapesSpec({NativeImpl ios = NativeImpl.swift, NativeImpl android = NativeImpl.kotlin, NativeImpl? linux, NativeImpl? windows}) => BridgeSpec(
  dartClassName: 'Shapes',
  lib: 'shapes',
  namespace: 'shapes',
  iosImpl: ios,
  androidImpl: android,
  macosImpl: ios,
  linuxImpl: linux,
  windowsImpl: windows,
  sourceUri: 'shapes.native.dart',
  customTypes: const [BridgeCustomType(name: 'Color', codecClass: 'ColorCodec', encodedSize: 5)],
  functions: [
    BridgeFunction(
      dartName: 'slow',
      cSymbol: 'shapes_slow',
      isAsync: true,
      asyncTimeout: 500,
      returnType: BridgeType(name: 'int'),
      params: [],
    ),
    BridgeFunction(
      dartName: 'onMain',
      cSymbol: 'shapes_on_main',
      isAsync: true,
      mainThread: true,
      returnType: BridgeType(name: 'String'),
      params: [],
    ),
    BridgeFunction(
      dartName: 'mapOut',
      cSymbol: 'shapes_map_out',
      isAsync: true,
      returnType: BridgeType(name: 'Map<String, int>', isRecord: true, isMap: true),
      params: [],
    ),
    BridgeFunction(
      dartName: 'anyMapOut',
      cSymbol: 'shapes_any_map_out',
      isAsync: true,
      returnType: BridgeType(name: 'NitroAnyMap', isAnyMap: true),
      params: [],
    ),
    BridgeFunction(
      dartName: 'handleOut',
      cSymbol: 'shapes_handle_out',
      isAsync: true,
      returnType: BridgeType(name: 'NativeHandle<Void>', isNativeHandle: true, nativeHandleTypeParam: 'Void'),
      params: [],
    ),
    BridgeFunction(
      dartName: 'useAny',
      cSymbol: 'shapes_use_any',
      isAsync: true,
      returnType: BridgeType(name: 'int'),
      params: [
        BridgeParam(name: 'obj', type: BridgeType(name: 'AnyNativeObject', isAnyNativeObject: true)),
      ],
    ),
    BridgeFunction(
      dartName: 'useColor',
      cSymbol: 'shapes_use_color',
      isAsync: true,
      returnType: BridgeType(name: 'Color'),
      params: [
        BridgeParam(name: 'color', type: BridgeType(name: 'Color')),
      ],
    ),
    BridgeFunction(
      dartName: 'withCb',
      cSymbol: 'shapes_with_cb',
      isAsync: true,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'cb',
          type: BridgeType(
            name: 'void Function(int)',
            isFunction: true,
            functionReturnType: 'void',
            functionParams: [BridgeType(name: 'int')],
          ),
        ),
      ],
    ),
  ],
);

/// A raw-pointer param has no Kotlin/Swift mapping, so it stays on the pool.
BridgeSpec _pointerSpec() => BridgeSpec(
  dartClassName: 'Pooled',
  lib: 'pooled',
  namespace: 'pooled',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'pooled.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'pointerPool',
      cSymbol: 'pooled_pointer_pool',
      isAsync: true,
      returnType: BridgeType(name: 'int'),
      params: [
        BridgeParam(name: 'ptr', type: BridgeType(name: 'Pointer<Void>', isPointer: true, pointerInnerType: 'Void')),
      ],
    ),
  ],
);

void main() {
  final spec = _shapesSpec();

  test('eligibility: every shape except raw pointers dispatches', () {
    final got = {for (final f in spec.functions) f.dartName: spec.dispatchesAsync(f)};
    expect(got, {
      'slow': true,
      'onMain': true,
      'mapOut': true,
      'anyMapOut': true,
      'handleOut': true,
      'useAny': true,
      'useColor': true,
      'withCb': true,
    });
    expect(_pointerSpec().dispatchesAsync(_pointerSpec().functions.single), isFalse);
    final syncCb = BridgeFunction(
      dartName: 'syncCallback',
      cSymbol: 'shapes_sync_callback',
      isAsync: true,
      returnType: BridgeType(name: 'int'),
      params: [
        BridgeParam(
          name: 'cb',
          type: BridgeType(
            name: 'int Function(int)',
            isFunction: true,
            functionReturnType: 'int',
            functionParams: [BridgeType(name: 'int')],
          ),
        ),
      ],
    );
    final syncCbSpec = _shapesSpec()..functions.add(syncCb);
    expect(syncCbSpec.dispatchesAsync(syncCb), isFalse, reason: 'value-returning callbacks are isolateLocal');
  });

  test('Dart: timeout wraps the native future; pool-bound pointer still uses callAsync', () {
    final dart = DartFfiGenerator.generate(spec);
    final slow = dart.substring(dart.indexOf('Future<int> slow('), dart.indexOf('Future<String> onMain('));
    expect(slow, contains('NitroRuntime.openNativeAsync<int>('));
    expect(slow, contains(".timeout(const Duration(milliseconds: 500)"));
    final pooled = DartFfiGenerator.generate(_pointerSpec());
    final pool = pooled.substring(pooled.indexOf('Future<int> pointerPool('));
    expect(pool, contains('NitroRuntime.callAsync<int>'));
    expect(pooled, contains("('pooled_pointer_pool')"));
    expect(pooled, isNot(contains("('pooled_pointer_pool_dispatch')")));
  });

  test('Dart: Map, AnyMap and NativeHandle returns decode through openNativeAsync', () {
    final dart = DartFfiGenerator.generate(spec);
    final mapOut = dart.substring(dart.indexOf('Future<Map<String, int>> mapOut('), dart.indexOf('Future<NitroAnyMap> anyMapOut('));
    expect(mapOut, contains('NitroRuntime.openNativeAsync<Map<String, int>>('));
    expect(mapOut, contains('_nitroDecodeMapBinaryInt(rawPtr)'));
    expect(mapOut, contains('_nitroFree(rawPtr)'));
    final anyMap = dart.substring(dart.indexOf('Future<NitroAnyMap> anyMapOut('), dart.indexOf('Future<NativeHandle<Void>> handleOut('));
    expect(anyMap, contains('nitroAnyMapFromNative(rawPtr)'));
    final handle = dart.substring(dart.indexOf('Future<NativeHandle<Void>> handleOut('), dart.indexOf('Future<int> useAny('));
    expect(handle, contains('NitroRuntime.openNativeAsync<NativeHandle<Void>>('));
    expect(handle, contains('NativeHandle<Void>.fromAddress(raw as int)'));
  });

  test('Dart: AnyNativeObject, custom-type and callback params use the full callArgs encoding', () {
    final dart = DartFfiGenerator.generate(spec);
    final useAny = dart.substring(dart.indexOf('Future<int> useAny('), dart.indexOf('Future<Color> useColor('));
    expect(useAny, contains('_useAnyPtr(_instanceId, obj.instanceId, _nitroErr, port)'));
    final useColor = dart.substring(dart.indexOf('Future<Color> useColor('), dart.indexOf('Future<void> withCb('));
    expect(useColor, contains('final arena = Arena();'));
    expect(useColor, contains('const ColorCodec().encode(color, arena)'));
    expect(useColor, contains('NitroRuntime.openNativeAsync<Color>('));
    final withCb = dart.substring(dart.indexOf('Future<void> withCb('));
    expect(withCb, contains('_nativeCallbackWithCbCb(cb).nativeFunction'));
    expect(withCb, contains('spin: false,'));
    expect(withCb, contains('NitroRuntime.openNativeAsync<void>('));
  });

  test('C header: dispatch declarations match the sync signatures for all new shapes', () {
    final header = CppHeaderGenerator.generate(spec);
    expect(header, contains('NITRO_EXPORT uint8_t* shapes_map_out(int64_t instanceId);'));
    expect(header, contains('NITRO_EXPORT void shapes_map_out_dispatch(int64_t instanceId, NitroError* _nitro_err, int64_t dart_port);'));
    expect(header, contains('NITRO_EXPORT void* shapes_handle_out(int64_t instanceId);'));
    expect(header, contains('NITRO_EXPORT uint8_t* shapes_use_color(int64_t instanceId, const uint8_t* color);'));
    expect(
      header,
      contains('NITRO_EXPORT void shapes_use_color_dispatch(int64_t instanceId, const uint8_t* color, NitroError* _nitro_err, int64_t dart_port);'),
    );
    expect(header, contains('NITRO_EXPORT void shapes_with_cb(int64_t instanceId, void (*cb)(int64_t));'));
    expect(
      header,
      contains('NITRO_EXPORT void shapes_with_cb_dispatch(int64_t instanceId, void (*cb)(int64_t), NitroError* _nitro_err, int64_t dart_port);'),
    );
  });

  test('C++ direct: Map/NativeHandle/AnyNativeObject/custom-type/callback twins copy and post correctly', () {
    final cpp = CppBridgeGenerator.generate(_shapesSpec(ios: NativeImpl.cpp, android: NativeImpl.cpp));
    final mapOut = cpp.substring(cpp.indexOf('NITRO_EXPORT void shapes_map_out_dispatch('));
    expect(mapOut.substring(0, mapOut.indexOf('\n}\n')), contains('_nitro_post_ptr(dart_port, (const void*)_r);'));
    final handle = cpp.substring(cpp.indexOf('NITRO_EXPORT void shapes_handle_out_dispatch('));
    expect(handle.substring(0, handle.indexOf('\n}\n')), contains('void* _r = shapes_handle_out(instanceId);'));
    final useAny = cpp.substring(cpp.indexOf('NITRO_EXPORT void shapes_use_any_dispatch('));
    expect(useAny.substring(0, useAny.indexOf('\n}\n')), contains('int64_t _r = shapes_use_any(instanceId, obj);'));
    final useColor = cpp.substring(cpp.indexOf('NITRO_EXPORT void shapes_use_color_dispatch('));
    final colorTwin = useColor.substring(0, useColor.indexOf('\n}\n'));
    // Fixed-size custom type buffer is copied before enqueueing.
    expect(colorTwin, contains('std::vector<uint8_t> _c_color = _nitro_copy_bytes(color, 5); const bool _n_color = color == nullptr;'));
    expect(colorTwin, contains('shapes_use_color(instanceId, _n_color ? nullptr : (const uint8_t*)_c_color.data())'));
    final withCb = cpp.substring(cpp.indexOf('NITRO_EXPORT void shapes_with_cb_dispatch('));
    final cbTwin = withCb.substring(0, withCb.indexOf('\n}\n'));
    expect(cbTwin, startsWith('NITRO_EXPORT void shapes_with_cb_dispatch(int64_t instanceId, void (*cb)(int64_t), NitroError* _nitro_err, int64_t dart_port)'));
    expect(cbTwin, contains('shapes_with_cb(instanceId, cb);'));
  });

  test('mixed Swift+Kotlin+desktop C++: all new shapes generate without conflicting declarations', () {
    final mixed = _shapesSpec(linux: NativeImpl.cpp, windows: NativeImpl.cpp);
    final cpp = CppBridgeGenerator.generate(mixed);
    expect(cpp, contains('void shapes_map_out_dispatch('));
    expect(cpp, contains('void shapes_use_color_dispatch('));
    expect(cpp, contains('void shapes_with_cb_dispatch('));
    expect(cpp, contains('std::vector<uint8_t> _c_color = _nitro_copy_bytes(color, 5)'));
    expect(cpp, contains('void (*cb)(int64_t), NitroError* _nitro_err, int64_t dart_port'));
    final swift = SwiftGenerator.generate(mixed);
    expect(swift, contains('@MainActor func onMain() async throws -> String'));
    final kotlin = KotlinGenerator.generate(mixed);
    expect(kotlin, contains('fun mapOut_call(instanceId: Long): ByteArray'));
    expect(kotlin, contains('fun handleOut_call(instanceId: Long): Long'));
  });

  test('Swift: dispatched stubs pre-decode custom types, wrap callbacks, and encode maps/handles natively', () {
    final swift = SwiftGenerator.generate(spec);
    final useColor = swift.substring(swift.indexOf('@_cdecl("_shapes_call_useColor_async")'));
    final colorStub = useColor.substring(0, useColor.indexOf('\n}\n'));
    expect(colorStub, contains('let colorDec = Array(UnsafeBufferPointer(start: color!, count: 5))'));
    expect(colorStub.indexOf('let colorDec'), lessThan(colorStub.indexOf('Task.detached')));
    expect(colorStub, contains("let _result: [UInt8]? = try await impl.useColor(color: colorDec)"));
    expect(colorStub, contains('UnsafeMutablePointer<UInt8>.allocate(capacity: 5)'));

    final mapOut = swift.substring(swift.indexOf('@_cdecl("_shapes_call_mapOut_async")'));
    expect(mapOut.substring(0, mapOut.indexOf('\n}\n')), contains('_nitroEncodeMap(_result, 1) { w, v in w.writeInt(v) }'));

    final handle = swift.substring(swift.indexOf('@_cdecl("_shapes_call_handleOut_async")'));
    expect(handle.substring(0, handle.indexOf('\n}\n')), contains('let _result: UnsafeMutableRawPointer? = try await impl.handleOut()'));

    final useAny = swift.substring(swift.indexOf('@_cdecl("_shapes_call_useAny_async")'));
    expect(useAny.substring(0, useAny.indexOf('\n}\n')), contains('try await impl.useAny(obj: obj)'));

    final withCb = swift.substring(swift.indexOf('@_cdecl("_shapes_call_withCb_async")'));
    expect(withCb.substring(0, withCb.indexOf('\n}\n')), contains('try await impl.withCb(cb: { arg0 in cb(arg0) })'));
  });

  test('Kotlin: @mainThread + timeout compose through runBlockingCall; Map and handle returns use JNI encodings', () {
    final kotlin = KotlinGenerator.generate(spec);
    expect(kotlin, contains('kotlinx.coroutines.withTimeout(500L)'));
    expect(kotlin, contains('kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Main.immediate)'));
    expect(kotlin, contains('fun mapOut_call(instanceId: Long): ByteArray'));
    expect(kotlin, contains('fun handleOut_call(instanceId: Long): Long'));
    expect(kotlin, contains('fun useColor_call(instanceId: Long, color: ByteArray): ByteArray'));
  });
}
