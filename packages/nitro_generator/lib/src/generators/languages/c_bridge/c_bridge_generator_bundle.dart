import '../../native_generator_model.dart';
import 'cpp_bridge_generator.dart';
import 'cpp_header_generator.dart';

NativeGeneratorBundle cBridgeGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.cBridge,
    directory: 'c_bridge',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cppHeader,
        '.bridge.g.h',
        CppHeaderGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/cpp/{{file}}.bridge.g.h',
      ),
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cppBridge,
        '.bridge.g.cpp',
        CppBridgeGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/cpp/{{file}}.bridge.g.cpp',
        typeOnlyPlaceholder: true,
      ),
    ],
    commands: const [
      NativeGeneratorCommand(
        name: 'optimize',
        description: 'Apply C bridge compiler optimization flags.',
        defaultArgs: ['-O2', '-fvisibility=hidden'],
      ),
    ],
    aliases: const {
      'cbridge': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'c_bridge': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'bridge': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'cpp': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'android': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'ios': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'macos': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'apple': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'windows': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'linux': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
      'desktop': [NativeGeneratorTarget.cppHeader, NativeGeneratorTarget.cppBridge],
    },
  );
}
