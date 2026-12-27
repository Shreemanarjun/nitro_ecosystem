import 'dart:async';

import 'nitro_config.dart';

/// A cancellable deferred warmup run scheduled by [NitroWarmup.schedule].
class NitroWarmupHandle {
  NitroWarmupHandle._();

  Timer? _timer;

  /// True while the scheduled warmup has not started yet.
  bool get isPending => _timer != null;

  /// Cancels a warmup that has not started; a no-op after it began.
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Defers optional module warmup work off the critical first-frame path.
///
/// Nitro modules are lazy by construction: touching `MyModule.instance` on the
/// first call is what opens the library, verifies its checksum and creates its
/// native instance. For a screen whose first tap is latency-sensitive, start
/// that work after the first frame instead of in `main()`:
///
/// ```dart
/// WidgetsBinding.instance.addPostFrameCallback((_) {
///   NitroWarmup.schedule([
///     () => CameraModule.instance,
///     () => ScannerModule.instance,
///   ]);
/// });
/// ```
///
/// Warmups run once, in order, and a failing module logs at verbose level and
/// is skipped — it must never throw into the caller's UI or prevent later
/// warmups. The real first use still runs its normal initialization/error
/// path unchanged.
class NitroWarmup {
  const NitroWarmup._();

  /// Schedules [tasks] on a timer after [delay] (16 ms by default, giving the
  /// first frame room to paint). The timer does not wait for a frame: callers
  /// that need strict post-first-frame ordering must schedule from a post-frame
  /// callback. Tasks run once and synchronous or asynchronous failures are isolated.
  static NitroWarmupHandle schedule(
    Iterable<void Function()> tasks, {
    Duration delay = const Duration(milliseconds: 16),
  }) {
    final handle = NitroWarmupHandle._();
    final list = tasks.toList(growable: false);
    if (list.isEmpty) return handle;
    handle._timer = Timer(delay, () {
      handle._timer = null;
      _run(list);
    });
    return handle;
  }

  /// Runs warmup tasks immediately (still isolating failures), for callers
  /// that already scheduled their own post-frame callback.
  static void runNow(Iterable<void Function()> tasks) => _run(tasks.toList(growable: false));

  static void _run(List<void Function()> tasks) {
    for (final task in tasks) {
      final cfg = NitroConfig.instance;
      if (cfg.effectiveLogLevel != NitroLogLevel.verbose) {
        // Warmup is opportunistic; the real first use reports its own error.
        unawaited(Future.sync(task).then<void>((_) {}, onError: (Object _, StackTrace _) {}));
        continue;
      }
      final sw = Stopwatch()..start();
      unawaited(
        Future.sync(task).then<void>(
          (_) => _safeLog(cfg, 'warmed in ${sw.elapsedMicroseconds} µs'),
          onError: (Object error, StackTrace stack) {
            _safeLog(cfg, 'skipped in ${sw.elapsedMicroseconds} µs: $error', error, stack);
          },
        ),
      );
    }
  }

  static void _safeLog(NitroConfig cfg, String message, [Object? error, StackTrace? stack]) {
    try {
      cfg.logHandler(NitroLogLevel.verbose, 'warmup', message, error, stack);
    } catch (_) {
      // Diagnostic logging must not break warmup isolation.
    }
  }
}
