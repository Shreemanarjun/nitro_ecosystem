import '../../native_generator_model.dart';
import 'cmake_generator.dart';

NativeGeneratorBundle cmakeGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.build,
    directory: 'cmake',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cmake,
        '.CMakeLists.g.txt',
        CMakeGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/cmake/{{file}}.CMakeLists.g.txt',
        typeOnlyPlaceholder: true,
      ),
    ],
    commands: const [
      NativeGeneratorCommand(
        name: 'configure',
        description: 'Configure native build-system generation options.',
        defaultArgs: ['cmake'],
      ),
    ],
    aliases: const {
      'cmake': [NativeGeneratorTarget.cmake],
      'build': [NativeGeneratorTarget.cmake],
      'android': [NativeGeneratorTarget.cmake],
      'ios': [NativeGeneratorTarget.cmake],
      'macos': [NativeGeneratorTarget.cmake],
      'apple': [NativeGeneratorTarget.cmake],
      'windows': [NativeGeneratorTarget.cmake],
      'linux': [NativeGeneratorTarget.cmake],
      'desktop': [NativeGeneratorTarget.cmake],
    },
  );
}
