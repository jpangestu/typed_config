import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';
import 'helpers/test_schemas.dart';

final class _TopTypeConfig extends TypedConfig {
  final ConfigEntry<Object?> obj;
  final ConfigEntry<dynamic> dyn;

  _TopTypeConfig(super.builder)
      : obj = builder.define<Object?>('obj', null),
        dyn = builder.define<dynamic>('dyn', 'default');
}

void main() {
  group('Scalars, enums, custom objects & nullability', () {
    test('returns defaults when keys are absent and persists updates in memory', () {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      expect(config.username.value, equals('guest'));
      expect(config.retries.value, equals(3));
      expect(config.scale.value, equals(1.0));
      expect(config.enabled.value, isTrue);
      expect(config.theme.value, equals(ThemeMode.system));
      expect(config.origin.value, equals(const Point(0, 0)));
      expect(config.audio.volume.value, equals(0.75));
      expect(config.audio.equalizer.bass.value, equals(0.0));

      config.username.value = 'alice';
      config.retries.value = 7;
      config.scale.value = 1.5;
      config.enabled.value = false;
      config.theme.value = ThemeMode.dark;
      config.origin.value = const Point(5, 9);
      config.audio.equalizer.bass.value = 3.5;

      expect(config.username.value, equals('alice'));
      expect(config.retries.value, equals(7));
      expect(config.scale.value, equals(1.5));
      expect(config.enabled.value, isFalse);
      expect(config.theme.value, equals(ThemeMode.dark));
      expect(config.origin.value, equals(const Point(5, 9)));
      expect(config.audio.equalizer.bass.value, equals(3.5));
    });

    test('distinguishes missing keys from explicit null for nullable entries', () {
      final missing = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));
      expect(missing.nickname.value, equals('anon'));
      expect(missing.optionalScale.value, equals(2.5));
      expect(missing.optionalTheme.value, equals(ThemeMode.light));
      expect(missing.optionalOrigin.value, equals(const Point(1, 2)));

      final explicitNull = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          initialData: const {
            'nickname': null,
            'optionalScale': null,
            'optionalTheme': null,
            'optionalOrigin': null,
          },
        ),
      );
      expect(explicitNull.nickname.value, isNull);
      expect(explicitNull.optionalScale.value, isNull);
      expect(explicitNull.optionalTheme.value, isNull);
      expect(explicitNull.optionalOrigin.value, isNull);

      missing.nickname.value = null;
      missing.optionalScale.value = null;
      missing.optionalTheme.value = null;
      missing.optionalOrigin.value = null;
      expect(missing.nickname.value, isNull);
      expect(missing.optionalScale.value, isNull);
      expect(missing.optionalTheme.value, isNull);
      expect(missing.optionalOrigin.value, isNull);
    });

    test('falls back to default when stored value is null or wrong type for non-nullable entries',
        () {
      final config = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          initialData: const {
            'username': null,
            'retries': 'not-an-int',
            'scale': 'not-a-double',
            'enabled': 123,
            'theme': 'unknownTheme',
            'optionalTheme': 999,
            'audio': 'not-a-map',
          },
        ),
      );

      expect(config.username.value, equals('guest'));
      expect(config.retries.value, equals(3));
      expect(config.scale.value, equals(1.0));
      expect(config.enabled.value, isTrue);
      expect(config.theme.value, equals(ThemeMode.system));
      expect(config.optionalTheme.value, equals(ThemeMode.light));
      expect(config.audio.volume.value, equals(0.75));

      // Writing through a corrupted scalar parent replaces it with a fresh map.
      config.audio.volume.value = 0.5;
      expect(config.audio.volume.value, equals(0.5));
      expect(config.audio.muted.value, isFalse);
    });

    test('coerces JSON integers to doubles for double, double?, List<double>, and Map<_, double>',
        () {
      final basic = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          initialData: const {'scale': 4, 'optionalScale': 7},
        ),
      );
      expect(basic.scale.value, equals(4.0));
      expect(basic.optionalScale.value, equals(7.0));

      final collections = trackConfig(
        TypedConfig.inMemory(
          create: CollectionConfig.new,
          initialData: const {
            'weights': [1, 2, 3.5],
            'nullableWeights': [3, null, 4.5],
            'scores': {'a': 10, 'b': 2.5},
            'nullableScores': {'a': 5, 'b': null},
            'themeBrightness': {'dark': 1},
          },
        ),
      );
      expect(collections.weights.value, equals([1.0, 2.0, 3.5]));
      expect(collections.nullableWeights.value, equals([3.0, null, 4.5]));
      expect(collections.scores.value, equals({'a': 10.0, 'b': 2.5}));
      expect(collections.nullableScores.value, equals({'a': 5.0, 'b': null}));
      expect(collections.themeBrightness.value, equals({ThemeMode.dark: 1.0}));
    });

    test('rejects non-finite doubles on scalar and collection writes', () {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      expect(() => config.scale.value = double.nan, throwsArgumentError);
      expect(() => config.scale.value = double.infinity, throwsArgumentError);
      expect(() => config.scale.value = double.negativeInfinity, throwsArgumentError);
      expect(config.scale.value, equals(1.0));

      final collections = trackConfig(TypedConfig.inMemory(create: CollectionConfig.new));
      expect(() => collections.weights.value = [1.0, double.nan], throwsArgumentError);
      expect(() => collections.scores.value = {'a': double.infinity}, throwsArgumentError);
      expect(collections.weights.value, equals([1.0, 2.5]));
      expect(collections.scores.value, equals({'a': 1.5}));
    });

    test('reports deserializer errors once per corrupt value and reports again after recovery',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'origin': {'x': 'bad', 'y': 2},
      });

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

      // Give the OS directory watcher time to attach before subsequent file edits.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Repeated reads of the same corrupt value report only once.
      expect(config.origin.value, equals(const Point(0, 0)));
      expect(config.origin.value, equals(const Point(0, 0)));
      expect(events.errors, hasLength(1));
      expect(events.errors.single.$1, isA<FormatException>());

      // Writing a valid value clears error tracking.
      config.origin.value = const Point(3, 4);
      expect(config.origin.value, equals(const Point(3, 4)));
      expect(events.errors, hasLength(1));
      await config.flush();

      // Clear logs so the reload check unambiguously waits for the external corrupt edit below.
      events.logs.clear();

      // Re-introducing a corrupt value via external edit reports a fresh error.
      await writeJsonFile(file, {
        TypedConfig.schemaVersionKey: 1,
        'origin': {'x': 'still-bad', 'y': 9},
      });
      await waitUntil(
        () => events.logs.any((l) => l.contains('Reloaded configuration')),
        reason: 'External corrupt reload did not complete',
      );

      expect(config.origin.value, equals(const Point(0, 0)));
      expect(events.errors, hasLength(2));
      expect(events.errors.last.$1, isA<FormatException>());
    });

    test('returns deeply unmodifiable views for Object? and dynamic entries holding collections',
        () {
      final config = trackConfig(
        TypedConfig.inMemory(
          create: _TopTypeConfig.new,
          initialData: const {
            'obj': {
              'nested': [1, 2],
            },
            'dyn': [
              {'flag': true},
            ],
          },
        ),
      );

      final objMap = config.obj.value! as Map<String, dynamic>;
      expect(() => objMap['added'] = true, throwsUnsupportedError);
      expect(() => (objMap['nested'] as List).add(3), throwsUnsupportedError);
      expect((config.obj.value! as Map<String, dynamic>)['nested'], equals([1, 2]));

      final dynList = config.dyn.value as List<dynamic>;
      expect(() => dynList.add('x'), throwsUnsupportedError);
      expect(() => (dynList.first as Map)['flag'] = false, throwsUnsupportedError);
      expect(((config.dyn.value as List<dynamic>).first as Map)['flag'], isTrue);

      // Written mutable collections are also isolated and returned as unmodifiable views.
      final mutableMap = <String, dynamic>{
        'items': <int>[10, 20],
      };
      config.obj.value = mutableMap;
      (mutableMap['items'] as List<int>).add(30);
      expect((config.obj.value! as Map<String, dynamic>)['items'], equals([10, 20]));
      expect(
        () => ((config.obj.value! as Map<String, dynamic>)['items'] as List).add(99),
        throwsUnsupportedError,
      );

      // Scalars continue to round-trip normally.
      config.obj.value = 42;
      config.dyn.value = 'hello';
      expect(config.obj.value, equals(42));
      expect(config.dyn.value, equals('hello'));
    });
  });

  group('Collections (defineList & defineMap)', () {
    test(
        'filters partially corrupt items/entries and preserves defineMap cache across unrelated '
        'writes', () {
      final events = EventLog();
      final config = trackConfig(
        TypedConfig.inMemory(
          create: CollectionConfig.new,
          initialData: const {
            'tags': ['ok', 123, null, 'still-ok'],
            'roles': ['admin', 'bogus', 42, 'guest'],
            'points': [
              {'x': 1, 'y': 2},
              {'x': 'bad', 'y': 2},
              {'x': 3, 'y': 4},
            ],
            'nullablePoints': [
              {'x': 1, 'y': 2},
              null,
              {'x': 'bad'},
            ],
            'intKeys': {'1': 'one', 'not-an-int': 'skip', '2': 999},
            'doubleKeys': {'1.5': 'half', 'not-a-double': 'skip'},
            'numKeys': {'2': 'two', 'not-a-num': 'skip'},
            'roleThemes': {'admin': 'dark', 'badRole': 'light', 'guest': 'badTheme'},
            'landmarks': {
              'good': {'x': 1, 'y': 1},
              'bad': {'x': 'nope'},
            },
            'nullableLandmarks': {
              'good': {'x': 2, 'y': 2},
              'empty': null,
              'bad': {'x': 'nope'},
            },
          },
          onError: events.onError,
        ),
      );

      final cachedPoints = config.points.value;
      final cachedLandmarks = config.landmarks.value;
      final cachedNullableLandmarks = config.nullableLandmarks.value;

      expect(config.tags.value, equals(['ok', 'still-ok']));
      expect(config.roles.value, equals([Role.admin, Role.guest]));
      expect(cachedPoints, equals(const [Point(1, 2), Point(3, 4)]));
      expect(config.nullablePoints.value, equals(const [Point(1, 2), null]));
      expect(config.intKeys.value, equals({1: 'one'}));
      expect(config.doubleKeys.value, equals({1.5: 'half'}));
      expect(config.numKeys.value, equals({2: 'two'}));
      expect(config.roleThemes.value, equals({Role.admin: ThemeMode.dark}));
      expect(cachedLandmarks, equals(const {'good': Point(1, 1)}));
      expect(cachedNullableLandmarks, equals(const {'good': Point(2, 2), 'empty': null}));

      // 4 errors total: points, nullablePoints, landmarks, nullableLandmarks.
      expect(events.errors, hasLength(4));

      // An unrelated write preserves cached defineList/defineMap views and emits no duplicate errors.
      config.tags.value = ['unrelated'];
      expect(identical(config.points.value, cachedPoints), isTrue);
      expect(identical(config.landmarks.value, cachedLandmarks), isTrue);
      expect(identical(config.nullableLandmarks.value, cachedNullableLandmarks), isTrue);
      expect(events.errors, hasLength(4));
    });

    test('falls back to default when stored collection is wrong root JSON type', () {
      final config = trackConfig(
        TypedConfig.inMemory(
          create: CollectionConfig.new,
          initialData: const {
            'tags': 'not-a-list',
            'labels': [1, 2, 3]
          },
        ),
      );

      expect(config.tags.value, equals(['alpha', 'beta']));
      expect(config.labels.value, equals({'env': 'prod'}));
    });

    test('returns deeply unmodifiable views for defaults, loaded data, and written values', () {
      // 1. Default values (no initialData) are deeply unmodifiable.
      final defaultsOnly = trackConfig(TypedConfig.inMemory(create: CollectionConfig.new));
      expect(() => defaultsOnly.tags.value.add('x'), throwsUnsupportedError);
      expect(() => defaultsOnly.rawMatrix.value.first.add(9), throwsUnsupportedError);
      expect(
        () => (defaultsOnly.rawRecords.value.first['nested'] as Map)['flag'] = false,
        throwsUnsupportedError,
      );
      expect(() => defaultsOnly.rawLists.value['nums']!.add(9), throwsUnsupportedError);
      expect(
        () => (defaultsOnly.rawPayloads.value['meta']!['items'] as List).add(9),
        throwsUnsupportedError,
      );

      // 2. Loaded initialData is isolated and deeply unmodifiable.
      final initialData = <String, dynamic>{
        'tags': <String>['one'],
        'rawRecords': [
          <String, dynamic>{
            'id': 1,
            'nested': <String, dynamic>{'flag': true},
          },
        ],
        'rawPayloads': <String, dynamic>{
          'meta': <String, dynamic>{
            'items': <int>[1, 2],
          },
        },
      };

      final config = trackConfig(
        TypedConfig.inMemory(create: CollectionConfig.new, initialData: initialData),
      );

      // Mutating original initialData has no effect.
      (initialData['tags'] as List).add('mutated');
      expect(config.tags.value, equals(['one']));

      expect(() => config.tags.value.add('x'), throwsUnsupportedError);
      expect(() => config.rawRecords.value.add({}), throwsUnsupportedError);
      expect(() => config.rawRecords.value.first['id'] = 2, throwsUnsupportedError);
      expect(
        () => (config.rawRecords.value.first['nested'] as Map)['flag'] = false,
        throwsUnsupportedError,
      );
      expect(() => config.rawPayloads.value['new'] = {}, throwsUnsupportedError);
      expect(
        () => (config.rawPayloads.value['meta']!['items'] as List).add(3),
        throwsUnsupportedError,
      );

      // 3. Mutating a list/map (including nested structures) after writing does not alias state.
      final writtenTags = ['a', 'b'];
      config.tags.value = writtenTags;
      writtenTags.add('c');
      expect(config.tags.value, equals(['a', 'b']));

      final nestedMap = <String, dynamic>{'flag': true};
      final writtenRecords = [
        <String, dynamic>{'id': 10, 'nested': nestedMap},
      ];
      config.rawRecords.value = writtenRecords;
      nestedMap['flag'] = false;
      expect((config.rawRecords.value.first['nested'] as Map)['flag'], isTrue);
      expect(
        () => (config.rawRecords.value.first['nested'] as Map)['flag'] = false,
        throwsUnsupportedError,
      );

      final nestedItems = <int>[10, 20];
      final writtenPayloads = <String, Map<String, dynamic>>{
        'meta': {'items': nestedItems},
      };
      config.rawPayloads.value = writtenPayloads;
      nestedItems.add(30);
      expect(config.rawPayloads.value['meta']!['items'], equals([10, 20]));
      expect(
        () => (config.rawPayloads.value['meta']!['items'] as List).add(99),
        throwsUnsupportedError,
      );
    });

    test('invalidates cached list/map views on write and reset', () {
      final config = trackConfig(TypedConfig.inMemory(create: CollectionConfig.new));

      // Prime caches on stored data.
      config.tags.value = ['v1'];
      config.labels.value = {'k': 'v1'};
      final tagsV1 = config.tags.value;
      final labelsV1 = config.labels.value;

      // Cache hit returns identical unmodifiable instance.
      expect(identical(config.tags.value, tagsV1), isTrue);
      expect(identical(config.labels.value, labelsV1), isTrue);

      // Subsequent write invalidates cache.
      config.tags.value = ['v2'];
      config.labels.value = {'k': 'v2'};
      expect(config.tags.value, equals(['v2']));
      expect(config.labels.value, equals({'k': 'v2'}));

      // Individual entry resets invalidate caches back to defaults.
      config.tags.reset();
      config.labels.reset();
      expect(config.tags.value, equals(['alpha', 'beta']));
      expect(config.labels.value, equals({'env': 'prod'}));

      // resetAll also invalidates caches.
      config.tags.value = ['v3'];
      config.labels.value = {'k': 'v3'};
      expect(config.tags.value, equals(['v3']));
      expect(config.labels.value, equals({'k': 'v3'}));
      config.resetAll();
      expect(config.tags.value, equals(['alpha', 'beta']));
      expect(config.labels.value, equals({'env': 'prod'}));
    });
  });

  group('isDefault, resets & dispose lifecycle', () {
    test('tracks isDefault accurately for scalars, nulls, maps, lists, and corrupt fallbacks', () {
      final basic = trackConfig(
        TypedConfig.inMemory(
          create: BasicConfig.new,
          initialData: const {'retries': 'corrupt'},
        ),
      );
      expect(basic.retries.isDefault, isTrue);
      expect(basic.username.isDefault, isTrue);
      basic.username.value = 'alice';
      expect(basic.username.isDefault, isFalse);
      basic.username.reset();
      expect(basic.username.isDefault, isTrue);

      basic.nickname.value = null;
      expect(basic.nickname.isDefault, isFalse);
      basic.nickname.reset();
      expect(basic.nickname.isDefault, isTrue);

      final collections = trackConfig(TypedConfig.inMemory(create: CollectionConfig.new));
      expect(collections.tags.isDefault, isTrue);
      collections.tags.value = ['changed'];
      expect(collections.tags.isDefault, isFalse);
      collections.tags.value = ['alpha', 'beta'];
      expect(collections.tags.isDefault, isTrue);

      expect(collections.labels.isDefault, isTrue);
      collections.labels.value = {'env': 'dev'};
      expect(collections.labels.isDefault, isFalse);
      collections.labels.value = {'env': 'prod'};
      expect(collections.labels.isDefault, isTrue);
    });

    test('resets entries and groups properly when saveDefaultValues is false and prunes empty maps',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          saveDefaultValues: false,
        ),
      );

      config.username.value = 'alice';
      config.audio.volume.value = 0.2;
      config.audio.equalizer.bass.value = 6.0;
      config.audio.equalizer.treble.value = 2.0;
      await config.flush();
      expect(readJsonFile(file)['audio'], isA<Map>());

      // Resetting a nested group prunes only that nested group, leaving sibling audio entries intact.
      config.audio.equalizer.resetAll();
      await config.flush();
      final afterNestedGroupReset = readJsonFile(file);
      expect((afterNestedGroupReset['audio'] as Map).containsKey('equalizer'), isFalse);
      expect((afterNestedGroupReset['audio'] as Map)['volume'], equals(0.2));
      expect(config.audio.equalizer.bass.value, equals(0.0));
      expect(config.audio.equalizer.treble.value, equals(0.0));

      // Resetting individual deep entry prunes empty 'equalizer' map again.
      config.audio.equalizer.bass.value = 4.0;
      await config.flush();
      config.audio.equalizer.bass.reset();
      await config.flush();
      expect((readJsonFile(file)['audio'] as Map).containsKey('equalizer'), isFalse);

      // Resetting group prunes entire 'audio' subtree while leaving root entries intact.
      config.audio.resetAll();
      await config.flush();
      final afterGroupReset = readJsonFile(file);
      expect(afterGroupReset.containsKey('audio'), isFalse);
      expect(afterGroupReset['username'], equals('alice'));
      expect(config.audio.volume.value, equals(0.75));

      // Resetting entire config removes overrides while preserving schemaVersion.
      config.resetAll();
      await config.flush();
      expect(readJsonFile(file), equals({TypedConfig.schemaVersionKey: 1}));
      expect(config.username.value, equals('guest'));
    });

    test('resets entries and groups to persisted defaults when saveDefaultValues is true',
        () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          saveDefaultValues: true,
        ),
      );

      config.username.value = 'alice';
      config.audio.volume.value = 0.1;
      config.audio.equalizer.bass.value = 9.0;
      await config.flush();

      // Individual entry.reset() writes defaultValue back to storage when saveDefaultValues is true.
      config.username.reset();
      config.audio.equalizer.bass.reset();
      await config.flush();
      final afterEntryReset = readJsonFile(file);
      expect(afterEntryReset['username'], equals('guest'));
      expect(((afterEntryReset['audio'] as Map)['equalizer'] as Map)['bass'], equals(0.0));
      expect((afterEntryReset['audio'] as Map)['volume'], equals(0.1));

      // Group resetAll() restores defaults for the entire group while preserving root overrides.
      config.username.value = 'bob';
      config.audio.equalizer.bass.value = 5.0;
      await config.flush();

      config.audio.resetAll();
      await config.flush();
      final afterGroupReset = readJsonFile(file);
      expect(afterGroupReset['username'], equals('bob'));
      expect((afterGroupReset['audio'] as Map)['volume'], equals(0.75));
      expect(((afterGroupReset['audio'] as Map)['equalizer'] as Map)['bass'], equals(0.0));

      // Config resetAll() restores all defaults and keeps schemaVersion at key index 0.
      config.resetAll();
      await config.flush();
      final afterAllReset = readJsonFile(file);
      expect(afterAllReset.keys.first, equals(TypedConfig.schemaVersionKey));
      expect(afterAllReset['username'], equals('guest'));
      expect((afterAllReset['audio'] as Map)['volume'], equals(0.75));
    });

    test('debounces disk saves after group.resetAll() and config.resetAll()', () async {
      final dir = createTempDir();
      final file = tempFile(dir);
      final config = trackConfig(
        await TypedConfig.initialize(
          configFile: file,
          create: BasicConfig.new,
          debounceDuration: const Duration(milliseconds: 30),
        ),
      );

      config.username.value = 'alice';
      config.audio.volume.value = 0.2;
      await config.flush();

      config.audio.resetAll();
      expect(config.audio.volume.value, equals(0.75));
      expect((readJsonFile(file)['audio'] as Map)['volume'], equals(0.2));

      await waitUntil(
        () => !readJsonFile(file).containsKey('audio'),
        reason: 'Debounced save after group.resetAll() did not persist',
      );

      config.resetAll();
      expect(config.username.value, equals('guest'));
      expect(readJsonFile(file)['username'], equals('alice'));

      await waitUntil(
        () => !readJsonFile(file).containsKey('username'),
        reason: 'Debounced save after config.resetAll() did not persist',
      );
    });

    test('guards mutations after dispose() while keeping dispose() idempotent and reads safe',
        () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));
      config.username.value = 'alice';

      expect(config.isDisposed, isFalse);
      config.dispose();
      config.dispose(); // idempotent
      expect(config.isDisposed, isTrue);

      // Reads continue returning last cached value.
      expect(config.username.value, equals('alice'));

      // Mutations throw StateError.
      expect(() => config.username.value = 'bob', throwsStateError);
      expect(() => config.username.reset(), throwsStateError);
      expect(() => config.audio.resetAll(), throwsStateError);
      expect(() => config.resetAll(), throwsStateError);

      // flush() is a no-op after dispose.
      await config.flush();
    });
  });
}
