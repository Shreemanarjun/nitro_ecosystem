// The generator is a pipeline: extract → validate → generate. Every step after
// extraction reads only the BridgeSpec model, so a backend can be changed
// without the analyzer and a rule without a backend. Imports are the only way
// to break that, so they are checked here instead of described in a document.
import 'dart:io';

import 'package:test/test.dart';

void main() {
  final directive = RegExp(r'''^(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);
  // path (forward slashes, from the package root) → the URIs it imports or exports
  final imports = {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
      f.path.replaceAll(r'\', '/'): directive.allMatches(f.readAsStringSync()).map((m) => m.group(1)!).toList(),
  };

  /// `file → import` pairs where a file selected by [from] imports something [banned].
  List<String> offenders(bool Function(String file) from, bool Function(String uri) banned) => [
    for (final MapEntry(key: file, value: uris) in imports.entries)
      if (from(file))
        for (final uri in uris)
          if (banned(uri)) '$file → $uri',
  ];

  bool isExtractor(String uri) => uri.contains('extraction/') || uri.endsWith('spec_extractor.dart');
  bool isValidator(String uri) => uri.contains('validation/') || uri.endsWith('spec_validator.dart');
  bool isGenerator(String uri) => uri.contains('generators/');

  test('the scan sees the three pipeline steps', () {
    expect(imports.keys, contains('lib/src/spec_extractor.dart'));
    expect(imports.keys, contains('lib/src/spec_validator.dart'));
    expect(imports.keys.where((f) => f.startsWith('lib/src/generators/')), isNotEmpty);
  });

  test('only the extractor and the builder entry point use the analyzer or the build system', () {
    const allowed = {'lib/builder.dart', 'lib/src/spec_extractor.dart'};
    expect(
      offenders(
        (file) => !allowed.contains(file) && !file.startsWith('lib/src/extraction/'),
        (uri) => uri.startsWith('package:analyzer/') || uri.startsWith('package:build/') || uri.startsWith('package:source_gen/'),
      ),
      isEmpty,
      reason: 'everything after extraction reads BridgeSpec; put the analyzer work in lib/src/extraction/',
    );
  });

  test('a generator reads the model, never the extractor or the validator', () {
    expect(offenders((file) => file.startsWith('lib/src/generators/'), (uri) => isExtractor(uri) || isValidator(uri)), isEmpty);
  });

  test('validation never reaches into a generator or the extractor', () {
    expect(
      offenders((file) => file.startsWith('lib/src/validation/') || file == 'lib/src/spec_validator.dart', (uri) => isGenerator(uri) || isExtractor(uri)),
      isEmpty,
    );
  });

  test('extraction never reaches into validation or a generator', () {
    expect(
      offenders((file) => file.startsWith('lib/src/extraction/') || file == 'lib/src/spec_extractor.dart', (uri) => isGenerator(uri) || isValidator(uri)),
      isEmpty,
    );
  });
}
