import 'any_native_object.dart';

/// Dart-side registry mapping native instance IDs to live impl objects.
///
/// Every generated `_XxxImpl` registers itself on construction and
/// auto-unregisters when GC'd (via [Finalizer]) or when [dispose()] is called.
///
/// This enables zero-native-call downcasting:
/// ```dart
/// AnyNativeObject ref = plugin.getRef();
/// final foo = NitroInstanceRegistry.resolve<Foo>(ref); // typed, no C round-trip
/// ```
///
/// Only resolves instances created in the same Dart isolate — Dart isolates
/// have separate heaps and independent registries.
class NitroInstanceRegistry {
  NitroInstanceRegistry._();

  /// Legacy instance-id layout: `[16-bit module scope][47-bit local id]`.
  /// Generated code before the 53-bit fix calls [register]/[unregister]
  /// without a layout tag and lands here.
  static const int legacyLayout = 0;

  /// Packed 53-bit instance-id layout: `[16-bit module scope][37-bit local id]`.
  /// Generated code from Nitro 1.1.x+ tags registrations with this layout so
  /// old and new modules can coexist in one process when their numeric ids
  /// collide (the wire value alone cannot distinguish the two layouts).
  static const int packed53Layout = 1;

  // id -> layout -> weak reference. Keeping one slot per layout prevents an
  // old 47-bit-local module and a new 37-bit-local module that happen to emit
  // the same integer id from overwriting each other.
  static final _registry = <int, Map<int, WeakReference<Object>>>{};

  // Automatically removes the entry when the impl is GC'd without dispose().
  //
  // Native can hand the same id to a NEW instance once the old one is
  // destroyed. Removing unconditionally then evicted the LIVE object when the
  // dead one's finalizer eventually ran, so only drop an entry whose target is
  // already gone, and only from the layout that owned it.
  static final _finalizer = Finalizer<(int, int)>((token) {
    final (id, layout) = token;
    final bucket = _registry[id];
    if (bucket == null) return;
    final ref = bucket[layout];
    if (ref == null) return;
    if (ref.target == null) {
      bucket.remove(layout);
      if (bucket.isEmpty) _registry.remove(id);
    }
  });

  /// Registers [instance] under [id] for [layout]. Called by every generated
  /// `_XxxImpl` constructor.
  static void register(int id, Object instance, {int layout = legacyLayout}) {
    final bucket = _registry.putIfAbsent(id, () => <int, WeakReference<Object>>{});
    bucket[layout] = WeakReference(instance);
    _finalizer.attach(instance, (id, layout), detach: instance);
  }

  /// Removes [instance] from the registry. Called from `dispose()`.
  static void unregister(int id, Object instance, {int layout = legacyLayout}) {
    _finalizer.detach(instance);
    final bucket = _registry[id];
    if (bucket == null) return;
    final ref = bucket[layout];
    if (ref != null && (identical(ref.target, instance) || ref.target == null)) {
      bucket.remove(layout);
      if (bucket.isEmpty) _registry.remove(id);
    }
  }

  /// Returns the registered instance for [ref] cast to [T], or null if not
  /// found, already disposed, or GC'd before this call.
  ///
  /// When a legacy-layout and a packed-53-layout module collide on the same
  /// numeric id, distinct types still resolve correctly; if both slots hold a
  /// matching [T] the collision is ambiguous and throws instead of silently
  /// returning the wrong object.
  static T? resolve<T extends Object>(AnyNativeObject ref) {
    final bucket = _registry[ref.instanceId];
    if (bucket == null) return null;
    T? match;
    Object? wrongType;
    var matches = 0;
    for (final entry in bucket.values) {
      final target = entry.target;
      if (target == null) continue;
      if (target is T) {
        match = target;
        matches++;
      } else {
        wrongType ??= target;
      }
    }
    if (matches == 1) return match;
    if (matches > 1) {
      throw StateError(
        'NitroInstanceRegistry: instance id ${ref.instanceId} is registered in multiple layouts; '
        'cannot resolve <$T> unambiguously.',
      );
    }
    if (wrongType != null) return wrongType as T?;
    return null;
  }
}
