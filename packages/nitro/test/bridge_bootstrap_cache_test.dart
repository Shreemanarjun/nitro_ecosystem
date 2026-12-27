// The generated bridge bootstrap (Dart API DL init, ABI and checksum
// verification) is process-wide per opened library. Extra instances of the same
// module must reuse it; failed bootstraps must not poison the cache.
import 'package:nitro/src/nitro_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('ensureBridgeInitialized runs bootstrap once per lib and checksum', () {
    var initCalls = 0;
    var abiCalls = 0;
    var checksumCalls = 0;

    void boot() => NitroRuntime.ensureBridgeInitialized(
      libName: 'cache_test_once',
      expectedChecksum: 'abc123',
      initializeDartApiDl: () {
        initCalls++;
        return 0;
      },
      abiVersion: () {
        abiCalls++;
        return NitroRuntime.expectedAbiVersion;
      },
      actualChecksum: () {
        checksumCalls++;
        return 'abc123';
      },
    );

    expect(NitroRuntime.isBridgeInitialized('cache_test_once', 'abc123'), isFalse);
    boot();
    boot();
    expect([initCalls, abiCalls, checksumCalls], [1, 1, 1]);
    expect(NitroRuntime.isBridgeInitialized('cache_test_once', 'abc123'), isTrue);
  });

  test('different checksum revalidates instead of trusting the lib key', () {
    var checksumCalls = 0;
    NitroRuntime.ensureBridgeInitialized(
      libName: 'cache_test_checksum',
      expectedChecksum: 'old',
      initializeDartApiDl: () => 0,
      abiVersion: () => NitroRuntime.expectedAbiVersion,
      actualChecksum: () {
        checksumCalls++;
        return 'old';
      },
    );
    NitroRuntime.ensureBridgeInitialized(
      libName: 'cache_test_checksum',
      expectedChecksum: 'new',
      initializeDartApiDl: () => 0,
      abiVersion: () => NitroRuntime.expectedAbiVersion,
      actualChecksum: () {
        checksumCalls++;
        return 'new';
      },
    );
    expect(checksumCalls, 2);
  });

  test('failed Dart API DL init is not cached and retries', () {
    var calls = 0;
    void boot() => NitroRuntime.ensureBridgeInitialized(
      libName: 'cache_test_failure',
      expectedChecksum: 'x',
      initializeDartApiDl: () {
        calls++;
        return calls == 1 ? 7 : 0;
      },
      abiVersion: () => NitroRuntime.expectedAbiVersion,
      actualChecksum: () => 'x',
    );
    expect(boot, throwsA(isA<StateError>().having((e) => e.message, 'message', contains('code 7'))));
    expect(NitroRuntime.isBridgeInitialized('cache_test_failure', 'x'), isFalse);
    boot();
    expect(calls, 2);
    expect(NitroRuntime.isBridgeInitialized('cache_test_failure', 'x'), isTrue);
  });

  test('checksum mismatch throws and remains retryable', () {
    var calls = 0;
    void boot() => NitroRuntime.ensureBridgeInitialized(
      libName: 'cache_test_mismatch',
      expectedChecksum: 'expected',
      initializeDartApiDl: () => 0,
      abiVersion: () => NitroRuntime.expectedAbiVersion,
      actualChecksum: () {
        calls++;
        return 'actual';
      },
    );
    expect(boot, throwsA(isA<StateError>().having((e) => e.message, 'message', contains('checksum mismatch'))));
    expect(boot, throwsA(isA<StateError>()));
    expect(calls, 2);
  });
}
