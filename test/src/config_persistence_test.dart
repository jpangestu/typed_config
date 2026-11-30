import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

final class TestConfig extends TypedConfig {
  final ConfigEntry<String> appName;
  final ConfigEntry<String> theme;
  final ConfigEntry<int> port;
  TestConfig(super.builder)
      : appName = builder.define('appName', 'DefaultApp'),
        theme = builder.define('theme', 'system'),
        port = builder.define('port', 8080);
}

/// Test helper whose [toJson] triggers [onFirstEncode] once during JSON encoding,
/// deterministically scheduling actions while `tempConfig.writeAsString` is in flight.
final class _OnEncodeOnce {
  final void Function() _onFirstEncode;
  bool _triggered = false;

  _OnEncodeOnce(this._onFirstEncode);

  String toJson() {
    if (!_triggered) {
      _triggered = true;
      _onFirstEncode();
    }
    return 'encoded';
  }
}

void main() {
  group('Config Persistence & Lifecycle', () {
    late Directory tempDir;
    late File configFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('typed_config_test_');
      configFile = File('${tempDir.path}/app_config.json');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    group('TypedConfig.inMemory', () {
      test('operates without touching disk', () async {
        final config = TypedConfig.inMemory(create: TestConfig.new);

        config.appName.value = 'InMemoryApp';
        await config.flush();

        expect(await configFile.exists(), isFalse);
        config.dispose();
      });

      test('deep copies initialData to prevent external map mutation leaks', () {
        final mutableMap = <String, dynamic>{'appName': 'Initial'};
        final config = TypedConfig.inMemory(create: TestConfig.new, initialData: mutableMap);

        // Mutate the original map externally
        mutableMap['appName'] = 'MutatedOutside';

        // Config should maintain its isolated state
        expect(config.appName.value, equals('Initial'));
        config.dispose();
      });

      test('resetAll clears entries and preserves schemaVersion in memory', () async {
        final config = TypedConfig.inMemory(
          create: TestConfig.new,
          initialData: {'schemaVersion': 2, 'appName': 'CustomApp'},
          schemaVersion: 2,
        );

        expect(config.appName.value, equals('CustomApp'));

        await config.resetAll();

        expect(config.appName.value, equals('DefaultApp'));
        expect(config.builder.engine.read([TypedConfig.schemaVersionKey]), equals(2));
        config.dispose();
      });
    });

    group('TypedConfig.initialize', () {
      test('initializes with defaults when file does not exist', () async {
        final config = await TypedConfig.initialize(configFile: configFile, create: TestConfig.new);

        expect(config.appName.value, equals('DefaultApp'));
        expect(config.port.value, equals(8080));

        // File should exist because initialize flushes schema version
        expect(await configFile.exists(), isTrue);
        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData[TypedConfig.schemaVersionKey], equals(1));

        config.dispose();
      });

      test('loads existing valid configuration from disk', () async {
        await configFile.writeAsString(
          jsonEncode({'appName': 'DiskApp', 'port': 9090, 'schemaVersion': 1}),
        );

        final config = await TypedConfig.initialize(configFile: configFile, create: TestConfig.new);

        expect(config.appName.value, equals('DiskApp'));
        expect(config.port.value, equals(9090));
        expect(config.theme.value, equals('system')); // default

        config.dispose();
      });

      test('debounces saves to disk', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(milliseconds: 100),
        );

        config.appName.value = 'DebouncedApp';

        // Immediately after writing, disk content should not yet reflect the change
        var diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], isNull);

        // Wait for debounce timer
        await Future<void>.delayed(const Duration(milliseconds: 150));

        diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('DebouncedApp'));

        config.dispose();
      });

      test('flush persists changes immediately', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(seconds: 10),
        );

        config.appName.value = 'FlushedApp';
        await config.flush();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('FlushedApp'));

        config.dispose();
      });

      test('dispose synchronously persists pending changes', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(seconds: 10),
        );

        config.appName.value = 'DisposedApp';

        // Synchronously dispose without awaiting a flush
        config.dispose();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('DisposedApp'));
      });

      test('persists all default values to disk on initialize when saveDefaultValue is true',
          () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          saveDefaultValue: true,
        );

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('DefaultApp'));
        expect(diskData['theme'], equals('system'));
        expect(diskData['port'], equals(8080));
        expect(diskData[TypedConfig.schemaVersionKey], equals(1));

        config.dispose();
      });

      test('resetAll clears entries and preserves schemaVersion on disk', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          schemaVersion: 3,
        );

        config.appName.value = 'ChangedApp';
        await config.flush();

        await config.resetAll();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], isNull);
        expect(diskData[TypedConfig.schemaVersionKey], equals(3));

        config.dispose();
      });

      test('schemaVersion stays first key on disk after resetAll when saveDefaultValue is true',
          () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          saveDefaultValue: true,
        );

        config.appName.value = 'Custom';
        await config.flush();

        await config.resetAll();

        final rawJson = await configFile.readAsString();
        final diskData = jsonDecode(rawJson) as Map<String, dynamic>;

        // First key must strictly be schemaVersion
        expect(diskData.keys.first, equals(TypedConfig.schemaVersionKey));
        expect(diskData['appName'], equals('DefaultApp'));

        config.dispose();
      });
    });

    group('Concurrency & Race Condition Handling', () {
      test('handles concurrent flush calls safely via _isFlushing guard', () async {
        final config = await TypedConfig.initialize(configFile: configFile, create: TestConfig.new);

        config.appName.value = 'ConcurrentApp';

        // Fire multiple simultaneous flushes
        await Future.wait([config.flush(), config.flush(), config.flush()]);

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('ConcurrentApp'));

        // Verify no leftover .tmp file
        final tmpFile = File('${configFile.path}.tmp');
        expect(await tmpFile.exists(), isFalse);

        config.dispose();
      });

      test('dirty writes during in-flight flush are preserved', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(seconds: 10),
        );

        config.builder.engine.write(
          ['hook'],
          _OnEncodeOnce(() {
            // Runs after JSON serialization while tempConfig.writeAsString is in flight
            Future.microtask(() {
              config.theme.value = 'dark';
            });
          }),
        );

        await config.flush();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['hook'], equals('encoded'));
        expect(diskData['theme'], equals('dark'));

        config.dispose();
      });

      test('concurrent flush awaits in-flight flush and mid-flush writes', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(seconds: 10),
        );

        final concurrentFlushReady = Completer<Future<void>>();
        config.builder.engine.write(
          ['hook'],
          _OnEncodeOnce(() {
            Future.microtask(() {
              config.appName.value = 'UpdatedMidFlush';
              concurrentFlushReady.complete(config.flush());
            });
          }),
        );

        final firstFlush = config.flush();
        final secondFlush = await concurrentFlushReady.future;
        await secondFlush;

        // Immediately after secondFlush completes, disk must already contain the update
        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('UpdatedMidFlush'));

        await firstFlush;
        config.dispose();
      });

      test('coalesces many mid-flush writes into a single extra disk pass', () async {
        var saveCount = 0;
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(seconds: 10),
          onLog: (msg) {
            if (msg.contains('Saved configuration')) saveCount++;
          },
        );
        saveCount = 0;

        config.builder.engine.write(
          ['hook'],
          _OnEncodeOnce(() {
            Future.microtask(() {
              for (int i = 1; i <= 50; i++) {
                config.port.value = 8000 + i;
              }
            });
          }),
        );

        await config.flush();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['port'], equals(8050));
        expect(saveCount, equals(2));

        config.dispose();
      });

      test('dispose during in-flight flush is not overwritten by stale async flush', () async {
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          debounceDuration: const Duration(seconds: 10),
        );

        config.builder.engine.write(
          ['hook'],
          _OnEncodeOnce(() {
            Future.microtask(() {
              config.appName.value = 'SavedOnDispose';
              config.dispose();
            });
          }),
        );

        await config.flush();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('SavedOnDispose'));
        expect(await File('${configFile.path}.tmp').exists(), isFalse);
      });
    });

    group('Corrupt File Quarantine', () {
      test('quarantines malformed JSON, notifies error, and starts with defaults', () async {
        await configFile.writeAsString('{ invalid_json: ');

        Object? capturedError;
        final logs = <String>[];

        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          onLog: logs.add,
          onError: (err, stack) => capturedError = err,
        );

        expect(config.appName.value, equals('DefaultApp'));
        expect(capturedError, isNotNull);

        // Verify corrupt file was created
        final corruptFiles =
            tempDir.listSync().whereType<File>().where((f) => f.path.contains('.corrupt')).toList();

        expect(corruptFiles, hasLength(1));
        expect(await corruptFiles.first.readAsString(), equals('{ invalid_json: '));

        config.dispose();
      });

      test('quarantines non-map JSON object (e.g. array)', () async {
        await configFile.writeAsString('[1, 2, 3]');

        Object? capturedError;
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          onError: (err, stack) => capturedError = err,
        );

        expect(config.appName.value, equals('DefaultApp'));
        expect(capturedError, isA<FormatException>());

        final corruptFiles =
            tempDir.listSync().whereType<File>().where((f) => f.path.contains('.corrupt')).toList();

        expect(corruptFiles, hasLength(1));
        expect(await corruptFiles.first.readAsString(), equals('[1, 2, 3]'));

        config.dispose();
      });

      test('prunes older corrupt files keeping at most 1 corrupt file', () async {
        // Create an existing older .corrupt file
        final oldCorrupt = File('${configFile.path}.20200101_000000.corrupt');
        await oldCorrupt.writeAsString('old corrupted data');

        // New corrupt main file
        await configFile.writeAsString('new broken json');

        final config = await TypedConfig.initialize(configFile: configFile, create: TestConfig.new);

        final corruptFiles =
            tempDir.listSync().whereType<File>().where((f) => f.path.contains('.corrupt')).toList();

        expect(corruptFiles, hasLength(1));
        expect(await corruptFiles.first.readAsString(), equals('new broken json'));
        expect(await oldCorrupt.exists(), isFalse);

        config.dispose();
      });
    });

    group('Windows file locking & atomic rename fallback', () {
      test('recovers and persists successfully once file lock contention is released', () async {
        Object? capturedError;
        final config = await TypedConfig.initialize(
          configFile: configFile,
          create: TestConfig.new,
          onError: (err, stack) => capturedError = err,
        );

        config.appName.value = 'LockTestApp';

        RandomAccessFile? lockedRaf;
        if (Platform.isWindows) {
          try {
            // Holding exclusive lock on Windows triggers FileSystemException on write
            lockedRaf = await configFile.open(mode: FileMode.read);
          } catch (_) {}
        }

        try {
          if (Platform.isWindows) {
            await expectLater(config.flush(), throwsA(isA<FileSystemException>()));
          } else {
            await config.flush();
          }
        } finally {
          await lockedRaf?.close();
        }

        if (Platform.isWindows) {
          expect(capturedError, isA<FileSystemException>());
        }

        // Retry flush after lock is released
        await config.flush();

        final diskData = jsonDecode(await configFile.readAsString());
        expect(diskData['appName'], equals('LockTestApp'));

        config.dispose();
      });
    });
  });
}
