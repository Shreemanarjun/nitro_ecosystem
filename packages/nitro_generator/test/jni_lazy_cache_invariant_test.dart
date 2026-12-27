// Invariant behind lazy JNI cache initialization:
// every generated Dart-facing C bridge function that reads cached JNI class,
// method or field IDs must resolve JNIEnv through GetEnv() first, because
// GetEnv() is what populates the lazy cache after registerClass().
//
// Java → native helpers (`emit_*`, `post*ToPort`) receive their JNIEnv from the
// JVM and only run after an instance exists (instance creation already went
// through GetEnv()); pack/unpack helpers take an env from their caller.
import 'package:nitro_generator/src/generators/languages/c_bridge/cpp_bridge_generator.dart';
import 'package:test/test.dart';

import 'test_utils.dart';

final _cachedId = RegExp(r'\b(?:g_mid_|g_fid_|g_cls_|g_ctor_)\w+');
final _packCall = RegExp(r'\b(?:pack_\w+_from_jni|unpack_\w+_to_jni)\s*\(');
final _functionHeader = RegExp(r'^([A-Za-z_][^\n;{}]*?\))\s*\{', multiLine: true);

List<(String, String)> _functions(String source) {
  final out = <(String, String)>[];
  for (final m in _functionHeader.allMatches(source)) {
    final header = m.group(1)!.trim();
    final open = m.end - 1;
    var depth = 0;
    var i = open;
    while (i < source.length) {
      final ch = source.codeUnitAt(i);
      if (ch == 0x7b) {
        depth++;
      } else if (ch == 0x7d) {
        depth--;
        if (depth == 0) break;
      }
      i++;
    }
    out.add((header, source.substring(open + 1, i)));
  }
  return out;
}

void main() {
  final specs = <String, dynamic>{
    'simple': simpleSpec(),
    'struct stream': structStreamSpec(),
    'rich': richSpec(),
    'record': singleRecordSpec(),
    'async struct return': asyncStructReturnSpec(),
  };

  group('generated JNI lazy-cache invariant', () {
    test('every non-helper C bridge function using cached JNI IDs calls GetEnv()', () {
      var checked = 0;
      for (final entry in specs.entries) {
        final cpp = CppBridgeGenerator.generate(entry.value);
        for (final (header, body) in _functions(cpp)) {
          final usesCache = _cachedId.hasMatch(body) || _packCall.hasMatch(body);
          if (!usesCache) continue;
          checked++;
          if (header.startsWith('JNIEXPORT')) continue;
          if (header.contains('nitro_cache_jni_ids') || header.contains('nitro_find_class') || header.contains('registerClass') || header.contains('JNI_OnLoad')) {
            continue;
          }
          if (header.contains('pack_') || header.contains('unpack_')) continue;
          expect(
            body.contains('GetEnv()'),
            isTrue,
            reason: '${entry.key}: $header uses cached JNI IDs without GetEnv()',
          );
        }
      }
      expect(checked, greaterThan(50), reason: 'spec set should exercise cached JNI helpers');
    });

    test('GetEnv populates the lazy cache under the mutex', () {
      final cpp = CppBridgeGenerator.generate(simpleSpec());
      expect(cpp, contains('std::lock_guard<std::mutex> _lk(g_nitro_methods_mutex);'));
      expect(cpp, contains('if (g_bridgeClass != nullptr && !g_nitro_methods_ready.load(std::memory_order_relaxed)) {'));
      expect(cpp, contains('nitro_cache_jni_ids(env);'));
      expect(cpp, contains('static jclass nitro_find_class(JNIEnv* env, const char* name)'));
      expect(cpp, contains('g_mid_class_loader_load_class'));
    });
  });
}
