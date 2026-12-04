import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';
import 'helpers/test_schemas.dart';

final class _DynamicSchema extends TypedConfig {
  _DynamicSchema(super.builder, void Function(ConfigBuilder b) build) {
    build(builder);
  }
}

final class _DynamicGroup extends ConfigGroup {
  _DynamicGroup(super.builder, void Function(ConfigBuilder b) build) {
    build(builder);
  }
}

_DynamicSchema _buildInMemory(
  void Function(ConfigBuilder b) build, {
  bool saveDefaultValues = false,
}) {
  return trackConfig(
    TypedConfig.inMemory(
      create: (b) => _DynamicSchema(b, build),
      saveDefaultValues: saveDefaultValues,
    ),
  );
}

void main() {
  group('Key & group validation', () {
    test('rejects empty and whitespace-only entry and group names', () {
      expect(() => _buildInMemory((b) => b.define('', 'x')), throwsArgumentError);
      expect(() => _buildInMemory((b) => b.define('   ', 'x')), throwsArgumentError);
      expect(
        () => _buildInMemory((b) => b.group('', (gb) => _DynamicGroup(gb, (_) {}))),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.group(' \t ', (gb) => _DynamicGroup(gb, (_) {}))),
        throwsArgumentError,
      );
    });

    test('rejects reserved schemaVersion key at root level', () {
      expect(
        () => _buildInMemory((b) => b.define(TypedConfig.schemaVersionKey, 1)),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.group(TypedConfig.schemaVersionKey, (gb) => _DynamicGroup(gb, (_) {})),
        ),
        throwsArgumentError,
      );
    });

    test('allows schemaVersion key inside a nested ConfigGroup', () {
      late ConfigEntry<int> nestedVersion;
      _buildInMemory((b) {
        b.group('nested', (gb) {
          return _DynamicGroup(gb, (inner) {
            nestedVersion = inner.define(TypedConfig.schemaVersionKey, 42);
          });
        });
      });

      expect(nestedVersion.value, equals(42));
      nestedVersion.value = 99;
      expect(nestedVersion.value, equals(99));
    });

    test('rejects duplicate keys and entry/group collisions at the same level', () {
      expect(
        () => _buildInMemory((b) {
          b.define('dup', 1);
          b.define('dup', 2);
        }),
        throwsArgumentError,
      );

      expect(
        () => _buildInMemory((b) {
          b.group('audio', (gb) => _DynamicGroup(gb, (_) {}));
          b.group('audio', (gb) => _DynamicGroup(gb, (_) {}));
        }),
        throwsArgumentError,
      );

      expect(
        () => _buildInMemory((b) {
          b.define('audio', 'flat');
          b.group('audio', (gb) => _DynamicGroup(gb, (_) {}));
        }),
        throwsArgumentError,
      );

      expect(
        () => _buildInMemory((b) {
          b.group('audio', (gb) => _DynamicGroup(gb, (_) {}));
          b.define('audio', 'flat');
        }),
        throwsArgumentError,
      );
    });

    test('allows identical key names in different groups', () {
      late ConfigEntry<int> aCount;
      late ConfigEntry<int> bCount;

      _buildInMemory((b) {
        b.group('a', (gb) => _DynamicGroup(gb, (inner) => aCount = inner.define('count', 1)));
        b.group('b', (gb) => _DynamicGroup(gb, (inner) => bCount = inner.define('count', 2)));
      });

      aCount.value = 10;
      expect(aCount.value, equals(10));
      expect(bCount.value, equals(2));
    });
  });

  group('define() type guards', () {
    test('requires fromJson and toJson to be provided together', () {
      expect(
        () => _buildInMemory(
          (b) => b.define<Point>('p', const Point(0, 0), fromJson: Point.fromJson),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.define<Point>('p', const Point(0, 0), toJson: (p) => p.toJson()),
        ),
        throwsArgumentError,
      );
    });

    test('rejects List, Map, Enum, and custom types without converters with helpful messages', () {
      expect(
        () => _buildInMemory((b) => b.define<List<String>>('l', ['a'])),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Use defineList() instead of define()'),
          ),
        ),
      );
      expect(
        () => _buildInMemory((b) => b.define<List<String>?>('nl', null)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Nullable List entries'),
          ),
        ),
      );
      expect(
        () => _buildInMemory((b) => b.define<Map<String, int>>('m', {'a': 1})),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Use defineMap() instead of define()'),
          ),
        ),
      );
      expect(
        () => _buildInMemory((b) => b.define<Map<String, int>?>('nm', null)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Nullable Map entries'),
          ),
        ),
      );
      expect(
        () => _buildInMemory((b) => b.define<ThemeMode>('e', ThemeMode.dark)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Use defineEnum() instead of define()'),
          ),
        ),
      );
      expect(() => _buildInMemory((b) => b.define<ThemeMode?>('ne', null)), throwsArgumentError);
      expect(
        () => _buildInMemory((b) => b.define<Point>('p', const Point(0, 0))),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.define<DateTime>('d', DateTime(2025))),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.define<Object>('listInObj', ['a'])),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.define<Object>('mapInObj', {'a': 1})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.define<Object>('enumInObj', ThemeMode.dark)),
        throwsArgumentError,
      );
    });

    test('allows num, top types, and custom-converted nullable collections and enums', () {
      late ConfigEntry<num> number;
      late ConfigEntry<num?> optionalNumber;
      late ConfigEntry<Object?> dyn;
      late ConfigEntry<List<String>?> optList;
      late ConfigEntry<Map<String, int>?> optMap;
      late ConfigEntry<ThemeMode> customEnum;
      late ConfigEntry<List<Role>> customEnumList;
      late ConfigEntry<Map<String, Role>> customEnumMap;

      _buildInMemory((b) {
        number = b.define<num>('number', 1);
        optionalNumber = b.define<num?>('optionalNumber', null);
        dyn = b.define<Object?>('dyn', 'x');
        optList = b.define<List<String>?>(
          'optList',
          null,
          fromJson: (raw) => (raw as List).cast<String>(),
          toJson: (v) => v,
        );
        optMap = b.define<Map<String, int>?>(
          'optMap',
          null,
          fromJson: (raw) => (raw as Map).map((k, v) => MapEntry(k as String, v as int)),
          toJson: (v) => v,
        );
        customEnum = b.define<ThemeMode>(
          'customEnum',
          ThemeMode.system,
          fromJson: (raw) => ThemeMode.values[raw as int],
          toJson: (v) => v.index,
        );
        customEnumList = b.defineList<Role>(
          'customEnumList',
          const [Role.guest],
          itemFromJson: (raw) => Role.values[raw as int],
          itemToJson: (r) => r.index,
        );
        customEnumMap = b.defineMap<String, Role>(
          'customEnumMap',
          const {'root': Role.admin},
          valueFromJson: (raw) => Role.values[raw as int],
          valueToJson: (r) => r.index,
        );
      });

      expect(number.value, equals(1));
      number.value = 2.5;
      expect(number.value, equals(2.5));

      expect(optionalNumber.value, isNull);
      optionalNumber.value = 3;
      expect(optionalNumber.value, equals(3));

      expect(dyn.value, equals('x'));
      dyn.value = 42;
      expect(dyn.value, equals(42));

      expect(optList.value, isNull);
      optList.value = ['x', 'y'];
      expect(optList.value, equals(['x', 'y']));

      expect(optMap.value, isNull);
      optMap.value = {'a': 1};
      expect(optMap.value, equals({'a': 1}));

      expect(customEnum.value, equals(ThemeMode.system));
      customEnum.value = ThemeMode.dark;
      expect(customEnum.value, equals(ThemeMode.dark));

      customEnumList.value = const [Role.admin, Role.user];
      expect(customEnumList.value, equals(const [Role.admin, Role.user]));

      customEnumMap.value = const {'u': Role.user};
      expect(customEnumMap.value, equals(const {'u': Role.user}));
    });
  });

  group('defineList() type guards', () {
    test('requires itemFromJson and itemToJson together', () {
      expect(
        () => _buildInMemory(
          (b) => b.defineList<Point>('pts', const [], itemFromJson: Point.fromJson),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineList<Point>('pts', const [], itemToJson: (p) => p.toJson()),
        ),
        throwsArgumentError,
      );
    });

    test('validates enumValues rules', () {
      expect(
        () => _buildInMemory((b) => b.defineList<Role>('roles', const [])),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineList<String>('tags', const [], enumValues: const ['a']),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineList<Role>(
            'roles',
            const [],
            enumValues: Role.values,
            itemFromJson: (v) => Role.values.byName(v as String),
            itemToJson: (r) => r.name,
          ),
        ),
        throwsArgumentError,
      );
    });

    test('rejects strict nested typed collections and custom items without converters', () {
      expect(
        () => _buildInMemory((b) => b.defineList<List<int>>('nestedList', const [])),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineList<Map<String, int>>('nestedMap', const [])),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineList<Point>('points', const [])),
        throwsArgumentError,
      );
    });
  });

  group('defineMap() type guards', () {
    test('rejects unsupported key types', () {
      expect(
        () => _buildInMemory((b) => b.defineMap<bool, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<Point, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<String?, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<int?, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<double?, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<num?, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineMap<ThemeMode?, String>('m', const {}, enumKeys: ThemeMode.values),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<Object, String>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<dynamic, String>('m', const {})),
        throwsArgumentError,
      );
    });

    test('validates enumKeys, enumValues, and value converter pairs', () {
      expect(
        () => _buildInMemory((b) => b.defineMap<ThemeMode, int>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineMap<String, int>('m', const {}, enumKeys: const ['a']),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<String, Role>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineMap<String, int>('m', const {}, enumValues: const [1]),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineMap<String, Role>(
            'm',
            const {},
            enumValues: Role.values,
            valueFromJson: (v) => Role.values.byName(v as String),
            valueToJson: (r) => r.name,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineMap<String, Point>('m', const {}, valueFromJson: Point.fromJson),
        ),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory(
          (b) => b.defineMap<String, Point>('m', const {}, valueToJson: (p) => p.toJson()),
        ),
        throwsArgumentError,
      );
    });

    test('rejects strict nested typed values and custom values without converters', () {
      expect(
        () => _buildInMemory((b) => b.defineMap<String, List<String>>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<String, Map<String, int>>('m', const {})),
        throwsArgumentError,
      );
      expect(
        () => _buildInMemory((b) => b.defineMap<String, Point>('m', const {})),
        throwsArgumentError,
      );
    });
  });

  group('JSON default value validation & failed init cleanup', () {
    for (final saveDefaults in [false, true]) {
      test(
        'rejects non-finite doubles and non-JSON values in defaults (saveDefaults=$saveDefaults)',
        () {
          expect(
            () =>
                _buildInMemory((b) => b.define('bad', double.nan), saveDefaultValues: saveDefaults),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.define('bad', double.infinity),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.define('bad', double.negativeInfinity),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.define<Point>(
                'bad',
                const Point(0, 0),
                fromJson: Point.fromJson,
                toJson: (_) => DateTime(2025),
              ),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.defineList<double>('badList', [1.0, double.nan]),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.defineList<Point>(
                'badPointList',
                const [Point(0, 0)],
                itemFromJson: Point.fromJson,
                itemToJson: (_) => DateTime(2025),
              ),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.defineMap<String, double>('badMap', {'a': double.infinity}),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
          expect(
            () => _buildInMemory(
              (b) => b.defineMap<String, Point>(
                'badPointMap',
                const {'p': Point(0, 0)},
                valueFromJson: Point.fromJson,
                valueToJson: (_) => DateTime(2025),
              ),
              saveDefaultValues: saveDefaults,
            ),
            throwsArgumentError,
          );
        },
      );
    }

    test(
      'cleans up without leaving files or leaked timers when create() throws on initialize',
      () async {
        final dir = createTempDir();
        final file = tempFile(dir);

        await expectLater(
          () => TypedConfig.initialize(
            configFile: file,
            saveDefaultValues: true,
            debounceDuration: const Duration(milliseconds: 20),
            create: (b) => _DynamicSchema(b, (builder) {
              builder.define('ok', 'hello');
              throw StateError('boom during schema construction');
            }),
          ),
          throwsA(isA<StateError>()),
        );

        // Wait past debounceDuration to verify no leaked timer persists the file.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(file.existsSync(), isFalse);
      },
    );

    test('disposes engine cleanly when create() throws on inMemory', () {
      ConfigEntry<String>? leakedEntry;

      expect(
        () => TypedConfig.inMemory(
          create: (b) => _DynamicSchema(b, (builder) {
            leakedEntry = builder.define('ok', 'hello');
            throw StateError('boom during inMemory schema construction');
          }),
        ),
        throwsStateError,
      );

      expect(leakedEntry, isNotNull);
      expect(() => leakedEntry!.value = 'afterFailure', throwsStateError);
    });
  });
}
