import 'package:nitro_annotations/nitro_annotations.dart';
import 'package:nitro_generator/src/bridge_spec.dart';

export 'package:nitro_generator/src/bridge_spec.dart';
export 'package:nitro_generator/src/spec_validator.dart';
export 'package:nitro_annotations/nitro_annotations.dart';
export 'spec_from_source.dart';
export 'spec_tester.dart';

// ── Helpers ──────────────────────────────────────────────────────────────────

/// A raw pointer parameter. Pointers are not bridge-dispatched, so adding this
/// keeps an `@nitroAsync` method on the Dart isolate pool (`callAsync`).
BridgeParam poolBoundParam([String name = 'ptr']) => BridgeParam(
  name: name,
  type: BridgeType(name: 'Pointer<Void>', isPointer: true, pointerInnerType: 'Void'),
);

BridgeSpec simpleSpec() => BridgeSpec(
  dartClassName: 'MyCamera',
  lib: 'my_camera',
  namespace: 'my_camera_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'my_camera.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'add',
      cSymbol: 'my_camera_add',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'a',
          type: BridgeType(name: 'double'),
        ),
        BridgeParam(
          name: 'b',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
    BridgeFunction(
      dartName: 'getGreeting',
      cSymbol: 'my_camera_get_greeting',
      isAsync: true,
      returnType: BridgeType(name: 'String', isFuture: true),
      params: [
        BridgeParam(
          name: 'name',
          type: BridgeType(name: 'String'),
        ),
      ],
    ),
  ],
);

BridgeSpec enumSpec() => BridgeSpec(
  dartClassName: 'ComplexModule',
  lib: 'complex',
  namespace: 'complex_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'complex.native.dart',
  enums: [
    BridgeEnum(
      name: 'DeviceStatus',
      startValue: 0,
      values: ['idle', 'running', 'error'],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'getStatus',
      cSymbol: 'complex_module_get_status',
      isAsync: false,
      returnType: BridgeType(name: 'DeviceStatus'),
      params: [],
    ),
  ],
  properties: [
    BridgeProperty(
      dartName: 'batteryLevel',
      type: BridgeType(name: 'double'),
      getSymbol: 'complex_module_get_battery_level',
      hasGetter: true,
      hasSetter: false,
    ),
    BridgeProperty(
      dartName: 'config',
      type: BridgeType(name: 'String'),
      getSymbol: 'complex_module_get_config',
      setSymbol: 'complex_module_set_config',
      hasGetter: true,
      hasSetter: true,
    ),
  ],
);

BridgeSpec structStreamSpec() => BridgeSpec(
  dartClassName: 'MyCamera',
  lib: 'my_camera',
  namespace: 'my_camera_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'my_camera.native.dart',
  structs: [
    BridgeStruct(
      name: 'CameraFrame',
      packed: false,
      fields: [
        BridgeField(
          name: 'data',
          type: BridgeType(name: 'Uint8List'),
          zeroCopy: true,
        ),
        BridgeField(
          name: 'width',
          type: BridgeType(name: 'int'),
        ),
        BridgeField(
          name: 'height',
          type: BridgeType(name: 'int'),
        ),
        BridgeField(
          name: 'stride',
          type: BridgeType(name: 'int'),
        ),
        BridgeField(
          name: 'timestampNs',
          type: BridgeType(name: 'int'),
        ),
      ],
    ),
  ],
  streams: [
    BridgeStream(
      dartName: 'frames',
      registerSymbol: 'my_camera_register_frames_stream',
      releaseSymbol: 'my_camera_release_frames_stream',
      itemType: BridgeType(name: 'CameraFrame'),
      backpressure: Backpressure.dropLatest,
    ),
  ],
);

BridgeSpec underscoreLibSpec() => BridgeSpec(
  dartClassName: 'SensorHub',
  lib: 'sensor_hub',
  namespace: 'sensor_hub_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'sensor_hub.native.dart',
);

// Spec with bools, strings, int, async enum, struct param, property setter
BridgeSpec richSpec() => BridgeSpec(
  dartClassName: 'Sensor',
  lib: 'sensor',
  namespace: 'sensor',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'sensor.native.dart',
  enums: [
    BridgeEnum(
      name: 'SensorMode',
      startValue: 0,
      values: ['off', 'low', 'high'],
    ),
  ],
  structs: [
    BridgeStruct(
      name: 'Reading',
      packed: false,
      fields: [
        BridgeField(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'valid',
          type: BridgeType(name: 'bool'),
        ),
      ],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'isReady',
      cSymbol: 'sensor_is_ready',
      isAsync: false,
      returnType: BridgeType(name: 'bool'),
      params: [
        BridgeParam(
          name: 'strict',
          type: BridgeType(name: 'bool'),
        ),
      ],
    ),
    BridgeFunction(
      dartName: 'count',
      cSymbol: 'sensor_count',
      isAsync: false,
      returnType: BridgeType(name: 'int'),
      params: [],
    ),
    BridgeFunction(
      dartName: 'label',
      cSymbol: 'sensor_label',
      isAsync: false,
      returnType: BridgeType(name: 'String'),
      params: [
        BridgeParam(
          name: 'id',
          type: BridgeType(name: 'String'),
        ),
      ],
    ),
    BridgeFunction(
      dartName: 'getMode',
      cSymbol: 'sensor_get_mode',
      isAsync: false,
      returnType: BridgeType(name: 'SensorMode'),
      params: [],
    ),
    BridgeFunction(
      dartName: 'fetchReading',
      cSymbol: 'sensor_fetch_reading',
      isAsync: true,
      returnType: BridgeType(name: 'Reading'),
      params: [],
    ),
    BridgeFunction(
      dartName: 'push',
      cSymbol: 'sensor_push',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'r',
          type: BridgeType(name: 'Reading'),
        ),
      ],
    ),
  ],
  properties: [
    BridgeProperty(
      dartName: 'enabled',
      type: BridgeType(name: 'bool'),
      getSymbol: 'sensor_get_enabled',
      setSymbol: 'sensor_set_enabled',
      hasGetter: true,
      hasSetter: true,
    ),
    BridgeProperty(
      dartName: 'mode',
      type: BridgeType(name: 'SensorMode'),
      getSymbol: 'sensor_get_mode_prop',
      setSymbol: 'sensor_set_mode_prop',
      hasGetter: true,
      hasSetter: true,
    ),
  ],
  streams: [
    BridgeStream(
      dartName: 'ticks',
      registerSymbol: 'sensor_register_ticks_stream',
      releaseSymbol: 'sensor_release_ticks_stream',
      itemType: BridgeType(name: 'double'),
      backpressure: Backpressure.dropLatest,
    ),
    BridgeStream(
      dartName: 'counts',
      registerSymbol: 'sensor_register_counts_stream',
      releaseSymbol: 'sensor_release_counts_stream',
      itemType: BridgeType(name: 'int'),
      backpressure: Backpressure.dropLatest,
    ),
  ],
);

// Async enum return (no arena needed)
BridgeSpec asyncEnumSpec() => BridgeSpec(
  dartClassName: 'Device',
  lib: 'device',
  namespace: 'device',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'device.native.dart',
  enums: [
    BridgeEnum(name: 'State', startValue: 0, values: ['idle', 'running']),
  ],
  functions: [
    BridgeFunction(
      dartName: 'fetchState',
      cSymbol: 'device_fetch_state',
      isAsync: true,
      returnType: BridgeType(name: 'State'),
      params: [],
    ),
  ],
);

// ── @HybridRecord helpers ─────────────────────────────────────────────────────

/// Spec with a single @HybridRecord type (flat primitives/strings only).
/// Contains an async return and a sync record param.
BridgeSpec singleRecordSpec() => BridgeSpec(
  dartClassName: 'CameraModule',
  lib: 'camera_module',
  namespace: 'camera_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'camera_module.native.dart',
  recordTypes: [
    BridgeRecordType(
      name: 'CameraDevice',
      fields: [
        BridgeRecordField(
          name: 'id',
          dartType: 'String',
          kind: RecordFieldKind.primitive,
        ),
        BridgeRecordField(
          name: 'name',
          dartType: 'String',
          kind: RecordFieldKind.primitive,
        ),
        BridgeRecordField(
          name: 'isFrontFacing',
          dartType: 'bool',
          kind: RecordFieldKind.primitive,
        ),
      ],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'getDevice',
      cSymbol: 'camera_module_get_device',
      isAsync: true,
      returnType: BridgeType(name: 'CameraDevice', isRecord: true, isFuture: true),
      params: [],
    ),
    BridgeFunction(
      dartName: 'setDevice',
      cSymbol: 'camera_module_set_device',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'device',
          type: BridgeType(name: 'CameraDevice', isRecord: true),
        ),
      ],
    ),
  ],
);

/// Spec with nested @HybridRecord types and a List<@HybridRecord> return.
BridgeSpec recordListSpec() => BridgeSpec(
  dartClassName: 'CameraModule',
  lib: 'camera_module',
  namespace: 'camera_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'camera_module.native.dart',
  recordTypes: [
    BridgeRecordType(
      name: 'Resolution',
      fields: [
        BridgeRecordField(
          name: 'width',
          dartType: 'int',
          kind: RecordFieldKind.primitive,
        ),
        BridgeRecordField(
          name: 'height',
          dartType: 'int',
          kind: RecordFieldKind.primitive,
        ),
      ],
    ),
    BridgeRecordType(
      name: 'CameraDevice',
      fields: [
        BridgeRecordField(
          name: 'id',
          dartType: 'String',
          kind: RecordFieldKind.primitive,
        ),
        BridgeRecordField(
          name: 'resolutions',
          dartType: 'List<Resolution>',
          kind: RecordFieldKind.listRecordObject,
          itemTypeName: 'Resolution',
        ),
      ],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'getAvailableDevices',
      cSymbol: 'camera_module_get_available_devices',
      isAsync: true,
      returnType: BridgeType(
        name: 'List<CameraDevice>',
        isRecord: true,
        isFuture: true,
        recordListItemType: 'CameraDevice',
      ),
      params: [],
    ),
  ],
);

// ── NativeImpl.cpp spec helpers ───────────────────────────────────────────────

BridgeSpec cppSpec() => BridgeSpec(
  dartClassName: 'Math',
  lib: 'math',
  namespace: 'math_module',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  sourceUri: 'math.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'add',
      cSymbol: 'math_add',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'a',
          type: BridgeType(name: 'double'),
        ),
        BridgeParam(
          name: 'b',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
    BridgeFunction(
      dartName: 'greet',
      cSymbol: 'math_greet',
      isAsync: false,
      returnType: BridgeType(name: 'String'),
      params: [
        BridgeParam(
          name: 'name',
          type: BridgeType(name: 'String'),
        ),
      ],
    ),
  ],
  properties: [
    BridgeProperty(
      dartName: 'precision',
      type: BridgeType(name: 'int'),
      getSymbol: 'math_get_precision',
      setSymbol: 'math_set_precision',
      hasGetter: true,
      hasSetter: true,
    ),
  ],
);

BridgeSpec cppEnumSpec() => BridgeSpec(
  dartClassName: 'Sensor',
  lib: 'sensor',
  namespace: 'sensor_module',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  sourceUri: 'sensor.native.dart',
  enums: [
    BridgeEnum(name: 'SensorMode', startValue: 1, values: ['idle', 'active', 'error']),
  ],
  functions: [
    BridgeFunction(
      dartName: 'getMode',
      cSymbol: 'sensor_get_mode',
      isAsync: false,
      returnType: BridgeType(name: 'SensorMode'),
      params: [],
    ),
  ],
);

BridgeSpec cppStreamSpec() => BridgeSpec(
  dartClassName: 'Lidar',
  lib: 'lidar',
  namespace: 'lidar_module',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  sourceUri: 'lidar.native.dart',
  streams: [
    BridgeStream(
      dartName: 'points',
      registerSymbol: 'lidar_register_points_stream',
      releaseSymbol: 'lidar_release_points_stream',
      itemType: BridgeType(name: 'double'),
      backpressure: Backpressure.dropLatest,
    ),
  ],
);

// ── Single-platform spec helpers ─────────────────────────────────────────────

/// iOS-only with Swift (no Android).
BridgeSpec iosOnlySpec() => BridgeSpec(
  dartClassName: 'IosCamera',
  lib: 'ios_camera',
  namespace: 'ios_camera',
  iosImpl: NativeImpl.swift,
  sourceUri: 'ios_camera.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'capture',
      cSymbol: 'ios_camera_capture',
      isAsync: false,
      returnType: BridgeType(name: 'bool'),
      params: [],
    ),
  ],
);

/// Android-only with Kotlin (no iOS).
BridgeSpec androidOnlySpec() => BridgeSpec(
  dartClassName: 'AndroidSensor',
  lib: 'android_sensor',
  namespace: 'android_sensor',
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'android_sensor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'read',
      cSymbol: 'android_sensor_read',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [],
    ),
  ],
);

/// iOS-only with C++ (no Android).
BridgeSpec iosOnlyCppSpec() => BridgeSpec(
  dartClassName: 'IosProcessor',
  lib: 'ios_processor',
  namespace: 'ios_processor',
  iosImpl: NativeImpl.cpp,
  sourceUri: 'ios_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'ios_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// Android-only with C++ (no iOS).
BridgeSpec androidOnlyCppSpec() => BridgeSpec(
  dartClassName: 'AndroidProcessor',
  lib: 'android_processor',
  namespace: 'android_processor',
  androidImpl: NativeImpl.cpp,
  sourceUri: 'android_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'android_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// macOS-only with C++ (no iOS, no Android).
BridgeSpec macosOnlyCppSpec() => BridgeSpec(
  dartClassName: 'MacProcessor',
  lib: 'mac_processor',
  namespace: 'mac_processor',
  macosImpl: NativeImpl.cpp,
  sourceUri: 'mac_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'mac_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// iOS + macOS shared C++ (no Android).
BridgeSpec appleOnlyCppSpec() => BridgeSpec(
  dartClassName: 'AppleProcessor',
  lib: 'apple_processor',
  namespace: 'apple_processor',
  iosImpl: NativeImpl.cpp,
  macosImpl: NativeImpl.cpp,
  sourceUri: 'apple_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'apple_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// iOS + macOS + Android — full shared C++ across all three platforms.
BridgeSpec triPlatformCppSpec() => BridgeSpec(
  dartClassName: 'SharedProcessor',
  lib: 'shared_processor',
  namespace: 'shared_processor',
  iosImpl: NativeImpl.cpp,
  macosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  sourceUri: 'shared_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'shared_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

// ── New desktop / web platform spec helpers ───────────────────────────────────

/// Windows-only with C++ (no iOS, Android, macOS, Linux).
BridgeSpec windowsOnlyCppSpec() => BridgeSpec(
  dartClassName: 'WinProcessor',
  lib: 'win_processor',
  namespace: 'win_processor',
  windowsImpl: NativeImpl.cpp,
  sourceUri: 'win_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'win_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// Linux-only with C++ (no iOS, Android, macOS, Windows).
BridgeSpec linuxOnlyCppSpec() => BridgeSpec(
  dartClassName: 'LinuxProcessor',
  lib: 'linux_processor',
  namespace: 'linux_processor',
  linuxImpl: NativeImpl.cpp,
  sourceUri: 'linux_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'linux_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// Windows + Linux shared C++ (no Apple, no Android).
BridgeSpec windowsLinuxCppSpec() => BridgeSpec(
  dartClassName: 'DesktopProcessor',
  lib: 'desktop_processor',
  namespace: 'desktop_processor',
  windowsImpl: NativeImpl.cpp,
  linuxImpl: NativeImpl.cpp,
  sourceUri: 'desktop_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'desktop_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// All five native C++ platforms (iOS + Android + macOS + Windows + Linux).
BridgeSpec allNativeCppSpec() => BridgeSpec(
  dartClassName: 'UniversalProcessor',
  lib: 'universal_processor',
  namespace: 'universal_processor',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  macosImpl: NativeImpl.cpp,
  windowsImpl: NativeImpl.cpp,
  linuxImpl: NativeImpl.cpp,
  sourceUri: 'universal_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'universal_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// Web-only WASM spec (no native platforms).
BridgeSpec webOnlySpec() => BridgeSpec(
  dartClassName: 'WebModule',
  lib: 'web_module',
  namespace: 'web_module',
  webImpl: NativeImpl.wasm,
  sourceUri: 'web_module.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'add',
      cSymbol: 'web_module_add',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'a',
          type: BridgeType(name: 'double'),
        ),
        BridgeParam(
          name: 'b',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// Maximum coverage: all five native C++ platforms + web.
BridgeSpec fullCrossPlatformSpec() => BridgeSpec(
  dartClassName: 'CrossPlatform',
  lib: 'cross_platform',
  namespace: 'cross_platform',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  macosImpl: NativeImpl.cpp,
  windowsImpl: NativeImpl.cpp,
  linuxImpl: NativeImpl.cpp,
  webImpl: NativeImpl.wasm,
  sourceUri: 'cross_platform.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'compute',
      cSymbol: 'cross_platform_compute',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'x',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

/// Returns one spec per C++ platform — use in parameterized generator tests
/// to verify a behaviour holds across all five native targets.
List<BridgeSpec> allCppPlatformSpecs() => [
  iosOnlyCppSpec(),
  androidOnlyCppSpec(),
  macosOnlyCppSpec(),
  windowsOnlyCppSpec(),
  linuxOnlyCppSpec(),
];

/// iOS-only with Swift, includes a property (getter + setter).
BridgeSpec iosOnlyWithPropertySpec() => BridgeSpec(
  dartClassName: 'IosBrightness',
  lib: 'ios_brightness',
  namespace: 'ios_brightness',
  iosImpl: NativeImpl.swift,
  sourceUri: 'ios_brightness.native.dart',
  properties: [
    BridgeProperty(
      dartName: 'level',
      type: BridgeType(name: 'double'),
      getSymbol: 'ios_brightness_get_level',
      setSymbol: 'ios_brightness_set_level',
      hasGetter: true,
      hasSetter: true,
    ),
  ],
);

/// Android-only with Kotlin, includes a property (getter + setter).
BridgeSpec androidOnlyWithPropertySpec() => BridgeSpec(
  dartClassName: 'AndroidVolume',
  lib: 'android_volume',
  namespace: 'android_volume',
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'android_volume.native.dart',
  properties: [
    BridgeProperty(
      dartName: 'level',
      type: BridgeType(name: 'int'),
      getSymbol: 'android_volume_get_level',
      setSymbol: 'android_volume_set_level',
      hasGetter: true,
      hasSetter: true,
    ),
  ],
);

/// iOS-only with Swift, includes a stream.
BridgeSpec iosOnlyWithStreamSpec() => BridgeSpec(
  dartClassName: 'IosHeartRate',
  lib: 'ios_heart_rate',
  namespace: 'ios_heart_rate',
  iosImpl: NativeImpl.swift,
  sourceUri: 'ios_heart_rate.native.dart',
  streams: [
    BridgeStream(
      dartName: 'bpm',
      registerSymbol: 'ios_heart_rate_register_bpm_stream',
      releaseSymbol: 'ios_heart_rate_release_bpm_stream',
      itemType: BridgeType(name: 'double'),
      backpressure: Backpressure.dropLatest,
    ),
  ],
);

/// Android-only with Kotlin, includes a stream.
BridgeSpec androidOnlyWithStreamSpec() => BridgeSpec(
  dartClassName: 'AndroidStepCounter',
  lib: 'android_step_counter',
  namespace: 'android_step_counter',
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'android_step_counter.native.dart',
  streams: [
    BridgeStream(
      dartName: 'steps',
      registerSymbol: 'android_step_counter_register_steps_stream',
      releaseSymbol: 'android_step_counter_release_steps_stream',
      itemType: BridgeType(name: 'int'),
      backpressure: Backpressure.dropLatest,
    ),
  ],
);

/// Mixed-platform spec: iOS uses C++, Android uses Kotlin.
/// Used to verify [BridgeSpec.hasCppImpl] == true and [isCppImpl] == false.
BridgeSpec mixedPlatformCppSpec() => BridgeSpec(
  dartClassName: 'MixedProcessor',
  lib: 'mixed_processor',
  namespace: 'mixed_processor',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mixed_processor.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'process',
      cSymbol: 'mixed_processor_process',
      isAsync: false,
      returnType: BridgeType(name: 'double'),
      params: [
        BridgeParam(
          name: 'value',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
);

// ── Struct constructor-param style helpers ────────────────────────────────────

/// Struct with all-positional required parameters: `Point(this.x, this.y)`.
/// toDart() must emit `Point(x, y)` not `Point(x: x, y: y)`.
BridgeSpec positionalStructSpec() => BridgeSpec(
  dartClassName: 'Geo',
  lib: 'geo',
  namespace: 'geo',
  iosImpl: NativeImpl.swift,
  sourceUri: 'geo.native.dart',
  structs: [
    BridgeStruct(
      name: 'Point',
      packed: false,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
          isNamed: false,
          isRequired: true,
        ),
        BridgeField(
          name: 'y',
          type: BridgeType(name: 'double'),
          isNamed: false,
          isRequired: true,
        ),
      ],
    ),
  ],
  functions: [],
);

/// Struct with named optional parameters: `Config({this.debug = false, required this.name})`.
/// toDart() must emit `Config(debug: val, name: val)` — named args regardless of required/optional.
BridgeSpec namedOptionalStructSpec() => BridgeSpec(
  dartClassName: 'ConfigModule',
  lib: 'config_module',
  namespace: 'config_module',
  iosImpl: NativeImpl.swift,
  sourceUri: 'config_module.native.dart',
  structs: [
    BridgeStruct(
      name: 'Config',
      packed: false,
      fields: [
        BridgeField(
          name: 'name',
          type: BridgeType(name: 'String'),
          isNamed: true,
          isRequired: true,
        ),
        BridgeField(
          name: 'debug',
          type: BridgeType(name: 'bool'),
          isNamed: true,
          isRequired: false,
        ),
        BridgeField(
          name: 'level',
          type: BridgeType(name: 'int'),
          isNamed: true,
          isRequired: false,
        ),
      ],
    ),
  ],
  functions: [],
);

/// Mixed-param struct: some positional required, then some named required/optional.
/// e.g. `Rect(this.x, this.y, {required this.width, this.height = 0.0})`.
/// toDart() must emit positional args first, named args after.
BridgeSpec mixedParamsStructSpec() => BridgeSpec(
  dartClassName: 'Layout',
  lib: 'layout',
  namespace: 'layout',
  iosImpl: NativeImpl.swift,
  sourceUri: 'layout.native.dart',
  structs: [
    BridgeStruct(
      name: 'Rect',
      packed: false,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
          isNamed: false,
          isRequired: true,
        ),
        BridgeField(
          name: 'y',
          type: BridgeType(name: 'double'),
          isNamed: false,
          isRequired: true,
        ),
        BridgeField(
          name: 'width',
          type: BridgeType(name: 'double'),
          isNamed: true,
          isRequired: true,
        ),
        BridgeField(
          name: 'height',
          type: BridgeType(name: 'double'),
          isNamed: true,
          isRequired: false,
        ),
      ],
    ),
  ],
  functions: [],
);

/// Nested struct scenario where the *nested* type itself uses positional params.
/// Parent is named-required; nested `Vec2` is positional.
BridgeSpec nestedPositionalChildSpec() => BridgeSpec(
  dartClassName: 'NestedModule',
  lib: 'nested_module',
  namespace: 'nested_module',
  iosImpl: NativeImpl.swift,
  sourceUri: 'nested_module.native.dart',
  structs: [
    BridgeStruct(
      name: 'Vec2',
      packed: false,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
          isNamed: false,
          isRequired: true,
        ),
        BridgeField(
          name: 'y',
          type: BridgeType(name: 'double'),
          isNamed: false,
          isRequired: true,
        ),
      ],
    ),
    BridgeStruct(
      name: 'Line',
      packed: false,
      fields: [
        BridgeField(
          name: 'start',
          type: BridgeType(name: 'Vec2'),
          isNamed: true,
          isRequired: true,
        ),
        BridgeField(
          name: 'end',
          type: BridgeType(name: 'Vec2'),
          isNamed: true,
          isRequired: true,
        ),
      ],
    ),
  ],
  functions: [],
);

/// Spec modelling the nitro_ar scenario:
///   - Vector3     (flat double fields — will appear as nested)
///   - Quaternion  (flat double fields — will appear as nested)
///   - PackageDimensions (contains Vector3 and Quaternion as struct fields)
/// Used to verify nested @HybridStruct code generation across all targets.
BridgeSpec nestedStructSpec() => BridgeSpec(
  dartClassName: 'ArModule',
  lib: 'ar_module',
  namespace: 'ar_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'ar_module.native.dart',
  structs: [
    BridgeStruct(
      name: 'Vector3',
      packed: false,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'y',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'z',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
    BridgeStruct(
      name: 'Quaternion',
      packed: false,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'y',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'z',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'w',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
    BridgeStruct(
      name: 'PackageDimensions',
      packed: false,
      fields: [
        BridgeField(
          name: 'length',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'width',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'height',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'confidence',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'center',
          type: BridgeType(name: 'Vector3'),
        ),
        BridgeField(
          name: 'rotation',
          type: BridgeType(name: 'Quaternion'),
        ),
      ],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'detectPackage',
      cSymbol: 'ar_module_detect_package',
      isAsync: false,
      returnType: BridgeType(name: 'PackageDimensions'),
      params: [],
    ),
  ],
);

/// Spec for deep nesting: A → B → C, all @HybridStruct.
/// Verifies the generator handles multi-level nesting (each level treats the
/// next as a nested struct pointer, not void*).
BridgeSpec deeplyNestedStructSpec() => BridgeSpec(
  dartClassName: 'DeepModule',
  lib: 'deep_module',
  namespace: 'deep_module',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'deep_module.native.dart',
  structs: [
    BridgeStruct(
      name: 'Leaf',
      packed: false,
      fields: [
        BridgeField(
          name: 'val',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
    BridgeStruct(
      name: 'Mid',
      packed: false,
      fields: [
        BridgeField(
          name: 'leaf',
          type: BridgeType(name: 'Leaf'),
        ),
        BridgeField(
          name: 'count',
          type: BridgeType(name: 'int'),
        ),
      ],
    ),
    BridgeStruct(
      name: 'Root',
      packed: false,
      fields: [
        BridgeField(
          name: 'mid',
          type: BridgeType(name: 'Mid'),
        ),
        BridgeField(
          name: 'label',
          type: BridgeType(name: 'String'),
        ),
      ],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'getRoot',
      cSymbol: 'deep_module_get_root',
      isAsync: false,
      returnType: BridgeType(name: 'Root'),
      params: [],
    ),
  ],
);

/// Same as [cppStreamSpec] but the stream item type is a struct (not a
/// primitive), so the generated unpack must malloc then free the pointer.
BridgeSpec cppStreamStructSpec() => BridgeSpec(
  dartClassName: 'Lidar',
  lib: 'lidar',
  namespace: 'lidar_module',
  iosImpl: NativeImpl.cpp,
  androidImpl: NativeImpl.cpp,
  sourceUri: 'lidar.native.dart',
  structs: [
    BridgeStruct(
      name: 'LidarPoint',
      packed: true,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'y',
          type: BridgeType(name: 'double'),
        ),
        BridgeField(
          name: 'z',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
  streams: [
    BridgeStream(
      dartName: 'points',
      registerSymbol: 'lidar_register_points_stream',
      releaseSymbol: 'lidar_release_points_stream',
      itemType: BridgeType(name: 'LidarPoint'),
      backpressure: Backpressure.dropLatest,
    ),
  ],
);

// ── Optional / default param helpers ─────────────────────────────────────────

BridgeSpec optionalBoolParamSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'run',
      cSymbol: 'mod_run',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'flag',
          type: BridgeType(name: 'bool?'),
          isNamed: true,
          isOptional: true,
        ),
      ],
    ),
  ],
);

BridgeSpec optionalDoubleParamSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'run',
      cSymbol: 'mod_run',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'd',
          type: BridgeType(name: 'double?'),
          isNamed: true,
          isOptional: true,
        ),
      ],
    ),
  ],
);

/// Spec with `{int x = 5}` — non-nullable int with a defaultLiteral (Bug 5.1 fix).
BridgeSpec defaultIntParamSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'connect',
      cSymbol: 'mod_connect',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'x',
          type: BridgeType(name: 'int'),
          isNamed: true,
          isOptional: true,
          defaultLiteral: '5',
        ),
      ],
    ),
  ],
);

/// Spec with `{Quality quality = Quality.normal}` — Bug 5.2: enum default.
BridgeSpec defaultEnumParamSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  enums: [
    BridgeEnum(name: 'Quality', startValue: 0, values: ['low', 'normal', 'high']),
  ],
  functions: [
    BridgeFunction(
      dartName: 'print',
      cSymbol: 'mod_print',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'quality',
          type: BridgeType(name: 'Quality'),
          isNamed: true,
          isOptional: true,
          defaultLiteral: 'Quality.normal',
        ),
      ],
    ),
  ],
);

// ── Async return type helpers ─────────────────────────────────────────────────

BridgeSpec asyncUint8ListReturnSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'getData',
      cSymbol: 'mod_get_data',
      isAsync: true,
      returnType: BridgeType(name: 'Uint8List', isFuture: true),
      params: [],
    ),
  ],
);

BridgeSpec asyncStructReturnSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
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
  functions: [
    BridgeFunction(
      dartName: 'fetch',
      cSymbol: 'mod_fetch',
      isAsync: true,
      returnType: BridgeType(name: 'Reading', isFuture: true),
      params: [],
    ),
  ],
);

// ── Nullable param helpers ────────────────────────────────────────────────────

BridgeSpec nullableStructParamSpec() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  structs: [
    BridgeStruct(
      name: 'Foo',
      packed: false,
      fields: [
        BridgeField(
          name: 'x',
          type: BridgeType(name: 'double'),
        ),
      ],
    ),
  ],
  functions: [
    BridgeFunction(
      dartName: 'fn',
      cSymbol: 'mod_fn',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'x',
          type: BridgeType(name: 'Foo?', isNullable: true),
        ),
      ],
    ),
  ],
);

// ── TypedData param helper ────────────────────────────────────────────────────

BridgeSpec typedDataParamSpec(String typeName) => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'send',
      cSymbol: 'mod_send',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'x',
          type: BridgeType(name: typeName),
        ),
      ],
    ),
  ],
);

/// TypedData variants and their expected C++ element types (used in loop-style tests).
const typedDataCppMappings = [
  ('Uint8List', 'std::vector<uint8_t>'),
  ('Int8List', 'std::vector<int8_t>'),
  ('Int16List', 'std::vector<int16_t>'),
  ('Int32List', 'std::vector<int32_t>'),
  ('Uint16List', 'std::vector<uint16_t>'),
  ('Uint32List', 'std::vector<uint32_t>'),
  ('Float32List', 'std::vector<float>'),
  ('Float64List', 'std::vector<double>'),
  ('Int64List', 'std::vector<int64_t>'),
  ('Uint64List', 'std::vector<uint64_t>'),
];

/// Minimal BridgeSpec for a stream of [itemTypeName] items.
BridgeSpec streamSpec(String itemTypeName, {Backpressure backpressure = Backpressure.dropLatest}) => BridgeSpec(
  dartClassName: 'Streamer',
  lib: 'streamer',
  namespace: 'streamer',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'streamer.native.dart',
  streams: [
    BridgeStream(
      dartName: 'events',
      registerSymbol: 'streamer_register_events_stream',
      releaseSymbol: 'streamer_release_events_stream',
      itemType: BridgeType(name: itemTypeName),
      backpressure: backpressure,
    ),
  ],
);

/// Non-nullable named param with no default — triggers W001 in SpecValidator.
BridgeSpec specWithDefaultlessIntNamedParam() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  functions: [
    BridgeFunction(
      dartName: 'connect',
      cSymbol: 'mod_connect',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'timeout',
          type: BridgeType(name: 'int'),
          isNamed: true,
          isOptional: true,
        ),
      ],
    ),
  ],
);

/// Named enum param with no default — triggers W002 in SpecValidator.
BridgeSpec specWithEnumNamedParam() => BridgeSpec(
  dartClassName: 'Mod',
  lib: 'mod',
  namespace: 'mod',
  iosImpl: NativeImpl.swift,
  androidImpl: NativeImpl.kotlin,
  sourceUri: 'mod.native.dart',
  enums: [
    BridgeEnum(name: 'Quality', startValue: 0, values: ['low', 'normal', 'high']),
  ],
  functions: [
    BridgeFunction(
      dartName: 'print',
      cSymbol: 'mod_print',
      isAsync: false,
      returnType: BridgeType(name: 'void'),
      params: [
        BridgeParam(
          name: 'quality',
          type: BridgeType(name: 'Quality'),
          isNamed: true,
          isOptional: true,
        ),
      ],
    ),
  ],
);
