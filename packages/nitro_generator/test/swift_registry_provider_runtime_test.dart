// Compiles the generated Swift bridge with swiftc and runs it: the registry
// must find its implementation by itself when nothing registered one (a host
// that never calls the plugin's `register(with:)`, such as DartNative), and
// must not crash when there is none.
//
// A text test cannot see this. The first version of the lookup walked every
// class in the process and crashed in `swift_dynamicCast` → `___forwarding___`
// on a class that cannot be messaged (`__NSGenericDeallocHandler`); it only
// showed when the code ran.
@TestOn('mac-os')
library;

import 'dart:io';

import 'package:nitro_generator/src/generators/languages/swift/swift_generator.dart';
import 'package:test/test.dart';

import 'test_utils.dart';

void main() {
  final hasSwiftc = Process.runSync('which', ['swiftc']).exitCode == 0;

  group('generated Swift registry at run time', () {
    late Directory tmp;

    setUpAll(() {
      tmp = Directory.systemTemp.createTempSync('nitro_swift_registry_');
      File('${tmp.path}/bridge.swift').writeAsStringSync(SwiftGenerator.generate(simpleSpec()));
      // The real `Nitro<Module>Cpp` SwiftPM target supplies these C types; the
      // bridge-dispatched `@nitroAsync` stub calls the posted-object API.
      final include = Directory('${tmp.path}/include')..createSync();
      File('${include.path}/shim.h').writeAsStringSync('''
#include <stdint.h>
#include <stdbool.h>
typedef struct {
  int8_t hasError;
  const char* name;
  const char* message;
  const char* code;
  const char* stackTrace;
} NitroError;
typedef enum {
  Dart_CObject_kNull = 0,
  Dart_CObject_kBool,
  Dart_CObject_kInt32,
  Dart_CObject_kInt64,
  Dart_CObject_kDouble,
  Dart_CObject_kString
} Dart_CObject_Type;
typedef struct _Dart_CObject {
  Dart_CObject_Type type;
  union {
    bool as_bool;
    int32_t as_int32;
    int64_t as_int64;
    double as_double;
    const char* as_string;
  } value;
} Dart_CObject;
bool my_camera_nitro_post(int64_t port, Dart_CObject* obj);
''');
      File('${include.path}/module.modulemap').writeAsStringSync('''
module MyCameraCpp {
    header "shim.h"
    export *
}
''');
      File('${tmp.path}/poststub.swift').writeAsStringSync(r'''
@_cdecl("my_camera_nitro_post")
public func myCameraNitroPost(_ port: Int64, _ obj: UnsafeMutableRawPointer?) -> Bool { true }
''');
    });
    tearDownAll(() => tmp.deleteSync(recursive: true));

    /// Builds the bridge with [mainSwift] as the program and runs it.
    ProcessResult run(String name, String mainSwift) {
      final dir = Directory('${tmp.path}/$name')..createSync();
      File('${dir.path}/main.swift').writeAsStringSync(mainSwift);
      final build = Process.runSync('swiftc', [
        '${tmp.path}/bridge.swift',
        '${tmp.path}/poststub.swift',
        '${dir.path}/main.swift',
        '-I',
        '${tmp.path}/include',
        '-o',
        '${dir.path}/probe',
      ]);
      expect(build.exitCode, 0, reason: '${build.stderr}');
      return Process.runSync('${dir.path}/probe', const []);
    }

    // `_my_camera_module_call_add` is the stub the C bridge calls.
    test('a provider class in the image is asked once and registers the implementation', () {
      final result = run('provider', r'''
import Foundation

final class Impl: HybridMyCameraProtocol {
    func add(a: Double, b: Double) -> Double { a + b }
    func getGreeting(name: String) async throws -> String { "hi \(name)" }
}

final class Plugin: NSObject, MyCameraImplementationProvider {
    static var asked = 0
    static func registerMyCameraImplementation() {
        asked += 1
        MyCameraRegistry.register(Impl())
    }
}

print("first=\(_my_camera_module_call_add(2, 3)) second=\(_my_camera_module_call_add(4, 5)) asked=\(Plugin.asked)")
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'first=5.0 second=9.0 asked=1\n');
    });

    test('with no provider the lookup ends without a crash, says so once and the call raises', () {
      // The Obj-C++ shim catches the raise and hands it to Dart; this bare
      // harness has no shim, so the uncaught-exception handler reports it.
      final result = run('none', r'''
import Foundation

NSSetUncaughtExceptionHandler { e in
    print("raised=\(e.name.rawValue) empty=\(MyCameraRegistry.impl == nil) reason=\(e.reason ?? "")")
    exit(0)
}
print("value=\(_my_camera_module_call_add(2, 3))")
''');
      expect(result.exitCode, 0, reason: 'the lookup must not crash: ${result.stderr}');
      expect(result.stdout, startsWith('raised=NotRegistered empty=true reason=MyCamera has no registered implementation.'));
      expect('no implementation is registered'.allMatches(result.stderr as String), hasLength(1));
    });

    test('a factory registered up front is constructed only on first use and cached', () {
      final result = run('lazy_factory', r'''
import Foundation

var constructed = 0

final class Impl: HybridMyCameraProtocol {
    func add(a: Double, b: Double) -> Double { a + b }
    func getGreeting(name: String) async throws -> String { name }
}

final class Plugin: NSObject, MyCameraImplementationProvider {
    static var asked = 0
    static func registerMyCameraImplementation() { asked += 1 }
}

MyCameraRegistry.register(factory: {
    constructed += 1
    return Impl()
})
print("before=\(constructed)")
let first = _my_camera_module_call_add(2, 3)
let second = _my_camera_module_call_add(4, 5)
print("first=\(first) second=\(second) after=\(constructed) asked=\(Plugin.asked)")
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'before=0\nfirst=5.0 second=9.0 after=1 asked=0\n');
    });

    test('a provider-registered factory is resolved on the same first lookup without re-entrant recursion', () {
      final result = run('provider_factory', r'''
import Foundation

var constructed = 0

final class Impl: HybridMyCameraProtocol {
    func add(a: Double, b: Double) -> Double { a + b }
    func getGreeting(name: String) async throws -> String { name }
}

final class Plugin: NSObject, MyCameraImplementationProvider {
    static var asked = 0
    static func registerMyCameraImplementation() {
        asked += 1
        // Re-entrant read during provider discovery must return nil, not block
        // or recursively construct.
        let nestedDuringDiscovery = MyCameraRegistry.impl == nil
        MyCameraRegistry.register(factory: {
            constructed += 1
            return Impl()
        })
        print("nestedDuringDiscovery=\(nestedDuringDiscovery)")
    }
}

let first = _my_camera_module_call_add(2, 3)
let second = _my_camera_module_call_add(4, 5)
print("first=\(first) second=\(second) constructed=\(constructed) asked=\(Plugin.asked)")
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'nestedDuringDiscovery=true\nfirst=5.0 second=9.0 constructed=1 asked=1\n');
    });

    test('a re-entrant read inside a lazy factory returns nil without deadlock', () {
      final result = run('reentrant_factory', r'''
import Foundation

var constructed = 0
var nestedWasNil = false

final class Impl: HybridMyCameraProtocol {
    func add(a: Double, b: Double) -> Double { a + b }
    func getGreeting(name: String) async throws -> String { name }
}

MyCameraRegistry.register(factory: {
    constructed += 1
    nestedWasNil = MyCameraRegistry.impl == nil
    return Impl()
})
let first = _my_camera_module_call_add(2, 3)
let second = _my_camera_module_call_add(4, 5)
print("first=\(first) second=\(second) constructed=\(constructed) nestedWasNil=\(nestedWasNil)")
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'first=5.0 second=9.0 constructed=1 nestedWasNil=true\n');
    });

    test('concurrent first calls construct the lazy factory once', () {
      final result = run('concurrent_factory', r'''
import Foundation

var constructed = 0
let countLock = NSLock()

final class Impl: HybridMyCameraProtocol {
    init() { countLock.lock(); constructed += 1; countLock.unlock() }
    func add(a: Double, b: Double) -> Double { a + b }
    func getGreeting(name: String) async throws -> String { name }
}

MyCameraRegistry.register(factory: { Impl() })

DispatchQueue.concurrentPerform(iterations: 64) { i in
    let value = _my_camera_module_call_add(Double(i), 1.0)
    if value != Double(i) + 1.0 { fatalError("bad value \(value)") }
}
print("constructed=\(constructed) value=\(_my_camera_module_call_add(2, 3))")
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'constructed=1 value=5.0\n');
    });

    test('an implementation registered up front is used and no provider is asked', () {
      final result = run('registered', r'''
import Foundation

final class Impl: HybridMyCameraProtocol {
    func add(a: Double, b: Double) -> Double { a * b }
    func getGreeting(name: String) async throws -> String { name }
}

final class Plugin: NSObject, MyCameraImplementationProvider {
    static var asked = 0
    static func registerMyCameraImplementation() { asked += 1 }
}

MyCameraRegistry.register(Impl())
print("value=\(_my_camera_module_call_add(2, 3)) asked=\(Plugin.asked)")
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'value=6.0 asked=0\n');
    });
  }, skip: hasSwiftc ? false : 'swiftc not on PATH');
}
