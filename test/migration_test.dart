import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';
import 'helpers/test_schemas.dart';

void main() {
  group('Schema version validation & initial setup', () {
    test('rejects invalid schemaVersion (< 1) and migration keys (< 2 or > schemaVersion)',
        () async {
      for (final badVersion in [0, -2]) {
        expect(
          () => TypedConfig.inMemory(create: BasicConfig.new, schemaVersion: badVersion),
          throwsArgumentError,
        );
      }

      for (final badKey in [-1, 0, 1]) {
        expect(
          () => TypedConfig.inMemory(
            create: BasicConfig.new,
            schemaVersion: 2,
            migrations: {badKey: (_) {}},
          ),
          throwsArgumentError,
          reason: 'Expected ArgumentError for migration key $badKey',
        );
      }

      expect(
        () => TypedConfig.inMemory(
          create: BasicConfig.new,
          schemaVersion: 1,
          migrations: {2: (_) {}},
        ),
        throwsArgumentError,
      );
      expect(
        () => TypedConfig.inMemory(
          create: BasicConfig.new,
          schemaVersion: 2,
          migrations: {2: (_) {}, 3: (_) {}},
        ),
        throwsArgumentError,
      );

      // initialize() fails fast before touching disk.
      final dir = createTempDir();
      final file = tempFile(dir);
      await expectLater(
        () => TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 0,
        ),
        throwsArgumentError,
      );
      await expectLater(
        () => TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 1,
          migrations: {2: (_) {}},
        ),
        throwsArgumentError,
      );
      expect(file.existsSync(), isFalse);

      // Empty migrations map is still valid at schemaVersion 1.
      final valid = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          schemaVersion: 1,
          migrations: const {},
        ),
      );
      expect(valid.username.value, equals('guest'));
    });

    test('skips migrations on first setup (missing file, empty {}, and empty inMemory)', () async {
      var ran = false;
      final dir = createTempDir();
      final missingFile = tempFile(dir, 'missing.json');

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: missingFile,
          create: BasicConfig.new,
          saveDefaultValues: true,
          schemaVersion: 3,
          migrations: {2: (_) => ran = true, 3: (_) => ran = true},
        ),
      );

      final emptyFile = tempFile(dir, 'empty.json');
      await emptyFile.writeAsString('{}');
      final fromEmpty = trackConfig(
        await TypedConfig.initialize(
          configFile: emptyFile,
          create: BasicConfig.new,
          schemaVersion: 3,
          migrations: {2: (_) => ran = true, 3: (_) => ran = true},
        ),
      );

      final inMemNull = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          schemaVersion: 3,
          migrations: {2: (_) => ran = true, 3: (_) => ran = true},
        ),
      );
      final inMemEmpty = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          initialData: const {},
          schemaVersion: 3,
          migrations: {2: (_) => ran = true, 3: (_) => ran = true},
        ),
      );

      expect(ran, isFalse);
      final disk = readJsonFile(missingFile);
      expect(disk.keys.first, equals(TypedConfig.schemaVersionKey));
      expect(disk[TypedConfig.schemaVersionKey], equals(3));
      expect(readJsonFile(emptyFile), equals({TypedConfig.schemaVersionKey: 3}));
      expect(config.username.value, equals('guest'));
      expect(fromEmpty.username.value, equals('guest'));
      expect(inMemNull.username.value, equals('guest'));
      expect(inMemEmpty.username.value, equals('guest'));
    });

    test('treats unversioned or invalid schemaVersion values as v1 and logs completed steps',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {'legacy_user': 'alice', 'retries': 2});

      final events = EventLog();
      final steps = <(int, int)>[];
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 4,
          onLog: events.onLog,
          migrations: {
            2: (m) {
              steps.add((m.fromVersion, m.toVersion));
              m.rename(['legacy_user'], ['username']);
            },
            // v3 intentionally omitted to verify gaps are tolerated cleanly.
            4: (m) {
              steps.add((m.fromVersion, m.toVersion));
              m.transform(['retries'], (v) => (v as int) * 3);
            },
          },
        ),
      );

      expect(steps, equals([(1, 2), (3, 4)]));
      expect(events.logs.any((l) => l.contains('from v1 to v2')), isTrue);
      expect(events.logs.any((l) => l.contains('from v3 to v4')), isTrue);
      expect(config.username.value, equals('alice'));
      expect(config.retries.value, equals(6));

      final disk = readJsonFile(file);
      expect(disk.keys.first, equals(TypedConfig.schemaVersionKey));
      expect(disk[TypedConfig.schemaVersionKey], equals(4));
      expect(disk.containsKey('legacy_user'), isFalse);

      // Invalid schemaVersion values (0, negative, string, null, fractional) fall back to v1/int.
      for (final badVersion in [0, -3, '2', null, 1.9]) {
        var ranV2 = false;
        final c = trackConfig(
          TypedConfig.inMemory(
            create: BasicConfig.new,
            schemaVersion: 2,
            initialData: {
              TypedConfig.schemaVersionKey: badVersion,
              'legacy': 'ok',
            },
            migrations: {
              2: (m) {
                ranV2 = true;
                m.rename(['legacy'], ['username']);
              },
            },
          ),
        );
        expect(ranV2, isTrue, reason: 'Failed for schemaVersion=$badVersion');
        expect(c.username.value, equals('ok'));
      }
    });

    test('preserves migrated values and populates missing defaults when saveDefaultValues is true',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'legacy_user': 'migratedUser',
      });

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          saveDefaultValues: true,
          schemaVersion: 2,
          migrations: {
            2: (m) => m.rename(['legacy_user'], ['username']),
          },
        ),
      );

      expect(config.username.value, equals('migratedUser'));
      expect(config.retries.value, equals(3));

      final disk = readJsonFile(file);
      expect(disk[TypedConfig.schemaVersionKey], equals(2));
      expect(disk['username'], equals('migratedUser'));
      expect(disk['retries'], equals(3));
      expect(disk.containsKey('legacy_user'), isFalse);
    });

    test('preserves newer stored schemaVersion without running migrations or downgrading',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        'username': 'future',
        TypedConfig.schemaVersionKey: 5,
      });

      final events = EventLog();
      var ran = false;

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 2,
          migrations: {2: (_) => ran = true},
          onLog: events.onLog,
          onError: events.onError,
        ),
      );

      expect(ran, isFalse);
      expect(events.errors, isEmpty);
      expect(events.logs.any((l) => l.contains('newer')), isTrue);
      expect(config.username.value, equals('future'));

      final disk = readJsonFile(file);
      expect(disk.keys.first, equals(TypedConfig.schemaVersionKey));
      expect(disk[TypedConfig.schemaVersionKey], equals(5));
    });
  });

  group('ConfigMigrator operations', () {
    test('supports read, write, remove, containsKey, rename, transform, and raw', () {
      var sawMissing = false;
      var transformReceivedCopy = false;

      final config = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          schemaVersion: 2,
          initialData: const {
            'schemaVersion': 1,
            'oldName': 'bob',
            'oldNull': null,
            'nested': {'vol': 50},
            'obsolete': true,
            'tags': ['a'],
          },
          migrations: {
            2: (m) {
              // read / containsKey
              expect(m.containsKey(['oldName']), isTrue);
              expect(m.containsKey(['missing']), isFalse);
              expect(m.read(['missing']), isNull);

              // rename: moves key (including explicit null) and prunes empty source map
              m.rename(['oldName'], ['username']);
              m.rename(['oldNull'], ['nickname']);
              m.rename(['nested', 'vol'], ['audio', 'volume']);
              expect(m.containsKey(['oldName']), isFalse);
              expect(m.containsKey(['oldNull']), isFalse);
              expect(m.containsKey(['nested']), isFalse);
              expect(m.containsKey(['nickname']), isTrue);
              expect(m.read(['nickname']), isNull);

              // rename no-ops: missing, identical, empty paths
              m.rename(['doesNotExist'], ['nope']);
              m.rename(['username'], ['username']);
              m.rename([], ['nope']);
              m.rename(['username'], []);
              sawMissing = !m.containsKey(['nope']);

              // transform: updates existing and deep-copies input so mutating inside doesn't leak
              m.transform(['audio', 'volume'], (v) => (v as int) / 100.0);
              m.transform(['missing'], (_) => fail('must not run on missing key'));
              m.transform([], (_) => fail('must not run on empty path'));
              m.transform(['tags'], (v) {
                final list = v as List;
                list.add('mutated');
                // Underlying storage should not have been mutated before return.
                transformReceivedCopy = (m.read(['tags']) as List).length == 1;
                return list;
              });

              // remove & write
              m.remove(['obsolete']);
              expect(m.containsKey(['obsolete']), isFalse);
              m.write(['audio', 'muted'], true);

              // raw map escape hatch
              m.raw['retries'] = 9;
            },
          },
        ),
      );

      expect(sawMissing, isTrue);
      expect(transformReceivedCopy, isTrue);
      expect(config.username.value, equals('bob'));
      expect(config.nickname.value, isNull);
      expect(config.audio.volume.value, equals(0.5));
      expect(config.audio.muted.value, isTrue);
      expect(config.retries.value, equals(9));
    });

    test('persists raw-only map edits during migration', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'username': 'before',
      });

      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 2,
          migrations: {
            2: (m) {
              // Also overwrite schemaVersion in-place so write([schemaVersionKey], 2) is a no-op,
              // verifying that post-migration dirty marking still persists raw-only edits.
              m.raw[TypedConfig.schemaVersionKey] = 2;
              m.raw['username'] = 'afterRaw';
            },
          },
        ),
      );

      expect(config.username.value, equals('afterRaw'));
      expect(readJsonFile(file)['username'], equals('afterRaw'));
    });
  });

  group('Migration error handling', () {
    test(
        'reports error, rethrows, cancels pending saves, and leaves existing file untouched on '
        'multi-step failure', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'username': 'original',
      });

      final events = EventLog();

      await expectLater(
        () => TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          schemaVersion: 3,
          debounceDuration: const Duration(milliseconds: 20),
          migrations: {
            2: (m) {
              m.write(['username'], 'v2Value');
            },
            3: (m) {
              m.write(['username'], 'partialV3');
              throw StateError('migration v3 failed');
            },
          },
          onLog: events.onLog,
          onError: events.onError,
        ),
        throwsA(isA<StateError>()),
      );

      // Wait past debounceDuration to prove the timer armed during v2 was cancelled on failure.
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<StateError>());
      // Original file on disk must not be overwritten with v2 or partial v3 state.
      final disk = readJsonFile(file);
      expect(disk[TypedConfig.schemaVersionKey], equals(1));
      expect(disk['username'], equals('original'));
    });

    test('reports error and rethrows when an inMemory migration throws', () {
      final events = EventLog();
      expect(
        () => TypedConfig.inMemory(
          create: BasicConfig.new,
          initialData: const {TypedConfig.schemaVersionKey: 1, 'username': 'a'},
          schemaVersion: 2,
          migrations: {
            2: (_) => throw StateError('inMemory migration failed'),
          },
          onLog: events.onLog,
          onError: events.onError,
        ),
        throwsStateError,
      );
      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<StateError>());
    });
  });
}
