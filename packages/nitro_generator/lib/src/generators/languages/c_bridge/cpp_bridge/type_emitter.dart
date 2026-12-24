part of '../cpp_bridge_generator.dart';

void _emitJniTypeHelpers(
  CodeWriter writer,
  BridgeSpec spec,
  Set<String> enumNames,
  Set<String> structNames,
) {
  // JNI struct unpack helpers (C struct → Java object)
  for (final st in spec.structs) {
    // pack: Java object → C struct (used for stream emit and return values)
    writer.line(
      'static ${st.name} pack_${st.name}_from_jni(JNIEnv* env, jobject obj) {',
    );
    // Zero-initialized so a release called after a thrown pack (or partial
    // packing) only frees the fields that were actually populated.
    writer.line('    ${st.name} result{};');
    for (final f in st.fields) {
      if (spec.isHeapStructField(f)) {
        final base = bareTypeName(f.type.name);
        if (spec.isCustomTypeName(base)) {
          final size = spec.customTypeByName(base)!.encodedSize;
          writer.line('    result.${f.name} = nullptr;');
          writer.line('    {');
          writer.line('        jbyteArray b_${f.name} = (jbyteArray)env->GetObjectField(obj, g_fid_${st.name}_${f.name});');
          writer.line('        if (b_${f.name} != nullptr) {');
          writer.line('            jsize _len = env->GetArrayLength(b_${f.name});');
          writer.line('            if (_len != $size) {');
          writer.line('                jclass iae = env->FindClass("java/lang/IllegalArgumentException");');
          writer.line('                if (iae) env->ThrowNew(iae, "${st.name}.${f.name}: expected $size encoded bytes");');
          writer.line('                env->DeleteLocalRef(b_${f.name});');
          writer.line('                return result;');
          writer.line('            }');
          writer.line('            result.${f.name} = (uint8_t*)malloc($size);');
          writer.line('            if (result.${f.name}) env->GetByteArrayRegion(b_${f.name}, 0, $size, (jbyte*)result.${f.name});');
          writer.line('            env->DeleteLocalRef(b_${f.name});');
          writer.line('        }');
          writer.line('    }');
        } else {
          final isMap = base.startsWith('Map<') || base == 'NitroAnyMap';
          writer.line('    result.${f.name} = nullptr;');
          writer.line('    {');
          writer.line('        jobject _j_${f.name} = env->GetObjectField(obj, g_fid_${st.name}_${f.name});');
          writer.line('        if (_j_${f.name} != nullptr) {');
          writer.line('            jbyteArray _b_${f.name} = nullptr;');
          if (isMap) {
            writer.line('            if (g_mid_${st.name}_${f.name}_enc) _b_${f.name} = (jbyteArray)env->CallStaticObjectMethod(g_cls_${st.name}, g_mid_${st.name}_${f.name}_enc, _j_${f.name});');
          } else {
            writer.line('            if (g_mid_${st.name}_${f.name}_enc) _b_${f.name} = (jbyteArray)env->CallObjectMethod(_j_${f.name}, g_mid_${st.name}_${f.name}_enc);');
          }
          writer.line('            env->DeleteLocalRef(_j_${f.name});');
          writer.line('            if (_b_${f.name} != nullptr) {');
          writer.line('                jsize _n = env->GetArrayLength(_b_${f.name});');
          writer.line('                result.${f.name} = (uint8_t*)malloc(_n > 0 ? (size_t)_n : 1);');
          writer.line('                if (result.${f.name} && _n > 0) env->GetByteArrayRegion(_b_${f.name}, 0, _n, (jbyte*)result.${f.name});');
          writer.line('                env->DeleteLocalRef(_b_${f.name});');
          writer.line('            }');
          writer.line('        }');
          writer.line('    }');
        }
        continue;
      }
      final isEnumField = enumNames.contains(bareTypeName(f.type.name));
      final isZeroCopyField = _isZeroCopy(st, f.name);
      final getter = isEnumField ? 'GetLongField' : _jniGetter(f.type.name);
      // A nullable scalar/enum arrives BOXED (Long?/Double?/Boolean?). Unbox
      // it and set the presence byte; a Java null leaves the payload slot
      // zeroed with the byte clear.
      if (StructGenerator.needsHasValue(f, structNames)) {
        final base = bareTypeName(f.type.name);
        final (boxCls, unboxMethod, unboxSig, cCast) = switch (base) {
          'bool' => ('java/lang/Boolean', 'booleanValue', '()Z', 'int8_t'),
          'double' || 'float' => ('java/lang/Double', 'doubleValue', '()D', 'double'),
          _ => ('java/lang/Long', 'longValue', '()J', 'int64_t'),
        };
        final callMethod = switch (base) {
          'bool' => 'CallBooleanMethod',
          'double' || 'float' => 'CallDoubleMethod',
          _ => 'CallLongMethod',
        };
        writer.line('    result.${f.name} = ($cCast)0;');
        writer.line('    result.${f.name}HasValue = 0;');
        writer.line('    {');
        writer.line('        jobject boxed_${f.name} = env->GetObjectField(obj, g_fid_${st.name}_${f.name});');
        writer.line('        if (boxed_${f.name} != nullptr) {');
        writer.line('            jclass bc_${f.name} = env->FindClass("$boxCls");');
        writer.line('            if (bc_${f.name}) {');
        writer.line('                jmethodID uv_${f.name} = env->GetMethodID(bc_${f.name}, "$unboxMethod", "$unboxSig");');
        writer.line('                if (uv_${f.name}) {');
        writer.line('                    result.${f.name} = ($cCast)env->$callMethod(boxed_${f.name}, uv_${f.name});');
        writer.line('                    result.${f.name}HasValue = 1;');
        writer.line('                }');
        writer.line('                env->DeleteLocalRef(bc_${f.name});');
        writer.line('            }');
        writer.line('            env->DeleteLocalRef(boxed_${f.name});');
        writer.line('        }');
        writer.line('    }');
        continue;
      }
      if (isZeroCopyField) {
        final elemCast = _zeroCopyCElementCast(f.type.name);
        writer.line(
          '    jobject buf_${f.name} = env->GetObjectField(obj, g_fid_${st.name}_${f.name});',
        );
        // Null guard: GetDirectBufferAddress(null) returns null — assign it
        // to the struct field unchecked causes a silent null-deref on use.
        writer.line('    if (buf_${f.name} == nullptr) {');
        writer.line('        jclass npe = env->FindClass("java/lang/NullPointerException");');
        writer.line('        if (npe) env->ThrowNew(npe, "${st.name}.${f.name}: TypedData ByteBuffer is null");');
        writer.line('        return result;');
        writer.line('    }');
        writer.line(
          '    result.${f.name} = ($elemCast)env->GetDirectBufferAddress(buf_${f.name});',
        );
        writer.line('    if (result.${f.name} == nullptr) {');
        writer.line('        jclass iae = env->FindClass("java/lang/IllegalArgumentException");');
        writer.line('        if (iae) env->ThrowNew(iae, "${st.name}.${f.name}: @ZeroCopy requires ByteBuffer.allocateDirect() — heap-backed ByteBuffer.wrap() is not supported.");');
        writer.line('        env->DeleteLocalRef(buf_${f.name});');
        writer.line('        return result;');
        writer.line('    }');
        // When no explicit companion length field exists, auto-populate the
        // synthesized '${field}Length' field from the ByteBuffer's capacity.
        if (_zeroCopyNeedsSynthetic(st, f.name)) {
          final divisor = _elementSizeDivisorExpr(f.type.name);
          writer.line(
            '    result.${f.name}Length = (int64_t)env->GetDirectBufferCapacity(buf_${f.name})$divisor;',
          );
        }
        writer.line('    env->DeleteLocalRef(buf_${f.name});');
      } else if (f.type.name == 'String') {
        writer.line(
          '    jstring j_${f.name} = (jstring)env->GetObjectField(obj, g_fid_${st.name}_${f.name});',
        );
        writer.line(
          '    const char* str_${f.name} = (j_${f.name} != nullptr) ? env->GetStringUTFChars(j_${f.name}, 0) : "";',
        );
        writer.line('    result.${f.name} = strdup(str_${f.name});');
        writer.line('    if (j_${f.name}) {');
        writer.line('        env->ReleaseStringUTFChars(j_${f.name}, str_${f.name});');
        writer.line('        env->DeleteLocalRef(j_${f.name});');
        writer.line('    }');
      } else if (isEnumField) {
        final enumType = bareTypeName(f.type.name);
        writer.line(
          '    result.${f.name} = ($enumType)(int32_t)env->$getter(obj, g_fid_${st.name}_${f.name});',
        );
      } else if (structNames.contains(bareTypeName(f.type.name))) {
        final nestedType = bareTypeName(f.type.name);
        writer.line('    jobject j_${f.name} = env->GetObjectField(obj, g_fid_${st.name}_${f.name});');
        writer.line('    $nestedType* ${f.name}_ptr = ($nestedType*)malloc(sizeof($nestedType));');
        writer.line('    *${f.name}_ptr = pack_${nestedType}_from_jni(env, j_${f.name});');
        writer.line('    env->DeleteLocalRef(j_${f.name});');
        writer.line('    result.${f.name} = ${f.name}_ptr;');
      } else if (f.type.isTypedData) {
        // Non-zero-copy typed data: extract Java array bytes into a malloc'd C buffer.
        final ops = _typedDataJniOps(f.type.name);
        final cElemType = _zeroCopyCElementCast(f.type.name).replaceAll('*', '').trim();
        writer.line('    ${ops[0]} j_${f.name} = (${ops[0]})env->GetObjectField(obj, g_fid_${st.name}_${f.name});');
        writer.line('    jsize _len_${f.name} = (j_${f.name} != nullptr) ? env->GetArrayLength(j_${f.name}) : 0;');
        writer.line('    result.${f.name} = nullptr;');
        if (_zeroCopyNeedsSynthetic(st, f.name)) {
          writer.line('    result.${f.name}Length = 0;');
        }
        writer.line('    if (j_${f.name} != nullptr && _len_${f.name} > 0) {');
        writer.line('        result.${f.name} = ($cElemType*)malloc(_len_${f.name} * sizeof($cElemType));');
        writer.line('        env->Get${ops[2].replaceFirst('Set', '')}(j_${f.name}, 0, _len_${f.name}, (${ops[3]}*)result.${f.name});');
        if (_zeroCopyNeedsSynthetic(st, f.name)) {
          writer.line('        result.${f.name}Length = (int64_t)_len_${f.name};');
        }
        writer.line('        env->DeleteLocalRef(j_${f.name});');
        writer.line('    }');
      } else {
        writer.line('    result.${f.name} = env->$getter(obj, g_fid_${st.name}_${f.name});');
      }
    }
    writer.line('    return result;');
    writer.line('}');

    // unpack: C struct → Java object (used for passing struct params to Kotlin)
    writer.line(
      'static jobject unpack_${st.name}_to_jni(JNIEnv* env, const ${st.name}* st) {',
    );
    // Pre-compute heap field Java objects (encoded blobs decoded by the
    // Kotlin companion / record class) so the constructor receives real values.
    for (final f in st.fields) {
      if (!spec.isHeapStructField(f)) continue;
      final base = bareTypeName(f.type.name);
      writer.line('    jobject j_${f.name} = nullptr;');
      writer.line('    if (st->${f.name}) {');
      if (spec.isCustomTypeName(base)) {
        final size = spec.customTypeByName(base)!.encodedSize;
        writer.line('        jbyteArray _b_${f.name} = env->NewByteArray($size);');
        writer.line('        if (_b_${f.name}) {');
        writer.line('            env->SetByteArrayRegion(_b_${f.name}, 0, $size, (const jbyte*)st->${f.name});');
        writer.line('            j_${f.name} = _b_${f.name};');
        writer.line('        }');
      } else {
        final isMap = base.startsWith('Map<') || base == 'NitroAnyMap';
        writer.line('        int32_t _len_${f.name} = 0; ::memcpy(&_len_${f.name}, st->${f.name}, 4);');
        writer.line('        jsize _n_${f.name} = (jsize)_len_${f.name} + 4;');
        writer.line('        if (_len_${f.name} >= 0) {');
        writer.line('            jbyteArray _b_${f.name} = env->NewByteArray(_n_${f.name});');
        writer.line('            if (_b_${f.name}) {');
        writer.line('                env->SetByteArrayRegion(_b_${f.name}, 0, _n_${f.name}, (const jbyte*)st->${f.name});');
        if (isMap) {
          writer.line('                if (g_mid_${st.name}_${f.name}_dec) j_${f.name} = env->CallStaticObjectMethod(g_cls_${st.name}, g_mid_${st.name}_${f.name}_dec, _b_${f.name});');
        } else {
          writer.line('                if (g_mid_${st.name}_${f.name}_dec) j_${f.name} = env->CallStaticObjectMethod(g_cls_${st.name}_${f.name}, g_mid_${st.name}_${f.name}_dec, _b_${f.name});');
        }
        writer.line('                env->DeleteLocalRef(_b_${f.name});');
        writer.line('            }');
        writer.line('        }');
      }
      writer.line('    }');
    }
    // Pre-compute zero-copy ByteBuffer objects with null guards.
    // NewDirectByteBuffer(nullptr, n) is undefined behaviour in JNI — guard
    // every zeroCopy pointer before passing it to the constructor.
    for (final f in st.fields) {
      if (!_isZeroCopy(st, f.name)) continue;
      final lenField = _zeroCopyLenField(st, f.name);
      final elemSize = _zeroCopyElementSizeExpr(f.type.name);
      writer.line('    if (st->${f.name} == nullptr) {');
      writer.line('        jclass npe = env->FindClass("java/lang/NullPointerException");');
      writer.line('        if (npe) env->ThrowNew(npe, "${st.name}.${f.name}: TypedData pointer is null");');
      writer.line('        return nullptr;');
      writer.line('    }');
      // NewDirectByteBuffer takes a BYTE count, not element count.
      writer.line('    jobject dbuf_${f.name} = env->NewDirectByteBuffer((void*)st->${f.name}, st->$lenField$elemSize);');
    }
    for (final f in st.fields) {
      if (_isZeroCopy(st, f.name)) continue;
      if (f.type.name == 'String') {
        writer.line('    jstring j_${f.name} = env->NewStringUTF(st->${f.name} ? st->${f.name} : "");');
      }
    }
    for (final f in st.fields) {
      if (_isZeroCopy(st, f.name)) continue;
      if (!structNames.contains(bareTypeName(f.type.name))) continue;
      final nestedType = bareTypeName(f.type.name);
      writer.line('    jobject j_${f.name} = unpack_${nestedType}_to_jni(env, st->${f.name});');
    }
    // Pre-compute non-zero-copy typed data: create Java arrays from C buffers.
    for (final f in st.fields) {
      if (_isZeroCopy(st, f.name) || !f.type.isTypedData) continue;
      final ops = _typedDataJniOps(f.type.name);
      final lenField = _zeroCopyLenField(st, f.name);
      writer.line('    ${ops[0]} j_${f.name} = env->${ops[1]}((jsize)st->$lenField);');
      writer.line('    if (j_${f.name} != nullptr && st->${f.name} != nullptr) {');
      writer.line('        env->${ops[2]}(j_${f.name}, 0, (jsize)st->$lenField, (const ${ops[3]}*)st->${f.name});');
      writer.line('    }');
    }
    // A nullable scalar/enum field is `Long?`/`Double?`/`Boolean?` on the
    // Kotlin data class, so the constructor takes a BOXED object, not a
    // primitive. Build it from the payload slot plus its presence byte —
    // passing the raw primitive produced a NoSuchMethodError for <init> and
    // aborted the process during plugin registration.
    for (final f in st.fields) {
      if (!StructGenerator.needsHasValue(f, structNames)) continue;
      final base = bareTypeName(f.type.name);
      final (boxCls, boxSig, valueExpr) = switch (base) {
        'bool' => ('java/lang/Boolean', '(Z)Ljava/lang/Boolean;', '(jboolean)st->${f.name}'),
        'double' || 'float' => ('java/lang/Double', '(D)Ljava/lang/Double;', '(jdouble)st->${f.name}'),
        _ => ('java/lang/Long', '(J)Ljava/lang/Long;', '(jlong)st->${f.name}'),
      };
      writer.line('    jobject j_${f.name} = nullptr;');
      writer.line('    if (st->${f.name}HasValue) {');
      writer.line('        jclass box_${f.name} = env->FindClass("$boxCls");');
      writer.line('        if (box_${f.name}) {');
      writer.line('            jmethodID vo_${f.name} = env->GetStaticMethodID(box_${f.name}, "valueOf", "$boxSig");');
      writer.line('            if (vo_${f.name}) j_${f.name} = env->CallStaticObjectMethod(box_${f.name}, vo_${f.name}, $valueExpr);');
      writer.line('            env->DeleteLocalRef(box_${f.name});');
      writer.line('        }');
      writer.line('    }');
    }
    final ctorArgs = st.fields
        .map((f) {
          if (spec.isHeapStructField(f)) return 'j_${f.name}';
          if (StructGenerator.needsHasValue(f, structNames)) return 'j_${f.name}';
          final isEnum = enumNames.contains(bareTypeName(f.type.name));
          final isNestedStruct = structNames.contains(bareTypeName(f.type.name));
          if (_isZeroCopy(st, f.name)) {
            return 'dbuf_${f.name}';
          } else if (f.type.isTypedData) {
            return 'j_${f.name}'; // non-ZC typed data → Java array created above
          } else if (f.type.name == 'String') {
            return 'j_${f.name}';
          } else if (isEnum) {
            return '(jlong)(int32_t)st->${f.name}';
          } else if (isNestedStruct) {
            return 'j_${f.name}';
          } else {
            return '(${_jniCast(f.type.name)})st->${f.name}';
          }
        })
        .join(', ');
    writer.line('    jobject result = env->NewObject(g_cls_${st.name}, g_ctor_${st.name}, $ctorArgs);');
    for (final f in st.fields) {
      if (spec.isHeapStructField(f)) {
        writer.line('    if (j_${f.name}) env->DeleteLocalRef(j_${f.name});');
        continue;
      }
      if (StructGenerator.needsHasValue(f, structNames)) {
        writer.line('    if (j_${f.name}) env->DeleteLocalRef(j_${f.name});');
        continue;
      }
      if (_isZeroCopy(st, f.name)) {
        writer.line('    if (dbuf_${f.name}) env->DeleteLocalRef(dbuf_${f.name});');
      } else if (!_isZeroCopy(st, f.name) && f.type.isTypedData) {
        writer.line('    if (j_${f.name}) env->DeleteLocalRef(j_${f.name});');
      } else if (f.type.name == 'String') {
        writer.line('    if (j_${f.name}) env->DeleteLocalRef(j_${f.name});');
      } else if (structNames.contains(bareTypeName(f.type.name))) {
        writer.line('    if (j_${f.name}) env->DeleteLocalRef(j_${f.name});');
      }
    }
    writer.line('    return result;');
    writer.line('}');
  }
  writer.blankLine();
}
