import 'package:typed_config/typed_config.dart';

enum ThemeMode { system, light, dark }

enum Role { guest, user, admin }

final class Point {
  final int x;
  final int y;

  const Point(this.x, this.y);

  factory Point.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw FormatException('Expected Point JSON object, got ${json.runtimeType}');
    }
    final x = json['x'];
    final y = json['y'];
    if (x is! int || y is! int) {
      throw const FormatException('Point requires integer x and y coordinates');
    }
    return Point(x, y);
  }

  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  @override
  bool operator ==(Object other) => other is Point && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Point($x, $y)';
}

final class EqualizerGroup extends ConfigGroup {
  final ConfigEntry<double> bass;
  final ConfigEntry<double> treble;

  EqualizerGroup(super.builder)
      : bass = builder.define('bass', 0.0),
        treble = builder.define('treble', 0.0);
}

final class AudioGroup extends ConfigGroup {
  final ConfigEntry<double> volume;
  final ConfigEntry<bool> muted;
  final EqualizerGroup equalizer;

  AudioGroup(super.builder)
      : volume = builder.define('volume', 0.75),
        muted = builder.define('muted', false),
        equalizer = builder.group('equalizer', EqualizerGroup.new);
}

final class BasicConfig extends TypedConfig {
  final ConfigEntry<String> username;
  final ConfigEntry<int> retries;
  final ConfigEntry<double> scale;
  final ConfigEntry<bool> enabled;

  final ConfigEntry<String?> nickname;
  final ConfigEntry<double?> optionalScale;

  final ConfigEntry<ThemeMode> theme;
  final ConfigEntry<ThemeMode?> optionalTheme;

  final ConfigEntry<Point> origin;
  final ConfigEntry<Point?> optionalOrigin;

  final AudioGroup audio;

  BasicConfig(super.builder)
      : username = builder.define('username', 'guest'),
        retries = builder.define('retries', 3),
        scale = builder.define('scale', 1.0),
        enabled = builder.define('enabled', true),
        nickname = builder.define<String?>('nickname', 'anon'),
        optionalScale = builder.define<double?>('optionalScale', 2.5),
        theme = builder.defineEnum('theme', ThemeMode.system, values: ThemeMode.values),
        optionalTheme = builder.defineEnum<ThemeMode?>(
          'optionalTheme',
          ThemeMode.light,
          values: ThemeMode.values,
        ),
        origin = builder.define<Point>(
          'origin',
          const Point(0, 0),
          fromJson: Point.fromJson,
          toJson: (p) => p.toJson(),
        ),
        optionalOrigin = builder.define<Point?>(
          'optionalOrigin',
          const Point(1, 2),
          fromJson: Point.fromJson,
          toJson: (p) => p?.toJson(),
        ),
        audio = builder.group('audio', AudioGroup.new);
}

final class CollectionConfig extends TypedConfig {
  // Lists
  final ConfigEntry<List<String>> tags;
  final ConfigEntry<List<double>> weights;
  final ConfigEntry<List<double?>> nullableWeights;
  final ConfigEntry<List<String?>> nullableTags;
  final ConfigEntry<List<Role>> roles;
  final ConfigEntry<List<Role?>> nullableRoles;
  final ConfigEntry<List<Point>> points;
  final ConfigEntry<List<Point?>> nullablePoints;
  final ConfigEntry<List<List<dynamic>>> rawMatrix;
  final ConfigEntry<List<Map<String, dynamic>>> rawRecords;

  // Maps
  final ConfigEntry<Map<String, String>> labels;
  final ConfigEntry<Map<String, double>> scores;
  final ConfigEntry<Map<String, double?>> nullableScores;
  final ConfigEntry<Map<String, String?>> nullableLabels;
  final ConfigEntry<Map<int, String>> intKeys;
  final ConfigEntry<Map<double, String>> doubleKeys;
  final ConfigEntry<Map<num, String>> numKeys;
  final ConfigEntry<Map<ThemeMode, double>> themeBrightness;
  final ConfigEntry<Map<Role, ThemeMode>> roleThemes;
  final ConfigEntry<Map<Role, ThemeMode?>> roleOptionalThemes;
  final ConfigEntry<Map<String, Point>> landmarks;
  final ConfigEntry<Map<String, Point?>> nullableLandmarks;
  final ConfigEntry<Map<String, List<dynamic>>> rawLists;
  final ConfigEntry<Map<String, Map<String, dynamic>>> rawPayloads;

  CollectionConfig(super.builder)
      : tags = builder.defineList<String>('tags', ['alpha', 'beta']),
        weights = builder.defineList<double>('weights', [1.0, 2.5]),
        nullableWeights = builder.defineList<double?>('nullableWeights', [1.0, null]),
        nullableTags = builder.defineList<String?>('nullableTags', ['a', null]),
        roles = builder.defineList<Role>('roles', [Role.user], enumValues: Role.values),
        nullableRoles = builder.defineList<Role?>(
          'nullableRoles',
          [Role.guest, null],
          enumValues: Role.values,
        ),
        points = builder.defineList<Point>(
          'points',
          const [Point(1, 2)],
          itemFromJson: Point.fromJson,
          itemToJson: (p) => p.toJson(),
        ),
        nullablePoints = builder.defineList<Point?>(
          'nullablePoints',
          const [Point(1, 2), null],
          itemFromJson: Point.fromJson,
          itemToJson: (p) => p!.toJson(),
        ),
        rawMatrix = builder.defineList<List<dynamic>>(
          'rawMatrix',
          [
            [1, 2],
          ],
        ),
        rawRecords = builder.defineList<Map<String, dynamic>>(
          'rawRecords',
          [
            {
              'id': 1,
              'nested': <String, dynamic>{'flag': true},
            },
          ],
        ),
        labels = builder.defineMap<String, String>('labels', {'env': 'prod'}),
        scores = builder.defineMap<String, double>('scores', {'a': 1.5}),
        nullableScores = builder.defineMap<String, double?>(
          'nullableScores',
          {'a': 1.5, 'b': null},
        ),
        nullableLabels = builder.defineMap<String, String?>(
          'nullableLabels',
          {'present': 'yes', 'empty': null},
        ),
        intKeys = builder.defineMap<int, String>('intKeys', {1: 'one', 2: 'two'}),
        doubleKeys = builder.defineMap<double, String>('doubleKeys', {1.5: 'half'}),
        numKeys = builder.defineMap<num, String>('numKeys', {1: 'int', 2.5: 'double'}),
        themeBrightness = builder.defineMap<ThemeMode, double>(
          'themeBrightness',
          {ThemeMode.dark: 0.2, ThemeMode.light: 0.9},
          enumKeys: ThemeMode.values,
        ),
        roleThemes = builder.defineMap<Role, ThemeMode>(
          'roleThemes',
          {Role.admin: ThemeMode.dark},
          enumKeys: Role.values,
          enumValues: ThemeMode.values,
        ),
        roleOptionalThemes = builder.defineMap<Role, ThemeMode?>(
          'roleOptionalThemes',
          {Role.guest: null, Role.admin: ThemeMode.dark},
          enumKeys: Role.values,
          enumValues: ThemeMode.values,
        ),
        landmarks = builder.defineMap<String, Point>(
          'landmarks',
          const {'home': Point(10, 20)},
          valueFromJson: Point.fromJson,
          valueToJson: (p) => p.toJson(),
        ),
        nullableLandmarks = builder.defineMap<String, Point?>(
          'nullableLandmarks',
          const {'home': Point(10, 20), 'unknown': null},
          valueFromJson: Point.fromJson,
          valueToJson: (p) => p!.toJson(),
        ),
        rawLists = builder.defineMap<String, List<dynamic>>(
          'rawLists',
          {
            'nums': [1, 2],
          },
        ),
        rawPayloads = builder.defineMap<String, Map<String, dynamic>>(
          'rawPayloads',
          {
            'meta': {
              'items': [1, 2],
            },
          },
        );
}
