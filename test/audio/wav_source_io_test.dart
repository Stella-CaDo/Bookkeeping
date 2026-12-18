@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/wav_source_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const CapsuleSoundSynthesizer synth = CapsuleSoundSynthesizer();
  test('Android shares a complete local WAV across overlapping requests',
      () async {
    final Directory dir =
        await Directory.systemTemp.createTemp('capsule_test_');
    addTearDown(() => dir.delete(recursive: true));
    final WavSources sources = WavSources(
      android: true,
      cacheDirectory: () async => dir,
    );
    final Uint8List click = synth.buildKnobClickWav();
    final Future<Source> first = sources.resolve(click);
    expect(sources.resolve(click), same(first));
    final DeviceFileSource file = await first as DeviceFileSource;
    expect(file.path, endsWith('.wav'));
    expect(await File(file.path).readAsBytes(), orderedEquals(click));
    final DeviceFileSource other =
        await sources.resolve(synth.buildTrayCommitWav()) as DeviceFileSource;
    expect(other.path, isNot(file.path));
    expect(await sources.resolve(click), same(file));
  });

  test('Android retries a failed write without falling back to bytes',
      () async {
    final Directory dir =
        await Directory.systemTemp.createTemp('capsule_test_');
    addTearDown(() => dir.delete(recursive: true));
    int attempts = 0;
    final WavSources sources = WavSources(
      android: true,
      cacheDirectory: () async {
        if (attempts++ == 0) throw const FileSystemException();
        return dir;
      },
    );
    final Uint8List click = synth.buildKnobClickWav();
    await expectLater(
      sources.resolve(click),
      throwsA(isA<FileSystemException>()),
    );
    expect(await sources.resolve(click), isA<DeviceFileSource>());
  });

  test('other platforms keep byte playback', () async {
    final WavSources sources = WavSources(android: false);
    expect(
      await sources.resolve(synth.buildKnobClickWav()),
      isA<BytesSource>(),
    );
  });
}
