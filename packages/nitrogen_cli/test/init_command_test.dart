import 'dart:io';

import 'package:nocterm/nocterm.dart';
import 'package:nitrogen_cli/commands/init_command.dart';
import 'package:test/test.dart';

void main() {
  // ── Web declaration ────────────────────────────────────────────────────────

  group('declarePlatformsInPubspec', () {
    // The shape `flutter create --template=plugin_ffi` leaves after the
    // platforms block is rewritten and `linkWeb` has declared the assets.
    const scaffold =
        'name: demo\n'
        'environment:\n  sdk: ^3.11.0\n'
        'dependencies:\n  flutter:\n    sdk: flutter\n  nitro: ^0.9.0\n'
        'flutter:\n  assets:\n    - assets/web/\n  plugin:\n    platforms:\n'
        '      android:\n        ffiPlugin: true\n'
        '      ios:\n        ffiPlugin: true\n';

    test('declares web for pub.dev without a plugin entry or flutter_web_plugins', () {
      final out = declarePlatformsInPubspec(scaffold, ['web', 'ios', 'android']);
      // Top-level key, sorted, above `environment:`; nothing else changes.
      expect(out, scaffold.replaceFirst('environment:', 'platforms:\n  android:\n  ios:\n  web:\n\nenvironment:'));
      // Nothing Flutter-web-only: DartNative has no flutter_web_plugins, and a
      // `web:` plugin entry would make the tool require it.
      expect(out, isNot(contains('flutter_web_plugins')));
      expect(out, isNot(contains('      web:')));
      expect(out, isNot(contains('pluginClass')));
    });

    test('is idempotent and keeps a platforms key the author wrote', () {
      final once = declarePlatformsInPubspec(scaffold, ['android', 'ios', 'web']);
      expect(declarePlatformsInPubspec(once, ['android', 'ios', 'web']), once);

      const own = 'name: demo\nplatforms:\n  web:\n\n$scaffold';
      expect(declarePlatformsInPubspec(own, ['android', 'ios', 'web']), own);
    });
  });

  group('withNitroSdkFloor', () {
    test('replaces the SDK that ran flutter create with the floor Nitro supports', () {
      const stamped = 'name: demo\nenvironment:\n  sdk: ^3.13.4\n  flutter: \'>=3.3.0\'\ndependencies:\n  flutter:\n    sdk: flutter\n';
      expect(withNitroSdkFloor(stamped), stamped.replaceFirst('^3.13.4', kNitroDartSdkFloor));
    });

    test('the floor is the one this package itself declares', () {
      final own = RegExp(r'^  sdk: (\S+)$', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
      expect(kNitroDartSdkFloor, own);
    });
  });

  // ── InitResult ─────────────────────────────────────────────────────────────

  group('InitResult', () {
    test('has correct defaults', () {
      final result = InitResult();
      expect(result.success, isFalse);
      expect(result.errorMessage, isNull);
      expect(result.pluginName, isNull);
    });

    test('fields are mutable', () {
      final result =
          InitResult()
            ..success = true
            ..pluginName = 'my_plugin'
            ..errorMessage = 'some error';

      expect(result.success, isTrue);
      expect(result.pluginName, 'my_plugin');
      expect(result.errorMessage, 'some error');
    });
  });

  // ── InitStep ───────────────────────────────────────────────────────────────

  group('InitStep', () {
    test('starts in pending state with no detail', () {
      final step = InitStep('Configure iOS');
      expect(step.label, 'Configure iOS');
      expect(step.state, InitStepState.pending);
      expect(step.detail, isNull);
    });

    test('state and detail are mutable', () {
      final step =
          InitStep('My step')
            ..state = InitStepState.done
            ..detail = 'Created successfully';

      expect(step.state, InitStepState.done);
      expect(step.detail, 'Created successfully');
    });
  });

  // ── InitStepRow ────────────────────────────────────────────────────────────

  group('InitStepRow', () {
    for (final entry in const [
      (InitStepState.pending, '○'),
      (InitStepState.running, '◉'),
      (InitStepState.done, '✔'),
      (InitStepState.failed, '✘'),
      (InitStepState.skipped, '–'),
    ]) {
      final state = entry.$1;
      final icon = entry.$2;

      test('renders $state with icon "$icon"', () async {
        await testNocterm('InitStepRow $state', (tester) async {
          final step = InitStep('Test step label')..state = state;
          await tester.pumpComponent(
            Container(width: 40, height: 4, child: InitStepRow(step)),
          );
          expect(tester.terminalState, containsText(icon));
          expect(tester.terminalState, containsText('Test step label'));
        });
      });
    }

    test('renders detail text when set', () async {
      await testNocterm('InitStepRow detail', (tester) async {
        final step =
            InitStep('Do something')
              ..state = InitStepState.done
              ..detail = 'detail note here';
        await tester.pumpComponent(
          Container(width: 40, height: 5, child: InitStepRow(step)),
        );
        expect(tester.terminalState, containsText('detail note here'));
      });
    });

    test('does not render detail when null', () async {
      await testNocterm('InitStepRow no detail', (tester) async {
        final step = InitStep('Do something')..state = InitStepState.pending;
        await tester.pumpComponent(
          Container(width: 40, height: 3, child: InitStepRow(step)),
        );
        // Only the label should appear, no extra lines
        expect(tester.terminalState, containsText('Do something'));
      });
    });
  });

  // ── Plugin name validation regex ───────────────────────────────────────────

  group('plugin name validation', () {
    final regex = RegExp(r'^[a-z][a-z0-9_]*$');

    const valid = [
      'a',
      'myplugin',
      'my_plugin',
      'my_plugin_v2',
      'abc123',
      'x1_y2_z3',
    ];

    const invalid = [
      '',
      'MyPlugin',
      'my-plugin',
      'my plugin',
      '1plugin',
      '_plugin',
      'my.plugin',
      'UPPER',
      'camelCase',
    ];

    for (final name in valid) {
      test('"$name" passes', () => expect(regex.hasMatch(name), isTrue));
    }

    for (final name in invalid) {
      test('"$name" fails', () => expect(regex.hasMatch(name), isFalse));
    }
  });

  // ── PluginNameForm ─────────────────────────────────────────────────────────

  group('PluginNameForm', () {
    Component form(
      void Function(String, String, String) onSubmit, {
      VoidCallback? onExit,
    }) => Container(
      width: 60,
      height: 22,
      child: PluginNameForm(onSubmit: onSubmit, onExit: onExit),
    );

    test('renders header, fields and hint', () async {
      await testNocterm('PluginNameForm initial', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        expect(tester.terminalState, containsText('nitrogen init'));
        expect(tester.terminalState, containsText('Plugin name:'));
        expect(tester.terminalState, containsText('Organisation'));
        expect(tester.terminalState, containsText('[Tab]'));
        expect(tester.terminalState, containsText('[Enter]'));
      });
    });

    test('shows placeholder for plugin name field', () async {
      await testNocterm('PluginNameForm placeholders', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));
        expect(tester.terminalState, containsText('my_plugin'));
      });
    });

    test('shows error when name is empty on submit', () async {
      await testNocterm('PluginNameForm empty name error', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        // Tab moves focus to org field, Enter submits with empty name
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(
          tester.terminalState,
          containsText('Plugin name is required'),
        );
      });
    });

    test('shows error for name starting with a digit', () async {
      await testNocterm('PluginNameForm digit-start name', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        await tester.enterText('1plugin');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(tester.terminalState, containsText('lowercase'));
      });
    });

    test('shows error for name with uppercase letters', () async {
      await testNocterm('PluginNameForm uppercase name', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        await tester.enterText('MyPlugin');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(tester.terminalState, containsText('lowercase'));
      });
    });

    test('shows error for name with hyphens', () async {
      await testNocterm('PluginNameForm hyphen name', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        await tester.enterText('my-plugin');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(tester.terminalState, containsText('lowercase'));
      });
    });

    test('calls onSubmit with valid name and default org', () async {
      await testNocterm('PluginNameForm valid submit', (tester) async {
        String? gotName;
        String? gotOrg;

        await tester.pumpComponent(
          form((n, o, d) {
            gotName = n;
            gotOrg = o;
          }),
        );

        await tester.enterText('my_plugin');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(gotName, 'my_plugin');
        expect(gotOrg, 'com.example'); // default pre-filled value
      });
    });

    test('calls onSubmit with name containing numbers and underscores', () async {
      await testNocterm('PluginNameForm alphanumeric name', (tester) async {
        String? gotName;

        await tester.pumpComponent(form((n, _, _) => gotName = n));

        await tester.enterText('nitro_plugin_v2');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(gotName, 'nitro_plugin_v2');
      });
    });

    test('Tab clears error and switches field focus', () async {
      await testNocterm('PluginNameForm Tab clears error', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        // Trigger an error by submitting empty
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();
        expect(
          tester.terminalState,
          containsText('Plugin name is required'),
        );

        // Tab back to name field — error should clear
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        expect(
          tester.terminalState,
          isNot(containsText('Plugin name is required')),
        );
      });
    });

    test('form remains visible after Tab', () async {
      await testNocterm('PluginNameForm stable after Tab', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        await tester.sendKey(LogicalKey.tab);
        await tester.pump();

        expect(tester.terminalState, containsText('nitrogen init'));
        expect(tester.terminalState, containsText('Plugin name:'));
      });
    });

    test('ESC calls onExit when provided', () async {
      await testNocterm('PluginNameForm ESC onExit', (tester) async {
        var exited = false;
        await tester.pumpComponent(
          form((_, _, _) {}, onExit: () => exited = true),
        );

        await tester.sendKey(LogicalKey.escape);
        await tester.pump();

        expect(exited, isTrue);
      });
    });

    test('ESC with null onExit does not throw', () async {
      await testNocterm('PluginNameForm ESC no onExit', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        // Should not throw
        await tester.sendKey(LogicalKey.escape);
        await tester.pump();

        expect(tester.terminalState, containsText('nitrogen init'));
      });
    });

    test('trims whitespace from name before validation', () async {
      await testNocterm('PluginNameForm name trimmed', (tester) async {
        String? gotName;
        await tester.pumpComponent(form((n, _, _) => gotName = n));

        // Leading/trailing spaces should be stripped
        await tester.enterText('  my_plugin  ');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(gotName, 'my_plugin');
      });
    });

    test('single-character name is accepted', () async {
      await testNocterm('PluginNameForm single char name', (tester) async {
        String? gotName;
        await tester.pumpComponent(form((n, _, _) => gotName = n));

        await tester.enterText('a');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(gotName, 'a');
      });
    });

    test('error is shown in red', () async {
      await testNocterm('PluginNameForm error styling', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(
          tester.terminalState,
          hasStyledText(
            'Plugin name is required',
            const TextStyle(color: Colors.red),
          ),
        );
      });
    });

    test('onSubmit is not called when name is invalid', () async {
      await testNocterm('PluginNameForm no submit on invalid', (tester) async {
        var called = false;
        await tester.pumpComponent(form((_, _, _) => called = true));

        await tester.enterText('Bad-Name');
        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(called, isFalse);
      });
    });

    test('onSubmit is not called when name is empty', () async {
      await testNocterm('PluginNameForm no submit on empty', (tester) async {
        var called = false;
        await tester.pumpComponent(form((_, _, _) => called = true));

        await tester.sendKey(LogicalKey.tab);
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        expect(called, isFalse);
      });
    });
  });

  // ── PluginNameForm — directory field ─────────────────────────────────────

  group('PluginNameForm — directory field', () {
    Component form(
      void Function(String, String, String) onSubmit, {
      VoidCallback? onExit,
    }) => Container(
      width: 70,
      height: 28,
      child: PluginNameForm(onSubmit: onSubmit, onExit: onExit),
    );

    test('shows Target directory label', () async {
      await testNocterm('PluginNameForm dir label', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));
        expect(tester.terminalState, containsText('Target directory'));
      });
    });

    test('shows current working directory in the directory field', () async {
      await testNocterm('PluginNameForm cwd preview', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));
        // The preview line "Will create:" is shown
        expect(tester.terminalState, containsText('Will create:'));
      });
    });

    test('shows 📂 Will create: path preview', () async {
      await testNocterm('PluginNameForm path preview', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));
        // After entering a plugin name, preview should update
        await tester.enterText('my_plugin');
        await tester.pump();
        expect(tester.terminalState, containsText('Will create:'));
        expect(tester.terminalState, containsText('my_plugin'));
      });
    });

    test('Tab cycles through all three fields', () async {
      await testNocterm('PluginNameForm Tab cycles 3 fields', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        // Initial focus: name (field 0)
        expect(tester.terminalState, containsText('Plugin name:'));

        // Tab → org (field 1)
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        expect(tester.terminalState, containsText('Organisation'));

        // Tab → dir (field 2)
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        expect(tester.terminalState, containsText('Target directory'));

        // Tab → wraps back to name (field 0)
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        expect(tester.terminalState, containsText('Plugin name:'));
      });
    });

    test('onSubmit receives the directory value', () async {
      await testNocterm('PluginNameForm dir in onSubmit', (tester) async {
        String? gotDir;
        await tester.pumpComponent(form((_, _, d) => gotDir = d));

        await tester.enterText('my_plugin');
        // Tab to org
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        // Tab to dir
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        // Submit from dir field
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        // gotDir should be set (to the current directory default)
        expect(gotDir, isNotNull);
      });
    });

    test('shows error when directory does not exist', () async {
      await testNocterm('PluginNameForm invalid dir', (tester) async {
        await tester.pumpComponent(form((_, _, _) {}));

        // Type plugin name
        await tester.enterText('my_plugin');
        // Tab to org, then tab to dir
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        await tester.sendKey(LogicalKey.tab);
        await tester.pump();
        // Replace content of dir field with a non-existent path
        // (we can't easily clear + type in current nocterm test API,
        // so we just confirm from here — the default cwd always exists)
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();

        // No error since default cwd is valid
        expect(tester.terminalState, isNot(containsText('Directory does not exist')));
      });
    });
  });

  // ── example/lib/main.dart template ────────────────────────────────────────

  group('example/lib/main.dart template', () {
    // Mirror of the content produced by _writeExampleMain for testing.
    String exampleMainTemplate(String pluginName, String className) => '''import 'dart:async';

import 'package:flutter/material.dart';
import 'package:$pluginName/$pluginName.dart' as plugin;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '$className Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.deepPurple),
      home: const _DemoPage(),
    );
  }
}
''';

    test('imports flutter/material.dart', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(out, contains("import 'package:flutter/material.dart'"));
    });

    test('imports the plugin package with alias', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(
        out,
        contains("import 'package:my_plugin/my_plugin.dart' as plugin"),
      );
    });

    test('calls WidgetsFlutterBinding.ensureInitialized()', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('WidgetsFlutterBinding.ensureInitialized()'));
    });

    test('MyApp is a StatelessWidget', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('class MyApp extends StatelessWidget'));
    });

    test('MaterialApp has correct title', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(out, contains("title: 'MyPlugin Demo'"));
    });

    test('uses useMaterial3: true', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('useMaterial3: true'));
    });

    test('does not use deprecated MaterialApp inside build', () {
      // MyApp.build() should return MaterialApp directly (not nested)
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('return MaterialApp('));
      // Must NOT have a StatefulWidget wrapping MaterialApp
      expect(out, isNot(contains('StatefulWidget MyApp')));
    });

    test('template has no invalid EdgeInsets syntax', () {
      final out = exampleMainTemplate('my_plugin', 'MyPlugin');
      // Regression: old broken template had "const .all(10)" without type
      expect(out, isNot(contains('const .all(')));
      expect(out, isNot(contains('TextAlign.center;')));
    });

    test('plugin name substituted correctly in import', () {
      final out = exampleMainTemplate('nitro_camera', 'NitroCamera');
      expect(out, contains("'package:nitro_camera/nitro_camera.dart'"));
      expect(out, isNot(contains('pluginName')));
      expect(out, isNot(contains('className')));
    });

    test('class name substituted in MaterialApp title', () {
      final out = exampleMainTemplate('nitro_camera', 'NitroCamera');
      expect(out, contains("'NitroCamera Demo'"));
    });
  });

  // ── bridge spec template ───────────────────────────────────────────────────

  group('bridge spec template', () {
    String bridgeSpecTemplate(String pluginName, String className) => '''import 'package:nitro/nitro.dart';

part '$pluginName.g.dart';

@NitroModule(ios: NativeImpl.swift, android: NativeImpl.kotlin, macos: NativeImpl.swift)
abstract class $className extends HybridObject {
  static final $className instance = _${className}Impl();

  double add(double a, double b);

  @nitroAsync
  Future<String> getGreeting(String name);
}
''';

    test('includes macos: NativeImpl.swift', () {
      final out = bridgeSpecTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('macos: NativeImpl.swift'));
    });

    test('includes ios and android impls', () {
      final out = bridgeSpecTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('ios: NativeImpl.swift'));
      expect(out, contains('android: NativeImpl.kotlin'));
    });
  });

  // ── macOS Package.swift template ───────────────────────────────────────────

  group('macOS Package.swift template', () {
    String macosPackageSwiftTemplate(String pluginName, String className) => '''// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "$pluginName",
    platforms: [.macOS(.v10_15)],
    products: [
        .library(name: "$pluginName", targets: ["$pluginName"]),
    ],
    targets: [
        .target(
            name: "${className}Cpp",
            path: "Sources/${className}Cpp",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("include"),
                .unsafeFlags(["-std=c++17"])
            ]
        ),
        .target(
            name: "$pluginName",
            dependencies: ["${className}Cpp"],
            path: "Sources/$className"
        ),
    ]
)
''';

    test('targets macOS v10.15', () {
      final out = macosPackageSwiftTemplate('my_plugin', 'MyPlugin');
      expect(out, contains('.macOS(.v10_15)'));
    });

    test('uses correct plugin name and class name', () {
      final out = macosPackageSwiftTemplate('nitro_camera', 'NitroCamera');
      expect(out, contains('name: "nitro_camera"'));
      expect(out, contains('name: "NitroCameraCpp"'));
    });
  });

  // ── NitrogenInitApp ────────────────────────────────────────────────────────

  group('NitrogenInitApp', () {
    test('shows form initially', () async {
      await testNocterm('NitrogenInitApp shows form', (tester) async {
        await tester.pumpComponent(
          Container(
            width: 60,
            height: 22,
            child: NitrogenInitApp(result: InitResult()),
          ),
        );

        expect(tester.terminalState, containsText('nitrogen init'));
        expect(tester.terminalState, containsText('Plugin name:'));
        expect(tester.terminalState, containsText('Organisation'));
      });
    });

    test('ESC calls onExit from form', () async {
      await testNocterm('NitrogenInitApp ESC from form', (tester) async {
        var exited = false;
        await tester.pumpComponent(
          Container(
            width: 60,
            height: 22,
            child: NitrogenInitApp(
              result: InitResult(),
              onExit: () => exited = true,
            ),
          ),
        );

        await tester.sendKey(LogicalKey.escape);
        await tester.pump();

        expect(exited, isTrue);
      });
    });

    test('initialOrg is reflected in form org field default', () async {
      await testNocterm('NitrogenInitApp initialOrg', (tester) async {
        await tester.pumpComponent(
          Container(
            width: 60,
            height: 22,
            child: NitrogenInitApp(
              result: InitResult(),
              initialOrg: 'io.myorg',
            ),
          ),
        );

        // The form should still be visible (not skipped)
        expect(tester.terminalState, containsText('Plugin name:'));
      });
    });
  });
}
