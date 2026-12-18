import 'dart:io';
import 'dart:ui' as ui;

import 'package:capsule_ledger/app/app.dart';
import 'package:capsule_ledger/app/startup/bite_audio.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Every bundled bite starts audibly within 20 ms', () async {
    for (int i = 0; i < 3; i++) {
      final data = await rootBundle.load('assets/audio/bite-$i.wav');
      // RIFF chunks may include metadata before the 24 kHz mono PCM.
      int offset = 12;
      while (data.getUint32(offset) != 0x64617461) {
        final length = data.getUint32(offset + 4, Endian.little);
        offset += 8 + length + (length & 1);
      }
      expect(data.getUint32(offset + 4, Endian.little), 8040 * 2);
      final samples =
          data.buffer.asInt16List(data.offsetInBytes + offset + 8, 480);
      expect(
        samples.any((sample) => sample.abs() > 2000),
        isTrue,
        reason: 'Silent bite $i',
      );
    }
  });
  for (final mode in ['normal', 'background', 'reduced', 'stall']) {
    testWidgets('Startup reveal $mode', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
      });
      tester.view.physicalSize =
          mode == 'normal' ? const Size(390, 844) : const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      if (mode == 'reduced') {
        tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      final audio = _RecordingAudio();
      final container = ProviderContainer(
        overrides: [
          biteAudioFactoryProvider.overrideWithValue(() => audio),
          ledgerStorageProvider.overrideWithValue(MemoryLedgerStorage()),
          ledgerClockProvider
              .overrideWithValue(() => DateTime(2026, 12, 12, 12)),
        ],
      );
      addTearDown(container.dispose);
      if (mode == 'normal') {
        container.read(soundEffectsEnabledProvider.notifier).setEnabled(false);
      }
      const capture = bool.fromEnvironment('CAPTURE_STARTUP');
      if (capture) {
        await tester.runAsync(() async {
          for (final entry in {
            'HarmonyOSSansSC': ['Regular', 'Medium', 'Bold']
                .map((s) => 'assets/fonts/HarmonyOS_Sans_SC_$s.ttf'),
            'MaterialIcons': ['fonts/MaterialIcons-Regular.otf'],
            'SpaceGrotesk': ['assets/fonts/SpaceGrotesk-Bold.ttf'],
          }.entries) {
            final loader = FontLoader(entry.key);
            for (final path in entry.value) {
              loader.addFont(rootBundle.load(path));
            }
            await loader.load();
          }
        });
      }
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: UncontrolledProviderScope(
            container: container,
            child: const CapsuleLedgerApp(showStartup: true),
          ),
        ),
      );
      final knob = find.byKey(const ValueKey<String>('rotary_knob_food'));
      final original = tester.element(knob);
      if (mode != 'reduced') {
        expect(knob.hitTestable(), findsNothing);
        if (mode == 'background') {
          await tester.pump(const Duration(milliseconds: 400));
          tester.binding
              .handleAppLifecycleStateChanged(AppLifecycleState.paused);
          tester.binding
              .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await tester.pump();
        } else {
          for (int i = 1; i <= 42; i++) {
            final stall = mode == 'stall' && [1, 16, 24].contains(i);
            await tester.pump(Duration(milliseconds: stall ? 650 : 50));
            if (mode == 'stall') {
              expect(
                audio.calls,
                [if (i >= 7) 0, if (i >= 16) 1, if (i >= 25) 2],
              );
              expect(audio.closed, i >= 33);
            }
            if (i <= 40) expect(knob.hitTestable(), findsNothing);
            if (capture &&
                mode == 'stall' &&
                [6, 7, 15, 16, 23, 24, 25, 26, 30, 34, 42].contains(i)) {
              await tester.runAsync(() async {
                final boundary = key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
                final image = await boundary.toImage();
                final data =
                    await image.toByteData(format: ui.ImageByteFormat.png);
                File('docs/startup-preview/sync_$i.png')
                    .writeAsBytesSync(data!.buffer.asUint8List());
                image.dispose();
              });
            }
          }
        }
      }
      expect(knob.hitTestable(), findsOneWidget);
      expect(tester.element(knob), same(original));
      if (mode == 'background') {
        expect(audio.closed, isTrue);
        expect(audio.calls, isEmpty);
      }
      if (mode == 'normal' || mode == 'reduced') {
        expect(audio.prepared, isFalse);
      }
      await tester.runAsync(
        () => container.read(activeThemeProvider.notifier).toggleLightDark(),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(knob.hitTestable(), findsOneWidget);
      await tester.tap(knob);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    });
  }
}

class _RecordingAudio implements BiteAudio {
  bool prepared = false;
  bool closed = false;
  final calls = <int>[];
  @override
  void prepare() {
    prepared = true;
  }

  @override
  void play(int index) {
    expect(prepared, isTrue);
    expect(closed, isFalse);
    calls.add(index);
  }

  @override
  void dispose() {
    closed = true;
  }
}
