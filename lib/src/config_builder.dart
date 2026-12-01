import 'package:collection/collection.dart';
import 'package:meta/meta.dart';
import 'package:typed_config/src/config_engine.dart';
import 'package:typed_config/src/typed_config.dart';

enum _KeyKind { entry, group }

/// A config construction context passed to [TypedConfig] constructors.
///
/// Used during application setup to declare strongly-typed [ConfigEntry] instances
/// and organized domain-driven [group]s with automatic key path prefixing.
final class ConfigBuilder {
  @internal
  final ConfigEngine engine;

  /// The hierarchical key path segments prepended to entries defined in this builder.
  @internal
  final List<String> prefixPath;

  final Map<String, _KeyKind> _definedKeys = {};

  /// Creates a [ConfigBuilder] with the given [engine] and [prefixPath].
  @internal
  ConfigBuilder({
    required this.engine,
    required this.prefixPath,
  });

  void _validateKey(String key, {required String parameterName}) {
    if (key.trim().isEmpty) {
      throw ArgumentError.value(key, parameterName, 'must not be empty or whitespace-only');
    }

    if (prefixPath.isEmpty && key == TypedConfig.schemaVersionKey) {
      throw ArgumentError.value(
        key,
        parameterName,
        'is reserved at the root level for schema versioning',
      );
    }

    final existing = _definedKeys[key];
    if (existing != null) {
      final fullPath = [...prefixPath, key];
      throw ArgumentError.value(
        key,
        parameterName,
        'collides with an already defined ${existing.name} at path $fullPath',
      );
    }
  }

  /// Defines a strongly-typed configuration entry.
  ///
  /// [key] is the name of the config at the current hierarchy level.
  /// [defaultValue] is used when the config is invalid or missing from storage.
  ///
  /// Provide [fromJson] and [toJson] for custom objects or types that need
  /// conversion to and from JSON. Standard types (`String`, `int`, `double`, `bool`)
  /// will be handled automatically. For collections, use [defineList] or [defineMap].
  ConfigEntry<T> define<T>(
    String key,
    T defaultValue, {
    T Function(dynamic json)? fromJson,
    dynamic Function(T value)? toJson,
  }) {
    _validateKey(key, parameterName: 'key');

    if (fromJson == null) {
      final isList = (T != Null && <T>[] is List<List<dynamic>?>) || defaultValue is List;
      if (isList) {
        throw ArgumentError(
          'Use defineList() instead of define() for List entries '
          '(or provide custom fromJson/toJson).',
        );
      }
      final isMap = (T != Null && <T>[] is List<Map<dynamic, dynamic>?>) || defaultValue is Map;
      if (isMap) {
        throw ArgumentError(
          'Use defineMap() instead of define() for Map entries '
          '(or provide custom fromJson/toJson).',
        );
      }
    }

    final keyPath = [...prefixPath, key];

    if (engine.saveDefaultValue) {
      final dynamic encodedDefault =
          defaultValue != null && toJson != null ? toJson(defaultValue) : defaultValue;
      engine.writeDefault(keyPath, encodedDefault);
    }

    _definedKeys[key] = _KeyKind.entry;

    return ConfigEntry(
      keyPath: keyPath,
      defaultValue: defaultValue,
      engine: engine,
      fromJson: fromJson,
      toJson: toJson,
    );
  }

  /// Defines an enum configuration entry with automatic string serialization.
  ///
  /// Matches stored JSON string values against [values] and falls back to
  /// [defaultValue] if the stored value is invalid or absent.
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

    return define<E>(
      key,
      defaultValue,
      fromJson: (jsonValue) => lookupTable[jsonValue] ?? defaultValue,
      toJson: (enumValue) => enumValue?.name,
    );
  }

  /// Defines a list configuration entry, automatically casting elements from JSON.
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
  /// For lists of custom objects, provide [itemFromJson] and [itemToJson]
  /// to convert each individual element:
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

    if (!isEnum && enumValues != null) {
      throw ArgumentError(
        'enumValues can only be provided when the list element type is an Enum. '
        'Got "$T".',
      );
    }

    if (isEnum && enumValues == null && itemFromJson == null) {
      throw ArgumentError(
        'enumValues must be provided when using an Enum in defineList '
        '(e.g. enumValues: $T.values).',
      );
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

    return define<List<T>>(
      key,
      unmodifiableDefault,
      fromJson: (json) {
        if (json is! List) return unmodifiableDefault;

        final items = <T>[];
        for (final rawItem in json) {
          if (rawItem == null) {
            if (isNullable) items.add(null as T);
            continue;
          }
          if (itemFromJson != null) {
            try {
              items.add(itemFromJson(rawItem));
            } catch (_) {}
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
        return List.unmodifiable(items);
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

    if (!isEnumValue && enumValues != null) {
      throw ArgumentError(
        'enumValues can only be provided when the map value type is an Enum. '
        'Got "$V".',
      );
    }

    if (isEnumValue && enumValues == null && valueFromJson == null) {
      throw ArgumentError(
        'enumValues must be provided when using an Enum as value in defineMap '
        '(e.g. enumValues: $V.values).',
      );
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

    return define<Map<K, V>>(
      key,
      unmodifiableDefault,
      fromJson: (json) {
        if (json is! Map) return unmodifiableDefault;

        K? parseKey(dynamic rawKey) {
          final str = rawKey.toString();
          if (keyEnumLookup != null) return keyEnumLookup[str];
          if (K == String) return str as K;
          if (K == int) return int.tryParse(str) as K?;
          if (K == double) return double.tryParse(str) as K?;
          if (K == num) return num.tryParse(str) as K?;
          return null;
        }

        (bool, V?) parseValue(dynamic rawValue) {
          if (rawValue == null) {
            if (isNullableValue) return (true, null);
            return (false, null);
          }
          if (valueFromJson != null) {
            try {
              return (true, valueFromJson(rawValue));
            } catch (_) {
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

          final (ok, v) = parseValue(entry.value);
          if (ok) {
            result[k] = v as V;
          }
        }
        return Map.unmodifiable(result);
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
  /// Entries declared within the returned group automatically have [name]
  /// prepended to their key path.
  /// ```dart
  /// final class AppConfig(super.builder) extends TypedConfig {
  ///  final language = builder.define('language', 'en');
  ///
  ///  final ui = builder.group('ui', UiConfig.new);
  /// }
  /// ```
  G group<G extends ConfigGroup>(String name, G Function(ConfigBuilder builder) create) {
    _validateKey(name, parameterName: 'name');
    _definedKeys[name] = _KeyKind.group;

    return create(ConfigBuilder(engine: engine, prefixPath: [...prefixPath, name]));
  }
}

/// The typed bridge between the application schema and the untyped [ConfigEngine].
///
/// [ConfigEntry] represents a leaf node in the configuration tree.
final class ConfigEntry<T> {
  /// The hierarchical sequence of keys identifying this entry in storage.
  @internal
  final List<String> keyPath;

  /// The fallback value used when the setting is missing from storage or corrupted.
  final T defaultValue;

  /// Optional converter from raw JSON values (`Map`, `List`, `String`, `bool`) to type [T].
  @internal
  final T Function(dynamic json)? fromJson;

  /// Optional converter from type [T] to JSON-serializable values.
  @internal
  final dynamic Function(T value)? toJson;

  final ConfigEngine _engine;

  /// Creates a [ConfigEntry] bound to [keyPath] and backed by [engine].
  @internal
  ConfigEntry({
    required this.keyPath,
    required this.defaultValue,
    required ConfigEngine engine,
    this.fromJson,
    this.toJson,
  }) : _engine = engine;

  /// The current value of this configuration setting.
  ///
  /// Returns the in-memory cached value, or [defaultValue] if unset.
  /// Updating this property writes to memory immediately and schedules a
  /// debounced disk save.
  T get value {
    if (!_engine.containsKey(keyPath)) return defaultValue;
    final keyValue = _engine.read(keyPath);
    if (keyValue == null) {
      if (null is T) return null as T;
      return defaultValue;
    }
    if (fromJson != null) {
      try {
        return fromJson!(keyValue);
      } catch (_) {
        return defaultValue;
      }
    }
    if (keyValue is T) return keyValue;

    // At this point, the only valid case left is when T is double or double? but the value
    // was decoded as an integer (e.g. 2 instead of 2.0), so we coerce it to double.
    if (_isDouble<T>() && keyValue is num) {
      return keyValue.toDouble() as T;
    }

    return defaultValue;
  }

  set value(T newValue) {
    final dynamic encodedValue = newValue != null && toJson != null ? toJson!(newValue) : newValue;
    _engine.write(keyPath, encodedValue);
  }

  /// Revert this entry value back to [defaultValue].
  void reset() {
    if (_engine.saveDefaultValue) {
      value = defaultValue;
    } else {
      _engine.remove(keyPath);
    }
  }

  @Deprecated('Use isDefault instead. Will be removed in 1.0.0.')
  bool get isModified => !isDefault;

  /// Whether this entry currently holds its [defaultValue].
  bool get isDefault => const DeepCollectionEquality().equals(value, defaultValue);

  /// A broadcast stream that emits whenever this entry's value changes.
  ///
  /// Emits the new [value] each time this setting is modified, [reset], or affected
  /// by a parent group modification. Duplicate or unchanged values are ignored using
  /// deep collection equality against each listener's last observed value.
  ///
  /// Note: Only emits subsequent changes; does not emit the current value
  /// upon initial subscription.
  late final Stream<T> changes = Stream<T>.multi((controller) {
    var lastValue = value;
    final sub = _engine.watchKey(keyPath).listen(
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
  String toString() => 'ConfigEntry<$T>($keyPath: $value)';
}

/// Recursively wraps nested [Map] and [List] values in unmodifiable views
/// when the unmodifiable copy remains assignable to [T], preventing in-place
/// mutation of cached storage or default values.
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

/// Helper to extract a runtime [Type] object for generic types.
///
/// In Dart syntax, nullable type literals like `double?` cannot be written
/// directly as bare expressions (e.g. `X == double?` is a syntax error).
/// Passing the type as a generic type argument avoids this syntax limitation.
Type _typeOf<X>() => X;

final _nullableDoubleType = _typeOf<double?>();

/// Returns `true` if [X] is either `double` or `double?`.
///
/// In standard JSON, numbers without decimal points (e.g. `1` or `42`) are
/// parsed by `jsonDecode` as [int]. Because Dart's [int] is not a subtype of
/// [double] or `double?`, incoming integers must be explicitly coerced using
/// `.toDouble()`. This helper allows checking both nullable and non-nullable
/// double types so coercion works reliably in `define`, `defineList`, and `defineMap`.
bool _isDouble<X>() => X == double || X == _nullableDoubleType;
