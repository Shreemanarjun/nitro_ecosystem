// GitHub #61: the vendored `dart_api_dl.c` is copied into every nitro plugin,
// so an iOS/macOS SPM app that links two or more plugins links their object
// files together. Each `Dart_*_DL` symbol must be WEAK or the second copy is a
// duplicate definition. This compiles the real vendored file as several
// translation units and links the actual multi-plugin scenarios, with a
// derived "strong" variant as the control that proves the test detects the bug.
//
// Needs a C/C++ compiler; skips cleanly when clang is absent so pure-Dart CI
// stays green.
import 'dart:io';

import 'package:test/test.dart';

void main() {
  final hasClang = Process.runSync('which', ['clang']).exitCode == 0;

  group('dart_api_dl.c multi-plugin link (#61)', () {
    late Directory tmp;
    const inc = 'src/native'; // cwd is packages/nitro under `dart test`
    late String weakC;
    late String strongC;
    late String mainO;

    setUpAll(() {
      final weakSrc = File('$inc/dart_api_dl.c').readAsStringSync();
      tmp = Directory.systemTemp.createTempSync('dldl_');
      weakC = '${tmp.path}/weak.c';
      File(weakC).writeAsStringSync(weakSrc);

      // Strong control: neuter the weak macro's active definition, so every
      // symbol is strong again — exactly what two pre-fix plugins each shipped.
      strongC = '${tmp.path}/strong.c';
      final strongSrc = weakSrc.replaceAll(
        '#define NITRO_DL_WEAK __attribute__((weak))',
        '#define NITRO_DL_WEAK /* strong (test control) */',
      );
      // Guard: the neutering must have actually changed the file.
      if (strongSrc == weakSrc) {
        fail('could not derive a strong control — the weak macro definition changed shape');
      }
      File(strongC).writeAsStringSync(strongSrc);

      final mainC = '${tmp.path}/main.c';
      File(mainC).writeAsStringSync(
        'extern int Dart_InitializeApiDL(void*);\n'
        'int main(void) { return Dart_InitializeApiDL((void*)0) ? 1 : 0; }\n',
      );
      mainO = '${tmp.path}/main.o';
      final r = Process.runSync('clang', ['-c', mainC, '-o', mainO]);
      if (r.exitCode != 0) fail('main compile failed: ${r.stderr}');
    });

    tearDownAll(() => tmp.deleteSync(recursive: true));

    String obj(String src, {required bool cpp, required String tag}) {
      final o = '${tmp.path}/$tag.o';
      final r = Process.runSync(cpp ? 'clang++' : 'clang', [
        if (cpp) ...['-x', 'c++'],
        '-I', inc, '-c', src, '-o', o,
      ]);
      if (r.exitCode != 0) fail('compile $tag failed: ${r.stderr}');
      return o;
    }

    ProcessResult link(List<String> objs, {bool cpp = false}) =>
        Process.runSync(cpp ? 'clang++' : 'clang', [...objs, mainO, '-o', '${tmp.path}/out']);

    test('two weak plugins coalesce and link', () {
      final r = link([obj(weakC, cpp: false, tag: 'w1'), obj(weakC, cpp: false, tag: 'w2')]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });

    test('three weak plugins link', () {
      final r = link([
        obj(weakC, cpp: false, tag: 'wa'),
        obj(weakC, cpp: false, tag: 'wb'),
        obj(weakC, cpp: false, tag: 'wc'),
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });

    test('control: two STRONG plugins fail with a duplicate-definition error', () {
      final r = link([obj(strongC, cpp: false, tag: 's1'), obj(strongC, cpp: false, tag: 's2')]);
      expect(r.exitCode, isNot(0));
      final err = '${r.stderr}'.toLowerCase();
      expect(err, anyOf(contains('duplicate symbol'), contains('multiple definition')),
          reason: 'expected a dup-symbol error, got: $err');
    });

    test('partial upgrade: one strong + one weak still links (weak yields to strong)', () {
      final r = link([obj(strongC, cpp: false, tag: 'ps'), obj(weakC, cpp: false, tag: 'pw')]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });

    test('two weak plugins compiled as C++ (the @Native path) link', () {
      final r = link([obj(weakC, cpp: true, tag: 'cpp1'), obj(weakC, cpp: true, tag: 'cpp2')], cpp: true);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });

    test('runtime: Dart_InitializeApiDL populates the weak globals and version-checks', () {
      final itC = '${tmp.path}/it.c';
      File(itC).writeAsStringSync('''
#include "dart_api_dl.h"
#include "dart_version.h"
#include "internal/dart_api_dl_impl.h"
static void fake_post(void) {}
int main(void) {
  static const DartApiEntry e[] = { { "Dart_PostCObject", fake_post }, { 0, 0 } };
  const DartApi api = { DART_API_DL_MAJOR_VERSION, 0, e };
  if (Dart_InitializeApiDL((void*)&api) != 0) return 1;
  if (Dart_PostCObject_DL != (Dart_PostCObject_Type)(void*)fake_post) return 2;
  const DartApi bad = { DART_API_DL_MAJOR_VERSION + 1, 0, e };
  if (Dart_InitializeApiDL((void*)&bad) != -1) return 3;
  return 0;
}
''');
      final itO = '${tmp.path}/it.o';
      final c = Process.runSync('clang', ['-I', inc, '-c', itC, '-o', itO]);
      if (c.exitCode != 0) fail('init-test compile failed: ${c.stderr}');
      // Link against two weak copies so the shared (coalesced) globals are exercised.
      final exe = '${tmp.path}/it_exe';
      final l = Process.runSync('clang', [itO, obj(weakC, cpp: false, tag: 'rt'), '-o', exe]);
      expect(l.exitCode, 0, reason: '${l.stderr}');
      final run = Process.runSync(exe, []);
      expect(run.exitCode, 0, reason: 'init runtime check failed with code ${run.exitCode}');
    });

    // #68: on Android the file also defines __cxa_demangle, to keep libc++'s
    // demangler out of the plugin library. It must honour the real function's
    // buffer contract and never hand back NULL for a valid name, so a caller
    // that skips the NULL check cannot crash. Compiled here with -D__ANDROID__.
    test('Android __cxa_demangle stand-in: returns the name unchanged, follows the buffer contract', () {
      final stubC = '${tmp.path}/stub_main.c';
      File(stubC).writeAsStringSync('''
#include <stdlib.h>
#include <string.h>
char* __cxa_demangle(const char*, char*, size_t*, int*);
int main(void) {
  const char* name = "St13runtime_error";
  int st = 7;
  char* a = __cxa_demangle(name, 0, 0, &st);            /* no buffer: malloc'd copy */
  if (!a || a == name || strcmp(a, name) || st != 0) return 1;
  free(a);
  size_t n = 4;
  char* b = __cxa_demangle(name, (char*)malloc(n), &n, 0); /* too small: grown; status optional */
  if (!b || strcmp(b, name) || n != strlen(name) + 1) return 2;
  char* c = __cxa_demangle("i", b, &n, &st);             /* fits: same buffer, length kept */
  if (c != b || strcmp(c, "i") || n != strlen(name) + 1 || st != 0) return 3;
  free(c);
  if (__cxa_demangle(0, 0, 0, &st) || st != -3) return 4; /* invalid arguments, as libc++abi */
  char fixed[4];
  if (__cxa_demangle("i", fixed, 0, &st) || st != -3) return 5;
  return 0;
}
''');
      final exe = '${tmp.path}/stub_exe';
      final build = Process.runSync('clang', ['-D__ANDROID__', '-I', inc, weakC, stubC, '-o', exe]);
      expect(build.exitCode, 0, reason: '${build.stderr}');
      expect(Process.runSync(exe, []).exitCode, 0, reason: 'exit code names the failed case');

      // Opt-out: with NITRO_KEEP_DEMANGLER the file defines no __cxa_demangle.
      final keepO = '${tmp.path}/keep.o';
      final keep = Process.runSync('clang', ['-D__ANDROID__', '-DNITRO_KEEP_DEMANGLER', '-I', inc, '-c', weakC, '-o', keepO]);
      expect(keep.exitCode, 0, reason: '${keep.stderr}');
      expect('${Process.runSync('nm', [keepO]).stdout}', isNot(contains('__cxa_demangle')));
    }, skip: Platform.isWindows ? 'weak + hidden is an ELF/Mach-O attribute pair' : false);
  }, skip: hasClang ? false : 'clang not on PATH');
}
