import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Browser playback accepts the synthesized payload directly.
class WavSources {
  Future<Source> resolve(Uint8List bytes) async =>
      BytesSource(bytes, mimeType: 'audio/wav');
}
