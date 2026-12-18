import 'dart:js_interop';

import 'package:capsule_ledger/data/storage/ledger_storage.dart';

@JS('window')
external _BrowserWindow? get _browserWindow;

extension type _BrowserWindow(JSObject _) implements JSObject {
  external _BrowserLocalStorage? get localStorage;
}

extension type _BrowserLocalStorage(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

/// Creates the browser `window.localStorage`-backed [LedgerStorage] with a
/// safe in-memory fallback when `localStorage` is restricted.
LedgerStorage createPlatformLedgerStorage() => _WebLocalStorageLedgerStorage();

class _WebLocalStorageLedgerStorage implements LedgerStorage {
  final Map<String, String> _fallback = <String, String>{};

  _BrowserLocalStorage? _resolveStorage() {
    try {
      return _browserWindow?.localStorage;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> readString(String key) async {
    try {
      final _BrowserLocalStorage? storage = _resolveStorage();
      if (storage != null) {
        return storage.getItem(key) ?? _fallback[key];
      }
    } catch (_) {
      // Fall through to in-memory map on SecurityError / private browsing.
    }
    return _fallback[key];
  }

  @override
  Future<void> writeString(String key, String value) async {
    _fallback[key] = value;
    try {
      _resolveStorage()?.setItem(key, value);
    } catch (_) {
      // QuotaExceededError or restricted storage keeps in-memory value intact.
    }
  }

  @override
  Future<void> deleteKey(String key) async {
    _fallback.remove(key);
    try {
      _resolveStorage()?.removeItem(key);
    } catch (_) {
      // Safe no-op when browser storage is inaccessible.
    }
  }
}
