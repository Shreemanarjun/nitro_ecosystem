import 'package:nitro_generator/src/generators/languages/dart/dart_ffi_generator.dart';
import 'package:test/test.dart';
import 'test_utils.dart';

// @nitroAsync fixtures here carry a timeout so they exercise the isolate-pool
// path; bridge dispatch (the default now) is covered in async_dispatch_test.dart.
void main() {
  group('DartFfiGenerator', () {
    test('emits part directive', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains("part of 'my_camera.native.dart';"));
    });

    test('emits impl class name', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains('class _MyCameraImpl extends MyCamera'));
    });

    test('emits target-aware loadLib call with correct lib name', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains("NitroRuntime.loadLibForTargets('my_camera',"));
      expect(out, contains('ios: true,'));
      expect(out, contains('android: true,'));
      expect(out, contains('macos: false,'));
      expect(out, contains('windows: false,'));
      expect(out, contains('linux: false,'));
      expect(out, contains('web: false,'));
      expect(
        out,
        contains("_MyCameraImpl._init(this._instanceKey) : _dylib = _loadSupportedLibrary()"),
      );
    });

    test('emits full native target matrix for all native platforms', () {
      final out = DartFfiGenerator.generate(allNativeCppSpec());
      expect(
        out,
        contains("NitroRuntime.loadLibForTargets('universal_processor',"),
      );
      expect(out, contains('ios: true,'));
      expect(out, contains('android: true,'));
      expect(out, contains('macos: true,'));
      expect(out, contains('windows: true,'));
      expect(out, contains('linux: true,'));
      expect(out, contains('web: false,'));
    });

    test('checks generated native ABI version through shared bootstrap cache', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains('NitroRuntime.ensureBridgeInitialized('));
      expect(out, contains("libName: 'my_camera'"));
      expect(out, contains("abiVersion: () {"));
      expect(out, contains("lookupFunction<Uint32 Function(), int Function()>('my_camera_nitro_abi_version')()"));
    });

    test('checks generated native bridge checksum through shared bootstrap cache', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains('NitroRuntime.ensureBridgeInitialized('));
      expect(out, contains("actualChecksum: () {"));
      expect(
        out,
        contains(
          "lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>('my_camera_nitro_bridge_checksum')().toDartString()",
        ),
      );
    });

    test('zero-copy TypedData return hands its memory to the list through the module\'s adopt export', () {
      // Not asTypedList(finalizer:): that frees when the creating isolate exits,
      // which dangles a list returned from Isolate.run.
      final out = DartFfiGenerator.generate(
        BridgeSpec(
          dartClassName: 'Dsp',
          lib: 'dsp',
          namespace: 'dsp',
          iosImpl: NativeImpl.swift,
          androidImpl: NativeImpl.kotlin,
          sourceUri: 'dsp.native.dart',
          functions: [
            BridgeFunction(
              dartName: 'snapshot',
              cSymbol: 'dsp_snapshot',
              isAsync: false,
              returnType: BridgeType(name: 'Uint8List'),
              zeroCopyReturn: true,
              params: [],
            ),
          ],
        ),
      );

      expect(out, contains("lookupFunction<Void Function(Handle, Pointer<Void>, IntPtr), void Function(Object, Pointer<Void>, int)>('dsp_nitro_adopt_typed_data_return')"));
      expect(out, contains('final dataAddress = Pointer<Int64>.fromAddress(res.address + 8).value;'));
      expect(out, contains('final view = payloadPtr.asTypedList(byteLength);'));
      expect(out, contains('_nitroAdoptTypedDataReturn(view, res.cast<Void>(), byteLength);'));
      expect(out, contains('return nitroRegisterZeroCopyView(view, payloadPtr.cast<Void>());'));
      expect(out, isNot(contains('finalizer:')));
      expect(out, isNot(contains('Uint8List.fromList(payloadPtr.asTypedList(byteLength))')));
    });

    test('sync primitive function uses asFunction(isLeaf: true)', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      // Primitive sync methods now use the leaf binding for lower overhead.
      expect(
        out,
        contains(
          ".asFunction<double Function(int, double, double, Pointer<NitroErrorFfi>)>(isLeaf: true)",
        ),
      );
    });

    test('async String function dispatches on the bridge (no isolate pool)', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains("('my_camera_get_greeting_dispatch')"));
      expect(out, contains('NitroRuntime.openNativeAsync'));
      expect(out, isNot(contains('NitroRuntime.callAsync')));
    });

    test('enum return type uses Int64 FFI type and isLeaf binding', () {
      final out = DartFfiGenerator.generate(enumSpec());
      expect(out, contains('Int64 Function(Int64, Pointer<NitroErrorFfi>)'));
      // Primitive (enum) sync methods now use leaf binding.
      expect(out, contains(".asFunction<int Function(int, Pointer<NitroErrorFfi>)>(isLeaf: true)"));
    });

    test('enum return calls toDeviceStatus()', () {
      final out = DartFfiGenerator.generate(enumSpec());
      expect(out, contains('.toDeviceStatus()'));
    });

    test('stream register/release pointers emitted', () {
      final out = DartFfiGenerator.generate(structStreamSpec());
      expect(
        out,
        contains(
          "lookupFunction<Void Function(Int64, Int64), void Function(int, int)>('my_camera_register_frames_stream')",
        ),
      );
      expect(
        out,
        contains(
          "lookupFunction<Void Function(Int64), void Function(int)>('my_camera_release_frames_stream')",
        ),
      );
    });

    test(
      'struct stream uses zero-copy NativeProxy (no toDart copy, no malloc.free)',
      () {
        final out = DartFfiGenerator.generate(structStreamSpec());
        // Override signature matches spec type — no broken override.
        expect(out, contains('Stream<CameraFrame> get frames'));
        // openStream uses the proxy type internally for deferred copying.
        expect(out, contains('NitroRuntime.openStream<CameraFrameProxy>'));
        expect(
          out,
          contains('Pointer<CameraFrameFfi>.fromAddress(message as int)'),
        );
        // The unpack lambda must NOT eagerly copy to Dart or manually free.
        expect(out, isNot(contains('malloc.free(ptr)')));
        // The unpack expression must use the Proxy constructor, not toDart().
        expect(out, contains('CameraFrameProxy(Pointer<CameraFrameFfi>.fromAddress(message as int))'));
        // No .map() — proxy IS-A value type, so Stream<Proxy> satisfies Stream<Value>.
        expect(out, isNot(contains('.map((proxy) => proxy.toDartAndRelease())')));
        // Proxy class must be generated alongside the FFI struct.
        expect(out, contains('final class CameraFrameProxy'));
      },
    );

    test(
      'cpp struct stream also uses NativeProxy',
      () {
        final out = DartFfiGenerator.generate(cppStreamStructSpec());
        expect(out, contains('NitroRuntime.openStream'));
        expect(out, isNot(contains('malloc.free(ptr)')));
      },
    );
  });

  group('DartFfiGenerator (edge cases)', () {
    test('struct return calls freeFields()', () {
      final out = DartFfiGenerator.generate(richSpec());
      // Async struct returns dispatch on the bridge; the unpack frees the
      // fields and the shell exactly as the pool path did.
      expect(out, contains('.ref.freeFields(_nitroFree);'));
    });

    test('struct property getter calls freeFields()', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        structs: [
          BridgeStruct(
            name: 'Reading',
            packed: false,
            fields: [
              BridgeField(
                name: 'value',
                type: BridgeType(name: 'double'),
              ),
            ],
          ),
        ],
        properties: [
          BridgeProperty(
            dartName: 'reading',
            type: BridgeType(name: 'Reading'),
            getSymbol: 'foo_get_reading',
            hasGetter: true,
            hasSetter: false,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('structPtr.ref.freeFields(_nitroFree);'));
      expect(out, contains('freeFields(_nitroFree)'));
      // These specs also contain async struct returns, which still own (and
      // free) their shell; the sync contract is asserted in edge_cases_test.
    });

    test('bool return uses Bool FFI type — passed/returned directly', () {
      final out = DartFfiGenerator.generate(richSpec());
      // Bool FFI type: strict is passed as-is (no ternary), res returned as-is (no != 0)
      expect(out, contains('final res = _isReadyPtr(_instanceId, strict, _nitroErr);'));
      expect(out, contains('NitroRuntime.throwIfOutParamError(_nitroErr, nativeFree: _nitroFree);'));
      expect(out, contains('return res;'));
      expect(out, isNot(contains('strict ? 1 : 0')));
      expect(out, isNot(contains('return res != 0;')));
    });

    test('bool param uses Bool FFI type — no ternary conversion', () {
      final out = DartFfiGenerator.generate(richSpec());
      // Bool FFI type maps bool directly; no integer conversion needed
      expect(out, contains('_isReadyPtr(_instanceId, strict, _nitroErr)'));
      expect(out, isNot(contains('strict ? 1 : 0')));
    });

    test('int return is passed through directly', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('final res = _countPtr(_instanceId, _nitroErr);'));
      expect(out, contains('NitroRuntime.throwIfOutParamError(_nitroErr, nativeFree: _nitroFree);'));
      expect(out, contains('return res;'));
    });

    test('String return decodes the borrowed buffer', () {
      final out = DartFfiGenerator.generate(richSpec());
      // Sync string returns borrow; async still frees.
      expect(out, contains('toDartStringBorrowed()'));
    });

    test('String param uses toNitroUtf8 inside withArena', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('toNitroUtf8(allocator: arena)'));
      expect(out, contains('withArena'));
    });

    test('async struct return uses Pointer<ReadingFfi>.fromAddress', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('Pointer<ReadingFfi>.fromAddress'));
    });

    test('struct param uses toNative(arena).cast<Void>()', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('.toNative(arena).cast<Void>()'));
    });

    test('optional struct? param uses ternary toNative or nullptr', () {
      // Mirrors the printText(text, {PrintSettings? settings}) pattern that
      // crashed with "type 'PrintSettings' is not a subtype of 'Pointer<Void>'".
      final spec = BridgeSpec(
        dartClassName: 'Printer',
        lib: 'printer',
        namespace: 'printer',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'printer.native.dart',
        structs: [
          BridgeStruct(
            name: 'Options',
            packed: false,
            fields: [
              BridgeField(
                name: 'copies',
                type: BridgeType(name: 'int'),
              ),
            ],
          ),
        ],
        functions: [
          BridgeFunction(
            dartName: 'print',
            cSymbol: 'printer_print',
            isAsync: true,
            asyncTimeout: 1000,
            returnType: BridgeType(name: 'bool'),
            params: [
              BridgeParam(
                name: 'text',
                type: BridgeType(name: 'String'),
              ),
              BridgeParam(
                name: 'opts',
                type: BridgeType(name: 'Options?'),
              ),
            ],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      // Must use ternary null-check and nullptr — never pass the Dart object raw.
      expect(out, contains('opts != null ? opts.toNative(arena).cast<Void>() : nullptr'));
      expect(out, isNot(contains(', opts,')));
      expect(out, isNot(contains(', opts]')));
    });

    test('async enum return calls toState()', () {
      final out = DartFfiGenerator.generate(asyncEnumSpec());
      expect(out, contains('.toState()'));
    });

    test('property with setter emits set accessor', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('set enabled('));
    });

    test('property bool getter uses Bool FFI — returns directly', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('bool get enabled {'));
      expect(out, contains("NitroRuntime.callSync(() {"));
      expect(out, contains('final res = _getEnabledPtr(_instanceId, _nitroErr);'));
      expect(out, contains('NitroRuntime.throwIfOutParamError(_nitroErr, nativeFree: _nitroFree);'));
      // Bool FFI type: res is already bool, return directly (no != 0 conversion)
      expect(out, contains('return res;'));
      expect(out, isNot(contains('return res != 0;')));
      expect(out, contains("methodName: 'get enabled'"));
    });

    test('property enum getter calls toSensorMode()', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('.toSensorMode()'));
    });

    test('property bool setter uses Bool FFI — passes value directly', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('set enabled(bool value)'));
      // Bool FFI type: value is passed as-is, no ternary ? 1 : 0
      expect(out, contains('_setEnabledPtr(_instanceId, value, _nitroErr)'));
      expect(out, isNot(contains('value ? 1 : 0')));
      expect(out, contains('NitroRuntime.throwIfOutParamError(_nitroErr, nativeFree: _nitroFree)'));
      expect(out, contains("methodName: 'set enabled'"));
    });

    test('property enum setter passes nativeValue', () {
      final out = DartFfiGenerator.generate(richSpec());
      // pointer name = _set{Cap(dartName)}Ptr; dartName='mode' → _setModePtr
      expect(out, contains('_setModePtr(_instanceId, value.nativeValue, _nitroErr)'));
    });

    test('dispose() override is emitted in generated impl', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains('@override\n  void dispose() {'));
      expect(out, contains("NitroRuntime.logLifecycle("));
      expect(out, contains('super.dispose();'));
    });

    test('methods have checkDisposed() guard', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      // add(double, double) should have checkDisposed() immediately after its opening brace
      expect(out, contains('double add(double a, double b) {\n    checkDisposed();'));
    });

    test('stream getter has checkDisposed() guard', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('Stream<double> get ticks {\n    checkDisposed();'));
    });

    test('property getter has checkDisposed() in block body', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('bool get enabled {\n    checkDisposed();'));
    });

    test('primitive double stream uses direct message cast', () {
      final out = DartFfiGenerator.generate(richSpec());
      // double stream item: unpack casts message to double
      expect(out, contains('(message) => message as double'));
    });

    test('primitive int stream uses direct message cast', () {
      final out = DartFfiGenerator.generate(richSpec());
      expect(out, contains('(message) => message as int'));
    });

    test('method-style stream emits method signature not getter', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'onLevelChanged',
            registerSymbol: 'foo_register_on_level_changed_stream',
            releaseSymbol: 'foo_release_on_level_changed_stream',
            itemType: BridgeType(name: 'int'),
            backpressure: Backpressure.dropLatest,
            isMethodStyle: true,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('Stream<int> onLevelChanged()'));
      expect(out, isNot(contains('get onLevelChanged')));
    });

    test('enum stream uses conversion via toEnumName()', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        sourceUri: 'foo.native.dart',
        enums: [
          BridgeEnum(name: 'Status', values: ['idle', 'running'], startValue: 0),
        ],
        streams: [
          BridgeStream(
            dartName: 'statusStream',
            registerSymbol: 'foo_register_status_stream',
            releaseSymbol: 'foo_release_status_stream',
            itemType: BridgeType(name: 'Status'),
            backpressure: Backpressure.block,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('(message as int).toStatus()'));
    });
  });

  group('DartFfiGenerator (@HybridRecord)', () {
    test('async single record return binds the dispatch twin (port-ABI signature)', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      expect(
        out,
        contains(
          "lookupFunction<Void Function(Int64, Pointer<NitroErrorFfi>, Int64), void Function(int, Pointer<NitroErrorFfi>, int)>"
          "('camera_module_get_device_dispatch')",
        ),
      );
    });

    test('record param uses Pointer<Uint8> in FFI lookup', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      expect(
        out,
        contains(
          "lookupFunction<Void Function(Int64, Pointer<Uint8>, Pointer<NitroErrorFfi>), void Function(int, Pointer<Uint8>, Pointer<NitroErrorFfi>)>"
          "('camera_module_set_device')",
        ),
      );
    });

    test('async single record return decodes via fromNative', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      expect(out, contains('CameraDeviceRecordExt.fromNative'));
      // binary path — must NOT use JSON decode
      expect(out, isNot(contains('jsonDecode')));
      expect(out, isNot(contains('toDartStringWithFree')));
    });

    test('async single record return does not produce Map<String, dynamic>', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      expect(out, isNot(contains('as Map<String, dynamic>')));
    });

    test('async List<record> return uses LazyRecordList.decode + fromReader', () {
      final out = DartFfiGenerator.generate(recordListSpec());
      expect(out, contains('LazyRecordList.decode'));
      expect(out, contains('CameraDeviceRecordExt.fromReader'));
    });

    test('record param uses .toNative(arena)', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      expect(out, contains('device.toNative(arena)'));
      // Must NOT use JSON path
      expect(out, isNot(contains('jsonEncode(device')));
    });

    test('record param forces withArena even when no other arena params', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      // setDevice has only a record param — must still enter withArena
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.contains('void setDevice('));
      final body = lines.skip(idx).take(12).join('\n');
      expect(body, contains('withArena'));
    });

    test('binary extensions are included in .g.dart output', () {
      final out = DartFfiGenerator.generate(singleRecordSpec());
      expect(out, contains('@HybridRecord binary extensions'));
      expect(out, contains('extension CameraDeviceRecordExt'));
    });

    test('record property getter decodes via fromNative', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'Config',
            fields: [
              BridgeRecordField(
                name: 'key',
                dartType: 'String',
                kind: RecordFieldKind.primitive,
              ),
            ],
          ),
        ],
        properties: [
          BridgeProperty(
            dartName: 'config',
            type: BridgeType(name: 'Config', isRecord: true),
            getSymbol: 'foo_get_config',
            hasGetter: true,
            hasSetter: false,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('ConfigRecordExt.fromNative'));
      expect(out, isNot(contains('toDartStringWithFree')));
    });

    test('record property setter encodes via .toNative(arena)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'Config',
            fields: [
              BridgeRecordField(
                name: 'key',
                dartType: 'String',
                kind: RecordFieldKind.primitive,
              ),
            ],
          ),
        ],
        properties: [
          BridgeProperty(
            dartName: 'config',
            type: BridgeType(name: 'Config', isRecord: true),
            setSymbol: 'foo_set_config',
            hasGetter: false,
            hasSetter: true,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('value.toNative(arena)'));
      expect(out, isNot(contains('jsonEncode(value')));
    });

    test('record stream item unpack decodes via fromNative', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'Event',
            fields: [
              BridgeRecordField(
                name: 'type',
                dartType: 'String',
                kind: RecordFieldKind.primitive,
              ),
            ],
          ),
        ],
        streams: [
          BridgeStream(
            dartName: 'events',
            registerSymbol: 'foo_register_events_stream',
            releaseSymbol: 'foo_release_events_stream',
            itemType: BridgeType(name: 'Event', isRecord: true),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('EventRecordExt.fromNative'));
      expect(out, isNot(contains('toDartStringWithFree')));
      expect(out, isNot(contains('jsonDecode')));
    });

    test('List<record> stream item unpack uses LazyRecordList.decode', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        recordTypes: [
          BridgeRecordType(
            name: 'Item',
            fields: [
              BridgeRecordField(
                name: 'id',
                dartType: 'int',
                kind: RecordFieldKind.primitive,
              ),
            ],
          ),
        ],
        streams: [
          BridgeStream(
            dartName: 'batch',
            registerSymbol: 'foo_register_batch_stream',
            releaseSymbol: 'foo_release_batch_stream',
            itemType: BridgeType(
              name: 'List<Item>',
              isRecord: true,
              recordListItemType: 'Item',
            ),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('LazyRecordList.decode'));
      expect(out, contains('ItemRecordExt.fromReader'));
    });

    test('List<String> return decodes via RecordReader.decodePrimitiveList + readString', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getTags',
            cSymbol: 'foo_get_tags',
            isAsync: true,
            asyncTimeout: 1000,
            returnType: BridgeType(
              name: 'List<String>',
              isRecord: true,
              recordListItemType: 'String',
              recordListItemIsPrimitive: true,
            ),
            params: [],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('RecordReader.decodePrimitiveList'));
      expect(out, contains('readString'));
      expect(out, isNot(contains('StringRecordExt')));
    });

    test('List<int> return decodes via RecordReader.decodePrimitiveList + readInt', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getCounts',
            cSymbol: 'foo_get_counts',
            isAsync: true,
            asyncTimeout: 1000,
            returnType: BridgeType(
              name: 'List<int>',
              isRecord: true,
              recordListItemType: 'int',
              recordListItemIsPrimitive: true,
            ),
            params: [],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('RecordReader.decodePrimitiveList'));
      expect(out, contains('readInt'));
    });

    test('List<double> return uses RecordReader.decodePrimitiveList + readDouble', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getScores',
            cSymbol: 'foo_get_scores',
            isAsync: true,
            asyncTimeout: 1000,
            returnType: BridgeType(
              name: 'List<double>',
              isRecord: true,
              recordListItemType: 'double',
              recordListItemIsPrimitive: true,
            ),
            params: [],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('RecordReader.decodePrimitiveList'));
      expect(out, contains('readDouble'));
    });

    test('List<String> param uses RecordWriter.encodeIndexedPrimitiveList (no jsonEncode)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'setTags',
            cSymbol: 'foo_set_tags',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'tags',
                type: BridgeType(
                  name: 'List<String>',
                  isRecord: true,
                  recordListItemType: 'String',
                  recordListItemIsPrimitive: true,
                ),
              ),
            ],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('RecordWriter.encodeIndexedPrimitiveList(tags'));
      expect(out, contains('writeString'));
      expect(out, isNot(contains('jsonEncode(tags)')));
    });

    test('List<String> property setter uses RecordWriter.encodeIndexedPrimitiveList', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        properties: [
          BridgeProperty(
            dartName: 'tags',
            type: BridgeType(
              name: 'List<String>',
              isRecord: true,
              recordListItemType: 'String',
              recordListItemIsPrimitive: true,
            ),
            setSymbol: 'foo_set_tags',
            hasGetter: false,
            hasSetter: true,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('RecordWriter.encodeIndexedPrimitiveList(value'));
      expect(out, contains('writeString'));
      expect(out, isNot(contains('jsonEncode(value)')));
    });

    test('List<int> stream item decodes via RecordReader.decodePrimitiveList + readInt', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'counts',
            registerSymbol: 'foo_register_counts_stream',
            releaseSymbol: 'foo_release_counts_stream',
            itemType: BridgeType(
              name: 'List<int>',
              isRecord: true,
              recordListItemType: 'int',
              recordListItemIsPrimitive: true,
            ),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('RecordReader.decodePrimitiveList'));
      expect(out, contains('readInt'));
      expect(out, isNot(contains('RecordExt')));
    });

    test('Map<String, dynamic> return decodes via binary helper (not jsonDecode path)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getMetadata',
            cSymbol: 'foo_get_metadata',
            isAsync: true,
            asyncTimeout: 1000,
            returnType: BridgeType(
              name: 'Map<String, dynamic>',
              isRecord: true,
              isMap: true,
            ),
            params: [],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      // Binary map helpers: the top-level decode uses binary helper.
      expect(out, contains('_nitroDecodeMapBinaryDynamic'));
      // Dispatched @nitroAsync map return posts the binary pointer over the
      // native-async ABI — not the JSON Pointer<Utf8> pool-path return.
      expect(out, contains('void Function(int, Pointer<NitroErrorFfi>, int) _getMetadataPtr'));
      expect(out, contains("('foo_get_metadata_dispatch')"));
      expect(out, isNot(contains('Pointer<Utf8> Function() _getMetadataPtr')));
      expect(out, isNot(contains('RecordExt')));
    });

    test('Map<String, dynamic> param encodes via binary helper (not jsonEncode)', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'setMetadata',
            cSymbol: 'foo_set_metadata',
            isAsync: false,
            returnType: BridgeType(name: 'void'),
            params: [
              BridgeParam(
                name: 'meta',
                type: BridgeType(
                  name: 'Map<String, dynamic>',
                  isRecord: true,
                  isMap: true,
                ),
              ),
            ],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('_nitroEncodeMapBinaryDynamic'));
      // toNitroUtf8 may appear in the _init constructor for the key; check only the method body.
      final metaIdx = out.indexOf('_setMetadataPtr(');
      expect(metaIdx, isNot(-1), reason: 'method call not found');
      final methodBody = out.substring(metaIdx, metaIdx + 200);
      expect(methodBody, isNot(contains('toNitroUtf8')));
      expect(out, isNot(contains('meta.toJson()')));
    });

    test('Map<String, dynamic> property setter uses binary encode helper', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        properties: [
          BridgeProperty(
            dartName: 'metadata',
            type: BridgeType(
              name: 'Map<String, dynamic>',
              isRecord: true,
              isMap: true,
            ),
            setSymbol: 'foo_set_metadata',
            hasGetter: false,
            hasSetter: true,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('_nitroEncodeMapBinaryDynamic'));
      // toNitroUtf8 may appear in the _init constructor; check only setter body.
      final setIdx = out.indexOf('set metadata(');
      expect(setIdx, isNot(-1), reason: 'setter not found');
      final setterBody = out.substring(setIdx, setIdx + 300);
      expect(setterBody, isNot(contains('toNitroUtf8')));
      expect(out, isNot(contains('value.toJson()')));
    });

    test('Map<String, dynamic> stream item decodes via binary helper', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        streams: [
          BridgeStream(
            dartName: 'updates',
            registerSymbol: 'foo_register_updates_stream',
            releaseSymbol: 'foo_release_updates_stream',
            itemType: BridgeType(
              name: 'Map<String, dynamic>',
              isRecord: true,
              isMap: true,
            ),
            backpressure: Backpressure.dropLatest,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      // Stream items don't use map binary (streams are emitted differently)
      expect(out, isNot(contains('RecordExt')));
    });

    test('Map<String, dynamic> property getter decodes via binary helper', () {
      final spec = BridgeSpec(
        dartClassName: 'Foo',
        lib: 'foo',
        namespace: 'foo',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'foo.native.dart',
        properties: [
          BridgeProperty(
            dartName: 'metadata',
            type: BridgeType(
              name: 'Map<String, dynamic>',
              isRecord: true,
              isMap: true,
            ),
            getSymbol: 'foo_get_metadata',
            hasGetter: true,
            hasSetter: false,
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('_nitroDecodeMapBinaryDynamic'));
      expect(out, isNot(contains('RecordExt')));
    });

    test(
      '@HybridRecord and @HybridStruct coexist in same spec without collision',
      () {
        final spec = BridgeSpec(
          dartClassName: 'Hybrid',
          lib: 'hybrid',
          namespace: 'hybrid',
          iosImpl: NativeImpl.swift,
          androidImpl: NativeImpl.kotlin,
          sourceUri: 'hybrid.native.dart',
          structs: [
            BridgeStruct(
              name: 'Frame',
              packed: false,
              fields: [
                BridgeField(
                  name: 'width',
                  type: BridgeType(name: 'int'),
                ),
              ],
            ),
          ],
          recordTypes: [
            BridgeRecordType(
              name: 'Config',
              fields: [
                BridgeRecordField(
                  name: 'key',
                  dartType: 'String',
                  kind: RecordFieldKind.primitive,
                ),
              ],
            ),
          ],
          functions: [
            BridgeFunction(
              dartName: 'getConfig',
              cSymbol: 'hybrid_get_config',
              isAsync: true,
              asyncTimeout: 1000,
              returnType: BridgeType(name: 'Config', isRecord: true, isFuture: true),
              params: [],
            ),
            BridgeFunction(
              dartName: 'processFrame',
              cSymbol: 'hybrid_process_frame',
              isAsync: true,
              asyncTimeout: 1000,
              returnType: BridgeType(name: 'Frame', isFuture: true),
              params: [],
            ),
          ],
        );
        final out = DartFfiGenerator.generate(spec);
        // Both record and struct extensions present
        expect(out, contains('extension ConfigRecordExt'));
        expect(out, contains('final class FrameFfi'));
        // Record method uses binary decode
        expect(out, contains('ConfigRecordExt.fromNative'));
        // Struct method uses fromAddress
        expect(out, contains('Pointer<FrameFfi>.fromAddress'));
        // No errors from spec validator either
        expect(SpecValidator.validate(spec).where((i) => i.isError), isEmpty);
      },
    );
  });

  group('DartFfiGenerator (v4 fixes)', () {
    test('initDartApiDl callback checks return value and runtime throws on error', () {
      final out = DartFfiGenerator.generate(simpleSpec());
      expect(out, contains("initializeDartApiDl: () => _dylib.lookupFunction<IntPtr Function(Pointer<Void>), int Function(Pointer<Void>)>('my_camera_init_dart_api_dl')(NativeApi.initializeApiDLData)"));
      expect(out, contains('NitroRuntime.ensureBridgeInitialized('));
    });

    test('Fast (leaf) methods have checkDisposed() guard', () {
      final spec = BridgeSpec(
        dartClassName: 'Calc',
        lib: 'calc',
        namespace: 'calc',
        iosImpl: NativeImpl.cpp,
        androidImpl: NativeImpl.cpp,
        sourceUri: 'calc.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'addFast',
            cSymbol: 'calc_add_fast',
            isAsync: false,
            returnType: BridgeType(name: 'int'),
            params: [],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      // It should still have checkDisposed
      expect(out, contains('int addFast() {\n    checkDisposed();'));
    });

    test('Fast (leaf) methods skip NitroRuntime.checkError', () {
      final spec = BridgeSpec(
        dartClassName: 'Calc',
        lib: 'calc',
        namespace: 'calc',
        iosImpl: NativeImpl.cpp,
        androidImpl: NativeImpl.cpp,
        sourceUri: 'calc.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'addFast',
            cSymbol: 'calc_add_fast',
            isAsync: false,
            returnType: BridgeType(name: 'int'),
            params: [],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, isNot(contains('NitroRuntime.checkError')));
    });

    test('raw Pointer<Uint8> param produces correct FFI lookup and call', () {
      final spec = BridgeSpec(
        dartClassName: 'BufModule',
        lib: 'buf_module',
        namespace: 'buf_module',
        iosImpl: NativeImpl.cpp,
        androidImpl: NativeImpl.cpp,
        sourceUri: 'buf_module.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'sendBuffer',
            cSymbol: 'buf_module_send_buffer',
            isAsync: false,
            returnType: BridgeType(name: 'int'),
            params: [
              BridgeParam(
                name: 'ptr',
                type: BridgeType(
                  name: 'Pointer<Uint8>',
                  isPointer: true,
                  pointerInnerType: 'Uint8',
                ),
              ),
            ],
          ),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      // The FFI lookup signature must reference Pointer<Uint8>
      expect(out, contains('Pointer<Uint8>'));
      // The call site must pass the pointer argument through unchanged
      expect(out, contains('_sendBufferPtr(_instanceId, ptr, _nitroErr)'));
    });

    test('non-arena record return uses try/finally for malloc.free', () {
      final spec = BridgeSpec(
        dartClassName: 'Mod',
        lib: 'mod',
        namespace: 'mod',
        iosImpl: NativeImpl.swift,
        androidImpl: NativeImpl.kotlin,
        sourceUri: 'mod.native.dart',
        functions: [
          BridgeFunction(
            dartName: 'getRecord',
            cSymbol: 'mod_get_record',
            isAsync: false,
            returnType: BridgeType(name: 'Config', isRecord: true),
            params: [],
          ),
        ],
        recordTypes: [
          BridgeRecordType(name: 'Config', fields: []),
        ],
      );
      final out = DartFfiGenerator.generate(spec);
      expect(out, contains('final Config decoded;'));
      expect(out, contains('try {'));
      expect(out, contains('decoded = ConfigRecordExt.fromNative(res);'));
      expect(out, contains('} finally {'));
      expect(out, contains('_nitroFree(res);'));
      expect(out, contains('return decoded;'));
    });
  });
}
