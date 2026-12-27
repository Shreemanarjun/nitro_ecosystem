import 'dart:async';

import 'package:nitro/nitro.dart';
import 'package:test/test.dart';

void main() {
  test('schedule defers work, runs all tasks once, and isolates failures', () async {
    final ran = <String>[];
    final done = Completer<void>();
    final handle = NitroWarmup.schedule([
      () {
        ran.add('a');
      },
      () => throw StateError('boom'),
      () {
        ran.add('b');
        done.complete();
      },
    ], delay: const Duration(milliseconds: 5));
    expect(ran, isEmpty, reason: 'warmup must not run synchronously before the frame timer');
    expect(handle.isPending, isTrue);
    await done.future.timeout(const Duration(seconds: 2));
    expect(ran, ['a', 'b']);
    expect(handle.isPending, isFalse);
  });

  test('cancelled warmup never runs', () async {
    var ran = false;
    final handle = NitroWarmup.schedule([
      () {
        ran = true;
      },
    ], delay: const Duration(milliseconds: 5));
    handle.cancel();
    expect(handle.isPending, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ran, isFalse);
  });

  test('runNow isolates synchronous failures and empty schedules are inert', () {
    final ran = <int>[];
    NitroWarmup.runNow([
      () => ran.add(1),
      () => throw StateError('ignored'),
      () => ran.add(2),
    ]);
    expect(ran, [1, 2]);
    final empty = NitroWarmup.schedule(const []);
    expect(empty.isPending, isFalse);
  });

  test('async task failures are observed and isolated', () async {
    final ran = <String>[];
    final done = Completer<void>();
    final zoneErrors = <Object>[];
    await runZonedGuarded<Future<void>>(
      () async {
        NitroWarmup.runNow([
          () async {
            await Future<void>.delayed(Duration.zero);
            throw StateError('async boom');
          },
          () {
            ran.add('after');
            done.complete();
          },
        ]);
        await done.future.timeout(const Duration(seconds: 2));
        // Flush the rejected async task's error callback.
        await Future<void>.delayed(Duration.zero);
      },
      (error, stack) => zoneErrors.add(error),
    );
    expect(ran, ['after']);
    expect(zoneErrors, isEmpty);
  });

  test('verbose logging reports success only for successful tasks', () async {
    final cfg = NitroConfig.instance;
    addTearDown(cfg.reset);
    final logs = <String>[];
    cfg
      ..debugMode = true
      ..logHandler = (level, tag, message, [error, stack]) => logs.add(message);

    NitroWarmup.runNow([
      () => throw StateError('task boom'),
      () => Future<void>.value(),
      () async {
        await Future<void>.delayed(Duration.zero);
        throw StateError('async boom');
      },
    ]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(logs.where((m) => m.startsWith('skipped in')).length, 2);
    expect(logs.where((m) => m.startsWith('warmed in')).length, 1);
  });

  test('a throwing log handler cannot escape the isolation boundary', () async {
    final cfg = NitroConfig.instance;
    addTearDown(cfg.reset);
    cfg
      ..debugMode = true
      ..logHandler = (level, tag, message, [error, stack]) => throw StateError('logger boom');
    var after = false;
    NitroWarmup.runNow([
      () => throw StateError('task boom'),
      () {
        after = true;
      },
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(after, isTrue);
  });
}
