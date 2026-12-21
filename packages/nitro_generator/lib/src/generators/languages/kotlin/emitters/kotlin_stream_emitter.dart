import '../../../../bridge_spec.dart';
import '../../../code_writer.dart';
import 'kotlin_map_emitter.dart';
import 'kotlin_type_mapper.dart';

/// Emits stream registration/release `_call` methods and the `emit_*` external
/// JNI declarations for a single [BridgeStream].
class KotlinStreamEmitter {
  static void emit(CodeWriter writer, BridgeStream stream, KotlinTypeMapper mapper, BridgeSpec spec) {
    // Every mode posts per item — Backpressure.batch is coalesced by the C bridge.
    // For nullable primitive types, Kotlin boxed types (Long?, Double?, Boolean?) map to
    // JNI jobject — the C bridge checks for nullptr to post kNull to the Dart port.
    // Variant items are encoded as ByteArray (same wire format as records).
    final isNullable = stream.itemType.isNullable || stream.itemType.name.endsWith('?');
    final base = bareTypeName(stream.itemType.name);
    final isFramedBytes =
        stream.itemType.isMap ||
        stream.itemType.isAnyMap ||
        stream.itemType.isRecord ||
        mapper.variantNames.contains(base);
    final String itemKt;
    if (isFramedBytes) {
      // @HybridRecord / @NitroVariant / Map / NitroAnyMap cross as framed
      // ByteArray; nullable keeps `?` so null reaches JNI as nullptr.
      itemKt = isNullable ? 'ByteArray?' : 'ByteArray';
    } else {
      final mapped = mapper.type(stream.itemType.name, bridgeType: stream.itemType);
      itemKt = isNullable && !mapped.endsWith('?') ? '$mapped?' : mapped;
    }
    final itemExpr = _itemExpr(stream, mapper, spec);
    writer.line('    @JvmStatic external fun emit_${stream.dartName}(dartPort: Long, item: $itemKt): Boolean');
    writer.blankLine();

    writer.line('    @JvmStatic fun ${stream.registerSymbol}_call(instanceId: Long, dartPort: Long) {');
    writer.line('        val impl = _implementations[instanceId] ?: return');
    writer.line('        _streamJobs[Pair("${stream.dartName}", dartPort)] = CoroutineScope(Dispatchers.Default).launch(start = CoroutineStart.UNDISPATCHED) {');

    if (stream.isBufferDrop) {
      _emitBufferDropCollect(writer, stream, itemExpr);
    } else if (stream.isBlock) {
      _emitBlockCollect(writer, stream, itemExpr);
    } else {
      _emitDropLatestCollect(writer, stream, itemExpr);
    }

    writer.line('        }');
    writer.line('    }');
    writer.line('    @JvmStatic fun ${stream.releaseSymbol}_call(dartPort: Long) {');
    writer.line('        _streamJobs.remove(Pair("${stream.dartName}", dartPort))?.cancel()');
    writer.line('    }');
  }

  /// Backpressure.bufferDrop: ring buffer of [batchMaxSize] items; oldest item is
  /// dropped when the buffer is full. Uses Kotlin Flow's BufferOverflow.DROP_OLDEST.
  /// Expression that converts one collected Flow item into the value the
  /// external `emit_*` JNI method expects. Maps/AnyMaps/records/variants are
  /// encoded to ByteArray here; scalars/structs/ids pass through.
  static String _itemExpr(BridgeStream stream, KotlinTypeMapper mapper, BridgeSpec spec) {
    final base = bareTypeName(stream.itemType.name);
    final isNullable = stream.itemType.isNullable || stream.itemType.name.endsWith('?');
    if (stream.itemType.isMap || stream.itemType.isAnyMap) {
      return KotlinMapEmitter.encodeExpr(stream.itemType, spec, 'item');
    }
    if (stream.itemType.isPlainRecord || mapper.variantNames.contains(base) || mapper.recordNames.contains(base)) {
      return 'item${isNullable ? '?' : ''}.encode()';
    }
    return 'item';
  }

  static void _emitBufferDropCollect(CodeWriter writer, BridgeStream stream, String itemExpr) {
    final bufferCap = stream.batchMaxSize;
    writer.line('            impl.${stream.dartName}');
    writer.line('                .buffer(capacity = $bufferCap, onBufferOverflow = kotlinx.coroutines.channels.BufferOverflow.DROP_OLDEST)');
    writer.line('                .collect { item ->');
    writer.line('                    if (!emit_${stream.dartName}(dartPort, $itemExpr)) {');
    writer.line('                        _streamJobs.remove(Pair("${stream.dartName}", dartPort))?.cancel()');
    writer.line('                        return@collect');
    writer.line('                    }');
    writer.line('                }');
  }

  /// Backpressure.block: bounded buffer of [batchMaxSize] items with SUSPEND overflow.
  /// When the buffer is full, the upstream producer coroutine is suspended until
  /// a slot is available — providing true backpressure without data loss.
  static void _emitBlockCollect(CodeWriter writer, BridgeStream stream, String itemExpr) {
    final bufferCap = stream.batchMaxSize;
    writer.line('            impl.${stream.dartName}');
    writer.line('                .buffer(capacity = $bufferCap)');
    writer.line('                .collect { item ->');
    writer.line('                    if (!emit_${stream.dartName}(dartPort, $itemExpr)) {');
    writer.line('                        _streamJobs.remove(Pair("${stream.dartName}", dartPort))?.cancel()');
    writer.line('                        return@collect');
    writer.line('                    }');
    writer.line('                }');
  }

  static void _emitDropLatestCollect(CodeWriter writer, BridgeStream stream, String itemExpr) {
    // Nullable primitives (Long?, Double?, Boolean?) auto-box in Kotlin and arrive
    // at the C JNI bridge as jobject — the C layer checks nullptr and posts kNull.
    // Framed items are encoded by _itemExpr before emit.
    writer.line('            impl.${stream.dartName}.collect { item -> ');
    writer.line('                if (!emit_${stream.dartName}(dartPort, $itemExpr)) {');
    writer.line('                    _streamJobs.remove(Pair("${stream.dartName}", dartPort))?.cancel()');
    writer.line('                    return@collect');
    writer.line('                }');
    writer.line('            }');
  }
}
