import '../bridge_spec.dart';

/// An output target a [NativeCodeGenerator] produces.
///
/// Open value type rather than an enum: a new language bundle defines its own
/// target constants without editing the generator core.
final class NativeGeneratorTarget {
  final String id;
  const NativeGeneratorTarget(this.id);

  static const dartFfi = NativeGeneratorTarget('dartFfi');
  static const kotlin = NativeGeneratorTarget('kotlin');
  static const swift = NativeGeneratorTarget('swift');
  static const cppHeader = NativeGeneratorTarget('cppHeader');
  static const cppBridge = NativeGeneratorTarget('cppBridge');
  static const cmake = NativeGeneratorTarget('cmake');
  static const cppInterface = NativeGeneratorTarget('cppInterface');
  static const cppMockHeader = NativeGeneratorTarget('cppMockHeader');
  static const cppTestStarter = NativeGeneratorTarget('cppTestStarter');
  static const cppImplStarter = NativeGeneratorTarget('cppImplStarter');
  static const webBridge = NativeGeneratorTarget('webBridge');
  static const dartFfiLibrary = NativeGeneratorTarget('dartFfiLibrary');
  static const dartPlatformShim = NativeGeneratorTarget('dartPlatformShim');

  @override
  bool operator ==(Object other) => other is NativeGeneratorTarget && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}

/// A language backend identity. Open value type so future language bundles can
/// register without changing this file.
final class NativeGeneratorLanguage {
  final String id;
  const NativeGeneratorLanguage(this.id);

  static const dart = NativeGeneratorLanguage('dart');
  static const kotlin = NativeGeneratorLanguage('kotlin');
  static const swift = NativeGeneratorLanguage('swift');
  static const cBridge = NativeGeneratorLanguage('cBridge');
  static const cppNative = NativeGeneratorLanguage('cppNative');
  static const build = NativeGeneratorLanguage('build');
  static const web = NativeGeneratorLanguage('web');
  static const custom = NativeGeneratorLanguage('custom');

  @override
  bool operator ==(Object other) => other is NativeGeneratorLanguage && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}

final class NativeGeneratorCommand {
  final String name;
  final String description;
  final List<String> defaultArgs;

  const NativeGeneratorCommand({
    required this.name,
    required this.description,
    this.defaultArgs = const [],
  });
}

abstract class NativeCodeGenerator {
  NativeGeneratorTarget get target;
  String get outputSuffix;

  /// Output path template relative to the plugin root, using `{{dir}}` for the
  /// spec's directory under `lib/` and `{{file}}` for its stem. Drives
  /// build_runner output declarations and CLI output discovery, so adding a
  /// language does not touch either.
  String? get outputTemplate;

  /// Whether the generated source should be passed through `dart format`.
  bool get formatOutput => false;

  /// Whether a type-only spec should receive a placeholder instead of a full
  /// generation for this output.
  bool get typeOnlyPlaceholder => false;

  /// Whether the output is a write-once user-editable starter (excluded from
  /// `nitrogen generate --check` staleness gating).
  bool get editableStarter => false;

  String generate(BridgeSpec spec);
}

final class FunctionNativeCodeGenerator implements NativeCodeGenerator {
  @override
  final NativeGeneratorTarget target;
  @override
  final String outputSuffix;
  @override
  final String? outputTemplate;
  @override
  final bool formatOutput;
  @override
  final bool typeOnlyPlaceholder;
  @override
  final bool editableStarter;
  final String Function(BridgeSpec spec) _generate;

  const FunctionNativeCodeGenerator(
    this.target,
    this.outputSuffix,
    this._generate, {
    this.outputTemplate,
    this.formatOutput = false,
    this.typeOnlyPlaceholder = false,
    this.editableStarter = false,
  });

  @override
  String generate(BridgeSpec spec) => _generate(spec);
}

final class NativeGeneratorBundle {
  final NativeGeneratorLanguage language;
  final String directory;
  final List<NativeCodeGenerator> generators;
  final List<NativeGeneratorCommand> commands;

  /// CLI `--targets` aliases owned by this bundle. Keys are alias tokens and
  /// values are the targets the alias selects; the facade merges aliases across
  /// bundles (e.g. `android` collects its Dart, Kotlin, C-bridge and CMake
  /// outputs), so a new language bundle declares its own aliases here.
  final Map<String, List<NativeGeneratorTarget>> aliases;

  NativeGeneratorBundle({
    required this.language,
    required this.directory,
    required Iterable<NativeCodeGenerator> generators,
    Iterable<NativeGeneratorCommand> commands = const [],
    Map<String, List<NativeGeneratorTarget>> aliases = const {},
  }) : generators = List.unmodifiable(generators),
       commands = List.unmodifiable(commands),
       aliases = Map<String, List<NativeGeneratorTarget>>.unmodifiable(
         <String, List<NativeGeneratorTarget>>{
           for (final entry in aliases.entries) entry.key: List<NativeGeneratorTarget>.unmodifiable(entry.value),
         },
       );
}
