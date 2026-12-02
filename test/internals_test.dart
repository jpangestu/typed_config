import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:typed_config/src/config_engine.dart';
import 'package:typed_config/src/config_migrator.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('diffKeyPaths', () {
    test('returns empty list for identical nested maps', () {
      final a = <String, dynamic>{
        'name': 'app',
        'audio': {
          'volume': 0.8,
          'tags': ['a', 'b']
        },
      };
      final b = <String, dynamic>{
        'name': 'app',
        'audio': {
          'volume': 0.8,
          'tags': ['a', 'b']
        },
      };

      expect(diffKeyPaths(a, b), isEmpty);
    });

    test('detects added, removed, and updated keys at root and nested levels', () {
      final oldMap = <String, dynamic>{
        'keep': 1,
        'update': 'old',
        'remove': true,
        'nested': {'same': 10, 'changed': 20},
      };
      final newMap = <String, dynamic>{
        'keep': 1,
        'update': 'new',
        'add': 42,
        'nested': {'same': 10, 'changed': 21, 'added': 30},
      };

      final diff = diffKeyPaths(oldMap, newMap);
      expect(
        diff,
        unorderedEquals([
          ['update'],
          ['remove'],
          ['add'],
          ['nested', 'changed'],
          ['nested', 'added'],
        ]),
      );
    });

    test('handles sub-map addition, removal, and scalar/map type replacement in both directions',
        () {
      final added = diffKeyPaths(
        <String, dynamic>{},
        <String, dynamic>{
          'group': {'k': 1}
        },
      );
      expect(
        added,
        equals([
          ['group']
        ]),
      );

      final removed = diffKeyPaths(
        <String, dynamic>{
          'group': {'k': 1}
        },
        <String, dynamic>{},
      );
      expect(
        removed,
        equals([
          ['group']
        ]),
      );

      final mapToScalar = diffKeyPaths(
        <String, dynamic>{
          'group': {'k': 1}
        },
        <String, dynamic>{'group': 'flat'},
      );
      expect(
        mapToScalar,
        equals([
          ['group']
        ]),
      );

      final scalarToMap = diffKeyPaths(
        <String, dynamic>{'group': 'flat'},
        <String, dynamic>{
          'group': {'k': 1}
        },
      );
      expect(
        scalarToMap,
        equals([
          ['group']
        ]),
      );
    });

    test('distinguishes explicit null from missing keys and detects nested list-map changes', () {
      expect(
        diffKeyPaths(<String, dynamic>{}, <String, dynamic>{'a': null}),
        equals([
          ['a']
        ]),
      );
      expect(
        diffKeyPaths(<String, dynamic>{'a': null}, <String, dynamic>{'a': null}),
        isEmpty,
      );
      expect(
        diffKeyPaths(
          <String, dynamic>{
            'items': [
              {'k': 1},
            ],
          },
          <String, dynamic>{
            'items': [
              {'k': 2},
            ],
          },
          prefix: const ['root'],
        ),
        equals([
          ['root', 'items']
        ]),
      );
      expect(
        diffKeyPaths(
          <String, dynamic>{'group': <String, dynamic>{}},
          <String, dynamic>{
            'group': {'k': 1},
          },
        ),
        equals([
          ['group', 'k']
        ]),
      );
    });

    test('detects changes inside list values', () {
      final diff = diffKeyPaths(
        <String, dynamic>{
          'items': [1, 2, 3]
        },
        <String, dynamic>{
          'items': [1, 2, 4]
        },
      );
      expect(
          diff,
          equals([
            ['items']
          ]));
    });
  });

  group('normalizeFilePath', () {
    test('collapses dot segments and normalizes equivalent paths to the same string', () {
      final dir = createTempDir();
      final direct = '${dir.path}${Platform.pathSeparator}config.json';
      final withDots = '${dir.path}${Platform.pathSeparator}.${Platform.pathSeparator}sub'
          '${Platform.pathSeparator}..${Platform.pathSeparator}config.json';

      expect(normalizeFilePath(withDots), equals(normalizeFilePath(direct)));
    });

    test('normalizes case differences on Windows', () {
      final dir = createTempDir();
      final lower = '${dir.path}${Platform.pathSeparator}config.json';
      final upper = '${dir.path}${Platform.pathSeparator}CONFIG.JSON';

      if (Platform.isWindows) {
        expect(normalizeFilePath(upper), equals(normalizeFilePath(lower)));
      } else {
        expect(normalizeFilePath(upper), isNot(equals(normalizeFilePath(lower))));
      }
    });

    test('falls back cleanly when parent directory does not exist yet', () {
      final dir = createTempDir();
      final missingParent = '${dir.path}${Platform.pathSeparator}does_not_exist'
          '${Platform.pathSeparator}config.json';

      expect(() => normalizeFilePath(missingParent), returnsNormally);
      expect(normalizeFilePath(missingParent), endsWith('config.json'));
    });

    test('collapses mixed and duplicate path separators', () {
      final dir = createTempDir();
      final clean = '${dir.path}${Platform.pathSeparator}config.json';
      final messy = '${dir.path}//sub/../config.json';

      expect(normalizeFilePath(messy), equals(normalizeFilePath(clean)));
    });
  });

  group('validateJsonValue', () {
    test('accepts valid JSON primitives and nested collections', () {
      expect(() => validateJsonValue(null), returnsNormally);
      expect(() => validateJsonValue(true), returnsNormally);
      expect(() => validateJsonValue(42), returnsNormally);
      expect(() => validateJsonValue(3.14), returnsNormally);
      expect(() => validateJsonValue('text'), returnsNormally);
      expect(
        () => validateJsonValue({
          'list': [
            1,
            2.5,
            'a',
            null,
            {'nested': false}
          ],
        }),
        returnsNormally,
      );
    });

    test('rejects non-finite doubles and unsupported objects at root or nested depths', () {
      expect(() => validateJsonValue(double.nan), throwsArgumentError);
      expect(() => validateJsonValue(double.infinity), throwsArgumentError);
      expect(() => validateJsonValue(double.negativeInfinity), throwsArgumentError);
      expect(() => validateJsonValue(DateTime(2025)), throwsArgumentError);
      expect(() => validateJsonValue([1, double.nan]), throwsArgumentError);
      expect(
          () => validateJsonValue({
                'a': {'b': Object()}
              }),
          throwsArgumentError);
    });
  });

  group('deepCopyJsonValue', () {
    test('deep-copies nested lists and maps without aliasing and stringifies map keys', () {
      final innerList = <dynamic>[1, 2];
      final source = <dynamic, dynamic>{
        123: innerList,
        'nested': <String, dynamic>{'flag': true},
      };

      final copy = deepCopyJsonValue(source) as Map<String, dynamic>;
      expect(
          copy,
          equals({
            '123': [1, 2],
            'nested': {'flag': true}
          }));

      // Mutating original must not affect the copy.
      innerList.add(3);
      (source['nested'] as Map)['flag'] = false;

      expect(copy['123'], equals([1, 2]));
      expect((copy['nested'] as Map)['flag'], isTrue);
    });

    test('rejects non-finite doubles and unsupported objects', () {
      expect(() => deepCopyJsonValue(double.nan), throwsArgumentError);
      expect(() => deepCopyJsonValue({'k': double.infinity}), throwsArgumentError);
      expect(() => deepCopyJsonValue([DateTime(2025)]), throwsArgumentError);
    });
  });

  group('ConfigEngine & ConfigMigrator internals', () {
    test('ConfigMigrator.raw directly marks engine dirty so flush persists raw-only edits',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final engine = ConfigEngine(
        storedConfigFile: file,
        inMemoryCache: {'schemaVersion': 1, 'username': 'before'},
      );
      addTearDown(engine.dispose);

      final initialRevision = engine.writeRevision;
      final migrator = ConfigMigrator(configEngine: engine, fromVersion: 1, toVersion: 2);
      migrator.raw['username'] = 'afterDirectRaw';

      expect(engine.writeRevision, greaterThan(initialRevision));
      await engine.flush();
      expect(readJsonFile(file)['username'], equals('afterDirectRaw'));
    });

    test('handles writeFirst in-place update, non-String intermediate maps, and empty keyPaths',
        () {
      final engine = ConfigEngine(
        inMemoryCache: {
          'schemaVersion': 1,
          'audio': <dynamic, dynamic>{'muted': false},
        },
      );
      addTearDown(engine.dispose);

      // Updating value of an existing first key preserves order and increments revision.
      final revBefore = engine.writeRevision;
      engine.writeFirst('schemaVersion', 2);
      expect(engine.raw.keys.first, equals('schemaVersion'));
      expect(engine.raw['schemaVersion'], equals(2));
      expect(engine.writeRevision, equals(revBefore + 1));

      // Writing under a non-<String, dynamic> intermediate Map upgrades it safely.
      engine.write(['audio', 'volume'], 0.6);
      expect(engine.raw['audio'], isA<Map<String, dynamic>>());
      expect(engine.read(['audio', 'volume']), equals(0.6));
      expect(engine.read(['audio', 'muted']), isFalse);

      // Empty keyPaths are safe no-ops.
      final revAfter = engine.writeRevision;
      engine.write(const [], 'ignored');
      engine.remove(const []);
      engine.resetGroup(const []);
      engine.writeDefault(const [], 'ignored');
      expect(engine.containsKey(const []), isFalse);
      expect(engine.writeRevision, equals(revAfter));
    });

    test('tracks isWatchingConfigFile and creates missing parent directory on watchConfigFile()',
        () {
      final dir = createTempDir();
      final missingSub = Directory('${dir.path}${Platform.pathSeparator}created_by_watch');
      final file = File('${missingSub.path}${Platform.pathSeparator}config.json');

      final engine = ConfigEngine(storedConfigFile: file, inMemoryCache: {});
      addTearDown(engine.dispose);

      expect(engine.isWatchingConfigFile, isFalse);
      engine.watchConfigFile();
      expect(engine.isWatchingConfigFile, isTrue);
      expect(missingSub.existsSync(), isTrue);

      // Calling watchConfigFile() a second time is idempotent.
      engine.watchConfigFile();
      expect(engine.isWatchingConfigFile, isTrue);

      engine.dispose();
      expect(engine.isWatchingConfigFile, isFalse);
    });

    test('waits for in-flight flush and drains re-entrant external reload events', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final tempConfig = File('${file.path}.tmp');
      await writeJsonFile(file, {'schemaVersion': 1, 'retries': 0});

      // Pre-stage atomic payloads so consecutive renames arrive while an in-flight flush holds
      // _reloadFromDisk open, exercising both _activeFlush waiting and _reloadPending re-entrancy.
      final staged = <File>[];
      for (var i = 1; i <= 3; i++) {
        final tmp = tempFile(dir, 'stage_$i.tmp');
        await tmp.writeAsString(jsonEncode({'schemaVersion': 1, 'retries': i}), flush: true);
        staged.add(tmp);
      }

      final events = EventLog();
      final engine = ConfigEngine(
        storedConfigFile: file,
        inMemoryCache: {'schemaVersion': 1, 'retries': 0},
        debounceDuration: const Duration(hours: 1),
        onLog: events.onLog,
        onError: events.onError,
      );
      addTearDown(engine.dispose);

      engine.watchConfigFile(debounceDuration: Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Start a large flush so _activeFlush stays non-null while external renames fire.
      engine.write(['blob'], 'x' * (4 * 1024 * 1024));
      var flushDone = false;
      final inFlightFlush = engine.flush().whenComplete(() => flushDone = true);

      while (!tempConfig.existsSync() && !flushDone) {
        await Future<void>.delayed(Duration.zero);
      }

      for (final tmp in staged) {
        for (var attempt = 0; attempt < 5; attempt++) {
          try {
            await tmp.rename(file.path);
            break;
          } on FileSystemException {
            if (attempt == 4) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      await inFlightFlush;
      // Write a final deterministic state after flush completes so convergence is unambiguous.
      await atomicWriteFile(file, jsonEncode({'schemaVersion': 1, 'retries': 99}));

      await waitUntil(
        () => engine.read(['retries']) == 99,
        reason: 'Engine did not converge across concurrent flush and re-entrant reloads',
      );
      expect(events.errors, isEmpty);
    });
  });
}
