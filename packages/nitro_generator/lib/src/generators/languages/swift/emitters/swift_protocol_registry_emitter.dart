part of '../swift_generator.dart';

void _emitSwiftProtocol(CodeWriter writer, BridgeSpec spec, SwiftTypeMapper mapper) {
  // ── Protocol ──────────────────────────────────────────────────────────
  writer.line('/**');
  writer.line(' * Protocol for the ${spec.dartClassName} module.');
  writer.line(' * Conform to this in your Swift source code.');
  writer.line(' * Nitro may call this implementation from any native thread.');
  writer.line(' * Keep mutable state thread-safe or marshal work onto your own queue/actor.');
  writer.line(' */');
  writer.line(
    'public protocol Hybrid${spec.dartClassName}Protocol: AnyObject {',
  );

  for (final func in spec.functions) {
    if (func.lineNumber != null) {
      writer.line('    // source: ${spec.sourceUri.split('/').last}:${func.lineNumber}');
    }
    final retType = mapper.swiftType(func.returnType.name, bridgeType: func.returnType);
    final params = func.params
        .map((p) {
          if (p.type.isFunction) {
            return '${p.name}: @escaping ${mapper.protocolCallbackType(p.type)}';
          }
          return '${p.name}: ${mapper.swiftType(p.type.name, bridgeType: p.type)}';
        })
        .join(', ');
    // @mainThread (issue #19): async requirements are marked @MainActor so
    // conforming impls infer MainActor isolation — their bodies genuinely run
    // on the main thread and every `await` hops there automatically. Sync
    // methods are dispatched via the _nitroMainSync helper instead (an actor
    // annotation here would make the synchronous @_cdecl call site illegal).
    final isolation = func.mainThread && (func.isAsync || func.isNativeAsync) ? '@MainActor ' : '';
    if (func.isGetter) {
      // Property form; effects go on the accessor: `{ get async throws }`.
      final effects = func.isAsync || func.isNativeAsync ? ' async throws' : (func.isResult ? ' throws' : '');
      writer.line('    ${isolation}var ${func.dartName}: $retType { get$effects }');
    } else if (func.isAsync || func.isNativeAsync) {
      writer.line(
        '    ${isolation}func ${func.dartName}($params) async throws -> $retType',
      );
    } else if (func.isResult) {
      writer.line('    func ${func.dartName}($params) throws -> $retType');
    } else {
      writer.line('    func ${func.dartName}($params) -> $retType');
    }
  }

  for (final prop in spec.properties) {
    final swiftType = mapper.swiftType(prop.type.name);
    if (prop.hasSetter) {
      writer.line('    var ${prop.dartName}: $swiftType { get set }');
    } else {
      writer.line('    var ${prop.dartName}: $swiftType { get }');
    }
  }

  for (final stream in spec.streams) {
    final itemType = mapper.swiftType(stream.itemType.name, bridgeType: stream.itemType);
    writer.line(
      '    var ${stream.dartName}: AnyPublisher<$itemType, Never> { get }',
    );
  }

  writer.line('}');
  writer.blankLine();
}

void _emitSwiftRegistry(CodeWriter writer, BridgeSpec spec) {
  final name = spec.dartClassName;
  // ── Provider — lets the registry find the implementation by itself ────
  // Flutter calls the plugin's `register(with:)` before Dart runs. A host
  // that never does (DartNative) leaves the registry empty and every call
  // returned a default value, so the registry asks a provider class on
  // first use.
  writer.line('/// A class that adopts this registers the implementation. The registry asks it');
  writer.line('/// on first use when nothing has registered one: a host that never calls the');
  writer.line("/// plugin's `register(with:)` (DartNative).");
  writer.line('@objc public protocol ${name}ImplementationProvider {');
  writer.line('    static func register${name}Implementation()');
  writer.line('}');
  writer.blankLine();
  writer.line('public class ${name}Registry {');
  writer.line('    private static var _impl: Hybrid${name}Protocol?');
  writer.line('    private static var _factory: (() -> Hybrid${name}Protocol)?');
  writer.line('    private static var _resolving = false');
  writer.line('    private static let _registryLock = NSRecursiveLock()');
  writer.blankLine();
  writer.line('    private static func _resolveFactoryLocked() -> Hybrid${name}Protocol? {');
  writer.line('        guard let factory = _factory else { return _impl }');
  writer.line('        _factory = nil');
  writer.line('        _resolving = true');
  writer.line('        let created = factory()');
  writer.line('        _impl = created');
  writer.line('        _resolving = false');
  writer.line('        return created');
  writer.line('    }');
  writer.blankLine();
  writer.line('    public static var impl: Hybrid${name}Protocol? {');
  writer.line('        get {');
  writer.line('            _registryLock.lock()');
  writer.line('            defer { _registryLock.unlock() }');
  writer.line('            if let existing = _impl { return existing }');
  writer.line('            // A nested read from a factory or provider callback must not');
  writer.line('            // re-enter construction or deadlock; fail deterministically.');
  writer.line('            if _resolving { return nil }');
  writer.line('            if _factory != nil { return _resolveFactoryLocked() }');
  writer.line('            _resolving = true');
  writer.line('            _ = _askProvider');
  writer.line('            _resolving = false');
  writer.line('            if _factory != nil { return _resolveFactoryLocked() }');
  writer.line('            return _impl');
  writer.line('        }');
  writer.line('        set {');
  writer.line('            _registryLock.lock()');
  writer.line('            defer { _registryLock.unlock() }');
  writer.line('            _impl = newValue');
  writer.line('            if newValue != nil { _factory = nil }');
  writer.line('        }');
  writer.line('    }');
  writer.blankLine();
  writer.line('    public static func register(_ impl: Hybrid${name}Protocol) {');
  writer.line('        _registryLock.lock()');
  writer.line('        defer { _registryLock.unlock() }');
  writer.line('        _impl = impl');
  writer.line('        _factory = nil');
  writer.line('    }');
  writer.blankLine();
  writer.line('    /// Registers a factory without constructing the implementation yet.');
  writer.line('    /// The first call resolves it lazily (and reuses it afterwards), so');
  writer.line('    /// plugin registration stays cheap for multi-module apps.');
  writer.line('    public static func register(factory: @escaping () -> Hybrid${name}Protocol) {');
  writer.line('        _registryLock.lock()');
  writer.line('        defer { _registryLock.unlock() }');
  writer.line('        _factory = factory');
  writer.line('        _impl = nil');
  writer.line('    }');
  writer.blankLine();
  writer.line('    /// Why a call cannot run. The bridge raises it (sync, @nitroAsync) or');
  writer.line('    /// writes it to the error slot (@nitroNativeAsync), so Dart throws');
  writer.line('    /// instead of receiving a default value.');
  writer.line('    static let notRegisteredReason = "$name has no registered implementation. Adopt ${name}ImplementationProvider on the plugin class or call ${name}Registry.register(_:)."');
  writer.blankLine();
  writer.line('    static func raiseNotRegistered() {');
  writer.line('        NSException(name: NSExceptionName("NotRegistered"), reason: notRegisteredReason, userInfo: nil).raise()');
  writer.line('    }');
  writer.blankLine();
  writer.line('    /// Runs once. Looks only at the classes of the image this module is linked');
  writer.line('    /// into: asking every class in the process touches ones that cannot be');
  writer.line('    /// messaged.');
  writer.line('    private static let _askProvider: Void = {');
  writer.line('        guard let image = class_getImageName(${name}Registry.self) else { return }');
  writer.line('        var count: UInt32 = 0');
  writer.line('        guard let names = objc_copyClassNamesForImage(image, &count) else { return }');
  writer.line('        defer { free(names) }');
  writer.line('        for i in 0..<Int(count) {');
  writer.line('            guard let cls = objc_lookUpClass(names[i]), class_conformsToProtocol(cls, ${name}ImplementationProvider.self) else { continue }');
  writer.line('            (cls as? ${name}ImplementationProvider.Type)?.register${name}Implementation()');
  writer.line('            if _impl != nil || _factory != nil { return }');
  writer.line('        }');
  writer.line(
    '        NSLog("$name: no implementation is registered, so method calls throw and properties and streams return defaults. Adopt ${name}ImplementationProvider on the plugin class or call ${name}Registry.register(_:).")',
  );
  writer.line('    }()');

  for (final stream in spec.streams) {
    writer.blankLine();
    writer.line(
      '    // Stream: ${stream.dartName} cancellables keyed by dartPort',
    );
    writer.line(
      '    public static var _${stream.dartName}Cancellables = [Int64: AnyCancellable]()',
    );
    if (stream.isBatch) {
      writer.line(
        '    public static var _${stream.dartName}FlushTimers: [Int64: DispatchSourceTimer] = [:]',
      );
    }
  }

  writer.line('}');
  writer.blankLine();
}
