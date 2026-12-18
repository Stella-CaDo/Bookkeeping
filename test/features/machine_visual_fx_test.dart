import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/features/capsule_machine/capsule_machine_shell.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_physics_world.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/capsule_rack_painter.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/rotary_knob_bar.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/split_flap_header.dart';
import 'package:capsule_ledger/shared/widgets/micro_grain_surface.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

BudgetCategory _makeCategory({
  required String id,
  required String name,
  required CapsuleColorKey colorKey,
  required int quotaMinor,
}) {
  return BudgetCategory(
    id: id,
    ledgerId: '2026-12',
    name: name,
    colorKey: colorKey,
    quota: Money.fromMinor(quotaMinor),
    sortOrder: 0,
  );
}

CapsuleTubeMetadata _makeTubeMeta({
  required BudgetCategory category,
  int spentMinor = 0,
  int unpaidEscrowMinor = 0,
}) {
  final int remainingMinor =
      category.quota.minorUnits - spentMinor - unpaidEscrowMinor;
  final bool isOverspent = remainingMinor < 0;
  return CapsuleTubeMetadata(
    category: category,
    balance: CategoryBalance(
      categoryId: category.id,
      quota: category.quota,
      unpaidEscrow: Money.fromMinor(unpaidEscrowMinor),
      spent: Money.fromMinor(spentMinor),
      remaining: Money.fromMinor(remainingMinor),
      isOverspent: isOverspent,
      overspendAmount:
          isOverspent ? Money.fromMinor(-remainingMinor) : Money.zero,
    ),
    escrowLabel: category.name,
    escrowDisplayAmount: Money.fromMinor(unpaidEscrowMinor),
  );
}

void main() {
  group('Item 5: Overspend pendulum math & crimson breathing glow', () {
    test('ambient sway stays within ±4° and wraps seamlessly at 12s', () {
      double maxAbs = 0.0;
      bool sawPositive = false;
      bool sawNegative = false;

      for (int i = 0; i <= 240; i++) {
        final double t = i * (kOverspendAmbientLoopSec / 240.0);
        final double angle = computeOverspendPendulumAngleRad(
          tiltX: 0.0,
          ambientTimeSec: t,
        );
        maxAbs = math.max(maxAbs, angle.abs());
        if (angle > 0.01) {
          sawPositive = true;
        }
        if (angle < -0.01) {
          sawNegative = true;
        }
      }

      expect(sawPositive, isTrue);
      expect(sawNegative, isTrue);
      expect(maxAbs, lessThanOrEqualTo(kOverspendAmbientSwayMaxRad + 1e-9));
      expect(maxAbs, greaterThan(kOverspendAmbientSwayMaxRad * 0.75));

      final double startAngle = computeOverspendPendulumAngleRad(
        tiltX: 0.25,
        ambientTimeSec: 0.0,
      );
      final double loopEndAngle = computeOverspendPendulumAngleRad(
        tiltX: 0.25,
        ambientTimeSec: kOverspendAmbientLoopSec,
      );
      expect(loopEndAngle, closeTo(startAngle, 1e-9));
    });

    test('tiltX adds up to ±12° with physical direction and shake amplifies swing', () {
      final double rightTilt = computeOverspendPendulumAngleRad(
        tiltX: 1.0,
        ambientTimeSec: 0.0,
      );
      final double leftTilt = computeOverspendPendulumAngleRad(
        tiltX: -1.0,
        ambientTimeSec: 0.0,
      );

      expect(rightTilt, closeTo(-kOverspendTiltMaxRad, 1e-9));
      expect(leftTilt, closeTo(kOverspendTiltMaxRad, 1e-9));

      double maxCalm = 0.0;
      double maxShaken = 0.0;
      for (int i = 0; i < 120; i++) {
        final double t = i * 0.05;
        maxCalm = math.max(
          maxCalm,
          computeOverspendPendulumAngleRad(
            tiltX: 0.0,
            ambientTimeSec: t,
          ).abs(),
        );
        maxShaken = math.max(
          maxShaken,
          computeOverspendPendulumAngleRad(
            tiltX: 0.0,
            ambientTimeSec: t,
            shakeBoost: 1.0,
          ).abs(),
        );
      }

      expect(maxShaken, greaterThan(maxCalm * 1.6));
      expect(maxShaken, lessThanOrEqualTo(kOverspendPendulumClampRad));
    });

    test('disableAnimations freezes ambient sway and holds static breathing glow', () {
      final double a0 = computeOverspendPendulumAngleRad(
        tiltX: 0.5,
        ambientTimeSec: 0.0,
        shakeBoost: 1.0,
        disableAnimations: true,
      );
      final double a1 = computeOverspendPendulumAngleRad(
        tiltX: 0.5,
        ambientTimeSec: 3.7,
        shakeBoost: 1.0,
        disableAnimations: true,
      );
      expect(a0, closeTo(-0.5 * kOverspendTiltMaxRad, 1e-9));
      expect(a1, closeTo(a0, 1e-9));

      final double b0 = computeOverspendBreathingIntensity(
        ambientTimeSec: 0.0,
        disableAnimations: true,
      );
      final double b1 = computeOverspendBreathingIntensity(
        ambientTimeSec: 4.5,
        disableAnimations: true,
      );
      expect(b0, closeTo(0.42, 1e-9));
      expect(b1, closeTo(b0, 1e-9));
    });

    test('breathing glow oscillates smoothly within [0.26, 1.0] and loops seamlessly', () {
      double minVal = 2.0;
      double maxVal = 0.0;
      for (int i = 0; i <= 240; i++) {
        final double t = i * (kOverspendAmbientLoopSec / 240.0);
        final double v = computeOverspendBreathingIntensity(ambientTimeSec: t);
        minVal = math.min(minVal, v);
        maxVal = math.max(maxVal, v);
      }

      expect(minVal, closeTo(0.26, 0.01));
      expect(maxVal, closeTo(1.0, 0.01));

      final double start =
          computeOverspendBreathingIntensity(ambientTimeSec: 0.0);
      final double end = computeOverspendBreathingIntensity(
        ambientTimeSec: kOverspendAmbientLoopSec,
      );
      expect(end, closeTo(start, 1e-9));
    });
  });

  group('Item 6: Rotary knob light-sweep & bottom nozzle flash glow', () {
    test('computeKnobLightSweepArc rotates clockwise with easeOutCubic and fades cleanly', () {
      final KnobLightSweepArc atStart = computeKnobLightSweepArc(0.0);
      final KnobLightSweepArc early = computeKnobLightSweepArc(0.18);
      final KnobLightSweepArc mid = computeKnobLightSweepArc(0.45);
      final KnobLightSweepArc late = computeKnobLightSweepArc(0.82);
      final KnobLightSweepArc atEnd = computeKnobLightSweepArc(1.0);

      expect(atStart.isVisible, isFalse);
      expect(atStart.opacity, 0.0);
      expect(atEnd.isVisible, isFalse);
      expect(atEnd.opacity, 0.0);

      expect(early.isVisible, isTrue);
      expect(mid.isVisible, isTrue);
      expect(late.isVisible, isTrue);

      // Clockwise angular progression & smooth fade-out tail.
      expect(mid.startAngleRad, greaterThan(early.startAngleRad));
      expect(late.startAngleRad, greaterThan(mid.startAngleRad));
      expect(early.opacity, greaterThan(mid.opacity));
      expect(mid.opacity, greaterThan(late.opacity));
    });

    test('computeNozzleFlashIntensity peaks swiftly and eases out to zero', () {
      expect(computeNozzleFlashIntensity(0.0), 0.0);
      expect(computeNozzleFlashIntensity(1.0), 0.0);

      final double peak = computeNozzleFlashIntensity(0.12);
      final double mid = computeNozzleFlashIntensity(0.45);
      final double tail = computeNozzleFlashIntensity(0.85);

      expect(peak, closeTo(1.0, 1e-6));
      expect(mid, greaterThan(0.0));
      expect(mid, lessThan(peak));
      expect(tail, greaterThan(0.0));
      expect(tail, lessThan(mid));
    });

    testWidgets('tapping rotary knob triggers dispense and light-sweep in both themes',
        (WidgetTester tester) async {
      final BudgetCategory food = _makeCategory(
        id: 'food',
        name: '吃饭',
        colorKey: CapsuleColorKey.peach,
        quotaMinor: 50000,
      );
      final List<String> dispensed = <String>[];

      for (final ThemeManifest manifest in <ThemeManifest>[
        BuiltInThemeManifests.capsuleLight,
        BuiltInThemeManifests.capsuleDark,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: RotaryKnobBar(
                    manifest: manifest,
                    items: <RotaryKnobItem>[
                      RotaryKnobItem(
                        category: food,
                        remaining: const Money.fromMinor(32000),
                      ),
                    ],
                    onDispense: dispensed.add,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey<String>('rotary_knob_food')));
        await tester.pump(const Duration(milliseconds: 90));
        await tester.pump(const Duration(milliseconds: 140));
        await tester.pump(const Duration(milliseconds: 220));
        expect(tester.takeException(), isNull);
      }

      expect(dispensed, <String>['food', 'food']);
    });
  });

  group('Item 7: Escrow unseal frosted shard particle trajectory', () {
    test('defines 14-18 deterministic shards covering outward scatter and 3 variants', () {
      expect(kEscrowShardSpecs.length, inInclusiveRange(14, 18));

      final Set<int> variants = kEscrowShardSpecs
          .map((EscrowShardSpec s) => s.polygonVariant)
          .toSet();
      expect(variants, containsAll(<int>[0, 1, 2]));

      final bool hasLeft =
          kEscrowShardSpecs.any((EscrowShardSpec s) => s.vxPx < -20.0);
      final bool hasRight =
          kEscrowShardSpecs.any((EscrowShardSpec s) => s.vxPx > 20.0);
      expect(hasLeft, isTrue);
      expect(hasRight, isTrue);
    });

    test('evaluateEscrowShard is deterministic, rotates, drifts under gravity, and fades out', () {
      const Offset origin = Offset(30.0, 120.0);
      const Size blockSize = Size(44.0, 76.0);

      for (final EscrowShardSpec spec in kEscrowShardSpecs) {
        final EscrowShardState start = evaluateEscrowShard(
          spec: spec,
          progress: 0.0,
          origin: origin,
          blockSize: blockSize,
        );
        final EscrowShardState early = evaluateEscrowShard(
          spec: spec,
          progress: 0.20,
          origin: origin,
          blockSize: blockSize,
        );
        final EscrowShardState mid = evaluateEscrowShard(
          spec: spec,
          progress: 0.45,
          origin: origin,
          blockSize: blockSize,
        );
        final EscrowShardState late = evaluateEscrowShard(
          spec: spec,
          progress: 0.90,
          origin: origin,
          blockSize: blockSize,
        );
        final EscrowShardState end = evaluateEscrowShard(
          spec: spec,
          progress: 1.0,
          origin: origin,
          blockSize: blockSize,
        );
        final EscrowShardState midRepeat = evaluateEscrowShard(
          spec: spec,
          progress: 0.45,
          origin: origin,
          blockSize: blockSize,
        );

        // Deterministic.
        expect(midRepeat.position, mid.position);
        expect(midRepeat.angleRad, mid.angleRad);
        expect(midRepeat.opacity, mid.opacity);

        // Clean invisible endpoints, visible mid-flight, fading late.
        expect(start.isVisible, isFalse);
        expect(end.isVisible, isFalse);
        expect(early.isVisible, isTrue);
        expect(mid.isVisible, isTrue);
        expect(late.opacity, lessThan(early.opacity));

        // Gentle gravity drift pulls every shard downward in second half.
        expect(late.position.dy, greaterThan(mid.position.dy));

        // Rotates cleanly along flight.
        expect((late.angleRad - early.angleRad).abs(), greaterThan(0.5));
      }
    });
  });

  group('Item 8: MicroGrainBackdrop procedural ceramic/obsidian surface', () {
    test('MicroGrainPainter precomputes deterministic speckles and repaints only on changes', () {
      expect(MicroGrainPainter.specklesPerTile, greaterThan(150));

      const MicroGrainPainter lightA = MicroGrainPainter(
        baseColor: Color(0xFFF3F2EE),
        isDark: false,
      );
      const MicroGrainPainter lightB = MicroGrainPainter(
        baseColor: Color(0xFFF3F2EE),
        isDark: false,
      );
      const MicroGrainPainter darkA = MicroGrainPainter(
        baseColor: Color(0xFF0F1116),
        isDark: true,
      );

      expect(lightA.shouldRepaint(lightB), isFalse);
      expect(lightA.shouldRepaint(darkA), isTrue);
    });

    testWidgets('renders MicroGrainBackdrop cleanly in light and dark themes',
        (WidgetTester tester) async {
      for (final ThemeManifest manifest in <ThemeManifest>[
        BuiltInThemeManifests.capsuleLight,
        BuiltInThemeManifests.capsuleDark,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MicroGrainBackdrop(
                key: const ValueKey<String>('test_grain_backdrop'),
                baseColor: manifest.palette.background,
                isDark: manifest.isDark,
                child: const Center(child: Text('CAPSULE')),
              ),
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey<String>('test_grain_backdrop')),
          findsOneWidget,
        );
        expect(find.text('CAPSULE'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('test_grain_backdrop')),
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('CapsuleRackPainter & CapsuleMachineShell visual FX integration', () {
    test('CapsuleRackPainter.shouldRepaint detects visual FX updates accurately', () {
      final BudgetCategory food = _makeCategory(
        id: 'food',
        name: '吃饭',
        colorKey: CapsuleColorKey.peach,
        quotaMinor: 50000,
      );
      final List<CapsuleTubeMetadata> tubes = <CapsuleTubeMetadata>[
        _makeTubeMeta(category: food, spentMinor: 62000),
      ];
      const CapsuleSimulationSnapshot emptySnap =
          CapsuleSimulationSnapshot.empty();

      final CapsuleRackPainter base = CapsuleRackPainter(
        manifest: BuiltInThemeManifests.capsuleLight,
        tubes: tubes,
        snapshot: emptySnap,
        ambientTimeSec: 1.0,
        nozzleFlashByCategoryId: const <String, double>{'food': 0.5},
        escrowShardProgressByCategoryId: const <String, double>{'food': 0.3},
      );
      final CapsuleRackPainter same = CapsuleRackPainter(
        manifest: BuiltInThemeManifests.capsuleLight,
        tubes: tubes,
        snapshot: emptySnap,
        ambientTimeSec: 1.0,
        nozzleFlashByCategoryId: const <String, double>{'food': 0.5},
        escrowShardProgressByCategoryId: const <String, double>{'food': 0.3},
      );
      final CapsuleRackPainter diffAmbient = CapsuleRackPainter(
        manifest: BuiltInThemeManifests.capsuleLight,
        tubes: tubes,
        snapshot: emptySnap,
        ambientTimeSec: 1.25,
        nozzleFlashByCategoryId: const <String, double>{'food': 0.5},
        escrowShardProgressByCategoryId: const <String, double>{'food': 0.3},
      );
      final CapsuleRackPainter diffFlash = CapsuleRackPainter(
        manifest: BuiltInThemeManifests.capsuleLight,
        tubes: tubes,
        snapshot: emptySnap,
        ambientTimeSec: 1.0,
        nozzleFlashByCategoryId: const <String, double>{'food': 0.8},
        escrowShardProgressByCategoryId: const <String, double>{'food': 0.3},
      );
      final CapsuleRackPainter diffShards = CapsuleRackPainter(
        manifest: BuiltInThemeManifests.capsuleLight,
        tubes: tubes,
        snapshot: emptySnap,
        ambientTimeSec: 1.0,
        nozzleFlashByCategoryId: const <String, double>{'food': 0.5},
        escrowShardProgressByCategoryId: const <String, double>{'food': 0.6},
      );

      expect(base.shouldRepaint(same), isFalse);
      expect(base.shouldRepaint(diffAmbient), isTrue);
      expect(base.shouldRepaint(diffFlash), isTrue);
      expect(base.shouldRepaint(diffShards), isTrue);
    });

    testWidgets('CapsuleRackView renders overspend glow, nozzle flash & escrow shards in both themes',
        (WidgetTester tester) async {
      final BudgetCategory food = _makeCategory(
        id: 'food',
        name: '吃饭',
        colorKey: CapsuleColorKey.peach,
        quotaMinor: 50000,
      );
      final BudgetCategory daily = _makeCategory(
        id: 'daily',
        name: '日用',
        colorKey: CapsuleColorKey.sky,
        quotaMinor: 20000,
      );
      final List<CapsuleTubeMetadata> tubes = <CapsuleTubeMetadata>[
        _makeTubeMeta(category: food, spentMinor: 68800),
        _makeTubeMeta(category: daily, unpaidEscrowMinor: 5900),
      ];

      for (final ThemeManifest manifest in <ThemeManifest>[
        BuiltInThemeManifests.capsuleLight,
        BuiltInThemeManifests.capsuleDark,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: CapsuleRackView(
                  manifest: manifest,
                  tubes: tubes,
                  snapshot: const CapsuleSimulationSnapshot.empty(),
                  height: 260,
                  ambientTimeSec: 2.3,
                  pendulumShakeBoost: 0.7,
                  nozzleFlashByCategoryId: const <String, double>{'food': 0.85},
                  escrowShardProgressByCategoryId: const <String, double>{
                    'daily': 0.35,
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('CapsuleMachineShell wires MicroGrainBackdrop, nozzle flash, shake & escrow shards cleanly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final GlobalKey<CapsuleMachineShellState> shellKey =
          GlobalKey<CapsuleMachineShellState>();
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          ledgerStorageProvider.overrideWithValue(MemoryLedgerStorage()),
        ],
      );
      addTearDown(container.dispose);
      container.read(stage1MachineControllerProvider.notifier).addFixedBill(
            categoryId: 'daily',
            title: '话费宽带',
            amount: const Money.fromMajor(59),
            dueDay: 15,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: CapsuleMachineShell(key: shellKey),
            ),
          ),
        ),
      );
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(
        find.byKey(const ValueKey<String>('machine_micro_grain_backdrop')),
        findsOneWidget,
      );

      // Tap knob -> triggers knob specular light-sweep + tube nozzle flash.
      await tester.tap(find.byKey(const ValueKey<String>('rotary_knob_food')));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      // Trigger shake -> triggers pendulum shake boost + physics impulse.
      shellKey.currentState!.triggerShake(intensity: 0.9, directionX: 0.4);
      for (int i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      // Tap frosted escrow block on 日用 & confirm 已支付 -> triggers multi-stage unseal + shard burst!
      await tester.tap(find.byKey(const ValueKey<String>('escrow_block_daily')));
      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final Finder payBtn =
          find.byKey(const ValueKey<String>('escrow_pay_button_daily'));
      await tester.ensureVisible(payBtn);
      await tester.tap(payBtn);
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(tester.takeException(), isNull);
    });

    testWidgets('CapsuleMachineShell respects 375x667 compact layout and disableAnimations',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ledgerStorageProvider.overrideWithValue(MemoryLedgerStorage()),
          ],
          child: const MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(375, 667),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: CapsuleMachineShell(),
              ),
            ),
          ),
        ),
      );
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(
        find.byKey(const ValueKey<String>('machine_micro_grain_backdrop')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('rotary_knob_food')));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(tester.takeException(), isNull);
    });
  });

  group('Visual & motion polish round (split-flap, quick-step, reverse undo, jelly pills)', () {
    testWidgets('SplitFlapHeader supports integer/decimal hierarchy & reverseFlip upward animation',
        (WidgetTester tester) async {
      Money amount = const Money(68352);
      bool reverse = false;
      late StateSetter update;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                update = setState;
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: SplitFlapHeader(
                    manifest: BuiltInThemeManifests.capsuleLight,
                    amount: amount,
                    reverseFlip: reverse,
                    ambientSheenPhase: 0.35,
                    pendingAmount: const Money.fromMajor(20),
                  ),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('683.52'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('header_pending_badge')), findsOneWidget);

      // Reverse flip when restoring balance via Undo.
      update(() {
        amount = const Money(70352);
        reverse = true;
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('703.52'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('RotaryKnobBar displays ¥xx/次 quick step and supports reverseTurnTokenByCategoryId',
        (WidgetTester tester) async {
      final BudgetCategory food = _makeCategory(
        id: 'food',
        name: '吃饭',
        colorKey: CapsuleColorKey.peach,
        quotaMinor: 60000,
      );
      int reverseToken = 0;
      late StateSetter update;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                update = setState;
                return SizedBox(
                  width: 360,
                  child: RotaryKnobBar(
                    manifest: BuiltInThemeManifests.capsuleDark,
                    items: <RotaryKnobItem>[
                      RotaryKnobItem(
                        category: food,
                        remaining: const Money.fromMajor(350),
                        quickStep: const Money.fromMajor(20),
                      ),
                    ],
                    reverseTurnTokenByCategoryId: <String, int>{
                      'food': reverseToken,
                    },
                    onDispense: (_) {},
                  ),
                );
              },
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey<String>('rotary_step_food')), findsOneWidget);
      expect(find.text('¥20/次'), findsOneWidget);

      update(() => reverseToken = 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);
    });

    test('CapsulePhysicsWorld seeds elongated tilted pills and simplifies batch undo refills', () {
      final CapsulePhysicsWorld world = CapsulePhysicsWorld(
        manifest: BuiltInThemeManifests.capsuleLight,
      );
      world.configureTubes(
        const <TubePhysicsSpec>[
          TubePhysicsSpec(
            categoryId: 'food',
            colorKey: CapsuleColorKey.peach,
            capsuleCount: 6,
          ),
        ],
        preSettle: true,
      );

      final List<RenderedTubeCapsule> tubeCapsules =
          world.snapshot.capsulesForTube('food');
      expect(tubeCapsules.length, 6);
      expect(
        tubeCapsules.every((RenderedTubeCapsule c) => c.shape == CapsuleShapeKind.pill),
        isTrue,
      );
      expect(
        tubeCapsules.any((RenderedTubeCapsule c) => c.angle.abs() > 0.05),
        isTrue,
      );

      // Dispense 3 capsules and test simplified batch restore (no storm of flying capsules).
      for (int i = 0; i < 3; i++) {
        world.dispenseFromTube(
          categoryId: 'food',
          colorKey: CapsuleColorKey.peach,
          amount: const Money.fromMajor(20),
          nozzleXInTray: 60.0 + i * 20.0,
        );
      }
      expect(world.tubeCapsuleCount('food'), 3);

      world.restoreCapsulesToTubes(
        countByCategoryId: const <String, int>{'food': 3},
        colorByCategoryId: const <String, CapsuleColorKey>{
          'food': CapsuleColorKey.peach,
        },
        simplified: true,
      );
      expect(world.tubeCapsuleCount('food'), 6);
      expect(world.snapshot.flyingUndoCapsules, isEmpty);
    });
  });
}
