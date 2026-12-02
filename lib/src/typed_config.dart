import 'dart:convert';
import 'dart:io' show File, FileSystemException, PathNotFoundException;

import 'package:meta/meta.dart';
import 'package:typed_config/src/config_builder.dart';
import 'package:typed_config/src/config_engine.dart';
import 'package:typed_config/src/config_migrator.dart';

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

  /// Resets all settings within this group back to their default values and immediately saves to disk.
  Future<void> resetAll() async {
    builder.engine.resetGroup(builder.prefixPath);
    await builder.engine.flush();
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

  /// Loads configuration from [configFile], falling back to defaults if missing.
  ///
  /// Pass your [TypedConfig] definition class to [create] and add migration changes if needed:
  /// ```dart
  /// final config = await TypedConfig.initialize(
  ///   configFile: File('config.json'),
  ///   create: AppConfig.new, // Short for (builder) => AppConfig(builder)
  ///   schemaVersion: 2,
  ///   migrations: {
  ///     2: (migrator) {
  ///       migrator.rename(['oldKey'], ['newGroup', 'newKey']);
  ///       ...
  ///     }
  ///   }
  /// );
  /// ```
  ///
  /// Changes to configs are debounced by [debounceDuration] (defaulting to 300ms)
  /// before being atomically saved to disk.
  ///
  /// Set [watchConfigFile] to `true` to watch [configFile] for external disk modifications.
  /// When edited, updates are reloaded into memory, and reactive [ConfigEntry.changes] streams
  /// fire automatically.
  static Future<T> initialize<T extends TypedConfig>({
    required File configFile,
    bool watchConfigFile = false,
    required T Function(ConfigBuilder builder) create,
    bool saveDefaultValue = ConfigEngine.defaultSaveDefaultValue,
    int schemaVersion = 1,
    Map<int, MigrationHandler>? migrations,
    Duration debounceDuration = ConfigEngine.defaultDebounceDuration,
    void Function(String message)? onLog,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    if (schemaVersion < 1) {
      throw ArgumentError.value(schemaVersion, 'schemaVersion', 'must be at least 1');
    }

    var inMemoryCache = <String, dynamic>{};
    var isFileExist = true;
    List<int>? rawBytes;
    String? initialDiskContent;

    // Retry briefly to handle transient file lock contention (especially on Windows)
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        rawBytes = await configFile.absolute.readAsBytes();
        break;
      } on PathNotFoundException {
        isFileExist = false;
        onLog?.call('[typed_config] Config file not found. Starting with defaults.');
        break;
      } on FileSystemException catch (e, s) {
        if (attempt == 2) {
          onLog?.call('[typed_config] Failed to read ${configFile.absolute.path}: $e');
          onError?.call(e, s);
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }

    if (rawBytes != null) {
      try {
        var rawJson = utf8.decode(rawBytes);
        // Edge case: remove utf-8 BOM (Byte Order Mark)
        if (rawJson.startsWith('\uFEFF')) {
          rawJson = rawJson.substring(1);
        }

        final decodedJson = jsonDecode(rawJson);

        if (decodedJson is Map<String, dynamic>) {
          inMemoryCache = decodedJson;
          initialDiskContent = rawJson;
          onLog?.call('[typed_config] Loaded configuration from ${configFile.absolute.path}');
        } else {
          onLog?.call(
            '[typed_config] File content is not a JSON object. Starting with defaults.',
          );
          await _quarantineFile(configFile.absolute, onLog: onLog, onError: onError);
          onError?.call(
            const FormatException('Config file content is not a JSON object.'),
            StackTrace.current,
          );
        }
      } on FormatException catch (e, s) {
        onLog?.call(
          '[typed_config] Corrupted config file ${configFile.absolute.path}. Starting with defaults.',
        );
        await _quarantineFile(configFile.absolute, onLog: onLog, onError: onError);
        onError?.call(e, s);
      }
    }

    final engine = ConfigEngine(
      storedConfigFile: configFile.absolute,
      inMemoryCache: inMemoryCache,
      initialDiskContent: initialDiskContent,
      schemaVersion: schemaVersion,
      saveDefaultValue: saveDefaultValue,
      debounceDuration: debounceDuration,
      onLog: onLog,
      onError: onError,
    );

    try {
      _runMigrations(
        engine: engine,
        schemaVersion: schemaVersion,
        migrations: migrations,
        isFirstSetup: !isFileExist || inMemoryCache.isEmpty,
        onLog: onLog,
        onError: onError,
      );

      final builder = ConfigBuilder(engine: engine, prefixPath: const []);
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
  static T inMemory<T extends TypedConfig>({
    required T Function(ConfigBuilder builder) create,
    Map<String, dynamic>? initialData,
    bool saveDefaultValue = ConfigEngine.defaultSaveDefaultValue,
    int schemaVersion = 1,
    Map<int, MigrationHandler>? migrations,
    void Function(String message)? onLog,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    if (schemaVersion < 1) {
      throw ArgumentError.value(schemaVersion, 'schemaVersion', 'must be at least 1');
    }

    // Copy to prevent outside callers from modifying the map directly (which would bypass change
    // listeners and writing to disk) and to ensure the map is mutable if const was passed.
    final inMemoryCache = initialData != null
        ? jsonDecode(jsonEncode(initialData)) as Map<String, dynamic>
        : <String, dynamic>{};
    onLog?.call('[typed_config] Initialized in-memory configuration.');

    final engine = ConfigEngine(
      inMemoryCache: inMemoryCache,
      schemaVersion: schemaVersion,
      saveDefaultValue: saveDefaultValue,
      onLog: onLog,
      onError: onError,
    );

    try {
      _runMigrations(
        engine: engine,
        schemaVersion: schemaVersion,
        migrations: migrations,
        isFirstSetup: initialData == null || inMemoryCache.isEmpty,
        onLog: onLog,
        onError: onError,
      );

      final builder = ConfigBuilder(engine: engine, prefixPath: const []);

      return create.call(builder);
    } catch (_) {
      engine.dispose(flush: false);
      rethrow;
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
        // Fallback for file lock contention (especially on Windows)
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

    // Delete any older .corrupt file for this specific config file so only 1 exists
    try {
      final dir = configFile.absolute.parent;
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
    bool isFirstSetup = false,
    void Function(String message)? onLog,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    if (isFirstSetup) {
      engine.writeFirst(schemaVersionKey, schemaVersion);
      return; // Exit. Migration is not needed
    }

    final rawVersion = engine.read([schemaVersionKey]);
    final currentSchemaVersion = rawVersion is num && rawVersion >= 1 ? rawVersion.toInt() : 1;

    if (currentSchemaVersion < schemaVersion) {
      for (int i = currentSchemaVersion + 1; i <= schemaVersion; i++) {
        final migrator = migrations?[i];
        if (migrator != null) {
          try {
            migrator.call(ConfigMigrator(configEngine: engine, fromVersion: i - 1, toVersion: i));
            onLog?.call('[typed_config] Migrated config schema from v${i - 1} to v$i.');
          } catch (e, s) {
            onLog?.call('[typed_config] Migration from v${i - 1} to v$i failed: $e');
            onError?.call(e, s);
            rethrow;
          }
        }

        engine.write([schemaVersionKey], i);
      }
      engine.markDirty();
    } else if (currentSchemaVersion > schemaVersion) {
      onLog?.call(
        '[typed_config] Config schema version ($currentSchemaVersion) is newer than current version ($schemaVersion).',
      );
    }

    // Strictly guarantees schemaVersion is at index 0 of the JSON map
    final targetVersion =
        currentSchemaVersion < schemaVersion ? schemaVersion : currentSchemaVersion;
    engine.writeFirst(schemaVersionKey, targetVersion);
  }

  /// Whether [dispose] has been called on this configuration instance.
  bool get isDisposed => builder.engine.isDisposed;

  /// Immediately persists all pending in-memory configuration changes to disk.
  Future<void> flush() async {
    await builder.engine.flush();
  }

  /// Clears all stored in-memory configuration overrides and immediately saves to disk.
  /// Preserves the configured schema version.
  Future<void> resetAll() async {
    builder.engine.resetAll();
    builder.engine.writeFirst(schemaVersionKey, builder.engine.schemaVersion);
    await flush();
  }

  /// Releases active timers, watchers, and streams, saving any pending changes synchronously.
  void dispose() {
    builder.engine.dispose();
  }
}
