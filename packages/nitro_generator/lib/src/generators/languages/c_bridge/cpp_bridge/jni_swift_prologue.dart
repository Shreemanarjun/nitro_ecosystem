part of '../cpp_bridge_generator.dart';

void _emitJniSwiftPrologue(
  CodeWriter writer,
  BridgeSpec spec,
  String libStem,
  Set<String> enumNames,
  Set<String> structNames,
) {
  writer.line('#include <jni.h>');
  writer.line('#include <android/log.h>');
  writer.line('#include <atomic>');
  writer.line('#include <mutex>');
  writer.line('#include <string>');
  writer.line(
    '#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "Nitrogen", __VA_ARGS__)',
  );
  writer.blankLine();
  writer.line('static JavaVM* g_jvm = nullptr;');
  writer.line('static jclass g_bridgeClass = nullptr;');
  writer.line('static std::atomic<bool> g_nitro_methods_ready{false};');
  writer.line('static std::mutex g_nitro_methods_mutex;');
  writer.line('static jobject g_bridgeClassLoader = nullptr;');
  writer.line('static jmethodID g_mid_class_get_class_loader = nullptr;');
  writer.line('static jmethodID g_mid_class_loader_load_class = nullptr;');
  writer.blankLine();
  writer.line('// ── Cached JNI IDs (initialized once in JNI_OnLoad, safe to use from any thread) ──');
  writer.line('static jmethodID g_exc_getName = nullptr;');
  writer.line('static jmethodID g_exc_getMessage = nullptr;');
  // Instance lifecycle: create_instance_call(String key): Long  → "(Ljava/lang/String;)J"
  //                     destroy_instance_call(Long instanceId)   → "(J)V"
  writer.line('static jmethodID g_mid_create_instance_call = nullptr;');
  writer.line('static jmethodID g_mid_destroy_instance_call = nullptr;');
  for (final func in spec.functions) {
    writer.line('static jmethodID g_mid_${func.dartName}_call = nullptr;');
  }
  for (final prop in spec.properties) {
    if (prop.hasGetter) writer.line('static jmethodID g_mid_${prop.getSymbol}_call = nullptr;');
    if (prop.hasSetter) writer.line('static jmethodID g_mid_${prop.setSymbol}_call = nullptr;');
  }
  for (final stream in spec.streams) {
    writer.line('static jmethodID g_mid_${stream.registerSymbol}_call = nullptr;');
    writer.line('static jmethodID g_mid_${stream.releaseSymbol}_call = nullptr;');
  }
  // Record types used in streams: cache class + encode() method ID for JNI emit
  final emittedRecordGlobals = <String>{};
  for (final stream in spec.streams) {
    if (stream.itemType.isPlainRecord) {
      final recName = bareTypeName(stream.itemType.name);
      if (emittedRecordGlobals.add(recName)) {
        writer.line('static jclass g_cls_$recName = nullptr;');
        writer.line('static jmethodID g_mid_${recName}_encode = nullptr;');
      }
    }
  }
  for (final st in spec.structs) {
    writer.line('static jclass g_cls_${st.name} = nullptr;');
    writer.line('static jmethodID g_ctor_${st.name} = nullptr;');
    for (final f in st.fields) {
      writer.line('static jfieldID g_fid_${st.name}_${f.name} = nullptr;');
      if (!spec.isHeapStructField(f)) continue;
      final base = bareTypeName(f.type.name);
      if (spec.isRecordName(base) || spec.isVariantName(base)) {
        writer.line('static jclass g_cls_${st.name}_${f.name} = nullptr;');
      }
      if (spec.isRecordName(base) || spec.isVariantName(base) || base.startsWith('Map<') || base == 'NitroAnyMap') {
        writer.line('static jmethodID g_mid_${st.name}_${f.name}_enc = nullptr;');
        writer.line('static jmethodID g_mid_${st.name}_${f.name}_dec = nullptr;');
      }
    }
  }
  writer.blankLine();
  final zeroCopyStreamStructs =
      spec.streams.where((st2) => structNames.contains(bareTypeName(st2.itemType.name))).map((st2) => bareTypeName(st2.itemType.name)).where((name) {
        final st = spec.structByName(name);
        return st != null && st.fields.any((f) => f.zeroCopy);
      }).toSet();
  if (zeroCopyStreamStructs.isNotEmpty) {
    writer.line('#include <unordered_map>');
    writer.line('#include <mutex>');
    writer.line('// GlobalRef map: keeps zero-copy struct backing objects alive until Dart finalizer fires.');
    writer.line('static std::unordered_map<void*, jobject> g_zero_copy_refs;');
    writer.line('static std::mutex g_zero_copy_refs_mtx;');
    writer.blankLine();
  }
  writer.blankLine();
  writer.line('// RAII guard: auto-detaches a thread from the JVM when it exits.');
  writer.line('// One instance is stored in thread-local storage; its destructor fires');
  writer.line('// when the thread terminates, ensuring no JVM thread descriptor leaks.');
  writer.line('struct NitroJniThreadGuard {');
  writer.line('    bool attached = false;');
  writer.line('    ~NitroJniThreadGuard() {');
  writer.line('        if (attached && g_jvm != nullptr) {');
  writer.line('            g_jvm->DetachCurrentThread();');
  writer.line('        }');
  writer.line('    }');
  writer.line('};');
  writer.line('static thread_local NitroJniThreadGuard g_thread_guard;');
  writer.blankLine();
  // S8: JNI exception → NitroError* out-param.
  // Extracts the exception name + message via JNI reflection, writes them into
  // the out-param error slot, then releases all local JNI references.
  // The out-param must be non-null; callers ensure this via the Dart-side
  // pre-allocated _nitroErr slot.
  writer.line('static void nitro_report_jni_exception(JNIEnv* env, jthrowable ex, NitroError* _nitro_err) {');
  writer.line('    // MUST clear the pending exception before making any further JNI calls.');
  writer.line('    // JNI aborts if any JNI function (e.g. GetObjectClass) is called while');
  writer.line('    // an exception is still pending.');
  writer.line('    env->ExceptionClear();');
  writer.line('    jclass ex_class = env->GetObjectClass(ex);');
  writer.line('    jstring j_name = (jstring)env->CallObjectMethod(ex_class, g_exc_getName);');
  writer.line('    const char* name = (j_name != nullptr) ? env->GetStringUTFChars(j_name, 0) : "JavaException";');
  writer.blankLine();
  writer.line('    jstring j_msg = (jstring)env->CallObjectMethod(ex, g_exc_getMessage);');
  writer.line('    const char* msg = (j_msg != nullptr) ? env->GetStringUTFChars(j_msg, 0) : "No message provided";');
  writer.blankLine();
  writer.line('    // S8: write to out-param slot (sync) or TLS slot (async, _nitro_err == nullptr).');
  writer.line('    if (_nitro_err) {');
  writer.line('        _nitro_err->hasError = 1;');
  writer.line('        _nitro_err->name       = strdup(name);');
  writer.line('        _nitro_err->message    = strdup(msg);');
  writer.line('        _nitro_err->code       = nullptr;');
  writer.line('        _nitro_err->stackTrace = nullptr;');
  writer.line('    } else {');
  writer.line('        // Async functions use TLS slot (read by callAsync via get_error/clear_error).');
  writer.line('        nitro_report_error(name, msg, nullptr, nullptr);');
  writer.line('    }');
  writer.blankLine();
  writer.line('    if (j_name) {');
  writer.line('        env->ReleaseStringUTFChars(j_name, name);');
  writer.line('        env->DeleteLocalRef(j_name);');
  writer.line('    }');
  writer.line('    if (j_msg) {');
  writer.line('        env->ReleaseStringUTFChars(j_msg, msg);');
  writer.line('        env->DeleteLocalRef(j_msg);');
  writer.line('    }');
  writer.line('    env->DeleteLocalRef(ex_class);');
  writer.line('    env->DeleteLocalRef(ex);');
  writer.line('}');
  writer.blankLine();

  _emitJniTypeHelpers(writer, spec, enumNames, structNames);

  writer.line('// Resolve application classes through the pinned bridge class loader, so lazy');
  writer.line('// JNI caching works from a native Dart thread (FindClass uses the boot loader).');
  writer.line('static jclass nitro_find_class(JNIEnv* env, const char* name) {');
  writer.line('    if (g_bridgeClassLoader != nullptr && g_mid_class_loader_load_class != nullptr) {');
  writer.line('        std::string dotted(name);');
  writer.line('        for (auto& c : dotted) { if (c == \'/\') c = \'.\'; }');
  writer.line('        jstring jname = env->NewStringUTF(dotted.c_str());');
  writer.line('        if (jname != nullptr) {');
  writer.line('            jclass cls = (jclass)env->CallObjectMethod(g_bridgeClassLoader, g_mid_class_loader_load_class, jname);');
  writer.line('            env->DeleteLocalRef(jname);');
  writer.line('            if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }');
  writer.line('            return cls;');
  writer.line('        }');
  writer.line('    }');
  writer.line('    jclass cls = env->FindClass(name);');
  writer.line('    if (cls == nullptr && env->ExceptionCheck()) { env->ExceptionClear(); }');
  writer.line('    return cls;');
  writer.line('}');
  writer.blankLine();
  writer.line('extern "C" {');
  writer.blankLine();
  writer.line('static void nitro_cache_jni_ids(JNIEnv* env);');
  emitBackgroundJniForwardDecls(writer, spec);
  writer.line(
    'JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void* reserved) {',
  );
  writer.line('    g_jvm = vm;');
  writer.line(
    '    __android_log_print(ANDROID_LOG_INFO, "Nitrogen", "JNI_OnLoad called for ${spec.lib}");',
  );
  writer.line('    JNIEnv* env = nullptr;');
  writer.line(
    '    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) {',
  );
  writer.line('        return -1;');
  writer.line('    }');
  writer.line(
    '    // Cache standard-library method IDs only — system class loader is always',
  );
  writer.line(
    '    // available here. Application class IDs are deferred to initialize().',
  );
  writer.line('    {');
  writer.line('        jclass cls_class = env->FindClass("java/lang/Class");');
  writer.line('        if (cls_class) {');
  writer.line('            g_exc_getName = env->GetMethodID(cls_class, "getName", "()Ljava/lang/String;");');
  writer.line('            g_mid_class_get_class_loader = env->GetMethodID(cls_class, "getClassLoader", "()Ljava/lang/ClassLoader;");');
  writer.line('            env->DeleteLocalRef(cls_class);');
  writer.line('        }');
  writer.line('        jclass throwable_class = env->FindClass("java/lang/Throwable");');
  writer.line('        if (throwable_class) { g_exc_getMessage = env->GetMethodID(throwable_class, "getMessage", "()Ljava/lang/String;"); env->DeleteLocalRef(throwable_class); }');
  writer.line('        jclass loader_class = env->FindClass("java/lang/ClassLoader");');
  writer.line('        if (loader_class) {');
  writer.line('            g_mid_class_loader_load_class = env->GetMethodID(loader_class, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");');
  writer.line('            env->DeleteLocalRef(loader_class);');
  writer.line('        }');
  writer.line('    }');
  emitBackgroundJniRegistration(writer, spec, spec.lib.replaceAll('-', '_'));
  writer.line('    return JNI_VERSION_1_6;');
  writer.line('}');
  writer.blankLine();
  writer.line('static JNIEnv* GetEnv() {');
  writer.line('    if (g_jvm == nullptr) { return nullptr; }');

  writer.line('    JNIEnv* env = nullptr;');
  writer.line(
    '    int status = g_jvm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);',
  );
  writer.line('    if (status == JNI_EDETACHED) {');
  writer.line('        g_jvm->AttachCurrentThread(&env, nullptr);');
  writer.line('        g_thread_guard.attached = true; // will DetachCurrentThread on thread exit');
  writer.line('    }');
  writer.line('    if (env != nullptr && !g_nitro_methods_ready.load(std::memory_order_acquire)) {');
  writer.line('        std::lock_guard<std::mutex> _lk(g_nitro_methods_mutex);');
  writer.line('        if (g_bridgeClass != nullptr && !g_nitro_methods_ready.load(std::memory_order_relaxed)) {');
  writer.line('            nitro_cache_jni_ids(env);');
  writer.line('        }');
  writer.line('    }');
  writer.line('    return env;');
  writer.line('}');
  writer.blankLine();

  if (zeroCopyStreamStructs.isNotEmpty) {
    writer.line('// Erases the zero-copy pin for [ptr] (inserted by the stream emit path) and');
    writer.line('// deletes the JNI global ref that kept the JVM object — and the direct');
    writer.line('// ByteBuffers backing the borrowed @zeroCopy fields — alive while Dart read');
    writer.line('// them. Called from the struct release function when the Dart NativeFinalizer');
    writer.line('// fires; GetEnv() attaches that thread to the JVM on demand. Without this,');
    writer.line('// every delivered zero-copy stream item leaked one global reference and ART');
    writer.line("// aborts once its global-reference table (51200 slots) overflows.");
    writer.line('void ${libStem}_zero_copy_release(void* ptr) {');
    writer.line('    jobject ref = nullptr;');
    writer.line('    {');
    writer.line('        std::lock_guard<std::mutex> _lk(g_zero_copy_refs_mtx);');
    writer.line('        auto it = g_zero_copy_refs.find(ptr);');
    writer.line('        if (it != g_zero_copy_refs.end()) {');
    writer.line('            ref = it->second;');
    writer.line('            g_zero_copy_refs.erase(it);');
    writer.line('        }');
    writer.line('    }');
    writer.line('    if (ref != nullptr) {');
    writer.line('        JNIEnv* env = GetEnv();');
    writer.line('        if (env != nullptr) { env->DeleteGlobalRef(ref); }');
    writer.line('    }');
    writer.line('}');
    writer.blankLine();
  }
}
