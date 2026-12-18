# Adding a language backend

Generator backends are registered as **language bundles**. The build runner,
the `nitrogen generate` CLI (target aliases, dry-run, `--check`, build filters)
and output-path routing all read bundle metadata — no core switch or path list
needs editing when a backend is added.

## 1. Write a generator and bundle

Create `packages/nitro_generator/lib/src/generators/languages/<lang>/`:

```dart
// <lang>_generator.dart
class RustGenerator {
  static String generate(BridgeSpec spec) { /* emit bridge source */ }
}

// <lang>_generator_bundle.dart
import '../../native_generator_model.dart';
import '<lang>_generator.dart';

NativeGeneratorBundle rustGeneratorBundle() {
  return NativeGeneratorBundle(
    language: const NativeGeneratorLanguage('rust'),
    directory: 'rust',
    generators: [
      FunctionNativeCodeGenerator(
        const NativeGeneratorTarget('rust'),
        '.bridge.g.rs',                 // output suffix (unique)
        RustGenerator.generate,
        outputTemplate: 'lib/{{dir}}/generated/rust/{{file}}.bridge.g.rs',
        formatOutput: false,            // true only for Dart-format output
        typeOnlyPlaceholder: false,     // placeholder for type-only specs
        editableStarter: false,         // skipped by `generate --check`
      ),
    ],
    aliases: const {
      'rust': [const NativeGeneratorTarget('rust')],
      // Add the platform aliases this bundle contributes to:
      'android': [const NativeGeneratorTarget('rust')],
    },
    commands: const [
      NativeGeneratorCommand(
        name: 'optimize',
        description: 'Apply Rust bridge optimization options.',
        defaultArgs: ['--release'],
      ),
    ],
  );
}
```

`NativeGeneratorTarget` and `NativeGeneratorLanguage` are open value types, so
a backend declares its own constants instead of editing the core enums.

## 2. Register the bundle

Add `rustGeneratorBundle()` to `defaultNativeGeneratorBundles()` in
`packages/nitro_generator/lib/src/generators/native_generator_facade.dart`.
That automatically:

- exposes `targetForOutputPath` / `generatorForOutputPath` routing;
- adds the generator's `outputTemplate` to `buildExtensions` and
  `nitroBuilderExtensions`;
- merges its `aliases` into the CLI `--targets` table;
- makes the CLI list/dry-run/check/build-filter its outputs.

## 3. Wire the blueprint (if it adds a new implementation language)

If the language is a new **native implementation language** (not just another
output for an existing platform):

1. `packages/nitro_annotations/lib/src/annotations.dart` — add the impl
   marker/constant (e.g. `AndroidNativeImpl.rust`) and a case in
   `NativeImpl.fromTypeName`.
2. `packages/nitro_generator/lib/src/extraction/platform_impls.dart` — handle
   any sealed platform marker disambiguation.
3. `packages/nitro_generator/lib/src/validation/platform_rules.dart` — list
   platforms that accept the new impl.
4. `BridgeSpec` / generators — branch on `spec.<platform>Impl is RustImpl`
   where platform code is emitted.
5. `packages/nitro_generator/lib/src/generators/languages/c_bridge` — emit
   the C ABI trampoline the new language calls.
6. `packages/nitrogen_cli/lib/commands/link/` — add build-system wiring for
   the language's platform (CMake/podspec/Gradle are already there for C++,
   Swift, Kotlin and WASM).

## 4. Verify

- Add a facade test like `new language bundles extend outputs, aliases and
  generation without core edits` in `test/native_generator_facade_test.dart`.
- Run `dart test` in `packages/nitro_generator` and `packages/nitrogen_cli`.
- If output templates changed, update `packages/nitro_generator/build.yaml`
  (`build_yaml_drift_test.dart` enforces parity with `nitroBuilderExtensions`).
