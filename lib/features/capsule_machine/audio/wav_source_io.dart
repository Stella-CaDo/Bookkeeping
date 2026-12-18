import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Android SoundPool accepts local files but rejects byte sources.
class WavSources {
  WavSources({bool? android, this.cacheDirectory = getTemporaryDirectory})
      : _android = android ?? Platform.isAndroid;

  final bool _android;
  final Future<Directory> Function() cacheDirectory;
  // The synthesized sound bank reuses a fixed set of immutable buffers.
  final Map<Uint8List, Future<Source>> _files =
      Map<Uint8List, Future<Source>>.identity();
  int _nextSlot = 0;

  Future<Source> resolve(Uint8List bytes) {
    if (!_android) {
      return Future<Source>.value(BytesSource(bytes, mimeType: 'audio/wav'));
    }
    return _files.putIfAbsent(bytes, () => _write(bytes, _nextSlot++));
  }

  Future<Source> _write(Uint8List bytes, int slot) async {
    try {
      final Directory root = await cacheDirectory();
      final File file = File(p.join(root.path, 'capsule_sfx_$slot.wav'));
      await file.writeAsBytes(bytes);
      return DeviceFileSource(file.path, mimeType: 'audio/wav');
    } catch (_) {
      unawaited(_files.remove(bytes));
      rethrow;
    }
  }
}
