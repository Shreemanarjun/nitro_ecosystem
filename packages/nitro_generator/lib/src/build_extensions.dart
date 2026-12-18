// Canonical buildExtensions map for NitroGeneratorBuilder.
//
// Derived from the registered language bundles' generator output templates,
// so adding a language bundle adds its outputs without touching this file.
// Extracted into a standalone file so that tests can import just this map
// without transitively pulling in source_gen (which imports dart:mirrors)
// — a library that is unavailable in the Flutter test runner.
import 'generators/native_generator_facade.dart';

final Map<String, List<String>> nitroBuilderExtensions = NativeGeneratorFacade.defaults().buildExtensions();
