import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';
import 'helpers/test_schemas.dart';

/// Gives the OS directory watcher a brief moment to attach before tests perform external writes.
Future<void> _settleWatcher() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  group('watchConfigFile', () {
    test(
        'reloads in-place external edits, invalidates list & map caches, and emits targeted changes',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'tags': ['initial'],
        'labels': {'env': 'prod'},
        'scores': {'a': 1.5},
      });

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: CollectionConfig.new,
          watchConfigFile: true,
        ),
      );

      // Prime both list and map collection caches before external edit.
      expect(config.tags.value, equals(['initial']));
      expect(config.labels.value, equals({'env': 'prod'}));
      expect(config.scores.value, equals({'a': 1.5}));

      final tagEvents = <List<String>>[];
      final labelEvents = <Map<String, String>>[];
      final scoreEvents = <Map<String, double>>[];
      final tagChanged = Completer<void>();
      final labelChanged = Completer<void>();

      trackSub(
        config.tags.changes.listen((v) {
          tagEvents.add(v);
          if (!tagChanged.isCompleted) tagChanged.complete();
        }),
      );
      trackSub(
        config.labels.changes.listen((v) {
          labelEvents.add(v);
          if (!labelChanged.isCompleted) labelChanged.complete();
        }),
      );
      trackSub(config.scores.changes.listen(scoreEvents.add));

      await _settleWatcher();

      // Modify both `tags` (List) and `labels` (Map); keep `scores` unchanged.
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'tags': ['external', 'updated'],
        'labels': {'env': 'staging'},
        'scores': {'a': 1.5},
      });

      await Future.wait([
        tagChanged.future.timeout(const Duration(seconds: 3)),
        labelChanged.future.timeout(const Duration(seconds: 3)),
      ]);
      await pumpEventQueue();

      expect(config.tags.value, equals(['external', 'updated']));
      expect(config.labels.value, equals({'env': 'staging'}));
      expect(
        tagEvents,
        equals([
          ['external', 'updated'],
        ]),
      );
      expect(
        labelEvents,
        equals([
          {'env': 'staging'},
        ]),
      );
      expect(scoreEvents, isEmpty);
    });

    test('reloads on atomic rename ("safe save") performed by editors', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'before'});

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
        ),
      );

      final updated = Completer<String>();
      trackSub(
        config.username.changes.listen((v) {
          if (!updated.isCompleted) updated.complete(v);
        }),
      );

      await _settleWatcher();

      await atomicWriteFile(
        file,
        jsonEncode({TypedConfig.schemaVersionKey: 1, 'username': 'safeSaved'}),
      );

      final emitted = await updated.future.timeout(const Duration(seconds: 3));
      expect(emitted, equals('safeSaved'));
      expect(config.username.value, equals('safeSaved'));
    });

    test('reloads external edits containing a UTF-8 BOM', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'v1'});

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
        ),
      );

      final updated = Completer<String>();
      trackSub(
        config.username.changes.listen((v) {
          if (!updated.isCompleted) updated.complete(v);
        }),
      );

      await _settleWatcher();
      await writeJsonFile(
        file,
        {TypedConfig.schemaVersionKey: 1, 'username': 'bomUpdated'},
        bom: true,
      );

      expect(await updated.future.timeout(const Duration(seconds: 3)), equals('bomUpdated'));
    });

    test('prevents self-write echo reloads when flushing internal changes', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
          debounceDuration: const Duration(hours: 1),
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      final changeEvents = <String>[];
      trackSub(config.username.changes.listen(changeEvents.add));

      await _settleWatcher();
      events.clear();

      config.username.value = 'internalWrite';
      await config.flush();

      // Wait past the watcher's 100ms debounce to confirm no echo reload is logged.
      await Future<void>.delayed(const Duration(milliseconds: 220));

      expect(events.errors, isEmpty);
      expect(events.logs.where((l) => l.contains('Reloaded configuration')), isEmpty);
      expect(changeEvents, equals(['internalWrite']));

      // Confirm the watcher is actually live and still processes subsequent external edits.
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'externalAfter'});
      await waitUntil(
        () => config.username.value == 'externalAfter',
        reason: 'Watcher was not active after internal flush',
      );
    });

    test('disk wins over a pending debounced in-memory write', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'initial'});

      const saveDebounce = Duration(milliseconds: 800);
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
          debounceDuration: saveDebounce,
        ),
      );

      await _settleWatcher();

      // Queue an unsaved in-memory write with generous headroom above the 100ms watcher debounce.
      final writeTimer = Stopwatch()..start();
      config.username.value = 'unsavedMemory';

      // Before debounce fires, an external edit updates disk.
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'diskWins'});

      await waitUntil(
        () => config.username.value == 'diskWins',
        reason: 'External disk change did not override pending in-memory write',
      );

      // Wait past the original debounce window to confirm disk is not overwritten by unsavedMemory.
      final remaining = const Duration(milliseconds: 850) - writeTimer.elapsed;
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
      expect(config.username.value, equals('diskWins'));
      expect(readJsonFile(file)['username'], equals('diskWins'));
    });

    test(
        'preserves memory, reports error on invalid external JSON without quarantining, and recovers',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'healthy'});

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
          onError: events.onError,
        ),
      );

      await _settleWatcher();

      // 1. Malformed JSON syntax.
      await file.writeAsString('{ broken json ', flush: true);
      await waitUntil(
        () => events.errors.length == 1,
        reason: 'Expected FormatException on broken external JSON',
      );
      expect(events.errors.single.$1, isA<FormatException>());
      expect(config.username.value, equals('healthy'));

      // 2. Valid JSON but not an object (array).
      await file.writeAsString('[1, 2, 3]', flush: true);
      await waitUntil(
        () => events.errors.length == 2,
        reason: 'Expected FormatException on non-object external JSON',
      );
      expect(events.errors.last.$1, isA<FormatException>());
      expect(config.username.value, equals('healthy'));

      // Watcher errors must never quarantine the user's file mid-edit.
      final corruptFiles =
          dir.listSync().whereType<File>().where((f) => f.path.endsWith('.corrupt'));
      expect(corruptFiles, isEmpty);

      // 3. Writing valid JSON recovers cleanly and updates memory.
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'recovered'});
      await waitUntil(
        () => config.username.value == 'recovered',
        reason: 'Watcher did not recover after malformed external JSON',
      );
      expect(events.errors, hasLength(2));
    });

    test('handles external key removal and nested group edits with targeted stream emissions',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'username': 'custom',
        'audio': {
          'volume': 0.2,
          'equalizer': {'bass': 4.0},
        },
      });

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
        ),
      );

      final userEvents = <String>[];
      final bassEvents = <double>[];
      final mutedEvents = <bool>[];
      trackSub(config.username.changes.listen(userEvents.add));
      trackSub(config.audio.equalizer.bass.changes.listen(bassEvents.add));
      trackSub(config.audio.muted.changes.listen(mutedEvents.add));

      await _settleWatcher();

      // Remove `username` (reverts to default 'guest') and edit nested `audio.equalizer.bass`.
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'audio': {
          'volume': 0.2,
          'equalizer': {'bass': -3.5},
        },
      });

      await waitUntil(
        () => config.username.value == 'guest' && config.audio.equalizer.bass.value == -3.5,
        reason: 'External key removal and nested edit did not reload',
      );
      await pumpEventQueue();

      expect(userEvents, equals(['guest']));
      expect(bassEvents, equals([-3.5]));
      expect(mutedEvents, isEmpty);
    });

    test('ignores external file deletion without error and resumes reloading when recreated',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'beforeDelete'});

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      await _settleWatcher();
      events.clear();

      // Delete the config file externally: must keep in-memory state with zero errors.
      await file.delete();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(events.errors, isEmpty);
      expect(config.username.value, equals('beforeDelete'));

      // Recreating the file externally resumes normal reload notifications.
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'recreated'});
      await waitUntil(
        () => config.username.value == 'recreated',
        reason: 'Watcher did not reload recreated config file',
      );
      expect(events.errors, isEmpty);
    });

    test('watches relative configFile paths cleanly', () async {
      final relParent = createRelativeTempDir('typed_config_watch_rel_');
      final relativeFile = tempFile(relParent);
      expect(relativeFile.isAbsolute, isFalse);
      await writeJsonFile(relativeFile, {TypedConfig.schemaVersionKey: 1, 'username': 'v1'});

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: relativeFile,
          create: BasicConfig.new,
          watchConfigFile: true,
        ),
      );

      await _settleWatcher();
      await writeJsonFile(relativeFile, {TypedConfig.schemaVersionKey: 1, 'username': 'v2'});

      await waitUntil(
        () => config.username.value == 'v2',
        reason: 'Relative path watcher did not reload external edit',
      );
    });

    test('converges cleanly across rapid consecutive external edits', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'retries': 0});

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
        ),
      );

      await _settleWatcher();

      for (var i = 1; i <= 5; i++) {
        await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'retries': i});
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }

      await waitUntil(
        () => config.retries.value == 5,
        reason: 'Watcher did not converge to final rapid edit',
      );
    });

    test('ignores modifications to unrelated sibling files in the same directory', () async {
      final dir = createTempDir();
      final file = tempFile(dir, 'config.json');
      final sibling = tempFile(dir, 'unrelated.json');
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'stable'});

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      await _settleWatcher();
      events.clear();

      await sibling.writeAsString('{ not even json }', flush: true);
      await Future<void>.delayed(const Duration(milliseconds: 220));

      expect(events.errors, isEmpty);
      expect(events.logs.where((l) => l.contains('Reloaded configuration')), isEmpty);
      expect(config.username.value, equals('stable'));

      // Confirm the watcher is actually live and only filtering out unrelated sibling files.
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'targetEdited'});
      await waitUntil(
        () => config.username.value == 'targetEdited',
        reason: 'Watcher was not actively receiving target file events',
      );
    });

    test('stops watching cleanly after dispose()', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'initial'});

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          watchConfigFile: true,
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      await _settleWatcher();

      // Confirm the watcher is active prior to dispose().
      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'beforeDispose'});
      await waitUntil(
        () => config.username.value == 'beforeDispose',
        reason: 'Watcher did not reload before dispose()',
      );

      events.clear();
      config.dispose();

      await writeJsonFile(file, {TypedConfig.schemaVersionKey: 1, 'username': 'afterDispose'});
      await Future<void>.delayed(const Duration(milliseconds: 220));

      expect(events.errors, isEmpty);
      expect(events.logs.where((l) => l.contains('Reloaded configuration')), isEmpty);
      expect(config.username.value, equals('beforeDispose'));
    });
  });
}
