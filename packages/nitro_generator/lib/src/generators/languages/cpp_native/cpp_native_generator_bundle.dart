import '../../native_generator_model.dart';
import 'cpp_impl_generator.dart';
import 'cpp_interface_generator.dart';
import 'cpp_mock_generator.dart';

NativeGeneratorBundle cppNativeGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.cppNative,
    directory: 'cpp_native',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cppInterface,
        '.native.g.h',
        CppInterfaceGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/cpp/{{file}}.native.g.h',
        typeOnlyPlaceholder: true,
        editableStarter: true,
      ),
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cppImplStarter,
        '.impl.g.cpp',
        CppImplGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/cpp/{{file}}.impl.g.cpp',
        editableStarter: true,
      ),
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cppMockHeader,
        '.mock.g.h',
        CppMockGenerator.generateMockHeader,
        outputTemplate: 'lib/{{dir}}/generated/cpp/test/{{file}}.mock.g.h',
        typeOnlyPlaceholder: true,
        editableStarter: true,
      ),
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.cppTestStarter,
        '.test.g.cpp',
        CppMockGenerator.generateTestStarter,
        outputTemplate: 'lib/{{dir}}/generated/cpp/test/{{file}}.test.g.cpp',
        typeOnlyPlaceholder: true,
        editableStarter: true,
      ),
    ],
    commands: const [
      NativeGeneratorCommand(
        name: 'optimize',
        description: 'Apply native C++ implementation optimization flags.',
        defaultArgs: ['-O2', '-DNITRO_NATIVE_IMPL=1'],
      ),
    ],
    aliases: const {
      'native': [NativeGeneratorTarget.cppInterface],
      'cpp_native': [
        NativeGeneratorTarget.cppInterface,
        NativeGeneratorTarget.cppMockHeader,
        NativeGeneratorTarget.cppTestStarter,
      ],
      'test': [NativeGeneratorTarget.cppMockHeader, NativeGeneratorTarget.cppTestStarter],
      'cpp': [NativeGeneratorTarget.cppInterface],
      'windows': [NativeGeneratorTarget.cppInterface],
      'linux': [NativeGeneratorTarget.cppInterface],
      'desktop': [NativeGeneratorTarget.cppInterface],
    },
  );
}
