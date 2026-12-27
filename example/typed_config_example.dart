// @dart = 3.13

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:typed_config/typed_config.dart';

/// ====== Enums & Custom Serializable Objects =====================================================

// NOTE: This example uses Dart 3.13+ Primary Constructors syntax.
// If your project uses Dart 3.2 - 3.12, see the README for standard constructor patterns.

enum ThemeMode { system, light, dark }

enum LogLevel { debug, info, warn, error }

final class const WindowSize(final int width, final int height) {
  factory fromJson(dynamic json) {
    if (json is Map) {
      final width = (json['width'] as num?)?.toInt() ?? 1280;
      final height = (json['height'] as num?)?.toInt() ?? 720;
      return WindowSize(width, height);
    }
    return const WindowSize(1280, 720);
  }

  Map<String, dynamic> toJson() => {'width': width, 'height': height};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WindowSize && width == other.width && height == other.height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '${width}x$height';
}

final class const WorkspaceBookmark(final String name, final String path) {
  factory fromJson(dynamic json) {
    if (json is Map && json['name'] is String && json['path'] is String) {
      return WorkspaceBookmark(json['name'] as String, json['path'] as String);
    }
    throw FormatException('Invalid WorkspaceBookmark: $json');
  }

  Map<String, dynamic> toJson() => {'name': name, 'path': path};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkspaceBookmark && name == other.name && path == other.path;

  @override
  int get hashCode => Object.hash(name, path);

  @override
  String toString() => '$name ($path)';
}

/// ====== Defining Config & Nested Groups (using Dart 3.13+ Primary Constructors) =================

/// Nested sub-group: 'ui.editor.*'
final class EditorConfig(super.builder) extends ConfigGroup {
  final tabSize = builder.define('tabSize', 2, validate: (v) => v >= 1 && v <= 16);
  final wordWrap = builder.define('wordWrap', true);
}

/// Sub-group for UI settings: 'ui.*'
final class UiConfig(super.builder) extends ConfigGroup {
  // Non-nullable and nullable enum entries
  final themeMode = builder.defineEnum('themeMode', ThemeMode.system, values: ThemeMode.values);
  final accentTheme = builder.defineEnum<ThemeMode?>('accentTheme', null, values: ThemeMode.values);
  final compactMode = builder.define('compactMode', false);
  final fontScale = builder.define('fontScale', 1.0, normalize: (v) => v.clamp(0.5, 2.0));

  // Nested sub-group inside a group
  final editor = builder.group('editor', EditorConfig.new);
}

/// Main application configuration.
final class AppConfig(super.builder) extends TypedConfig {
  // Scalar entries (String, bool, int, double) and nullable entries
  final language = builder.define('language', 'en');
  final autoCheckUpdates = builder.define('autoCheckUpdates', true);
  final nickname = builder.define<String?>('nickname', 'Guest');

  // Custom serializable object entry
  final windowSize = builder.define(
    'windowSize',
    const WindowSize(1280, 720),
    fromJson: WindowSize.fromJson,
    toJson: (size) => size.toJson(),
  );

  // List entries: scalars (with validation), enums, and custom objects
  final recentFiles = builder.defineList<String>(
    'recentFiles',
    const <String>[],
    validate: (list) => list.length <= 10,
  );
  final enabledLogLevels = builder.defineList<LogLevel>('enabledLogLevels', const [
    LogLevel.warn,
    LogLevel.error,
  ], enumValues: LogLevel.values);
  final bookmarks = builder.defineList<WorkspaceBookmark>(
    'bookmarks',
    const <WorkspaceBookmark>[],
    itemFromJson: WorkspaceBookmark.fromJson,
    itemToJson: (bookmark) => bookmark.toJson(),
  );

  // Map entries: String keys, Enum keys, Enum values, and numeric keys with custom object values
  final shortcuts = builder.defineMap('shortcuts', {'save': 'Ctrl+S', 'quit': 'Ctrl+Q'});
  final themeOpacity = builder.defineMap<ThemeMode, double>('themeOpacity', {
    ThemeMode.dark: 0.95,
  }, enumKeys: ThemeMode.values);
  final moduleLogLevels = builder.defineMap<String, LogLevel>('moduleLogLevels', {
    'network': LogLevel.info,
  }, enumValues: LogLevel.values);
  final pinnedWorkspaces = builder.defineMap<int, WorkspaceBookmark>(
    'pinnedWorkspaces',
    const <int, WorkspaceBookmark>{},
    valueFromJson: WorkspaceBookmark.fromJson,
    valueToJson: (bookmark) => bookmark.toJson(),
  );

  // Nested config group
  final ui = builder.group('ui', UiConfig.new);
}

/// ====== Complete Feature Showcase ===============================================================

Future<void> main() async {
  print('=== typed_config Complete Example ===\n');

  final tempDir = await Directory.systemTemp.createTemp('typed_config_demo_');
  final configFile = File('${tempDir.path}/app_config.json');
  const encoder = JsonEncoder.withIndent('  ');

  try {
    // ------ 1. Seed a legacy Version 1 config file on disk ---------------------------------------
    await configFile.writeAsString(
      jsonEncode({
        'schemaVersion': 1,
        'language': 'id',
        'theme': 'dark', // Moved to ui.themeMode in v2
        'fontScalePercent': 125, // Converted to 1.25 and moved to ui.fontScale in v2
        'legacyTelemetry': true, // Removed in v2
        'legacyAlias': 'Est', // Migrated to nickname via read/write in v3
        'deprecatedRawFlag': true, // Removed via raw escape hatch in v3
        'autoCheckUpdates': false,
      }),
    );
    print('1. Simulated v1 configuration file on disk:');
    print('   ${await configFile.readAsString()}\n');

    // ------ 2. Initialize with multi-step migrations (v1 -> v2 -> v3) & file watching ------------
    print('2. Initializing AppConfig (schemaVersion: 3, migrations, watchConfigFile: true)...');
    final appConfig = await TypedConfig.initialize(
      configFile: configFile,
      create: AppConfig.new,
      watchConfigFile: true,
      debounceDuration: const Duration(milliseconds: 100),
      schemaVersion: 3,
      migrations: {
        2: (m) {
          // Rename flat key into nested group
          m.rename(['theme'], ['ui', 'themeMode']);

          // Transform value in place (0..200% -> scale factor) then move it
          m.transform(['fontScalePercent'], (v) => (v as num) / 100.0);
          m.rename(['fontScalePercent'], ['ui', 'fontScale']);

          // Remove retired keys
          m.remove(['legacyTelemetry']);
        },
        3: (m) {
          // Inspect and rewrite with containsKey / read / write / remove
          if (m.containsKey(['legacyAlias'])) {
            final alias = m.read(['legacyAlias']);
            m.write(['nickname'], alias);
            m.remove(['legacyAlias']);
          }

          // Escape hatch for arbitrary raw map mutations
          m.raw.remove('deprecatedRawFlag');
        },
      },
      onLog: (message) => print('   $message'),
      onError: (error, _) => print('   [onError] $error'),
    );

    // ------ 3. Reading strongly-typed values, isDefault, and nullable entries --------------------
    print('\n3. Reading strongly-typed values after v1 -> v3 migration:');
    print(
      '   - Language: "${appConfig.language.value}" (isDefault: ${appConfig.language.isDefault})',
    );
    print(
      '   - Nickname: "${appConfig.nickname.value}" (migrated, isDefault: ${appConfig.nickname.isDefault})',
    );
    print(
      '   - Theme Mode: ${appConfig.ui.themeMode.value} (migrated, isDefault: ${appConfig.ui.themeMode.isDefault})',
    );
    print('   - Font Scale: ${appConfig.ui.fontScale.value} (transformed from 125)');
    print('   - Editor Tab Size: ${appConfig.ui.editor.tabSize.value} (nested group default)');
    print(
      '   - Window Size: ${appConfig.windowSize.value} (isDefault: ${appConfig.windowSize.isDefault})',
    );
    print('   - Enabled Log Levels: ${appConfig.enabledLogLevels.value}');
    print('   - Theme Opacity: ${appConfig.themeOpacity.value}');
    print(
      '   - Group/Root isDefault: appConfig=${appConfig.isDefault}, '
      'ui=${appConfig.ui.isDefault}, ui.editor=${appConfig.ui.editor.isDefault}',
    );

    // Nullable entries distinguish an absent key (returns default) from an explicit null
    appConfig.nickname.value = null;
    print(
      '   - Nickname after explicit null: ${appConfig.nickname.value} '
      '(isDefault: ${appConfig.nickname.isDefault})',
    );
    appConfig.nickname.reset();
    print(
      '   - Nickname after reset: "${appConfig.nickname.value}" '
      '(isDefault: ${appConfig.nickname.isDefault})',
    );

    // ------ 4. Subscribing to reactive .changes streams ------------------------------------------
    print('\n4. Subscribing to reactive change streams...');
    final themeEvents = <ThemeMode>[];
    final themeSub = appConfig.ui.themeMode.changes.listen((newTheme) {
      themeEvents.add(newTheme);
      print('   -> [Stream Event] ui.themeMode updated to: $newTheme');
    });

    final languageSub = appConfig.language.changes.listen((newLang) {
      print('   -> [Stream Event] language updated to: $newLang');
    });

    // ------ 5. Updating scalars, normalize/validate, custom objects & collections ----------------
    print('\n5. Updating settings programmatically...');
    appConfig.ui.themeMode.value = ThemeMode.light;
    appConfig.ui.accentTheme.value = ThemeMode.dark;
    appConfig.ui.compactMode.value = true;
    appConfig.ui.editor.tabSize.value = 4;
    appConfig.ui.editor.wordWrap.value = false;
    appConfig.windowSize.value = const WindowSize(1920, 1080);

    // normalize clamps out-of-range writes before persisting (0.5..2.0)
    appConfig.ui.fontScale.value = 3.5;
    print('   - ui.fontScale after writing 3.5 (normalized): ${appConfig.ui.fontScale.value}');
    appConfig.ui.fontScale.value = 1.25;

    // validate rejects invalid programmatic writes with ArgumentError
    try {
      appConfig.ui.editor.tabSize.value = 0;
    } on ArgumentError catch (e) {
      print('   - Rejected invalid ui.editor.tabSize=0: $e');
    }

    // Lists and maps returned by .value are unmodifiable; use .update() or assign a new collection
    appConfig.recentFiles.update((list) => [...list, '/docs/report.pdf']);
    appConfig.enabledLogLevels.update((list) => [...list, LogLevel.info]);
    appConfig.bookmarks.value = const [
      WorkspaceBookmark('Core', '/workspace/core'),
      WorkspaceBookmark('Docs', '/workspace/docs'),
    ];
    appConfig.shortcuts.update((map) => {...map, 'save': 'Ctrl+Shift+S'});
    appConfig.themeOpacity.update((map) => {...map, ThemeMode.light: 1.0});
    appConfig.moduleLogLevels.update((map) => {...map, 'storage': LogLevel.debug});
    appConfig.pinnedWorkspaces.value = const {1: WorkspaceBookmark('Primary', '/workspace/app')};

    // Let queued stream events print before the next step
    await Future<void>.delayed(Duration.zero);

    // ------ 6. Resetting, toJson() snapshots, and flush() ----------------------------------------
    print('\n6. Resetting an entry and a scoped sub-group, exporting toJson(), then flushing...');
    appConfig.ui.compactMode.reset();
    print('   - ui.compactMode after reset(): ${appConfig.ui.compactMode.value}');

    // Scoped reset: resets only ui.editor.* without touching ui.themeMode or root entries
    appConfig.ui.editor.resetAll();
    print(
      '   - ui.editor after ui.editor.resetAll(): '
      'tabSize=${appConfig.ui.editor.tabSize.value}, wordWrap=${appConfig.ui.editor.wordWrap.value} '
      '(isDefault: ${appConfig.ui.editor.isDefault})',
    );
    print(
      '   - ui.themeMode remains unchanged: ${appConfig.ui.themeMode.value} '
      '(ui.isDefault: ${appConfig.ui.isDefault})',
    );

    // Export deep-copied JSON snapshots (stored-only or full resolved config with defaults)
    final storedSnapshot = appConfig.toJson();
    final uiFullSnapshot = appConfig.ui.toJson(includeDefaults: true);
    print('   - appConfig.toJson() keys (stored only): ${storedSnapshot.keys.toList()}');
    print('   - appConfig.ui.toJson(includeDefaults: true): $uiFullSnapshot');

    await appConfig.flush();
    final diskContent = jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    print('\n   Persisted JSON on disk:');
    print(encoder.convert(diskContent));

    // ------ 7. Live File Watching: deterministic external edit reload ----------------------------
    print('\n7. Simulating an external edit to config.json...');
    final reloadCompleter = Completer<double>();
    final fontSub = appConfig.ui.fontScale.changes.listen((newScale) {
      print('   -> [Stream Event] ui.fontScale updated to: $newScale');
      if (newScale == 1.75 && !reloadCompleter.isCompleted) {
        reloadCompleter.complete(newScale);
      }
    });

    final externalEdit = Map<String, dynamic>.from(diskContent);
    externalEdit['language'] = 'ja';
    final uiSection = Map<String, dynamic>.from(externalEdit['ui'] as Map);
    uiSection['fontScale'] = 1.75;
    externalEdit['ui'] = uiSection;
    await configFile.writeAsString(encoder.convert(externalEdit));

    await reloadCompleter.future.timeout(const Duration(seconds: 2));
    print('   - In-memory language after external edit: ${appConfig.language.value}');
    print('   - In-memory ui.fontScale after external edit: ${appConfig.ui.fontScale.value}');

    // ------ 8. Full resetAll() (synchronous, debounced — preserves schemaVersion) ----------------
    print('\n8. Calling appConfig.resetAll() and flushing...');
    appConfig.resetAll();
    await appConfig.flush();
    print('   - Disk JSON after resetAll() (saveDefaultValues: false):');
    print('   ${await configFile.readAsString()}');

    // ------ 9. Corrupt file quarantine & saveDefaultValues: true ---------------------------------
    print('\n9. Corrupt file quarantine & saveDefaultValues: true:');
    final corruptConfigFile = File('${tempDir.path}/corrupt_config.json');
    await corruptConfigFile.writeAsString('{ invalid json !!!');

    final recoveredConfig = await TypedConfig.initialize(
      configFile: corruptConfigFile,
      create: AppConfig.new,
      saveDefaultValues: true,
      onLog: (message) => print('   $message'),
      onError: (error, _) => print('   [onError] Captured: $error'),
    );

    final quarantinedFiles = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.corrupt'))
        .map((f) => f.uri.pathSegments.last)
        .toList();
    print('   - Quarantined backup(s): $quarantinedFiles');
    print(
      '   - Recovered file keys (saveDefaultValues: true): '
      '${(jsonDecode(await corruptConfigFile.readAsString()) as Map).keys.toList()}',
    );
    recoveredConfig.dispose();

    // ------ 10. In-Memory Mode (unit tests / headless) -------------------------------------------
    print('\n10. In-Memory Mode (no disk I/O):');
    final testConfig = TypedConfig.inMemory(
      create: AppConfig.new,
      initialData: {
        'language': 'fr',
        'shortcuts': {'save': 'Cmd+S'},
        'ui': {'compactMode': true},
      },
    );
    print('   - In-memory language: ${testConfig.language.value}');
    print('   - In-memory shortcuts: ${testConfig.shortcuts.value}');
    print('   - In-memory ui.compactMode: ${testConfig.ui.compactMode.value}');
    print('   - In-memory ui.themeMode: ${testConfig.ui.themeMode.value} (default)');
    testConfig.dispose();

    // ------ 11. Cleanup, disposal & isDisposed ---------------------------------------------------
    print('\n11. Disposing config and cleaning up resources...');
    await themeSub.cancel();
    await fontSub.cancel();
    await languageSub.cancel();
    print('   - isDisposed before dispose(): ${appConfig.isDisposed}');
    appConfig.dispose();
    print('   - isDisposed after dispose(): ${appConfig.isDisposed}');
    print('   - Total theme stream events observed: ${themeEvents.length}');

    print('\n=== All typed_config features demonstrated successfully! ===');
  } finally {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}
