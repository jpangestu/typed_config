## 0.3.1

- Added `isDefault` and `toJson({bool includeDefaults = false})` to `TypedConfig` and `ConfigGroup`.
- Added `ConfigEntry.update()` for deriving updated values from current state (especially unmodifiable lists and maps).
- Added optional `validate` (on `define()`, `defineList()`, and `defineMap()`) and `normalize` (on `define()`).
- Fixed `defineMap()` cache invalidation on unrelated writes and streamlined internal builder/engine logic.
- Updated `README.md` and `example/typed_config_example.dart` to cover the new APIs.


## 0.3.0

### Breaking Changes
- **Nested groups now must use `ConfigGroup`**: Added `ConfigGroup` with scoped `resetAll()` and restricted `builder.group()` to subclasses of `ConfigGroup`.
- **Synchronous `resetAll()`**: Changed `TypedConfig.resetAll()` and `ConfigGroup.resetAll()` from `Future<void>` to `void` with debounced saves.
- **Renamed `saveDefaultValue` → `saveDefaultValues`**: Updated option name in `TypedConfig.initialize()` and `TypedConfig.inMemory()`.

### Features & Improvements
- Added `TypedConfig.isDisposed`, `TypedConfig.defaultSaveDefaultValues`, and `TypedConfig.defaultDebounceDuration`.
- Added runtime validation (`ArgumentError`) for `schemaVersion`, `migrations` keys, and `ConfigBuilder` definitions, and guarded post-`dispose()` writes with `StateError`.
- Reported custom deserializer failures via `onLog` / `onError`.
- Improved collection read performance, `ConfigEntry.changes` deduplication, disk persistence, file watching, and migration safety.
- Expanded `example/typed_config_example.dart` and improved documentation.


## 0.2.5

- Add `builder.defineMap()` for Map config support.
- Add enum support for lists via `enumValues` parameter in `builder.defineList()`.
- Change return type to unmodifiable for `defineList()`.

## 0.2.4

- Added `watchConfigFile` option to `TypedConfig.initialize()` to automatically detect external disk modifications and reload changes into memory.

## 0.2.3

- Added `saveDefaultValue` option to `TypedConfig.initialize()` and `TypedConfig.inMemory()` to optionally seed and persist all default values to disk on startup.
- Replace `isModified` with `isDefault`.
- Updated `entry.reset()` and `typedConfig.resetAll()` to restore default values when `saveDefaultValue` is enabled.
- Make `schemaVersion` to always be on top in the JSON output.

## 0.2.2

- Renamed `Config` to `TypedConfig` and add `@Deprecated` `Config` type alias for backward compatibility.
- Update doc and add setup guides for Vanilla Flutter and `package:provider`.

## 0.2.1

- Documentation updates and improved Riverpod integration guide.

## 0.2.0

- **Class-based schemas**: Subclass `Config` using `ConfigBuilder`.
- **Dart 3.2+ support**: Lowered minimum SDK constraint to `^3.2.0`.
- **Domain groups**: Organize settings into modular groups via `builder.group('namespace', SubConfig.new)`.
- **Direct entry access**: Get and set values directly via `entry.value` instead of `config.get`/`config.set`.
- **Entry utilities**: Added `entry.isModified`, `entry.reset()`, `entry.resetAll()`, and reactive `entry.changes` broadcast stream.
- **Specialized builders**: Added `builder.defineEnum()` and `builder.defineList()` with automatic serialization.
- **In-memory testing**: Added `Config.inMemory(create: ...)` for instant unit testing without disk I/O.
- **Schema migrations**: Added `ConfigMigrator` and `MigrationHandler` with path helpers (`rename`, `transform`, `read`, `write`, `remove`, `containsKey`, `raw`) for sequential version upgrades in `Config.initialize` and `Config.inMemory`.

## 0.1.1

- Updated repository links, documentation, and license metadata.

## 0.1.0

- Initial release.
- Strongly-typed `ConfigEntry` model with type-safe fallback parsing and serializer support.
- In-memory synchronous frame-0 reads with zero loading latency.
- Debounced atomic file writes (300ms) with auto-creation of missing parent directories.
- Dot-separated key namespacing with automatic nesting into indented JSON on disk.
- Sequential schema migrations with version tracking.
- Automatic quarantine of corrupt JSON files with fallback to clean defaults.
- Desktop file watcher with reload notifications.
- Pure Dart engine with zero framework dependencies.
