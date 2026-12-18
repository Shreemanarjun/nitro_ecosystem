// Informational web-bridge microbenchmarks (unthreaded default build).
// Numbers print to the test output; assertions are sanity-only so timing
// noise can never fail CI. Run under both compilers:
//   flutter pub run test test/benchmark_cpp_web_perf_test.dart -p chrome
//   flutter pub run test test/benchmark_cpp_web_perf_test.dart -p chrome -c dart2wasm
// ignore_for_file: avoid_print — the numbers ARE the output; under `dart test
// -p chrome` print is the only channel the runner forwards (no dart:io, no Flutter).
@TestOn('browser')
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:benchmark/benchmark.dart';
import 'package:nitro/web_bridge.dart' show allocateJsBytes;

void main() {
  late BenchmarkCpp api;

  setUpAll(() async {
    final channel = spawnHybridUri('asset_server.dart');
    final port = ((await channel.stream.first)! as num).toInt();
    await ensureBenchmarkCppReady(
      jsUrl: 'http://localhost:$port/benchmark_cpp.js',
    );
    api = BenchmarkCpp.instance;
  });

  test('microbench', () async {
    // Warm-up.
    for (var i = 0; i < 5000; i++) {
      api.add(i.toDouble(), 1);
    }

    const n1 = 200000;
    var sw = Stopwatch()..start();
    var acc = 0.0;
    for (var i = 0; i < n1; i++) {
      acc += api.add(i.toDouble(), 1);
    }
    sw.stop();
    print(
      'PERF callSync add:        ${(sw.elapsedMicroseconds * 1000 / n1).toStringAsFixed(0)} ns/op ($n1 ops, acc=$acc)',
    );

    const n2 = 20000;
    sw = Stopwatch()..start();
    for (var i = 0; i < n2; i++) {
      api.getGreeting('web');
    }
    sw.stop();
    print(
      'PERF string round-trip:   ${(sw.elapsedMicroseconds / n2).toStringAsFixed(2)} µs/op ($n2 ops)',
    );

    final buf = Uint8List(64 * 1024);
    for (var i = 0; i < buf.length; i++) {
      buf[i] = i & 0xff;
    }
    const n3 = 500;
    sw = Stopwatch()..start();
    for (var i = 0; i < n3; i++) {
      api.hashBuffer(buf, 1);
    }
    sw.stop();
    final mbps = 64 * n3 / 1024 / (sw.elapsedMicroseconds / 1e6);
    print(
      'PERF 64KB buffer hash:    ${(sw.elapsedMicroseconds / n3).toStringAsFixed(1)} µs/op → ${mbps.toStringAsFixed(0)} MB/s in-bound (Dart-allocated)',
    );

    // Same hash over a JS-backed buffer (allocateJsBytes, or any buffer returned
    // from native): `bytes.toJS` is a no-op instead of a ~230 µs conversion
    // under dart2wasm. Assert the result matches the Dart-allocated hash.
    final jsBuf = allocateJsBytes(buf.length)..setAll(0, buf);
    final dartHash = api.hashBuffer(buf, 1);
    expect(api.hashBuffer(jsBuf, 1), dartHash);
    const n3b = 500;
    sw = Stopwatch()..start();
    for (var i = 0; i < n3b; i++) {
      api.hashBuffer(jsBuf, 1);
    }
    sw.stop();
    final jsMbps = 64 * n3b / 1024 / (sw.elapsedMicroseconds / 1e6);
    print(
      'PERF 64KB buffer hash:    ${(sw.elapsedMicroseconds / n3b).toStringAsFixed(1)} µs/op → ${jsMbps.toStringAsFixed(0)} MB/s in-bound (JS-backed)',
    );

    sw = Stopwatch()..start();
    final primes = api.sievePrimes(1000000);
    sw.stop();
    print(
      'PERF sievePrimes(1M):     ${sw.elapsedMilliseconds} ms (found $primes)',
    );

    const n4 = 2000;
    sw = Stopwatch()..start();
    for (var i = 0; i < n4; i++) {
      await api.nativeAsyncEcho(i);
    }
    sw.stop();
    print(
      'PERF nativeAsync latency: ${(sw.elapsedMicroseconds / n4).toStringAsFixed(1)} µs round-trip ($n4 serial)',
    );

    // @nitroAsync must be on the microtask queue, not the browser event queue
    // (Future(...) hit the nested-timer ~4 ms clamp: ~4,700 µs before).
    const n5 = 2000;
    sw = Stopwatch()..start();
    for (var i = 0; i < n5; i++) {
      await api.asyncEcho(i);
    }
    sw.stop();
    print(
      'PERF nitroAsync latency:  ${(sw.elapsedMicroseconds / n5).toStringAsFixed(2)} µs round-trip ($n5 serial)',
    );

    // Same sieve in pure Dart vs C++ through the bridge (native C vs Dart).
    int dartSieve(int limit) {
      final composite = List<bool>.filled(limit, false);
      var count = 0;
      for (var i = 2; i < limit; i++) {
        if (!composite[i]) {
          count++;
          for (var j = i * i; j < limit; j += i) {
            composite[j] = true;
          }
        }
      }
      return count;
    }

    const sieveLimit = 4096;
    expect(dartSieve(sieveLimit), api.sievePrimes(sieveLimit));
    const n6 = 500;
    sw = Stopwatch()..start();
    var s = 0;
    for (var i = 0; i < n6; i++) {
      s += dartSieve(sieveLimit);
    }
    sw.stop();
    print(
      'PERF pure Dart sieve 4096: ${(sw.elapsedMicroseconds / n6).toStringAsFixed(2)} µs/op (count=$s)',
    );
    sw = Stopwatch()..start();
    s = 0;
    for (var i = 0; i < n6; i++) {
      s += api.sievePrimes(sieveLimit);
    }
    sw.stop();
    print(
      'PERF C++ via WASM sieve:   ${(sw.elapsedMicroseconds / n6).toStringAsFixed(2)} µs/op (count=$s)',
    );

    // 64-bit integers are exact on dart2wasm but not dart2js (53-bit doubles).
    if (!identical(1, 1.0)) {
      final workload = Uint8List.fromList(
        List<int>.generate(1024, (i) => (i * 31) & 0xFF),
      );
      int dartHash() {
        const offsetHi = 0xcbf29ce4;
        const offsetLo = 0x84222325;
        var hash = (offsetHi << 32) | offsetLo;
        for (var r = 0; r < 16; r++) {
          for (final b in workload) {
            hash ^= b;
            hash *= 0x100000001b3;
          }
        }
        return hash;
      }

      final dartH = dartHash();
      final cH = api.hashBuffer(workload, 16);
      print('PERF Dart FNV hash:       $dartH vs C++ $cH');
      expect(dartH, cH);
    }

    expect(primes, greaterThan(0));
  });
}
