import 'dart:typed_data';

import 'package:capsule_ledger/app/app.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/sculptural_calculator_motion.dart';
import 'package:capsule_ledger/shared/widgets/capsule_date_picker.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingAudioBackend implements CapsuleAudioBackend {
  final List<(int byteLength, double volume)> calls = <(int, double)>[];

  @override
  Future<void> playWavBytes(
    Uint8List wavBytes, {
    required double volume,
  }) async {
    calls.add((wavBytes.length, volume));
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('SculpturalCalcMotion reference physics', () {
    test('preserves under-damped spring overshoot and settling behavior', () {
      expect(SculpturalCalcMotion.spring(0.0, 21.0, 0.42), 0.0);
      // Digit spring overshoots > 1.0 around peak (~0.16s) and settles near 1.0.
      final double peakDigit = SculpturalCalcMotion.spring(0.16, 21.0, 0.42);
      expect(peakDigit, greaterThan(1.05));
      final double settledDigit = SculpturalCalcMotion.spring(1.0, 21.0, 0.42);
      expect(settledDigit, closeTo(1.0, 0.02));

      // Result spring (w=17, z=0.36) has slightly deeper organic overshoot.
      final double peakResult = SculpturalCalcMotion.spring(0.20, 17.0, 0.36);
      expect(peakResult, greaterThan(1.10));

      // Shared-prefix shift spring (w=19, z=0.62) settles crisply.
      expect(
        SculpturalCalcMotion.spring(0.8, 19.0, 0.62),
        closeTo(1.0, 0.01),
      );
    });

    test('preserves key pressBump 60ms ramp, rebound oscillation, glow, and tilt decay', () {
      expect(SculpturalCalcMotion.pressBump(0.0), 0.0);
      expect(SculpturalCalcMotion.pressBump(0.03), closeTo(0.5, 1e-6));
      expect(SculpturalCalcMotion.pressBump(0.06), closeTo(1.0, 1e-6));
      // Negative rebound overshoot right after half-cycle (~0.06 + pi/15 ≈ 0.27s).
      expect(SculpturalCalcMotion.pressBump(0.27), lessThan(0.0));
      // Decays cleanly toward 0 by 1.2s.
      expect(SculpturalCalcMotion.pressBump(1.2).abs(), lessThan(0.01));

      expect(SculpturalCalcMotion.keyGlowAlpha(0.0), closeTo(0.16, 1e-6));
      expect(SculpturalCalcMotion.keyGlowAlpha(0.6), 0.0);
      expect(SculpturalCalcMotion.keyGlowRadius(0.0), 26.0);
      expect(SculpturalCalcMotion.keyGlowRadius(0.3), 42.0);

      expect(SculpturalCalcMotion.tiltSpringBack(0.01), greaterThan(0.9));
      expect(SculpturalCalcMotion.tiltSpringBack(3.1), 0.0);
    });
  });

  group('CapsuleSoundEngine calculator SFX', () {
    test('synthesizes valid WAV payloads and plays digit, operator, and confirm cues', () {
      DateTime now = DateTime(2026, 12, 15, 12);
      final _RecordingAudioBackend backend = _RecordingAudioBackend();
      final CapsuleSoundEngine engine = CapsuleSoundEngine(
        backend: backend,
        clock: () => now,
      );

      engine.playCalcDigit(keyToken: '1');
      now = now.add(const Duration(milliseconds: 30));
      engine.playCalcDigit(keyToken: '8');
      now = now.add(const Duration(milliseconds: 30));
      engine.playCalcOperator();
      now = now.add(const Duration(milliseconds: 30));
      engine.playCalcConfirm();

      expect(backend.calls.length, 4);
      for (final (int bytes, double vol) in backend.calls) {
        expect(bytes, greaterThan(44));
        expect(vol, inInclusiveRange(0.4, 0.8));
      }

      // Respects mute switch.
      engine.enabled = false;
      now = now.add(const Duration(milliseconds: 50));
      engine.playCalcDigit(keyToken: '5');
      engine.playCalcOperator();
      engine.playCalcConfirm();
      expect(backend.calls.length, 4);
    });
  });

  group('showCapsuleDatePicker', () {
    testWidgets('renders Chinese themed calendar sheet and returns selected DateTime', (
      WidgetTester tester,
    ) async {
      DateTime? picked;
      final DateTime refDate = DateTime(2026, 12, 15);

      await tester.pumpWidget(
        MaterialApp(
          home: DepthModalHost(
            child: Scaffold(
              body: Builder(
                builder: (BuildContext context) {
                  return Center(
                    child: ElevatedButton(
                      key: const ValueKey<String>('open_calendar'),
                      onPressed: () async {
                        picked = await showCapsuleDatePicker(
                          context,
                          manifest: BuiltInThemeManifests.capsuleDark,
                          initialDate: refDate,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2028, 12, 31),
                          referenceDate: refDate,
                        );
                      },
                      child: const Text('Open'),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('open_calendar')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('capsule_date_picker_sheet')),
        findsOneWidget,
      );
      expect(find.text('2026年12月'), findsOneWidget);
      expect(find.text('Select date'), findsNothing);
      expect(find.text('Cancel'), findsNothing);

      // Step to previous month (2026年11月) and select Nov 20.
      await tester.tap(
        find.byKey(const ValueKey<String>('date_picker_prev_month')),
      );
      await tester.pumpAndSettle();
      expect(find.text('2026年11月'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('date_picker_day_2026_11_20')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('date_picker_confirm')),
      );
      await tester.pumpAndSettle();

      expect(picked, DateTime(2026, 11, 20));
    });
  });

  group('Center-out radial theme reveal & gooey switchers', () {
    test('computeCenterRipple expands symmetrically from viewport center and finishes cleanly', () {
      const double w = 390.0;
      const double h = 844.0;
      final InkDropGeometry early = InkDropMotionSpec.computeCenterRipple(
        elapsedSec: 0.12,
        width: w,
        height: h,
        seed: 1.1,
      );
      expect(early.isFull, isFalse);
      expect(early.hasPool, isTrue);
      // Pool bounds must straddle the exact screen center (195, 422).
      expect(early.minX, lessThan(w * 0.5));
      expect(early.maxX, greaterThan(w * 0.5));
      expect(early.minY, lessThan(h * 0.5));
      expect(early.maxY, greaterThan(h * 0.5));

      final InkDropGeometry done = InkDropMotionSpec.computeCenterRipple(
        elapsedSec: InkDropMotionSpec.centerRadialDurationSec,
        width: w,
        height: h,
        seed: 1.1,
      );
      expect(done.isFull, isTrue);
    });

    testWidgets(
      'Ledger exposes all 6 scrollable categories including 其他, and Settings theme cards omit subtitles & trigger center ripple',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ledgerStorageProvider.overrideWithValue(MemoryLedgerStorage()),
            ],
            child: const CapsuleLedgerApp(),
          ),
        );
        for (int i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }

        // 1. Open Ledger tab and verify all 6 category filters (including 零食 & 其他) exist & scroll into view.
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_ledger')));
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(find.byKey(const ValueKey<String>('ledger_filter_all')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('ledger_filter_snack')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('ledger_filter_other')), findsOneWidget);

        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey<String>('ledger_filter_other'))),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const ValueKey<String>('ledger_filter_other')));
        for (int i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(
          find.byKey(const ValueKey<String>('ledger_gooey_filter_indicator')),
          findsOneWidget,
        );

        // 2. Open Settings tab: verify theme card subtitles are gone, gooey track is present,
        // and tapping another theme triggers the center-out radial reveal overlay.
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_settings')));
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(find.text('温润陶瓷'), findsNothing);
        expect(find.text('拉丝金属'), findsNothing);
        expect(find.text('棱镜折射'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('settings_theme_gooey_track')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey<String>('settings_theme_silver')));
        await tester.pump(const Duration(milliseconds: 40));
        expect(
          find.byKey(const ValueKey<String>('ink_drop_theme_overlay')),
          findsOneWidget,
        );

        // Advance past the 0.88s center radial transition.
        for (int i = 0; i < 42; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(
          find.byKey(const ValueKey<String>('ink_drop_theme_overlay')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
