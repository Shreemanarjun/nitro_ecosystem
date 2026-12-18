import '../../native_generator_model.dart';
import 'swift_generator.dart';

NativeGeneratorBundle swiftGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.swift,
    directory: 'swift',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.swift,
        '.bridge.g.swift',
        SwiftGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/swift/{{file}}.bridge.g.swift',
      ),
    ],
    commands: const [
      NativeGeneratorCommand(
        name: 'optimize',
        description: 'Apply Swift bridge generation optimization options.',
        defaultArgs: ['whole-module'],
      ),
    ],
    aliases: const {
      'swift': [NativeGeneratorTarget.swift],
      'ios': [NativeGeneratorTarget.swift],
      'macos': [NativeGeneratorTarget.swift],
      'apple': [NativeGeneratorTarget.swift],
    },
  );
}
