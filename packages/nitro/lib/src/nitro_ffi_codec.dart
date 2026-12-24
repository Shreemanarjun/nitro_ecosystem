import 'nitro_nullable.dart';
import 'shared/nitro_wire_codec.dart';

/// Native-facing name for the one cross-platform custom-type codec contract.
/// It is [NitroWireCodec] (byte-oriented) on every target, so a single codec
/// implementation works on Dart FFI and web.
abstract class NitroFfiCodec<T extends Object> extends NitroWireCodec<T> {
  const NitroFfiCodec();
}

/// Built-in codec for [int?] — backed by [NitroOptInt64].
class NitroIntCodec extends NitroIntWireCodec {
  const NitroIntCodec();
}

/// Built-in codec for [double?] — backed by [NitroOptFloat64].
class NitroDoubleCodec extends NitroDoubleWireCodec {
  const NitroDoubleCodec();
}

/// Built-in codec for [bool?] — backed by [NitroOptBool].
class NitroBoolCodec extends NitroBoolWireCodec {
  const NitroBoolCodec();
}
