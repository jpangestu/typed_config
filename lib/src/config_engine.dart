import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

final class ConfigEngine {
  // Configuration
  final File? _configFile;
  final int schemaVersion;
  final bool saveDefaultValues;
  final Duration? _debounceDuration;
  final void Function(String message)? onLog;
  final void Function(Object error, StackTrace stackTrace)? onError;

  // In-memory store & reactive notifications
  final Map<String, dynamic> _inMemoryCache;
  final Map<String, dynamic> _defaultsCache = {};
  final StreamController<List<String>> _changeController = StreamController.broadcast();

  // Disk persistence & lifecycle
  Timer? _debounceTimer;
  Future<void>? _activeFlush;
  int _writeRevision = 0;
  int _flushedRevision = 0;
  String? _lastFlushedContent;
  bool _isDisposed = false;

  // External file watcher
  StreamSubscription<FileSystemEvent>? _configFileWatcherSub;
  Timer? _configFileReloadTimer;
  bool _isReloading = false;
  bool _reloadPending = false;

  /// Creates a file-backed engine with debounced disk persistence.
  ConfigEngine.onDisk({
    required File configFile,
    required Map<String, dynamic> inMemoryCache,
    String? initialDiskContent,
    this.schemaVersion = 1,
    required this.saveDefaultValues,
    required Duration debounceDuration,
    this.onLog,
    this.onError,
  })  : _configFile = configFile.absolute,
        _debounceDuration = debounceDuration,
        _inMemoryCache = inMemoryCache,
        _lastFlushedContent = initialDiskContent;

  /// Creates an in-memory engine with no disk persistence.
  ConfigEngine.inMemory({
    required Map<String, dynamic> inMemoryCache,
    this.schemaVersion = 1,
    required this.saveDefaultValues,
    this.onLog,
    this.onError,
  })  : _configFile = null,
        _debounceDuration = null,
        _inMemoryCache = inMemoryCache;

  /// Whether this configuration engine has been disposed.
  bool get isDisposed => _isDisposed;

  bool get _hasUnsavedChanges => _writeRevision != _flushedRevision;

  /// Throws a [StateError] if this engine has been disposed.
  void ensureNotDisposed() {
    if (_isDisposed) {
      throw StateError('Cannot modify configuration after dispose() has been called.');
    }
  }

  /// Forwards a prefixed informational [message] to [onLog].
  void log(String message) {
    onLog?.call('[typed_config] $message');
  }

  /// Logs [message] and forwards [error] and [stackTrace] to [onError].
  void reportError(String message, Object error, StackTrace stackTrace) {
    log(message);
    onError?.call(error, stackTrace);
  }

  Map<String, dynamic> _ensureParentMap(Map<String, dynamic> root, List<String> keyPath) {
    var current = root;
    for (int i = 0; i < keyPath.length - 1; i++) {
      final segmentKey = keyPath[i];
      final next = current[segmentKey];

      if (next is Map<String, dynamic>) {
        current = next;
      } else if (next is Map) {
        final converted = Map<String, dynamic>.from(next);
        current[segmentKey] = converted;
        current = converted;
      } else {
        final newMap = <String, dynamic>{};
        current[segmentKey] = newMap;
        current = newMap;
      }
    }
    return current;
  }

  /// Traverses the in-memory cache to read the value at [keyPath].
  ///
  /// [keyPath] is the sequence of nested map keys leading to the target value (e.g. `['audio',
  /// 'volume']` reaches `json['audio']['volume']`).
  dynamic read(List<String> keyPath) {
    dynamic current = _inMemoryCache;

    for (final segment in keyPath) {
      if (current is! Map) return null;
      current = current[segment];
    }
    return current;
  }

  /// Writes a deep copy of [value] at [keyPath] and schedules a debounced save.
  void write(List<String> keyPath, dynamic value) {
    ensureNotDisposed();
    if (keyPath.isEmpty) return;

    final copiedValue = deepCopyJsonValue(value);
    final parent = _ensureParentMap(_inMemoryCache, keyPath);

    if (parent.containsKey(keyPath.last) &&
        const DeepCollectionEquality().equals(parent[keyPath.last], copiedValue)) {
      return;
    }

    parent[keyPath.last] = copiedValue;
    _writeRevision++;
    _changeController.add(keyPath);
    _debouncedSave();
  }

  /// Ensures that [key] is the very first entry in the root JSON map with [value].
  void writeFirst(String key, dynamic value) {
    ensureNotDisposed();
    final copiedValue = deepCopyJsonValue(value);

    // If it's already the first key and has the exact value, nothing to do.
    if (_inMemoryCache.keys.isNotEmpty && _inMemoryCache.keys.first == key) {
      if (const DeepCollectionEquality().equals(_inMemoryCache[key], copiedValue)) return;
      _inMemoryCache[key] = copiedValue;
    } else {
      // Rebuild the map with [key] as the first entry.
      final remaining = Map<String, dynamic>.from(_inMemoryCache)..remove(key);
      _inMemoryCache.clear();
      _inMemoryCache[key] = copiedValue;
      _inMemoryCache.addAll(remaining);
    }

    _writeRevision++;
    _changeController.add([key]);
    _debouncedSave();
  }

  /// Direct reference to the raw in-memory configuration map.
  Map<String, dynamic> get raw => _inMemoryCache;

  /// Marks the in-memory cache as modified so the next [flush] persists it to disk.
  void markDirty() {
    ensureNotDisposed();
    _writeRevision++;
  }

  /// Caches and writes the default value for [keyPath] when [saveDefaultValues] is `true`.
  void writeDefault(List<String> keyPath, dynamic encodedDefault) {
    ensureNotDisposed();
    if (!saveDefaultValues || keyPath.isEmpty) return;

    final copiedDefault = deepCopyJsonValue(encodedDefault);
    final parent = _ensureParentMap(_defaultsCache, keyPath);
    parent[keyPath.last] = copiedDefault;

    if (!containsKey(keyPath)) {
      write(keyPath, copiedDefault);
    }
  }

  /// Removes the entry at [keyPath], pruning any ancestor maps that become empty.
  void remove(List<String> keyPath) {
    ensureNotDisposed();
    if (keyPath.isEmpty) return;

    final parents = <Map<dynamic, dynamic>>[];
    dynamic current = _inMemoryCache;
    for (int i = 0; i < keyPath.length - 1; i++) {
      if (current is! Map) return;
      parents.add(current);
      current = current[keyPath[i]];
    }

    if (current is Map && current.containsKey(keyPath.last)) {
      current.remove(keyPath.last);

      // Prune ancestor maps that became empty after removing the leaf.
      var child = current;
      for (int i = parents.length - 1; i >= 0; i--) {
        if (child.isNotEmpty) break;
        parents[i].remove(keyPath[i]);
        child = parents[i];
      }

      _writeRevision++;
      _changeController.add(keyPath);
      _debouncedSave();
    }
  }

  /// Resets all entries to defaults when [saveDefaultValues] is `true`, or clears them otherwise.
  void resetAll(String schemaVersionKey) {
    ensureNotDisposed();
    _inMemoryCache
      ..clear()
      ..[schemaVersionKey] = schemaVersion;

    if (saveDefaultValues && _defaultsCache.isNotEmpty) {
      _inMemoryCache.addAll(deepCopyJsonValue(_defaultsCache) as Map<String, dynamic>);
    }

    _writeRevision++;
    _changeController.add(const []); // Notify all listeners
    _debouncedSave();
  }

  /// Resets all entries under [keyPath] to defaults when [saveDefaultValues] is `true`, or removes
  /// the group subtree from storage otherwise.
  void resetGroup(List<String> keyPath) {
    ensureNotDisposed();
    if (keyPath.isEmpty) return;

    if (saveDefaultValues) {
      dynamic groupDefaults = _defaultsCache;
      for (final segment in keyPath) {
        if (groupDefaults is! Map) {
          groupDefaults = null;
          break;
        }
        groupDefaults = groupDefaults[segment];
      }

      if (groupDefaults != null) {
        write(keyPath, groupDefaults);
        return;
      }
    }

    remove(keyPath);
  }

  /// Returns whether a configuration entry exists at [keyPath].
  bool containsKey(List<String> keyPath) {
    if (keyPath.isEmpty) return false;

    dynamic current = _inMemoryCache;

    for (int i = 0; i < keyPath.length - 1; i++) {
      if (current is! Map) return false;
      current = current[keyPath[i]];
    }

    return current is Map && current.containsKey(keyPath.last);
  }

  /// Returns a broadcast stream that emits change events affecting [keyPath].
  ///
  /// Emits the `changedPath` whenever:
  /// - An exact match occurs (the entry at [keyPath] itself was modified or removed).
  /// - A child key within [keyPath] is modified (e.g. editing `['shortcuts', 'save']` when watching
  ///   `['shortcuts']`).
  /// - A parent group path is overwritten or removed (e.g. writing `['audio']` when watching
  ///   `['audio', 'volume']`).
  /// - All settings were cleared via [resetAll] (emitting an empty list `const []`).
  Stream<List<String>> watchKey(List<String> keyPath) {
    return _changeController.stream.where((changedPath) {
      if (changedPath.isEmpty) return true;

      // Match if changedPath is a parent of keyPath OR keyPath is a prefix of changedPath.
      final minLength = changedPath.length < keyPath.length ? changedPath.length : keyPath.length;
      for (int i = 0; i < minLength; i++) {
        if (keyPath[i] != changedPath[i]) return false;
      }
      return true;
    });
  }

  /// Starts watching the configured file for external modifications.
  ///
  /// Watches the parent directory to detect in-place edits as well as atomic file saves (safe
  /// saves) performed by modern text editors.
  void watchConfigFile({Duration debounceDuration = const Duration(milliseconds: 100)}) {
    if (_isDisposed || _configFile == null || _configFileWatcherSub != null) return;

    final parentDir = _configFile.parent;
    if (!parentDir.existsSync()) {
      parentDir.createSync(recursive: true);
    }

    final targetPath = normalizeFilePath(_configFile.path);

    _configFileWatcherSub = parentDir.watch().listen(
      (event) {
        // Match direct modifications as well as move/rename destinations (atomic editor saves).
        final isTarget = normalizeFilePath(event.path) == targetPath ||
            (event is FileSystemMoveEvent &&
                event.destination != null &&
                normalizeFilePath(event.destination!) == targetPath);
        if (!isTarget) return;

        _configFileReloadTimer?.cancel();
        _configFileReloadTimer = Timer(debounceDuration, _handleExternalFileChange);
      },
      onError: (Object error, StackTrace stackTrace) {
        reportError('File watcher error: $error', error, stackTrace);
      },
    );
  }

  Future<void> _handleExternalFileChange() async {
    if (_isDisposed || _configFile == null) return;

    if (_isReloading) {
      _reloadPending = true;
      return;
    }

    _isReloading = true;
    try {
      do {
        _reloadPending = false;
        await _reloadFromDisk(_configFile);
      } while (_reloadPending && !_isDisposed);
    } finally {
      _isReloading = false;
    }
  }

  Future<void> _reloadFromDisk(File configFile) async {
    if (_isDisposed) return;

    // Wait for any in-flight internal flush to complete.
    while (_activeFlush != null) {
      await _activeFlush!.catchError((Object _) {});
      if (_isDisposed) return;
    }

    final flushedRevisionBeforeRead = _flushedRevision;

    List<int>? rawBytes;
    // Retry briefly to handle transient file lock contention (common on Windows during editor saves).
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        rawBytes = await configFile.readAsBytes();
        break;
      } on PathNotFoundException {
        return;
      } on FileSystemException catch (e, s) {
        if (attempt == 2) {
          if (!_isDisposed) {
            reportError('Failed to read ${configFile.path} after external change: $e', e, s);
          }
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        if (_isDisposed) return;
      }
    }

    if (_isDisposed || rawBytes == null) return;

    // If an internal flush started or completed during read, defer and re-check.
    if (_activeFlush != null || _flushedRevision != flushedRevisionBeforeRead) {
      _reloadPending = true;
      return;
    }

    final String content;
    final dynamic decoded;
    try {
      content = utf8.decode(rawBytes);
      // Echo prevention: ignore if file content matches what we last flushed.
      if (content == _lastFlushedContent) return;
      decoded = jsonDecode(content);
    } on FormatException catch (e, s) {
      reportError('Failed to parse ${configFile.path} after external change: $e', e, s);
      return;
    }

    if (decoded is! Map<String, dynamic>) {
      const error = FormatException('Config file content is not a JSON object.');
      reportError(
          'Failed to reload ${configFile.path}: ${error.message}', error, StackTrace.current);
      return;
    }

    // Disk wins: cancel pending debounced saves, update cache, and dispatch events to streams.
    _debounceTimer?.cancel();
    _flushedRevision = _writeRevision;
    _lastFlushedContent = content;

    final changedPaths = diffKeyPaths(_inMemoryCache, decoded);
    _inMemoryCache.clear();
    _inMemoryCache.addAll(decoded);

    for (final path in changedPaths) {
      _changeController.add(path);
    }

    log('Reloaded configuration from disk (${changedPaths.length} setting(s) changed).');
  }

  void _debouncedSave() {
    if (_configFile == null || _debounceDuration == null || _isDisposed) return;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceDuration, () {
      // Errors are logged and forwarded to onError inside flush(); absorb here
      // so background debounced saves never surface as unhandled errors.
      flush().catchError((Object _) {});
    });
  }

  /// Persists pending in-memory configuration changes to disk immediately.
  ///
  /// Cancels any active debounce timer and atomically writes the in-memory cache. If a flush is
  /// already in flight, awaits its completion (including any writes made before this call). Does
  /// nothing if there are no unsaved changes or if running via `TypedConfig.inMemory()`.
  ///
  /// Retries briefly on transient [FileSystemException]s before logging, reporting to [onError],
  /// and rethrowing the error.
  Future<void> flush() {
    if (_configFile == null || _isDisposed) return Future<void>.value();
    if (_activeFlush != null) return _activeFlush!;
    if (!_hasUnsavedChanges) return Future<void>.value();

    final future = _performFlush(_configFile);
    _activeFlush = future;
    return future;
  }

  Future<void> _performFlush(File configFile) async {
    const retryDelays = [
      Duration(milliseconds: 30),
      Duration(milliseconds: 100),
      Duration(milliseconds: 200),
    ];
    final tempConfig = File('${configFile.path}.tmp');
    var retryAttempt = 0;

    try {
      // Loop until disk catches up with all writes (including ones arriving mid-I/O).
      while (_hasUnsavedChanges && !_isDisposed) {
        _debounceTimer?.cancel();

        try {
          if (!await configFile.parent.exists()) {
            await configFile.parent.create(recursive: true);
          }

          if (_isDisposed) return;

          final targetRevision = _writeRevision;
          final encodedCache = const JsonEncoder.withIndent('  ').convert(_inMemoryCache);

          await tempConfig.writeAsString(encodedCache, flush: true);

          // Bail if dispose() already saved synchronously, avoiding a stale overwrite.
          if (_isDisposed) {
            try {
              await tempConfig.delete();
            } catch (_) {}
            return;
          }

          try {
            tempConfig.renameSync(configFile.path);
          } on FileSystemException {
            // Retry atomic rename across transient locks before falling back to non-atomic copy.
            if (retryAttempt < retryDelays.length) rethrow;
            tempConfig.copySync(configFile.path);
            try {
              tempConfig.deleteSync();
            } catch (_) {}
          }

          // Only mark up to the snapshotted revision; newer writes trigger another pass.
          _flushedRevision = targetRevision;
          _lastFlushedContent = encodedCache;
          retryAttempt = 0;
          log('Saved configuration to ${configFile.path}');
        } catch (e, s) {
          try {
            await tempConfig.delete();
          } catch (_) {}

          if (_isDisposed) return;

          if (e is FileSystemException && retryAttempt < retryDelays.length) {
            final delay = retryDelays[retryAttempt++];
            await Future<void>.delayed(delay);
            continue;
          }

          reportError('Failed to save configuration to ${configFile.path}: $e', e, s);
          rethrow;
        }
      }
    } finally {
      _activeFlush = null;
    }
  }

  /// Releases active timers, watchers, and streams, optionally saving pending changes
  /// synchronously.
  void dispose({bool flush = true}) {
    if (_isDisposed) return;
    _isDisposed = true;
    _reloadPending = false;
    _configFileReloadTimer?.cancel();
    _configFileReloadTimer = null;
    _configFileWatcherSub?.cancel();
    _configFileWatcherSub = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _changeController.close();

    if (flush && _configFile != null && _hasUnsavedChanges) {
      final tempConfig = File('${_configFile.path}.dispose.tmp');
      try {
        if (!_configFile.parent.existsSync()) {
          _configFile.parent.createSync(recursive: true);
        }

        final encodedCache = const JsonEncoder.withIndent('  ').convert(_inMemoryCache);
        tempConfig.writeAsStringSync(encodedCache, flush: true);

        try {
          tempConfig.renameSync(_configFile.path);
        } on FileSystemException {
          tempConfig.copySync(_configFile.path);
          try {
            tempConfig.deleteSync();
          } catch (_) {}
        }

        _flushedRevision = _writeRevision;
        _lastFlushedContent = encodedCache;
        log('Synchronously saved configuration on dispose.');
      } catch (e, s) {
        try {
          tempConfig.deleteSync();
        } catch (_) {}
        reportError('Failed to save configuration on dispose: $e', e, s);
      }
    }
  }
}

/// Normalizes a file path for reliable cross-platform comparison.
///
/// Resolves symlinks on the parent directory (when it exists), collapses `.`, `..`, mixed
/// separators, and duplicate slashes, and lowercases on Windows where file system paths are
/// case-insensitive.
String normalizeFilePath(String path) {
  final preNormalized = Uri.file(File(path).absolute.path).normalizePath().toFilePath();
  final file = File(preNormalized);

  String resolved;
  try {
    final resolvedParent = file.parent.resolveSymbolicLinksSync();
    final fileName = file.uri.pathSegments.lastWhere(
      (segment) => segment.isNotEmpty,
      orElse: () => '',
    );
    final separator =
        resolvedParent.endsWith('/') || resolvedParent.endsWith('\\') ? '' : Platform.pathSeparator;
    resolved = fileName.isEmpty ? resolvedParent : '$resolvedParent$separator$fileName';
  } on FileSystemException {
    resolved = preNormalized;
  }

  return Platform.isWindows ? resolved.toLowerCase() : resolved;
}

/// Validates that [value] (and any nested [Map] / [List] entries) can be encoded as JSON.
///
/// Throws an [ArgumentError] for non-finite [double] values (`NaN`, `Infinity`, `-Infinity`) or
/// unsupported runtime types (anything other than `null`, `bool`, `int`, `double`, `String`,
/// `List`, or `Map`).
void validateJsonValue(dynamic value) {
  if (value == null || value is bool || value is int || value is String) {
    return;
  }
  if (value is double) {
    if (!value.isFinite) {
      throw ArgumentError.value(
        value,
        'value',
        'Non-finite double values cannot be stored in JSON.',
      );
    }
    return;
  }
  if (value is Map) {
    for (final entry in value.entries) {
      validateJsonValue(entry.value);
    }
    return;
  }
  if (value is List) {
    for (final item in value) {
      validateJsonValue(item);
    }
    return;
  }
  throw ArgumentError.value(
    value,
    'value',
    'Unsupported JSON value of type "${value.runtimeType}". '
        'Only null, bool, int, finite double, String, List, and Map can be stored in JSON.',
  );
}

/// Recursively copies [Map] and [List] structures so external mutations cannot alias cached data.
///
/// Throws an [ArgumentError] if a non-finite [double] (`NaN`, `Infinity`, `-Infinity`) or
/// non-JSON-serializable object is encountered.
dynamic deepCopyJsonValue(dynamic value) {
  if (value == null || value is bool || value is int || value is String) {
    return value;
  }
  if (value is double) {
    if (!value.isFinite) {
      throw ArgumentError.value(
        value,
        'value',
        'Non-finite double values cannot be stored in JSON.',
      );
    }
    return value;
  }
  if (value is Map) {
    return {for (final e in value.entries) e.key.toString(): deepCopyJsonValue(e.value)};
  }
  if (value is List) {
    return [for (final item in value) deepCopyJsonValue(item)];
  }
  throw ArgumentError.value(
    value,
    'value',
    'Unsupported JSON value of type "${value.runtimeType}". '
        'Only null, bool, int, finite double, String, List, and Map can be stored in JSON.',
  );
}

/// Recursively computes which key paths changed between [oldMap] and [newMap].
@visibleForTesting
List<List<String>> diffKeyPaths(
  Map<dynamic, dynamic> oldMap,
  Map<dynamic, dynamic> newMap, {
  List<String> prefix = const [],
}) {
  final changedPaths = <List<String>>[];
  final allKeys = {...oldMap.keys, ...newMap.keys};

  for (final key in allKeys) {
    final currentPath = [...prefix, key.toString()];
    final hasOld = oldMap.containsKey(key);
    final hasNew = newMap.containsKey(key);

    if (hasOld != hasNew) {
      changedPaths.add(currentPath);
    } else {
      final oldVal = oldMap[key];
      final newVal = newMap[key];

      if (oldVal is Map && newVal is Map) {
        changedPaths.addAll(diffKeyPaths(oldVal, newVal, prefix: currentPath));
      } else if (!const DeepCollectionEquality().equals(oldVal, newVal)) {
        changedPaths.add(currentPath);
      }
    }
  }

  return changedPaths;
}
