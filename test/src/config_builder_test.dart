import 'package:test/test.dart';
import 'package:typed_config/src/config_builder.dart';
import 'package:typed_config/src/config_engine.dart';
import 'package:typed_config/src/typed_config.dart';

enum TestTheme { system, light, dark }

class Coordinate {
  final int x;
  final int y;

  const Coordinate(this.x, this.y);

  factory Coordinate.fromJson(dynamic json) {
    if (json is Map) {
      return Coordinate((json['x'] as num?)?.toInt() ?? 0, (json['y'] as num?)?.toInt() ?? 0);
    }
    throw const FormatException('Invalid coordinate map');
  }

  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Coordinate && runtimeType == other.runtimeType && x == other.x && y == other.y;

  @override
  int get hashCode => x.hashCode ^ y.hashCode;
}

final class NestedSubConfig extends ConfigGroup {
  final ConfigEntry<bool> flag;
  NestedSubConfig(super.builder) : flag = builder.define('flag', true);
}

final class RootTestConfig extends TypedConfig {
  final NestedSubConfig nested;
  RootTestConfig(super.builder) : nested = builder.group('sub', NestedSubConfig.new);
}

void main() {
  group('ConfigBuilder', () {
    late ConfigEngine engine;
    late ConfigBuilder builder;

    setUp(() {
      engine = ConfigEngine(inMemoryCache: {});
      builder = ConfigBuilder(engine: engine, prefixPath: const []);
    });

    group('define', () {
      test('defines entries wired to engine with prefixPath', () {
        final strEntry = builder.define('appName', 'MyApp');
        final intEntry = builder.define('maxCount', 10);
        final boolEntry = builder.define('enabled', false);

        expect(strEntry.value, equals('MyApp'));
        expect(intEntry.value, equals(10));
        expect(boolEntry.value, equals(false));

        strEntry.value = 'NewApp';
        intEntry.value = 42;
        boolEntry.value = true;

        expect(strEntry.value, equals('NewApp'));
        expect(intEntry.value, equals(42));
        expect(boolEntry.value, equals(true));
        expect(engine.read(['appName']), equals('NewApp'));
      });

      test('supports nullable scalar types (String?, int?, bool?, num?, double?)', () {
        final strEntry = builder.define<String?>('str', null);
        final intEntry = builder.define<int?>('intVal', null);
        final boolEntry = builder.define<bool?>('boolVal', null);
        final numEntry = builder.define<num?>('numVal', null);
        final doubleEntry = builder.define<double?>('doubleVal', null);

        expect(strEntry.value, isNull);
        expect(intEntry.value, isNull);
        expect(boolEntry.value, isNull);
        expect(numEntry.value, isNull);
        expect(doubleEntry.value, isNull);

        strEntry.value = 'hello';
        intEntry.value = 42;
        boolEntry.value = true;
        numEntry.value = 3.14;
        doubleEntry.value = 2.5;

        expect(strEntry.value, equals('hello'));
        expect(intEntry.value, equals(42));
        expect(boolEntry.value, equals(true));
        expect(numEntry.value, equals(3.14));
        expect(doubleEntry.value, equals(2.5));

        strEntry.value = null;
        intEntry.value = null;
        boolEntry.value = null;
        numEntry.value = null;
        doubleEntry.value = null;

        expect(strEntry.value, isNull);
        expect(intEntry.value, isNull);
        expect(boolEntry.value, isNull);
        expect(numEntry.value, isNull);
        expect(doubleEntry.value, isNull);
      });

      test('automatically coerces int to double? when stored value is an integer', () {
        final doubleEntry = builder.define<double?>('doubleVal', null);
        engine.write(['doubleVal'], 10); // int from JSON
        expect(doubleEntry.value, equals(10.0));
      });

      test('falls back to defaultValue when stored value is null for non-nullable entry', () {
        final nonNullEntry = builder.define<String>('appName', 'DefaultApp');
        engine.write(['appName'], null);
        expect(nonNullEntry.value, equals('DefaultApp'));

        final nonNullDouble = builder.define<double>('scale', 1.0);
        engine.write(['scale'], null);
        expect(nonNullDouble.value, equals(1.0));
      });

      test('supports nullable custom objects with fromJson and toJson', () {
        final coordEntry = builder.define<Coordinate?>(
          'coord',
          null,
          fromJson: Coordinate.fromJson,
          toJson: (c) => c?.toJson(),
        );

        expect(coordEntry.value, isNull);

        coordEntry.value = const Coordinate(5, 10);
        expect(coordEntry.value, equals(const Coordinate(5, 10)));
        expect(engine.read(['coord']), equals({'x': 5, 'y': 10}));

        coordEntry.value = null;
        expect(coordEntry.value, isNull);
        expect(engine.read(['coord']), isNull);
      });
    });

    group('defineEnum', () {
      test('serializes enum to string name and deserializes correctly', () {
        final themeEntry = builder.defineEnum('theme', TestTheme.system, values: TestTheme.values);

        expect(themeEntry.value, equals(TestTheme.system));

        themeEntry.value = TestTheme.dark;
        expect(engine.read(['theme']), equals('dark'));
        expect(themeEntry.value, equals(TestTheme.dark));
      });

      test('falls back to defaultValue when stored string is unrecognized', () {
        final themeEntry = builder.defineEnum('theme', TestTheme.system, values: TestTheme.values);

        engine.write(['theme'], 'non_existent_mode');
        expect(themeEntry.value, equals(TestTheme.system));
      });

      test('supports nullable enums', () {
        final nullableTheme = builder.defineEnum<TestTheme?>(
          'theme',
          null,
          values: TestTheme.values,
        );

        expect(nullableTheme.value, isNull);

        nullableTheme.value = TestTheme.light;
        expect(nullableTheme.value, equals(TestTheme.light));
        expect(engine.read(['theme']), equals('light'));
      });

      test('supports nullable enum with non-null defaultValue and reset', () {
        final theme = builder.defineEnum<TestTheme?>(
          'theme',
          TestTheme.system,
          values: TestTheme.values,
        );

        expect(theme.value, equals(TestTheme.system));
        expect(theme.isDefault, isTrue);

        theme.value = null;
        expect(theme.value, isNull);
        expect(theme.isDefault, isFalse);
        expect(engine.read(['theme']), isNull);

        theme.reset();
        expect(theme.value, equals(TestTheme.system));
        expect(theme.isDefault, isTrue);
      });

      test('falls back to defaultValue when stored value is null for non-nullable enum', () {
        final nonNullEnum = builder.defineEnum<TestTheme>(
          'theme',
          TestTheme.system,
          values: TestTheme.values,
        );
        engine.write(['theme'], null);
        expect(nonNullEnum.value, equals(TestTheme.system));
      });
    });

    group('defineList', () {
      test('handles lists of String and int', () {
        final tags = builder.defineList<String>('tags', ['initial']);
        expect(tags.value, equals(['initial']));

        tags.value = ['dart', 'flutter'];
        expect(tags.value, equals(['dart', 'flutter']));
        expect(engine.read(['tags']), equals(['dart', 'flutter']));
      });

      test('returns unmodifiable list that prevents in-place mutation', () {
        final tags = builder.defineList<String>('tags', ['initial']);

        // Default value is unmodifiable
        expect(() => tags.value.add('fail'), throwsUnsupportedError);

        // Value loaded from storage is also unmodifiable
        tags.value = ['dart', 'flutter'];
        expect(() => tags.value.add('fail'), throwsUnsupportedError);
        expect(() => tags.value.removeAt(0), throwsUnsupportedError);
      });

      test('automatically coerces List<double> elements from int/num', () {
        final listEntry = builder.defineList<double>('numbers', [0.0]);

        // Simulating JSON decode of `[1, 2.5, 3]`
        engine.write(['numbers'], [1, 2.5, 3]);

        expect(listEntry.value, equals([1.0, 2.5, 3.0]));
      });

      test('supports nullable elements in List<String?> and List<int?>', () {
        final listEntry = builder.defineList<String?>('items', [null, 'a']);
        expect(listEntry.value, equals([null, 'a']));

        engine.write(['items'], ['x', null, 'y']);
        expect(listEntry.value, equals(['x', null, 'y']));
      });

      test('supports List<double?> coercing int elements while preserving nulls', () {
        final listEntry = builder.defineList<double?>('numbers', [null, 0.0]);

        // Simulating JSON decode of `[1, null, 2.5]`
        engine.write(['numbers'], [1, null, 2.5]);

        expect(listEntry.value, equals([1.0, null, 2.5]));
      });

      test('supports List<Coordinate?> with itemFromJson and itemToJson without throwing on null',
          () {
        final coords = builder.defineList<Coordinate?>(
          'points',
          const [null],
          itemFromJson: (j) => j == null ? null : Coordinate.fromJson(j),
          itemToJson: (c) => c?.toJson(),
        );

        expect(coords.value, equals([null]));

        coords.value = [const Coordinate(1, 2), null];
        expect(
          engine.read(['points']),
          equals([
            {'x': 1, 'y': 2},
            null,
          ]),
        );
        expect(coords.value, equals([const Coordinate(1, 2), null]));
      });

      test('handles custom object lists with itemFromJson and itemToJson', () {
        final coords = builder.defineList<Coordinate>(
          'points',
          const [],
          itemFromJson: Coordinate.fromJson,
          itemToJson: (c) => c.toJson(),
        );

        coords.value = [const Coordinate(1, 2), const Coordinate(3, 4)];
        expect(
          engine.read(['points']),
          equals([
            {'x': 1, 'y': 2},
            {'x': 3, 'y': 4},
          ]),
        );
        expect(coords.value, equals([const Coordinate(1, 2), const Coordinate(3, 4)]));
      });

      test('handles enum elements with enumValues', () {
        final themes = builder.defineList<TestTheme>(
          'themes',
          [TestTheme.system],
          enumValues: TestTheme.values,
        );

        expect(themes.value, equals([TestTheme.system]));

        themes.value = [TestTheme.dark, TestTheme.light];
        expect(
          engine.read(['themes']),
          equals(['dark', 'light']),
        );

        // Simulating reading strings from disk including an unknown enum string
        engine.write(['themes'], ['light', 'unknown_enum', 'dark']);
        expect(themes.value, equals([TestTheme.light, TestTheme.dark]));
      });

      test('supports List<TestTheme?> with enumValues preserving null elements', () {
        final themes = builder.defineList<TestTheme?>(
          'themes',
          [null, TestTheme.system],
          enumValues: TestTheme.values,
        );

        expect(themes.value, equals([null, TestTheme.system]));

        themes.value = [TestTheme.dark, null];
        expect(engine.read(['themes']), equals(['dark', null]));

        engine.write(['themes'], [null, 'light']);
        expect(themes.value, equals([null, TestTheme.light]));
      });

      test(
          'throws ArgumentError when enum is used in defineList without enumValues or itemFromJson',
          () {
        expect(
          () => builder.defineList<TestTheme>(
            'themes',
            [TestTheme.system],
          ),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('enumValues must be provided'),
            ),
          ),
        );
      });

      test('falls back to defaultValue when stored value is not a list', () {
        final tags = builder.defineList<String>('tags', ['default']);
        engine.write(['tags'], 'not_a_list');
        expect(tags.value, equals(['default']));
      });
    });

    group('defineMap', () {
      test('handles String keys and values', () {
        final shortcuts = builder.defineMap<String, String>(
          'shortcuts',
          {'save': 'Ctrl+S'},
        );

        expect(shortcuts.value, equals({'save': 'Ctrl+S'}));

        shortcuts.value = {'save': 'Ctrl+Shift+S', 'quit': 'Ctrl+Q'};
        expect(shortcuts.value, equals({'save': 'Ctrl+Shift+S', 'quit': 'Ctrl+Q'}));
        expect(
          engine.read(['shortcuts']),
          equals({'save': 'Ctrl+Shift+S', 'quit': 'Ctrl+Q'}),
        );
      });

      test('returns unmodifiable map that prevents in-place mutation', () {
        final shortcuts = builder.defineMap<String, String>(
          'shortcuts',
          {'save': 'Ctrl+S'},
        );

        // Default value is unmodifiable
        expect(() => shortcuts.value['new'] = 'val', throwsUnsupportedError);
        expect(() => shortcuts.value.remove('save'), throwsUnsupportedError);

        // Value loaded from storage is also unmodifiable
        shortcuts.value = {'save': 'Ctrl+S', 'quit': 'Ctrl+Q'};
        expect(() => shortcuts.value['new'] = 'val', throwsUnsupportedError);
        expect(() => shortcuts.value.remove('save'), throwsUnsupportedError);
      });

      test('handles int keys automatically', () {
        final statusCodes = builder.defineMap<int, String>(
          'status',
          {200: 'OK'},
        );

        expect(statusCodes.value, equals({200: 'OK'}));

        // Simulating JSON where keys on disk are strings
        engine.write(['status'], {'404': 'Not Found', '500': 'Error'});
        expect(statusCodes.value, equals({404: 'Not Found', 500: 'Error'}));

        statusCodes.value = {201: 'Created'};
        expect(engine.read(['status']), equals({'201': 'Created'}));
      });

      test('handles double keys and coerces double values', () {
        final speeds = builder.defineMap<double, double>(
          'speeds',
          {1.0: 1.0},
        );

        // Simulating JSON with numeric strings as keys and int/num as values
        engine.write(['speeds'], {'1.5': 2, '2.0': 2.5});
        expect(speeds.value, equals({1.5: 2.0, 2.0: 2.5}));
      });

      test('handles enum keys with enumKeys', () {
        final themeScales = builder.defineMap<TestTheme, double>(
          'themeScales',
          {TestTheme.system: 1.0},
          enumKeys: TestTheme.values,
        );

        expect(themeScales.value, equals({TestTheme.system: 1.0}));

        themeScales.value = {TestTheme.light: 1.1, TestTheme.dark: 0.9};
        expect(
          engine.read(['themeScales']),
          equals({'light': 1.1, 'dark': 0.9}),
        );

        // Simulating reading from disk
        engine.write(['themeScales'], {'system': 1.2});
        expect(themeScales.value, equals({TestTheme.system: 1.2}));
      });

      test('handles enum values with enumValues', () {
        final userThemes = builder.defineMap<String, TestTheme>(
          'userThemes',
          {'alice': TestTheme.system},
          enumValues: TestTheme.values,
        );

        expect(userThemes.value, equals({'alice': TestTheme.system}));

        userThemes.value = {'alice': TestTheme.dark, 'bob': TestTheme.light};
        expect(
          engine.read(['userThemes']),
          equals({'alice': 'dark', 'bob': 'light'}),
        );

        // Simulating reading string from disk
        engine.write(['userThemes'], {'alice': 'light'});
        expect(userThemes.value, equals({'alice': TestTheme.light}));
      });

      test('handles nullable values and preserves null entries', () {
        final avatars = builder.defineMap<String, String?>(
          'avatars',
          {'alice': null, 'bob': 'bob.png'},
        );

        expect(avatars.value, equals({'alice': null, 'bob': 'bob.png'}));

        engine.write(['avatars'], {'alice': null, 'bob': 'new_bob.png'});
        expect(avatars.value, equals({'alice': null, 'bob': 'new_bob.png'}));
      });

      test('handles Map with double? values coercing int while preserving nulls', () {
        final map = builder.defineMap<String, double?>(
          'scores',
          {'alice': null, 'bob': 1.0},
        );

        expect(map.value, equals({'alice': null, 'bob': 1.0}));

        engine.write(['scores'], {'alice': null, 'bob': 2, 'charlie': 3.5});
        expect(map.value, equals({'alice': null, 'bob': 2.0, 'charlie': 3.5}));
      });

      test('handles Map with nullable enum values preserving nulls', () {
        final userThemes = builder.defineMap<String, TestTheme?>(
          'userThemes',
          {'alice': null, 'bob': TestTheme.system},
          enumValues: TestTheme.values,
        );

        expect(userThemes.value, equals({'alice': null, 'bob': TestTheme.system}));

        userThemes.value = {'alice': null, 'bob': TestTheme.dark};
        expect(
          engine.read(['userThemes']),
          equals({'alice': null, 'bob': 'dark'}),
        );

        engine.write(['userThemes'], {'alice': 'light', 'bob': null});
        expect(userThemes.value, equals({'alice': TestTheme.light, 'bob': null}));
      });

      test('handles Map with nullable custom object values preserving nulls', () {
        final coords = builder.defineMap<String, Coordinate?>(
          'positions',
          {'origin': null, 'target': const Coordinate(0, 0)},
          valueFromJson: Coordinate.fromJson,
          valueToJson: (c) => c?.toJson(),
        );

        expect(coords.value, equals({'origin': null, 'target': const Coordinate(0, 0)}));

        coords.value = {'origin': null, 'target': const Coordinate(10, 20)};
        expect(
          engine.read(['positions']),
          equals({
            'origin': null,
            'target': {'x': 10, 'y': 20},
          }),
        );
        expect(coords.value, equals({'origin': null, 'target': const Coordinate(10, 20)}));
      });

      test('drops null values when map value type is non-nullable', () {
        final counts = builder.defineMap<String, int>(
          'counts',
          {'default': 1},
        );

        engine.write(['counts'], {'a': null, 'b': 42});
        expect(counts.value, equals({'b': 42}));
      });

      test('handles custom object values with valueFromJson and valueToJson', () {
        final coords = builder.defineMap<String, Coordinate>(
          'positions',
          {'origin': const Coordinate(0, 0)},
          valueFromJson: Coordinate.fromJson,
          valueToJson: (c) => c.toJson(),
        );

        expect(coords.value, equals({'origin': const Coordinate(0, 0)}));

        coords.value = {'target': const Coordinate(10, 20)};
        expect(
          engine.read(['positions']),
          equals({
            'target': {'x': 10, 'y': 20},
          }),
        );
        expect(coords.value, equals({'target': const Coordinate(10, 20)}));
      });

      test('falls back to defaultValue when stored value is not a map', () {
        final shortcuts = builder.defineMap<String, String>(
          'shortcuts',
          {'save': 'Ctrl+S'},
        );

        engine.write(['shortcuts'], 'not_a_map');
        expect(shortcuts.value, equals({'save': 'Ctrl+S'}));
      });

      test('throws ArgumentError when enum is used as key without enumKeys', () {
        expect(
          () => builder.defineMap<TestTheme, String>(
            'themeSettings',
            {},
          ),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('enumKeys must be provided'),
            ),
          ),
        );
      });

      test('throws ArgumentError when enum is used as value without enumValues or valueFromJson',
          () {
        expect(
          () => builder.defineMap<String, TestTheme>(
            'themeSettings',
            {},
          ),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('enumValues must be provided'),
            ),
          ),
        );
      });

      test('throws ArgumentError when unsupported key type is used', () {
        expect(
          () => builder.defineMap<Coordinate, String>(
            'invalid',
            {},
          ),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('only support String, int, double, num, or Enum'),
            ),
          ),
        );
      });
    });

    group('group', () {
      test('prepends namespace to child entries', () {
        final rootConfig = RootTestConfig(builder);

        expect(rootConfig.nested.flag.keyPath, equals(['sub', 'flag']));
        expect(rootConfig.nested.flag.value, isTrue);

        rootConfig.nested.flag.value = false;
        expect(engine.read(['sub', 'flag']), equals(false));
      });
    });
  });
}
