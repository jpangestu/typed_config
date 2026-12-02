import 'dart:async';

import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

import 'helpers/test_helpers.dart';
import 'helpers/test_schemas.dart';

void main() {
  group('ConfigEntry.changes', () {
    test('does not emit initial value and emits only distinct updates', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final events = <String>[];
      trackSub(config.username.changes.listen(events.add));

      await pumpEventQueue();
      expect(events, isEmpty);

      config.username.value = 'guest'; // same as default
      await pumpEventQueue();
      expect(events, isEmpty);

      config.username.value = 'alice';
      await pumpEventQueue();

      config.username.value = 'alice'; // duplicate
      await pumpEventQueue();

      config.username.value = 'bob';
      await pumpEventQueue();

      expect(events, equals(['alice', 'bob']));
    });

    test('coalesces rapid synchronous writes within the same turn to the latest value', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final events = <String>[];
      trackSub(config.username.changes.listen(events.add));

      config.username.value = 'v1';
      config.username.value = 'v2';
      config.username.value = 'v3';

      await pumpEventQueue();
      expect(events, equals(['v3']));

      // Round-tripping back to the current value within the same turn suppresses emission.
      config.username.value = 'transient';
      config.username.value = 'v3';
      await pumpEventQueue();
      expect(events, equals(['v3']));
    });

    test('suppresses deep-equal collection rewrites and emits on actual change', () async {
      final config = trackConfig(TypedConfig.inMemory(create: CollectionConfig.new));

      final listEvents = <List<String>>[];
      final mapEvents = <Map<String, String>>[];
      trackSub(config.tags.changes.listen(listEvents.add));
      trackSub(config.labels.changes.listen(mapEvents.add));

      config.tags.value = ['alpha', 'beta']; // equals default
      await pumpEventQueue();
      config.tags.value = ['alpha', 'gamma'];
      await pumpEventQueue();
      config.tags.value = ['alpha', 'gamma']; // equals current
      await pumpEventQueue();

      config.labels.value = {'env': 'prod'}; // equals default
      await pumpEventQueue();
      config.labels.value = {'env': 'staging'};
      await pumpEventQueue();
      config.labels.value = {'env': 'staging'}; // equals current
      await pumpEventQueue();

      expect(
          listEvents,
          equals([
            ['alpha', 'gamma']
          ]));
      expect(
          mapEvents,
          equals([
            {'env': 'staging'}
          ]));
    });

    test('supports multiple independent broadcast listeners and partial cancellation', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final sub1Events = <int>[];
      final sub2Events = <int>[];

      final sub1 = trackSub(config.retries.changes.listen(sub1Events.add));
      config.retries.value = 5;
      await pumpEventQueue();

      // Late listener starts observing from current value (5), without replaying 5.
      trackSub(config.retries.changes.listen(sub2Events.add));
      await pumpEventQueue();
      expect(sub2Events, isEmpty);

      config.retries.value = 10;
      await pumpEventQueue();
      expect(sub1Events, equals([5, 10]));
      expect(sub2Events, equals([10]));

      // Canceling sub1 must not affect sub2.
      await sub1.cancel();
      config.retries.value = 20;
      await pumpEventQueue();
      expect(sub1Events, equals([5, 10]));
      expect(sub2Events, equals([10, 20]));
    });

    test('does not emit to unrelated sibling or parent/child keys', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final usernameEvents = <String>[];
      final mutedEvents = <bool>[];
      final trebleEvents = <double>[];

      trackSub(config.username.changes.listen(usernameEvents.add));
      trackSub(config.audio.muted.changes.listen(mutedEvents.add));
      trackSub(config.audio.equalizer.treble.changes.listen(trebleEvents.add));

      config.audio.volume.value = 0.25;
      config.audio.equalizer.bass.value = 4.0;

      await pumpEventQueue();
      expect(usernameEvents, isEmpty);
      expect(mutedEvents, isEmpty);
      expect(trebleEvents, isEmpty);
    });

    for (final saveDefaults in [false, true]) {
      test(
        'emits default value on entry.reset(), group.resetAll(), and config.resetAll() '
        '(saveDefaults=$saveDefaults)',
        () async {
          final config = trackConfig(
            TypedConfig.inMemory(
              create: BasicConfig.new,
              saveDefaultValue: saveDefaults,
            ),
          );

          config.username.value = 'alice';
          config.retries.value = 9;
          config.audio.volume.value = 0.2;
          config.audio.equalizer.bass.value = 5.0;

          final usernameEvents = <String>[];
          final retriesEvents = <int>[];
          final volumeEvents = <double>[];
          final bassEvents = <double>[];
          final mutedEvents = <bool>[]; // remains default — should never fire

          trackSub(config.username.changes.listen(usernameEvents.add));
          trackSub(config.retries.changes.listen(retriesEvents.add));
          trackSub(config.audio.volume.changes.listen(volumeEvents.add));
          trackSub(config.audio.equalizer.bass.changes.listen(bassEvents.add));
          trackSub(config.audio.muted.changes.listen(mutedEvents.add));

          // 1. Individual entry.reset()
          config.retries.reset();
          await pumpEventQueue();
          expect(retriesEvents, equals([3]));
          expect(usernameEvents, isEmpty);

          // 2. Group resetAll()
          await config.audio.resetAll();
          await pumpEventQueue();

          expect(volumeEvents, equals([0.75]));
          expect(bassEvents, equals([0.0]));
          expect(usernameEvents, isEmpty);
          expect(mutedEvents, isEmpty);

          // 3. Config resetAll()
          await config.resetAll();
          await pumpEventQueue();

          expect(usernameEvents, equals(['guest']));
          expect(mutedEvents, isEmpty);
        },
      );
    }

    test('emits transitions to and from explicit null for nullable entries', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final events = <String?>[];
      trackSub(config.nickname.changes.listen(events.add));

      config.nickname.value = null;
      await pumpEventQueue();
      config.nickname.value = null; // duplicate null suppressed
      await pumpEventQueue();
      config.nickname.reset();
      await pumpEventQueue();
      config.nickname.value = 'custom';
      await pumpEventQueue();

      expect(events, equals([null, 'anon', 'custom']));
    });

    test('supports re-subscribing after all listeners cancel', () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final first = <String>[];
      final sub1 = config.username.changes.listen(first.add);
      config.username.value = 'a';
      await pumpEventQueue();
      await sub1.cancel();

      config.username.value = 'b';
      await pumpEventQueue();

      final second = <String>[];
      trackSub(config.username.changes.listen(second.add));
      await pumpEventQueue();
      expect(second, isEmpty); // does not replay 'b'

      config.username.value = 'c';
      await pumpEventQueue();
      expect(first, equals(['a']));
      expect(second, equals(['c']));
    });

    test('closes changes stream when config is disposed and completes late subscribers immediately',
        () async {
      final config = trackConfig(TypedConfig.inMemory(create: BasicConfig.new));

      final done = Completer<void>();
      trackSub(config.username.changes.listen((_) {}, onDone: done.complete));

      config.dispose();
      await done.future.timeout(const Duration(seconds: 1));

      final lateDone = Completer<void>();
      trackSub(config.username.changes.listen((_) {}, onDone: lateDone.complete));
      await lateDone.future.timeout(const Duration(seconds: 1));
    });
  });
}
