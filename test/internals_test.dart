import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:typed_config/src/config_engine.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('diffKeyPaths', () {
    test('detects added, removed, updated, null, and list diffs while ignoring equal entries', () {
      final identical = <String, dynamic>{
        'name': 'app',
        'nullKey': null,
        'audio': {
          'volume': 0.8,
          'tags': ['a', 'b'],
        },
      };
      expect(diffKeyPaths(identical, Map<String, dynamic>.from(identical)), isEmpty);

      final oldMap = <String, dynamic>{
        'keep': 1,
        'update': 'old',
        'remove': true,
        'items': [1, 2, 3],
        'nested': {'same': 10, 'changed': 20},
      };
      final newMap = <String, dynamic>{
        'keep': 1,
        'update': 'new',
        'add': 42,
        'explicitNull': null,
        'items': [1, 2, 4],
        'nested': {'same': 10, 'changed': 21, 'added': 30},
      };

      expect(
        diffKeyPaths(oldMap, newMap),
        unorderedEquals([
          ['update'],
          ['remove'],
          ['add'],
          ['explicitNull'],
          ['items'],
          ['nested', 'changed'],
          ['nested', 'added'],
        ]),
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
          ['root', 'items'],
        ]),
      );
    });

    test('handles sub-map addition, removal, empty maps, and scalar/map type replacement', () {
      expect(
        diffKeyPaths(<String, dynamic>{}, <String, dynamic>{
          'group': {'k': 1},
        }),
        equals([
          ['group'],
        ]),
      );
      expect(
        diffKeyPaths(
          <String, dynamic>{
            'group': {'k': 1},
          },
          <String, dynamic>{},
        ),
        equals([
          ['group'],
        ]),
      );
      expect(
        diffKeyPaths(
          <String, dynamic>{
            'group': {'k': 1},
          },
          <String, dynamic>{'group': 'flat'},
        ),
        equals([
          ['group'],
        ]),
      );
      expect(
        diffKeyPaths(<String, dynamic>{
          'group': 'flat'
        }, <String, dynamic>{
          'group': {'k': 1},
        }),
        equals([
          ['group'],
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
          ['group', 'k'],
        ]),
      );
    });
  });

  group('normalizeFilePath', () {
    test('collapses dot segments, mixed separators, and duplicate slashes', () {
      final dir = createTempDir();
      final clean = '${dir.path}${Platform.pathSeparator}config.json';
      final withDots = '${dir.path}${Platform.pathSeparator}.${Platform.pathSeparator}sub'
          '${Platform.pathSeparator}..${Platform.pathSeparator}config.json';
      final messy = '${dir.path}//sub/../config.json';

      expect(normalizeFilePath(withDots), equals(normalizeFilePath(clean)));
      expect(normalizeFilePath(messy), equals(normalizeFilePath(clean)));
    });

    test('handles Windows case-insensitivity and missing parent directories', () {
      final dir = createTempDir();
      final lower = '${dir.path}${Platform.pathSeparator}config.json';
      final upper = '${dir.path}${Platform.pathSeparator}CONFIG.JSON';

      if (Platform.isWindows) {
        expect(normalizeFilePath(upper), equals(normalizeFilePath(lower)));
      } else {
        expect(normalizeFilePath(upper), isNot(equals(normalizeFilePath(lower))));
      }

      final missingParent = '${dir.path}${Platform.pathSeparator}does_not_exist'
          '${Platform.pathSeparator}config.json';
      expect(() => normalizeFilePath(missingParent), returnsNormally);
      expect(normalizeFilePath(missingParent), endsWith('config.json'));
    });
  });

  group('ConfigEngine internals', () {
    test('upgrades non-String intermediate maps on nested writes', () {
      final engine = ConfigEngine.inMemory(
        inMemoryCache: {
          'schemaVersion': 1,
          'audio': <dynamic, dynamic>{'muted': false},
        },
        saveDefaultValues: TypedConfig.defaultSaveDefaultValues,
      );
      addTearDown(engine.dispose);

      engine.write(['audio', 'volume'], 0.6);
      expect(engine.raw['audio'], isA<Map<String, dynamic>>());
      expect(engine.read(['audio', 'volume']), equals(0.6));
      expect(engine.read(['audio', 'muted']), isFalse);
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
      final engine = ConfigEngine.onDisk(
        configFile: file,
        inMemoryCache: {'schemaVersion': 1, 'retries': 0},
        saveDefaultValues: TypedConfig.defaultSaveDefaultValues,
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
