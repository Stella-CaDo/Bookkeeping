import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:capsule_ledger/app/startup/jelly.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final biteAudioFactoryProvider =
    Provider<BiteAudio Function()>((ref) => _BitePlayers.new);

abstract interface class BiteAudio {
  void prepare();
  void play(int index);
  void dispose();
}

/// One prepared, single-use source per contact. No seeking or decoding in paint.
class _BitePlayers implements BiteAudio {
  final _players = <int, AudioPlayer>{};
  final _ready = <int>{};
  bool _closed = false;

  @override
  void prepare() {
    for (int i = 0; i < bites.length; i++) {
      unawaited(_load(i));
    }
  }

  Future<void> _load(int index) async {
    try {
      final player = AudioPlayer();
      _players[index] = player;
      await player.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers)
            .build(),
      );
      if (_closed) return;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await player.setPlayerMode(PlayerMode.lowLatency);
        if (_closed) return;
      }
      await player.setSource(AssetSource('audio/bite-$index.wav'));
      if (!_closed) _ready.add(index);
    } catch (e) {
      debugPrint('Startup bite $index unavailable: $e');
    }
  }

  @override
  void play(int index) {
    if (_closed || !_ready.remove(index)) return;
    unawaited(
      _players[index]!.resume().catchError((Object e) {
        debugPrint('Startup bite $index skipped: $e');
      }),
    );
  }

  @override
  void dispose() {
    _closed = true;
    for (final player in _players.values) {
      unawaited(
        player.dispose().catchError((Object e) {
          debugPrint('Startup player cleanup: $e');
        }),
      );
    }
  }
}
