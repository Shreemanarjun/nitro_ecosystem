import '../../../bridge_spec.dart';
import '../../code_writer.dart';
import '../../enum_generator.dart';
import '../../generator_metadata.dart';
import '../../record_generator.dart';
import '../../struct_generator.dart';
import 'emitters/kotlin_callback_emitter.dart';
import 'emitters/kotlin_function_emitter.dart';
import 'emitters/kotlin_map_emitter.dart';
import 'emitters/kotlin_property_emitter.dart';
import 'emitters/kotlin_stream_emitter.dart';
import 'emitters/kotlin_type_mapper.dart';
import 'emitters/kotlin_variant_emitter.dart';

class KotlinGenerator {
  static String generate(BridgeSpec spec) {
    KotlinTypeMapper.importedTypeLibs = spec.importedTypeLibs;
    if (spec.isTypeOnly) return _generateTypeOnly(spec);
    if (spec.androidImpl == null) {
      return '${generatedFileHeader('//', sourceUri: spec.sourceUri, sourceHash: spec.sourceHash)}\n'
          '// Android not targeted — no Kotlin bridge generated.\n';
    }

    final writer = CodeWriter();
    final mapper = KotlinTypeMapper.fromSpec(spec);
    final hasStreams = spec.streams.isNotEmpty;
    final hasBatchStreams = spec.streams.any((s) => s.isBatch);
    final hasAsyncFunctions = spec.functions.any((f) => f.isAsync || f.isNativeAsync);
    final hasNativeAsync = spec.functions.any((f) => f.isNativeAsync);

    // ── File header & imports ──────────────────────────────────────────────
    writer.raw(generatedFileHeader('//', sourceUri: spec.sourceUri, sourceHash: spec.sourceHash));
    writer.line('package nitro.${spec.lib.replaceAll('-', '_')}_module');
    writer.blankLine();
    writer.line('import android.app.Activity');
    writer.line('import android.content.Context');
    writer.line('import androidx.annotation.Keep');
    if (hasStreams) {
      writer.line('import kotlinx.coroutines.flow.Flow');
      writer.line('import kotlinx.coroutines.launch');
      writer.line('import kotlinx.coroutines.CoroutineScope');
      writer.line('import kotlinx.coroutines.CoroutineStart');
      writer.line('import kotlinx.coroutines.Dispatchers');
      if (hasBatchStreams) writer.line('import kotlinx.coroutines.sync.withLock');
      final hasBufferedStreams = spec.streams.any((s) => s.isBufferDrop || s.isBlock);
      if (hasBufferedStreams) writer.line('import kotlinx.coroutines.flow.buffer');
    }
    if (hasAsyncFunctions) writer.line('import kotlinx.coroutines.runBlocking');
    // Shared types from other .native.dart files live in their own package.
    for (final imp in spec.importedSpecs) {
      writer.line('import nitro.${imp.lib}_module.*');
    }
    writer.blankLine();

    // ── Type declarations (enums / structs / records / variants) ──────────────────────
    final kotlinEnums = EnumGenerator.generateKotlin(spec);
    if (kotlinEnums.isNotEmpty) writer.raw(kotlinEnums);

    final kotlinStructs = StructGenerator.generateKotlin(spec);
    if (kotlinStructs.isNotEmpty) writer.raw(kotlinStructs);

    final kotlinRecords = RecordGenerator.generateKotlin(spec);
    if (kotlinRecords.isNotEmpty) writer.raw(kotlinRecords);

    // Emit @NitroVariant sealed class declarations in the bridge file.
    // Also emit RecordReader/RecordWriter helper classes needed by variant encode/decode.
    final hasVariants = spec.localVariants.isNotEmpty;
    final hasVariantBridge =
        spec.functions.any((f) {
          final ret = bareTypeName(f.returnType.name);
          return spec.isVariantName(ret) || f.params.any((p) => spec.isVariantName(bareTypeName(p.type.name)));
        }) ||
        spec.streams.any((s) => spec.isVariantName(bareTypeName(s.itemType.name)));
    if (hasVariants) {
      final varWriter = CodeWriter();
      for (final variant in spec.localVariants) {
        KotlinVariantEmitter.emit(varWriter, variant, KotlinTypeMapper.fromSpec(spec));
      }
      writer.raw(varWriter.toString());
    }
    // Emit RecordReader/RecordWriter Kotlin helper classes whenever a variant
    // is declared locally, not only when a function names it directly: the
    // sealed class and Map<String, Variant> codecs use both classes too.
    final hasResultFunctions = spec.functions.any((f) => f.isResult);
    final usesMaps = KotlinMapEmitter.usesMaps(spec);
    final needsRecordTypes = hasVariants || hasVariantBridge;
    if (needsRecordTypes || hasResultFunctions || usesMaps) {
      _emitKotlinBridgeHelpers(
        writer,
        hasVariantBridge: needsRecordTypes,
        hasResult: hasResultFunctions,
        emitRecordHelpers: spec.nativeRecordTypes.isEmpty && (needsRecordTypes || usesMaps),
      );
    }
    if (usesMaps) KotlinMapEmitter.emitHelpers(writer, spec);

    // Emit NitroAnyMap binary codec helper when any function or stream uses
    // NitroAnyMap.
    final hasAnyMap =
        spec.functions.any((f) => f.returnType.isAnyMap || f.params.any((p) => p.type.isAnyMap)) ||
        spec.properties.any((p) => p.type.isAnyMap) ||
        spec.streams.any((s) => s.itemType.isAnyMap) ||
        spec.structs.any((st) => st.fields.any((f) => f.type.isAnyMap || bareTypeName(f.type.name) == 'NitroAnyMap'));
    if (hasAnyMap) {
      _emitKotlinAnyMapHelper(writer);
    }

    // ── Interface ──────────────────────────────────────────────────────────
    writer.line('/**');
    writer.line(' * Contract for the [${spec.dartClassName}] module.');
    writer.line(' * Implement this in your Kotlin source code.');
    writer.line(' * Nitro may call this implementation from any JNI thread.');
    writer.line(' * Keep mutable state thread-safe or marshal work onto your own dispatcher.');
    writer.line(' */');
    writer.line('interface Hybrid${spec.dartClassName}Spec {');
    writer.line('    val applicationContext: Context get() = ${spec.dartClassName}JniBridge.applicationContext');
    writer.line('    val activity: Activity? get() = ${spec.dartClassName}JniBridge.activity');
    writer.blankLine();
    writer.line('    // Optional lifecycle hooks — override only what you need.');
    writer.line('    fun onAttached() {}');
    writer.line('    fun onDetached() {}');
    writer.line('    fun onActivityAttached(activity: Activity) {}');
    writer.line('    fun onActivityDetached() {}');
    writer.blankLine();

    for (final func in spec.functions) {
      if (func.lineNumber != null) {
        writer.line('    // source: ${spec.sourceUri.split('/').last}:${func.lineNumber}');
      }
      final retType = mapper.functionRetType(func);
      final params = func.params.map((p) => '${p.name}: ${mapper.paramType(p)}').join(', ');
      final suspend = (func.isAsync || func.isNativeAsync) ? 'suspend ' : '';
      // Kotlin has no `suspend val`: an async getter is a plain val the bridge
      // evaluates on its executor, like the method form's runBlocking body.
      writer.line(func.isGetter ? '    val ${func.dartName}: $retType' : '    ${suspend}fun ${func.dartName}($params): $retType');
    }

    for (final prop in spec.properties) {
      final kt = mapper.propertyType(prop.type.name);
      if (prop.hasSetter) {
        writer.line('    var ${prop.dartName}: $kt');
      } else {
        writer.line('    val ${prop.dartName}: $kt');
      }
    }

    for (final stream in spec.streams) {
      final itemType = mapper.type(stream.itemType.name, bridgeType: stream.itemType);
      final isNullable = stream.itemType.isNullable || stream.itemType.name.endsWith('?');
      final nullable = isNullable ? '?' : '';
      writer.line('    val ${stream.dartName}: Flow<$itemType$nullable>');
    }

    writer.line('}');
    writer.blankLine();

    // ── JNI Bridge object ──────────────────────────────────────────────────
    writer.line('@Keep');
    writer.line('object ${spec.dartClassName}JniBridge {');
    // Factory pattern (like RN Nitro's HybridObjectRegistry):
    //   registerFactory { -> Impl() }  — called once at plugin startup (type-level)
    //   create_instance_call(key)      — called by Dart on first getInstance(key)
    //   destroy_instance_call(id)      — called by Dart from dispose()
    //
    // All JNI _call methods use Long instanceId for zero per-call overhead.
    writer.line('    private val _implementations = java.util.concurrent.ConcurrentHashMap<Long, Hybrid${spec.dartClassName}Spec>()');
    writer.line('    private val _idCounter = java.util.concurrent.atomic.AtomicLong(1)');
    writer.line('    private const val _kInstanceScope = ${spec.anyNativeObjectScope}L');
    writer.line('    private const val _kInstanceLocalMask = (1L shl 37) - 1');
    writer.line('    private var _factory: (() -> Hybrid${spec.dartClassName}Spec)? = null');
    if (hasNativeAsync) {
      // Only @nitroNativeAsync needs a dispatch executor (Dart calls it from the
      // UI thread and expects an immediate return). @nitroAsync already arrives
      // on a dedicated bridge/isolate worker thread and runs runBlocking inline.
      // Daemon threads so an idle bridge pool never keeps a test/JVM process alive.
      writer.line('    private val _asyncExecutor = java.util.concurrent.Executors.newCachedThreadPool(');
      writer.line('        java.util.concurrent.ThreadFactory { runnable ->');
      writer.line('            Thread(runnable, "nitro-async").apply { isDaemon = true }');
      writer.line('        }');
      writer.line('    )');
    }
    writer.blankLine();
    writer.line('    lateinit var applicationContext: Context');
    writer.line('        private set');
    writer.blankLine();
    writer.line('    var activity: Activity? = null');
    writer.line('        private set');
    writer.blankLine();
    // Zero-copy direct-buffer pool. Every @zeroCopy TypedData return used to
    // allocateDirect() a fresh block whose native memory is only reclaimed once
    // Dart's finalizer drops the JNI global ref AND the JVM then collects the
    // ByteBuffer. At a high call rate that churn fragments ART's malloc_space
    // until a small allocation fails with plenty of free memory (#48).
    //
    // A buffer re-enters the pool from the release path — after Dart is done
    // with it — so a pooled buffer is never aliased by a live Dart view.
    // Keyed by exact capacity because the bridge reads the payload length from
    // GetDirectBufferCapacity; a larger buffer would report the wrong length.
    writer.line('    private val _zeroCopyPool = java.util.concurrent.ConcurrentHashMap<Int, java.util.concurrent.ArrayBlockingQueue<java.nio.ByteBuffer>>()');
    writer.line('    private const val _kZeroCopyPoolPerSize = 8');
    writer.blankLine();
    writer.line('    /// Borrows a direct buffer of exactly [size] bytes, reusing a released one');
    writer.line('    /// when available. Use this instead of allocateDirect() for @zeroCopy');
    writer.line('    /// returns. Bounded and non-blocking — it never makes a caller wait.');
    writer.line('    @JvmStatic fun acquireZeroCopyBuffer(size: Int): java.nio.ByteBuffer {');
    writer.line('        val reused = _zeroCopyPool[size]?.poll()');
    writer.line('        if (reused != null) { reused.clear(); return reused }');
    writer.line('        return java.nio.ByteBuffer.allocateDirect(size).order(java.nio.ByteOrder.nativeOrder())');
    writer.line('    }');
    writer.blankLine();
    writer.line('    /// Called from the native release path once Dart has released the view.');
    writer.line('    /// offer() drops the buffer when the pool is full, so memory stays bounded.');
    writer.line('    @JvmStatic fun releaseZeroCopyBuffer(buf: java.nio.ByteBuffer) {');
    writer.line('        if (!buf.isDirect) return');
    writer.line('        _zeroCopyPool.computeIfAbsent(buf.capacity()) {');
    writer.line('            java.util.concurrent.ArrayBlockingQueue(_kZeroCopyPoolPerSize)');
    writer.line('        }.offer(buf)');
    writer.line('    }');
    writer.blankLine();
    writer.line('    @JvmStatic external fun initialize(bridgeClass: Class<*>)');
    writer.line('    @JvmStatic external fun registerClass(bridgeClass: Class<*>)');
    writer.blankLine();
    // registerFactory: called once at plugin startup. Equivalent to
    // HybridObjectRegistry::registerHybridObjectConstructor in RN Nitro.
    // Only pins the bridge class; the full JNI method/struct ID cache runs
    // lazily on the first native call (GetEnv → nitro_cache_jni_ids).
    writer.line('    fun registerFactory(factory: () -> Hybrid${spec.dartClassName}Spec, context: Context) {');
    writer.line('        applicationContext = context');
    writer.line('        _factory = factory');
    writer.line('        if (_implementations.isEmpty()) { registerClass(this::class.java) }');
    writer.line('    }');
    if (spec.entryPoints.isNotEmpty) {
      writer.blankLine();
      writer.line('    // ── @NitroEntryPoint: headless engines started by the C bridge ──────────');
      writer.line('    private val _bgEngines = java.util.concurrent.ConcurrentHashMap<Long, io.flutter.embedding.engine.FlutterEngine>()');
      writer.line('    private val _bgCallbacks = java.util.concurrent.ConcurrentHashMap<Long, (Long, String?) -> Unit>()');
      writer.line('    private val _bgFinished = java.util.concurrent.ConcurrentHashMap<Long, String>()');
      writer.line('    private val _bgMain = android.os.Handler(android.os.Looper.getMainLooper())');
      writer.line('    private var _bgGroup: io.flutter.embedding.engine.FlutterEngineGroup? = null');
      writer.line('    private const val _bgNoError = "\\u0000ok"');
      writer.line('    @JvmStatic external fun nitroBgFail(jobId: Long, error: String)');
      writer.blankLine();
      writer.line('    /// Called by the C bridge (any thread) for a job: starts a headless engine at');
      writer.line('    /// the generated entry wrapper, passing the job id as the entrypoint argument');
      writer.line('    /// so that engine takes exactly that job. Engines are spawned from one');
      writer.line('    /// FlutterEngineGroup — they share the VM, snapshot and font/GPU context, so');
      writer.line('    /// N concurrent jobs cost N isolates, not N engines from scratch.');
      writer.line('    @Keep @JvmStatic fun nitroBgStart(entry: String, jobId: Long) {');
      writer.line('        _bgMain.post {');
      writer.line('            try {');
      writer.line('                val loader = io.flutter.FlutterInjector.instance().flutterLoader()');
      writer.line('                if (!loader.initialized()) {');
      writer.line('                    loader.startInitialization(applicationContext)');
      writer.line('                    loader.ensureInitializationComplete(applicationContext, null)');
      writer.line('                }');
      writer.line('                val group = _bgGroup ?: io.flutter.embedding.engine.FlutterEngineGroup(applicationContext).also { _bgGroup = it }');
      writer.line('                val options = io.flutter.embedding.engine.FlutterEngineGroup.Options(applicationContext)');
      writer.line('                    .setDartEntrypoint(io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint(');
      writer.line("                        loader.findAppBundlePath(), \"${spec.entryPointLibraryUri}\", \"nitroEntry_\" + entry))");
      writer.line('                    .setDartEntrypointArgs(listOf(jobId.toString()))');
      writer.line('                _bgEngines[jobId] = group.createAndRunEngine(options)');
      writer.line('            } catch (t: Throwable) {');
      writer.line('                _bgEngines.remove(jobId)?.destroy()');
      writer.line('                nitroBgFail(jobId, "background engine start failed: " + t)');
      writer.line('            }');
      writer.line('        }');
      writer.line('    }');
      writer.blankLine();
      writer.line('    @JvmStatic external fun nitroBgRunString(entry: String, text: String): Long');
      writer.blankLine();
      writer.line('    /// Native-initiated background job — a WorkManager worker, a BroadcastReceiver,');
      writer.line('    /// a push handler — with no Flutter UI running. The entry must take a single');
      writer.line('    /// String; whatever it persists is the result. Returns the job id, or -1 when');
      writer.line('    /// no engine could be started. [onDone] runs on the main thread once the job');
      writer.line('    /// finished: `error` is null on success, else the thrown error\'s text (also');
      writer.line('    /// logged under the "Nitro" tag).');
      writer.line('    @JvmStatic @JvmOverloads fun runInBackground(context: Context, entry: String, text: String, onDone: ((jobId: Long, error: String?) -> Unit)? = null): Long {');
      writer.line('        if (!::applicationContext.isInitialized) applicationContext = context.applicationContext');
      writer.line("        System.loadLibrary(\"${spec.lib.replaceAll('-', '_')}\")");
      writer.line('        initialize(this::class.java)');
      writer.line('        val id = nitroBgRunString(entry, text)');
      writer.line('        if (id < 0 || onDone == null) return id');
      writer.line('        _bgCallbacks[id] = onDone');
      writer.line('        // The job may already have finished (fast entry): deliver now.');
      writer.line('        val early = _bgFinished.remove(id)');
      writer.line('        if (early != null && _bgCallbacks.remove(id) != null) _bgMain.post { onDone(id, if (early == _bgNoError) null else early) }');
      writer.line('        return id');
      writer.line('    }');
      writer.blankLine();
      writer.line('    /// Blocking form for workers (WorkManager, JobIntentService): returns once the');
      writer.line('    /// job finished, with `null` on success or the error text on failure / timeout /');
      writer.line('    /// no host. Must not be called on the main thread — the engine starts there.');
      writer.line('    @JvmStatic @JvmOverloads fun runInBackgroundAndWait(context: Context, entry: String, text: String, timeoutMs: Long = 30_000L): String? {');
      writer.line('        check(android.os.Looper.myLooper() != android.os.Looper.getMainLooper()) { "runInBackgroundAndWait must not be called on the main thread" }');
      writer.line('        val latch = java.util.concurrent.CountDownLatch(1)');
      writer.line('        var result: String? = null');
      writer.line('        val id = runInBackground(context, entry, text) { _, error -> result = error; latch.countDown() }');
      writer.line('        if (id < 0) return "no background host: could not start an engine for " + entry');
      writer.line('        return if (latch.await(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)) result else "timeout after " + timeoutMs + "ms waiting for " + entry');
      writer.line('    }');
      writer.blankLine();
      writer.line('    /// Headless engines currently alive for this library\'s jobs.');
      writer.line('    @JvmStatic fun activeBackgroundEngines(): Int = _bgEngines.size');
      writer.blankLine();
      writer.line('    /// The job finished (result already posted, or it failed with [error]): tear');
      writer.line('    /// the engine down and notify a native completion callback, if any.');
      writer.line('    @Keep @JvmStatic fun nitroBgDone(jobId: Long, error: String?) {');
      writer.line('        if (error != null) android.util.Log.e("Nitro", "background job " + jobId + " failed: " + error)');
      writer.line('        _bgMain.post {');
      writer.line('            _bgEngines.remove(jobId)?.destroy()');
      writer.line('            val cb = _bgCallbacks.remove(jobId)');
      writer.line('            if (cb != null) {');
      writer.line('                cb(jobId, error)');
      writer.line('            } else {');
      writer.line('                if (_bgFinished.size > 256) _bgFinished.clear()');
      writer.line('                _bgFinished[jobId] = error ?: _bgNoError');
      writer.line('            }');
      writer.line('        }');
      writer.line('    }');
    }
    writer.blankLine();
    // create_instance_call: invoked via JNI when Dart calls getInstance(key) for the first time.
    // Creates a new impl via the factory, assigns a unique Long id, and returns it to Dart.
    writer.line('    @JvmStatic');
    writer.line('    fun create_instance_call(key: String): Long {');
    writer.line('        val factory = _factory ?: throw IllegalStateException(');
    writer.line('            "${spec.dartClassName}: no factory registered. Call registerFactory() in onAttachedToEngine().")');
    writer.line('        val local = _idCounter.getAndIncrement()');
    writer.line('        if (local > _kInstanceLocalMask) throw IllegalStateException("${spec.dartClassName}: instance id space exhausted")');
    writer.line('        val id = (_kInstanceScope shl 37) or local');
    writer.line('        val impl = factory()');
    writer.line('        _implementations[id] = impl');
    writer.line('        impl.onAttached()');
    writer.line('        return id');
    writer.line('    }');
    writer.blankLine();
    // destroy_instance_call: invoked via JNI from Dart dispose(). Removes and detaches impl.
    writer.line('    @JvmStatic');
    writer.line('    fun destroy_instance_call(instanceId: Long) {');
    writer.line('        _implementations.remove(instanceId)?.onDetached()');
    writer.line('    }');
    writer.blankLine();
    writer.line('    fun onActivityAttached(newActivity: Activity) {');
    writer.line('        activity = newActivity');
    writer.line('        _implementations.values.forEach { it.onActivityAttached(newActivity) }');
    writer.line('    }');
    writer.blankLine();
    writer.line('    fun onActivityDetached() {');
    writer.line('        activity = null');
    writer.line('        _implementations.values.forEach { it.onActivityDetached() }');
    writer.line('    }');
    writer.blankLine();

    if (hasNativeAsync) {
      writer.line('    // @NitroNativeAsync helpers — post primitive results via Dart_PostCObject_DL.');
      writer.line('    @JvmStatic external fun postNullToPort(dartPort: Long)');
      writer.line('    @JvmStatic external fun postInt64ToPort(dartPort: Long, value: Long)');
      writer.line('    @JvmStatic external fun postDoubleToPort(dartPort: Long, value: Double)');
      writer.line('    @JvmStatic external fun postBoolToPort(dartPort: Long, value: Boolean)');
      writer.line('    @JvmStatic external fun postStringToPort(dartPort: Long, value: String)');
      writer.line('    // Nullable prim helpers: malloc NitroOptXxx on native heap, post address as kInt64.');
      writer.line('    // Dart decodes via Pointer<NitroOptXxx>.fromAddress and frees via the <lib>_nitro_free export.');
      writer.line('    @JvmStatic external fun postOptInt64ToPort(dartPort: Long, value: Long, hasValue: Boolean)');
      writer.line('    @JvmStatic external fun postOptFloat64ToPort(dartPort: Long, value: Double, hasValue: Boolean)');
      writer.line('    @JvmStatic external fun postOptBoolToPort(dartPort: Long, value: Boolean, hasValue: Boolean)');
      writer.line('    // Record/list-record helper: malloc a [4B len][payload] native buffer, copy');
      writer.line('    // value into it, post the address as kInt64. Dart decodes via Pointer<Uint8>.');
      writer.line('    // null posts address 0 (nullptr) — NOT Dart_CObject_kNull — matching how');
      writer.line('    // nullable record returns are decoded elsewhere (a pointer-typed kInt64,');
      writer.line('    // never a bare kNull CObject).');
      writer.line('    @JvmStatic external fun postBytesToPort(dartPort: Long, value: ByteArray?)');
      // Bare @HybridStruct NativeAsync returns: one post helper per struct type
      // actually used in a native-async return position (structs are plain
      // Kotlin data classes at the JNI boundary, not ByteArray-encoded, so
      // postBytesToPort doesn't apply — each needs its own typed external fun).
      final structReturnNames = spec.functions.where((f) => f.isNativeAsync).map((f) => bareTypeName(f.returnType.name)).where((n) => spec.structs.any((s) => s.name == n)).toSet();
      for (final sn in structReturnNames) {
        writer.line('    // $sn NativeAsync return: malloc a native copy via pack_${sn}_from_jni, post');
        writer.line('    // address as kInt64. null posts address 0 — NOT Dart_CObject_kNull — same');
        writer.line('    // convention as postBytesToPort above.');
        writer.line('    @JvmStatic external fun post${sn}ToPort(dartPort: Long, value: $sn?)');
      }
      writer.line('    // Writes a thrown exception\'s name/message into the fresh-per-call');
      writer.line('    // NitroError* whose address Dart passed as errPtr, before the trampoline');
      writer.line('    // still posts exactly one message so the port fires either way.');
      writer.line('    @JvmStatic external fun reportNativeAsyncError(errPtr: Long, name: String, message: String)');
      writer.blankLine();
    }

    // ── Function _call bridge methods ──────────────────────────────────────
    for (final func in spec.functions) {
      KotlinFunctionEmitter.emit(writer, func, spec, mapper);
    }

    // ── Property getter/setter _call bridge methods ────────────────────────
    for (final prop in spec.properties) {
      KotlinPropertyEmitter.emit(writer, prop, spec.dartClassName, mapper, spec);
    }

    // ── Stream registration / external emit declarations ───────────────────
    if (hasStreams) {
      writer.line('    private val _streamJobs = java.util.concurrent.ConcurrentHashMap<Pair<String, Long>, kotlinx.coroutines.Job>()');
      writer.blankLine();
    }

    for (final stream in spec.streams) {
      KotlinStreamEmitter.emit(writer, stream, mapper, spec);
    }

    // ── Native callback invoker declarations ───────────────────────────────
    KotlinCallbackEmitter.emitInvokers(writer, spec, mapper);

    writer.line('}');
    return spec.renderGetterCalls(writer.toString());
  }

  /// Emits Kotlin helper classes/functions needed for @NitroVariant bridge and @NitroResult.
  ///
  /// RecordReader / RecordWriter are not in the nitro AAR runtime — they must be
  /// emitted as package-level classes in the generated bridge file so that the
  /// variant's fromReader / writeFields methods can use them.
  ///
  /// nitroEncodeResult* functions are private helpers used by the _call bridge methods.
  static void _emitKotlinBridgeHelpers(
    CodeWriter writer, {
    bool hasVariantBridge = false,
    bool hasResult = false,
    // RecordWriter and the map codec write through NitroRecordOut, which the
    // records section defines; a file with no records of its own needs it here.
    bool emitRecordHelpers = false,
  }) {
    if (emitRecordHelpers) {
      RecordGenerator.kotlinRecordHelpers.split('\n').forEach(writer.line);
      writer.blankLine();
    }
    if (hasVariantBridge) {
      writer.line('/** Minimal RecordReader for @NitroVariant bridge decode. */');
      writer.line('class RecordReader(val buf: java.nio.ByteBuffer) {');
      writer.line('    fun readInt8(): Byte = buf.get()');
      writer.line('    fun readInt32(): Int = buf.int');
      writer.line('    fun readInt64(): Long = buf.long');
      writer.line('    fun readFloat64(): Double = buf.double');
      writer.line('    fun readBool(): Boolean = buf.get().toInt() != 0');
      // Decoded where it lies in the buffer's array, ASCII through the Latin-1
      // decoder — the same two savings as NitroRecordIn.string().
      writer.line('    fun readString(): String {');
      writer.line('        val len = buf.int');
      writer.line('        if (!buf.hasArray()) { val b = ByteArray(len); buf.get(b); return b.toString(Charsets.UTF_8) }');
      writer.line('        val a = buf.array(); val from = buf.arrayOffset() + buf.position(); val to = from + len');
      writer.line('        var i = from');
      writer.line('        while (i < to && a[i] >= 0) i++');
      writer.line('        buf.position(buf.position() + len)');
      writer.line('        return String(a, from, len, if (i == to) Charsets.ISO_8859_1 else Charsets.UTF_8)');
      writer.line('    }');
      writer.line('}');
      writer.blankLine();
      writer.line('/** Minimal RecordWriter for @NitroVariant bridge encode. */');
      // Values go straight into NitroRecordOut's array (see the record
      // generator); `tmp` remains for the nested writeFieldsTo(out, tmp) calls.
      writer.line('class RecordWriter {');
      writer.line('    val out = NitroRecordOut(64)');
      writer.line('    val tmp = java.nio.ByteBuffer.allocate(8).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
      writer.line('    fun writeInt8(v: Byte) { out.putByte(v.toInt()) }');
      writer.line('    fun writeInt32(v: Int) { out.putInt32(v) }');
      writer.line('    fun writeInt64(v: Long) { out.putInt64(v) }');
      writer.line('    fun writeFloat64(v: Double) { out.putFloat64(v) }');
      writer.line('    fun writeBool(v: Boolean) { out.putByte(if (v) 1 else 0) }');
      writer.line('    fun writeString(v: String) { out.putString(v) }');
      writer.line('    fun toByteArray(): ByteArray = out.toByteArray()');
      writer.line('}');
      writer.blankLine();
    }
    if (hasResult) {
      writer.line('/** @NitroResult bridge encoding helpers. */');
      writer.line('private fun nitroWriteResultTag(tag: Byte, payload: ByteArray): ByteArray {');
      writer.line('    val buf = ByteArray(1 + payload.size)');
      writer.line('    buf[0] = tag');
      writer.line('    payload.copyInto(buf, 1)');
      writer.line('    return buf');
      writer.line('}');
      writer.blankLine();
      writer.line('private fun nitroEncodeResultInt64(v: Long): ByteArray {');
      writer.line('    val w = java.nio.ByteBuffer.allocate(4 + 8).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
      writer.line('    w.putInt(8); w.putLong(v)');
      writer.line('    return nitroWriteResultTag(0, w.array())');
      writer.line('}');
      writer.blankLine();
      writer.line('private fun nitroEncodeResultFloat64(v: Double): ByteArray {');
      writer.line('    val w = java.nio.ByteBuffer.allocate(4 + 8).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
      writer.line('    w.putInt(8); w.putDouble(v)');
      writer.line('    return nitroWriteResultTag(0, w.array())');
      writer.line('}');
      writer.blankLine();
      writer.line('private fun nitroEncodeResultBool(v: Boolean): ByteArray {');
      writer.line('    val w = java.nio.ByteBuffer.allocate(4 + 1).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
      writer.line('    w.putInt(1); w.put(if (v) 1.toByte() else 0.toByte())');
      writer.line('    return nitroWriteResultTag(0, w.array())');
      writer.line('}');
      writer.blankLine();
      writer.line('private fun nitroEncodeResultString(v: String): ByteArray {');
      writer.line('    val bytes = v.toByteArray(Charsets.UTF_8)');
      writer.line('    val w = java.nio.ByteBuffer.allocate(4 + 4 + bytes.size).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
      writer.line('    w.putInt(4 + bytes.size); w.putInt(bytes.size); w.put(bytes)');
      writer.line('    return nitroWriteResultTag(0, w.array())');
      writer.line('}');
      writer.blankLine();
      writer.line('private fun nitroEncodeResultRecord(v: Any): ByteArray {');
      writer.line('    // For @HybridRecord: encode via the generated encode() method (duck-typed via reflection)');
      writer.line('    return try {');
      writer.line('        val method = v.javaClass.getMethod("encode")');
      writer.line('        val payload = method.invoke(v) as? ByteArray ?: ByteArray(4)');
      writer.line('        nitroWriteResultTag(0, payload)');
      writer.line('    } catch (_: Throwable) {');
      writer.line('        nitroEncodeResultError("Record encode failed")');
      writer.line('    }');
      writer.line('}');
      writer.blankLine();
      writer.line('private fun nitroEncodeResultError(msg: String): ByteArray {');
      writer.line('    // Encode error as [1B tag=1][string payload]');
      writer.line('    val errBytes = msg.toByteArray(Charsets.UTF_8)');
      writer.line('    val w = java.nio.ByteBuffer.allocate(4 + 4 + errBytes.size).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
      writer.line('    w.putInt(4 + errBytes.size); w.putInt(errBytes.size); w.put(errBytes)');
      writer.line('    return nitroWriteResultTag(1, w.array())');
      writer.line('}');
      writer.blankLine();
    }
  }

  /// Emits the NitroAnyMap inline binary codec object for Kotlin bridge files.
  ///
  /// This object handles the full recursive AnyValue variant type:
  /// null, bool, int64, float64, string, array, object.
  static void _emitKotlinAnyMapHelper(CodeWriter writer) {
    writer.line('/** NitroAnyMap binary codec — generated by Nitrogen. */');
    writer.line('private object NitroAnyMapCodec {');
    writer.line('    private const val ANY_NULL: Byte = 0');
    writer.line('    private const val ANY_BOOL: Byte = 1');
    writer.line('    private const val ANY_INT: Byte = 2');
    writer.line('    private const val ANY_DOUBLE: Byte = 3');
    writer.line('    private const val ANY_STRING: Byte = 4');
    writer.line('    private const val ANY_LIST: Byte = 5');
    writer.line('    private const val ANY_OBJECT: Byte = 6');
    writer.blankLine();
    writer.line('    fun encode(map: Map<String, Any?>): ByteArray {');
    writer.line('        val payload = java.io.ByteArrayOutputStream()');
    writer.line('        val buf = java.io.DataOutputStream(payload)');
    writer.line('        writeInt32LE(buf, map.size)');
    writer.line('        for ((k, v) in map) { writeStr(buf, k); writeValue(buf, v) }');
    writer.line('        val payloadBytes = payload.toByteArray()');
    writer.line('        val result = java.io.ByteArrayOutputStream(4 + payloadBytes.size)');
    writer.line('        val header = java.io.DataOutputStream(result)');
    writer.line('        writeInt32LE(header, payloadBytes.size)');
    writer.line('        result.write(payloadBytes)');
    writer.line('        return result.toByteArray()');
    writer.line('    }');
    writer.blankLine();
    writer.line('    fun decode(bytes: ByteArray): Map<String, Any?> {');
    writer.line('        val buf = java.nio.ByteBuffer.wrap(bytes).order(java.nio.ByteOrder.LITTLE_ENDIAN)');
    writer.line('        buf.position(4) // skip outer 4-byte length prefix');
    writer.line('        return readMap(buf)');
    writer.line('    }');
    writer.blankLine();
    writer.line('    private fun writeValue(out: java.io.DataOutputStream, v: Any?) { when (v) {');
    writer.line('        null -> out.writeByte(ANY_NULL.toInt())');
    writer.line('        is Boolean -> { out.writeByte(ANY_BOOL.toInt()); out.writeByte(if (v) 1 else 0) }');
    writer.line('        is Long -> { out.writeByte(ANY_INT.toInt()); writeInt64LE(out, v) }');
    writer.line('        is Int -> { out.writeByte(ANY_INT.toInt()); writeInt64LE(out, v.toLong()) }');
    writer.line('        is Double -> { out.writeByte(ANY_DOUBLE.toInt()); writeDoubleLE(out, v) }');
    writer.line('        is Float -> { out.writeByte(ANY_DOUBLE.toInt()); writeDoubleLE(out, v.toDouble()) }');
    writer.line('        is String -> { out.writeByte(ANY_STRING.toInt()); writeStr(out, v) }');
    writer.line('        is List<*> -> { out.writeByte(ANY_LIST.toInt()); writeInt32LE(out, v.size); v.forEach { writeValue(out, it) } }');
    writer.line('        is Map<*, *> -> { out.writeByte(ANY_OBJECT.toInt()); writeInt32LE(out, v.size); v.forEach { (k, vv) -> writeStr(out, k.toString()); writeValue(out, vv) } }');
    writer.line('        else -> throw IllegalArgumentException("Cannot encode \$v as NitroAnyValue") } }');
    writer.blankLine();
    writer.line('    private fun readValue(buf: java.nio.ByteBuffer): Any? = when (buf.get()) {');
    writer.line('        ANY_NULL -> null');
    writer.line('        ANY_BOOL -> buf.get().toInt() != 0');
    writer.line('        ANY_INT -> buf.long');
    writer.line('        ANY_DOUBLE -> buf.double');
    writer.line('        ANY_STRING -> readStr(buf)');
    writer.line('        ANY_LIST -> (0 until buf.int).map { readValue(buf) }');
    writer.line('        ANY_OBJECT -> readMap(buf)');
    writer.line('        else -> throw IllegalArgumentException("Unknown NitroAnyValue tag") }');
    writer.blankLine();
    writer.line('    private fun readMap(buf: java.nio.ByteBuffer): Map<String, Any?> =');
    writer.line('        (0 until buf.int).associate { readStr(buf) to readValue(buf) }');
    writer.blankLine();
    writer.line('    private fun writeStr(out: java.io.DataOutputStream, s: String) {');
    writer.line('        val b = s.toByteArray(Charsets.UTF_8); writeInt32LE(out, b.size); out.write(b) }');
    writer.line('    private fun readStr(buf: java.nio.ByteBuffer): String {');
    writer.line('        val len = buf.int; val b = ByteArray(len); buf.get(b); return b.toString(Charsets.UTF_8) }');
    writer.line('    private fun writeInt32LE(out: java.io.DataOutputStream, v: Int) {');
    writer.line('        out.write(v and 0xFF); out.write((v shr 8) and 0xFF); out.write((v shr 16) and 0xFF); out.write((v shr 24) and 0xFF) }');
    writer.line('    private fun writeInt64LE(out: java.io.DataOutputStream, v: Long) {');
    writer.line('        (0..7).forEach { out.write(((v shr (it * 8)) and 0xFF).toInt()) } }');
    writer.line('    private fun writeDoubleLE(out: java.io.DataOutputStream, v: Double) =');
    writer.line('        writeInt64LE(out, java.lang.Double.doubleToRawLongBits(v))');
    writer.line('}');
    writer.blankLine();
  }

  static String _generateTypeOnly(BridgeSpec spec) {
    final nodes = <CodeNode>[
      CodeSnippet(generatedFileHeader('//', sourceUri: spec.sourceUri, sourceHash: spec.sourceHash)),
      CodeLine('package nitro.${spec.lib.replaceAll('-', '_')}_module'),
      const BlankLine(),
      const CodeLine('import androidx.annotation.Keep'),
      // A type file building on another type file's types (its own package).
      for (final imp in spec.importedSpecs) CodeLine('import nitro.${imp.lib}_module.*'),
      const BlankLine(),
    ];

    // A variant declared here needs this package's RecordReader/RecordWriter
    // (not in the runtime AAR; module files emit their own copy). Map/custom
    // struct codecs need the map helpers too.
    final typeOnlyUsesMaps = KotlinMapEmitter.usesMaps(spec);
    final typeOnlyHasAnyMap = spec.structs.any((st) => st.fields.any((f) => f.type.isAnyMap || bareTypeName(f.type.name) == 'NitroAnyMap'));
    if (spec.localVariants.isNotEmpty || typeOnlyUsesMaps) {
      final helpers = CodeWriter();
      _emitKotlinBridgeHelpers(
        helpers,
        hasVariantBridge: spec.localVariants.isNotEmpty,
        emitRecordHelpers: spec.nativeRecordTypes.isEmpty,
      );
      nodes.add(CodeSnippet(helpers.toString()));
    }
    if (typeOnlyUsesMaps) {
      final helpers = CodeWriter();
      KotlinMapEmitter.emitHelpers(helpers, spec);
      nodes.add(CodeSnippet(helpers.toString()));
    }
    if (typeOnlyHasAnyMap) {
      final helpers = CodeWriter();
      _emitKotlinAnyMapHelper(helpers);
      nodes.add(CodeSnippet(helpers.toString()));
    }

    final kotlinEnums = EnumGenerator.generateKotlin(spec);
    if (kotlinEnums.isNotEmpty) nodes.add(CodeSnippet(kotlinEnums));

    final kotlinStructs = StructGenerator.generateKotlin(spec);
    if (kotlinStructs.isNotEmpty) nodes.add(CodeSnippet(kotlinStructs));

    final kotlinRecords = RecordGenerator.generateKotlin(spec);
    if (kotlinRecords.isNotEmpty) nodes.add(CodeSnippet(kotlinRecords));

    if (spec.localVariants.isNotEmpty) {
      final mapper = KotlinTypeMapper.fromSpec(spec);
      final varWriter = CodeWriter();
      for (final variant in spec.localVariants) {
        KotlinVariantEmitter.emit(varWriter, variant, mapper);
      }
      nodes.add(CodeSnippet(varWriter.toString()));
    }

    return CodeFile(nodes).render();
  }
}
