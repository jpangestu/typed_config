// Performance overview for `typed_config` using Zed's real-world schema (`zed_settings.dart`).
//
// Requires Dart 3.13+ (primary constructors in `zed_settings.dart`).
// Run JIT: `dart run benchmark/benchmark.dart`
// Run AOT: `dart compile exe benchmark/benchmark.dart -o bench.exe && ./bench.exe`

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:typed_config/typed_config.dart';

import 'zed_settings.dart';

Object? _sink;

const bool _isProductMode = bool.fromEnvironment('dart.vm.product');
const int _defaultRounds = 21;
const int _defaultWarmupMs = 200;
const int _defaultTargetRoundMs = 50;
const int _maxAutoIters = 1 << 28;

bool _assertsEnabled() {
  var enabled = false;
  assert(() {
    enabled = true;
    return true;
  }());
  return enabled;
}

@pragma('vm:never-inline')
void _keepSinkAlive() {
  if (Platform.environment.containsKey('__TYPED_CONFIG_BENCH_DUMP_SINK')) {
    print(_sink);
  }
}

final class _Scope {
  final _cleanups = <FutureOr<void> Function()>[];

  T track<T>(T resource, FutureOr<void> Function(T) dispose) {
    _cleanups.add(() => dispose(resource));
    return resource;
  }

  void defer(FutureOr<void> Function() fn) => _cleanups.add(fn);

  Future<void> dispose() async {
    for (var i = _cleanups.length - 1; i >= 0; i--) {
      final res = _cleanups[i]();
      if (res is Future) await res;
    }
    _cleanups.clear();
  }
}

// ====== Harness ==================================================================================

final class _BenchResult {
  final String name;
  final double medianNs;
  final double minNs;
  final double maxNs;
  final double iqrPct;
  final int iterations;
  final int rounds;

  const _BenchResult({
    required this.name,
    required this.medianNs,
    required this.minNs,
    required this.maxNs,
    required this.iqrPct,
    required this.iterations,
    required this.rounds,
  });
}

double _percentile(List<double> sorted, double p) {
  if (sorted.length == 1) return sorted.first;
  final idx = p * (sorted.length - 1);
  final lo = idx.floor();
  final hi = idx.ceil();
  return lo == hi ? sorted[lo] : sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - lo);
}

_BenchResult _summarize(
  String name,
  List<double> samplesNs, {
  required int iterations,
  required int rounds,
}) {
  final sorted = List<double>.of(samplesNs)..sort();
  final median = _percentile(sorted, 0.5);
  final q1 = _percentile(sorted, 0.25);
  final q3 = _percentile(sorted, 0.75);
  return _BenchResult(
    name: name,
    medianNs: median,
    minNs: sorted.first,
    maxNs: sorted.last,
    iqrPct: median > 0 ? ((q3 - q1) / median) * 100.0 : 0.0,
    iterations: iterations,
    rounds: rounds,
  );
}

int _nextProbeCount(int current, int ticks, int targetTicks) {
  if (ticks <= 0) return (current * 16).clamp(1, _maxAutoIters);
  final scaled = (current * ((targetTicks / 2) / ticks)).floor();
  final next = scaled > current ? scaled : current * 2;
  final capped = current * 16;
  return (next < capped ? next : capped).clamp(1, _maxAutoIters);
}

int _finalizeCalibration(List<double> ticksPerUnit, int targetTicks, int fallbackCount) {
  if (ticksPerUnit.isEmpty) return fallbackCount;
  // Use the median of the second half of warm probes to ignore early JIT tier-up and spikes.
  final tail = ticksPerUnit.sublist(ticksPerUnit.length ~/ 2)..sort();
  final medianTicksPerUnit = _percentile(tail, 0.5);
  if (medianTicksPerUnit <= 0) return fallbackCount;
  return (targetTicks / medianTicksPerUnit).round().clamp(1, _maxAutoIters);
}

int _calibrateSync(
  int Function(int count) runTimed,
  int freq, {
  required int warmupMs,
  required int targetRoundMs,
}) {
  final targetTicks = (freq * targetRoundMs / 1000).round().clamp(1, 1 << 50);
  final minProbeTicks = targetTicks > 4 ? targetTicks ~/ 4 : 1;
  final warmupSw = Stopwatch()..start();

  runTimed(1);

  var count = 1;
  final ticksPerUnit = <double>[];
  while (warmupSw.elapsedMilliseconds < warmupMs || ticksPerUnit.isEmpty) {
    final ticks = runTimed(count);
    if (ticks < minProbeTicks && count < _maxAutoIters) {
      count = _nextProbeCount(count, ticks, targetTicks);
      ticksPerUnit.clear();
    } else {
      ticksPerUnit.add(ticks / count);
    }
  }

  return _finalizeCalibration(ticksPerUnit, targetTicks, count);
}

Future<int> _calibrateAsync(
  Future<int> Function(int count) runTimed,
  int freq, {
  required int warmupMs,
  required int targetRoundMs,
}) async {
  final targetTicks = (freq * targetRoundMs / 1000).round().clamp(1, 1 << 50);
  final minProbeTicks = targetTicks > 4 ? targetTicks ~/ 4 : 1;
  final warmupSw = Stopwatch()..start();

  await runTimed(1);

  var count = 1;
  final ticksPerUnit = <double>[];
  while (warmupSw.elapsedMilliseconds < warmupMs || ticksPerUnit.isEmpty) {
    final ticks = await runTimed(count);
    if (ticks < minProbeTicks && count < _maxAutoIters) {
      count = _nextProbeCount(count, ticks, targetTicks);
      ticksPerUnit.clear();
    } else {
      ticksPerUnit.add(ticks / count);
    }
  }

  return _finalizeCalibration(ticksPerUnit, targetTicks, count);
}

/// Times a synchronous monomorphic loop `(int iterations)` with auto-calibrated iterations.
_BenchResult _benchSync(
  String name,
  void Function(int iterations) loop, {
  int warmupMs = _defaultWarmupMs,
  int targetRoundMs = _defaultTargetRoundMs,
  int rounds = _defaultRounds,
}) {
  final sw = Stopwatch();
  final freq = sw.frequency;
  int runTimed(int count) {
    sw
      ..reset()
      ..start();
    loop(count);
    sw.stop();
    return sw.elapsedTicks;
  }

  final iterations = _calibrateSync(
    runTimed,
    freq,
    warmupMs: warmupMs,
    targetRoundMs: targetRoundMs,
  );

  final samples = <double>[];
  for (var r = 0; r < rounds; r++) {
    samples.add(((runTimed(iterations) * 1e9) / freq) / iterations);
  }

  return _summarize(name, samples, iterations: iterations, rounds: rounds);
}

/// Times a synchronous operation needing untimed `setUp` / `tearDown` per batch of `batchSize` ops.
_BenchResult _benchSyncBatched(
  String name, {
  required int batchSize,
  void Function()? setUp,
  required void Function() run,
  void Function()? tearDown,
  int warmupMs = _defaultWarmupMs,
  int targetRoundMs = _defaultTargetRoundMs,
  int rounds = _defaultRounds,
}) {
  final sw = Stopwatch();
  final freq = sw.frequency;
  int runTimed(int batchCount) {
    var ticks = 0;
    for (var b = 0; b < batchCount; b++) {
      setUp?.call();
      sw
        ..reset()
        ..start();
      run();
      sw.stop();
      ticks += sw.elapsedTicks;
      tearDown?.call();
    }
    return ticks;
  }

  final batches = _calibrateSync(
    runTimed,
    freq,
    warmupMs: warmupMs,
    targetRoundMs: targetRoundMs,
  );
  final iterations = batches * batchSize;

  final samples = <double>[];
  for (var r = 0; r < rounds; r++) {
    samples.add(((runTimed(batches) * 1e9) / freq) / iterations);
  }

  return _summarize(name, samples, iterations: iterations, rounds: rounds);
}

/// Times an async (or hooked) operation with auto-calibrated iterations; uses a single Stopwatch
/// span per round when hook-free.
Future<_BenchResult> _benchAsync(
  String name,
  FutureOr<void> Function() fn, {
  FutureOr<void> Function()? setUp,
  FutureOr<void> Function()? tearDown,
  int warmupMs = _defaultWarmupMs,
  int targetRoundMs = _defaultTargetRoundMs,
  int rounds = _defaultRounds,
}) async {
  final sw = Stopwatch();
  final freq = sw.frequency;
  final hasHooks = setUp != null || tearDown != null;

  Future<void> runHook(FutureOr<void> Function()? hook) async {
    if (hook == null) return;
    final res = hook();
    if (res is Future) await res;
  }

  Future<int> runTimed(int count) async {
    if (!hasHooks) {
      sw
        ..reset()
        ..start();
      for (var i = 0; i < count; i++) {
        final res = fn();
        if (res is Future) await res;
      }
      sw.stop();
      return sw.elapsedTicks;
    } else {
      var ticks = 0;
      for (var i = 0; i < count; i++) {
        await runHook(setUp);
        sw
          ..reset()
          ..start();
        final res = fn();
        if (res is Future) await res;
        sw.stop();
        ticks += sw.elapsedTicks;
        await runHook(tearDown);
      }
      return ticks;
    }
  }

  final iterations = await _calibrateAsync(
    runTimed,
    freq,
    warmupMs: warmupMs,
    targetRoundMs: targetRoundMs,
  );

  final samples = <double>[];
  for (var r = 0; r < rounds; r++) {
    samples.add((((await runTimed(iterations)) * 1e9) / freq) / iterations);
  }

  return _summarize(name, samples, iterations: iterations, rounds: rounds);
}

// ====== Formatting ===============================================================================

String _formatDuration(double ns) {
  if (ns < 999.95) return '${ns.toStringAsFixed(1)} ns';
  if (ns < 999995) return '${(ns / 1e3).toStringAsFixed(2)} us';
  if (ns < 999995000) return '${(ns / 1e6).toStringAsFixed(2)} ms';
  return '${(ns / 1e9).toStringAsFixed(2)} s';
}

String _formatRange(double minNs, double maxNs) {
  final minStr = _formatDuration(minNs);
  final maxStr = _formatDuration(maxNs);
  final minSplit = minStr.lastIndexOf(' ');
  final maxSplit = maxStr.lastIndexOf(' ');
  if (minStr.substring(minSplit) == maxStr.substring(maxSplit)) {
    return '${minStr.substring(0, minSplit)} - $maxStr';
  }
  return '$minStr - $maxStr';
}

String _formatCount(int iterations, int rounds) {
  if (iterations >= 999950) {
    final v = (iterations / 1000000).toStringAsFixed(iterations % 1000000 == 0 ? 0 : 1);
    return '${v}Mx$rounds';
  }
  if (iterations >= 1000) {
    final v = (iterations / 1000).toStringAsFixed(iterations % 1000 == 0 ? 0 : 1);
    return '${v}kx$rounds';
  }
  return '${iterations}x$rounds';
}

void _printTable(String title, List<_BenchResult> results) {
  const nameWidth = 56;
  const medianWidth = 10;
  const rangeWidth = 20;
  const iqrWidth = 7;
  const nWidth = 9;
  final divider = '-' * (nameWidth + medianWidth + rangeWidth + iqrWidth + nWidth + 8);

  print('');
  print('=== $title ===');
  print(divider);
  print(
    '${'Benchmark'.padRight(nameWidth)}  '
    '${'Median'.padLeft(medianWidth)}  '
    '${'Min - Max'.padLeft(rangeWidth)}  '
    '${'IQR%'.padLeft(iqrWidth)}  '
    '${'ItersxR'.padLeft(nWidth)}',
  );
  print(divider);
  for (final r in results) {
    final label = r.name.length > nameWidth ? '${r.name.substring(0, nameWidth - 3)}...' : r.name;
    print(
      '${label.padRight(nameWidth)}  '
      '${_formatDuration(r.medianNs).padLeft(medianWidth)}  '
      '${_formatRange(r.minNs, r.maxNs).padLeft(rangeWidth)}  '
      '${'${r.iqrPct.toStringAsFixed(1)}%'.padLeft(iqrWidth)}  '
      '${_formatCount(r.iterations, r.rounds).padLeft(nWidth)}',
    );
  }
  print(divider);
}

// ====== Fixtures =================================================================================

late final String _defaultSettingsRawJson;

Map<String, dynamic> _decodeDefaults() =>
    jsonDecode(_defaultSettingsRawJson) as Map<String, dynamic>;

Map<String, dynamic> _buildLegacyFullSettings() {
  final data = _decodeDefaults();
  data['schemaVersion'] = 1;
  data['theme'] = 'One Dark';
  data['assistant'] = data.remove('agent');
  data['show_inline_completions'] = data.remove('show_edit_predictions');
  data['deprecated_flag'] = true;
  return data;
}

Map<String, LanguageSettings> _tailDiffLanguages(Map<String, LanguageSettings> base) {
  final copy = Map<String, LanguageSettings>.of(base);
  final lastKey = base.keys.last;
  final last = base[lastKey]!;
  copy[lastKey] = LanguageSettings(
    formatOnSave: last.formatOnSave,
    tabSize: (last.tabSize ?? 4) + 2,
    hardTabs: last.hardTabs,
    preferredLineLength: last.preferredLineLength,
    softWrap: last.softWrap,
    allowRewrap: last.allowRewrap,
    useOnTypeFormat: last.useOnTypeFormat,
    showEditPredictions: last.showEditPredictions,
    removeTrailingWhitespaceOnSave: last.removeTrailingWhitespaceOnSave,
    ensureFinalNewlineOnSave: last.ensureFinalNewlineOnSave,
    languageServers: last.languageServers,
    debuggers: last.debuggers,
    formatter: last.formatter,
    prettier: last.prettier,
    codeActionsOnFormat: last.codeActionsOnFormat,
    completions: last.completions,
  );
  return copy;
}

// ====== Section 1: In-Memory Reads ===============================================================

Future<void> _runSection1Reads() async {
  final scope = _Scope();
  try {
    final fullData = _decodeDefaults();
    final errors = <Object>[];
    final config = scope.track(
      TypedConfig.inMemory(
        create: Settings.new,
        initialData: fullData,
        onError: (e, _) => errors.add(e),
      ),
      (c) => c.dispose(),
    );

    // Prime caches and verify clean deserialization.
    _sink = config.agent.defaultModel.value;
    _sink = config.languages.value;
    if (errors.isNotEmpty || config.languages.value.length != 45) {
      throw StateError(
        'Fixture check failed (errors: $errors, langs: ${config.languages.value.length})',
      );
    }

    final scalarResult = _benchSync(
      'read scalar (depth-3, project_panel.indent_guides.show)',
      (n) {
        for (var i = 0; i < n; i++) {
          _sink = config.projectPanel.indentGuides.show.value;
        }
      },
    );
    final customObjResult = _benchSync('read custom object (agent.default_model, uncached)', (n) {
      for (var i = 0; i < n; i++) {
        _sink = config.agent.defaultModel.value;
      }
    });
    final cacheHitResult = _benchSync('read defineMap<Lang> (languages, 45 langs, cache hit)', (n) {
      for (var i = 0; i < n; i++) {
        _sink = config.languages.value;
      }
    });

    // Allocate the invalidation pool after the fast read loops to keep heap residency minimal.
    const poolSize = 64;
    final coldPool = [
      for (var i = 0; i < poolSize; i++)
        scope.track(
          TypedConfig.inMemory(create: Settings.new, initialData: fullData),
          (c) => c.dispose(),
        ),
    ];
    var fontSizeCounter = 20;

    // Canary for `defineMap`'s writeRevision-based cache: an unrelated scalar write
    // (`buffer_font_size`) invalidates and forces a full 45-language re-decode.
    final unrelatedWriteResult = _benchSyncBatched(
      'read defineMap<Lang> (languages, 45, unrelated write)',
      batchSize: poolSize,
      setUp: () {
        final next = ++fontSizeCounter;
        for (var i = 0; i < poolSize; i++) {
          coldPool[i].bufferFontSize.value = next;
        }
      },
      run: () {
        for (var i = 0; i < poolSize; i++) {
          _sink = coldPool[i].languages.value;
        }
      },
    );

    _printTable('1. In-Memory Reads', [
      scalarResult,
      customObjResult,
      cacheHitResult,
      unrelatedWriteResult,
    ]);
  } finally {
    await scope.dispose();
  }
}

// ====== Section 2: In-Memory Writes & Reactivity =================================================

Future<void> _runSection2WritesAndReactivity() async {
  final scope = _Scope();
  try {
    final fullData = _decodeDefaults();
    final writeConfig = scope.track(
      TypedConfig.inMemory(create: Settings.new, initialData: fullData),
      (c) => c.dispose(),
    );
    if (!writeConfig.languages.isDefault) {
      throw StateError('Expected fullData languages to match default');
    }

    final langsA = Map<String, LanguageSettings>.of(writeConfig.languages.value);
    final langsB = _tailDiffLanguages(langsA);
    writeConfig.languages.value = langsA;
    var depth3Toggle = false;
    var langsToggle = false;

    // Reactivity A: 20 panes/views listening to the same shared key (`buffer_font_size`).
    const sameKeyListeners = 20;
    final sameKeyConfig = scope.track(
      TypedConfig.inMemory(create: Settings.new, initialData: fullData),
      (c) => c.dispose(),
    );
    var sameKeyCount = 0;
    Completer<void>? sameKeyWaiter;
    for (var i = 0; i < sameKeyListeners; i++) {
      scope.track(
        sameKeyConfig.bufferFontSize.changes.listen((_) {
          if (++sameKeyCount == sameKeyListeners) sameKeyWaiter?.complete();
        }),
        (s) => s.cancel(),
      );
    }
    var sameKeyVal = 15;

    // Reactivity B: 300 widgets listening to unrelated settings (including `project_panel.*`
    // siblings) while depth-3 `project_panel.indent_guides.show` changes. Sentinel is registered
    // LAST so awaiting it guarantees all 300 unrelated `where(...)` filters executed.
    const unrelatedListeners = 300;
    final fanOutConfig = scope.track(
      TypedConfig.inMemory(create: Settings.new, initialData: fullData),
      (c) => c.dispose(),
    );
    final unrelatedEntries = <ConfigEntry<Object?>>[
      fanOutConfig.projectPanel.dock,
      fanOutConfig.projectPanel.fileIcons,
      fanOutConfig.projectPanel.gitStatus,
      fanOutConfig.projectPanel.scrollbar.show,
      fanOutConfig.projectPanel.autoOpen.onCreate,
      fanOutConfig.theme.mode,
      fanOutConfig.theme.dark,
      fanOutConfig.vimMode,
      fanOutConfig.terminal.dock,
      fanOutConfig.git.inlineBlame.enabled,
      fanOutConfig.minimap.show,
      fanOutConfig.statusBar.showActiveFile,
      fanOutConfig.tabBar.show,
      fanOutConfig.gutter.lineNumbers,
      fanOutConfig.agent.enabled,
    ];
    for (var i = 0; i < unrelatedListeners; i++) {
      scope.track(
        unrelatedEntries[i % unrelatedEntries.length].changes.listen((v) => _sink = v),
        (s) => s.cancel(),
      );
    }
    Completer<void>? fanOutSentinel;
    scope.track(
      fanOutConfig.projectPanel.indentGuides.show.changes.listen((_) {
        fanOutSentinel?.complete();
      }),
      (s) => s.cancel(),
    );
    var fanOutToggle = false;

    final sameKeyResult = await _benchAsync(
      'write + changes delivery ($sameKeyListeners listeners, same key)',
      () {
        sameKeyCount = 0;
        sameKeyWaiter = Completer<void>.sync();
        sameKeyConfig.bufferFontSize.value = ++sameKeyVal;
        return sameKeyWaiter!.future;
      },
    );

    final fanOutResult = await _benchAsync(
      'write + changes fan-out ($unrelatedListeners unrelated listeners)',
      () {
        fanOutToggle = !fanOutToggle;
        fanOutSentinel = Completer<void>.sync();
        fanOutConfig.projectPanel.indentGuides.show.value = fanOutToggle ? 'never' : 'always';
        return fanOutSentinel!.future;
      },
    );

    _printTable('2. In-Memory Writes & Reactivity', [
      _benchSync('write scalar (depth-3, changed)', (n) {
        for (var i = 0; i < n; i++) {
          depth3Toggle = !depth3Toggle;
          writeConfig.projectPanel.indentGuides.show.value = depth3Toggle ? 'never' : 'always';
        }
      }),
      _benchSync('write defineMap<Lang> (languages 45, tail diff)', (n) {
        for (var i = 0; i < n; i++) {
          langsToggle = !langsToggle;
          writeConfig.languages.value = langsToggle ? langsB : langsA;
        }
      }),
      sameKeyResult,
      fanOutResult,
    ]);
  } finally {
    await scope.dispose();
  }
}

// ====== Section 3: Startup, Migration & Disk Persistence =========================================

Future<void> _runSection3StartupAndPersistence(Directory tempDir) async {
  final scope = _Scope();
  try {
    final legacyFullData = _buildLegacyFullSettings();
    final migrations = <int, MigrationHandler>{
      2: (m) {
        final legacyTheme = m.read(['theme']);
        if (legacyTheme is String) {
          m.write(['theme'], {'mode': 'dark', 'light': 'One Light', 'dark': legacyTheme});
        }
      },
      3: (m) => m.rename(['assistant'], ['agent']),
      4: (m) => m.rename(['show_inline_completions'], ['show_edit_predictions']),
      5: (m) {
        m.transform(['buffer_font_size'], (v) => (v as num).toInt() + 1);
        m.remove(['deprecated_flag']);
      },
    };

    // Verify migration output once before benchmarking.
    final migrationErrors = <Object>[];
    final migratedCheck = scope.track(
      TypedConfig.inMemory(
        create: Settings.new,
        initialData: legacyFullData,
        schemaVersion: 5,
        migrations: migrations,
        onError: (e, _) => migrationErrors.add(e),
      ),
      (c) => c.dispose(),
    );
    if (migrationErrors.isNotEmpty ||
        migratedCheck.theme.mode.value != ThemeMode.dark ||
        migratedCheck.agent.profiles.value.length != 3 ||
        migratedCheck.bufferFontSize.value != 16) {
      throw StateError('Migration sanity check failed (errors: $migrationErrors)');
    }

    const batchSize = 8;
    final createdBatch = List<Settings?>.filled(batchSize, null);
    void disposeBatch() {
      for (var i = 0; i < batchSize; i++) {
        createdBatch[i]?.dispose();
        createdBatch[i] = null;
      }
    }

    scope.defer(disposeBatch);

    final migrationResult = _benchSyncBatched(
      'TypedConfig.inMemory + 4-step migration (30KB, v1->v5)',
      batchSize: batchSize,
      run: () {
        for (var i = 0; i < batchSize; i++) {
          createdBatch[i] = TypedConfig.inMemory(
            create: Settings.new,
            initialData: legacyFullData,
            schemaVersion: 5,
            migrations: migrations,
          );
        }
      },
      tearDown: disposeBatch,
    );

    final sep = Platform.pathSeparator;
    final fullFile = File('${tempDir.path}${sep}full_default_settings.json');
    await fullFile.writeAsString(_defaultSettingsRawJson);

    final firstLaunchFile = File('${tempDir.path}${sep}first_launch.json');

    final flushFullFile = File('${tempDir.path}${sep}flush_full.json');
    await flushFullFile.writeAsString(_defaultSettingsRawJson);
    final flushConfig = scope.track(
      await TypedConfig.initialize(
        configFile: flushFullFile,
        create: Settings.new,
        debounceDuration: const Duration(hours: 1),
      ),
      (c) => c.dispose(),
    );

    final burstFile = File('${tempDir.path}${sep}burst_full.json');
    await burstFile.writeAsString(_defaultSettingsRawJson);
    final burstConfig = scope.track(
      await TypedConfig.initialize(
        configFile: burstFile,
        create: Settings.new,
        debounceDuration: const Duration(milliseconds: 500),
      ),
      (c) => c.dispose(),
    );

    Settings? activeConfig;
    scope.defer(() => activeConfig?.dispose());
    var flushCounter = 20;
    var burstCounter = 20;

    final initFullResult = await _benchAsync(
      'TypedConfig.initialize() load (full config, ~30KB)',
      () async {
        activeConfig = await TypedConfig.initialize(configFile: fullFile, create: Settings.new);
      },
      tearDown: () {
        activeConfig?.dispose();
        activeConfig = null;
      },
    );

    final firstLaunchResult = await _benchAsync(
      'TypedConfig.initialize() (first launch, saveDefaults)',
      () async {
        activeConfig = await TypedConfig.initialize(
          configFile: firstLaunchFile,
          create: Settings.new,
          saveDefaultValues: true,
        );
      },
      setUp: () {
        if (firstLaunchFile.existsSync()) firstLaunchFile.deleteSync();
      },
      tearDown: () {
        activeConfig?.dispose();
        activeConfig = null;
      },
    );

    final flushFullResult = await _benchAsync(
      'flush() atomic write (full config, ~30KB)',
      () => flushConfig.flush(),
      setUp: () => flushConfig.bufferFontSize.value = ++flushCounter,
    );

    final burstResult = await _benchAsync(
      '1,000 rapid writes + single flush() (30KB, debounced)',
      () async {
        for (var i = 0; i < 1000; i++) {
          burstConfig.bufferFontSize.value = ++burstCounter;
        }
        await burstConfig.flush();
      },
    );

    _printTable('3. Startup, Migration & Disk Persistence', [
      migrationResult,
      initFullResult,
      firstLaunchResult,
      flushFullResult,
      burstResult,
    ]);
  } finally {
    await scope.dispose();
  }
}

// ====== Main =====================================================================================

Future<void> main() async {
  print('typed_config Benchmark Suite');
  print(
    'Dart: ${Platform.version.split(' ').first} '
    '(${Platform.operatingSystem}, ${_isProductMode ? 'AOT/product' : 'JIT'}, '
    'asserts: ${_assertsEnabled() ? 'ON' : 'off'})',
  );
  if (!_isProductMode) {
    print('Note: JIT mode — compile with `dart compile exe benchmark/benchmark.dart` for AOT.');
  }

  final tempDir = await Directory.systemTemp.createTemp('typed_config_bench_');
  try {
    final seedFile = File('${tempDir.path}${Platform.pathSeparator}seed_defaults.json');
    final seeded = await TypedConfig.initialize(
      configFile: seedFile,
      create: Settings.new,
      saveDefaultValues: true,
    );
    seeded.dispose();
    _defaultSettingsRawJson = await seedFile.readAsString();

    await _runSection1Reads();
    await _runSection2WritesAndReactivity();
    await _runSection3StartupAndPersistence(tempDir);
  } finally {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }

  _keepSinkAlive();
}
