import '../../native_generator_model.dart';
import 'kotlin_generator.dart';

NativeGeneratorBundle kotlinGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.kotlin,
    directory: 'kotlin',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.kotlin,
        '.bridge.g.kt',
        KotlinGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/kotlin/{{file}}.bridge.g.kt',
      ),
    ],
    commands: const [
      NativeGeneratorCommand(
        name: 'optimize',
        description: 'Apply Kotlin bridge generation optimization options.',
        defaultArgs: ['jvm-inline'],
      ),
    ],
    aliases: const {
      'kotlin': [NativeGeneratorTarget.kotlin],
      'android': [NativeGeneratorTarget.kotlin],
    },
  );
}
