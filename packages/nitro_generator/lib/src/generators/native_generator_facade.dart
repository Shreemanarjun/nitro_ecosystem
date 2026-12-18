import '../bridge_spec.dart';
import 'languages/c_bridge/c_bridge_generator_bundle.dart';
import 'languages/cmake/cmake_generator_bundle.dart';
import 'languages/cpp_native/cpp_native_generator_bundle.dart';
import 'languages/dart/dart_generator_bundle.dart';
import 'languages/kotlin/kotlin_generator_bundle.dart';
import 'languages/swift/swift_generator_bundle.dart';
import 'languages/web/web_generator_bundle.dart';
import 'native_generator_model.dart';

export 'native_generator_model.dart';

/// Canonical build_runner input pattern for a Nitrogen spec.
const String nitroBuilderInputPattern = '^lib/{{dir}}/{{file}}.native.dart';

final class NativeGeneratorFacade {
  final List<NativeGeneratorBundle> bundles;
  final List<NativeCodeGenerator> _orderedGenerators;
  final Map<NativeGeneratorTarget, NativeCodeGenerator> _generators;
  final Map<String, Set<String>> _targetAliases;

  NativeGeneratorFacade(Iterable<NativeCodeGenerator> generators)
    : this.fromBundles([
        NativeGeneratorBundle(
          language: NativeGeneratorLanguage.custom,
          directory: 'custom',
          generators: generators,
        ),
      ]);

  NativeGeneratorFacade.fromBundles(Iterable<NativeGeneratorBundle> bundles) : this._(List.unmodifiable(bundles));

  NativeGeneratorFacade._(this.bundles) : _orderedGenerators = List.unmodifiable(bundles.expand((bundle) => bundle.generators)), _generators = _indexByTarget(bundles), _targetAliases = _indexAliases(bundles);

  factory NativeGeneratorFacade.defaults() {
    return NativeGeneratorFacade.fromBundles(defaultNativeGeneratorBundles());
  }

  /// Every registered target, in bundle registration order.
  List<NativeGeneratorTarget> get targets => List.unmodifiable(_orderedGenerators.map((generator) => generator.target));

  /// Every registered generator, in bundle registration order.
  List<NativeCodeGenerator> get generators => _orderedGenerators;

  NativeCodeGenerator? generatorFor(NativeGeneratorTarget target) => _generators[target];

  String generate(NativeGeneratorTarget target, BridgeSpec spec) {
    final generator = _generators[target];
    if (generator == null) {
      throw StateError('No native generator registered for $target.');
    }
    return generator.generate(spec);
  }

  NativeCodeGenerator? generatorForOutputPath(String path) {
    // Use longest-suffix-match so that `.web.bridge.g.dart` wins over `.g.dart`
    // when both suffixes match the same path.
    NativeCodeGenerator? best;
    for (final generator in _orderedGenerators) {
      if (path.endsWith(generator.outputSuffix)) {
        if (best == null || generator.outputSuffix.length > best.outputSuffix.length) {
          best = generator;
        }
      }
    }
    return best;
  }

  NativeGeneratorTarget? targetForOutputPath(String path) => generatorForOutputPath(path)?.target;

  NativeGeneratorBundle? bundleFor(NativeGeneratorLanguage language) {
    for (final bundle in bundles) {
      if (bundle.language == language) return bundle;
    }
    return null;
  }

  List<NativeGeneratorCommand> commandsFor(NativeGeneratorLanguage language) {
    return bundleFor(language)?.commands ?? const [];
  }

  /// build_runner `buildExtensions` derived from each generator's declared
  /// [NativeCodeGenerator.outputTemplate]. Adding a generator bundle
  /// automatically adds its outputs here.
  Map<String, List<String>> buildExtensions({String inputPattern = nitroBuilderInputPattern}) {
    return {
      inputPattern: [
        for (final generator in _orderedGenerators)
          if (generator.outputTemplate case final template?) template,
      ],
    };
  }

  /// CLI `--targets` alias table built from the bundles' declared aliases,
  /// resolved to output suffixes. Platform aliases that span bundles merge.
  Map<String, Set<String>> get targetAliases {
    return {
      for (final entry in _targetAliases.entries) entry.key: Set.unmodifiable(entry.value),
    };
  }

  /// Resolves a generator's [NativeCodeGenerator.outputTemplate] for a spec
  /// directory under `lib/` (possibly empty) and file stem.
  static String resolveOutputTemplate(String template, {required String dir, required String file}) {
    final placeholderDir = '{{dir}}/';
    final withFile = template.replaceAll('{{file}}', file);
    if (dir.isEmpty) return withFile.replaceAll(placeholderDir, '');
    return withFile.replaceAll('{{dir}}', dir);
  }

  /// Every output path (relative to the plugin root, `/`-separated) a spec in
  /// [dir]/[file] produces across all registered generators.
  List<String> outputPathsFor({required String dir, required String file}) {
    return [
      for (final generator in _orderedGenerators)
        if (generator.outputTemplate case final template?) resolveOutputTemplate(template, dir: dir, file: file),
    ];
  }

  static Map<NativeGeneratorTarget, NativeCodeGenerator> _indexByTarget(Iterable<NativeGeneratorBundle> bundles) {
    final byTarget = <NativeGeneratorTarget, NativeCodeGenerator>{};
    final suffixes = <String>{};
    final languages = <NativeGeneratorLanguage>{};

    for (final bundle in bundles) {
      if (!languages.add(bundle.language)) {
        throw StateError('Duplicate native generator bundle registered for ${bundle.language}.');
      }
      for (final generator in bundle.generators) {
        if (byTarget.containsKey(generator.target)) {
          throw StateError('Duplicate native generator registered for ${generator.target}.');
        }
        if (!suffixes.add(generator.outputSuffix)) {
          throw StateError('Duplicate native generator output suffix ${generator.outputSuffix}.');
        }
        byTarget[generator.target] = generator;
      }
    }
    return byTarget;
  }

  static Map<String, Set<String>> _indexAliases(List<NativeGeneratorBundle> bundles) {
    final byTarget = _indexByTarget(bundles);
    final aliases = <String, Set<String>>{};
    for (final bundle in bundles) {
      for (final entry in bundle.aliases.entries) {
        final suffixes = aliases.putIfAbsent(entry.key, () => <String>{});
        for (final target in entry.value) {
          final generator = byTarget[target];
          if (generator == null) {
            throw StateError(
              'Alias "${entry.key}" in bundle ${bundle.language} references '
              'unregistered target $target.',
            );
          }
          suffixes.add(generator.outputSuffix);
        }
      }
    }
    return aliases;
  }
}

List<NativeGeneratorBundle> defaultNativeGeneratorBundles() {
  return [
    dartGeneratorBundle(),
    kotlinGeneratorBundle(),
    swiftGeneratorBundle(),
    cBridgeGeneratorBundle(),
    cppNativeGeneratorBundle(),
    cmakeGeneratorBundle(),
    webGeneratorBundle(), // PX18
  ];
}
