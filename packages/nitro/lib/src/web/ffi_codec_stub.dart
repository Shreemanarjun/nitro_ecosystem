import 'dart:typed_data';

import '../shared/nitro_wire_codec.dart';

/// Web-visible [NitroFfiCodec]. It is the same byte-oriented contract as
/// [NitroWireCodec]; methods throw until overridden so a spec that merely
/// declares a codec class still compiles on both targets.
class NitroFfiCodec<T extends Object> extends NitroWireCodec<T> {
  const NitroFfiCodec();

  @override
  int get encodedSize => throw UnsupportedError('$runtimeType must override encodedSize');

  @override
  void write(ByteData out, int byteOffset, T? value) => throw UnsupportedError('$runtimeType must override write');

  @override
  T? read(ByteData bytes, int byteOffset) => throw UnsupportedError('$runtimeType must override read');
}
