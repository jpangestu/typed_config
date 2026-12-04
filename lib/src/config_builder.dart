part of 'typed_config.dart';

enum _KeyKind { entry, group }

/// A config construction context passed to [TypedConfig] constructors.
///
/// Used during application setup to declare strongly-typed [ConfigEntry] instances and organized
/// domain-driven [group]s with automatic key path prefixing.
final class ConfigBuilder {
  final ConfigEngine _engine;

  /// The hierarchical key path segments prepended to entries defined in this builder.
  final List<String> _prefixPath;

  final Map<String, _KeyKind> _definedKeys = {};

  /// Creates a [ConfigBuilder] with the given [engine] and [prefixPath].
  ConfigBuilder._({
    required ConfigEngine engine,
    required List<String> prefixPath,
  })  : _prefixPath = prefixPath,
        _engine = engine;

  void _validateKey(String key, {required String parameterName}) {
    if (key.trim().isEmpty) {
      throw ArgumentError.value(key, parameterName, 'must not be empty or whitespace-only');
    }

    if (_prefixPath.isEmpty && key == TypedConfig.schemaVersionKey) {
      throw ArgumentError.value(
        key,
        parameterName,
        'is reserved at the root level for schema versioning',
      );
    }

    final existing = _definedKeys[key];
    if (existing != null) {
      final fullPath = [..._prefixPath, key];
      throw ArgumentError.value(
        key,
        parameterName,
        'collides with an already defined ${existing.name} at path $fullPath',
      );
    }
  }

  ConfigEntry<T> _defineEntry<T>(
    String key,
    T defaultValue, {
    T Function(dynamic json)? fromJson,
    dynamic Function(T value)? toJson,
  }) {
    _validateKey(key, parameterName: 'key');

    final keyPath = [..._prefixPath, key];
    final dynamic encodedDefault =
        defaultValue != null && toJson != null ? toJson(defaultValue) : defaultValue;

    if (_engine.saveDefaultValues) {
      _engine.writeDefault(keyPath, encodedDefault);
    } else {
      validateJsonValue(encodedDefault);
    }

    _definedKeys[key] = _KeyKind.entry;

    return ConfigEntry._(
      keyPath: keyPath,
      defaultValue: defaultValue,
      engine: _engine,
      fromJson: fromJson,
      toJson: toJson,
    );
  }

  /// Defines a strongly-typed configuration entry.
  ///
  /// [key] is the name of the config at the current hierarchy level.
  /// [defaultValue] is used as fallback when the config is invalid or missing from storage.
  ///
  /// Standard scalar types (`String`, `int`, `double`, `bool`, and their nullable variants) are
  /// handled automatically. For nullable entries (`T?`), an explicit stored `null` is preserved as
  /// `null` rather than falling back to [defaultValue].
  ///
  /// Provide both [fromJson] and [toJson] together for custom objects or types that need conversion
  /// to and from JSON. Custom classes should override `==` and `hashCode` so
  /// [ConfigEntry.isDefault] and [ConfigEntry.changes] deduplication work accurately.
  ///
  /// For non-nullable collections or enums, use [defineList], [defineMap], or [defineEnum].
  ///
  /// Throws an [ArgumentError] if [key] is empty, reserved (`schemaVersion` at root), duplicated at
  /// this level, or if [T] is unsupported without converters.
  ConfigEntry<T> define<T>(
    String key,
    T defaultValue, {
    T Function(dynamic json)? fromJson,
    dynamic Function(T value)? toJson,
  }) {
    if ((fromJson == null) != (toJson == null)) {
      throw ArgumentError(
        'Both fromJson and toJson must be provided together in define().',
      );
    }

    if (fromJson == null) {
      final isListType = T != Null && <T>[] is List<List<dynamic>?>;
      if (isListType || defaultValue is List) {
        throw ArgumentError(
          isListType && null is T
              ? 'Nullable List entries ($T) require custom fromJson and toJson in define(), '
                  'or use a non-nullable defineList().'
              : 'Use defineList() instead of define() for List entries.',
        );
      }
      final isMapType = T != Null && <T>[] is List<Map<dynamic, dynamic>?>;
      if (isMapType || defaultValue is Map) {
        throw ArgumentError(
          isMapType && null is T
              ? 'Nullable Map entries ($T) require custom fromJson and toJson in define(), '
                  'or use a non-nullable defineMap().'
              : 'Use defineMap() instead of define() for Map entries.',
        );
      }
      final isEnum = (T != Null && <T>[] is List<Enum?>) || defaultValue is Enum;
      if (isEnum) {
        throw ArgumentError(
          'Use defineEnum() instead of define() for Enum entries '
          '(or provide custom fromJson/toJson).',
        );
      }
      if (!_isSupportedScalarType<T>()) {
        throw ArgumentError(
          'Unsupported type "$T" in define(). '
          'Provide fromJson and toJson for custom types.',
        );
      }
    }

    return _defineEntry<T>(
      key,
      defaultValue,
      fromJson: fromJson,
      toJson: toJson,
    );
  }

  /// Defines an enum configuration entry with automatic string serialization.
  ///
  /// Supports both non-nullable and nullable enum types (`E extends Enum?`). Matches stored JSON
  /// string values against [values] and falls back to [defaultValue] if the stored value is invalid
  /// or absent.
  ///
  /// Pass the enum's static `.values` list to [values] (required for name lookup):
  /// ```dart
  /// enum ThemeMode { system, light, dark }
  ///
  /// final theme = builder.defineEnum(
  ///   'theme',
  ///   ThemeMode.system,
  ///   values: ThemeMode.values,
  /// );
  /// ```
  ConfigEntry<E> defineEnum<E extends Enum?>(
    String key,
    E defaultValue, {
    required Iterable<E> values,
  }) {
    final lookupTable = <String, E>{};
    for (final enumValue in values) {
      if (enumValue != null) {
        lookupTable[enumValue.name] = enumValue;
      }
    }

    return _defineEntry<E>(
      key,
      defaultValue,
      fromJson: (jsonValue) => lookupTable[jsonValue] ?? defaultValue,
      toJson: (enumValue) => enumValue?.name,
    );
  }

  /// Defines a list configuration entry, automatically casting elements from JSON.
  ///
  /// Returned lists are unmodifiable to prevent accidental in-place mutation of cached state;
  /// update the setting by assigning a new list (e.g. `entry.value = [...entry.value, newItem]`).
  /// Invalid or unparseable elements in stored JSON are skipped on read (reporting custom
  /// [itemFromJson] errors via `onError`) rather than discarding the entire list.
  ///
  /// For lists of `String`, `int`, `double`, or `bool`, no converters are needed:
  /// ```dart
  /// final tags = builder.defineList('tags', ['home', 'work']);
  /// ```
  ///
  /// For lists of [Enum], pass the enum's static `.values` list to [enumValues]:
  /// ```dart
  /// enum DayOfWeek { monday, wednesday, friday }
  ///
  /// final workoutDays = builder.defineList<DayOfWeek>(
  ///   'workoutDays',
  ///   [DayOfWeek.monday],
  ///   enumValues: DayOfWeek.values,
  /// );
  /// ```
  ///
  /// For lists of custom objects, provide [itemFromJson] and [itemToJson] to convert each
  /// individual element:
  /// ```dart
  /// final users = builder.defineList<User>(
  ///   'users',
  ///   [],
  ///   itemFromJson: User.fromJson,
  ///   itemToJson: (user) => user.toJson(),
  /// );
  /// ```
  ConfigEntry<List<T>> defineList<T>(
    String key,
    List<T> defaultValue, {
    Iterable<T>? enumValues,
    T Function(dynamic json)? itemFromJson,
    dynamic Function(T value)? itemToJson,
  }) {
    final isEnum = T != Null && <T>[] is List<Enum?>;

    if ((itemFromJson == null) != (itemToJson == null)) {
      throw ArgumentError(
        'Both itemFromJson and itemToJson must be provided together in defineList().',
      );
    }

    if (!isEnum && enumValues != null) {
      throw ArgumentError(
        'enumValues can only be provided when the list element type is an Enum. '
        'Got "$T".',
      );
    }

    if (enumValues != null && itemFromJson != null) {
      throw ArgumentError(
        'Cannot provide both enumValues and itemFromJson/itemToJson in defineList().',
      );
    }

    if (isEnum && enumValues == null && itemFromJson == null) {
      throw ArgumentError(
        'enumValues must be provided when using an Enum in defineList '
        '(e.g. enumValues: $T.values).',
      );
    }

    if (itemFromJson == null && !isEnum) {
      if (_isStrictNestedList<T>()) {
        throw ArgumentError(
          'Nested typed List "$T" in defineList requires itemFromJson and itemToJson.',
        );
      }
      if (_isStrictNestedMap<T>()) {
        throw ArgumentError(
          'Nested typed Map "$T" in defineList requires itemFromJson and itemToJson.',
        );
      }
      if (!_isSupportedScalarType<T>() && !_isUntypedJsonCollection<T>()) {
        throw ArgumentError(
          'Unsupported element type "$T" in defineList. '
          'Provide itemFromJson and itemToJson for custom types.',
        );
      }
    }

    final enumLookup = isEnum && enumValues != null
        ? <String, T>{
            for (final e in enumValues)
              if (e is Enum) e.name: e,
          }
        : null;

    final unmodifiableDefault = List<T>.unmodifiable(
      itemFromJson == null ? defaultValue.map(_deepUnmodifiable<T>) : defaultValue,
    );
    final isNullable = null is T;
    final keyPath = [..._prefixPath, key];
    Object? cachedSource;
    List<T>? cachedValue;

    return _defineEntry<List<T>>(
      key,
      unmodifiableDefault,
      fromJson: (json) {
        if (json is! List) {
          cachedSource = null;
          cachedValue = null;
          return unmodifiableDefault;
        }

        if (identical(cachedSource, json)) {
          return cachedValue!;
        }

        final items = <T>[];
        for (var i = 0; i < json.length; i++) {
          final rawItem = json[i];
          if (rawItem == null) {
            if (isNullable) items.add(null as T);
            continue;
          }
          if (itemFromJson != null) {
            try {
              items.add(itemFromJson(rawItem));
            } catch (e, s) {
              _engine.reportError(
                'Failed to deserialize item at index $i for list entry $keyPath: $e',
                e,
                s,
              );
            }
            continue;
          }
          if (enumLookup != null) {
            if (rawItem is String) {
              final parsed = enumLookup[rawItem];
              if (parsed != null) items.add(parsed);
            }
            continue;
          }
          if (_isDouble<T>() && rawItem is num) {
            items.add(rawItem.toDouble() as T);
            continue;
          }
          if (rawItem is T) {
            items.add(_deepUnmodifiable<T>(rawItem));
          }
        }
        final unmodifiableResult = List<T>.unmodifiable(items);
        cachedSource = json;
        cachedValue = unmodifiableResult;
        return unmodifiableResult;
      },
      toJson: (itemToJson != null || isEnum)
          ? (list) => list.map((e) {
                if (e == null) return null;
                if (itemToJson != null) return itemToJson(e);
                if (e is Enum) return e.name;
                return e;
              }).toList()
          : null,
    );
  }

  /// Defines a map configuration entry with `String`, `int`, `double`, or [Enum] keys.
  ///
  /// Returned maps are unmodifiable to prevent accidental in-place mutation of cached state; update
  /// the setting by assigning a new map (e.g. `entry.value = {...entry.value, key: newValue}`).
  /// Invalid or unparseable keys and values in stored JSON are skipped on read (reporting custom
  /// [valueFromJson] errors via `onError`) rather than discarding the entire map.
  ///
  /// For enum keys, pass the enum's static `.values` list to [enumKeys]:
  /// ```dart
  /// final themeBrightness = builder.defineMap<ThemeMode, double>(
  ///   'themeBrightness',
  ///   {ThemeMode.dark: 0.8},
  ///   enumKeys: ThemeMode.values,
  /// );
  /// ```
  ///
  /// For enum values, pass the enum's static `.values` list to [enumValues]:
  /// ```dart
  /// final userThemes = builder.defineMap<String, ThemeMode>(
  ///   'userThemes',
  ///   {'alice': ThemeMode.dark},
  ///   enumValues: ThemeMode.values,
  /// );
  /// ```
  ///
  /// For custom object values, provide [valueFromJson] and [valueToJson]:
  /// ```dart
  /// final profiles = builder.defineMap<String, UserProfile>(
  ///   'profiles',
  ///   {},
  ///   valueFromJson: UserProfile.fromJson,
  ///   valueToJson: (p) => p.toJson(),
  /// );
  /// ```
  ConfigEntry<Map<K, V>> defineMap<K, V>(
    String key,
    Map<K, V> defaultValue, {
    Iterable<K>? enumKeys,
    Iterable<V>? enumValues,
    V Function(dynamic json)? valueFromJson,
    dynamic Function(V value)? valueToJson,
  }) {
    final isEnumKey = <K>[] is List<Enum>;
    final isEnumValue = V != Null && <V>[] is List<Enum?>;

    if (!(isEnumKey || K == String || K == int || K == double || K == num)) {
      throw ArgumentError(
        'Keys in defineMap only support String, int, double, num, or Enum. '
        'Got "$K" which is unsupported.',
      );
    }

    if (!isEnumKey && enumKeys != null) {
      throw ArgumentError(
        'enumKeys can only be provided when the map key type is an Enum. '
        'Got "$K".',
      );
    }

    if (isEnumKey && enumKeys == null) {
      throw ArgumentError(
        'enumKeys must be provided when using an Enum as key in defineMap '
        '(e.g. enumKeys: $K.values).',
      );
    }

    if ((valueFromJson == null) != (valueToJson == null)) {
      throw ArgumentError(
        'Both valueFromJson and valueToJson must be provided together in defineMap().',
      );
    }

    if (!isEnumValue && enumValues != null) {
      throw ArgumentError(
        'enumValues can only be provided when the map value type is an Enum. '
        'Got "$V".',
      );
    }

    if (enumValues != null && valueFromJson != null) {
      throw ArgumentError(
        'Cannot provide both enumValues and valueFromJson/valueToJson in defineMap().',
      );
    }

    if (isEnumValue && enumValues == null && valueFromJson == null) {
      throw ArgumentError(
        'enumValues must be provided when using an Enum as value in defineMap '
        '(e.g. enumValues: $V.values).',
      );
    }

    if (valueFromJson == null && !isEnumValue) {
      if (_isStrictNestedList<V>()) {
        throw ArgumentError(
          'Nested typed List "$V" in defineMap requires valueFromJson and valueToJson.',
        );
      }
      if (_isStrictNestedMap<V>()) {
        throw ArgumentError(
          'Nested typed Map "$V" in defineMap requires valueFromJson and valueToJson.',
        );
      }
      if (!_isSupportedScalarType<V>() && !_isUntypedJsonCollection<V>()) {
        throw ArgumentError(
          'Unsupported value type "$V" in defineMap. '
          'Provide valueFromJson and valueToJson for custom types.',
        );
      }
    }

    final keyEnumLookup = isEnumKey && enumKeys != null
        ? <String, K>{
            for (final e in enumKeys)
              if (e is Enum) e.name: e,
          }
        : null;
    final valueEnumLookup = isEnumValue && enumValues != null
        ? <String, V>{
            for (final e in enumValues)
              if (e is Enum) e.name: e,
          }
        : null;

    final unmodifiableDefault = Map<K, V>.unmodifiable(
      valueFromJson == null
          ? defaultValue.map((k, v) => MapEntry(k, _deepUnmodifiable<V>(v)))
          : defaultValue,
    );
    final isNullableValue = null is V;
    final keyPath = [..._prefixPath, key];
    Object? lastValueErrorSource;
    Object? cachedSource;
    int? cachedRevision;
    Map<K, V>? cachedValue;

    return _defineEntry<Map<K, V>>(
      key,
      unmodifiableDefault,
      fromJson: (json) {
        if (json is! Map) {
          lastValueErrorSource = null;
          cachedSource = null;
          cachedRevision = null;
          cachedValue = null;
          return unmodifiableDefault;
        }

        final currentRevision = _engine.writeRevision;
        if (identical(cachedSource, json) && cachedRevision == currentRevision) {
          return cachedValue!;
        }

        final shouldReportErrors = !identical(lastValueErrorSource, json);
        var hadValueError = false;

        K? parseKey(dynamic rawKey) {
          final str = rawKey.toString();
          if (keyEnumLookup != null) return keyEnumLookup[str];
          if (K == String) return str as K;
          if (K == int) return int.tryParse(str) as K?;
          if (K == double) return double.tryParse(str) as K?;
          if (K == num) return num.tryParse(str) as K?;
          return null;
        }

        (bool, V?) parseValue(dynamic rawKey, dynamic rawValue) {
          if (rawValue == null) {
            if (isNullableValue) return (true, null);
            return (false, null);
          }
          if (valueFromJson != null) {
            try {
              return (true, valueFromJson(rawValue));
            } catch (e, s) {
              hadValueError = true;
              if (shouldReportErrors) {
                _engine.reportError(
                  'Failed to deserialize value for key "$rawKey" in map entry $keyPath: $e',
                  e,
                  s,
                );
              }
              return (false, null);
            }
          }
          if (valueEnumLookup != null && rawValue is String) {
            final parsed = valueEnumLookup[rawValue];
            if (parsed != null) return (true, parsed);
            return (false, null);
          }
          if (_isDouble<V>() && rawValue is num) {
            return (true, rawValue.toDouble() as V);
          }
          if (rawValue is V) {
            return (true, _deepUnmodifiable<V>(rawValue));
          }
          return (false, null);
        }

        final result = <K, V>{};
        for (final entry in json.entries) {
          final k = parseKey(entry.key);
          if (k == null) continue;

          final (ok, v) = parseValue(entry.key, entry.value);
          if (ok) {
            result[k] = v as V;
          }
        }
        final unmodifiableResult = Map<K, V>.unmodifiable(result);
        lastValueErrorSource = hadValueError ? json : null;
        cachedSource = json;
        cachedRevision = currentRevision;
        cachedValue = unmodifiableResult;
        return unmodifiableResult;
      },
      toJson: (map) => map.map((k, v) {
        final jsonKey = k is Enum ? k.name : k.toString();
        final jsonValue =
            v == null ? null : (valueToJson != null ? valueToJson(v) : (v is Enum ? v.name : v));
        return MapEntry(jsonKey, jsonValue);
      }),
    );
  }

  /// Instantiates a nested [ConfigGroup] under the namespace [name].
  ///
  /// Entries declared within the returned group automatically have [name] prepended to their key
  /// path.
  /// ```dart
  /// final class AppConfig(super.builder) extends TypedConfig {
  ///   final language = builder.define('language', 'en');
  ///
  ///   final ui = builder.group('ui', UiConfig.new);
  /// }
  /// ```
  G group<G extends ConfigGroup>(String name, G Function(ConfigBuilder builder) create) {
    _validateKey(name, parameterName: 'name');
    _definedKeys[name] = _KeyKind.group;

    return create(ConfigBuilder._(engine: _engine, prefixPath: [..._prefixPath, name]));
  }
}

/// The typed bridge between the application schema and the underlying storage engine.
///
/// [ConfigEntry] represents a leaf node in the configuration tree.
final class ConfigEntry<T> {
  /// The hierarchical sequence of keys identifying this entry in storage.
  final List<String> _keyPath;

  /// The fallback value used when the setting is missing from storage or corrupted.
  final T defaultValue;

  /// Optional converter from raw JSON values (`Map`, `List`, `String`, `bool`) to type [T].
  final T Function(dynamic json)? _fromJson;

  /// Optional converter from type [T] to JSON-serializable values.
  final dynamic Function(T value)? _toJson;

  final ConfigEngine _engine;
  Object? _lastFromJsonErrorValue;

  /// Creates a [ConfigEntry] bound to [keyPath] and backed by [engine].
  ConfigEntry._({
    required List<String> keyPath,
    required this.defaultValue,
    required ConfigEngine engine,
    T Function(dynamic)? fromJson,
    dynamic Function(T)? toJson,
  })  : _toJson = toJson,
        _fromJson = fromJson,
        _keyPath = keyPath,
        _engine = engine;

  /// The current value of this configuration setting.
  ///
  /// Returns the in-memory cached value, or [defaultValue] if unset. For nullable entries
  /// (`ConfigEntry<T?>`), an explicit stored `null` returns `null` rather than [defaultValue].
  ///
  /// Updating this property writes to memory immediately and schedules a debounced disk save.
  T get value {
    final keyValue = _engine.read(_keyPath);
    if (keyValue == null) {
      _lastFromJsonErrorValue = null;
      if (null is T && _engine.containsKey(_keyPath)) return null as T;
      return defaultValue;
    }
    if (_fromJson != null) {
      try {
        final decoded = _fromJson(keyValue);
        _lastFromJsonErrorValue = null;
        return decoded;
      } catch (e, s) {
        if (!identical(_lastFromJsonErrorValue, keyValue)) {
          _lastFromJsonErrorValue = keyValue;
          _engine.reportError(
            'Failed to deserialize entry at $_keyPath: $e',
            e,
            s,
          );
        }
        return defaultValue;
      }
    }
    if (keyValue is T) return _deepUnmodifiable<T>(keyValue);

    // At this point, the only valid case left is when T is double or double? but the value
    // was decoded as an integer (e.g. 2 instead of 2.0), so we coerce it to double.
    if (_isDouble<T>() && keyValue is num) {
      return keyValue.toDouble() as T;
    }

    return defaultValue;
  }

  set value(T newValue) {
    final dynamic encodedValue = newValue != null && _toJson != null ? _toJson(newValue) : newValue;
    _engine.write(_keyPath, encodedValue);
  }

  /// Reverts this entry back to [defaultValue].
  ///
  /// When `saveDefaultValues` is `false` (the default), removes this key from disk. When `true`,
  /// writes [defaultValue] to disk.
  void reset() {
    if (_engine.saveDefaultValues) {
      value = defaultValue;
    } else {
      _engine.remove(_keyPath);
    }
  }

  @Deprecated('Use isDefault instead. Will be removed in 1.0.0.')
  bool get isModified => !isDefault;

  /// Whether this entry currently holds its [defaultValue].
  bool get isDefault => const DeepCollectionEquality().equals(value, defaultValue);

  /// A broadcast stream that emits whenever this entry's value changes.
  ///
  /// Emits the new [value] each time this setting is modified, [reset], or affected by a parent
  /// group modification. Duplicate or unchanged values are ignored using deep collection equality
  /// against each listener's last observed value.
  ///
  /// Note: Only emits subsequent changes; does not emit the current value upon initial
  /// subscription.
  late final Stream<T> changes = Stream<T>.multi((controller) {
    var lastValue = value;
    final sub = _engine.watchKey(_keyPath).listen(
      (_) {
        final current = value;
        if (!const DeepCollectionEquality().equals(lastValue, current)) {
          lastValue = current;
          controller.add(current);
        }
      },
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = sub.cancel;
  }, isBroadcast: true);

  @override
  String toString() => 'ConfigEntry<$T>($_keyPath: $value)';
}

/// Recursively wraps nested [Map] and [List] values in unmodifiable views when the unmodifiable
/// copy remains assignable to [T], preventing in-place mutation of cached storage or default
/// values.
T _deepUnmodifiable<T>(T value) {
  final dynamic unmodifiable;
  if (value is Map<String, dynamic>) {
    unmodifiable = Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries) entry.key: _deepUnmodifiable<dynamic>(entry.value),
    });
  } else if (value is Map) {
    unmodifiable = Map<dynamic, dynamic>.unmodifiable({
      for (final entry in value.entries) entry.key: _deepUnmodifiable<dynamic>(entry.value),
    });
  } else if (value is List) {
    unmodifiable = List<dynamic>.unmodifiable([
      for (final item in value) _deepUnmodifiable<dynamic>(item),
    ]);
  } else {
    return value;
  }
  return unmodifiable is T ? unmodifiable : value;
}

/// Returns `true` if [X] is a [List] type stricter than `List<dynamic>` (e.g. `List<String>`).
///
/// JSON decoding and deep-copying always produce `List<dynamic>`, so stricter nested list types
/// cannot be satisfied without explicit item/value converters.
bool _isStrictNestedList<X>() =>
    X != Null && <X>[] is List<List<dynamic>?> && const <dynamic>[] is! X;

/// Returns `true` if [X] is a [Map] type stricter than `Map<String, dynamic>` (e.g. `Map<String,
/// int>`).
///
/// JSON decoding and deep-copying always produce `Map<String, dynamic>`, so stricter nested map
/// types cannot be satisfied without explicit item/value converters.
bool _isStrictNestedMap<X>() =>
    X != Null && <X>[] is List<Map<dynamic, dynamic>?> && const <String, dynamic>{} is! X;

/// Returns `true` if [X] is an untyped JSON [List] or [Map] type (e.g. `List<dynamic>`,
/// `Map<String, dynamic>`, or their nullable forms).
bool _isUntypedJsonCollection<X>() =>
    X != Null &&
    ((<X>[] is List<List<dynamic>?> && const <dynamic>[] is X) ||
        (<X>[] is List<Map<dynamic, dynamic>?> && const <String, dynamic>{} is X));

/// Helper to extract a runtime [Type] object for generic types.
///
/// In Dart syntax, nullable type literals like `double?` cannot be written directly as bare
/// expressions (e.g. `X == double?` is a syntax error). Passing the type as a generic type argument
/// avoids this syntax limitation.
Type _typeOf<X>() => X;

final _nullableStringType = _typeOf<String?>();
final _nullableIntType = _typeOf<int?>();
final _nullableDoubleType = _typeOf<double?>();
final _nullableNumType = _typeOf<num?>();
final _nullableBoolType = _typeOf<bool?>();
final _nullableObjectType = _typeOf<Object?>();

/// Returns `true` if [X] is a JSON-compatible scalar or top type that requires no custom converter.
bool _isSupportedScalarType<X>() =>
    X == String ||
    X == _nullableStringType ||
    X == int ||
    X == _nullableIntType ||
    X == double ||
    X == _nullableDoubleType ||
    X == num ||
    X == _nullableNumType ||
    X == bool ||
    X == _nullableBoolType ||
    X == dynamic ||
    X == Object ||
    X == _nullableObjectType ||
    X == Null;

/// Returns `true` if [X] is either `double` or `double?`.
///
/// In standard JSON, numbers without decimal points (e.g. `1` or `42`) are parsed by `jsonDecode`
/// as [int]. Because Dart's [int] is not a subtype of [double] or `double?`, incoming integers must
/// be explicitly coerced using `.toDouble()`. This helper allows checking both nullable and
/// non-nullable double types so coercion works reliably in `define`, `defineList`, and `defineMap`.
bool _isDouble<X>() => X == double || X == _nullableDoubleType;
