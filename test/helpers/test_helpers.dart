import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:typed_config/typed_config.dart';

void _registerTempDirCleanup(Directory dir) {
  addTearDown(() async {
    // Brief retry handles transient Windows directory locks while async watchers release handles.
    for (var attempt = 0; attempt < 5; attempt++) {
      if (!await dir.exists()) return;
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt == 4) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  });
}

/// Creates an isolated temporary directory and schedules recursive cleanup on teardown.
///
/// Register this BEFORE calling [trackConfig] so LIFO teardown disposes configs (and closes
/// active file watchers on Windows) before deleting the directory.
Directory createTempDir([String prefix = 'typed_config_test_']) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  _registerTempDirCleanup(dir);
  return dir;
}

/// Creates an isolated temporary directory at a relative path and schedules recursive cleanup.
///
/// Prefers `.dart_tool` when present so temporary folders stay inside the gitignored build cache,
/// falling back to `.` otherwise. Register BEFORE [trackConfig] to preserve LIFO teardown order.
Directory createRelativeTempDir([String prefix = 'typed_config_rel_']) {
  final base = Directory('.dart_tool').existsSync() ? Directory('.dart_tool') : Directory('.');
  final dir = base.createTempSync(prefix);
  _registerTempDirCleanup(dir);
  return dir;
}

/// Returns a [File] inside [dir] with the given [name].
File tempFile(Directory dir, [String name = 'config.json']) =>
    File('${dir.path}${Platform.pathSeparator}$name');

/// Registers [config.dispose] with [addTearDown] and returns [config].
T trackConfig<T extends TypedConfig>(T config) {
  addTearDown(config.dispose);
  return config;
}

/// Registers [subscription.cancel] with [addTearDown] and returns [subscription].
StreamSubscription<T> trackSub<T>(StreamSubscription<T> subscription) {
  addTearDown(subscription.cancel);
  return subscription;
}

/// Reads and decodes a JSON object from [file].
Map<String, dynamic> readJsonFile(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

/// Writes JSON-encoded [data] to [file], optionally prefixed with a UTF-8 BOM.
Future<void> writeJsonFile(File file, Object data, {bool bom = false}) async {
  final encoded = const JsonEncoder.withIndent('  ').convert(data);
  if (bom) {
    await file.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(encoded)], flush: true);
  } else {
    await file.writeAsString(encoded, flush: true);
  }
}

/// Performs an atomic rename ("safe save") into [file], mimicking modern text editors.
Future<void> atomicWriteFile(File file, String content) async {
  final tmp = File('${file.path}.atomic.tmp');
  await tmp.writeAsString(content, flush: true);
  // Brief retry handles transient Windows file-lock contention during concurrent watcher reads.
  for (var attempt = 0; attempt < 5; attempt++) {
    try {
      await tmp.rename(file.path);
      return;
    } on FileSystemException {
      if (attempt == 4) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}

/// Polls [condition] until it returns `true` or throws a [TimeoutException].
Future<void> waitUntil(
  FutureOr<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 3),
  Duration poll = const Duration(milliseconds: 15),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (true) {
    if (await condition()) return;
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException(reason ?? 'Condition not satisfied within $timeout', timeout);
    }
    await Future<void>.delayed(poll);
  }
}

/// Captures `onLog` messages and `onError` events from `TypedConfig`.
final class EventLog {
  final logs = <String>[];
  final errors = <(Object error, StackTrace stackTrace)>[];

  void onLog(String message) => logs.add(message);

  void onError(Object error, StackTrace stackTrace) => errors.add((error, stackTrace));

  void clear() {
    logs.clear();
    errors.clear();
  }
}
