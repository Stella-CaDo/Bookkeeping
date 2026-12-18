import 'dart:typed_data';

import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAudioBackend implements CapsuleAudioBackend {
  final List<({Uint8List bytes, double volume})> calls =
      <({Uint8List bytes, double volume})>[];
  bool disposed = false;

  @override
  Future<void> playWavBytes(
    Uint8List wavBytes, {
    required double volume,
  }) async {
    calls.add((bytes: wavBytes, volume: volume));
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  group('CapsuleSoundSynthesizer', () {
    test('builds valid 16-bit mono PCM WAV payloads for the complete mechanical SFX suite', () {
      const CapsuleSoundSynthesizer synth = CapsuleSoundSynthesizer();
      final List<Uint8List> allWavs = <Uint8List>[
        synth.buildCollisionClinkWav(),
        synth.buildShakeRattleWav(),
        synth.buildKnobClickWav(),
        synth.buildCapsuleUndoWav(),
        synth.buildTrayCommitWav(),
        synth.buildEscrowUnsealWav(),
      ];

      for (final Uint8List wav in allWavs) {
        expect(wav.length, greaterThan(44));
        expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
        expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
        expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');

        final ByteData view = ByteData.sublistView(wav);
        expect(view.getUint16(20, Endian.little), 1); // PCM
        expect(view.getUint16(22, Endian.little), 1); // Mono
        expect(view.getUint32(24, Endian.little), 22050);
        expect(view.getUint16(34, Endian.little), 16); // 16-bit

        bool hasSignal = false;
        for (int offset = 44; offset < wav.length - 1; offset += 2) {
          if (view.getInt16(offset, Endian.little).abs() > 200) {
            hasSignal = true;
            break;
          }
        }
        expect(hasSignal, isTrue);
      }
    });
  });

  group('CapsuleSoundEngine', () {
    test('throttles collisions/knobs, plays all mechanical cues, and respects mute', () async {
      DateTime fakeNow = DateTime(2026, 12, 13, 12);
      final _RecordingAudioBackend backend = _RecordingAudioBackend();
      final CapsuleSoundEngine engine = CapsuleSoundEngine(
        backend: backend,
        clock: () => fakeNow,
      );

      // Sub-threshold impact is ignored.
      engine.playCollision(0.02);
      expect(backend.calls, isEmpty);

      // First audible impact plays.
      engine.playCollision(0.25);
      expect(backend.calls, hasLength(1));
      final double softVolume = backend.calls.first.volume;

      // Second impact inside 65ms cooldown is throttled.
      fakeNow = fakeNow.add(const Duration(milliseconds: 30));
      engine.playCollision(0.95);
      expect(backend.calls, hasLength(1));

      // Impact after cooldown plays louder and rotates pitch variant.
      fakeNow = fakeNow.add(const Duration(milliseconds: 45));
      engine.playCollision(0.95);
      expect(backend.calls, hasLength(2));
      expect(backend.calls[1].volume, greaterThan(softVolume));
      expect(backend.calls[1].bytes, isNot(equals(backend.calls[0].bytes)));

      // Shake rattle obeys 280ms cooldown.
      engine.playShake(intensity: 1.1);
      expect(backend.calls, hasLength(3));
      fakeNow = fakeNow.add(const Duration(milliseconds: 120));
      engine.playShake(intensity: 1.1);
      expect(backend.calls, hasLength(3));
      fakeNow = fakeNow.add(const Duration(milliseconds: 200));
      engine.playShake();
      expect(backend.calls, hasLength(4));

      // Mechanical interaction cues: knob click, undo whoosh, commit flip, escrow unseal.
      engine.playKnobClick();
      expect(backend.calls, hasLength(5));
      fakeNow = fakeNow.add(const Duration(milliseconds: 20));
      engine.playKnobClick(); // Throttled inside 45ms.
      expect(backend.calls, hasLength(5));
      fakeNow = fakeNow.add(const Duration(milliseconds: 30));
      engine.playKnobClick();
      expect(backend.calls, hasLength(6));

      engine.playCapsuleUndo();
      engine.playTrayCommit();
      engine.playEscrowUnseal();
      expect(backend.calls, hasLength(9));

      // Muting suppresses every cue.
      engine.enabled = false;
      fakeNow = fakeNow.add(const Duration(seconds: 2));
      engine.playCollision(0.9);
      engine.playShake(intensity: 1.2);
      engine.playKnobClick();
      engine.playCapsuleUndo();
      engine.playTrayCommit();
      engine.playEscrowUnseal();
      expect(backend.calls, hasLength(9));

      await engine.dispose();
      expect(backend.disposed, isTrue);
    });
  });

  group('soundEffectsEnabledProvider persistence', () {
    test('persists sound toggle to LedgerStorage and hydrates on restart', () async {
      final MemoryLedgerStorage storage = MemoryLedgerStorage();
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          ledgerStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(soundEffectsEnabledProvider), isTrue);
      container.read(soundEffectsEnabledProvider.notifier).setEnabled(false);
      expect(container.read(soundEffectsEnabledProvider), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Fresh container hydrates persisted disabled state.
      final ProviderContainer restarted = ProviderContainer(
        overrides: <Override>[
          ledgerStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(restarted.dispose);
      restarted.read(soundEffectsEnabledProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(restarted.read(soundEffectsEnabledProvider), isFalse);
    });
  });
}
