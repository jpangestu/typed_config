import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';
import 'helpers/test_schemas.dart';

void main() {
  group('TypedConfig.initialize & loading', () {
    test('creates missing parent directories and writes schemaVersion on first launch', () async {
      final dir = createTempDir();
      final nestedFile = File(
        '${dir.path}${Platform.pathSeparator}nested${Platform.pathSeparator}sub'
        '${Platform.pathSeparator}config.json',
      );

      final config = trackConfig(
        await TypedConfig.initialize(configFile: nestedFile, create: BasicConfig.new),
      );

      expect(nestedFile.existsSync(), isTrue);
      expect(readJsonFile(nestedFile), equals({TypedConfig.schemaVersionKey: 1}));
      expect(config.username.value, equals('guest'));
    });

    test('persists full defaults on initialize when saveDefaultValues is true', () async {
      final dir = createTempDir();
      final file = tempFile(dir);

      trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          saveDefaultValues: true,
        ),
      );

      final disk = readJsonFile(file);
      expect(disk.keys.first, equals(TypedConfig.schemaVersionKey));
      expect(disk['username'], equals('guest'));
      expect(disk['theme'], equals('system'));
      expect(disk['origin'], equals({'x': 0, 'y': 0}));
      expect((disk['audio'] as Map)['volume'], equals(0.75));
      expect(((disk['audio'] as Map)['equalizer'] as Map)['bass'], equals(0.0));
    });

    test('loads existing JSON file cleanly, including files with a UTF-8 BOM', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(
        file,
        {
          TypedConfig.schemaVersionKey: 1,
          'username': 'bomUser',
          'retries': 9,
          'audio': {'volume': 0.4},
        },
        bom: true,
      );

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      expect(events.errors, isEmpty);
      expect(config.username.value, equals('bomUser'));
      expect(config.retries.value, equals(9));
      expect(config.audio.volume.value, equals(0.4));
    });

    test('preserves existing overrides and fills missing defaults when saveDefaultValues is true',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'username': 'existingUser',
        'audio': {'volume': 0.3},
      });

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          saveDefaultValues: true,
        ),
      );

      expect(config.username.value, equals('existingUser'));
      expect(config.audio.volume.value, equals(0.3));
      expect(config.retries.value, equals(3));

      final disk = readJsonFile(file);
      expect(disk['username'], equals('existingUser'));
      expect(disk['retries'], equals(3));
      expect((disk['audio'] as Map)['volume'], equals(0.3));
      expect((disk['audio'] as Map)['muted'], isFalse);
      expect(((disk['audio'] as Map)['equalizer'] as Map)['bass'], equals(0.0));
    });

    test('treats an existing empty JSON object {} as first setup and stamps schemaVersion',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await file.writeAsString('{}');

      var migrationRan = false;
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 2,
          migrations: {2: (_) => migrationRan = true},
        ),
      );

      expect(migrationRan, isFalse);
      expect(config.username.value, equals('guest'));
      expect(readJsonFile(file), equals({TypedConfig.schemaVersionKey: 2}));
    });

    test('round-trips BasicConfig and CollectionConfig across full disk restarts', () async {
      final dir = createTempDir();

      // 1. BasicConfig round-trip (scalars, explicit nulls, enums, custom Point, nested groups).
      final basicFile = tempFile(dir, 'basic.json');
      final basic1 = trackConfig(
        await TypedConfig.initialize(
          configFile: basicFile,
          create: BasicConfig.new,
        ),
      );
      basic1.username.value = 'alice';
      basic1.retries.value = 11;
      basic1.scale.value = 2.25;
      basic1.enabled.value = false;
      basic1.nickname.value = null;
      basic1.optionalScale.value = null;
      basic1.theme.value = ThemeMode.dark;
      basic1.optionalTheme.value = null;
      basic1.origin.value = const Point(7, -3);
      basic1.optionalOrigin.value = null;
      basic1.audio.volume.value = 0.4;
      basic1.audio.muted.value = true;
      basic1.audio.equalizer.bass.value = 2.5;
      basic1.audio.equalizer.treble.value = -1.5;
      await basic1.flush();
      basic1.dispose();

      final basic2 = trackConfig(
        await TypedConfig.initialize(
          configFile: basicFile,
          create: BasicConfig.new,
        ),
      );
      expect(basic2.username.value, equals('alice'));
      expect(basic2.retries.value, equals(11));
      expect(basic2.scale.value, equals(2.25));
      expect(basic2.enabled.value, isFalse);
      expect(basic2.nickname.value, isNull);
      expect(basic2.optionalScale.value, isNull);
      expect(basic2.theme.value, equals(ThemeMode.dark));
      expect(basic2.optionalTheme.value, isNull);
      expect(basic2.origin.value, equals(const Point(7, -3)));
      expect(basic2.optionalOrigin.value, isNull);
      expect(basic2.audio.volume.value, equals(0.4));
      expect(basic2.audio.muted.value, isTrue);
      expect(basic2.audio.equalizer.bass.value, equals(2.5));
      expect(basic2.audio.equalizer.treble.value, equals(-1.5));

      // 2. CollectionConfig round-trip through actual JSON serialization on disk.
      final collFile = tempFile(dir, 'collections.json');
      final coll1 = trackConfig(
        await TypedConfig.initialize(
          configFile: collFile,
          create: CollectionConfig.new,
          saveDefaultValues: true,
        ),
      );
      coll1.tags.value = ['one', 'two'];
      coll1.weights.value = [2.0, 4.5];
      coll1.nullableWeights.value = [null, 5.0];
      coll1.nullableTags.value = [null, 'z'];
      coll1.roles.value = [Role.admin, Role.guest];
      coll1.nullableRoles.value = [Role.user, null];
      coll1.points.value = const [Point(3, 4)];
      coll1.nullablePoints.value = const [null, Point(5, 6)];
      coll1.rawMatrix.value = [
        [9, 8],
      ];
      coll1.labels.value = {'env': 'staging'};
      coll1.scores.value = {'k': 9.0};
      coll1.nullableScores.value = {'k': 3.0, 'empty': null};
      coll1.nullableLabels.value = {'a': null, 'b': 'ok'};
      coll1.intKeys.value = {10: 'ten', -1: 'neg'};
      coll1.doubleKeys.value = {0.5: 'half'};
      coll1.numKeys.value = {2: 'two', 3.5: 'threeHalf'};
      coll1.themeBrightness.value = {ThemeMode.system: 0.6};
      coll1.roleThemes.value = {Role.guest: ThemeMode.light};
      coll1.roleOptionalThemes.value = {Role.user: null, Role.admin: ThemeMode.system};
      coll1.landmarks.value = const {'office': Point(1, 2)};
      coll1.nullableLandmarks.value = const {'none': null, 'home': Point(3, 4)};
      coll1.rawLists.value = {
        'items': ['a', 1],
      };
      await coll1.flush();
      coll1.dispose();

      final coll2 = trackConfig(
        await TypedConfig.initialize(
          configFile: collFile,
          create: CollectionConfig.new,
        ),
      );
      expect(coll2.tags.value, equals(['one', 'two']));
      expect(coll2.weights.value, equals([2.0, 4.5]));
      expect(coll2.nullableWeights.value, equals([null, 5.0]));
      expect(coll2.nullableTags.value, equals([null, 'z']));
      expect(coll2.roles.value, equals([Role.admin, Role.guest]));
      expect(coll2.nullableRoles.value, equals([Role.user, null]));
      expect(coll2.points.value, equals(const [Point(3, 4)]));
      expect(coll2.nullablePoints.value, equals(const [null, Point(5, 6)]));
      expect(
        coll2.rawMatrix.value,
        equals([
          [9, 8],
        ]),
      );
      expect(coll2.labels.value, equals({'env': 'staging'}));
      expect(coll2.scores.value, equals({'k': 9.0}));
      expect(coll2.nullableScores.value, equals({'k': 3.0, 'empty': null}));
      expect(coll2.nullableLabels.value, equals({'a': null, 'b': 'ok'}));
      expect(coll2.intKeys.value, equals({10: 'ten', -1: 'neg'}));
      expect(coll2.doubleKeys.value, equals({0.5: 'half'}));
      expect(coll2.numKeys.value, equals({2: 'two', 3.5: 'threeHalf'}));
      expect(coll2.themeBrightness.value, equals({ThemeMode.system: 0.6}));
      expect(coll2.roleThemes.value, equals({Role.guest: ThemeMode.light}));
      expect(
        coll2.roleOptionalThemes.value,
        equals({Role.user: null, Role.admin: ThemeMode.system}),
      );
      expect(coll2.landmarks.value, equals(const {'office': Point(1, 2)}));
      expect(coll2.nullableLandmarks.value, equals(const {'none': null, 'home': Point(3, 4)}));
      expect(
        coll2.rawLists.value,
        equals({
          'items': ['a', 1],
        }),
      );
    });

    test('supports relative configFile paths cleanly', () async {
      final relParent = createRelativeTempDir('typed_config_rel_');
      final relativeFile = tempFile(relParent);
      expect(relativeFile.isAbsolute, isFalse);

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: relativeFile,
          create: BasicConfig.new,
        ),
      );
      config.username.value = 'relativeUser';
      await config.flush();

      expect(readJsonFile(relativeFile)['username'], equals('relativeUser'));
    });

    test(
        'retries, reports error, and rethrows when reading configFile fails with FileSystemException',
        () async {
      final dir = createTempDir();
      final directoryAsFile = Directory('${dir.path}${Platform.pathSeparator}not_a_file')
        ..createSync();
      final events = EventLog();

      await expectLater(
        () => TypedConfig.initialize(
          configFile: File(directoryAsFile.path),
          create: BasicConfig.new,
          onLog: events.onLog,
          onError: events.onError,
        ),
        throwsA(isA<FileSystemException>()),
      );

      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<FileSystemException>());
      expect(events.logs.any((l) => l.contains('Failed to read')), isTrue);
    });
  });

  group('Debouncing, flush & dispose persistence', () {
    test('coalesces rapid writes into a single debounced disk save', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(milliseconds: 30),
          onLog: events.onLog,
        ),
      );

      events.clear();
      for (var i = 1; i <= 25; i++) {
        config.retries.value = i;
      }

      // Immediately after synchronous writes, disk hasn't been written yet.
      expect(readJsonFile(file).containsKey('retries'), isFalse);

      await waitUntil(
        () => readJsonFile(file)['retries'] == 25,
        reason: 'Debounced save did not persist final value',
      );

      final saveLogs = events.logs.where((l) => l.contains('Saved configuration')).length;
      expect(saveLogs, equals(1));
    });

    test('no-op write does not trigger a debounced or explicit disk save', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          saveDefaultValues: true,
          debounceDuration: const Duration(milliseconds: 20),
          onLog: events.onLog,
        ),
      );

      events.clear();
      config.username.value = 'guest'; // already equal to stored default

      // Wait past debounceDuration to verify no debounced save was scheduled.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await config.flush();

      expect(events.logs.where((l) => l.contains('Saved configuration')), isEmpty);
    });

    test('flush() persists immediately, cancels pending debounce, and leaves no temp file behind',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(milliseconds: 40),
          onLog: events.onLog,
        ),
      );

      events.clear();
      config.username.value = 'flushed';
      await config.flush();

      // Wait past debounceDuration to verify the cancelled timer does not perform a second save.
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(readJsonFile(file)['username'], equals('flushed'));
      expect(File('${file.path}.tmp').existsSync(), isFalse);
      expect(events.logs.where((l) => l.contains('Saved configuration')), hasLength(1));
    });

    test('inMemory flush() is a safe no-op before and after writes', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));
      await config.flush();
      config.username.value = 'inMem';
      await config.flush();
      expect(config.username.value, equals('inMem'));
    });

    test(
        'dispose() synchronously flushes pending changes, recreates missing parent, and cleans temp',
        () async {
      final dir = createTempDir();
      final subDir = Directory('${dir.path}${Platform.pathSeparator}ephemeral');
      final file = File('${subDir.path}${Platform.pathSeparator}config.json');

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(hours: 1),
        ),
      );

      // Remove parent directory before dispose() to verify synchronous parent recreation.
      await subDir.delete(recursive: true);

      config.username.value = 'savedOnDispose';
      config.dispose();

      expect(readJsonFile(file)['username'], equals('savedOnDispose'));
      expect(File('${file.path}.dispose.tmp').existsSync(), isFalse);
    });

    test('dispose() reports save failures to onError without throwing and cleans up temp file',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(hours: 1),
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      // Replace config file with a directory so both renameSync and copySync fail.
      await file.delete();
      await Directory(file.path).create();

      config.username.value = 'willFailOnDispose';
      expect(() => config.dispose(), returnsNormally);

      expect(config.isDisposed, isTrue);
      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<FileSystemException>());
      expect(File('${file.path}.dispose.tmp').existsSync(), isFalse);
    });
  });

  group('Flush concurrency & races', () {
    test('handles concurrent flush() calls and mid-flush writes across multiple flush passes',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final tempConfig = File('${file.path}.tmp');
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(hours: 1),
          onLog: events.onLog,
        ),
      );

      events.clear();
      // Use a multi-megabyte payload so pass 1's writeAsString(flush: true) spans event-loop turns.
      config.username.value = 'a' * (2 * 1024 * 1024);
      var flushDone = false;
      final flush1 = config.flush().whenComplete(() => flushDone = true);

      // Concurrent flush() joins the same in-flight flush loop.
      final flush2 = config.flush();

      // Wait until pass 1 has passed parent.exists(), snapshotted targetRevision, and created .tmp.
      var observedInFlightTemp = false;
      while (!flushDone) {
        if (tempConfig.existsSync()) {
          observedInFlightTemp = true;
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }

      // Mutate while pass 1 is in-flight so _performFlush must loop for a 2nd pass.
      config.username.value = 'midFlush2';
      config.retries.value = 42;

      await Future.wait([flush1, flush2]);

      final disk = readJsonFile(file);
      expect(disk['username'], equals('midFlush2'));
      expect(disk['retries'], equals(42));
      expect(tempConfig.existsSync(), isFalse);

      final saveCount = events.logs.where((l) => l.contains('Saved configuration')).length;
      if (observedInFlightTemp) {
        expect(saveCount, equals(2));
      } else {
        expect(saveCount, greaterThanOrEqualTo(1));
      }
    });

    test('dispose() during an in-flight flush is not overwritten by stale async flush', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final tempConfig = File('${file.path}.tmp');

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(hours: 1),
        ),
      );

      // Use a multi-megabyte payload so tempConfig.writeAsString(flush: true) is still in flight
      // once .tmp appears on disk, exercising the post-writeAsString dispose guard and .tmp cleanup.
      config.username.value = 'a' * (2 * 1024 * 1024);
      var flushDone = false;
      final inFlight = config.flush().whenComplete(() => flushDone = true);

      while (!tempConfig.existsSync() && !flushDone) {
        await Future<void>.delayed(Duration.zero);
      }

      config.username.value = 'disposedValue';
      config.dispose();

      await inFlight;

      expect(readJsonFile(file)['username'], equals('disposedValue'));
      expect(tempConfig.existsSync(), isFalse);
      expect(File('${file.path}.dispose.tmp').existsSync(), isFalse);
    });
  });

  group('Corrupt file quarantine', () {
    test('quarantines malformed JSON, reports error, and falls back to defaults', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await file.writeAsString('{ invalid_json: ');

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      expect(config.username.value, equals('guest'));
      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<FormatException>());

      final corruptFiles =
          dir.listSync().whereType<File>().where((f) => f.path.endsWith('.corrupt')).toList();
      expect(corruptFiles, hasLength(1));
      expect(corruptFiles.single.readAsStringSync(), equals('{ invalid_json: '));
    });

    test('quarantines non-object JSON (e.g. array) and falls back to defaults', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await file.writeAsString('[1, 2, 3]');

      final events = EventLog();
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      expect(config.username.value, equals('guest'));
      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<FormatException>());
      expect(events.logs.any((l) => l.contains('not a JSON object')), isTrue);

      final corruptFiles =
          dir.listSync().whereType<File>().where((f) => f.path.endsWith('.corrupt')).toList();
      expect(corruptFiles, hasLength(1));
      expect(corruptFiles.single.readAsStringSync(), equals('[1, 2, 3]'));
    });

    test('prunes older .corrupt files for the same config without touching sibling configs',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir, 'app.json');
      final oldSameCorrupt = tempFile(dir, 'app.json.20200101_000000.corrupt');
      final siblingCorrupt = tempFile(dir, 'other.json.20200101_000000.corrupt');

      await oldSameCorrupt.writeAsString('old');
      await siblingCorrupt.writeAsString('sibling');
      await file.writeAsString('new broken json');

      trackConfig(await TypedConfig.initialize(configFile: file, create: BasicConfig.new));

      expect(oldSameCorrupt.existsSync(), isFalse);
      expect(siblingCorrupt.existsSync(), isTrue);

      final appCorrupts = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('app.json.') && f.path.endsWith('.corrupt'))
          .toList();
      expect(appCorrupts, hasLength(1));
      expect(appCorrupts.single.readAsStringSync(), equals('new broken json'));
    });
  });

  group('Save failure & lock contention recovery', () {
    test('recovers cleanly after a cross-platform FileSystemException on flush', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(hours: 1),
          onError: events.onError,
        ),
      );

      // Replace target file with a directory to force FileSystemException on all platforms.
      await file.delete();
      await Directory(file.path).create();

      config.username.value = 'afterFsError';
      await expectLater(config.flush(), throwsA(isA<FileSystemException>()));
      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<FileSystemException>());
      expect(File('${file.path}.tmp').existsSync(), isFalse);

      // Removing the blocking directory lets a subsequent flush succeed cleanly.
      await Directory(file.path).delete();
      await config.flush();
      expect(readJsonFile(file)['username'], equals('afterFsError'));
    });

    test('absorbs background debounced save failures via onError without unhandled async errors',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final events = EventLog();
      final uncaught = <Object>[];

      await runZonedGuarded(
        () async {
          final config = trackConfig(
            await TypedConfig.initialize(
              configFile: file,
              create: BasicConfig.new,
              debounceDuration: const Duration(milliseconds: 20),
              onError: events.onError,
            ),
          );

          await file.delete();
          await Directory(file.path).create();

          config.username.value = 'debouncedFail';
          await waitUntil(
            () => events.errors.isNotEmpty,
            timeout: const Duration(seconds: 3),
            reason: 'Expected debounced save failure to be reported via onError',
          );
          expect(events.errors.single.$1, isA<FileSystemException>());

          // Clean up before teardown so dispose() flush can succeed or fail harmlessly.
          await Directory(file.path).delete();
        },
        (error, _) => uncaught.add(error),
      );

      expect(uncaught, isEmpty);
    });

    test(
      'retries transient Windows file lock and persists without throwing',
      () async {
        final dir = createTempDir();
        final file = tempFile(dir);
        final events = EventLog();

        final config = trackConfig(
          await TypedConfig.initialize(
            configFile: file,
            create: BasicConfig.new,
            debounceDuration: const Duration(hours: 1),
            onError: events.onError,
          ),
        );

        config.username.value = 'transientLock';
        final lockHandle = await file.open(mode: FileMode.read);
        var closed = false;
        Future<void> closeHandle() async {
          if (closed) return;
          closed = true;
          await lockHandle.close();
        }

        // Release the lock after the first retry delay (30ms) so flush succeeds on retry.
        final unlockTimer = Timer(const Duration(milliseconds: 45), () {
          unawaited(closeHandle());
        });
        addTearDown(() async {
          unlockTimer.cancel();
          await closeHandle();
        });

        try {
          await config.flush();
        } finally {
          unlockTimer.cancel();
          await closeHandle();
        }

        expect(events.errors, isEmpty);
        expect(readJsonFile(file)['username'], equals('transientLock'));
        expect(File('${file.path}.tmp').existsSync(), isFalse);
      },
      testOn: 'windows',
    );

    test(
      'fails cleanly on sustained Windows file lock and succeeds after release',
      () async {
        final dir = createTempDir();
        final file = tempFile(dir);
        final events = EventLog();

        final config = trackConfig(
          await TypedConfig.initialize(
            configFile: file,
            create: BasicConfig.new,
            debounceDuration: const Duration(hours: 1),
            onError: events.onError,
          ),
        );

        config.username.value = 'afterLock';
        final lockHandle = await file.open(mode: FileMode.read);

        try {
          await expectLater(config.flush(), throwsA(isA<FileSystemException>()));
          expect(events.errors, isNotEmpty);
          expect(events.errors.last.$1, isA<FileSystemException>());
        } finally {
          await lockHandle.close();
        }

        await config.flush();
        expect(readJsonFile(file)['username'], equals('afterLock'));
        expect(File('${file.path}.tmp').existsSync(), isFalse);
      },
      testOn: 'windows',
    );
  });
}
