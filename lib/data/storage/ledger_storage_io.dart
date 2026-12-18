import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Creates the native IO file-backed [LedgerStorage] with graceful in-memory
/// fallback for headless tests without platform channels.
LedgerStorage createPlatformLedgerStorage() => _IoFileLedgerStorage();

class _IoFileLedgerStorage implements LedgerStorage {
  static const String _storeFileName = 'capsule_ledger_store_v2.json';

  final Map<String, String> _cache = <String, String>{};
  Future<void> _serialQueue = Future<void>.value();
  bool _initialized = false;
  bool _fileUnavailable = false;
  File? _storeFile;

  @override
  Future<String?> readString(String key) {
    return _enqueue<String?>(() async {
      await _ensureLoaded();
      return _cache[key];
    });
  }

  @override
  Future<void> writeString(String key, String value) {
    return _enqueue<void>(() async {
      await _ensureLoaded();
      _cache[key] = value;
      await _flushToDisk();
    });
  }

  @override
  Future<void> deleteKey(String key) {
    return _enqueue<void>(() async {
      await _ensureLoaded();
      _cache.remove(key);
      await _flushToDisk();
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final Completer<T> completer = Completer<T>();
    _serialQueue = _serialQueue.then((_) async {
      try {
        final T result = await action();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> _ensureLoaded() async {
    if (_initialized) {
      return;
    }
    _initialized = true;

    try {
      final Directory docsDir = await getApplicationDocumentsDirectory();
      final File file = File(p.join(docsDir.path, _storeFileName));
      _storeFile = file;

      if (await file.exists()) {
        final String raw = await file.readAsString();
        if (raw.isNotEmpty) {
          final Object? decoded = jsonDecode(raw);
          if (decoded is Map<Object?, Object?>) {
            for (final MapEntry<Object?, Object?> entry in decoded.entries) {
              final Object? key = entry.key;
              final Object? value = entry.value;
              if (key is String && value is String) {
                _cache[key] = value;
              }
            }
          }
        }
      }
    } catch (_) {
      // Headless unit/widget tests or restricted filesystems gracefully fall
      // back to the in-memory cache without throwing.
      _fileUnavailable = true;
      _storeFile = null;
    }
  }

  Future<void> _flushToDisk() async {
    if (_fileUnavailable) {
      return;
    }
    final File? file = _storeFile;
    if (file == null) {
      return;
    }
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(jsonEncode(_cache), flush: true);
    } catch (_) {
      _fileUnavailable = true;
    }
  }
}
