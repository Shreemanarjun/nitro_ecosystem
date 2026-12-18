import '../../native_generator_model.dart';
import 'dart_ffi_generator.dart';

NativeGeneratorBundle dartGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.dart,
    directory: 'dart',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.dartFfi,
        '.g.dart',
        DartFfiGenerator.generate,
        outputTemplate: 'lib/{{dir}}/{{file}}.g.dart',
        formatOutput: true,
      ),
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.dartFfiLibrary,
        '.ffi.g.dart',
        DartFfiGenerator.generateFfiLibrary,
        outputTemplate: 'lib/{{dir}}/generated/native/{{file}}.ffi.g.dart',
        formatOutput: true,
      ),
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.dartPlatformShim,
        '.platform.g.dart',
        DartFfiGenerator.generatePlatformShim,
        outputTemplate: 'lib/{{dir}}/{{file}}.platform.g.dart',
        formatOutput: true,
      ),
    ],
    commands: const [
      NativeGeneratorCommand(
        name: 'format',
        description: 'Format generated Dart FFI output.',
        defaultArgs: ['dart', 'format'],
      ),
    ],
    aliases: const {
      'dart': [NativeGeneratorTarget.dartFfi],
      'ffi': [NativeGeneratorTarget.dartFfi],
      'android': [NativeGeneratorTarget.dartFfi],
      'ios': [NativeGeneratorTarget.dartFfi],
      'macos': [NativeGeneratorTarget.dartFfi],
      'apple': [NativeGeneratorTarget.dartFfi],
      'windows': [NativeGeneratorTarget.dartFfi],
      'linux': [NativeGeneratorTarget.dartFfi],
      'desktop': [NativeGeneratorTarget.dartFfi],
    },
  );
}
