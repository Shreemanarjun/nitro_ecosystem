// #68: `src/native/nitro_libcxx.cmake` hides the static libc++ of an Android
// plugin library, which is only safe while no other library shares that libc++.
// Two C++ libraries that link each other do share it: hiding it there made an
// exception thrown in one uncatchable by type in the other (std::terminate on
// an emulator). So each layout below is configured with real CMake and the
// targets that got the link option are read back.
//
// Needs cmake 3.19+ on PATH; skips cleanly without it.
import 'dart:io';

import 'package:nitrogen_cli/templates/cmake_templates.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// (layout, CMake after `project()`, targets expected to hide libc++)
const _layouts = <(String, String, List<String>)>[
  (
    'two independent libraries',
    'add_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE android log)\nadd_library(b SHARED s.c)\ntarget_link_libraries(b PRIVATE android log)',
    ['a', 'b'],
  ),
  ('a library that links nothing', 'add_library(a SHARED s.c)', ['a']),
  ('one library links another', 'add_library(a SHARED s.c)\nadd_library(b SHARED s.c)\ntarget_link_libraries(b PRIVATE a log)', []),
  (
    'a static engine built here',
    'add_library(eng STATIC s.c)\ntarget_link_libraries(eng PRIVATE m)\nadd_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE eng android log)',
    ['a'],
  ),
  (
    'a static engine that pulls in a shared library',
    'add_library(x SHARED s.c)\nadd_library(eng STATIC s.c)\ntarget_link_libraries(eng PUBLIC x)\nadd_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE eng)',
    [],
  ),
  (
    'object and interface libraries',
    'add_library(o OBJECT s.c)\nadd_library(i INTERFACE)\ntarget_link_libraries(i INTERFACE log)\nadd_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE o i)',
    ['a'],
  ),
  ('a library name this file does not know', 'add_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE engine)', []),
  ('prebuilt static archives by path', 'add_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE /opt/x/libcurl.a /opt/x/libssl.a z log)', ['a']),
  ('a path to a prebuilt .so', 'add_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE /opt/x/libengine.so)', []),
  (
    'an imported shared library',
    'add_library(imp SHARED IMPORTED)\nset_target_properties(imp PROPERTIES IMPORTED_LOCATION /opt/x/libimp.so)\nadd_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE imp)',
    [],
  ),
  (
    'a generator expression',
    r'add_library(a SHARED s.c)'
        '\n'
        r'target_link_libraries(a PRIVATE $<$<CONFIG:Debug>:log>)',
    [],
  ),
  ('a raw linker flag', 'add_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE -Wl,--as-needed log)', []),
  ('an executable that links the library', 'add_library(a SHARED s.c)\nadd_executable(e s.c)\ntarget_link_libraries(e PRIVATE a)', []),
  ('a subdirectory library that links it', 'add_library(a SHARED s.c)\nadd_subdirectory(dependent)', []),
  ('a subdirectory library that does not', 'add_library(a SHARED s.c)\nadd_subdirectory(independent)', ['a', 'c']),
  ('a project library named like an NDK one', 'add_library(log SHARED s.c)\nadd_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE log)', []),
  ('a static project library named like an NDK one', 'add_library(z STATIC s.c)\nadd_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE z log)', ['a']),
  ('linked through an alias', 'add_library(a SHARED s.c)\nadd_library(ns::a ALIAS a)\nadd_library(b SHARED s.c)\ntarget_link_libraries(b PRIVATE ns::a)', []),
];

void main() {
  final version = RegExp(r'cmake version (\d+)\.(\d+)').firstMatch(_run('cmake', ['--version'])?.stdout.toString() ?? '');
  final usable = version != null && (int.parse(version.group(1)!) > 3 || int.parse(version.group(2)!) >= 19);

  group('nitro_libcxx.cmake', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('nitro_libcxx_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    /// Configures [body] and returns the shared libraries that hide libc++.
    List<String> hidden(String body, {bool android = true, bool includeLast = false}) {
      const source = 'int f(void) { return 0; }\nint main(void) { return 0; }\n';
      for (final (dir, links) in [('', null), ('dependent', 'a'), ('independent', 'log')]) {
        Directory(p.join(tmp.path, dir)).createSync(recursive: true);
        File(p.join(tmp.path, dir, 's.c')).writeAsStringSync(source);
        if (links != null) File(p.join(tmp.path, dir, 'CMakeLists.txt')).writeAsStringSync('add_library(c SHARED s.c)\ntarget_link_libraries(c PRIVATE $links)\n');
      }
      File(p.join(tmp.path, 'native', nitroLibcxxCmakeFile))
        ..createSync(recursive: true)
        ..writeAsStringSync(nitroLibcxxCmakeModule);
      // The report is deferred after the include, so it runs after the file's own deferred call.
      const report =
          'function(_report)\n'
          '  foreach(t a b c x log)\n'
          '    if(TARGET \${t})\n'
          '      get_target_property(o \${t} LINK_OPTIONS)\n'
          '      if(o MATCHES "exclude-libs,libc\\\\+\\\\+_static.a:libc\\\\+\\\\+abi.a")\n'
          '        message(STATUS "HIDDEN:\${t}")\n'
          '      endif()\n'
          '    endif()\n'
          '  endforeach()\n'
          'endfunction()\n'
          'if(NOT CMAKE_VERSION VERSION_LESS 3.19)\n'
          '  cmake_language(DEFER CALL _report)\n'
          'endif()\n';
      File(p.join(tmp.path, 'CMakeLists.txt')).writeAsStringSync(
        'cmake_minimum_required(VERSION 3.10)\nproject(p LANGUAGES C)\n'
        '${includeLast ? '$body\n$nitroHideLibcxxBlock' : '$nitroHideLibcxxBlock$body\n'}$report',
      );
      // A fresh build directory each time: a cached ANDROID=ON would leak into the next configure.
      final build = Directory(p.join(tmp.path, 'b'));
      if (build.existsSync()) build.deleteSync(recursive: true);
      // Explicit working directory: sibling test suites mutate Directory.current
      // (a process-wide setting) and can delete their temp dir mid-run.
      final r = _run('cmake', ['-S', tmp.path, '-B', build.path, '-DCMAKE_C_COMPILER_WORKS=1', if (android) '-DANDROID=ON'], workingDirectory: tmp.path)!;
      expect(r.exitCode, 0, reason: 'configure must never fail because of this file:\n${r.stdout}\n${r.stderr}');
      return RegExp(r'HIDDEN:(\w+)').allMatches('${r.stdout}').map((m) => m.group(1)!).toList()..sort();
    }

    for (final (name, body, expected) in _layouts) {
      test('$name → ${expected.isEmpty ? 'leaves every library alone' : 'hides libc++ in ${expected.join(', ')}'}', () {
        expect(hidden(body), expected);
      });
    }

    test('works wherever the include sits after project(), and does nothing off Android', () {
      const body = 'add_library(a SHARED s.c)\ntarget_link_libraries(a PRIVATE log)';
      expect(hidden(body, includeLast: true), ['a']);
      expect(hidden(body, android: false), isEmpty);
    });
  }, skip: usable ? false : 'needs cmake 3.19+ on PATH');

  test('does nothing on a CMake too old to defer a call (AGP used to ship 3.18)', () {
    expect(nitroLibcxxCmakeModule, contains('if(NOT ANDROID OR CMAKE_VERSION VERSION_LESS 3.19)\n  return()\nendif()'));
    expect(nitroLibcxxCmakeModule.indexOf('VERSION_LESS 3.19'), lessThan(nitroLibcxxCmakeModule.indexOf('cmake_language(DEFER')));
  });
}

ProcessResult? _run(String exe, List<String> args, {String? workingDirectory}) {
  try {
    return Process.runSync(exe, args, workingDirectory: workingDirectory);
  } on ProcessException {
    return null;
  }
}
