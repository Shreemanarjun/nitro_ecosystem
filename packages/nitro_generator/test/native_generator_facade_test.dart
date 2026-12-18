import 'package:nitro_annotations/nitro_annotations.dart';
import 'package:nitro_generator/src/build_extensions.dart';
import 'package:nitro_generator/src/bridge_spec.dart';
import 'package:nitro_generator/src/generators/native_generator_facade.dart';
import 'package:test/test.dart';

void main() {
  group('NativeGeneratorFacade', () {
    test('maps every generated output path to a generator target', () {
      final facade = NativeGeneratorFacade.defaults();

      expect(facade.targetForOutputPath('lib/src/camera.g.dart'), NativeGeneratorTarget.dartFfi);
      expect(facade.targetForOutputPath('lib/src/generated/kotlin/camera.bridge.g.kt'), NativeGeneratorTarget.kotlin);
      expect(facade.targetForOutputPath('lib/src/generated/swift/camera.bridge.g.swift'), NativeGeneratorTarget.swift);
      expect(facade.targetForOutputPath('lib/src/generated/cpp/camera.bridge.g.h'), NativeGeneratorTarget.cppHeader);
      expect(facade.targetForOutputPath('lib/src/generated/cpp/camera.bridge.g.cpp'), NativeGeneratorTarget.cppBridge);
      expect(facade.targetForOutputPath('lib/src/generated/cmake/camera.CMakeLists.g.txt'), NativeGeneratorTarget.cmake);
      expect(facade.targetForOutputPath('lib/src/generated/cpp/camera.native.g.h'), NativeGeneratorTarget.cppInterface);
      expect(facade.targetForOutputPath('lib/src/generated/cpp/camera.impl.g.cpp'), NativeGeneratorTarget.cppImplStarter);
      expect(facade.targetForOutputPath('lib/src/generated/cpp/test/camera.mock.g.h'), NativeGeneratorTarget.cppMockHeader);
      expect(facade.targetForOutputPath('lib/src/generated/cpp/test/camera.test.g.cpp'), NativeGeneratorTarget.cppTestStarter);
      // PX18: web bridge
      expect(facade.targetForOutputPath('lib/src/generated/web/camera.web.bridge.g.dart'), NativeGeneratorTarget.webBridge);
      expect(facade.targetForOutputPath('lib/src/camera.txt'), isNull);
    });

    test('can isolate a single language generator with a custom facade', () {
      final facade = NativeGeneratorFacade([
        FunctionNativeCodeGenerator(
          NativeGeneratorTarget.kotlin,
          '.bridge.g.kt',
          (spec) => 'kotlin:${spec.dartClassName}',
        ),
      ]);

      expect(facade.generate(NativeGeneratorTarget.kotlin, _spec()), 'kotlin:Camera');
      expect(
        () => facade.generate(NativeGeneratorTarget.swift, _spec()),
        throwsStateError,
      );
    });

    test('default facade delegates Dart FFI generation without changing output shape', () {
      final facade = NativeGeneratorFacade.defaults();
      final out = facade.generate(NativeGeneratorTarget.dartFfi, _spec());

      expect(out, contains("part of 'camera.native.dart';"));
      expect(out, contains('class _CameraImpl extends Camera'));
    });

    test('routes every canonical builder output through the facade', () {
      final facade = NativeGeneratorFacade.defaults();
      final outputPaths = nitroBuilderExtensions.values.expand((paths) => paths);

      final targets = <NativeGeneratorTarget>{};
      for (final template in outputPaths) {
        final path = template.replaceAll('{{dir}}/', 'src/').replaceAll('{{file}}', 'camera');
        final target = facade.targetForOutputPath(path);
        expect(target, isNotNull, reason: '$template should have a generator facade route');
        targets.add(target!);
      }

      expect(targets, facade.targets.toSet());
    });

    test('derives build extensions, aliases and output paths from bundle metadata', () {
      final facade = NativeGeneratorFacade.defaults();

      expect(
        facade.buildExtensions(),
        equals(nitroBuilderExtensions),
      );
      final aliases = facade.targetAliases;
      expect(aliases['dart'], {'.g.dart'});
      expect(
        aliases['android'],
        {'.g.dart', '.bridge.g.kt', '.bridge.g.h', '.bridge.g.cpp', '.CMakeLists.g.txt'},
      );
      expect(
        aliases['ios'],
        {'.g.dart', '.bridge.g.swift', '.bridge.g.h', '.bridge.g.cpp', '.CMakeLists.g.txt'},
      );
      expect(aliases['cpp'], {'.bridge.g.h', '.bridge.g.cpp', '.native.g.h'});
      expect(aliases['cpp_native'], {'.native.g.h', '.mock.g.h', '.test.g.cpp'});
      expect(aliases['test'], {'.mock.g.h', '.test.g.cpp'});
      expect(aliases['web'], {'.web.bridge.g.dart'});

      expect(
        facade.outputPathsFor(dir: 'src', file: 'camera'),
        containsAll([
          'lib/src/camera.g.dart',
          'lib/src/generated/kotlin/camera.bridge.g.kt',
          'lib/src/generated/web/camera.web.bridge.g.dart',
          'lib/src/generated/native/camera.ffi.g.dart',
          'lib/src/camera.platform.g.dart',
        ]),
      );
      expect(
        facade.outputPathsFor(dir: '', file: 'camera'),
        contains('lib/camera.g.dart'),
      );
      expect(
        NativeGeneratorFacade.resolveOutputTemplate(
          'lib/{{dir}}/{{file}}.g.dart',
          dir: '',
          file: 'camera',
        ),
        'lib/camera.g.dart',
      );
    });

    test('new language bundles extend outputs, aliases and generation without core edits', () {
      const rustTarget = NativeGeneratorTarget('rust');
      final rustBundle = NativeGeneratorBundle(
        language: const NativeGeneratorLanguage('rust'),
        directory: 'rust',
        generators: [
          FunctionNativeCodeGenerator(
            rustTarget,
            '.bridge.g.rs',
            (spec) => 'rust:${spec.dartClassName}',
            outputTemplate: 'lib/{{dir}}/generated/rust/{{file}}.bridge.g.rs',
          ),
        ],
        aliases: const {
          'rust': [rustTarget],
          'android': [rustTarget],
        },
      );
      final facade = NativeGeneratorFacade.fromBundles([
        ...defaultNativeGeneratorBundles(),
        rustBundle,
      ]);

      expect(facade.generate(rustTarget, _spec()), 'rust:Camera');
      expect(
        facade.buildExtensions().values.expand((paths) => paths),
        contains('lib/{{dir}}/generated/rust/{{file}}.bridge.g.rs'),
      );
      expect(facade.targetAliases['rust'], {'.bridge.g.rs'});
      expect(facade.targetAliases['android'], contains('.bridge.g.rs'));
      expect(
        facade.targetForOutputPath('lib/src/generated/rust/camera.bridge.g.rs'),
        rustTarget,
      );
    });

    test('rejects aliases that reference an unregistered target', () {
      expect(
        () => NativeGeneratorFacade.fromBundles([
          NativeGeneratorBundle(
            language: const NativeGeneratorLanguage('broken'),
            directory: 'broken',
            generators: const [],
            aliases: const {
              'broken': [NativeGeneratorTarget.swift],
            },
          ),
        ]),
        throwsStateError,
      );
    });

    test('defaults are separated into language-owned bundles', () {
      final facade = NativeGeneratorFacade.defaults();

      expect(
        facade.bundles.map((bundle) => bundle.language),
        [
          NativeGeneratorLanguage.dart,
          NativeGeneratorLanguage.kotlin,
          NativeGeneratorLanguage.swift,
          NativeGeneratorLanguage.cBridge,
          NativeGeneratorLanguage.cppNative,
          NativeGeneratorLanguage.build,
          NativeGeneratorLanguage.web, // PX18
        ],
      );
      expect(facade.bundleFor(NativeGeneratorLanguage.dart)?.directory, 'dart');
      expect(facade.bundleFor(NativeGeneratorLanguage.cBridge)?.directory, 'c_bridge');
      expect(facade.bundleFor(NativeGeneratorLanguage.cppNative)?.directory, 'cpp_native');
      expect(facade.bundleFor(NativeGeneratorLanguage.build)?.directory, 'cmake');
      expect(
        facade.bundleFor(NativeGeneratorLanguage.cBridge)?.generators.map((generator) => generator.target),
        [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      );
      expect(
        facade.bundleFor(NativeGeneratorLanguage.cppNative)?.generators.map((generator) => generator.target),
        [
          NativeGeneratorTarget.cppInterface,
          NativeGeneratorTarget.cppImplStarter,
          NativeGeneratorTarget.cppMockHeader,
          NativeGeneratorTarget.cppTestStarter,
        ],
      );
    });

    test('language bundles expose plug-in command hooks', () {
      final facade = NativeGeneratorFacade.defaults();

      expect(
        facade.commandsFor(NativeGeneratorLanguage.cBridge).map((command) => command.name),
        contains('optimize'),
      );
      expect(
        facade.commandsFor(NativeGeneratorLanguage.cBridge).single.defaultArgs,
        contains('-O2'),
      );
      expect(
        facade.commandsFor(NativeGeneratorLanguage.build).map((command) => command.name),
        contains('configure'),
      );
      expect(facade.commandsFor(NativeGeneratorLanguage.custom), isEmpty);
    });

    test('rejects duplicate target registrations', () {
      expect(
        () => NativeGeneratorFacade([
          FunctionNativeCodeGenerator(NativeGeneratorTarget.kotlin, '.bridge.g.kt', (_) => 'one'),
          FunctionNativeCodeGenerator(NativeGeneratorTarget.kotlin, '.other.g.kt', (_) => 'two'),
        ]),
        throwsStateError,
      );
    });

    test('rejects duplicate output suffix registrations', () {
      expect(
        () => NativeGeneratorFacade([
          FunctionNativeCodeGenerator(NativeGeneratorTarget.kotlin, '.bridge.g.kt', (_) => 'one'),
          FunctionNativeCodeGenerator(NativeGeneratorTarget.swift, '.bridge.g.kt', (_) => 'two'),
        ]),
        throwsStateError,
      );
    });

    test('rejects duplicate language bundle registrations', () {
      NativeGeneratorBundle bundle(String suffix) {
        return NativeGeneratorBundle(
          language: NativeGeneratorLanguage.kotlin,
          directory: 'kotlin',
          generators: [
            FunctionNativeCodeGenerator(NativeGeneratorTarget.kotlin, suffix, (_) => 'kotlin'),
          ],
        );
      }

      expect(
        () => NativeGeneratorFacade.fromBundles([
          bundle('.bridge.g.kt'),
          bundle('.other.g.kt'),
        ]),
        throwsStateError,
      );
    });
  });
}

BridgeSpec _spec() {
  return BridgeSpec(
    dartClassName: 'Camera',
    lib: 'camera',
    namespace: 'camera',
    androidImpl: NativeImpl.kotlin,
    sourceUri: 'camera.native.dart',
    functions: [
      BridgeFunction(
        dartName: 'ping',
        cSymbol: 'camera_ping',
        isAsync: false,
        returnType: BridgeType(name: 'void'),
        params: const [],
      ),
    ],
  );
}
