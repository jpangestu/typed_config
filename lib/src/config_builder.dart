part of 'typed_config.dart';

/// A config construction context passed to [TypedConfig] constructors.
///
/// Used during application setup to declare strongly-typed [ConfigEntry] instances and organized
/// [ConfigGroup]s via [group] with automatic key path prefixing.
final class ConfigBuilder {
  final ConfigEngine _engine;

  // Hierarchical key path segments prepended to entries defined in this builder.
  final List<String> _prefixPath;

  final Map<String, Object> _children = {};

  ConfigBuilder._({
    required ConfigEngine engine,
    required List<String> prefixPath,
  })  : _prefixPath = prefixPath,
        _engine = engine;

  bool get _isAllDefault => _children.values.every(
        (child) => child is ConfigGroup ? child.isDefault : (child as ConfigEntry).isDefault,
      );

  Map<String, dynamic> _toJsonWithDefaults() => {
        for (final child in _children.entries)
          child.key: child.value is ConfigGroup
              ? (child.value as ConfigGroup).toJson(includeDefaults: true)
              : deepCopyJsonValue((child.value as ConfigEntry)._encodedValue),
      };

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

    final existing = _children[key];
    if (existing != null) {
      final kind = existing is ConfigGroup ? 'group' : 'entry';
      final fullPath = [..._prefixPath, key];
      throw ArgumentError.value(
        key,
        parameterName,
        'collides with an already defined $kind at path $fullPath',
      );
    }
  }

  void _validateCollectionValueType<E>({
    required String methodName,
    required String role,
    required String converterPrefix,
    required bool isEnum,
    required bool hasEnumValues,
    required bool hasFromJson,
    required bool hasToJson,
  }) {
    if (hasFromJson != hasToJson) {
      throw ArgumentError(
        'Both ${converterPrefix}FromJson and ${converterPrefix}ToJson must be provided together '
        'in $methodName().',
      );
    }

    if (!isEnum && hasEnumValues) {
      throw ArgumentError(
        'enumValues can only be provided when the $role type is an Enum. Got "$E".',
      );
    }

    if (hasEnumValues && hasFromJson) {
      throw ArgumentError(
        'Cannot provide both enumValues and ${converterPrefix}FromJson/${converterPrefix}ToJson '
        'in $methodName().',
      );
    }

    if (isEnum && !hasEnumValues && !hasFromJson) {
      final typeName = '$E';
      final enumName =
          typeName.endsWith('?') ? typeName.substring(0, typeName.length - 1) : typeName;
      throw ArgumentError(
        'enumValues must be provided when using an Enum in $methodName() '
        '(e.g. enumValues: $enumName.values).',
      );
    }

    if (!hasFromJson && !isEnum) {
      if (E != Null && <E>[] is List<List<dynamic>?>) {
        if (const <dynamic>[] is! E) {
          throw ArgumentError(
            'Nested typed List "$E" in $methodName() requires '
            '${converterPrefix}FromJson and ${converterPrefix}ToJson.',
          );
        }
      } else if (E != Null && <E>[] is List<Map<dynamic, dynamic>?>) {
        if (const <String, dynamic>{} is! E) {
          throw ArgumentError(
            'Nested typed Map "$E" in $methodName() requires '
            '${converterPrefix}FromJson and ${converterPrefix}ToJson.',
          );
        }
      } else if (!_supportedScalarTypes.contains(E)) {
        throw ArgumentError(
          'Unsupported $role type "$E" in $methodName(). '
          'Provide ${converterPrefix}FromJson and ${converterPrefix}ToJson for custom types.',
        );
      }
    }
  }

  ConfigEntry<T> _defineEntry<T>(
    String key,
    T defaultValue, {
    T Function(dynamic json)? fromJson,
    dynamic Function(T value)? toJson,
    bool Function(T value)? validate,
    T Function(T value)? normalize,
  }) {
    _validateKey(key, parameterName: 'key');

    final effectiveDefault =
        normalize != null ? _deepUnmodifiable<T>(normalize(defaultValue)) : defaultValue;
    if (validate != null && !validate(effectiveDefault)) {
      throw ArgumentError.value(
        defaultValue,
        'defaultValue',
        'failed validation for key "$key"',
      );
    }

    final keyPath = [..._prefixPath, key];
    final dynamic encodedDefault =
        effectiveDefault != null && toJson != null ? toJson(effectiveDefault) : effectiveDefault;

    if (_engine.saveDefaultValues) {
      _engine.writeDefault(keyPath, encodedDefault);
    } else {
      validateJsonValue(encodedDefault);
    }

    final entry = ConfigEntry._(
      keyPath: keyPath,
      defaultValue: effectiveDefault,
      engine: _engine,
      fromJson: fromJson,
      toJson: toJson,
      validate: validate,
      normalize: normalize,
    );
    _children[key] = entry;
    return entry;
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
  /// Provide [normalize] to clamp or canonicalize values (for example `(v) => v.clamp(0.0, 1.0)`
  /// or `(v) => v.trim()`) before validation on default setup, reads, and writes.
  ///
  /// Provide [validate] to enforce domain constraints (for example `(v) => v >= 1 && v <= 65535`).
  /// Invalid programmatic writes throw an [ArgumentError], while invalid stored values fall back
  /// to [defaultValue] on read.
  ///
  /// For non-nullable collections or enums, use [defineList], [defineMap], or [defineEnum].
  ///
  /// Throws an [ArgumentError] if [key] is empty, reserved (`schemaVersion` at root), duplicated at
  /// this level, if [T] is unsupported without converters, or if [defaultValue] fails [validate].
  ConfigEntry<T> define<T>(
    String key,
    T defaultValue, {
    T Function(dynamic json)? fromJson,
    dynamic Function(T value)? toJson,
    bool Function(T value)? validate,
    T Function(T value)? normalize,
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
      if (!_supportedScalarTypes.contains(T)) {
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
      validate: validate,
      normalize: normalize,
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
    final lookupTable = _enumLookup(values);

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
  /// For lists of `String`, `int`, `double`, `bool` (including nullable variants), or untyped JSON
  /// collections (`List<dynamic>`, `Map<String, dynamic>`), no converters are needed:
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
  /// Provide [validate] to enforce collection-level constraints (for example maximum length).
  /// Invalid defaults or programmatic writes throw an [ArgumentError], while invalid stored lists
  /// fall back to [defaultValue] on read.
  ConfigEntry<List<T>> defineList<T>(
    String key,
    List<T> defaultValue, {
    Iterable<T>? enumValues,
    T Function(dynamic json)? itemFromJson,
    dynamic Function(T value)? itemToJson,
    bool Function(List<T> value)? validate,
  }) {
    final isEnum = T != Null && <T>[] is List<Enum?>;

    _validateCollectionValueType<T>(
      methodName: 'defineList',
      role: 'list element',
      converterPrefix: 'item',
      isEnum: isEnum,
      hasEnumValues: enumValues != null,
      hasFromJson: itemFromJson != null,
      hasToJson: itemToJson != null,
    );

    final enumLookup = isEnum && enumValues != null ? _enumLookup(enumValues) : null;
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
      toJson: itemToJson != null
          ? (list) => [for (final e in list) e == null ? null : itemToJson(e)]
          : isEnum
              ? (list) => [for (final e in list) (e as Enum?)?.name]
              : null,
      validate: validate,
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
  /// Provide [validate] to enforce map-level constraints (for example maximum size). Invalid
  /// defaults or programmatic writes throw an [ArgumentError], while invalid stored maps fall back
  /// to [defaultValue] on read.
  ConfigEntry<Map<K, V>> defineMap<K, V>(
    String key,
    Map<K, V> defaultValue, {
    Iterable<K>? enumKeys,
    Iterable<V>? enumValues,
    V Function(dynamic json)? valueFromJson,
    dynamic Function(V value)? valueToJson,
    bool Function(Map<K, V> value)? validate,
  }) {
    final isEnumKey = <K>[] is List<Enum>;
    final isEnumValue = V != Null && <V>[] is List<Enum?>;

    if (!(isEnumKey || K == String || K == int || K == double || K == num)) {
      throw ArgumentError(
        'Keys in defineMap() only support String, int, double, num, or Enum. '
        'Got "$K" which is unsupported.',
      );
    }

    if (!isEnumKey && enumKeys != null) {
      throw ArgumentError(
        'enumKeys can only be provided when the map key type is an Enum. Got "$K".',
      );
    }

    if (isEnumKey && enumKeys == null) {
      throw ArgumentError(
        'enumKeys must be provided when using an Enum as key in defineMap() '
        '(e.g. enumKeys: $K.values).',
      );
    }

    _validateCollectionValueType<V>(
      methodName: 'defineMap',
      role: 'map value',
      converterPrefix: 'value',
      isEnum: isEnumValue,
      hasEnumValues: enumValues != null,
      hasFromJson: valueFromJson != null,
      hasToJson: valueToJson != null,
    );

    final keyEnumLookup = isEnumKey && enumKeys != null ? _enumLookup(enumKeys) : null;
    final valueEnumLookup = isEnumValue && enumValues != null ? _enumLookup(enumValues) : null;

    final unmodifiableDefault = Map<K, V>.unmodifiable(
      valueFromJson == null
          ? defaultValue.map((k, v) => MapEntry(k, _deepUnmodifiable<V>(v)))
          : defaultValue,
    );
    final isNullableValue = null is V;
    final keyPath = [..._prefixPath, key];
    Object? cachedSource;
    Map<K, V>? cachedValue;

    return _defineEntry<Map<K, V>>(
      key,
      unmodifiableDefault,
      fromJson: (json) {
        if (json is! Map) {
          cachedSource = null;
          cachedValue = null;
          return unmodifiableDefault;
        }

        if (identical(cachedSource, json)) {
          return cachedValue!;
        }

        final result = <K, V>{};
        for (final entry in json.entries) {
          final rawKey = entry.key.toString();
          final K? parsedKey;
          if (keyEnumLookup != null) {
            parsedKey = keyEnumLookup[rawKey];
          } else if (K == String) {
            parsedKey = rawKey as K;
          } else if (K == int) {
            parsedKey = int.tryParse(rawKey) as K?;
          } else if (K == double) {
            parsedKey = double.tryParse(rawKey) as K?;
          } else if (K == num) {
            parsedKey = num.tryParse(rawKey) as K?;
          } else {
            parsedKey = null;
          }
          if (parsedKey == null) continue;

          final rawValue = entry.value;
          if (rawValue == null) {
            if (isNullableValue) result[parsedKey] = null as V;
            continue;
          }
          if (valueFromJson != null) {
            try {
              result[parsedKey] = valueFromJson(rawValue);
            } catch (e, s) {
              _engine.reportError(
                'Failed to deserialize value for key "${entry.key}" in map entry $keyPath: $e',
                e,
                s,
              );
            }
            continue;
          }
          if (valueEnumLookup != null) {
            if (rawValue is String) {
              final parsed = valueEnumLookup[rawValue];
              if (parsed != null) result[parsedKey] = parsed;
            }
            continue;
          }
          if (_isDouble<V>() && rawValue is num) {
            result[parsedKey] = rawValue.toDouble() as V;
            continue;
          }
          if (rawValue is V) {
            result[parsedKey] = _deepUnmodifiable<V>(rawValue);
          }
        }

        final unmodifiableResult = Map<K, V>.unmodifiable(result);
        cachedSource = json;
        cachedValue = unmodifiableResult;
        return unmodifiableResult;
      },
      toJson: (map) => map.map((k, v) {
        final jsonKey = k is Enum ? k.name : k.toString();
        final jsonValue =
            v == null ? null : (valueToJson != null ? valueToJson(v) : (v is Enum ? v.name : v));
        return MapEntry(jsonKey, jsonValue);
      }),
      validate: validate,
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

    final subGroup = create(ConfigBuilder._(engine: _engine, prefixPath: [..._prefixPath, name]));
    _children[name] = subGroup;
    return subGroup;
  }
}

/// The typed bridge between the application schema and the underlying storage engine.
///
/// [ConfigEntry] represents a leaf node in the configuration tree.
final class ConfigEntry<T> {
  static const _noError = Object();

  // Hierarchical sequence of keys identifying this entry in storage.
  final List<String> _keyPath;

  /// The fallback value used when the setting is missing from storage or corrupted.
  final T defaultValue;

  // Optional converter from raw JSON values (Map, List, String, int, double, bool) to type T.
  final T Function(dynamic json)? _fromJson;

  // Optional converter from type T to JSON-serializable values.
  final dynamic Function(T value)? _toJson;

  // Optional value validator; rejects invalid writes and falls back to defaultValue on read.
  final bool Function(T value)? _validate;

  // Optional value normalizer applied on default setup, reads, and writes before validation.
  final T Function(T value)? _normalize;

  final ConfigEngine _engine;
  Object? _lastReadErrorValue = _noError;

  ConfigEntry._({
    required List<String> keyPath,
    required this.defaultValue,
    required ConfigEngine engine,
    T Function(dynamic)? fromJson,
    dynamic Function(T)? toJson,
    bool Function(T)? validate,
    T Function(T)? normalize,
  })  : _toJson = toJson,
        _fromJson = fromJson,
        _validate = validate,
        _normalize = normalize,
        _keyPath = keyPath,
        _engine = engine;

  dynamic get _encodedValue {
    final current = value;
    return current != null && _toJson != null ? _toJson(current) : current;
  }

  /// The current value of this configuration setting.
  ///
  /// Returns the in-memory cached value (applying any configured normalizer and falling back to
  /// [defaultValue] if unset, corrupt, or failing validation). For nullable entries
  /// (`ConfigEntry<T?>`), an explicit stored `null` is preserved rather than falling back to
  /// [defaultValue].
  ///
  /// Updating this property normalizes and validates the new value, writes to memory immediately,
  /// and schedules a debounced disk save. Throws an [ArgumentError] if validation fails or the
  /// value cannot be stored in JSON, or a [StateError] if the configuration has been disposed.
  T get value {
    final keyValue = _engine.read(_keyPath);
    if (keyValue == null && !(null is T && _engine.containsKey(_keyPath))) {
      _lastReadErrorValue = _noError;
      return defaultValue;
    }

    // Fast path for unguarded scalar/raw reads (no converter, normalizer, or validator).
    if (_fromJson == null && _normalize == null && _validate == null) {
      _lastReadErrorValue = _noError;
      if (keyValue == null) return null as T;
      if (keyValue is T) return _deepUnmodifiable<T>(keyValue);
      if (_isDouble<T>() && keyValue is num) return keyValue.toDouble() as T;
      return defaultValue;
    }

    try {
      final T decoded;
      if (keyValue == null) {
        decoded = null as T;
      } else if (_fromJson != null) {
        decoded = _fromJson(keyValue);
      } else if (keyValue is T) {
        decoded = keyValue;
      } else if (_isDouble<T>() && keyValue is num) {
        // Coerce JSON integers (e.g. 2) to double for double / double? entries.
        decoded = keyValue.toDouble() as T;
      } else {
        _lastReadErrorValue = _noError;
        return defaultValue;
      }

      final normalized = _normalize != null ? _normalize(decoded) : decoded;
      final isValid = _validate == null || _validate(normalized);
      _lastReadErrorValue = _noError;
      if (!isValid) return defaultValue;
      return _fromJson == null ? _deepUnmodifiable<T>(normalized) : normalized;
    } catch (e, s) {
      if (!identical(_lastReadErrorValue, keyValue)) {
        _lastReadErrorValue = keyValue;
        _engine.reportError('Failed to read entry at $_keyPath: $e', e, s);
      }
      return defaultValue;
    }
  }

  set value(T newValue) {
    _engine.ensureNotDisposed();
    final normalized = _normalize != null ? _normalize(newValue) : newValue;
    if (_validate != null && !_validate(normalized)) {
      throw ArgumentError.value(newValue, 'value', 'failed validation for entry $_keyPath');
    }
    final dynamic encodedValue =
        normalized != null && _toJson != null ? _toJson(normalized) : normalized;
    _engine.write(_keyPath, encodedValue);
  }

  /// Updates this entry's [value] by applying [updater] to its current value.
  ///
  /// Shorthand for `entry.value = updater(entry.value)`, particularly useful for updating
  /// unmodifiable lists and maps (e.g. `entry.update((list) => [...list, newItem])`).
  void update(T Function(T current) updater) {
    value = updater(value);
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

// Builds a name-to-enum lookup map from an iterable of enum values (ignoring nulls).
Map<String, X> _enumLookup<X>(Iterable<X> values) => {
      for (final e in values)
        if (e is Enum) e.name: e,
    };

// Recursively wraps nested Map and List values in unmodifiable views when the unmodifiable copy
// remains assignable to T, preventing in-place mutation of cached storage or default values.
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

// Extracts a runtime Type object for generic/nullable types (since `X == double?` is invalid syntax).
Type _typeOf<X>() => X;

final _nullableDoubleType = _typeOf<double?>();

final _supportedScalarTypes = <Type>{
  String,
  _typeOf<String?>(),
  int,
  _typeOf<int?>(),
  double,
  _nullableDoubleType,
  num,
  _typeOf<num?>(),
  bool,
  _typeOf<bool?>(),
  dynamic,
  Object,
  _typeOf<Object?>(),
  Null,
};

// Matches both double and double? so JSON ints (e.g. 2) can be coerced via .toDouble().
bool _isDouble<X>() => X == double || X == _nullableDoubleType;
