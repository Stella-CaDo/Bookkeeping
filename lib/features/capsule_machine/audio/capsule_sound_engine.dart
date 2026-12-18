import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/wav_source.dart'
    if (dart.library.io) 'package:capsule_ledger/features/capsule_machine/audio/wav_source_io.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Persisted Riverpod controller managing whether physical capsule & mechanical
/// interaction sound effects are enabled.
class SoundEffectsController extends Notifier<bool> {
  /// Persistence key used in [LedgerStorage] for the sound effects toggle.
  static const String storageKey = 'sound_effects_enabled_v1';

  bool _isDisposed = false;
  bool _userChanged = false;

  @override
  bool build() {
    _isDisposed = false;
    _userChanged = false;
    ref.onDispose(() {
      _isDisposed = true;
    });
    unawaited(Future<void>.microtask(_hydrateFromStorage));
    return true;
  }

  /// Updates the sound enabled preference immediately and persists to storage.
  void setEnabled(bool enabled) {
    _userChanged = true;
    if (state == enabled) {
      return;
    }
    state = enabled;
    unawaited(_persist(enabled));
  }

  /// Toggles the sound enabled preference and persists to storage.
  void toggle() => setEnabled(!state);

  Future<void> _hydrateFromStorage() async {
    if (_isDisposed || _userChanged) {
      return;
    }
    try {
      final String? raw =
          await ref.read(ledgerStorageProvider).readString(storageKey);
      if (_isDisposed || _userChanged || raw == null) {
        return;
      }
      if (raw == 'false' || raw == '0') {
        state = false;
      } else if (raw == 'true' || raw == '1') {
        state = true;
      }
    } catch (_) {
      // Safely default to enabled when storage is unavailable.
    }
  }

  Future<void> _persist(bool enabled) async {
    try {
      await ref
          .read(ledgerStorageProvider)
          .writeString(storageKey, enabled ? 'true' : 'false');
    } catch (_) {
      // Persistence failures never block UI interaction.
    }
  }
}

/// Global persisted toggle controlling whether capsule & mechanical machine
/// sound effects are enabled.
final NotifierProvider<SoundEffectsController, bool>
    soundEffectsEnabledProvider = NotifierProvider<SoundEffectsController, bool>(
  SoundEffectsController.new,
);

/// Shared low-latency [CapsuleSoundEngine] instance synchronized with
/// [soundEffectsEnabledProvider] so machine knobs, physics collisions, and
/// mechanical calculator keys share one polyphonic audio pool.
final Provider<CapsuleSoundEngine> capsuleSoundEngineProvider =
    Provider<CapsuleSoundEngine>((Ref ref) {
  final CapsuleSoundEngine engine = CapsuleSoundEngine(
    enabled: ref.read(soundEffectsEnabledProvider),
  );
  ref.listen<bool>(
    soundEffectsEnabledProvider,
    (bool? previous, bool next) {
      engine.enabled = next;
    },
  );
  ref.onDispose(() {
    unawaited(engine.dispose());
  });
  return engine;
});

/// Low-level playback contract abstracted so [CapsuleSoundEngine] stays
/// testable without platform audio channels.
abstract class CapsuleAudioBackend {
  /// Plays a PCM WAV payload [wavBytes] at normalized [volume] (`0.0..1.0`).
  Future<void> playWavBytes(Uint8List wavBytes, {required double volume});

  /// Releases any underlying native audio resources.
  Future<void> dispose();
}

/// Default `audioplayers` polyphonic pool backend using platform WAV sources and
/// `mixWithOthers` audio focus so capsule sounds never interrupt music.
class AudioPlayersCapsuleBackend implements CapsuleAudioBackend {
  /// Creates an [AudioPlayersCapsuleBackend] with [poolSize] reusable slots.
  AudioPlayersCapsuleBackend({this.poolSize = 4});

  /// Number of concurrent audio player slots in the round-robin pool.
  final int poolSize;

  final List<AudioPlayer> _players = <AudioPlayer>[];
  final WavSources _sources = WavSources();
  final Set<AudioPlayer> _loading = <AudioPlayer>{};
  int _cursor = 0;
  Future<void>? _initFuture;
  bool _disposed = false;

  Future<void> _ensureInitialized() {
    if (_disposed) {
      return Future<void>.value();
    }
    return _initFuture ??= _initializePool();
  }

  Future<void> _initializePool() async {
    try {
      final AudioContext context = AudioContextConfig(
        focus: AudioContextConfigFocus.mixWithOthers,
      ).build();
      for (int i = 0; i < poolSize; i++) {
        if (_disposed) {
          return;
        }
        final AudioPlayer player = AudioPlayer(
          playerId: 'capsule_sfx_$i',
        );
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setAudioContext(context);
        if (_disposed) {
          await player.dispose();
          return;
        }
        _players.add(player);
      }
    } catch (error) {
      debugPrint('Capsule audio initialization failed: $error');
    }
  }

  @override
  Future<void> playWavBytes(
    Uint8List wavBytes, {
    required double volume,
  }) async {
    if (_disposed) {
      return;
    }
    await _ensureInitialized();
    if (_players.isEmpty || _disposed) {
      return;
    }
    if (_loading.length == _players.length) return;
    while (_loading.contains(_players[_cursor])) {
      _cursor = (_cursor + 1) % _players.length;
    }
    final AudioPlayer player = _players[_cursor];
    _cursor = (_cursor + 1) % _players.length;
    _loading.add(player);
    try {
      final Source source = await _sources.resolve(wavBytes);
      if (_disposed) return;
      // Android SoundPool has no completion event. Reset before replaying.
      if (source is DeviceFileSource && player.state == PlayerState.playing) {
        await player.stop();
      }
      if (_disposed) return;
      await player.play(
        source,
        volume: volume.clamp(0.0, 1.0),
        mode: PlayerMode.lowLatency,
      );
    } catch (error) {
      debugPrint('Capsule audio playback failed: $error');
    } finally {
      _loading.remove(player);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final AudioPlayer player in _players) {
      try {
        await player.dispose();
      } catch (_) {
        // Ignore platform disposal errors.
      }
    }
    _players.clear();
  }
}

/// Pure-Dart procedural PCM WAV synthesizer crafting crisp resin/acrylic
/// capsule collisions and precision Braun-inspired mechanical machine audio
/// with zero external binary dependencies.
class CapsuleSoundSynthesizer {
  /// Creates a [CapsuleSoundSynthesizer].
  const CapsuleSoundSynthesizer({this.sampleRate = 22050});

  /// Output PCM sample rate in Hz.
  final int sampleRate;

  /// Generates a short crisp resin-on-acrylic collision clink WAV with a
  /// tunable [pitchMultiplier] (`0.85..1.20`) for organic pitch variation.
  Uint8List buildCollisionClinkWav({
    double pitchMultiplier = 1.0,
    int seed = 11,
  }) {
    const double durationSec = 0.048;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    final double fBody = 580.0 * pitchMultiplier;
    final double fResin = 1480.0 * pitchMultiplier;
    final double fAcrylic = 2820.0 * pitchMultiplier;
    final double fSparkle = 4350.0 * pitchMultiplier;

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      final double attack = (t / 0.0012).clamp(0.0, 1.0);
      final double bodyEnv = math.exp(-t * 88.0);
      final double resinEnv = math.exp(-t * 115.0);
      final double acrylicEnv = math.exp(-t * 175.0);
      final double transientEnv = math.exp(-t * 480.0);

      final double tone =
          0.26 * bodyEnv * math.sin(2.0 * math.pi * fBody * t) +
          0.44 * resinEnv * math.sin(2.0 * math.pi * fResin * t + 0.35) +
          0.22 * acrylicEnv * math.sin(2.0 * math.pi * fAcrylic * t) +
          0.10 * transientEnv * math.sin(2.0 * math.pi * fSparkle * t) +
          0.14 * transientEnv * (rng.nextDouble() * 2.0 - 1.0);

      pcm[i] = (tone * attack).clamp(-0.96, 0.96);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a crisp multi-capsule shake rattle cascade WAV (~185ms) evoking
  /// smooth jelly capsules tumbling inside thick acrylic tubes.
  Uint8List buildShakeRattleWav({int seed = 29}) {
    const double durationSec = 0.185;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    const List<double> hitOffsetsSec = <double>[
      0.000,
      0.032,
      0.068,
      0.106,
      0.140,
    ];
    const List<double> hitPitches = <double>[0.94, 1.12, 0.88, 1.18, 1.02];
    const List<double> hitGains = <double>[0.62, 0.85, 0.72, 0.56, 0.42];

    for (int hit = 0; hit < hitOffsetsSec.length; hit++) {
      final int startIdx = (hitOffsetsSec[hit] * sampleRate).round();
      final int hitLen = (0.044 * sampleRate).round();
      final double pitch = hitPitches[hit];
      final double gain = hitGains[hit];

      for (int j = 0; j < hitLen; j++) {
        final int idx = startIdx + j;
        if (idx >= sampleCount) {
          break;
        }
        final double t = j / sampleRate;
        final double attack = (t / 0.0014).clamp(0.0, 1.0);
        final double env1 = math.exp(-t * 110.0);
        final double env2 = math.exp(-t * 180.0);
        final double noiseEnv = math.exp(-t * 420.0);

        final double sample =
            0.34 * env1 * math.sin(2.0 * math.pi * 1380.0 * pitch * t) +
            0.24 * env2 * math.sin(2.0 * math.pi * 2640.0 * pitch * t) +
            0.20 * env1 * math.sin(2.0 * math.pi * 540.0 * pitch * t) +
            0.12 * noiseEnv * (rng.nextDouble() * 2.0 - 1.0);

        pcm[idx] += sample * attack * gain;
      }
    }

    for (int i = 0; i < sampleCount; i++) {
      pcm[i] = pcm[i].clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a crisp rotary-knob mechanical ratchet detent click (~32ms).
  Uint8List buildKnobClickWav({int seed = 41}) {
    const double durationSec = 0.032;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      final double attack = (t / 0.0007).clamp(0.0, 1.0);
      final double detentEnv = math.exp(-t * 260.0);
      final double metalEnv = math.exp(-t * 360.0);
      final double housingEnv = math.exp(-t * 120.0);

      final double sample =
          0.32 * housingEnv * math.sin(2.0 * math.pi * 430.0 * t) +
          0.38 * detentEnv * math.sin(2.0 * math.pi * 1980.0 * t) +
          0.22 * metalEnv * math.sin(2.0 * math.pi * 3680.0 * t) +
          0.22 * metalEnv * (rng.nextDouble() * 2.0 - 1.0);

      pcm[i] = (sample * attack).clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a light upward "whoosh-pop" undo flight sound (~135ms) when a
  /// capsule arcs back from the catch tray into its acrylic tube.
  Uint8List buildCapsuleUndoWav() {
    const double durationSec = 0.135;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);

    double phase = 0.0;
    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      final double progress = (t / durationSec).clamp(0.0, 1.0);
      // Smooth upward pitch sweep 420Hz -> 1320Hz.
      final double freq = 420.0 * math.pow(3.15, progress).toDouble();
      phase += 2.0 * math.pi * freq / sampleRate;

      final double sweepEnv =
          math.sin(progress * math.pi) * math.exp(-progress * 0.9) * 0.52;
      double sample = sweepEnv * math.sin(phase);

      // Gentle pop chime at ~92ms as the capsule tucks into the tube top.
      if (t >= 0.088) {
        final double pt = t - 0.088;
        final double popAttack = (pt / 0.002).clamp(0.0, 1.0);
        final double popEnv = math.exp(-pt * 85.0) * popAttack;
        sample += 0.36 * popEnv * math.sin(2.0 * math.pi * 1560.0 * pt) +
            0.16 * popEnv * math.sin(2.0 * math.pi * 2340.0 * pt);
      }

      pcm[i] = sample.clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a tactile tray-flip latch + crisp two-note confirmation chime
  /// (~210ms) when committing expenses ("记下").
  Uint8List buildTrayCommitWav({int seed = 67}) {
    const double durationSec = 0.215;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      double sample = 0.0;

      // 0ms..55ms: mechanical catch-tray flip latch click.
      if (t < 0.060) {
        final double atk = (t / 0.0012).clamp(0.0, 1.0);
        final double lowEnv = math.exp(-t * 90.0) * atk;
        final double clackEnv = math.exp(-t * 240.0) * atk;
        sample += 0.32 * lowEnv * math.sin(2.0 * math.pi * 290.0 * t) +
            0.26 * clackEnv * math.sin(2.0 * math.pi * 880.0 * t) +
            0.12 * clackEnv * (rng.nextDouble() * 2.0 - 1.0);
      }

      // 42ms: warm confirmation note 1 (B5 = 987.77 Hz).
      if (t >= 0.042) {
        final double nt = t - 0.042;
        final double atk = (nt / 0.003).clamp(0.0, 1.0);
        final double env = math.exp(-nt * 28.0) * atk;
        sample += 0.26 * env * math.sin(2.0 * math.pi * 987.77 * nt) +
            0.09 * env * math.sin(2.0 * math.pi * 1975.53 * nt);
      }

      // 95ms: crisp fifth harmonic note 2 (E6 = 1318.51 Hz).
      if (t >= 0.095) {
        final double nt = t - 0.095;
        final double atk = (nt / 0.003).clamp(0.0, 1.0);
        final double env = math.exp(-nt * 22.0) * atk;
        sample += 0.30 * env * math.sin(2.0 * math.pi * 1318.51 * nt) +
            0.10 * env * math.sin(2.0 * math.pi * 2637.02 * nt);
      }

      pcm[i] = sample.clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a frosted escrow peel-unseal + rapid 3-capsule pour sound
  /// (~230ms) when settling a fixed bill ("交了").
  Uint8List buildEscrowUnsealWav({int seed = 83}) {
    const double durationSec = 0.230;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    // 0..75ms: crisp frosted seal crack & release sweep.
    for (int i = 0; i < (0.080 * sampleRate).round(); i++) {
      final double t = i / sampleRate;
      final double atk = (t / 0.002).clamp(0.0, 1.0);
      final double env = math.exp(-t * 48.0) * atk;
      final double crackEnv = math.exp(-t * 190.0) * atk;
      pcm[i] += 0.24 * env * math.sin(2.0 * math.pi * (760.0 + t * 2400.0) * t) +
          0.18 * crackEnv * (rng.nextDouble() * 2.0 - 1.0);
    }

    // Staggered pour drops at 65ms, 110ms, 155ms.
    const List<double> dropTimes = <double>[0.065, 0.110, 0.155];
    const List<double> dropPitches = <double>[0.95, 1.08, 1.22];
    for (int d = 0; d < dropTimes.length; d++) {
      final int start = (dropTimes[d] * sampleRate).round();
      final int len = (0.055 * sampleRate).round();
      final double p = dropPitches[d];
      for (int j = 0; j < len; j++) {
        final int idx = start + j;
        if (idx >= sampleCount) {
          break;
        }
        final double t = j / sampleRate;
        final double atk = (t / 0.0014).clamp(0.0, 1.0);
        final double env = math.exp(-t * 92.0) * atk;
        pcm[idx] +=
            (0.32 * math.sin(2.0 * math.pi * 1360.0 * p * t) +
                    0.18 * math.sin(2.0 * math.pi * 2520.0 * p * t)) *
                env;
      }
    }

    for (int i = 0; i < sampleCount; i++) {
      pcm[i] = pcm[i].clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a crisp tactile mechanical keycap click (~24ms) for sculptural
  /// calculator digits with subtle [pitchMultiplier] variation.
  Uint8List buildCalcKeyWav({
    double pitchMultiplier = 1.0,
    int seed = 101,
  }) {
    const double durationSec = 0.026;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    final double fThock = 340.0 * pitchMultiplier;
    final double fStem = 1680.0 * pitchMultiplier;
    final double fSnap = 3420.0 * pitchMultiplier;

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      final double attack = (t / 0.0005).clamp(0.0, 1.0);
      final double thockEnv = math.exp(-t * 165.0);
      final double stemEnv = math.exp(-t * 310.0);
      final double snapEnv = math.exp(-t * 520.0);

      final double sample =
          0.36 * thockEnv * math.sin(2.0 * math.pi * fThock * t) +
          0.34 * stemEnv * math.sin(2.0 * math.pi * fStem * t + 0.2) +
          0.20 * snapEnv * math.sin(2.0 * math.pi * fSnap * t) +
          0.18 * snapEnv * (rng.nextDouble() * 2.0 - 1.0);

      pcm[i] = (sample * attack).clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a slightly heavier weighted mechanical key click (~30ms) for
  /// calculator operators (`+`, `-`, backspace) and quick chips.
  Uint8List buildCalcOperatorWav({int seed = 137}) {
    const double durationSec = 0.032;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      final double attack = (t / 0.0006).clamp(0.0, 1.0);
      final double bodyEnv = math.exp(-t * 130.0);
      final double clickEnv = math.exp(-t * 250.0);
      final double noiseEnv = math.exp(-t * 460.0);

      final double sample =
          0.42 * bodyEnv * math.sin(2.0 * math.pi * 275.0 * t) +
          0.32 * clickEnv * math.sin(2.0 * math.pi * 1320.0 * t) +
          0.16 * noiseEnv * math.sin(2.0 * math.pi * 2860.0 * t) +
          0.16 * noiseEnv * (rng.nextDouble() * 2.0 - 1.0);

      pcm[i] = (sample * attack).clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  /// Generates a crisp mechanical latch + soft harmonic confirmation tone
  /// (~52ms) for calculator `=` evaluation and `记下` confirm presses.
  Uint8List buildCalcConfirmWav({int seed = 151}) {
    const double durationSec = 0.052;
    final int sampleCount = (sampleRate * durationSec).round();
    final Float64List pcm = Float64List(sampleCount);
    final math.Random rng = math.Random(seed);

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      final double attack = (t / 0.0008).clamp(0.0, 1.0);
      final double latchEnv = math.exp(-t * 280.0);
      final double chimeEnv = math.exp(-t * 72.0);
      final double overtoneEnv = math.exp(-t * 115.0);

      final double sample =
          0.26 * latchEnv * math.sin(2.0 * math.pi * 410.0 * t) +
          0.36 * chimeEnv * math.sin(2.0 * math.pi * 660.0 * t) +
          0.24 * overtoneEnv * math.sin(2.0 * math.pi * 1320.0 * t) +
          0.14 * latchEnv * (rng.nextDouble() * 2.0 - 1.0);

      pcm[i] = (sample * attack).clamp(-0.95, 0.95);
    }

    return _encodeMono16BitWav(pcm, sampleRate);
  }

  static Uint8List _encodeMono16BitWav(Float64List samples, int sampleRate) {
    const int numChannels = 1;
    const int bitsPerSample = 16;
    const int bytesPerSample = bitsPerSample ~/ 8;
    final int dataSize = samples.length * bytesPerSample;
    final int totalSize = 44 + dataSize;

    final ByteData buffer = ByteData(totalSize);
    void writeAscii(int offset, String value) {
      for (int i = 0; i < value.length; i++) {
        buffer.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    buffer.setUint32(4, totalSize - 8, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little);
    buffer.setUint16(22, numChannels, Endian.little);
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(
      28,
      sampleRate * numChannels * bytesPerSample,
      Endian.little,
    );
    buffer.setUint16(32, numChannels * bytesPerSample, Endian.little);
    buffer.setUint16(34, bitsPerSample, Endian.little);
    writeAscii(36, 'data');
    buffer.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < samples.length; i++) {
      final int quantized = (samples[i].clamp(-1.0, 1.0) * 32767.0).round();
      buffer.setInt16(44 + i * 2, quantized, Endian.little);
    }

    return buffer.buffer.asUint8List();
  }
}

class _SynthesizedSoundBank {
  const _SynthesizedSoundBank({
    required this.clinkVariants,
    required this.calcKeyVariants,
    required this.calcOperatorWav,
    required this.calcConfirmWav,
    required this.shakeRattleWav,
    required this.knobClickWav,
    required this.capsuleUndoWav,
    required this.trayCommitWav,
    required this.escrowUnsealWav,
  });

  factory _SynthesizedSoundBank.build(CapsuleSoundSynthesizer synthesizer) {
    return _SynthesizedSoundBank(
      clinkVariants: <Uint8List>[
        synthesizer.buildCollisionClinkWav(pitchMultiplier: 0.90),
        synthesizer.buildCollisionClinkWav(seed: 23),
        synthesizer.buildCollisionClinkWav(pitchMultiplier: 1.09, seed: 37),
        synthesizer.buildCollisionClinkWav(pitchMultiplier: 1.18, seed: 53),
      ],
      calcKeyVariants: <Uint8List>[
        synthesizer.buildCalcKeyWav(pitchMultiplier: 0.94),
        synthesizer.buildCalcKeyWav(seed: 109),
        synthesizer.buildCalcKeyWav(pitchMultiplier: 1.06, seed: 113),
        synthesizer.buildCalcKeyWav(pitchMultiplier: 1.12, seed: 127),
      ],
      calcOperatorWav: synthesizer.buildCalcOperatorWav(),
      calcConfirmWav: synthesizer.buildCalcConfirmWav(),
      shakeRattleWav: synthesizer.buildShakeRattleWav(seed: 71),
      knobClickWav: synthesizer.buildKnobClickWav(),
      capsuleUndoWav: synthesizer.buildCapsuleUndoWav(),
      trayCommitWav: synthesizer.buildTrayCommitWav(),
      escrowUnsealWav: synthesizer.buildEscrowUnsealWav(),
    );
  }

  final List<Uint8List> clinkVariants;
  final List<Uint8List> calcKeyVariants;
  final Uint8List calcOperatorWav;
  final Uint8List calcConfirmWav;
  final Uint8List shakeRattleWav;
  final Uint8List knobClickWav;
  final Uint8List capsuleUndoWav;
  final Uint8List trayCommitWav;
  final Uint8List escrowUnsealWav;
}

/// Manages rate-limited, velocity-sensitive capsule collision and mechanical
/// interaction sound effects for the CAPSULE Ledger machine.
class CapsuleSoundEngine {
  /// Creates a [CapsuleSoundEngine].
  factory CapsuleSoundEngine({
    CapsuleAudioBackend? backend,
    CapsuleSoundSynthesizer synthesizer = const CapsuleSoundSynthesizer(),
    DateTime Function()? clock,
    bool enabled = true,
  }) {
    final _SynthesizedSoundBank bank = synthesizer.sampleRate == 22050
        ? (_defaultSoundBank ??= _SynthesizedSoundBank.build(synthesizer))
        : _SynthesizedSoundBank.build(synthesizer);
    return CapsuleSoundEngine._(
      backend: backend ?? AudioPlayersCapsuleBackend(),
      clock: clock ?? DateTime.now,
      bank: bank,
      enabled: enabled,
    );
  }

  CapsuleSoundEngine._({
    required CapsuleAudioBackend backend,
    required DateTime Function() clock,
    required _SynthesizedSoundBank bank,
    required this.enabled,
  })  : _backend = backend,
        _clock = clock,
        _clinkVariants = bank.clinkVariants,
        _calcKeyVariants = bank.calcKeyVariants,
        _calcOperatorWav = bank.calcOperatorWav,
        _calcConfirmWav = bank.calcConfirmWav,
        _shakeRattleWav = bank.shakeRattleWav,
        _knobClickWav = bank.knobClickWav,
        _capsuleUndoWav = bank.capsuleUndoWav,
        _trayCommitWav = bank.trayCommitWav,
        _escrowUnsealWav = bank.escrowUnsealWav;

  static _SynthesizedSoundBank? _defaultSoundBank;

  static const int _collisionCooldownMs = 65;
  static const int _shakeCooldownMs = 280;
  static const int _knobCooldownMs = 45;
  static const int _calcKeyCooldownMs = 22;

  final CapsuleAudioBackend _backend;
  final DateTime Function() _clock;
  final List<Uint8List> _clinkVariants;
  final List<Uint8List> _calcKeyVariants;
  final Uint8List _calcOperatorWav;
  final Uint8List _calcConfirmWav;
  final Uint8List _shakeRattleWav;
  final Uint8List _knobClickWav;
  final Uint8List _capsuleUndoWav;
  final Uint8List _trayCommitWav;
  final Uint8List _escrowUnsealWav;

  /// Whether sound output is currently enabled.
  bool enabled;

  DateTime? _lastCollisionAt;
  DateTime? _lastShakeAt;
  DateTime? _lastKnobAt;
  DateTime? _lastCalcKeyAt;
  int _variantCursor = 0;
  int _calcKeyCursor = 0;

  /// Plays a velocity-scaled resin/acrylic collision clink if [enabled] is
  /// `true` and the collision cooldown window has elapsed.
  void playCollision(double intensity) {
    if (!enabled || intensity < 0.08) {
      return;
    }
    final DateTime now = _clock();
    if (_lastCollisionAt != null &&
        now.difference(_lastCollisionAt!).inMilliseconds <
            _collisionCooldownMs) {
      return;
    }
    _lastCollisionAt = now;

    final double clamped = intensity.clamp(0.08, 1.0);
    final double volume = 0.16 + clamped * 0.64;
    final Uint8List payload =
        _clinkVariants[_variantCursor % _clinkVariants.length];
    _variantCursor = (_variantCursor + 1) % _clinkVariants.length;

    unawaited(_backend.playWavBytes(payload, volume: volume));
  }

  /// Plays a multi-capsule acrylic rattle sound when the user shakes the phone.
  void playShake({double intensity = 1.0}) {
    if (!enabled) {
      return;
    }
    final DateTime now = _clock();
    if (_lastShakeAt != null &&
        now.difference(_lastShakeAt!).inMilliseconds < _shakeCooldownMs) {
      return;
    }
    _lastShakeAt = now;

    final double clamped = intensity.clamp(0.25, 1.5);
    final double volume = (0.36 + (clamped / 1.5) * 0.48).clamp(0.2, 0.88);
    unawaited(_backend.playWavBytes(_shakeRattleWav, volume: volume));
  }

  /// Plays a crisp mechanical rotary-knob click when dispensing a capsule.
  void playKnobClick() {
    if (!enabled) {
      return;
    }
    final DateTime now = _clock();
    if (_lastKnobAt != null &&
        now.difference(_lastKnobAt!).inMilliseconds < _knobCooldownMs) {
      return;
    }
    _lastKnobAt = now;
    unawaited(_backend.playWavBytes(_knobClickWav, volume: 0.62));
  }

  /// Plays a light upward whoosh-pop when undoing a tray capsule back to its tube.
  void playCapsuleUndo() {
    if (!enabled) {
      return;
    }
    unawaited(_backend.playWavBytes(_capsuleUndoWav, volume: 0.58));
  }

  /// Plays the mechanical tray-flip latch + crisp confirmation chime on commit.
  void playTrayCommit() {
    if (!enabled) {
      return;
    }
    unawaited(_backend.playWavBytes(_trayCommitWav, volume: 0.68));
  }

  /// Plays the frosted escrow peel-unseal + pour sound when settling fixed bills.
  void playEscrowUnseal() {
    if (!enabled) {
      return;
    }
    unawaited(_backend.playWavBytes(_escrowUnsealWav, volume: 0.72));
  }

  /// Plays a crisp tactile keycap switch click for sculptural calculator digits.
  void playCalcDigit({String? keyToken}) {
    if (!enabled) {
      return;
    }
    final DateTime now = _clock();
    if (_lastCalcKeyAt != null &&
        now.difference(_lastCalcKeyAt!).inMilliseconds < _calcKeyCooldownMs) {
      return;
    }
    _lastCalcKeyAt = now;
    final int idx = keyToken != null && keyToken.isNotEmpty
        ? keyToken.codeUnitAt(0) % _calcKeyVariants.length
        : (_calcKeyCursor++ % _calcKeyVariants.length);
    unawaited(
      _backend.playWavBytes(_calcKeyVariants[idx], volume: 0.56),
    );
  }

  /// Plays a weighted mechanical detent click for calculator operators/utility keys.
  void playCalcOperator() {
    if (!enabled) {
      return;
    }
    final DateTime now = _clock();
    if (_lastCalcKeyAt != null &&
        now.difference(_lastCalcKeyAt!).inMilliseconds < _calcKeyCooldownMs) {
      return;
    }
    _lastCalcKeyAt = now;
    unawaited(_backend.playWavBytes(_calcOperatorWav, volume: 0.60));
  }

  /// Plays a resonant mechanical latch confirmation tone for `=` and `记下`.
  void playCalcConfirm() {
    if (!enabled) {
      return;
    }
    unawaited(_backend.playWavBytes(_calcConfirmWav, volume: 0.64));
  }

  /// Disposes the underlying audio backend.
  Future<void> dispose() => _backend.dispose();
}
