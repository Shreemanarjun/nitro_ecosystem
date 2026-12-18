import '../../native_generator_model.dart';
import 'web_bridge_generator.dart';

NativeGeneratorBundle webGeneratorBundle() {
  return NativeGeneratorBundle(
    language: NativeGeneratorLanguage.web,
    directory: 'web',
    generators: [
      FunctionNativeCodeGenerator(
        NativeGeneratorTarget.webBridge,
        '.web.bridge.g.dart',
        WebBridgeGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/web/{{file}}.web.bridge.g.dart',
        formatOutput: true,
      ),
    ],
    aliases: const {
      'web': [NativeGeneratorTarget.webBridge],
      'wasm': [NativeGeneratorTarget.webBridge],
    },
  );
}
