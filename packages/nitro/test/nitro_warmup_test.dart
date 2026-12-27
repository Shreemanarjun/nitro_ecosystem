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

  test('runNow isolates failures and empty schedules are inert', () {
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
}
