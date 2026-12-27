// Lazy bootstrap / native initialization guarantees:
// - Dart bridge bootstrap is cached by NitroRuntime.ensureBridgeInitialized;
// - Kotlin registerFactory only pins the bridge class, JNI IDs load on first use;
// - Swift Registry stores a factory until the first call;
// while preserving existing register(_ impl:) / initialize() compatibility.
import 'package:nitro_annotations/nitro_annotations.dart';
import 'package:nitro_generator/src/bridge_spec.dart';
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_bridge_generator.dart';
import 'package:nitro_generator/src/generators/languages/dart/dart_ffi_generator.dart';
import 'package:nitro_generator/src/generators/languages/kotlin/kotlin_generator.dart';
import 'package:nitro_generator/src/generators/languages/swift/swift_generator.dart';
import 'package:test/test.dart';

BridgeSpec _spec() => BridgeSpec(
  dartClassName: 'LazyMod',
  lib: 'lazy_mod',
  namespace: 'lazy_mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'lazy_mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'echo',
      cSymbol: 'lazy_mod_echo',
      isAsync: false,
      returnType: BridgeType(name: 'int'),
      params: [BridgeParam(name: 'value', type: BridgeType(name: 'int'))],
    ),
  ],
);

void main() {
  test('Dart bridge uses shared bootstrap cache with symbol checks preserved', () {
    final out = DartFfiGenerator.generate(_spec());
    expect(out, contains('NitroRuntime.ensureBridgeInitialized('));
    expect(out, contains("libName: 'lazy_mod'"));
    expect(out, contains('expectedChecksum:'));
    expect(out, contains('initializeDartApiDl: () => _dylib.lookupFunction<IntPtr Function(Pointer<Void>), int Function(Pointer<Void>)>(\'lazy_mod_init_dart_api_dl\')(NativeApi.initializeApiDLData)'));
    expect(out, contains("if (!_dylib.providesSymbol('lazy_mod_nitro_abi_version'))"));
    expect(out, contains("if (!_dylib.providesSymbol('lazy_mod_nitro_bridge_checksum'))"));
  });

  test('Kotlin registerFactory pins class only; JNI cache loads lazily in C++', () {
    final kotlin = KotlinGenerator.generate(_spec());
    expect(kotlin, contains('@JvmStatic external fun registerClass(bridgeClass: Class<*>)'));
    expect(kotlin, contains('if (_implementations.isEmpty()) { registerClass(this::class.java) }'));
    expect(
      kotlin.substring(kotlin.indexOf('fun registerFactory'), kotlin.indexOf('create_instance_call')),
      isNot(contains('initialize(this::class.java)')),
    );
    final cpp = CppBridgeGenerator.generate(_spec());
    expect(cpp, contains('Java_nitro_lazy_1mod_1module_LazyModJniBridge_registerClass'));
    expect(cpp, contains('static void nitro_cache_jni_ids(JNIEnv* env);'));
    expect(cpp, contains('static std::atomic<bool> g_nitro_methods_ready{false};'));
    expect(cpp, contains('std::lock_guard<std::mutex> _lk(g_nitro_methods_mutex);'));
    expect(cpp, contains('nitro_cache_jni_ids(env);'));
    expect(cpp, contains('g_nitro_methods_ready.store(true, std::memory_order_release);'));
  });

  test('Swift registry stores factory and keeps eager register(_ impl:) overload', () {
    final swift = SwiftGenerator.generate(_spec());
    expect(swift, contains('private static var _factory: (() -> HybridLazyModProtocol)?'));
    expect(swift, contains('private static let _registryLock = NSRecursiveLock()'));
    expect(swift, contains('public static func register(factory: @escaping () -> HybridLazyModProtocol)'));
    expect(swift, contains('public static func register(_ impl: HybridLazyModProtocol)'));
    expect(swift, contains('let created = factory()'));
    expect(swift, contains('_impl = created'));
    expect(swift, contains('_factory = nil'));
    // Provider lookup still runs if no factory was registered.
    expect(swift, contains('_ = _askProvider'));
  });
}
