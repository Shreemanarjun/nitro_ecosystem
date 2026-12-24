part of '../spec_validator.dart';

// Rules for a callback parameter: its return type, its parameter types and
// where it may appear (E016, UNSUPPORTED_FUNCTION_TYPE).

List<ValidationIssue> _validateCallbackParam(
  BridgeSpec spec,
  BridgeFunction func,
  BridgeParam param,
) {
  final issues = <ValidationIssue>[];
  final callback = param.type;
  final rawReturnType = callback.functionReturnType ?? 'void';
  final returnName = bareTypeName(rawReturnType);
  final enumNames = spec.enums.map((e) => e.name).toSet();

  // E016: a value-returning callback cannot cross an isolate/native-thread
  // boundary. NativeCallable.isolateLocal may only be called from the owning
  // isolate; keeping it alive only fixes closing lifetime, not invocation.
  // Void callbacks use NativeCallable.listener (safe from any thread) and are
  // allowed on @nitroAsync and @NitroNativeAsync. An inline native-async method
  // (@nitroFast) runs on the caller thread, so it may keep isolateLocal.
  final callbackReturnsValue = returnName != 'void';
  final asyncOffOwner = func.isAsync && (!func.isNativeAsync || !func.inlineFuture);
  if (asyncOffOwner && callbackReturnsValue) {
    issues.add(
      ValidationIssue(
        severity: ValidationSeverity.error,
        code: 'E016',
        message:
            '${spec.dartClassName}.${func.dartName}() — parameter "${param.name}" is a value-returning callback, '
            'which cannot be invoked synchronously from an @NitroAsync/@NitroNativeAsync worker.',
        hint:
            'Make this method synchronous, change the callback to return void (listener callbacks are safe across '
            'threads), or move the async work into Dart around the synchronous call.',
      ),
    );
  }

  final recordNames = spec.recordTypes.map((r) => r.name).toSet();
  final variantNames = spec.variants.map((v) => v.name).toSet();
  // Supported callback return types: primitives, AnyNativeObject, enums, @HybridRecord, @NitroVariant.
  final supportedReturn =
      returnName == 'void' ||
      returnName == 'int' ||
      returnName == 'double' ||
      returnName == 'bool' ||
      returnName == 'String' ||
      returnName == 'DateTime' ||
      returnName == 'AnyNativeObject' ||
      returnName == 'uint64' ||
      enumNames.contains(returnName) ||
      recordNames.contains(returnName) ||
      variantNames.contains(returnName) ||
      // A flat struct travels back as bytes, like a record.
      spec.isFlatStruct(returnName);
  if (!supportedReturn) {
    issues.add(
      ValidationIssue(
        severity: ValidationSeverity.error,
        code: 'UNSUPPORTED_FUNCTION_TYPE',
        message: '${spec.dartClassName}.${func.dartName}() — parameter "${param.name}" callback return type "$returnName" is not supported.',
        hint:
            spec.isStructName(returnName)
                ? 'A @HybridStruct returned from a callback may only have non-null int, double, bool and String fields. '
                    'Make "$returnName" a @HybridRecord instead.'
                : 'Callback returns support void, int, double, bool, String, DateTime, @HybridEnum, @HybridRecord, @NitroVariant, '
                    'and a @HybridStruct of non-null int, double, bool and String fields.',
      ),
    );
  }
  if (spec.webImpl != null && returnName == 'DateTime' && rawReturnType.endsWith('?')) {
    issues.add(
      ValidationIssue(
        severity: ValidationSeverity.error,
        code: 'UNSUPPORTED_FUNCTION_TYPE',
        message: '${spec.dartClassName}.${func.dartName}() — parameter "${param.name}" callback return type "${callback.functionReturnType}" is not supported on web.',
        hint: 'Return a non-nullable DateTime from callbacks in web-targeting specs.',
      ),
    );
  }

  for (final callbackParam in callback.functionParams) {
    final name = bareTypeName(callbackParam.name);
    final structNames = spec.structs.map((s) => s.name).toSet();
    final recordNames = spec.recordTypes.map((r) => r.name).toSet();
    final variantNames = spec.variants.map((v) => v.name).toSet();
    final supportedParam =
        callbackParam.isPointer ||
        callbackParam.isAnyNativeObject ||
        name == 'int' ||
        name == 'double' ||
        name == 'bool' ||
        name == 'String' ||
        name == 'DateTime' ||
        name == 'AnyNativeObject' ||
        name == 'uint64' ||
        enumNames.contains(name) ||
        structNames.contains(name) ||
        recordNames.contains(name) ||
        variantNames.contains(name);
    if (!supportedParam) {
      issues.add(
        ValidationIssue(
          severity: ValidationSeverity.error,
          code: 'UNSUPPORTED_FUNCTION_TYPE',
          message: '${spec.dartClassName}.${func.dartName}() — parameter "${param.name}" callback parameter type "${callbackParam.name}" is not supported.',
          hint: 'Callback parameters support int, double, bool, String, DateTime, Pointer<T>, AnyNativeObject, @HybridEnum, @HybridStruct, @HybridRecord, and @NitroVariant.',
        ),
      );
    }
    if (spec.webImpl != null && name == 'DateTime' && callbackParam.name.endsWith('?')) {
      issues.add(
        ValidationIssue(
          severity: ValidationSeverity.error,
          code: 'UNSUPPORTED_FUNCTION_TYPE',
          message: '${spec.dartClassName}.${func.dartName}() — parameter "${param.name}" callback parameter type "${callbackParam.name}" is not supported on web.',
          hint: 'Use a non-nullable DateTime callback parameter in web-targeting specs.',
        ),
      );
    }
  }

  return issues;
}
