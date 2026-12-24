import '../../../bridge_spec.dart';
import '../../code_writer.dart';
import '../../enum_generator.dart';
import '../../generator_metadata.dart';
import '../../record_generator.dart';
import '../../struct_generator.dart';
import 'package:nitro_annotations/nitro_annotations.dart' show CppImpl, SwiftImpl;
import 'emitters/swift_function_emitter.dart';
import 'emitters/swift_map_emitter.dart';
import 'emitters/swift_property_emitter.dart';
import 'emitters/swift_stream_emitter.dart';
import 'emitters/swift_type_mapper.dart';
import 'emitters/swift_type_mapper_extended.dart';
import 'emitters/swift_variant_emitter.dart';

part 'emitters/swift_protocol_registry_emitter.dart';
part 'emitters/swift_map_typed_data_emitter.dart';
part 'emitters/swift_cpp_module_generator.dart';

class SwiftGenerator {
  static String generate(BridgeSpec spec) {
    if (spec.isTypeOnly) return _generateTypeOnly(spec);
    // One Swift file serves iOS and macOS, so a module that is Swift on macOS alone still needs it.
    if (spec.iosImpl == null && spec.macosImpl is! SwiftImpl) {
      return '${generatedFileHeader('//', sourceUri: spec.sourceUri, sourceHash: spec.sourceHash)}\n'
          '// iOS not targeted — no Swift bridge generated.\n';
    }

    // For NativeImpl.cpp (CppImpl) modules, the C++ .mm shim calls the
    // native C functions directly (e.g. benchmark_cpp_add). It does NOT
    // use @_cdecl Swift stubs. Emitting @_cdecl stubs here would cause
    // duplicate-symbol linker errors when both a Swift and a C++ module
    // are compiled into the same target — they share the same symbol names.
    //
    // Shared types (structs, NitroRecordWriter, NitroRecordReader) are
    // declared by the Swift module's .bridge.g.swift, which is compiled
    // in the same module. Do NOT redeclare them here.
    // One Swift file serves iOS AND macOS. A module that is C++ on one Apple
    // platform and Swift on the other needs the @_cdecl stubs on the Swift
    // platform only — the C++ bridge calls them there (TARGET_OS_* dispatch).
    final iosCpp = spec.iosImpl is CppImpl;
    final macosCpp = spec.macosImpl == null ? iosCpp : spec.macosImpl is CppImpl;
    if (iosCpp != macosCpp) {
      // Declarations (protocol, registry, types) stay on both OSes — impl
      // classes keep compiling everywhere — and only the @_cdecl call stubs,
      // which the C++ bridge would otherwise duplicate, are limited to the OS
      // whose implementation is Swift.
      return _guardCdeclStubs(_generateSwiftBridge(spec), iosCpp ? 'macOS' : 'iOS');
    }
    return iosCpp ? _generateCppModuleBridge(spec) : _generateSwiftBridge(spec);
  }

  /// Wraps every top-level `@_cdecl` function of [swift] in `#if os([os])`.
  static String _guardCdeclStubs(String swift, String os) {
    final lines = swift.split('\n');
    final out = <String>[];
    var i = 0;
    while (i < lines.length) {
      if (!lines[i].startsWith('@_cdecl(')) {
        out.add(lines[i++]);
        continue;
      }
      out.add('#if os($os)');
      var depth = 0;
      var seenOpen = false;
      while (i < lines.length) {
        out.add(lines[i]);
        for (final ch in lines[i].codeUnits) {
          if (ch == 0x7B) {
            depth++;
            seenOpen = true;
          } else if (ch == 0x7D) {
            depth--;
          }
        }
        i++;
        if (seenOpen && depth <= 0) break;
      }
      out.add('#endif');
    }
    return out.join('\n');
  }

  /// The @_cdecl bridge for a Swift-implemented module.
  static String _generateSwiftBridge(BridgeSpec spec) {
    final writer = CodeWriter();
    final mapper = SwiftTypeMapperExtended(spec);
    writer.raw(generatedFileHeader('//', sourceUri: spec.sourceUri, sourceHash: spec.sourceHash));
    writer.line('import Foundation');
    writer.line('import Combine');
    if (spec.entryPoints.isNotEmpty) {
      writer.line('#if os(iOS)');
      writer.line('import Flutter');
      writer.line('#endif');
    }
    // @nitroNativeAsync stubs and bridge-dispatched @nitroAsync stubs use
    // Dart_CObject / Dart_PostCObject_DL, which are
    // C types from dart_api.h — exposed by the module's own SPM C++ target
    // (issue #15: `nitrogen link` creates one `<Module>Cpp` target per module).
    // The canImport guard keeps this same file compiling under CocoaPods,
    // where no such Swift module exists and the types arrive through the
    // pod's umbrella header instead.
    final hasNativeAsync = spec.functions.any((f) => f.isNativeAsync || (f.isAsync && spec.dispatchesAsync(f))) || spec.entryPoints.isNotEmpty;
    if (hasNativeAsync) {
      writer.line('#if canImport(${spec.dartClassName}Cpp)');
      writer.line('import ${spec.dartClassName}Cpp');
      writer.line('#endif');
    }
    writer.blankLine();
    // @mainThread sync dispatch helper (issue #19). fileprivate: each bridge
    // file that needs it carries its own copy — no cross-file collision, no
    // dedup pass involvement.
    if (spec.functions.any((f) => f.mainThread && !f.isAsync && !f.isNativeAsync) || spec.properties.any((p) => p.getMainThread || p.setMainThread)) {
      writer.line('/// Runs body on the main thread. Re-entrancy safe: executes inline');
      writer.line('/// when the caller is already the main thread (no self-deadlock).');
      writer.line('fileprivate func _nitroMainSync<T>(_ body: () -> T) -> T {');
      writer.line('    if Thread.isMainThread { return body() }');
      writer.line('    return DispatchQueue.main.sync(execute: body)');
      writer.line('}');
      writer.blankLine();
    }
    _emitSwiftStringHelpers(writer);
    _emitSwiftDateHelpers(writer);
    _emitSwiftCallbackFailure(writer, spec);
    _emitSwiftEncodableProtocol(writer);

    final swiftEnums = EnumGenerator.generateSwift(spec);
    if (swiftEnums.isNotEmpty) writer.raw(swiftEnums);

    final swiftStructs = StructGenerator.generateSwift(spec);
    if (swiftStructs.isNotEmpty) writer.raw(swiftStructs);

    final swiftRecords = RecordGenerator.generateSwift(spec);
    if (swiftRecords.isNotEmpty) writer.raw(swiftRecords);

    // Emit @NitroVariant type declarations in the bridge file (same as type-only).
    if (spec.localVariants.isNotEmpty) {
      final varWriter = CodeWriter();
      for (final variant in spec.localVariants) {
        SwiftVariantEmitter.emit(varWriter, variant, mapper);
      }
      writer.raw(varWriter.toString());
    }

    _emitSwiftMapHelpers(writer, spec);
    _emitSwiftAnyMapHelpers(writer, spec);
    _emitSwiftTypedDataHelpers(writer, spec);
    // Emit @NitroResult helper functions when any function uses @NitroResult.
    if (spec.functions.any((f) => f.isResult)) {
      _emitSwiftResultHelpers(writer);
    }
    _emitSwiftProtocol(writer, spec, mapper);
    _emitSwiftRegistry(writer, spec);
    _emitSwiftBackgroundHost(writer, spec);
    // ── @_cdecl C bridge stubs ─────────────────────────────────────────────
    // These are exported as plain C symbols and called by the generated .cpp
    // shim via `extern "C"` declarations. @objc is NOT used because Swift
    // structs and Swift-only protocols cannot cross the ObjC boundary.
    writer.line(
      '// MARK: - C bridge stubs — exported as C symbols called by the generated .cpp shim',
    );
    writer.blankLine();

    // Delegate to per-concern emitters (extracted from the original monolith).
    for (final func in spec.functions) {
      SwiftFunctionEmitter.emit(writer, func, spec, mapper);
    }
    for (final prop in spec.properties) {
      SwiftPropertyEmitter.emit(writer, prop, spec, mapper);
    }
    for (final stream in spec.streams) {
      SwiftStreamEmitter.emit(writer, stream, spec, mapper);
    }

    return spec.renderGetterCalls(writer.toString());
  }

  /// Emits Swift helper functions for @NitroResult encoding.
  ///
  /// Wire format: [1B tag: 0=ok, 1=err][record-codec block]. Every payload,
  /// a scalar included, is a NitroRecordWriter block, so Dart always reads
  /// `RecordReader.fromNative(res + 1)`.
  static void _emitSwiftResultHelpers(CodeWriter writer) {
    writer.line('// MARK: - @NitroResult encoding helpers');
    writer.blankLine();
    // The block's length is its 4-byte prefix. (It was read as `payload.pointee`,
    // one byte: a payload of 256 bytes or more was copied short and Dart read
    // past the end of the allocation.) The block is consumed: it used to leak.
    writer.line('/// `[1B tag]` followed by [block], a `[4B length][bytes]` block from');
    writer.line('/// `NitroRecordWriter.toNative()`, which this takes over and frees. Dart frees');
    writer.line('/// the result with `free`, so it is `malloc`ed.');
    writer.line('private func _nitroWriteResultTag(_ tag: UInt8, _ block: UnsafeMutablePointer<UInt8>?) -> UnsafeMutablePointer<UInt8>? {');
    writer.line('    var length: Int32 = 0');
    writer.line('    if let block = block { memcpy(&length, block, 4) }');
    writer.line('    let blockLen = 4 + Int(Int32(littleEndian: length))');
    writer.line('    guard let buf = malloc(1 + blockLen)?.assumingMemoryBound(to: UInt8.self) else { free(block); return nil }');
    writer.line('    buf[0] = tag');
    writer.line('    if let block = block { memcpy(buf + 1, block, blockLen); free(block) } else { memset(buf + 1, 0, 4) }');
    writer.line('    return buf');
    writer.line('}');
    writer.blankLine();
    writer.line('private func _nitroEncodeResult(_ tag: UInt8, _ write: (NitroRecordWriter) -> Void) -> UnsafeMutablePointer<UInt8>? {');
    writer.line('    let w = NitroRecordWriter()');
    writer.line('    write(w)');
    writer.line('    return _nitroWriteResultTag(tag, w.toNative())');
    writer.line('}');
    writer.blankLine();
    writer.line('private func _nitroEncodeResultInt64(_ v: Int64) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResult(0) { \$0.writeInt(v) } }');
    writer.line('// Overload for plain Int (non-nullable) convenience');
    writer.line('private func _nitroEncodeResultInt64(_ v: Int) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResultInt64(Int64(v)) }');
    writer.line('private func _nitroEncodeResultFloat64(_ v: Double) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResult(0) { \$0.writeDouble(v) } }');
    writer.line('private func _nitroEncodeResultBool(_ v: Bool) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResult(0) { \$0.writeBool(v) } }');
    writer.line('private func _nitroEncodeResultString(_ v: String) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResult(0) { \$0.writeString(v) } }');
    writer.line('// A @HybridRecord, a @NitroVariant, or the one-field wrapper of any other value.');
    writer.line('private func _nitroEncodeResultRecord<T: NitroEncodable>(_ v: T) -> UnsafeMutablePointer<UInt8>? { return _nitroWriteResultTag(0, v.toNative()) }');
    writer.line('private func _nitroEncodeResultError(_ message: String) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResult(1) { \$0.writeString(message) } }');
    writer.line('private func _nitroEncodeResultError(_ error: Error) -> UnsafeMutablePointer<UInt8>? { return _nitroEncodeResultError(error.localizedDescription) }');
    writer.blankLine();
  }

  /// What a value-returning callback does when Dart handed back nothing — the
  /// Dart closure threw, so the pointer is null (or the enum's raw value is the
  /// exceptional 0). An NSException unwinds to the `@try` around every stub, and
  /// the call that invoked the callback fails with it, as it does on Kotlin and
  /// C++. A force-unwrap here was a trap.
  static void _emitSwiftCallbackFailure(CodeWriter writer, BridgeSpec spec) {
    final needed = spec.functions.any(
      (f) => f.params.any((p) {
        final ret = bareTypeName(p.type.functionReturnType ?? 'void');
        return p.type.isFunction && (spec.callbackReturnsBlock(ret) || spec.isEnumName(ret));
      }),
    );
    if (!needed) return;
    writer.line('private func _nitroCallbackReturnedNothing(_ name: String) -> Never {');
    writer.line('    NSException(name: NSExceptionName("NitroCallbackError"), reason: "\\(name): the Dart callback threw and returned no value", userInfo: nil).raise()');
    writer.line('    fatalError("unreachable")');
    writer.line('}');
    writer.blankLine();
  }

  // Byte-exact C↔Swift string helpers. Foundation's String(cString:) and
  // strdup() bridge through NSString which strips leading U+FEFF (BOM/ZWNBSP).
  // These helpers use Swift's native UTF-8 decoder/encoder to preserve all bytes.
  /// Canonical epoch-microsecond conversion for Swift `Date`.
  ///
  /// `Date` stores IEEE-754 double seconds, so consecutive microseconds are
  /// exactly distinct only within roughly ±2^32 seconds of 1970 (about
  /// 1834–2106). Outside that range the value is deterministically rounded to
  /// the nearest representable instant; the conversion also clamps to the
  /// int64 wire range so extreme dates never trap.
  static void _emitSwiftDateHelpers(CodeWriter writer) {
    writer.line('@inline(__always)');
    writer.line('private func _nitroDateToMicros(_ d: Date) -> Int64 {');
    writer.line('    let us = (d.timeIntervalSince1970 * 1_000_000).rounded()');
    writer.line('    if us >= 9223372036854775807.0 { return 9223372036854775807 }');
    writer.line('    if us <= -9223372036854775807.0 { return -9223372036854775807 }');
    writer.line('    return Int64(us)');
    writer.line('}');
    writer.blankLine();
    writer.line('@inline(__always)');
    writer.line('private func _nitroDateFromMicros(_ us: Int64) -> Date {');
    writer.line('    Date(timeIntervalSince1970: Double(us) / 1_000_000.0)');
    writer.line('}');
    writer.blankLine();
  }

  static void _emitSwiftStringHelpers(CodeWriter writer) {
    writer.line('@inline(__always)');
    writer.line('private func _nitroStringFromCString(_ ptr: UnsafePointer<CChar>?) -> String {');
    writer.line('    guard let ptr = ptr else { return "" }');
    writer.line('    let len = Int(strlen(ptr))');
    writer.line('    return String(decoding: UnsafeBufferPointer(start: UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self), count: len), as: UTF8.self)');
    writer.line('}');
    writer.blankLine();
    // Use Optional.map{} rather than guard/return-nil so the function body
    // does not contain a bare `return nil` — generated tests assert that
    // void-return stubs have no `return nil` in the bridge file.
    writer.line('@inline(__always)');
    writer.line('private func _nitroStringOptFromCString(_ ptr: UnsafePointer<CChar>?) -> String? {');
    writer.line('    ptr.map { p in');
    writer.line('        let len = Int(strlen(p))');
    writer.line('        return String(decoding: UnsafeBufferPointer(start: UnsafeRawPointer(p).assumingMemoryBound(to: UInt8.self), count: len), as: UTF8.self)');
    writer.line('    }');
    writer.line('}');
    writer.blankLine();
    writer.line('@inline(__always)');
    writer.line('private func _nitroStringToCString(_ s: String) -> UnsafeMutablePointer<CChar> {');
    writer.line('    let utf8 = Array(s.utf8)');
    writer.line('    let ptr = UnsafeMutablePointer<CChar>.allocate(capacity: utf8.count + 1)');
    writer.line('    utf8.withUnsafeBytes { UnsafeMutableRawPointer(ptr).copyMemory(from: \$0.baseAddress!, byteCount: utf8.count) }');
    writer.line('    ptr[utf8.count] = 0');
    writer.line('    return ptr');
    writer.line('}');
    writer.blankLine();
  }

  static void _emitSwiftEncodableProtocol(CodeWriter writer) {
    writer.line('public protocol NitroEncodable {');
    writer.line('    func toNative() -> UnsafeMutablePointer<UInt8>?');
    writer.line('}');
    writer.blankLine();
  }

  /// Emits only enum/struct/record declarations — no protocol, registry, or @_cdecl stubs.
  static String _generateTypeOnly(BridgeSpec spec) {
    final nodes = <CodeNode>[
      CodeSnippet(generatedFileHeader('//', sourceUri: spec.sourceUri, sourceHash: spec.sourceHash)),
      const CodeLine('import Foundation'),
      const BlankLine(),
    ];
    final protocolWriter = CodeWriter();
    _emitSwiftEncodableProtocol(protocolWriter);
    _emitSwiftDateHelpers(protocolWriter);
    nodes.add(CodeSnippet(protocolWriter.toString()));

    final swiftEnums = EnumGenerator.generateSwift(spec);
    if (swiftEnums.isNotEmpty) nodes.add(CodeSnippet(swiftEnums));

    final swiftStructs = StructGenerator.generateSwift(spec);
    if (swiftStructs.isNotEmpty) nodes.add(CodeSnippet(swiftStructs));

    final mapHelpers = CodeWriter();
    _emitSwiftMapHelpers(mapHelpers, spec);
    _emitSwiftAnyMapHelpers(mapHelpers, spec);
    if (mapHelpers.toString().trim().isNotEmpty) nodes.add(CodeSnippet(mapHelpers.toString()));

    final swiftRecords = RecordGenerator.generateSwift(spec);
    if (swiftRecords.isNotEmpty) nodes.add(CodeSnippet(swiftRecords));

    if (spec.localVariants.isNotEmpty) {
      final mapper = SwiftTypeMapperExtended(spec);
      final varWriter = CodeWriter();
      for (final variant in spec.localVariants) {
        SwiftVariantEmitter.emit(varWriter, variant, mapper);
      }
      nodes.add(CodeSnippet(varWriter.toString()));
    }

    return CodeFile(nodes).render();
  }
}

/// `@NitroEntryPoint` host on iOS: `@_cdecl` hooks the C bridge registers at
/// load. Starts a headless FlutterEngine at the entry wrapper in the spec
/// library; the job result travels back through the C job table.
void _emitSwiftBackgroundHost(CodeWriter writer, BridgeSpec spec) {
  if (spec.entryPoints.isEmpty) return;
  final ns = spec.namespace;
  final lib = spec.lib.replaceAll('-', '_');
  writer.blankLine();
  writer.line('#if os(iOS)');
  writer.line('// ── @NitroEntryPoint: headless engines started by the C bridge ─────────────');
  writer.line('// All state below is touched on the main queue only.');
  writer.line('private var _nitroBgEngines: [Int64: FlutterEngine] = [:]');
  writer.line('private var _nitroBgCallbacks: [Int64: (Int64, String?) -> Void] = [:]');
  writer.line('private var _nitroBgFinished: [Int64: String?] = [:]');
  writer.line('// One group per library: spawned engines share the VM, snapshot and GPU/font');
  writer.line('// context, so N concurrent jobs cost N isolates rather than N cold engines.');
  writer.line('private let _nitroBgGroup = FlutterEngineGroup(name: "nitro_bg_$lib", project: nil)');
  writer.blankLine();
  writer.line('@_cdecl("_${ns}_bg_start")');
  writer.line('public func _${ns}_bg_start(_ entry: UnsafePointer<CChar>, _ jobId: Int64) -> Int32 {');
  writer.line('    let name = String(cString: entry)');
  writer.line('    DispatchQueue.main.async {');
  writer.line('        let options = FlutterEngineGroupOptions()');
  writer.line('        options.entrypoint = "nitroEntry_\\(name)"');
  writer.line('        options.libraryURI = "${spec.entryPointLibraryUri}"');
  writer.line('        // The engine takes exactly this job (see NitroBackground.jobIdOf).');
  writer.line('        options.entrypointArgs = [String(jobId)]');
  writer.line('        // FlutterEngineGroup cannot report a start failure; a wrong entrypoint');
  writer.line('        // or library URI is logged by Flutter and the job never completes.');
  writer.line('        _nitroBgEngines[jobId] = _nitroBgGroup.makeEngine(with: options)');
  writer.line('    }');
  writer.line('    return 1');
  writer.line('}');
  writer.blankLine();
  writer.line('/// The job finished (result posted, or failed with `error`): tear the engine');
  writer.line('/// down and notify a native completion callback, if any.');
  writer.line('@_cdecl("_${ns}_bg_done")');
  writer.line('public func _${ns}_bg_done(_ jobId: Int64, _ error: UnsafePointer<CChar>?) {');
  writer.line('    let message = error.map { String(cString: \$0) }');
  writer.line('    if let message = message { NSLog("Nitro: background job %lld failed: %@", jobId, message) }');
  writer.line('    DispatchQueue.main.async {');
  writer.line('        _nitroBgEngines.removeValue(forKey: jobId)?.destroyContext()');
  writer.line('        if let callback = _nitroBgCallbacks.removeValue(forKey: jobId) {');
  writer.line('            callback(jobId, message)');
  writer.line('        } else {');
  writer.line('            if _nitroBgFinished.count > 256 { _nitroBgFinished.removeAll() }');
  writer.line('            _nitroBgFinished[jobId] = message');
  writer.line('        }');
  writer.line('    }');
  writer.line('}');
  writer.blankLine();
  writer.line('// Bound by symbol, not header: the C export is reachable under both the');
  writer.line('// SwiftPM and CocoaPods layouts without depending on module visibility.');
  writer.line('@_silgen_name("${lib}_bg_run_string")');
  writer.line('private func _nitroBgRunStringC(_ entry: UnsafePointer<CChar>, _ text: UnsafePointer<CChar>) -> Int64');
  writer.blankLine();
  writer.line('/// Native-initiated background jobs — a BGTask, a push handler, a URL launch —');
  writer.line('/// with no Flutter UI required. The entry must take a single String; whatever');
  writer.line('/// it persists is the result.');
  writer.line('public enum ${spec.dartClassName}Background {');
  writer.line('    /// Returns the job id, or -1 if no engine could be started. `onDone` runs on');
  writer.line('    /// the main queue once the job finished: `error` is nil on success, else the');
  writer.line('    /// thrown error\'s text (also logged).');
  writer.line('    @discardableResult');
  writer.line('    public static func run(entry: String, text: String, onDone: ((Int64, String?) -> Void)? = nil) -> Int64 {');
  writer.line('        let id = entry.withCString { e in text.withCString { t in _nitroBgRunStringC(e, t) } }');
  writer.line('        guard id >= 0, let onDone = onDone else { return id }');
  writer.line('        DispatchQueue.main.async {');
  writer.line('            // The job may already have finished (fast entry): deliver now.');
  writer.line('            if let early = _nitroBgFinished.removeValue(forKey: id) {');
  writer.line('                onDone(id, early)');
  writer.line('            } else {');
  writer.line('                _nitroBgCallbacks[id] = onDone');
  writer.line('            }');
  writer.line('        }');
  writer.line('        return id');
  writer.line('    }');
  writer.blankLine();
  writer.line('    /// Async form for BGTaskScheduler handlers: resolves to nil on success or the');
  writer.line('    /// error text; throws nothing.');
  writer.line('    @available(iOS 13.0, *)');
  writer.line('    public static func run(entry: String, text: String) async -> String? {');
  writer.line('        let id = entry.withCString { e in text.withCString { t in _nitroBgRunStringC(e, t) } }');
  writer.line('        if id < 0 { return "no background host: could not start an engine for \\(entry)" }');
  writer.line('        return await withCheckedContinuation { continuation in');
  writer.line('            DispatchQueue.main.async {');
  writer.line('                if let early = _nitroBgFinished.removeValue(forKey: id) {');
  writer.line('                    continuation.resume(returning: early)');
  writer.line('                } else {');
  writer.line('                    _nitroBgCallbacks[id] = { _, error in continuation.resume(returning: error) }');
  writer.line('                }');
  writer.line('            }');
  writer.line('        }');
  writer.line('    }');
  writer.blankLine();
  writer.line('    /// Headless engines currently alive for this library\'s jobs (main queue).');
  writer.line('    public static var activeEngines: Int { _nitroBgEngines.count }');
  writer.line('}');
  writer.line('#endif');
}
