library;

import 'dart:convert';
import 'dart:io' show File, FileSystemException, PathNotFoundException;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';
import 'package:typed_config/src/config_engine.dart';

part 'config_builder.dart';
part 'config_migrator.dart';

// TODO: remove deprecated in 1.0
@Deprecated('Use TypedConfig instead. Will be removed in 1.0.0.')
typedef Config = TypedConfig;

/// Base class for nested configuration groups declared via [ConfigBuilder.group].
///
/// Extend this class to organize related settings under a shared namespace:
/// ```dart
/// final class UiConfig(super.builder) extends ConfigGroup {
///   final themeMode = builder.defineEnum('themeMode', ThemeMode.system, values: ThemeMode.values);
///   final fontScale = builder.define('fontScale', 1.0);
/// }
/// ```
abstract base class ConfigGroup {
  /// The builder context used to define entries and nested groups for this group.
  @protected
  @visibleForTesting
  final ConfigBuilder builder;

  /// Creates a configuration group bound to [builder].
  ConfigGroup(this.builder);

  /// Whether all entries within this group (and its nested sub-groups) currently hold their
  /// default values.
  bool get isDefault => builder._isAllDefault;

  /// Returns a JSON-serializable map snapshot of this group's configuration.
  ///
  /// When [includeDefaults] is `false` (the default), returns a deep copy of the currently stored
  /// subtree for this group (or an empty map if no entries in this group are stored). When `true`,
  /// returns all defined entries and nested sub-groups with their current effective values
  /// (including defaults).
  ///
  /// The returned map is a fresh copy; mutating it does not affect the configuration store.
  Map<String, dynamic> toJson({bool includeDefaults = false}) {
    if (!includeDefaults) {
      final rawGroup = builder._engine.read(builder._prefixPath);
      if (rawGroup is Map) {
        return deepCopyJsonValue(rawGroup) as Map<String, dynamic>;
      }
      return <String, dynamic>{};
    }
    return builder._toJsonWithDefaults();
  }

  /// Resets all entries within this group (and its nested sub-groups) back to their default
  /// values.
  ///
  /// When `saveDefaultValues` is `false` (the default), this group's keys are removed from disk.
  /// When `true`, default values are written to disk.
  void resetAll() {
    builder._engine.resetGroup(builder._prefixPath);
  }
}

/// Base class for strongly-typed application config schemas.
///
/// Extend this class to define your configs:
/// ```dart
/// final class AppConfig(super.builder) extends TypedConfig {
///   final theme = builder.define('theme', 'system');
///   final volume = builder.define('volume', 0.8);
///   final audio = builder.group('audio', AudioConfig.new);
/// }
/// ```
abstract base class TypedConfig {
  /// The builder context used to define entries and groups for this config.
  @protected
  @visibleForTesting
  final ConfigBuilder builder;

  /// Creates a configuration schema bound to [builder].
  TypedConfig(this.builder);

  /// Key used in root storage to track schema version for migrations.
  static const String schemaVersionKey = 'schemaVersion';

  /// Default value for the `saveDefaultValues` option in [initialize] and [inMemory].
  static const bool defaultSaveDefaultValues = false;

  /// Default debounce delay before persisting in-memory changes to disk in [initialize].
  static const Duration defaultDebounceDuration = Duration(milliseconds: 300);

  /// Loads configuration from [configFile], falling back to defaults if missing.
  ///
  /// Pass your [TypedConfig] definition class to [create] and add migration handlers if needed:
  /// ```dart
  /// final config = await TypedConfig.initialize(
  ///   configFile: File('config.json'),
  ///   create: AppConfig.new, // Short for (builder) => AppConfig(builder)
  ///   schemaVersion: 2,
  ///   migrations: {
  ///     2: (migrator) {
  ///       migrator.rename(['oldKey'], ['newGroup', 'newKey']);
  ///       // ...
  ///     },
  ///   },
  /// );
  /// ```
  ///
  /// If [configFile] contains malformed JSON or a non-object JSON value, it is quarantined beside
  /// the original file with a `.corrupt` suffix (keeping only the latest quarantine copy), reported
  /// to [onError], and replaced with defaults.
  ///
  /// When [saveDefaultValues] is `false` (defaulting to [defaultSaveDefaultValues]), only
  /// explicitly modified values and [schemaVersionKey] are written to disk. When `true`, all
  /// defined entry defaults are populated and persisted on startup.
  ///
  /// Changes to configs are debounced by [debounceDuration] (defaulting to
  /// [defaultDebounceDuration]) before being atomically saved to disk.
  ///
  /// Set [watchConfigFile] to `true` to watch [configFile] for external disk modifications. When
  /// edited, updates are reloaded into memory, and reactive [ConfigEntry.changes] streams fire
  /// automatically.
  ///
  /// Provide [onLog] for informational diagnostics and [onError] to observe I/O, parsing,
  /// deserialization, or migration failures.
  ///
  /// Throws an [ArgumentError] if [schemaVersion] is less than `1` or if [migrations] contains any
  /// target version less than `2` or greater than [schemaVersion].
  static Future<T> initialize<T extends TypedConfig>({
    required File configFile,
    required T Function(ConfigBuilder builder) create,
    bool watchConfigFile = false,
    bool saveDefaultValues = defaultSaveDefaultValues,
    int schemaVersion = 1,
    Map<int, MigrationHandler>? migrations,
    Duration debounceDuration = defaultDebounceDuration,
    void Function(String message)? onLog,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    _validateSchemaAndMigrations(schemaVersion, migrations);

    final absoluteFile = configFile.absolute;
    var inMemoryCache = <String, dynamic>{};
    List<int>? rawBytes;
    String? initialDiskContent;

    // Retry briefly to handle transient file lock contention (especially on Windows).
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        rawBytes = await absoluteFile.readAsBytes();
        break;
      } on PathNotFoundException {
        onLog?.call('[typed_config] Config file not found. Starting with defaults.');
        break;
      } on FileSystemException catch (e, s) {
        if (attempt == 2) {
          onLog?.call('[typed_config] Failed to read ${absoluteFile.path}: $e');
          onError?.call(e, s);
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }

    if (rawBytes != null) {
      try {
        final rawJson = utf8.decode(rawBytes);
        final decodedJson = jsonDecode(rawJson);

        if (decodedJson is Map<String, dynamic>) {
          inMemoryCache = decodedJson;
          initialDiskContent = rawJson;
          onLog?.call('[typed_config] Loaded configuration from ${absoluteFile.path}');
        } else {
          onLog?.call(
            '[typed_config] File content is not a JSON object. Starting with defaults.',
          );
          await _quarantineFile(absoluteFile, onLog: onLog, onError: onError);
          onError?.call(
            const FormatException('Config file content is not a JSON object.'),
            StackTrace.current,
          );
        }
      } on FormatException catch (e, s) {
        onLog?.call(
          '[typed_config] Corrupted config file ${absoluteFile.path}. Starting with defaults.',
        );
        await _quarantineFile(absoluteFile, onLog: onLog, onError: onError);
        onError?.call(e, s);
      }
    }

    final engine = ConfigEngine.onDisk(
      configFile: absoluteFile,
      inMemoryCache: inMemoryCache,
      initialDiskContent: initialDiskContent,
      schemaVersion: schemaVersion,
      saveDefaultValues: saveDefaultValues,
      debounceDuration: debounceDuration,
      onLog: onLog,
      onError: onError,
    );

    try {
      _runMigrations(
        engine: engine,
        schemaVersion: schemaVersion,
        migrations: migrations,
      );

      final builder = ConfigBuilder._(engine: engine, prefixPath: const []);
      final userConfig = create.call(builder);
      await engine.flush();

      if (watchConfigFile) {
        engine.watchConfigFile();
      }

      return userConfig;
    } catch (_) {
      engine.dispose(flush: false);
      rethrow;
    }
  }

  /// Creates an in-memory configuration instance without file persistence.
  ///
  /// Ideal for unit tests, headless environments, or transient application state:
  /// ```dart
  /// final testConfig = TypedConfig.inMemory(
  ///   create: AppConfig.new,
  ///   initialData: {'volume': 0.5},
  ///   schemaVersion: 2,
  ///   migrations: {
  ///     2: (migrator) {
  ///       migrator.rename(['volume'], ['audio', 'volume']);
  ///     },
  ///   },
  /// );
  /// ```
  ///
  /// If [initialData] is provided, it is deep-copied so subsequent external mutations do not affect
  /// the in-memory store. [saveDefaultValues], [onLog], and [onError] behave identically to
  /// [initialize], without touching disk.
  ///
  /// Throws an [ArgumentError] if [schemaVersion] is less than `1` or if [migrations] contains any
  /// target version less than `2` or greater than [schemaVersion].
  static T inMemory<T extends TypedConfig>({
    required T Function(ConfigBuilder builder) create,
    Map<String, dynamic>? initialData,
    bool saveDefaultValues = defaultSaveDefaultValues,
    int schemaVersion = 1,
    Map<int, MigrationHandler>? migrations,
    void Function(String message)? onLog,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    _validateSchemaAndMigrations(schemaVersion, migrations);

    // Copy to prevent outside callers from modifying the map directly (which would bypass change
    // listeners and writing to disk) and to ensure the map is mutable if const was passed.
    final inMemoryCache = initialData != null
        ? jsonDecode(jsonEncode(initialData)) as Map<String, dynamic>
        : <String, dynamic>{};
    onLog?.call('[typed_config] Initialized in-memory configuration.');

    final engine = ConfigEngine.inMemory(
      inMemoryCache: inMemoryCache,
      schemaVersion: schemaVersion,
      saveDefaultValues: saveDefaultValues,
      onLog: onLog,
      onError: onError,
    );

    try {
      _runMigrations(
        engine: engine,
        schemaVersion: schemaVersion,
        migrations: migrations,
      );

      final builder = ConfigBuilder._(engine: engine, prefixPath: const []);

      return create.call(builder);
    } catch (_) {
      engine.dispose(flush: false);
      rethrow;
    }
  }

  static void _validateSchemaAndMigrations(
    int schemaVersion,
    Map<int, MigrationHandler>? migrations,
  ) {
    if (schemaVersion < 1) {
      throw ArgumentError.value(schemaVersion, 'schemaVersion', 'must be at least 1');
    }
    if (migrations == null) return;

    for (final targetVersion in migrations.keys) {
      if (targetVersion < 2) {
        throw ArgumentError.value(
          targetVersion,
          'migrations',
          'migration target version must be at least 2',
        );
      }
      if (targetVersion > schemaVersion) {
        throw ArgumentError.value(
          targetVersion,
          'migrations',
          'migration target version ($targetVersion) exceeds schemaVersion ($schemaVersion)',
        );
      }
    }
  }

  static Future<void> _quarantineFile(
    File configFile, {
    void Function(String message)? onLog,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    if (!await configFile.exists()) return;

    final now = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    final timestamp =
        '${now.year}${pad(now.month)}${pad(now.day)}_${pad(now.hour)}${pad(now.minute)}${pad(now.second)}';
    final corruptFile = File('${configFile.path}.$timestamp.corrupt');

    try {
      try {
        await configFile.rename(corruptFile.path);
      } on FileSystemException {
        // Fallback for file lock contention (especially on Windows).
        await configFile.copy(corruptFile.path);
        try {
          await configFile.delete();
        } catch (_) {}
      }
      onLog?.call('[typed_config] Quarantined corrupted config file to ${corruptFile.path}');
    } catch (e, s) {
      onLog?.call('[typed_config] Failed to quarantine corrupt config file: $e');
      onError?.call(e, s);
      return;
    }

    // Delete any older .corrupt file for this specific config file so only 1 exists.
    try {
      final dir = configFile.parent;
      if (await dir.exists()) {
        final targetPath = normalizeFilePath(configFile.path);
        final prefix = '$targetPath.';
        final newCorruptPath = normalizeFilePath(corruptFile.path);

        await for (final entity in dir.list()) {
          if (entity is! File) continue;
          final entityPath = normalizeFilePath(entity.path);
          if (entityPath == newCorruptPath) continue;
          if (entityPath.startsWith(prefix) && entityPath.endsWith('.corrupt')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  static void _runMigrations({
    required ConfigEngine engine,
    required int schemaVersion,
    required Map<int, MigrationHandler>? migrations,
  }) {
    if (engine.raw.isEmpty) {
      engine.writeFirst(schemaVersionKey, schemaVersion);
      return; // Fresh setup needs no migration.
    }

    final rawVersion = engine.read([schemaVersionKey]);
    final currentSchemaVersion = rawVersion is num && rawVersion >= 1 ? rawVersion.toInt() : 1;

    if (currentSchemaVersion < schemaVersion) {
      for (int i = currentSchemaVersion + 1; i <= schemaVersion; i++) {
        final migrator = migrations?[i];
        if (migrator != null) {
          try {
            migrator.call(ConfigMigrator._(engine: engine, fromVersion: i - 1, toVersion: i));
            engine.log('Migrated config schema from v${i - 1} to v$i.');
          } catch (e, s) {
            engine.reportError('Migration from v${i - 1} to v$i failed: $e', e, s);
            rethrow;
          }
        }

        engine.write([schemaVersionKey], i);
      }
      engine.markDirty();
    } else if (currentSchemaVersion > schemaVersion) {
      engine.log(
        'Config schema version ($currentSchemaVersion) is newer than current version '
        '($schemaVersion).',
      );
    }

    // Strictly guarantees schemaVersion is at index 0 of the JSON map.
    final targetVersion =
        currentSchemaVersion < schemaVersion ? schemaVersion : currentSchemaVersion;
    engine.writeFirst(schemaVersionKey, targetVersion);
  }

  /// Whether [dispose] has been called on this configuration instance.
  bool get isDisposed => builder._engine.isDisposed;

  /// Whether all entries in this configuration (and its nested groups) currently hold their
  /// default values.
  bool get isDefault => builder._isAllDefault;

  /// Returns a JSON-serializable map snapshot of this configuration.
  ///
  /// When [includeDefaults] is `false` (the default), returns a deep copy of the currently stored
  /// configuration map (matching what is persisted to disk). When `true`, returns all defined
  /// entries and nested groups with their current effective values (including defaults and
  /// [schemaVersionKey]).
  ///
  /// The returned map is a fresh copy; mutating it does not affect the configuration store.
  Map<String, dynamic> toJson({bool includeDefaults = false}) {
    if (!includeDefaults) {
      return deepCopyJsonValue(builder._engine.raw) as Map<String, dynamic>;
    }
    return <String, dynamic>{
      schemaVersionKey: builder._engine.read([schemaVersionKey]) ?? builder._engine.schemaVersion,
      ...builder._toJsonWithDefaults(),
    };
  }

  /// Immediately persists all pending in-memory configuration changes to disk.
  Future<void> flush() async {
    await builder._engine.flush();
  }

  /// Resets all entries back to their default values.
  ///
  /// When `saveDefaultValues` is `false` (the default), all configurations are removed from disk.
  /// When `true`, all default values are written to disk.
  void resetAll() {
    builder._engine.resetAll(schemaVersionKey);
  }

  /// Releases active timers, watchers, and streams, saving any pending changes synchronously.
  ///
  /// Subsequent writes or resets on entries or groups of this instance throw a [StateError].
  void dispose() {
    builder._engine.dispose();
  }
}
