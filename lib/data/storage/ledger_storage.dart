import 'package:capsule_ledger/data/storage/ledger_storage_stub.dart'
    if (dart.library.js_interop) 'package:capsule_ledger/data/storage/ledger_storage_web.dart'
    if (dart.library.io) 'package:capsule_ledger/data/storage/ledger_storage_io.dart'
    as platform_storage;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Minimal cross-platform key-value string persistence interface used for
/// storing serialized ledger snapshots and theme preferences.
abstract class LedgerStorage {
  /// Reads the stored string for [key], or returns `null` when absent.
  Future<String?> readString(String key);

  /// Persists [value] under [key].
  Future<void> writeString(String key, String value);

  /// Deletes any value stored under [key].
  Future<void> deleteKey(String key);
}

/// Pure in-memory [LedgerStorage] implementation for unit/widget tests and
/// safe fallback when platform persistence channels are unavailable.
class MemoryLedgerStorage implements LedgerStorage {
  /// Creates a [MemoryLedgerStorage] optionally seeded with [initialData].
  MemoryLedgerStorage({Map<String, String>? initialData})
      : _store = initialData != null
            ? Map<String, String>.of(initialData)
            : <String, String>{};

  final Map<String, String> _store;

  /// Read-only view of all currently stored key-value pairs.
  Map<String, String> get snapshot => Map<String, String>.unmodifiable(_store);

  @override
  Future<String?> readString(String key) async => _store[key];

  @override
  Future<void> writeString(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> deleteKey(String key) async {
    _store.remove(key);
  }
}

/// Creates the best [LedgerStorage] implementation for the active runtime platform.
LedgerStorage createPlatformLedgerStorage() =>
    platform_storage.createPlatformLedgerStorage();

/// Riverpod provider exposing the app-wide [LedgerStorage] instance.
final Provider<LedgerStorage> ledgerStorageProvider = Provider<LedgerStorage>(
  (Ref ref) => createPlatformLedgerStorage(),
);
