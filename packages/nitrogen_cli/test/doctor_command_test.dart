import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:nitrogen_cli/commands/doctor_command.dart';
import 'package:nitrogen_cli/commands/spm_utils.dart';
import 'package:test/test.dart';

// ── Minimal valid plugin scaffold ─────────────────────────────────────────────

/// Writes the minimum files needed to make DoctorCommand.performChecks()
/// reach the iOS section without unrelated errors.
///
/// Returns the plugin root [Directory].
Directory _scaffold({
  bool withIos = true,
  bool withNitroH = true,
  bool withDartApiDl = true,
  List<String> mmBridges = const [],
  List<String> cppBridges = const [],
  List<String> nativeGHeaders = const [],
  List<({String name, bool isCpp})> specs = const [],
}) {
  final root = Directory.systemTemp.createTempSync('nitro_doctor_test_');

  // pubspec.yaml — satisfies pubspec checks
  File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync('''
name: my_plugin
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  nitro: any
dev_dependencies:
  build_runner: ^2.4.0
  nitro_generator: any
flutter:
  plugin:
    platforms:
      android:
        package: com.example.my_plugin
        pluginClass: MyPlugin
      ios:
        pluginClass: MyPlugin
''');

  // src/CMakeLists.txt — satisfies CMake checks
  final srcDir = Directory(p.join(root.path, 'src'))..createSync();
  File(p.join(srcDir.path, 'CMakeLists.txt')).writeAsStringSync('''
set(NITRO_NATIVE "\${CMAKE_CURRENT_SOURCE_DIR}/../nitro_native")
add_library(my_plugin SHARED dart_api_dl.c)
''');

  // android/ — satisfies Android checks
  final androidDir = Directory(p.join(root.path, 'android'))..createSync();
  File(p.join(androidDir.path, 'build.gradle')).writeAsStringSync('''
apply plugin: "kotlin-android"
android {
  kotlinOptions { jvmTarget = "17" }
  sourceSets { main { kotlin.srcDirs += "src/generated/kotlin" } }
}
dependencies {
  implementation "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.7.0"
}
''');
  final ktDir = Directory(p.join(androidDir.path, 'src', 'main', 'kotlin', 'com', 'example'))..createSync(recursive: true);
  File(p.join(ktDir.path, 'MyPlugin.kt')).writeAsStringSync('''
class MyPlugin {
  fun onAttachedToEngine() {
    System.loadLibrary("my_plugin")
    MyJniBridge.register(this)
  }
}
''');

  if (withIos) {
    final classesDir = Directory(p.join(root.path, 'ios', 'Classes'))..createSync(recursive: true);

    // podspec
    File(p.join(root.path, 'ios', 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.swift_version = '5.9'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '...',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
  s.source_files = 'Classes/**/*'
end
''');

    // Plugin.swift
    File(p.join(classesDir.path, 'MyPlugin.swift')).writeAsStringSync('MyRegistry.register(impl)');

    if (withDartApiDl) {
      File(p.join(classesDir.path, 'dart_api_dl.c')).writeAsStringSync('// stub');
    }

    if (withNitroH) {
      File(p.join(classesDir.path, 'nitro.h')).writeAsStringSync('// stub');
    }

    for (final name in mmBridges) {
      File(p.join(classesDir.path, name)).writeAsStringSync('// mm bridge');
    }

    for (final name in cppBridges) {
      File(p.join(classesDir.path, name)).writeAsStringSync('// cpp bridge');
    }

    for (final name in nativeGHeaders) {
      File(p.join(classesDir.path, name)).writeAsStringSync('// native g header');
    }
  }

  // Write .native.dart specs under lib/src/
  if (specs.isNotEmpty) {
    final libDir = Directory(p.join(root.path, 'lib', 'src'))..createSync(recursive: true);
    for (final spec in specs) {
      final implLine = spec.isCpp ? 'ios: NativeImpl.cpp, android: NativeImpl.cpp' : 'ios: NativeImpl.swift, android: NativeImpl.kotlin';
      File(p.join(libDir.path, '${spec.name}.native.dart')).writeAsStringSync('''
import 'package:nitro/nitro.dart';
@NitroModule(lib: "${spec.name}", $implLine)
abstract class ${spec.name[0].toUpperCase()}${spec.name.substring(1)} extends HybridObject {}
''');
    }
  }

  return root;
}

DoctorViewResult _run(Directory root) => DoctorCommand().performChecks(root: root);

void _chmod(File file, String mode) {
  if (Platform.isWindows) return;
  final result = Process.runSync('chmod', [mode, file.path]);
  if (result.exitCode != 0) {
    throw StateError('chmod $mode ${file.path} failed: ${result.stderr}');
  }
}

void main() {
  _falsePositives();
  _webDeclaration();
  group('Permission checks', () {
    test('warns when src/CMakeLists.txt is not writable', () {
      final tmp = _scaffold();
      final cmake = File(p.join(tmp.path, 'src', 'CMakeLists.txt'));
      _chmod(cmake, '0444');
      addTearDown(() {
        _chmod(cmake, '0644');
        tmp.deleteSync(recursive: true);
      });

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'CMakeLists.txt');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label == 'src/CMakeLists.txt is not writable'),
        isTrue,
      );
    });

    test('warns when Android Plugin.kt is not writable', () {
      final tmp = _scaffold();
      final pluginKt = File(p.join(tmp.path, 'android', 'src', 'main', 'kotlin', 'com', 'example', 'MyPlugin.kt'));
      _chmod(pluginKt, '0444');
      addTearDown(() {
        _chmod(pluginKt, '0644');
        tmp.deleteSync(recursive: true);
      });

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'Android');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label.endsWith('Plugin.kt is not writable')),
        isTrue,
      );
    });

    test('warns when iOS podspec is not writable', () {
      final tmp = _scaffold();
      final podspec = File(p.join(tmp.path, 'ios', 'my_plugin.podspec'));
      _chmod(podspec, '0444');
      addTearDown(() {
        _chmod(podspec, '0644');
        tmp.deleteSync(recursive: true);
      });

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label == 'ios/my_plugin.podspec is not writable'),
        isTrue,
      );
    });

    test('warns when Podfile is not writable', () {
      final tmp = _scaffold();
      final podfile = File(p.join(tmp.path, 'ios', 'Podfile'))..writeAsStringSync('platform :ios, "13.0"\n');
      _chmod(podfile, '0444');
      addTearDown(() {
        _chmod(podfile, '0644');
        tmp.deleteSync(recursive: true);
      });

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'CocoaPods Permissions');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label == 'ios/Podfile is not writable'),
        isTrue,
      );
    });
  });

  // ── nitro.h ─────────────────────────────────────────────────────────────────

  group('iOS — nitro.h', () {
    test('generates the System Toolchain section', () {
      final root = _scaffold();
      final doctor = DoctorCommand();
      final result = doctor.performChecks(root: root);

      final sysSec = result.sections.where((s) => s.title == 'System Toolchain').firstOrNull;
      expect(sysSec, isNotNull);
      // It should have several toolchain checks: clang++, Xcode (on Mac), NDK, Java
      expect(sysSec!.checks, isNotEmpty);

      final names = sysSec.checks.map((c) => c.label.toLowerCase()).toList();
      expect(names.any((n) => n.contains('clang++')), isTrue);
      if (Platform.isMacOS) {
        expect(names.any((n) => n.contains('xcode')), isTrue);
      }
      expect(names.any((n) => n.contains('java')), isTrue);
    });

    test('ok when nitro.h is present in ios/Classes/', () {
      final tmp = _scaffold(withNitroH: true);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSection.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('nitro.h present')),
        isTrue,
      );
    });

    test('error when nitro.h is absent from ios/Classes/', () {
      final tmp = _scaffold(withNitroH: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSection.checks.firstWhere((c) => c.label.contains('nitro.h missing'), orElse: () => throw TestFailure('no nitro.h check found'));
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('nitrogen link'));
      expect(result.errors, greaterThan(0));
    });
  });

  // ── stale .bridge.g.cpp ──────────────────────────────────────────────────────

  group('iOS — stale .bridge.g.cpp', () {
    test('error for each stale .bridge.g.cpp file found in ios/Classes/', () {
      final tmp = _scaffold(
        cppBridges: [
          'my_plugin.bridge.g.cpp',
          'extra.bridge.g.cpp',
        ],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');

      final staleChecks = iosSection.checks.where((c) => c.status == DoctorStatus.error && c.label.contains('Stale .cpp bridge')).toList();
      expect(staleChecks, hasLength(2));
      expect(staleChecks.any((c) => c.label.contains('my_plugin.bridge.g.cpp')), isTrue);
      expect(staleChecks.any((c) => c.label.contains('extra.bridge.g.cpp')), isTrue);
      expect(staleChecks.first.hint, contains('bridge.g.mm'));
      expect(result.errors, greaterThan(0));
    });

    test('no stale-cpp error when only .mm bridges are present', () {
      final tmp = _scaffold(mmBridges: ['my_plugin.bridge.g.mm']);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSection.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('Stale .cpp bridge')),
        isFalse,
      );
    });

    test('hint points to nitrogen link for auto-rename', () {
      final tmp = _scaffold(cppBridges: ['foo.bridge.g.cpp']);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSection.checks.firstWhere((c) => c.label.contains('Stale .cpp bridge'));
      expect(check.hint, contains('nitrogen link'));
      expect(check.hint, contains('bridge.g.mm'));
    });
  });

  // ── .bridge.g.mm presence ────────────────────────────────────────────────────

  group('iOS — .bridge.g.mm presence', () {
    test('ok when at least one .bridge.g.mm is present', () {
      final tmp = _scaffold(mmBridges: ['my_plugin.bridge.g.mm']);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSection.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('.bridge.g.mm')),
        isTrue,
      );
    });

    test('ok label includes count of .mm bridge files', () {
      final tmp = _scaffold(
        mmBridges: [
          'a.bridge.g.mm',
          'b.bridge.g.mm',
          'c.bridge.g.mm',
        ],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSection.checks.firstWhere((c) => c.status == DoctorStatus.ok && c.label.contains('.bridge.g.mm'));
      expect(check.label, contains('3'));
    });

    test('warning when no .bridge.g.mm files and ios/ exists', () {
      // Create a spec so the "specs.isNotEmpty" condition is met.
      final tmp = _scaffold(mmBridges: []);
      addTearDown(() => tmp.deleteSync(recursive: true));
      // Write a .native.dart spec so the warning fires.
      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync('@NitroModule(lib: "my_plugin")');

      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSection.checks.firstWhere((c) => c.label.contains('No .bridge.g.mm'), orElse: () => throw TestFailure('no .bridge.g.mm warning found'));
      expect(check.status, equals(DoctorStatus.warn));
      expect(check.hint, contains('nitrogen link'));
    });

    test('no .mm warning when no specs exist (nothing to link yet)', () {
      final tmp = _scaffold(mmBridges: []);
      addTearDown(() => tmp.deleteSync(recursive: true));
      // No .native.dart spec written → specs list is empty.
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSection.checks.any((c) => c.label.contains('No .bridge.g.mm')),
        isFalse,
      );
    });
  });

  // ── healthy plugin produces no errors ────────────────────────────────────────

  group('iOS — fully linked plugin', () {
    test('all iOS bridge checks pass for a well-linked plugin', () {
      final tmp = _scaffold(
        withNitroH: true,
        withDartApiDl: true,
        mmBridges: ['my_plugin.bridge.g.mm'],
        cppBridges: [],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSection = result.sections.firstWhere((s) => s.title == 'iOS');

      // No stale-cpp errors
      expect(
        iosSection.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('Stale .cpp bridge')),
        isFalse,
      );
      // nitro.h ok
      expect(
        iosSection.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('nitro.h')),
        isTrue,
      );
      // .mm ok
      expect(
        iosSection.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('.bridge.g.mm')),
        isTrue,
      );
    });
  });

  // ── Project Discovery ────────────────────────────────────────────────────────

  group('Project Discovery', () {
    test('returns error message when pubspec.yaml is missing', () {
      final tmp = Directory.systemTemp.createTempSync('nitro_doctor_empty_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      expect(result.errorMessage, contains('No pubspec.yaml found'));
      expect(result.sections, isEmpty);
    });
  });

  // ── NativeImpl.cpp — Android section ─────────────────────────────────────────

  group('Android — NativeImpl.cpp', () {
    test('shows info and skips Kotlin checks when all specs are cpp', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');

      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('NativeImpl.cpp')),
        isTrue,
        reason: 'should show info that Kotlin JNI bridge is not required',
      );
      // kotlin-android / kotlinOptions checks should NOT appear as errors for all-cpp plugins
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('kotlin-android')),
        isFalse,
      );
    });

    test('shows JniBridge.register info (not error) when all specs are cpp', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');

      // Must not error on missing JniBridge.register
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('JniBridge')),
        isFalse,
      );
    });

    test('still checks Kotlin for non-cpp module in mixed project', () {
      final tmp = _scaffold(
        mmBridges: ['utils.bridge.g.mm'],
        specs: [
          (name: 'math', isCpp: true),
          (name: 'utils', isCpp: false),
        ],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');

      // kotlin-android should be checked (and pass since scaffold has it)
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('kotlin-android')),
        isTrue,
      );
    });
  });

  // ── Android — modern Kotlin (Flutter built-in KGP) ───────────────────────────

  group('Android — Kotlin configured via Flutter built-in KGP (no explicit apply plugin)', () {
    // Flutter 3.x deprecated explicit KGP in plugin build files. Plugins that
    // omit "apply plugin: kotlin-android" and rely on Flutter's built-in mechanism
    // should NOT be flagged as errors — they are using the recommended modern approach.

    test('ok when kotlinOptions present without explicit kotlin-android plugin', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Overwrite build.gradle: modern style — no apply plugin, but kotlinOptions present
      File(p.join(tmp.path, 'android', 'build.gradle')).writeAsStringSync('''
plugins {
    id "com.android.library"
}
android {
    kotlinOptions { jvmTarget = "17" }
    sourceSets { main { kotlin.srcDirs += "src/generated/kotlin" } }
}
dependencies {
    implementation "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.7.0"
}
''');

      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.toLowerCase().contains('kotlin')),
        isTrue,
        reason: 'Modern Flutter built-in KGP approach should be accepted without error',
      );
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('kotlin-android')),
        isFalse,
        reason: 'Should not error when kotlinOptions is present (Flutter built-in KGP)',
      );
    });

    test('error when neither kotlin-android nor kotlinOptions nor kotlin.srcDirs present', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Use java.srcDirs instead of kotlin.srcDirs — no Kotlin config at all.
      File(p.join(tmp.path, 'android', 'build.gradle')).writeAsStringSync('''
plugins {
    id "com.android.library"
}
android {
    sourceSets { main { java.srcDirs += "src/generated/kotlin" } }
}
dependencies {
    implementation "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.7.0"
}
''');

      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('kotlin-android')),
        isTrue,
        reason: 'Should error when no Kotlin configuration is found',
      );
    });
  });

  group('Android — JniBridge.registerFactory accepted as valid register pattern', () {
    // Plugins using the multi-instance factory pattern call registerFactory(...)
    // instead of register(...). Both must be accepted.

    test('ok when Plugin.kt calls registerFactory instead of register', () {
      final tmp = _scaffold(mmBridges: ['my_plugin.bridge.g.mm']);
      addTearDown(() => tmp.deleteSync(recursive: true));

      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync(
        '@NitroModule(lib: "my_plugin", ios: NativeImpl.swift, android: NativeImpl.kotlin)',
      );

      final ktFile = Directory(p.join(tmp.path, 'android', 'src', 'main', 'kotlin', 'com', 'example')).listSync().whereType<File>().first;
      ktFile.writeAsStringSync('''
class MyPlugin {
  fun onAttachedToEngine() {
    System.loadLibrary("my_plugin")
    MyJniBridge.registerFactory({ MyPluginImpl() }, context)
  }
}
''');

      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('JniBridge.register')),
        isTrue,
        reason: 'registerFactory(...) must be accepted as a valid JniBridge registration call',
      );
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('JniBridge.register')),
        isFalse,
        reason: 'Should not warn when registerFactory is used',
      );
    });
  });

  // ── NativeImpl.cpp — iOS section ─────────────────────────────────────────────

  group('iOS — NativeImpl.cpp', () {
    test('shows info when all specs are cpp (no Swift bridge required)', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
        nativeGHeaders: ['math.native.g.h'],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');

      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('NativeImpl.cpp')),
        isTrue,
      );
    });

    test('ok when HEADER_SEARCH_PATHS covers lib/src/generated/cpp', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      // Overwrite podspec to include lib/src/generated/cpp in HEADER_SEARCH_PATHS.
      // .native.g.h must NOT live in ios/Classes/ (breaks CocoaPods umbrella header);
      // instead it is reachable via HEADER_SEARCH_PATHS pointing at lib/src/generated/cpp.
      File(p.join(tmp.path, 'ios', 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.swift_version = '5.9'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '\${PODS_TARGET_SRCROOT}/../lib/src/generated/cpp \${PODS_TARGET_SRCROOT}/../src/native',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
  s.source_files = 'Classes/**/*'
end
''');
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');

      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('.native.g.h')),
        isTrue,
        reason: 'Doctor must confirm *.native.g.h is reachable via HEADER_SEARCH_PATHS when podspec covers lib/src/generated/cpp',
      );
    });

    test('warns when no .native.g.h in ios/Classes/ for cpp spec', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
        nativeGHeaders: [],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');

      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('.native.g.h')),
        isTrue,
      );
    });

    test('no .bridge.g.mm warning for all-cpp plugin', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
        mmBridges: [],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');

      expect(
        iosSec.checks.any((c) => c.label.contains('No .bridge.g.mm')),
        isFalse,
        reason: 'cpp-only plugins do not need .bridge.g.mm files',
      );
    });

    test('swift_version check skipped for all-cpp plugin', () {
      final tmp = _scaffold(
        specs: [(name: 'math', isCpp: true)],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');

      // swift_version warning must not appear for all-cpp
      expect(
        iosSec.checks.any((c) => c.label.toLowerCase().contains('swift_version')),
        isFalse,
      );
    });

    test('Registry.register check still runs for non-cpp module in mixed project', () {
      final tmp = _scaffold(
        mmBridges: ['utils.bridge.g.mm'],
        specs: [
          (name: 'math', isCpp: true),
          (name: 'utils', isCpp: false),
        ],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');

      // Registry.register check must appear (passes — scaffold has it)
      expect(
        iosSec.checks.any((c) => c.label.contains('Registry.register')),
        isTrue,
      );
    });
  });

  // ── NativeImpl.cpp — dedicated section ───────────────────────────────────────

  group('NativeImpl.cpp Direct Implementation section', () {
    test('section appears when any spec is cpp', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: true)]);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);

      expect(
        result.sections.any((s) => s.title.contains('NativeImpl.cpp')),
        isTrue,
      );
    });

    test('section absent when no cpp specs', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: false)]);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);

      expect(
        result.sections.any((s) => s.title.contains('NativeImpl.cpp Direct Implementation')),
        isFalse,
      );
    });

    test('shows info hint when no impl file exists in src/', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: true)]);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title.contains('NativeImpl.cpp'));

      expect(
        sec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('Hybrid')),
        isTrue,
      );
    });

    test('ok when impl file registers the implementation', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: true)]);
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Write a user impl file that calls register
      File(p.join(tmp.path, 'src', 'HybridMath.cpp')).writeAsStringSync('''
#include "math.native.g.h"
static HybridMath* s_impl = new HybridMathImpl();
void setup() { math_register_impl(s_impl); }
''');

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title.contains('NativeImpl.cpp'));

      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('math_register_impl')),
        isTrue,
      );
    });

    test('warns when impl file exists but does not call register', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: true)]);
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Write an impl file without the register call
      File(p.join(tmp.path, 'src', 'HybridMath.cpp')).writeAsStringSync('''
#include "math.native.g.h"
// TODO: register impl
''');

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title.contains('NativeImpl.cpp'));

      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('math_register_impl')),
        isTrue,
      );
    });

    test('clangd info shown when .clangd does not include test dir', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: true)]);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title.contains('NativeImpl.cpp'));

      expect(
        sec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('nitrogen link')),
        isTrue,
      );
    });

    test('clangd ok when .clangd already includes generated/cpp/test', () {
      final tmp = _scaffold(specs: [(name: 'math', isCpp: true)]);
      addTearDown(() => tmp.deleteSync(recursive: true));

      File(p.join(tmp.path, '.clangd')).writeAsStringSync('''
CompileFlags:
  Add: [-I\${PWD}/lib/src/generated/cpp/test]
''');

      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title.contains('NativeImpl.cpp'));

      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('generated/cpp/test')),
        isTrue,
      );
    });
  });

  // ── macOS section ────────────────────────────────────────────────────────────

  group('macOS section', () {
    Directory scaffoldWithMacos({
      bool withPodspec = true,
      bool withDartApiDl = true,
      bool withNitroH = true,
      List<String> mmBridges = const [],
      List<String> cppBridges = const [],
      List<String> nativeGHeaders = const [],
      List<({String name, bool isCpp})> specs = const [],
    }) {
      final root = _scaffold(specs: specs);

      final classesDir = Directory(p.join(root.path, 'macos', 'Classes'))..createSync(recursive: true);

      if (withPodspec) {
        File(p.join(root.path, 'macos', 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.swift_version = '5.9'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '"...", "src/native"',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
end
''');
      }

      if (withDartApiDl) {
        File(p.join(classesDir.path, 'dart_api_dl.c')).writeAsStringSync('// stub');
      }
      if (withNitroH) {
        File(p.join(classesDir.path, 'nitro.h')).writeAsStringSync('#define NITRO_EXPORT __attribute__((visibility("default")))');
      }
      for (final name in mmBridges) {
        File(p.join(classesDir.path, name)).writeAsStringSync('// mm bridge');
      }
      for (final name in cppBridges) {
        File(p.join(classesDir.path, name)).writeAsStringSync('// cpp bridge');
      }
      for (final name in nativeGHeaders) {
        File(p.join(classesDir.path, name)).writeAsStringSync('// native g header');
      }

      return root;
    }

    test('macOS section is info when macos/ directory is not present', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('not present')),
        isTrue,
      );
    });

    test('macOS section error when no .podspec in macos/', () {
      final tmp = scaffoldWithMacos(withPodspec: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('podspec')),
        isTrue,
      );
    });

    test('macOS section ok when HEADER_SEARCH_PATHS present in podspec', () {
      final tmp = scaffoldWithMacos();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('HEADER_SEARCH_PATHS')),
        isTrue,
      );
    });

    test('macOS section error when HEADER_SEARCH_PATHS missing from podspec', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      Directory(p.join(root.path, 'macos', 'Classes')).createSync(recursive: true);
      File(p.join(root.path, 'macos', 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.pod_target_xcconfig = { 'OTHER_LDFLAGS' => '-framework AVFoundation' }
end
''');
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('HEADER_SEARCH_PATHS missing')),
        isTrue,
      );
    });

    test('macOS section error when dart_api_dl.c missing from macos/Classes/', () {
      final tmp = scaffoldWithMacos(withDartApiDl: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('dart_api_dl.c missing')),
        isTrue,
      );
    });

    test('macOS section ok when dart_api_dl.c present in macos/Classes/', () {
      final tmp = scaffoldWithMacos(withDartApiDl: true);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('dart_api_dl.c present')),
        isTrue,
      );
    });

    test('macOS section error when nitro.h missing from macos/Classes/', () {
      final tmp = scaffoldWithMacos(withNitroH: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('nitro.h missing')),
        isTrue,
      );
    });

    test('macOS section ok when nitro.h present and has NITRO_EXPORT', () {
      final tmp = scaffoldWithMacos(withNitroH: true);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('nitro.h present')),
        isTrue,
      );
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('NITRO_EXPORT')),
        isTrue,
      );
    });

    test('macOS section error for each stale .bridge.g.cpp in macos/Classes/', () {
      final tmp = scaffoldWithMacos(cppBridges: ['foo.bridge.g.cpp', 'bar.bridge.g.cpp']);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      final stale = sec.checks.where((c) => c.status == DoctorStatus.error && c.label.contains('Stale .cpp bridge')).toList();
      expect(stale, hasLength(2));
      expect(stale.first.hint, contains('bridge.g.mm'));
    });

    test('macOS section ok count when .bridge.g.mm files present', () {
      final tmp = scaffoldWithMacos(mmBridges: ['foo.bridge.g.mm', 'bar.bridge.g.mm']);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('2') && c.label.contains('.bridge.g.mm')),
        isTrue,
      );
    });

    test('macOS section info when all specs are NativeImpl.cpp', () {
      final tmp = scaffoldWithMacos(
        nativeGHeaders: ['math.native.g.h'],
        specs: [(name: 'math', isCpp: true)],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('NativeImpl.cpp')),
        isTrue,
      );
    });

    test('macOS section ok when HEADER_SEARCH_PATHS covers lib/src/generated/cpp for cpp spec', () {
      final tmp = scaffoldWithMacos(
        specs: [(name: 'math', isCpp: true)],
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      // Overwrite podspec to include lib/src/generated/cpp — the doctor checks this
      // path, not the presence of .native.g.h in macos/Classes/ (which must NOT be
      // placed there as CocoaPods would include it in the umbrella header).
      File(p.join(tmp.path, 'macos', 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '"\${PODS_TARGET_SRCROOT}/../lib/src/generated/cpp" "\${PODS_TARGET_SRCROOT}/../src/native"',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
end
''');
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('native.g.h')),
        isTrue,
      );
    });
  });

  // ── pubspec macOS platform ────────────────────────────────────────────────────

  group('pubspec — macOS platform', () {
    Directory scaffoldWithMacosPubspec(String macosPlatformEntry) {
      final root = Directory.systemTemp.createTempSync('nitro_doctor_macos_pubspec_');
      File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync('''
name: my_plugin
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  nitro: any
dev_dependencies:
  build_runner: ^2.4.0
  nitro_generator: any
flutter:
  plugin:
    platforms:
      android:
        package: com.example.my_plugin
        pluginClass: MyPlugin
      ios:
        pluginClass: MyPlugin
$macosPlatformEntry
''');
      Directory(p.join(root.path, 'src')).createSync();
      File(p.join(root.path, 'src', 'CMakeLists.txt')).writeAsStringSync(
        'set(NITRO_NATIVE "...")\nadd_library(my_plugin SHARED dart_api_dl.c)\n',
      );
      return root;
    }

    test('ok when macos pluginClass is defined', () {
      final tmp = scaffoldWithMacosPubspec('''      macos:
        pluginClass: MyPlugin''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final pub = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      expect(
        pub.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('macos pluginClass')),
        isTrue,
      );
    });

    test('ok when macos ffiPlugin: true is set', () {
      final tmp = scaffoldWithMacosPubspec('''      macos:
        ffiPlugin: true''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final pub = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      expect(
        pub.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('ffiPlugin')),
        isTrue,
      );
    });

    test('warn when macos section exists but has no pluginClass or ffiPlugin', () {
      final tmp = scaffoldWithMacosPubspec('''      macos:
        dartPluginClass: MyPlugin''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final pub = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      expect(
        pub.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('macos pluginClass missing')),
        isTrue,
      );
    });

    test('no macOS pubspec check when macos: key is absent entirely', () {
      final tmp = scaffoldWithMacosPubspec('');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final pub = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      // Should have no macos-related check at all (macos: not present)
      expect(
        pub.checks.any((c) => c.label.toLowerCase().contains('macos')),
        isFalse,
      );
    });
  });

  // ── Windows section ──────────────────────────────────────────────────────────

  group('Windows section', () {
    Directory scaffoldWithWindows({
      bool hasCmake = true,
      bool hasNitroNative = true,
      bool hasDartApiDl = true,
      bool hasBridgeCpp = true,
      String specName = 'math',
    }) {
      final root = _scaffold(specs: [(name: specName, isCpp: false)]);

      final winDir = Directory(p.join(root.path, 'windows'))..createSync();
      if (hasCmake) {
        final cmakeContent = StringBuffer();
        if (hasNitroNative) cmakeContent.writeln('set(NITRO_NATIVE "/some/path")');
        if (hasDartApiDl) cmakeContent.writeln('add_library(\${PLUGIN_NAME} SHARED dart_api_dl.c)');
        if (hasBridgeCpp) cmakeContent.writeln('../lib/src/generated/cpp/$specName.bridge.g.cpp');
        File(p.join(winDir.path, 'CMakeLists.txt')).writeAsStringSync(cmakeContent.toString());
      }
      return root;
    }

    test('Windows section is info when windows/ directory is not present', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(sec.checks.first.status, equals(DoctorStatus.info));
      expect(sec.checks.first.label, contains('not present'));
    });

    test('Windows section error when CMakeLists.txt not found', () {
      final root = scaffoldWithWindows(hasCmake: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('CMakeLists.txt not found')),
        isTrue,
      );
    });

    test('Windows section ok when NITRO_NATIVE defined in CMakeLists.txt', () {
      final root = scaffoldWithWindows();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('NITRO_NATIVE')),
        isTrue,
      );
    });

    test('Windows section error when NITRO_NATIVE missing', () {
      final root = scaffoldWithWindows(hasNitroNative: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('NITRO_NATIVE missing')),
        isTrue,
      );
    });

    test('Windows section ok when dart_api_dl.c present', () {
      final root = scaffoldWithWindows();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('dart_api_dl.c')),
        isTrue,
      );
    });

    test('Windows section error when dart_api_dl.c missing', () {
      final root = scaffoldWithWindows(hasDartApiDl: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('dart_api_dl.c not included')),
        isTrue,
      );
    });

    test('Windows section ok when bridge .cpp linked', () {
      final root = scaffoldWithWindows();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('bridge.g.cpp linked')),
        isTrue,
      );
    });

    test('Windows section warn when bridge .cpp not linked', () {
      final root = scaffoldWithWindows(hasBridgeCpp: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Windows');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('bridge.g.cpp not linked')),
        isTrue,
      );
    });
  });

  // ── Linux section ────────────────────────────────────────────────────────────

  group('Linux section', () {
    Directory scaffoldWithLinux({
      bool hasCmake = true,
      bool hasNitroNative = true,
      bool hasDartApiDl = true,
      bool hasBridgeCpp = true,
      String specName = 'math',
    }) {
      final root = _scaffold(specs: [(name: specName, isCpp: false)]);

      final linuxDir = Directory(p.join(root.path, 'linux'))..createSync();
      if (hasCmake) {
        final cmakeContent = StringBuffer();
        if (hasNitroNative) cmakeContent.writeln('set(NITRO_NATIVE "/some/path")');
        if (hasDartApiDl) cmakeContent.writeln('add_library(\${PLUGIN_NAME} SHARED dart_api_dl.c)');
        if (hasBridgeCpp) cmakeContent.writeln('../lib/src/generated/cpp/$specName.bridge.g.cpp');
        File(p.join(linuxDir.path, 'CMakeLists.txt')).writeAsStringSync(cmakeContent.toString());
      }
      return root;
    }

    test('Linux section is info when linux/ directory is not present', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Linux');
      expect(sec.checks.first.status, equals(DoctorStatus.info));
      expect(sec.checks.first.label, contains('not present'));
    });

    test('Linux section error when CMakeLists.txt not found', () {
      final root = scaffoldWithLinux(hasCmake: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Linux');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('CMakeLists.txt not found')),
        isTrue,
      );
    });

    test('Linux section ok when NITRO_NATIVE defined', () {
      final root = scaffoldWithLinux();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Linux');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('NITRO_NATIVE')),
        isTrue,
      );
    });

    test('Linux section error when NITRO_NATIVE missing', () {
      final root = scaffoldWithLinux(hasNitroNative: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Linux');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('NITRO_NATIVE missing')),
        isTrue,
      );
    });

    test('Linux section error when dart_api_dl.c missing', () {
      final root = scaffoldWithLinux(hasDartApiDl: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Linux');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('dart_api_dl.c not included')),
        isTrue,
      );
    });

    test('Linux section warn when bridge .cpp not linked', () {
      final root = scaffoldWithLinux(hasBridgeCpp: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'Linux');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('bridge.g.cpp not linked')),
        isTrue,
      );
    });
  });

  // ── Windows/Linux — multi-spec registrant include/ dir check ────────────────
  //
  // Covers the shape a plugin bundling several @NitroModule specs takes: it
  // shares src/ for its Nitro module libraries (add_subdirectory) AND builds
  // its own separate `<pkg>_plugin` registrant target. That target's public
  // include/ dir must be exposed via INTERFACE, or the example app's
  // generated_plugin_registrant.cc can't find `<pkg>/<pkg>_plugin.h`.

  for (final platform in ['Windows', 'Linux']) {
    group('$platform section — multi-spec registrant include/ dir', () {
      Directory scaffoldMultiSpec({
        bool withIncludeDir = true,
        bool withInterfaceIncludeBlock = true,
      }) {
        final root = _scaffold(specs: [(name: 'math', isCpp: false)]);
        final platDir = Directory(p.join(root.path, platform.toLowerCase()))..createSync();

        if (withIncludeDir) {
          Directory(p.join(platDir.path, 'include', 'my_plugin')).createSync(recursive: true);
        }

        final cmake =
            StringBuffer()
              ..writeln('set(NITRO_NATIVE "/some/path")')
              ..writeln('set(PLUGIN_NAME "my_plugin_plugin")')
              ..writeln('add_subdirectory("\${CMAKE_CURRENT_SOURCE_DIR}/../src" nitro_modules)')
              ..writeln('add_library(\${PLUGIN_NAME} SHARED "my_plugin_plugin.cc")');
        if (withInterfaceIncludeBlock) {
          cmake.writeln('target_include_directories(\${PLUGIN_NAME} INTERFACE "\${CMAKE_CURRENT_SOURCE_DIR}/include")');
        }
        File(p.join(platDir.path, 'CMakeLists.txt')).writeAsStringSync(cmake.toString());

        return root;
      }

      test('ok when include/ dir is exposed via INTERFACE include_directories', () {
        final root = scaffoldMultiSpec();
        addTearDown(() => root.deleteSync(recursive: true));
        final result = _run(root);
        final sec = result.sections.firstWhere((s) => s.title == platform);
        expect(
          sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('Registrant include/ dir exposed')),
          isTrue,
        );
      });

      test('error with "Run: nitrogen link" hint when include/ dir exists but is not exposed', () {
        final root = scaffoldMultiSpec(withInterfaceIncludeBlock: false);
        addTearDown(() => root.deleteSync(recursive: true));
        final result = _run(root);
        final sec = result.sections.firstWhere((s) => s.title == platform);
        final check = sec.checks.firstWhere(
          (c) => c.status == DoctorStatus.error && c.label.contains('Registrant include/ dir not exposed'),
        );
        expect(check.hint, contains('nitrogen link'));
      });

      test('no check emitted when include/ directory does not exist on disk (nothing to expose)', () {
        final root = scaffoldMultiSpec(withIncludeDir: false, withInterfaceIncludeBlock: false);
        addTearDown(() => root.deleteSync(recursive: true));
        final result = _run(root);
        final sec = result.sections.firstWhere((s) => s.title == platform);
        expect(
          sec.checks.any((c) => c.label.contains('Registrant include/ dir')),
          isFalse,
        );
      });

      test('no check emitted for a single-spec shared-src plugin with no own registrant target', () {
        // Pure shared-src shape (e.g. nitro_torch-style): no add_library(${PLUGIN_NAME}
        // ...) at all — the multi-spec check must not apply here.
        final root = _scaffold(specs: [(name: 'math', isCpp: false)]);
        final platDir = Directory(p.join(root.path, platform.toLowerCase()))..createSync();
        File(p.join(platDir.path, 'CMakeLists.txt')).writeAsStringSync('''
set(NITRO_NATIVE "/some/path")
add_subdirectory("\${CMAKE_CURRENT_SOURCE_DIR}/../src" "\${CMAKE_CURRENT_BINARY_DIR}/shared")
''');
        addTearDown(() => root.deleteSync(recursive: true));
        final result = _run(root);
        final sec = result.sections.firstWhere((s) => s.title == platform);
        expect(
          sec.checks.any((c) => c.label.contains('Registrant include/ dir')),
          isFalse,
        );
      });
    });
  }

  // ── Android — java.srcDirs check (AGP 8.x) ───────────────────────────────────

  group('Android — java.srcDirs check', () {
    test('ok when only kotlin.srcDirs used (no java.srcDirs)', () {
      // Default scaffold already uses kotlin.srcDirs only.
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      expect(
        androidSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('generated/kotlin sourceSets entry present')),
        isTrue,
      );
      expect(
        androidSec.checks.any((c) => c.label.contains('java.srcDirs')),
        isFalse,
        reason: 'no java.srcDirs check should appear when the bug is not present',
      );
    });

    test('error when java.srcDirs includes generated/kotlin (AGP 8.x "Unresolved reference" bug)', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));
      // Overwrite build.gradle to include the buggy java.srcDirs line.
      File(p.join(tmp.path, 'android', 'build.gradle')).writeAsStringSync('''
apply plugin: "kotlin-android"
android {
  kotlinOptions { jvmTarget = "17" }
  sourceSets {
    main {
      java.srcDirs += "../lib/src/generated/kotlin"
      kotlin.srcDirs += "../lib/src/generated/kotlin"
    }
  }
}
dependencies {
  implementation "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.7.0"
}
''');
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      final check = androidSec.checks.firstWhere(
        (c) => c.label.contains('java.srcDirs includes generated/kotlin'),
        orElse: () => throw TestFailure('expected java.srcDirs error check not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('kotlin.srcDirs'));
      expect(result.errors, greaterThan(0));
    });

    test('hint points to kotlin.srcDirs as the fix', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));
      File(p.join(tmp.path, 'android', 'build.gradle')).writeAsStringSync('''
apply plugin: "kotlin-android"
android {
  kotlinOptions { jvmTarget = "17" }
  sourceSets { main { java.srcDirs += "../lib/src/generated/kotlin" } }
}
dependencies {
  implementation "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.7.0"
}
''');
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      final check = androidSec.checks.firstWhere((c) => c.label.contains('java.srcDirs includes generated/kotlin'));
      expect(check.hint, contains('Remove the java.srcDirs line'));
      expect(check.hint, contains('kotlin.srcDirs'));
    });

    test('error when sourceSets entry for generated/kotlin is missing entirely', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));
      File(p.join(tmp.path, 'android', 'build.gradle')).writeAsStringSync('''
apply plugin: "kotlin-android"
android {
  kotlinOptions { jvmTarget = "17" }
}
dependencies {
  implementation "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.7.0"
}
''');
      final result = _run(tmp);
      final androidSec = result.sections.firstWhere((s) => s.title == 'Android');
      final check = androidSec.checks.firstWhere(
        (c) => c.label.contains('sourceSets entry for generated/kotlin missing'),
        orElse: () => throw TestFailure('expected sourceSets missing error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('kotlin.srcDirs'));
    });
  });

  // ── Generated Files — platform-specific bridge detection ─────────────────────

  group('Generated Files — platform-specific .bridge.g.kt/.bridge.g.swift detection', () {
    Directory scaffoldWithRawSpec(String specName, String specContent) {
      final tmp = _scaffold();
      final libDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(libDir.path, '$specName.native.dart')).writeAsStringSync(specContent);
      return tmp;
    }

    test('android:cpp spec shows info that .bridge.g.kt is skipped', () {
      final tmp = scaffoldWithRawSpec('math', '''
import 'package:nitro/nitro.dart';
@NitroModule(lib: "math", windows: WindowsNativeImpl.cpp, android: AndroidNativeImpl.cpp)
abstract class Math extends HybridObject {}
''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final genSec = result.sections.firstWhere((s) => s.title == 'Generated Files');
      expect(
        genSec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('.bridge.g.kt') && c.label.contains('skipped')),
        isTrue,
        reason: 'android:cpp module should skip .bridge.g.kt check',
      );
      expect(
        genSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('.bridge.g.kt')),
        isFalse,
        reason: '.bridge.g.kt must not show as error for android:cpp module',
      );
    });

    test('mixed module (windows:cpp + android:kotlin) checks .bridge.g.kt', () {
      // Mixed spec: windows uses C++ but android uses Kotlin — .bridge.g.kt IS needed.
      final tmp = scaffoldWithRawSpec('math', '''
import 'package:nitro/nitro.dart';
@NitroModule(lib: "math", windows: WindowsNativeImpl.cpp, android: NativeImpl.kotlin)
abstract class Math extends HybridObject {}
''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final genSec = result.sections.firstWhere((s) => s.title == 'Generated Files');
      // Should NOT show the "skipped" info — must check for the .bridge.g.kt file.
      expect(
        genSec.checks.any((c) => c.label.contains('.bridge.g.kt') && c.label.contains('skipped')),
        isFalse,
        reason: 'android:kotlin module must not skip the .bridge.g.kt check',
      );
      expect(
        genSec.checks.any((c) => c.label.contains('.bridge.g.kt')),
        isTrue,
        reason: '.bridge.g.kt check must appear (likely MISSING since nothing is generated)',
      );
    });

    test('apple:cpp (both ios and macos) shows info that .bridge.g.swift is skipped', () {
      final tmp = scaffoldWithRawSpec('math', '''
import 'package:nitro/nitro.dart';
@NitroModule(lib: "math", ios: AppleNativeImpl.cpp, macos: AppleNativeImpl.cpp)
abstract class Math extends HybridObject {}
''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final genSec = result.sections.firstWhere((s) => s.title == 'Generated Files');
      expect(
        genSec.checks.any((c) => c.status == DoctorStatus.info && c.label.contains('.bridge.g.swift') && c.label.contains('skipped')),
        isTrue,
        reason: 'ios:cpp + macos:cpp module should skip .bridge.g.swift check',
      );
      expect(
        genSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('.bridge.g.swift')),
        isFalse,
      );
    });

    test('ios:swift + macos:cpp checks .bridge.g.swift (partial Swift still needs bridge)', () {
      // At least one Apple platform is Swift → bridge IS needed.
      final tmp = scaffoldWithRawSpec('math', '''
import 'package:nitro/nitro.dart';
@NitroModule(lib: "math", ios: NativeImpl.swift, macos: AppleNativeImpl.cpp)
abstract class Math extends HybridObject {}
''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final genSec = result.sections.firstWhere((s) => s.title == 'Generated Files');
      expect(
        genSec.checks.any((c) => c.label.contains('.bridge.g.swift') && c.label.contains('skipped')),
        isFalse,
        reason: 'ios:swift means .bridge.g.swift check must NOT be skipped',
      );
      expect(
        genSec.checks.any((c) => c.label.contains('.bridge.g.swift')),
        isTrue,
      );
    });

    test('no Apple platform in annotation skips .bridge.g.swift (no target = no bridge)', () {
      // @NitroModule with no ios/macos → _isAppleSwiftModule returns false → swift skipped.
      // android with no explicit .cpp annotation → _isAndroidKotlinModule returns true → kt checked.
      final tmp = scaffoldWithRawSpec('math', '''
import 'package:nitro/nitro.dart';
@NitroModule(lib: "math")
abstract class Math extends HybridObject {}
''');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final genSec = result.sections.firstWhere((s) => s.title == 'Generated Files');
      // No ios/macos → swift bridge not needed → check skipped
      expect(
        genSec.checks.any((c) => c.label.contains('.bridge.g.swift') && c.label.contains('skipped')),
        isTrue,
        reason: 'No Apple platform in spec → swift bridge check must be skipped',
      );
      // Android not explicitly cpp → kotlin bridge needed → check NOT skipped
      expect(
        genSec.checks.any((c) => c.label.contains('.bridge.g.kt') && c.label.contains('skipped')),
        isFalse,
        reason: 'No android:cpp in spec → kotlin bridge check must run',
      );
    });
  });

  // ── Apple SPM section ─────────────────────────────────────────────────────

  group('Apple SPM section — macOS only', () {
    // The SPM section is only added on macOS (Platform.isMacOS guard).
    // These tests run on macOS only; on other platforms we verify it's absent.

    test('SPM section present on macOS, absent on other platforms', () {
      final tmp = _scaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final spmSec = result.sections.where((s) => s.title.contains('SPM')).firstOrNull;
      if (Platform.isMacOS) {
        expect(spmSec, isNotNull);
      } else {
        expect(spmSec, isNull);
      }
    });

    // ── SPM absent — CocoaPods only ──

    test('error check when CocoaPods found but no SPM (macOS)', () {
      if (!Platform.isMacOS) return;
      final tmp = _scaffold(withIos: true); // scaffold has podspec, no Package.swift
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);

      final spmSec = result.sections.firstWhere((s) => s.title.contains('SPM'));
      expect(
        spmSec.checks.any((c) => c.status == DoctorStatus.error && c.label.toLowerCase().contains('cocoapods')),
        isTrue,
        reason: 'Should report error when only CocoaPods is present',
      );
      expect(
        spmSec.checks.any((c) => c.hint != null && c.hint!.contains('nitrogen migrate')),
        isTrue,
        reason: 'Hint should suggest nitrogen migrate',
      );
    });

    // ── Nested SPM layout ──

    test('ok checks for nested Flutter 3.41+ layout (macOS)', () {
      if (!Platform.isMacOS) return;
      final tmp = _scaffold(withIos: true);
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Add a nested Package.swift: ios/my_plugin/Package.swift
      final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\n'
        'import PackageDescription\n'
        'let package = Package(name:"my_plugin", platforms:[.iOS(.v13)], products:[], targets:[])',
      );

      final result = _run(tmp);
      final spmSec = result.sections.firstWhere((s) => s.title.contains('SPM'));

      // Should show nested layout OK
      expect(
        spmSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('nested')),
        isTrue,
        reason: 'Should detect and report nested Flutter 3.41+ SPM layout',
      );
    });

    // ── Flat SPM layout — warns about upgrade ──

    test('warning for flat SPM layout suggests migration (macOS)', () {
      if (!Platform.isMacOS) return;
      final tmp = _scaffold(withIos: true);
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Flat layout: ios/Package.swift
      final iosDir = Directory(p.join(tmp.path, 'ios'));
      File(p.join(iosDir.path, 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\n'
        'import PackageDescription\n'
        'let package = Package(name:"my_plugin", platforms:[.iOS(.v13)], products:[], targets:[])',
      );

      final result = _run(tmp);
      final spmSec = result.sections.firstWhere((s) => s.title.contains('SPM'));

      expect(
        spmSec.checks.any((c) => c.status == DoctorStatus.warn && c.label.toLowerCase().contains('flat')),
        isTrue,
        reason: 'Flat layout should produce a warning',
      );
      expect(
        spmSec.checks.any((c) => c.hint != null && c.hint!.contains('nitrogen migrate')),
        isTrue,
        reason: 'Warning hint should suggest nitrogen migrate for nested layout upgrade',
      );
    });

    // ── Modern SPM-only ──

    test('ok check for SPM-only (modern) setup (macOS)', () {
      if (!Platform.isMacOS) return;
      final tmp = Directory.systemTemp.createTempSync('doctor_spm_modern_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Minimal pubspec
      File(p.join(tmp.path, 'pubspec.yaml')).writeAsStringSync('''
name: my_plugin
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  nitro: any
dev_dependencies:
  build_runner: ^2.4.0
  nitro_generator: any
flutter:
  plugin:
    platforms:
      ios:
        ffiPlugin: true
''');
      final srcDir = Directory(p.join(tmp.path, 'src'))..createSync();
      File(p.join(srcDir.path, 'CMakeLists.txt')).writeAsStringSync(
        'set(NITRO_NATIVE "x")\nadd_library(my_plugin SHARED dart_api_dl.c)\n',
      );

      // Nested SPM — no podspec
      final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\n'
        'let package = Package(name:"my_plugin", platforms:[.iOS(.v13)], products:[], targets:[])',
      );
      // ios/Classes with minimum files (no podspec)
      final classesDir = Directory(p.join(tmp.path, 'ios', 'Classes'))..createSync(recursive: true);
      File(p.join(classesDir.path, 'dart_api_dl.c')).writeAsStringSync('// stub');
      File(p.join(classesDir.path, 'nitro.h')).writeAsStringSync('// NITRO_EXPORT stub');

      final result = _run(tmp);
      final spmSec = result.sections.firstWhere((s) => s.title.contains('SPM'));

      expect(
        spmSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.toLowerCase().contains('spm-only')),
        isTrue,
        reason: 'Should show ok for SPM-only modern setup',
      );
    });
  });

  // ── SPM Sources/<PluginCpp>/*.bridge.g.mm ─────────────────────────────────

  group('iOS — SPM Sources bridge.g.mm', () {
    test('ok when bridge.g.mm exists in nested SPM Sources/MyPluginCpp/', () {
      if (!Platform.isMacOS) return;
      final tmp = _scaffold(withIos: true, mmBridges: ['my_plugin.bridge.g.mm']);
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Add a spec so the check fires
      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync('@NitroModule(lib: "my_plugin")');

      // Nested SPM layout: ios/my_plugin/Sources/MyPluginCpp/
      final cppDir = Directory(p.join(tmp.path, 'ios', 'my_plugin', 'Sources', 'MyPluginCpp'))..createSync(recursive: true);
      File(p.join(cppDir.path, 'my_plugin.bridge.g.mm')).writeAsStringSync('// bridge');
      File(p.join(tmp.path, 'ios', 'my_plugin', 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\nlet package = Package(name:"my_plugin")',
      );

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('bridge.g.mm') && c.label.contains('SPM')),
        isTrue,
        reason: 'Should show ok when SPM bridge.g.mm is present',
      );
    });

    test('error when bridge.g.mm missing from SPM Sources/MyPluginCpp/', () {
      if (!Platform.isMacOS) return;
      final tmp = _scaffold(withIos: true, mmBridges: ['my_plugin.bridge.g.mm']);
      addTearDown(() => tmp.deleteSync(recursive: true));

      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync('@NitroModule(lib: "my_plugin")');

      // SPM dir exists but no bridge.g.mm inside
      Directory(p.join(tmp.path, 'ios', 'my_plugin', 'Sources', 'MyPluginCpp')).createSync(recursive: true);
      File(p.join(tmp.path, 'ios', 'my_plugin', 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\nlet package = Package(name:"my_plugin")',
      );

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('Missing .bridge.g.mm') && c.label.contains('SPM'),
        orElse: () => throw TestFailure('Expected SPM bridge.g.mm error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('nitrogen link'));
    });

    test('warning when SPM Sources/MyPluginCpp/ directory does not exist', () {
      if (!Platform.isMacOS) return;
      final tmp = _scaffold(withIos: true, mmBridges: []);
      addTearDown(() => tmp.deleteSync(recursive: true));

      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync('@NitroModule(lib: "my_plugin")');

      // Package.swift exists but no Sources/MyPluginCpp/
      Directory(p.join(tmp.path, 'ios', 'my_plugin')).createSync(recursive: true);
      File(p.join(tmp.path, 'ios', 'my_plugin', 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\nlet package = Package(name:"my_plugin")',
      );

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('SPM Sources') && c.label.contains('not found'),
        orElse: () => throw TestFailure('Expected SPM sources directory warning not found'),
      );
      expect(check.status, equals(DoctorStatus.warn));
      expect(check.hint, contains('nitrogen link'));
    });
  });

  // ── Podspec source_files validity ────────────────────────────────────────────

  group('iOS — podspec source_files', () {
    test('ok when source_files is Classes/**/*', () {
      // The _scaffold() already uses 'Classes/**/*' in the podspec
      final tmp = _scaffold(withIos: true);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('source_files path valid')),
        isTrue,
        reason: 'Classes/**/* should be reported as valid',
      );
    });

    test('error when source_files points to non-existent directory', () {
      final tmp = _scaffold(withIos: false);
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Create ios/ with a bad podspec (SPM-template path that doesn't exist)
      final classesDir = Directory(p.join(tmp.path, 'ios', 'Classes'))..createSync(recursive: true);
      File(p.join(classesDir.path, 'dart_api_dl.c')).writeAsStringSync('// stub');
      File(p.join(classesDir.path, 'nitro.h')).writeAsStringSync('// NITRO_EXPORT stub');
      File(p.join(classesDir.path, 'MyPlugin.swift')).writeAsStringSync('MyRegistry.register(impl)');
      File(p.join(tmp.path, 'ios', 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.swift_version = '5.9'
  s.source_files = 'my_plugin/Sources/my_plugin/**/*'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '"\${PODS_TARGET_SRCROOT}/../src" "\${PODS_TARGET_SRCROOT}/../lib/src/generated/cpp"',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
end
''');

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('source_files points to non-existent'),
        orElse: () => throw TestFailure('Expected source_files error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('nitrogen link'));
    });
  });

  // ── SPM target file completeness ─────────────────────────────────────────

  /// Creates a minimal plugin directory with an iOS SPM nested layout and a
  /// populated Sources/MyPluginCpp/ target, then returns the tmp root.
  Directory scaffoldSpm({
    bool hasDartApiDl = true,
    bool hasPluginCpp = true,
    bool hasNitroH = true,
    bool hasBridgeMm = true,
    String pkgSwiftContent = '',
  }) {
    final tmp = Directory.systemTemp.createTempSync('spm_files_test_');
    File(p.join(tmp.path, 'pubspec.yaml')).writeAsStringSync('''
name: my_plugin
dependencies:
  nitro:
dev_dependencies:
  build_runner:
  nitro_generator:
flutter:
  plugin:
    platforms:
      ios:
        pluginClass: MyPlugin
      android:
        pluginClass: MyPlugin
        package: com.example.my_plugin
''');
    // Minimal spec
    final libDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
    File(p.join(libDir.path, 'my_plugin.native.dart')).writeAsStringSync('@NitroModule(lib: "my_plugin")');
    // iOS podspec
    final iosDir = Directory(p.join(tmp.path, 'ios'))..createSync(recursive: true);
    File(p.join(iosDir.path, 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.swift_version = '5.9'
  s.source_files = 'Classes/**/*'
  s.dependency 'nitro'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '"\$\${PODS_TARGET_SRCROOT}/../src" "\$\${PODS_TARGET_SRCROOT}/../lib/src/generated/cpp"',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
end
''');
    // SPM Package.swift
    final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
    final defaultPkg =
        pkgSwiftContent.isEmpty
            ? '''
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "my_plugin", targets: [
  .target(name: "MyPluginCpp", path: "Sources/MyPluginCpp",
    publicHeadersPath: "include",
    cxxSettings: [.unsafeFlags(["-std=c++17"])]),
  .target(name: "my_plugin", dependencies: ["MyPluginCpp"], path: "Sources/MyPlugin"),
])
'''
            : pkgSwiftContent;
    File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync(defaultPkg);
    // Sources/MyPluginCpp/
    final cppDir = Directory(p.join(pkgDir.path, 'Sources', 'MyPluginCpp'))..createSync(recursive: true);
    if (hasDartApiDl) File(p.join(cppDir.path, 'dart_api_dl.c')).writeAsStringSync('// stub');
    if (hasPluginCpp) File(p.join(cppDir.path, 'my_plugin.cpp')).writeAsStringSync('// stub');
    if (hasBridgeMm) File(p.join(cppDir.path, 'my_plugin.bridge.g.mm')).writeAsStringSync('// stub');
    if (hasNitroH) {
      final includeDir = Directory(p.join(cppDir.path, 'include'))..createSync(recursive: true);
      File(p.join(includeDir.path, 'nitro.h')).writeAsStringSync('// NITRO_EXPORT stub');
    }
    return tmp;
  }

  group('iOS — SPM target file completeness', () {
    test('ok when all SPM target files present', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldSpm();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('dart_api_dl.c present')),
        isTrue,
        reason: 'SPM dart_api_dl.c should be ok',
      );
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('nitro.h present')),
        isTrue,
        reason: 'SPM include/nitro.h should be ok',
      );
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('bridge.g.mm') && c.label.contains('SPM')),
        isTrue,
        reason: 'SPM bridge.g.mm should be ok',
      );
    });

    test('error when SPM dart_api_dl.c missing', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldSpm(hasDartApiDl: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('dart_api_dl.c missing') && c.label.contains('SPM'),
        orElse: () => throw TestFailure('Expected SPM dart_api_dl.c error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('nitrogen link'));
    });

    test('error when SPM include/nitro.h missing', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldSpm(hasNitroH: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('nitro.h missing') && c.label.contains('SPM'),
        orElse: () => throw TestFailure('Expected SPM nitro.h error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
      expect(check.hint, contains('nitrogen link'));
    });

    test('warning when SPM plugin.cpp forwarder missing', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldSpm(hasPluginCpp: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      // The forwarder exists to pull in src/<plugin>.cpp — only required when that file does.
      File(p.join(tmp.path, 'src', 'my_plugin.cpp'))
        ..createSync(recursive: true)
        ..writeAsStringSync('// plugin C++');
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('forwarder missing') && c.label.contains('SPM'),
        orElse: () => throw TestFailure('Expected SPM plugin.cpp warning not found'),
      );
      expect(check.status, equals(DoctorStatus.warn));
      expect(check.hint, contains('nitrogen link'));
    });

    test('Package.swift target name check', () {
      if (!Platform.isMacOS) return;
      // Package.swift without MyPluginCpp target name
      final tmp = scaffoldSpm(
        pkgSwiftContent: '// swift-tools-version: 5.9\nlet package = Package(name: "my_plugin")',
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('MyPluginCpp target missing'),
        orElse: () => throw TestFailure('Expected Package.swift target missing error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
    });

    test('Package.swift c++17 check', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldSpm(
        pkgSwiftContent: '// swift-tools-version: 5.9\nlet package = Package(name: "my_plugin", targets: [.target(name: "MyPluginCpp")])',
      );
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      final check = iosSec.checks.firstWhere(
        (c) => c.label.contains('-std=c++17 missing'),
        orElse: () => throw TestFailure('Expected cxxSettings warning not found'),
      );
      expect(check.status, equals(DoctorStatus.warn));
    });

    test('no false error for ios/Classes/dart_api_dl.c when SPM is active', () {
      if (!Platform.isMacOS) return;
      // When SPM exists, missing ios/Classes/dart_api_dl.c must NOT produce an error
      final tmp = scaffoldSpm();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('dart_api_dl.c missing') && c.label.contains('ios/Classes')),
        isFalse,
        reason: 'ios/Classes/dart_api_dl.c is not required when SPM is active',
      );
    });
  });

  group('macOS — SPM target file completeness', () {
    Directory scaffoldMacosSpm({
      bool hasDartApiDl = true,
      bool hasPluginCpp = true,
      bool hasNitroH = true,
      bool hasBridgeMm = true,
    }) {
      final tmp = Directory.systemTemp.createTempSync('macos_spm_test_');
      File(p.join(tmp.path, 'pubspec.yaml')).writeAsStringSync('''
name: my_plugin
dependencies:
  nitro:
dev_dependencies:
  build_runner:
  nitro_generator:
flutter:
  plugin:
    platforms:
      macos:
        pluginClass: MyPlugin
      android:
        pluginClass: MyPlugin
        package: com.example.my_plugin
''');
      final libDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(libDir.path, 'my_plugin.native.dart')).writeAsStringSync('@NitroModule(lib: "my_plugin")');
      final macosDir = Directory(p.join(tmp.path, 'macos'))..createSync(recursive: true);
      File(p.join(macosDir.path, 'my_plugin.podspec')).writeAsStringSync('''
Pod::Spec.new do |s|
  s.name = "my_plugin"
  s.source_files = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  s.dependency 'nitro'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '"\$\${PODS_TARGET_SRCROOT}/../src" "\$\${PODS_TARGET_SRCROOT}/../lib/src/generated/cpp"',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
  }
end
''');
      final pkgDir = Directory(p.join(tmp.path, 'macos', 'my_plugin'))..createSync(recursive: true);
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync('''
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "my_plugin", targets: [
  .target(name: "MyPluginCpp", path: "Sources/MyPluginCpp",
    publicHeadersPath: "include",
    cxxSettings: [.unsafeFlags(["-std=c++17"])]),
])
''');
      final cppDir = Directory(p.join(pkgDir.path, 'Sources', 'MyPluginCpp'))..createSync(recursive: true);
      if (hasDartApiDl) File(p.join(cppDir.path, 'dart_api_dl.c')).writeAsStringSync('// stub');
      if (hasPluginCpp) File(p.join(cppDir.path, 'my_plugin.cpp')).writeAsStringSync('// stub');
      if (hasBridgeMm) File(p.join(cppDir.path, 'my_plugin.bridge.g.mm')).writeAsStringSync('// stub');
      if (hasNitroH) {
        final includeDir = Directory(p.join(cppDir.path, 'include'))..createSync(recursive: true);
        File(p.join(includeDir.path, 'nitro.h')).writeAsStringSync('// NITRO_EXPORT stub');
      }
      return tmp;
    }

    test('ok when all SPM target files present', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldMacosSpm();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('dart_api_dl.c present')),
        isTrue,
        reason: 'SPM dart_api_dl.c should be ok',
      );
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('nitro.h present')),
        isTrue,
        reason: 'SPM include/nitro.h should be ok',
      );
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('bridge.g.mm') && c.label.contains('SPM')),
        isTrue,
        reason: 'SPM bridge.g.mm should be ok',
      );
    });

    test('error when SPM dart_api_dl.c missing', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldMacosSpm(hasDartApiDl: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      final check = sec.checks.firstWhere(
        (c) => c.label.contains('dart_api_dl.c missing') && c.label.contains('SPM'),
        orElse: () => throw TestFailure('Expected macOS SPM dart_api_dl.c error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
    });

    test('error when SPM include/nitro.h missing', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldMacosSpm(hasNitroH: false);
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      final check = sec.checks.firstWhere(
        (c) => c.label.contains('nitro.h missing') && c.label.contains('SPM'),
        orElse: () => throw TestFailure('Expected macOS SPM nitro.h error not found'),
      );
      expect(check.status, equals(DoctorStatus.error));
    });

    test('no false error for macos/Classes/dart_api_dl.c when SPM is active', () {
      if (!Platform.isMacOS) return;
      final tmp = scaffoldMacosSpm();
      addTearDown(() => tmp.deleteSync(recursive: true));
      final result = _run(tmp);
      final sec = result.sections.firstWhere((s) => s.title == 'macOS');
      expect(
        sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('dart_api_dl.c missing') && c.label.contains('macos/Classes')),
        isFalse,
        reason: 'macos/Classes/dart_api_dl.c is not required when SPM is active',
      );
    });
  });

  // ── SpmStatus integration with DoctorCommand ──────────────────────────────

  group('SpmStatus detectSpmStatus integration', () {
    test('detects nested layout in real filesystem', () {
      final tmp = Directory.systemTemp.createTempSync('spm_detect_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync('// swift-tools-version: 5.9\n');

      final status = detectSpmStatus(tmp.path);
      expect(status.iosHasSpm, isTrue);
      expect(status.iosPackageSwiftPath, contains(p.join('ios', 'my_plugin', 'Package.swift')));
    });

    test('detects flat layout', () {
      final tmp = Directory.systemTemp.createTempSync('spm_flat_detect_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final iosDir = Directory(p.join(tmp.path, 'ios'))..createSync();
      File(p.join(iosDir.path, 'Package.swift')).writeAsStringSync('// swift-tools-version: 5.9\n');

      final status = detectSpmStatus(tmp.path);
      expect(status.iosHasSpm, isTrue);
      expect(status.iosPackageSwiftPath, endsWith('ios${p.separator}Package.swift'));
    });

    test('CocoaPods-only detected correctly', () {
      final tmp = Directory.systemTemp.createTempSync('spm_pods_detect_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final iosDir = Directory(p.join(tmp.path, 'ios'))..createSync();
      File(p.join(iosDir.path, 'my_plugin.podspec')).writeAsStringSync('# pod');

      final status = detectSpmStatus(tmp.path);
      expect(status.hasCocoaPods, isTrue);
      expect(status.hasSpm, isFalse);
      expect(status.isLegacy, isTrue);
    });
  });

  // ── Nested-SPM Swift target gap checks ─────────────────────────────────────
  //
  // The doctor must verify the Swift target in the nested SPM layout, not just
  // the C++ target. These checks were missing before (the "nested-SPM gap"):
  //   1. Package.swift declares the Swift target (named <plugin_name>)
  //   2. Sources/<PascalCase>/ directory exists
  //   3. Sources/<PascalCase>/<plugin_name>.bridge.g.swift is present

  group('iOS — nested SPM Swift target completeness', () {
    /// Build a temp directory with a nested SPM layout (ios/my_plugin/Package.swift).
    /// [swiftTarget] controls the Swift target name in Package.swift.
    /// [hasSwiftDir] controls whether Sources/MyPlugin/ directory exists.
    /// [hasSwiftBridge] controls whether Sources/MyPlugin/my_plugin.bridge.g.swift exists.
    Directory nestedSpmScaffold({
      String swiftTarget = 'my_plugin',
      bool hasSwiftDir = true,
      bool hasSwiftBridge = true,
      bool includeSpec = true,
    }) {
      final tmp = _scaffold(withIos: true);
      // Add a nested Package.swift with or without the Swift target
      final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
      final pkgContent =
          '// swift-tools-version: 5.9\n'
          'import PackageDescription\n'
          'let package = Package(\n'
          '  name: "my_plugin",\n'
          '  targets: [\n'
          '    .target(name: "MyPluginCpp", path: "Sources/MyPluginCpp", publicHeadersPath: "include", cxxSettings: [.unsafeFlags(["-std=c++17"])]),\n'
          '    .target(name: "${swiftTarget == 'my_plugin' ? 'my_plugin' : 'MISSING'}", path: "Sources/MyPlugin"),\n'
          '  ]\n'
          ')';
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync(pkgContent);

      // C++ Sources dir (needed to pass existing checks)
      final cppDir = Directory(p.join(pkgDir.path, 'Sources', 'MyPluginCpp'))..createSync(recursive: true);
      File(p.join(cppDir.path, 'my_plugin.bridge.g.mm')).writeAsStringSync('// mm bridge');
      File(p.join(cppDir.path, 'dart_api_dl.c')).writeAsStringSync('void Dart_InitializeApiDL() {}');
      File(p.join(cppDir.path, 'my_plugin.cpp')).writeAsStringSync('// forwarder');
      Directory(p.join(cppDir.path, 'include')).createSync();
      File(p.join(cppDir.path, 'include', 'nitro.h')).writeAsStringSync('#define NITRO_EXPORT');

      if (hasSwiftDir) {
        final swiftDir = Directory(p.join(pkgDir.path, 'Sources', 'MyPlugin'))..createSync(recursive: true);
        if (hasSwiftBridge) {
          File(p.join(swiftDir.path, 'my_plugin.bridge.g.swift')).writeAsStringSync('// generated bridge');
        }
      }

      if (includeSpec) {
        final libDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
        File(p.join(libDir.path, 'my_plugin.native.dart')).writeAsStringSync(
          'import \'package:nitro/nitro.dart\';\n@NitroModule(lib: "my_plugin", ios: NativeImpl.swift, android: NativeImpl.kotlin)\nabstract class MyPlugin extends HybridObject {}',
        );
      }

      return tmp;
    }

    test('ok when Package.swift declares Swift target by plugin name', () {
      if (!Platform.isMacOS) return;
      final tmp = nestedSpmScaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('my_plugin') && c.label.contains('Swift target')),
        isTrue,
        reason: 'Should report ok when Package.swift declares the Swift target',
      );
    });

    test('warning when Package.swift missing Swift target', () {
      if (!Platform.isMacOS) return;
      // Use a Package.swift that only has CppTarget, no Swift target name matching plugin name
      final tmp = _scaffold(withIos: true);
      addTearDown(() => tmp.deleteSync(recursive: true));

      final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
      // Package.swift with WRONG swift target name (doesn't match plugin name)
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\n'
        'import PackageDescription\n'
        'let package = Package(\n'
        '  name: "my_plugin",\n'
        '  targets: [\n'
        '    .target(name: "MyPluginCpp", path: "Sources/MyPluginCpp", publicHeadersPath: "include", cxxSettings: [.unsafeFlags(["-std=c++17"])]),\n'
        '    .target(name: "WrongTarget", path: "Sources/MyPlugin"),\n'
        '  ]\n'
        ')',
      );
      final cppDir = Directory(p.join(pkgDir.path, 'Sources', 'MyPluginCpp'))..createSync(recursive: true);
      File(p.join(cppDir.path, 'my_plugin.bridge.g.mm')).writeAsStringSync('// mm');
      File(p.join(cppDir.path, 'dart_api_dl.c')).writeAsStringSync('void Dart_InitializeApiDL() {}');
      File(p.join(cppDir.path, 'my_plugin.cpp')).writeAsStringSync('// forwarder');
      Directory(p.join(cppDir.path, 'include')).createSync();
      File(p.join(cppDir.path, 'include', 'nitro.h')).writeAsStringSync('#define NITRO_EXPORT');

      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync(
        'import \'package:nitro/nitro.dart\';\n@NitroModule(lib: "my_plugin", ios: NativeImpl.swift)\nabstract class MyPlugin extends HybridObject {}',
      );

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('my_plugin') && c.label.contains('Swift target')),
        isTrue,
        reason: 'Should warn when Package.swift is missing the correct Swift target name',
      );
      expect(
        iosSec.checks.any((c) => c.hint != null && c.hint!.contains('nitrogen init')),
        isTrue,
        reason: 'Hint should suggest nitrogen init',
      );
    });

    test('ok when Sources/MyPlugin/ directory present', () {
      if (!Platform.isMacOS) return;
      final tmp = nestedSpmScaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('Sources/MyPlugin/') && c.label.contains('directory')),
        isTrue,
        reason: 'Should report ok when SPM Swift sources directory exists',
      );
    });

    test('warning when Sources/MyPlugin/ directory missing (with spec)', () {
      if (!Platform.isMacOS) return;
      final tmp = nestedSpmScaffold(hasSwiftDir: false, hasSwiftBridge: false);
      addTearDown(() => tmp.deleteSync(recursive: true));

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('Sources/MyPlugin') && c.label.contains('not found')),
        isTrue,
        reason: 'Should warn when SPM Swift sources directory is missing',
      );
      expect(
        iosSec.checks.any((c) => c.hint != null && c.hint!.contains('nitrogen link')),
        isTrue,
        reason: 'Hint should suggest nitrogen link',
      );
    });

    test('ok when bridge.g.swift present in Sources/MyPlugin/', () {
      if (!Platform.isMacOS) return;
      final tmp = nestedSpmScaffold();
      addTearDown(() => tmp.deleteSync(recursive: true));

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('bridge.g.swift') && c.label.contains('Sources/MyPlugin')),
        isTrue,
        reason: 'Should report ok when bridge.g.swift is in the SPM Swift target directory',
      );
    });

    test('error when bridge.g.swift missing from Sources/MyPlugin/ (with spec)', () {
      if (!Platform.isMacOS) return;
      final tmp = nestedSpmScaffold(hasSwiftBridge: false);
      addTearDown(() => tmp.deleteSync(recursive: true));

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      expect(
        iosSec.checks.any(
          (c) => c.status == DoctorStatus.error && c.label.contains('bridge.g.swift') && c.label.contains('Sources/MyPlugin'),
        ),
        isTrue,
        reason: 'Should error when bridge.g.swift is missing from SPM Swift target directory',
      );
      expect(
        iosSec.checks.any((c) => c.hint != null && c.hint!.contains('nitrogen link')),
        isTrue,
        reason: 'Hint should suggest nitrogen link to copy the generated bridge',
      );
    });

    test('Swift target checks skipped for NativeImpl.cpp modules', () {
      if (!Platform.isMacOS) return;
      // A C++-only spec (ios AND macos both .cpp) should skip Swift target checks.
      final tmp = _scaffold(withIos: true);
      addTearDown(() => tmp.deleteSync(recursive: true));
      // Write a spec with all Apple platforms set to NativeImpl.cpp
      final specDir = Directory(p.join(tmp.path, 'lib', 'src'))..createSync(recursive: true);
      File(p.join(specDir.path, 'my_plugin.native.dart')).writeAsStringSync(
        'import \'package:nitro/nitro.dart\';\n'
        '@NitroModule(lib: "my_plugin", ios: NativeImpl.cpp, macos: NativeImpl.cpp, android: NativeImpl.cpp)\n'
        'abstract class MyPlugin extends HybridObject {}',
      );

      final pkgDir = Directory(p.join(tmp.path, 'ios', 'my_plugin'))..createSync(recursive: true);
      File(p.join(pkgDir.path, 'Package.swift')).writeAsStringSync(
        '// swift-tools-version: 5.9\nlet package = Package(name: "my_plugin")',
      );
      final cppDir = Directory(p.join(pkgDir.path, 'Sources', 'MyPluginCpp'))..createSync(recursive: true);
      File(p.join(cppDir.path, 'dart_api_dl.c')).writeAsStringSync('void Dart_InitializeApiDL() {}');
      File(p.join(cppDir.path, 'my_plugin.cpp')).writeAsStringSync('// forwarder');
      Directory(p.join(cppDir.path, 'include')).createSync();
      File(p.join(cppDir.path, 'include', 'nitro.h')).writeAsStringSync('#define NITRO_EXPORT');

      final result = _run(tmp);
      final iosSec = result.sections.firstWhere((s) => s.title == 'iOS');
      // No Swift target check should fire for C++ modules
      expect(
        iosSec.checks.any((c) => c.label.contains('Swift target')),
        isFalse,
        reason: 'Swift target checks must be skipped for NativeImpl.cpp modules',
      );
    });
  });

  // ── build_runner section — symlink-cycle hazard ─────────────────────────────
  //
  // example/{ios,macos}/.symlinks (created by CocoaPods/Flutter once the
  // example app has been built for a native platform) points straight back to
  // the plugin root. `nitrogen generate` cleans it automatically, but a user
  // running `dart run build_runner build`/`watch` directly gets no such
  // protection and build_runner's file-discovery walk recurses forever with
  // no error output. `doctor` warns when build.yaml has no sources excludes
  // (issue #20) and downgrades to info once the excludes are in place.

  group('build_runner section — symlink-cycle hazard', () {
    test('no section emitted when example/ does not exist', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      expect(result.sections.any((s) => s.title == 'build_runner'), isFalse);
    });

    test('no section emitted when example/ exists but has no ephemeral dirs', () {
      final root = _scaffold();
      Directory(p.join(root.path, 'example')).createSync(recursive: true);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      expect(result.sections.any((s) => s.title == 'build_runner'), isFalse);
    });

    test('warn (with nitrogen link hint) when example/ios/.symlinks is present and build.yaml has no sources excludes', () {
      final root = _scaffold();
      Directory(p.join(root.path, 'example', 'ios', '.symlinks')).createSync(recursive: true);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'build_runner');
      final check = sec.checks.single;
      expect(check.status, equals(DoctorStatus.warn));
      expect(check.label, contains('ios/.symlinks'));
      expect(check.hint, contains('nitrogen link'));
    });

    test('warn when example/windows/flutter/ephemeral is present and build.yaml has no sources excludes', () {
      final root = _scaffold();
      Directory(p.join(root.path, 'example', 'windows', 'flutter', 'ephemeral')).createSync(recursive: true);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'build_runner');
      expect(sec.checks.single.status, equals(DoctorStatus.warn));
      expect(sec.checks.single.label, contains('windows/flutter/ephemeral'));
    });

    test('downgrades to info when build.yaml carries sources excludes (issue #20)', () {
      final root = _scaffold();
      Directory(p.join(root.path, 'example', 'ios', '.symlinks')).createSync(recursive: true);
      File(p.join(root.path, 'build.yaml')).writeAsStringSync(
        'targets:\n'
        '  \$default:\n'
        '    sources:\n'
        '      include: [lib/**, \$package\$, pubspec.yaml]\n'
        '      exclude: [example/**, "**/.symlinks/**", "**/ephemeral/**"]\n',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'build_runner');
      final check = sec.checks.single;
      expect(check.status, equals(DoctorStatus.info));
      expect(check.label, contains('ios/.symlinks'));
      expect(check.label, contains('nitrogen generate'));
    });

    test('lists every present hazard path in a single check', () {
      final root = _scaffold();
      Directory(p.join(root.path, 'example', 'ios', '.symlinks')).createSync(recursive: true);
      Directory(p.join(root.path, 'example', 'macos', 'Flutter', 'ephemeral')).createSync(recursive: true);
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'build_runner');
      final label = sec.checks.single.label;
      expect(label, contains('ios/.symlinks'));
      expect(label, contains('macos/Flutter/ephemeral'));
    });
  });

  // C3: doctor fails when a generated native-assets code-asset hook coexists
  // with a platform native build (the default scaffold has android+ios
  // pluginClass) → double-bundle → split-brain abort at runtime.
  group('native-assets double-bundle gate', () {
    test('errors when a generated hook coexists with platform native builds', () {
      final root = _scaffold(); // android+ios pluginClass present
      addTearDown(() => root.deleteSync(recursive: true));
      Directory(p.join(root.path, 'hook')).createSync();
      File(p.join(root.path, 'hook', 'build.dart')).writeAsStringSync('// GENERATED BY nitrogen\nvoid main() {}');
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      final hit = sec.checks.where((c) => c.status == DoctorStatus.error && c.label.contains('double-bundle'));
      expect(hit, isNotEmpty, reason: 'must flag the double-bundle');
      expect(hit.first.label, allOf(contains('android'), contains('ios')));
    });

    test('no error when no generated hook is present (default scaffold)', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      expect(sec.checks.any((c) => c.label.contains('double-bundle')), isFalse);
    });

    // A HAND-WRITTEN code-asset hook (e.g. nitro_server's prebuilt downloader) +
    // platform native builds → WARN (not err): Dart consumers are fine, only
    // Flutter double-bundles. The hook has NO "GENERATED BY nitrogen" marker.
    test('hand-written code-asset hook + platform build → warns (not errors)', () {
      final root = _scaffold(); // android+ios pluginClass present
      addTearDown(() => root.deleteSync(recursive: true));
      Directory(p.join(root.path, 'hook')).createSync();
      File(p.join(root.path, 'hook', 'build.dart')).writeAsStringSync(
        '// my own prebuilt downloader\n'
        'void main() { output.assets.code.add(CodeAsset(package: "x", name: "x")); }',
      );
      final result = _run(root);
      final sec = result.sections.firstWhere((s) => s.title == 'pubspec.yaml');
      final warn = sec.checks.where((c) => c.status == DoctorStatus.warn && c.label.contains('double-bundle'));
      expect(warn, isNotEmpty, reason: 'hand-written code-asset hook → warn');
      expect(sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('double-bundle')), isFalse, reason: 'must NOT error for a hand-written hook');
    });
  });

  group('Apple strip-survival (nitro_http#3)', () {
    void writeBridge(Directory root, String body) {
      final cpp = Directory(p.join(root.path, 'lib', 'src', 'generated', 'cpp'))..createSync(recursive: true);
      File(p.join(cpp.path, 'my_plugin.bridge.g.cpp')).writeAsStringSync(body);
    }

    test('ok when the generated bridge marks exports REFERENCED_DYNAMICALLY', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      writeBridge(root, '''
NITRO_EXPORT intptr_t my_plugin_init_dart_api_dl(void* d) { return 0; }
#if defined(__APPLE__)
__asm__(".desc _my_plugin_init_dart_api_dl, 0x10");
#endif
''');
      final sec = _run(root).sections.firstWhere((s) => s.title == 'iOS');
      expect(sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('REFERENCED_DYNAMICALLY')), isTrue);
    });

    test('warns when a generated Apple bridge lacks the marker (pre-0.8.1)', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      writeBridge(root, '''
#ifdef __APPLE__
NITRO_EXPORT intptr_t my_plugin_init_dart_api_dl(void* d) { return 0; }
#endif
''');
      final sec = _run(root).sections.firstWhere((s) => s.title == 'iOS');
      expect(sec.checks.any((c) => c.status == DoctorStatus.warn && c.label.contains('archive-strip-survival marker')), isTrue);
    });

    test('skips an Android-only bridge (not compiled on Apple)', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      writeBridge(root, '''
#ifdef __ANDROID__
NITRO_EXPORT intptr_t my_plugin_init_dart_api_dl(void* d) { return 0; }
#endif
''');
      final sec = _run(root).sections.firstWhere((s) => s.title == 'iOS');
      expect(sec.checks.any((c) => c.label.contains('archive-strip-survival marker')), isFalse);
    });

    // 0.8.1–0.8.7 marked the exports whose definition repeats NITRO_EXPORT and
    // left out the methods Dart calls, whose definitions do not. The header
    // declares all of them.
    const header = '''
#ifndef NITRO_EXPORT
#    define NITRO_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif
NITRO_EXPORT intptr_t my_plugin_init_dart_api_dl(void* data);
NITRO_EXPORT double my_plugin_add(double a, double b);
NITRO_EXPORT void my_plugin_release_points_stream(int64_t dart_port);
''';
    const partlyMarked = '''
NITRO_EXPORT intptr_t my_plugin_init_dart_api_dl(void* data) { return 0; }
double my_plugin_add(double a, double b) { return a + b; }
void my_plugin_release_points_stream(int64_t dart_port) {}
#if defined(__APPLE__)
__asm__(
    ".desc _my_plugin_init_dart_api_dl, 0x10\\n"
);
#endif
''';

    void writeHeader(Directory root) => File(p.join(root.path, 'lib', 'src', 'generated', 'cpp', 'my_plugin.bridge.g.h')).writeAsStringSync(header);

    test('warns when only some exports are marked (generated by 0.8.1–0.8.7)', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      writeBridge(root, partlyMarked);
      writeHeader(root);
      final sec = _run(root).sections.firstWhere((s) => s.title == 'iOS');
      final warn = sec.checks.where((c) => c.status == DoctorStatus.warn && c.label.contains('marks only some of its FFI exports'));
      expect(warn, hasLength(1));
      expect(warn.single.label, contains('strips the other 2 (my_plugin_add, …)'));
      expect(warn.single.hint, contains('0.8.8+'));
      expect(sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('REFERENCED_DYNAMICALLY')), isFalse);
    });

    test('ok when every export the header declares is marked', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      writeBridge(
        root,
        partlyMarked.replaceFirst(
          '0x10\\n"\n',
          '0x10\\n"\n    ".desc _my_plugin_add, 0x10\\n"\n    ".desc _my_plugin_release_points_stream, 0x10\\n"\n',
        ),
      );
      writeHeader(root);
      final sec = _run(root).sections.firstWhere((s) => s.title == 'iOS');
      expect(sec.checks.any((c) => c.label.contains('marks only some')), isFalse);
      expect(sec.checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('REFERENCED_DYNAMICALLY')), isTrue);
    });
  });

  // nitro is not a Flutter plugin, so there is no `nitro` pod. Doctor used to
  // demand the dependency that made `pod install` fail, and to call a plugin
  // that ships SwiftPM alone broken.
  group('iOS podspec', () {
    DoctorSection ios(Directory root) => _run(root).sections.firstWhere((s) => s.title == 'iOS');

    test('a dependency on the nitro pod is an error; none is fine', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      expect(ios(root).checks.any((c) => c.status == DoctorStatus.ok && c.label.contains('does not depend on a `nitro` pod')), isTrue);

      final podspec = File(p.join(root.path, 'ios', 'my_plugin.podspec'));
      podspec.writeAsStringSync(podspec.readAsStringSync().replaceFirst('  s.source_files', "  s.dependency 'nitro'\n  s.source_files"));
      final err = ios(root).checks.where((c) => c.status == DoctorStatus.error && c.label.contains("s.dependency 'nitro'"));
      expect(err, hasLength(1));
      expect(err.single.label, contains('pod install'));
      expect(err.single.hint, contains('nitrogen link'));
    });

    test('no podspec is fine for a plugin that ships SwiftPM, and an error otherwise', () {
      final root = _scaffold();
      addTearDown(() => root.deleteSync(recursive: true));
      File(p.join(root.path, 'ios', 'my_plugin.podspec')).deleteSync();
      expect(ios(root).checks.any((c) => c.status == DoctorStatus.error && c.label.contains('No .podspec')), isTrue);

      File(p.join(root.path, 'ios', 'my_plugin', 'Package.swift'))
        ..createSync(recursive: true)
        ..writeAsStringSync('// swift-tools-version: 5.9\n');
      final checks = ios(root).checks;
      expect(checks.any((c) => c.status == DoctorStatus.error && c.label.contains('.podspec')), isFalse);
      expect(checks.any((c) => c.label.contains('SwiftPM only')), isTrue);
    });
  });

  // The check used "C++ on any platform", so a module that is Swift on iOS and
  // C++ on macOS or desktop had its required iOS registration reported stale.
  group('iOS stale Swift registration', () {
    bool stale(String moduleArgs) {
      final root = _scaffold(specs: [(name: 'my_plugin', isCpp: false)]);
      addTearDown(() => root.deleteSync(recursive: true));
      File(p.join(root.path, 'lib', 'src', 'cam.native.dart')).writeAsStringSync('@NitroModule(lib: "cam", $moduleArgs)\nabstract class Cam extends HybridObject {}\n');
      File(p.join(root.path, 'ios', 'Classes', 'MyPlugin.swift')).writeAsStringSync('My_pluginRegistry.register(impl)\nCamRegistry.register(CamModuleImpl())\n');
      final sec = _run(root).sections.firstWhere((s) => s.title == 'iOS');
      return sec.checks.any((c) => c.status == DoctorStatus.error && c.label.contains('Stale CamRegistry.register()'));
    }

    test('Swift on iOS keeps its registration, whatever the other platforms use', () {
      expect(stale('ios: NativeImpl.swift, macos: NativeImpl.cpp'), isFalse);
      expect(stale('ios: NativeImpl.swift, windows: NativeImpl.cpp, linux: NativeImpl.cpp'), isFalse);
      expect(stale('macos: NativeImpl.swift'), isFalse);
    });

    test('a module with no Swift side on iOS is reported', () {
      expect(stale('ios: NativeImpl.cpp, macos: NativeImpl.swift'), isTrue);
      expect(stale('macos: NativeImpl.cpp'), isTrue);
      expect(stale('android: NativeImpl.kotlin'), isTrue);
    });
  });
}

// ── False positives found on real plugins (nitro_vani/webgpu/http/printing/view) ──

List<String> _errors(DoctorViewResult r) => [
  for (final sec in r.sections)
    for (final c in sec.checks)
      if (c.status == DoctorStatus.error) c.label,
];

void _write(Directory root, String rel, String content) =>
    File(p.join(root.path, rel))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

/// A C++ module `demo` with one pure-virtual method, built for linux.
Directory _cppDesktopPlugin({required String linuxCmake, required Map<String, String> files}) {
  final root = _scaffold(withIos: false);
  _write(
    root,
    'lib/src/demo.native.dart',
    '@NitroModule(lib: "demo", ios: NativeImpl.cpp, android: NativeImpl.cpp, linux: NativeImpl.cpp)\nabstract class Demo extends HybridObject {}\n',
  );
  _write(root, 'lib/src/generated/cpp/demo.native.g.h', 'class HybridDemo {\n    virtual int64_t ping() = 0;\n};\n');
  _write(root, 'linux/CMakeLists.txt', linuxCmake);
  files.forEach((rel, content) => _write(root, rel, content));
  return root;
}

const _fullImpl = 'class DemoImpl : public HybridDemo {\n  int64_t ping() override { return 1; }\n};\n';

void _falsePositives() {
  group('doctor false positives', () {
    test('desktop parity checks the dir CMake compiles, not unused <platform>/src stubs', () {
      final root = _cppDesktopPlugin(
        linuxCmake: 'add_subdirectory("\${CMAKE_CURRENT_SOURCE_DIR}/../src" shared)\n',
        files: {'src/HybridDemo.cpp': _fullImpl, 'linux/src/HybridDemo.cpp': '// TODO stub from nitrogen init\n'},
      );
      addTearDown(() => root.deleteSync(recursive: true));
      expect(_errors(_run(root)).where((e) => e.contains('is missing')), isEmpty);
    });

    test('desktop parity follows NITRO_IMPL_SRC and #include forwarders', () {
      final root = _cppDesktopPlugin(
        linuxCmake: 'set(NITRO_IMPL_SRC_demo "\${CMAKE_CURRENT_SOURCE_DIR}/src/HybridDemo.cpp")\n',
        files: {'src/HybridDemo.cpp': _fullImpl, 'linux/src/HybridDemo.cpp': '#include "../../src/HybridDemo.cpp"\n'},
      );
      addTearDown(() => root.deleteSync(recursive: true));
      expect(_errors(_run(root)).where((e) => e.contains('is missing')), isEmpty);
    });

    test('a genuinely unimplemented shared impl is still an error', () {
      final root = _cppDesktopPlugin(
        linuxCmake: 'add_subdirectory("\${CMAKE_CURRENT_SOURCE_DIR}/../src" shared)\n',
        files: {'src/HybridDemo.cpp': 'class DemoImpl : public HybridDemo {};\n'},
      );
      addTearDown(() => root.deleteSync(recursive: true));
      expect(_errors(_run(root)), contains(startsWith('src is missing 1 demo method(s): ping')));
    });

    test('CMake impl check: set() target variables, impl file named differently from the class', () {
      final root = _cppDesktopPlugin(linuxCmake: '', files: {'src/HybridDemoCore.cpp': _fullImpl});
      addTearDown(() => root.deleteSync(recursive: true));
      _write(
        root,
        'src/CMakeLists.txt',
        'set(NITRO_NATIVE "\${CMAKE_CURRENT_SOURCE_DIR}/native")\nset(LIB_NAME demo)\nadd_library(\${LIB_NAME} SHARED dart_api_dl.c)\ntarget_sources(demo PRIVATE "HybridDemoCore.cpp")\n',
      );
      final errors = _errors(_run(root));
      expect(errors.where((e) => e.contains('add_library(demo) missing') || e.contains('implements HybridDemo')), isEmpty);
    });

    test('CMake impl check still reports a module no compiled source implements', () {
      final root = _cppDesktopPlugin(linuxCmake: '', files: {'src/HybridDemoCore.cpp': 'class X : public HybridOther {};\n'});
      addTearDown(() => root.deleteSync(recursive: true));
      _write(root, 'src/CMakeLists.txt', 'set(NITRO_NATIVE "\${CMAKE_CURRENT_SOURCE_DIR}/native")\nadd_library(demo SHARED dart_api_dl.c "HybridDemoCore.cpp")\n');
      expect(_errors(_run(root)), contains('demo: no source in src/CMakeLists.txt implements HybridDemo'));
    });

    test('a pluginClass with a real desktop registrant is not dangling; a sibling entry does not leak', () {
      final root = _scaffold(withIos: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync(
        '${pubspec.readAsStringSync()}      windows:\n        ffiPlugin: true\n        pluginClass: DemoPluginCApi\n      linux:\n        ffiPlugin: true\n      web:\n        pluginClass: DemoWeb\n        fileName: demo_web.dart\n',
      );
      _write(root, 'windows/demo_plugin.cpp', 'void DemoPluginCApiRegisterWithRegistrar(void*) {}\n');
      expect(_errors(_run(root)).where((e) => e.contains('FFI-only')), isEmpty);
    });

    test('a dangling desktop pluginClass is still an error', () {
      final root = _scaffold(withIos: false);
      addTearDown(() => root.deleteSync(recursive: true));
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync('${pubspec.readAsStringSync()}      linux:\n        ffiPlugin: true\n        pluginClass: DemoPlugin\n');
      Directory(p.join(root.path, 'linux')).createSync();
      expect(_errors(_run(root)), contains('linux declares pluginClass on an FFI-only platform'));
    });

    test('an all-C++ Android FFI plugin needs no pluginClass or package', () {
      final root = _scaffold(withIos: false, specs: [(name: 'demo', isCpp: true)]);
      addTearDown(() => root.deleteSync(recursive: true));
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync(pubspec.readAsStringSync().replaceFirst('        package: com.example.my_plugin\n        pluginClass: MyPlugin\n', '        ffiPlugin: true\n'));
      expect(_errors(_run(root)).where((e) => e.startsWith('android pluginClass') || e.startsWith('android package')), isEmpty);
    });

    test('a top-level pub.dev platforms: list does not shadow flutter.plugin.platforms', () {
      final root = _scaffold(withIos: false, specs: [(name: 'demo', isCpp: false)]);
      addTearDown(() => root.deleteSync(recursive: true));
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync('platforms:\n  android:\n  ios:\n  macos:\n  web:\n\n${pubspec.readAsStringSync()}');
      expect(_errors(_run(root)).where((e) => e.startsWith('android pluginClass') || e.startsWith('android package')), isEmpty);
    });

    test('top-level platforms: entries alone do not trigger the macOS and desktop checks', () {
      final root = _scaffold(withIos: false, specs: [(name: 'demo', isCpp: false)]);
      addTearDown(() => root.deleteSync(recursive: true));
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync('platforms:\n  android:\n  macos:\n  windows:\n  linux:\n\n${pubspec.readAsStringSync()}');
      final labels = [
        for (final s in _run(root).sections)
          for (final c in s.checks) c.label,
      ];
      expect(labels.where((l) => l.startsWith('macos ') || l.startsWith('windows ') || l.startsWith('linux ')), isEmpty, reason: '$labels');
    });

    test('a Kotlin module still requires the android pluginClass', () {
      final root = _scaffold(withIos: false, specs: [(name: 'demo', isCpp: false)]);
      addTearDown(() => root.deleteSync(recursive: true));
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync(pubspec.readAsStringSync().replaceFirst('        package: com.example.my_plugin\n        pluginClass: MyPlugin\n', '        ffiPlugin: true\n'));
      expect(_errors(_run(root)), contains('android pluginClass missing'));
    });

    test('multi-module SPM: one Swift bridge per module, per-module C++ targets, no plugin forwarder needed', () {
      final root = _scaffold(withIos: false);
      addTearDown(() => root.deleteSync(recursive: true));
      for (final (lib, cls) in [('demo_audio', 'DemoAudio'), ('demo_speech', 'DemoSpeech')]) {
        _write(
          root,
          'lib/src/$lib.native.dart',
          '@NitroModule(lib: "$lib", ios: NativeImpl.swift, android: NativeImpl.kotlin, linux: NativeImpl.cpp)\nabstract class $cls extends HybridObject {}\n',
        );
        _write(root, 'ios/my_plugin/Sources/MyPlugin/$lib.bridge.g.swift', '//');
      }
      _write(
        root,
        'ios/my_plugin/Package.swift',
        'let package = Package(name: "my_plugin", targets: [\n'
            '  .target(name: "DemoAudioCpp", path: "Sources/DemoAudioCpp", publicHeadersPath: "include", cxxSettings: [.unsafeFlags(["-std=c++17"])]),\n'
            '  .target(name: "DemoSpeechCpp", path: "Sources/DemoSpeechCpp", publicHeadersPath: "include"),\n'
            '  .target(name: "my_plugin", dependencies: ["DemoAudioCpp", "DemoSpeechCpp"]),\n'
            '])\n',
      );
      _write(root, 'ios/my_plugin/Sources/MyPluginCpp/dart_api_dl.c', 'Dart_InitializeApiDL');
      _write(root, 'ios/my_plugin/Sources/MyPluginCpp/include/nitro.h', '//');
      _write(root, 'ios/my_plugin/Sources/MyPluginCpp/my_plugin.bridge.g.mm', '//');
      final r = _run(root);
      final ios = r.sections.where((s) => s.title == 'iOS').expand((s) => s.checks).toList();
      expect(ios, isNotEmpty, reason: 'iOS section ran');
      final problems = [
        for (final c in ios)
          if (c.status == DoctorStatus.error || c.status == DoctorStatus.warn) c.label,
      ];
      expect(problems.where((e) => e.contains('bridge.g.swift') || e.contains('forwarder missing') || e.contains('Cpp target missing')), isEmpty, reason: '$problems');
      expect(
        ios.where((c) => c.status == DoctorStatus.ok).map((c) => c.label),
        containsAll(['SPM Sources/MyPlugin/demo_audio.bridge.g.swift present', 'SPM Sources/MyPlugin/demo_speech.bridge.g.swift present']),
      );
    });
  });
}

/// How a web module is declared in pubspec.yaml: a top-level `platforms:` key,
/// never a `web:` plugin entry (it needs flutter_web_plugins, which DartNative
/// does not ship).
void _webDeclaration() {
  group('doctor: web declaration in pubspec', () {
    List<DoctorCheck> webChecks(String pubspecExtra) {
      final root = _scaffold(withIos: false);
      addTearDown(() => root.deleteSync(recursive: true));
      _write(root, 'lib/src/demo.native.dart', '@NitroModule(lib: "demo", web: NativeImpl.wasm)\nabstract class Demo extends HybridObject {}\n');
      final pubspec = File(p.join(root.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync('$pubspecExtra${pubspec.readAsStringSync()}');
      return _run(root).sections.firstWhere((s) => s.title == 'Web (WASM)').checks;
    }

    DoctorCheck declaration(List<DoctorCheck> checks) => checks.firstWhere((c) => c.label.contains('platforms') || c.label.contains('flutter_web_plugins'));

    test('a top-level platforms key with web is accepted', () {
      final check = declaration(webChecks('platforms:\n  android:\n  web:\n\n'));
      expect(check.status, DoctorStatus.ok);
      expect(check.label, 'pubspec platforms: declares web');
    });

    test('no declaration is a warning that names the top-level key', () {
      final check = declaration(webChecks(''));
      expect(check.status, DoctorStatus.warn);
      expect(check.hint, contains('`platforms:`'));
      expect(check.hint, isNot(contains('pluginClass')));
    });

    test('the old flutter_web_plugins shell is a warning, even with the key', () {
      final check = declaration(webChecks('# flutter_web_plugins:\nplatforms:\n  web:\n\n'));
      expect(check.status, DoctorStatus.warn);
      expect(check.label, contains('DartNative'));
      expect(check.hint, contains('flutter_web_plugins'));
    });
  });
}
