import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/domain/services/ledger_analytics.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_physics_world.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/sample_ledger_fixtures.dart';

void main() {
  const double frameDt = 1.0 / 60.0;

  void stepFrames(CapsulePhysicsWorld world, int frames, {double dt = frameDt}) {
    for (int i = 0; i < frames; i++) {
      world.step(dt);
    }
  }

  CapsulePhysicsWorld createDecemberWorld() {
    final MonthlyBudgetSnapshot decSnapshot =
        SampleLedgerFixtures.buildDecemberSnapshot();
    const BudgetCalculator calculator = BudgetCalculator();
    final MonthlySummary decSummary = calculator.calculateMonthlySummary(
      snapshot: decSnapshot,
      referenceDate: SampleLedgerFixtures.referenceDate,
    );

    final CapsulePhysicsWorld world = CapsulePhysicsWorld(randomSeed: 7);
    world.loadMonthlySnapshot(
      snapshot: decSnapshot,
      summary: decSummary,
    );
    return world;
  }

  group('CapsulePhysicsWorld', () {
    test('seeds December ¥1,500 tubes with normalized counts and stacks within bounds', () {
      final CapsulePhysicsWorld world = createDecemberWorld();

      expect(world.tubeCapsuleCount('food'), 9);
      expect(world.tubeCapsuleCount('fruit'), 9);
      expect(world.tubeCapsuleCount('clothes'), 0);
      expect(world.tubeCapsuleCount('daily'), 6);
      expect(world.tubeCapsuleCount('snack'), 11);
      expect(world.tubeCapsuleCount('other'), 7);

      final CapsuleSimulationSnapshot initial = world.snapshot;
      expect(initial.escrowVisualForCategory('daily')?.isSettled, isFalse);
      expect(initial.escrowVisualForCategory('daily')?.unsealProgress, 0.0);
      expect(initial.pendulumForCategory('clothes'), isNotNull);

      stepFrames(world, 120);

      final CapsuleSimulationSnapshot settled = world.snapshot;
      for (final List<RenderedTubeCapsule> list in settled.tubeCapsules.values) {
        expect(list.length, lessThanOrEqualTo(16));
        for (final RenderedTubeCapsule capsule in list) {
          expect(capsule.x, inInclusiveRange(0.0, world.tubeWidth));
          expect(capsule.y, inInclusiveRange(0.0, world.tubeHeight));
          expect(capsule.x.isNaN, isFalse);
          expect(capsule.y.isNaN, isFalse);
        }
      }
    });

    test('dispenseFromTube removes bottom tube capsule and drops pill into tray', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      stepFrames(world, 120);

      final int beforeSnackCount = world.tubeCapsuleCount('snack');
      final double beforeAvgY = world.snapshot
              .capsulesForTube('snack')
              .map((RenderedTubeCapsule c) => c.y)
              .reduce((double a, double b) => a + b) /
          beforeSnackCount;

      final String trayId = world.dispenseFromTube(
        categoryId: 'snack',
        colorKey: CapsuleColorKey.lavender,
        amount: const Money.fromMajor(10),
        nozzleXInTray: 260.0,
      );

      expect(trayId, isNotEmpty);
      expect(world.tubeCapsuleCount('snack'), beforeSnackCount - 1);
      expect(world.snapshot.trayCapsules, hasLength(1));
      expect(world.snapshot.trayCapsules.single.id, trayId);
      expect(world.snapshot.trayCapsules.single.amount, const Money.fromMajor(10));
      expect(world.snapshot.trayCapsules.single.isEscrowDrop, isFalse);

      stepFrames(world, 90);

      final double afterAvgY = world.snapshot
              .capsulesForTube('snack')
              .map((RenderedTubeCapsule c) => c.y)
              .reduce((double a, double b) => a + b) /
          (beforeSnackCount - 1);
      expect(afterAvgY, greaterThan(beforeAvgY));

      final RenderedTrayCapsule restingPill = world.snapshot.trayCapsules.single;
      expect(restingPill.x, inInclusiveRange(0.0, world.trayWidth));
      expect(restingPill.y, greaterThan(world.trayHeight * 0.4));
      expect(restingPill.y, lessThanOrEqualTo(world.trayHeight));
    });

    test('dispenseExactDirectCommit drops transient capsule without disturbing pending pills', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      stepFrames(world, 90);

      final String pendingId = world.dispenseFromTube(
        categoryId: 'food',
        colorKey: CapsuleColorKey.peach,
        amount: const Money.fromMajor(20),
        nozzleXInTray: 40.0,
      );
      stepFrames(world, 60);
      expect(world.snapshot.trayCapsules, hasLength(1));

      final String directId = world.dispenseExactDirectCommit(
        categoryId: 'snack',
        colorKey: CapsuleColorKey.lavender,
        amount: Money.fromDecimalString('16.50'),
        nozzleXInTray: 240.0,
      );
      expect(directId, isNotEmpty);
      expect(world.snapshot.trayCapsules, hasLength(2));

      final RenderedTrayCapsule directCapsule = world.snapshot.trayCapsules
          .firstWhere((RenderedTrayCapsule c) => c.id == directId);
      expect(directCapsule.isTransientDirectCommit, isTrue);
      expect(
        world.hitTestTrayCapsule(Offset(directCapsule.x, directCapsule.y)),
        isNull,
      );

      // After ~1.0s the transient direct capsule fades and removes itself while
      // the staged pending capsule remains intact in the tray.
      stepFrames(world, 75);
      expect(world.snapshot.trayCapsules, hasLength(1));
      expect(world.snapshot.trayCapsules.single.id, pendingId);
    });

    test('removePendingTrayCapsuleImmediate and clearPendingTrayCapsules update tray & tubes cleanly', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      stepFrames(world, 60);

      final int initialFood = world.tubeCapsuleCount('food');
      final String id1 = world.dispenseFromTube(
        categoryId: 'food',
        colorKey: CapsuleColorKey.peach,
        amount: const Money.fromMajor(20),
        nozzleXInTray: 40.0,
      );
      world.dispenseFromTube(
        categoryId: 'food',
        colorKey: CapsuleColorKey.peach,
        amount: const Money.fromMajor(20),
        nozzleXInTray: 55.0,
      );
      expect(world.snapshot.trayCapsules, hasLength(2));

      expect(world.removePendingTrayCapsuleImmediate(id1), isTrue);
      expect(world.snapshot.trayCapsules, hasLength(1));
      expect(world.tubeCapsuleCount('food'), initialFood - 1);

      final int cleared = world.clearPendingTrayCapsules();
      expect(cleared, 1);
      expect(world.snapshot.trayCapsules, isEmpty);
      expect(world.tubeCapsuleCount('food'), initialFood);
    });

    test('hitTestTrayCapsule with tolerance and undoTrayCapsule 380ms Bezier restores tube', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      stepFrames(world, 120);

      final int initialSnackCount = world.tubeCapsuleCount('snack');
      final String trayId = world.dispenseFromTube(
        categoryId: 'snack',
        colorKey: CapsuleColorKey.lavender,
        amount: const Money.fromMajor(10),
        nozzleXInTray: 170.0,
      );
      stepFrames(world, 90);

      final RenderedTrayCapsule pill = world.snapshot.trayCapsules.single;

      final RenderedTrayCapsule? centerHit =
          world.hitTestTrayCapsule(Offset(pill.x, pill.y));
      expect(centerHit?.id, trayId);

      final double edgeOffset = pill.height * 0.5 + 4.0;
      final RenderedTrayCapsule? tolerantHit =
          world.hitTestTrayCapsule(Offset(pill.x, pill.y - edgeOffset));
      expect(tolerantHit?.id, trayId);

      expect(world.hitTestTrayCapsule(const Offset(5.0, 5.0)), isNull);

      const Offset startInStage = Offset(190.0, 680.0);
      const Offset tubeTopInStage = Offset(330.0, 220.0);
      final FlyingUndoCapsule? started = world.undoTrayCapsule(
        capsuleId: trayId,
        startInStage: startInStage,
        tubeTopInStage: tubeTopInStage,
      );
      expect(started, isNotNull);
      expect(world.snapshot.trayCapsules, isEmpty);
      expect(world.snapshot.flyingUndoCapsules, hasLength(1));

      stepFrames(world, 11);
      expect(world.snapshot.flyingUndoCapsules, hasLength(1));
      final FlyingUndoCapsule midFlight = world.snapshot.flyingUndoCapsules.single;
      expect(midFlight.progress, greaterThan(0.3));
      expect(midFlight.progress, lessThan(0.75));
      expect(midFlight.currentOffset.dy, lessThan(startInStage.dy));

      stepFrames(world, 15);
      expect(world.snapshot.flyingUndoCapsules, isEmpty);
      expect(world.tubeCapsuleCount('snack'), initialSnackCount);
    });

    test('startTrayCommitFlip animates 420ms, clears tray at midpoint, and resets to 0', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      stepFrames(world, 90);

      world.dispenseFromTube(
        categoryId: 'snack',
        colorKey: CapsuleColorKey.lavender,
        amount: const Money.fromMajor(10),
        nozzleXInTray: 120.0,
      );
      world.dispenseFromTube(
        categoryId: 'food',
        colorKey: CapsuleColorKey.peach,
        amount: const Money.fromMajor(20),
        nozzleXInTray: 200.0,
      );
      stepFrames(world, 60);
      expect(world.snapshot.trayCapsules, hasLength(2));

      world.startTrayCommitFlip();

      stepFrames(world, 6);
      expect(world.snapshot.trayFlipProgress, greaterThan(0.15));
      expect(world.snapshot.trayFlipProgress, lessThan(0.45));
      expect(world.snapshot.trayCapsules, hasLength(2));

      stepFrames(world, 9);
      expect(world.snapshot.trayFlipProgress, greaterThanOrEqualTo(0.5));
      expect(world.snapshot.trayCapsules, isEmpty);

      stepFrames(world, 13);
      expect(world.snapshot.trayFlipProgress, 0.0);
      expect(world.snapshot.trayCapsules, isEmpty);
    });

    test('setTilt wakes sleeping world and rolls tray capsule horizontally', () {
      final CapsulePhysicsWorld world = CapsulePhysicsWorld(randomSeed: 11);
      world.configureTubes(const <TubePhysicsSpec>[]);
      world.dispenseFromTube(
        categoryId: 'snack',
        colorKey: CapsuleColorKey.lavender,
        amount: const Money.fromMajor(10),
        nozzleXInTray: 170.0,
      );

      stepFrames(world, 240);
      expect(world.sleepState, PhysicsSleepState.sleeping);
      final double xBeforeTilt = world.snapshot.trayCapsules.single.x;

      world.setTilt(1.0);
      expect(world.sleepState, PhysicsSleepState.awake);
      expect(world.snapshot.tiltX, 1.0);

      stepFrames(world, 60);
      final double xAfterRightTilt = world.snapshot.trayCapsules.single.x;
      expect(xAfterRightTilt, greaterThan(xBeforeTilt + 25.0));
      expect(xAfterRightTilt, lessThanOrEqualTo(world.trayWidth));

      world.setTilt(-1.0);
      stepFrames(world, 90);
      final double xAfterLeftTilt = world.snapshot.trayCapsules.single.x;
      expect(xAfterLeftTilt, lessThan(xAfterRightTilt - 40.0));
      expect(xAfterLeftTilt, greaterThanOrEqualTo(0.0));
    });

    test('unsealEscrowAndPour caps active escrow rigid bodies strictly <= 16 without tunneling', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      stepFrames(world, 90);

      world.unsealEscrowAndPour(
        categoryId: 'daily',
        colorKey: CapsuleColorKey.sky,
        dropCount: 28,
        nozzleXInTray: 205.0,
      );

      int peakActiveEscrow = 0;
      bool sawIntermediateUnseal = false;
      bool sawFadingEscrow = false;

      for (int frame = 0; frame < 270; frame++) {
        final CapsuleSimulationSnapshot snap = world.step(frameDt);
        final int activeEscrow = world.activeEscrowDropCount;
        expect(activeEscrow, lessThanOrEqualTo(16));
        if (activeEscrow > peakActiveEscrow) {
          peakActiveEscrow = activeEscrow;
        }

        final EscrowPourVisual? dailyEscrow =
            snap.escrowVisualForCategory('daily');
        expect(dailyEscrow, isNotNull);
        expect(dailyEscrow!.isSettled, isTrue);
        if (dailyEscrow.unsealProgress > 0.1 &&
            dailyEscrow.unsealProgress < 0.9) {
          sawIntermediateUnseal = true;
        }

        for (final RenderedTrayCapsule pill in snap.trayCapsules) {
          expect(pill.x.isNaN, isFalse);
          expect(pill.y.isNaN, isFalse);
          expect(pill.x, inInclusiveRange(0.0, world.trayWidth));
          expect(pill.y, lessThanOrEqualTo(world.trayHeight));
          if (pill.isEscrowDrop && pill.opacity < 0.95) {
            sawFadingEscrow = true;
          }
          if (pill.isEscrowDrop) {
            expect(world.hitTestTrayCapsule(Offset(pill.x, pill.y)), isNull);
          }
        }
      }

      expect(peakActiveEscrow, 16);
      expect(sawIntermediateUnseal, isTrue);
      expect(sawFadingEscrow, isTrue);
      expect(
        world.snapshot.escrowVisualForCategory('daily')?.unsealProgress,
        1.0,
      );
      expect(world.activeEscrowDropCount, inInclusiveRange(14, 16));
      expect(world.sleepState, PhysicsSleepState.sleeping);
    });

    test('strict wall containment prevents escape and conserves counts across 12月 -> 11月 -> 12月', () {
      const BudgetCalculator calculator = BudgetCalculator();
      final MonthlyBudgetSnapshot decSnapshot =
          SampleLedgerFixtures.buildDecemberSnapshot();
      final MonthlySummary decSummary = calculator.calculateMonthlySummary(
        snapshot: decSnapshot,
        referenceDate: SampleLedgerFixtures.referenceDate,
      );
      final MonthlyBudgetSnapshot novSnapshot =
          SampleLedgerFixtures.buildNovemberSnapshot();
      final MonthlySummary novSummary = calculator.calculateMonthlySummary(
        snapshot: novSnapshot,
        referenceDate: SampleLedgerFixtures.referenceDate,
      );

      final CapsulePhysicsWorld world = CapsulePhysicsWorld();

      void assertAllTubesStrictlyContained() {
        final CapsuleSimulationSnapshot snap = world.snapshot;
        for (final List<RenderedTubeCapsule> list in snap.tubeCapsules.values) {
          for (final RenderedTubeCapsule c in list) {
            final double minX = c.shape == CapsuleShapeKind.pill
                ? 10.0
                : c.radius + 3.0;
            final double maxX = world.tubeWidth - minX;
            expect(c.x, inInclusiveRange(minX, maxX));
            expect(
              c.y,
              inInclusiveRange(c.radius, world.tubeHeight - c.radius * 0.8),
            );
          }
        }
      }

      world.loadMonthlySnapshot(
        snapshot: decSnapshot,
        summary: decSummary,
        preSettle: true,
      );
      assertAllTubesStrictlyContained();
      stepFrames(world, 95);
      assertAllTubesStrictlyContained();
      expect(world.sleepState, PhysicsSleepState.sleeping);
      expect(world.snapshot.activeRigidBodyCount, 42);

      world.loadMonthlySnapshot(
        snapshot: novSnapshot,
        summary: novSummary,
        preSettle: true,
      );
      stepFrames(world, 95);
      assertAllTubesStrictlyContained();
      expect(world.sleepState, PhysicsSleepState.sleeping);

      world.loadMonthlySnapshot(
        snapshot: decSnapshot,
        summary: decSummary,
        preSettle: true,
      );
      world.setTilt(1.0);
      stepFrames(world, 30);
      assertAllTubesStrictlyContained();
      world.setTilt(-1.0);
      stepFrames(world, 30);
      assertAllTubesStrictlyContained();
      world.setTilt(0.0);
      stepFrames(world, 120);
      assertAllTubesStrictlyContained();

      expect(world.tubeCapsuleCount('food'), 9);
      expect(world.tubeCapsuleCount('fruit'), 9);
      expect(world.tubeCapsuleCount('clothes'), 0);
      expect(world.tubeCapsuleCount('daily'), 6);
      expect(world.tubeCapsuleCount('snack'), 11);
      expect(world.tubeCapsuleCount('other'), 7);
      expect(world.snapshot.activeRigidBodyCount, 42);
      expect(world.sleepState, PhysicsSleepState.sleeping);
    });

    test('auto-sleep transitions awake -> settling -> sleeping after 500ms and halts world.stepDt', () {
      final CapsulePhysicsWorld world = CapsulePhysicsWorld(randomSeed: 3);
      world.configureTubes(
        const <TubePhysicsSpec>[
          TubePhysicsSpec(
            categoryId: 'daily',
            colorKey: CapsuleColorKey.sky,
            capsuleCount: 4,
          ),
        ],
      );

      expect(world.sleepState, PhysicsSleepState.awake);

      bool sawSettling = false;
      for (int i = 0; i < 300; i++) {
        world.step(frameDt);
        if (world.sleepState == PhysicsSleepState.settling) {
          sawSettling = true;
        }
        if (world.sleepState == PhysicsSleepState.sleeping) {
          break;
        }
      }

      expect(sawSettling, isTrue);
      expect(world.sleepState, PhysicsSleepState.sleeping);
      expect(world.snapshot.isSleeping, isTrue);

      final int frozenSteps = world.physicsStepCount;
      stepFrames(world, 40);
      expect(world.physicsStepCount, frozenSteps);

      world.wake();
      expect(world.sleepState, PhysicsSleepState.awake);
      world.step(frameDt);
      expect(world.physicsStepCount, greaterThan(frozenSteps));
    });

    test('overspend pendulum tag swings within +-22 degrees and damps to rest', () {
      final CapsulePhysicsWorld world = CapsulePhysicsWorld(randomSeed: 5);
      world.configureTubes(
        const <TubePhysicsSpec>[
          TubePhysicsSpec(
            categoryId: 'clothes',
            colorKey: CapsuleColorKey.rose,
            capsuleCount: 0,
            isOverspent: true,
          ),
        ],
      );

      world.nudgePendulum('clothes', impulse: 5.0);
      const double maxAllowedRad = 22.0 * math.pi / 180.0 + 1e-6;
      double peakAngle = 0.0;

      for (int i = 0; i < 300; i++) {
        final CapsuleSimulationSnapshot snap = world.step(frameDt);
        final PendulumTagState? tag = snap.pendulumForCategory('clothes');
        expect(tag, isNotNull);
        expect(tag!.angleRad.abs(), lessThanOrEqualTo(maxAllowedRad));
        if (tag.angleRad.abs() > peakAngle) {
          peakAngle = tag.angleRad.abs();
        }
      }

      expect(peakAngle, greaterThan(0.15));
      expect(
        world.snapshot.pendulumForCategory('clothes')!.angleRad.abs(),
        lessThan(0.02),
      );
      expect(world.sleepState, PhysicsSleepState.sleeping);
    });

    test('variable browser requestAnimationFrame dt jitter never explodes stacked tubes', () {
      const BudgetCalculator calculator = BudgetCalculator();
      final MonthlyBudgetSnapshot decSnapshot =
          SampleLedgerFixtures.buildDecemberSnapshot();
      final MonthlySummary decSummary = calculator.calculateMonthlySummary(
        snapshot: decSnapshot,
        referenceDate: SampleLedgerFixtures.referenceDate,
      );

      final CapsulePhysicsWorld world = CapsulePhysicsWorld();
      world.loadMonthlySnapshot(
        snapshot: decSnapshot,
        summary: decSummary,
        preSettle: true,
      );

      const List<double> jitterPattern = <double>[
        0.01674,
        0.01681,
        0.01668,
        0.01705,
        0.00834,
        0.01672,
        0.03341,
        0.01669,
      ];

      for (int i = 0; i < 120; i++) {
        world.step(jitterPattern[i % jitterPattern.length]);
      }

      expect(world.sleepState, PhysicsSleepState.sleeping);
      for (final List<RenderedTubeCapsule> list
          in world.snapshot.tubeCapsules.values) {
        for (final RenderedTubeCapsule c in list) {
          expect(c.y, greaterThan(115.0));
        }
      }
    });

    test('applyShakeImpulse bounces tube & tray capsules, swings pendulums, stays contained, and sleeps again', () {
      final CapsulePhysicsWorld world = createDecemberWorld();
      world.dispenseFromTube(
        categoryId: 'food',
        colorKey: CapsuleColorKey.peach,
        amount: const Money.fromMajor(20),
        nozzleXInTray: 120.0,
      );
      stepFrames(world, 180);
      expect(world.sleepState, PhysicsSleepState.sleeping);

      final double foodAvgYBefore = world.snapshot
              .capsulesForTube('food')
              .map((RenderedTubeCapsule c) => c.y)
              .reduce((double a, double b) => a + b) /
          world.tubeCapsuleCount('food');

      world.applyShakeImpulse(intensity: 1.1, directionX: 0.6);
      expect(world.sleepState, PhysicsSleepState.awake);

      double minFoodAvgY = foodAvgYBefore;
      double peakPendulumAngle = 0.0;
      for (int i = 0; i < 60; i++) {
        final CapsuleSimulationSnapshot snap = world.step(frameDt);
        final double avgY = snap
                .capsulesForTube('food')
                .map((RenderedTubeCapsule c) => c.y)
                .reduce((double a, double b) => a + b) /
            world.tubeCapsuleCount('food');
        if (avgY < minFoodAvgY) {
          minFoodAvgY = avgY;
        }
        final double angle =
            (snap.pendulumForCategory('clothes')?.angleRad ?? 0.0).abs();
        if (angle > peakPendulumAngle) {
          peakPendulumAngle = angle;
        }
        for (final List<RenderedTubeCapsule> list in snap.tubeCapsules.values) {
          for (final RenderedTubeCapsule c in list) {
            expect(c.x, inInclusiveRange(0.0, world.tubeWidth));
            expect(c.y, inInclusiveRange(0.0, world.tubeHeight));
          }
        }
        for (final RenderedTrayCapsule pill in snap.trayCapsules) {
          expect(pill.x, inInclusiveRange(0.0, world.trayWidth));
          expect(pill.y, lessThanOrEqualTo(world.trayHeight));
        }
      }

      // Capsules visibly bounced upward inside the tube and pendulum swung.
      expect(minFoodAvgY, lessThan(foodAvgYBefore - 6.0));
      expect(peakPendulumAngle, greaterThan(0.08));

      // After settling, world returns cleanly to sleeping with all bodies intact.
      stepFrames(world, 220);
      expect(world.sleepState, PhysicsSleepState.sleeping);
      expect(world.snapshot.trayCapsules, hasLength(1));
    });

    test('onCollisionImpact stays silent during preSettle and fires normalized intensity on real impacts', () {
      final List<double> impacts = <double>[];
      const BudgetCalculator calculator = BudgetCalculator();
      final MonthlyBudgetSnapshot decSnapshot =
          SampleLedgerFixtures.buildDecemberSnapshot();
      final MonthlySummary decSummary = calculator.calculateMonthlySummary(
        snapshot: decSnapshot,
        referenceDate: SampleLedgerFixtures.referenceDate,
      );

      final CapsulePhysicsWorld world = CapsulePhysicsWorld(
        randomSeed: 9,
        onCollisionImpact: impacts.add,
      );
      world.loadMonthlySnapshot(
        snapshot: decSnapshot,
        summary: decSummary,
        preSettle: true,
      );
      expect(impacts, isEmpty);

      world.dispenseFromTube(
        categoryId: 'snack',
        colorKey: CapsuleColorKey.lavender,
        amount: const Money.fromMajor(10),
        nozzleXInTray: 180.0,
      );
      stepFrames(world, 60);
      expect(impacts, isNotEmpty);
      for (final double intensity in impacts) {
        expect(intensity, inInclusiveRange(0.08, 1.0));
      }

      final int countAfterDrop = impacts.length;
      world.applyShakeImpulse();
      stepFrames(world, 60);
      expect(impacts.length, greaterThan(countAfterDrop));
    });
  });

  group('Stage1MachineController & LedgerAnalytics', () {
    final DateTime fixedToday = DateTime(2026, 12, 12, 10, 30);

    ProviderContainer createContainer({
      MemoryLedgerStorage? storage,
      DateTime Function()? clock,
    }) {
      return ProviderContainer(
        overrides: <Override>[
          ledgerStorageProvider
              .overrideWithValue(storage ?? MemoryLedgerStorage()),
          ledgerClockProvider.overrideWithValue(clock ?? () => fixedToday),
        ],
      );
    }

    test('initializes clean ¥1,500 6-category [prev, current, next] snapshots with zero demo data', () {
      final ProviderContainer container = createContainer();
      addTearDown(container.dispose);

      final Stage1MachineController controller =
          container.read(stage1MachineControllerProvider.notifier);

      final Stage1MachineState dec =
          container.read(stage1MachineControllerProvider);
      expect(dec.activeMonthIndex, 1);
      expect(dec.monthLabels, <String>['11月', '12月', '1月']);
      expect(
        dec.categories.map((BudgetCategory c) => c.name).toList(),
        <String>['吃饭', '水果', '衣物', '日用', '零食', '其他'],
      );
      expect(dec.activeSnapshot.totalBudget, const Money.fromMajor(1500));
      expect(dec.activeSnapshot.transactions, isEmpty);
      expect(dec.activeSnapshot.fixedBills, isEmpty);
      expect(dec.headerSpendableTotal, const Money.fromMajor(1500));
      expect(dec.remainingDays, 20);
      expect(dec.dailyAllowance, const Money.fromMajor(75));
      expect(dec.displayRemainingFor('food'), const Money.fromMajor(600));
      expect(dec.displayRemainingFor('fruit'), const Money.fromMajor(180));
      expect(dec.displayRemainingFor('clothes'), const Money.fromMajor(250));
      expect(dec.displayRemainingFor('daily'), const Money.fromMajor(220));
      expect(dec.displayRemainingFor('snack'), const Money.fromMajor(150));
      expect(dec.displayRemainingFor('other'), const Money.fromMajor(100));

      controller.switchMonth(0);
      final Stage1MachineState nov =
          container.read(stage1MachineControllerProvider);
      expect(nov.isPastMonth, isTrue);
      expect(nov.headerSpendableTotal, const Money.fromMajor(1500));

      controller.switchMonth(2);
      final Stage1MachineState jan =
          container.read(stage1MachineControllerProvider);
      expect(jan.isPastMonth, isFalse);
      expect(jan.isCurrentMonth, isFalse);
      expect(jan.headerSpendableTotal, const Money.fromMajor(1500));
    });

    test('realtime header sync, exact entry, post-commit undo, escrow settle, and persistence round-trip', () async {
      final MemoryLedgerStorage storage = MemoryLedgerStorage();
      final ProviderContainer container = createContainer(storage: storage);
      addTearDown(container.dispose);

      final Stage1MachineController controller =
          container.read(stage1MachineControllerProvider.notifier);

      controller.addFixedBill(
        categoryId: 'daily',
        title: '话费宽带',
        amount: const Money.fromMajor(59),
        dueDay: 15,
      );

      controller.dispenseQuickStep('food', capsuleId: 'cap_1');
      controller.dispenseQuickStep('food', capsuleId: 'cap_2');
      Stage1MachineState state =
          container.read(stage1MachineControllerProvider);
      expect(state.pendingTrayTotal, const Money.fromMajor(40));
      expect(state.displayRemainingFor('food'), const Money.fromMajor(560));
      expect(state.headerSpendableTotal, const Money.fromMajor(1401));
      expect(state.committedSpendableTotal, const Money.fromMajor(1441));

      controller.addExactTransaction(
        categoryId: 'snack',
        amount: Money.fromDecimalString('16.50'),
        occurredAt: DateTime(2026, 12, 12, 16),
        note: '珍珠奶茶',
      );
      state = container.read(stage1MachineControllerProvider);
      expect(state.pendingTrayEntries, hasLength(2));
      expect(state.committedSpendableTotal, Money.fromDecimalString('1424.50'));
      expect(state.headerSpendableTotal, Money.fromDecimalString('1384.50'));
      expect(state.lastUndoableAction?.kind, UndoActionKind.exactEntry);

      expect(controller.undoLastAction(), isTrue);
      state = container.read(stage1MachineControllerProvider);
      expect(state.committedSpendableTotal, const Money.fromMajor(1441));
      expect(state.lastUndoableAction, isNull);

      final List<LedgerTransaction> committed = controller.commitPendingTray();
      expect(committed, hasLength(1));
      expect(committed.single.amount, const Money.fromMajor(40));
      state = container.read(stage1MachineControllerProvider);
      expect(state.hasPendingTray, isFalse);
      expect(state.headerSpendableTotal, const Money.fromMajor(1401));
      expect(state.lastUndoableAction?.kind, UndoActionKind.quickCommit);

      final SettledEscrowInfo? settled =
          controller.settleEscrowForCategory('daily');
      expect(settled?.settledAmount, const Money.fromMajor(59));
      state = container.read(stage1MachineControllerProvider);
      expect(state.headerSpendableTotal, const Money.fromMajor(1401));
      expect(state.committedSummary.unpaidEscrowTotal, Money.zero);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      final ProviderContainer restored = createContainer(storage: storage);
      addTearDown(restored.dispose);
      restored.read(stage1MachineControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final Stage1MachineState hydrated =
          restored.read(stage1MachineControllerProvider);
      expect(hydrated.headerSpendableTotal, const Money.fromMajor(1401));
      expect(hydrated.committedSummary.unpaidEscrowTotal, Money.zero);
    });

    test('LedgerAnalytics separates paid fixed, escrowed fixed, and flexible daily spend accurately', () {
      final List<MonthlyBudgetSnapshot> months = <MonthlyBudgetSnapshot>[
        SampleLedgerFixtures.buildNovemberSnapshot(),
        SampleLedgerFixtures.buildDecemberSnapshot(),
        SampleLedgerFixtures.buildJanuarySnapshot(),
      ];
      final MonthlyAnalyticsReport report =
          const LedgerAnalytics().buildFullReport(
        months: months,
        activeMonthIndex: 1,
        referenceDate: SampleLedgerFixtures.referenceDate,
      );

      expect(report.monthlyTrend, hasLength(3));
      expect(report.categorySlices, hasLength(6));
      expect(report.dailySeries, hasLength(12));
      expect(report.monthOverMonth.hasPreviousMonth, isTrue);
      expect(
        report.fixedExpenseBreakdown.paidFixedAmount,
        const Money.fromMajor(25),
      );
      expect(
        report.fixedExpenseBreakdown.escrowedFixedAmount,
        const Money.fromMajor(59),
      );
      expect(
        report.fixedExpenseBreakdown.flexibleSpentAmount,
        Money.fromDecimalString('732.48'),
      );
      expect(
        report.budgetExecution.actualSpent,
        Money.fromDecimalString('757.48'),
      );
      expect(
        report.budgetExecution.unpaidEscrow,
        const Money.fromMajor(59),
      );
    });

    test('supports selecting any arbitrary year/month while defaulting quickWindowMonths to prev/current/next', () {
      final ProviderContainer container = createContainer();
      addTearDown(container.dispose);

      final Stage1MachineController controller =
          container.read(stage1MachineControllerProvider.notifier);

      controller.addFixedBill(
        categoryId: 'daily',
        title: '话费宽带',
        amount: const Money.fromMajor(59),
        dueDay: 15,
      );
      controller.addFixedBill(
        categoryId: 'other',
        title: '云盘会员',
        amount: const Money.fromMajor(25),
        dueDay: 3,
      );

      Stage1MachineState state = container.read(stage1MachineControllerProvider);
      expect(
        state.quickWindowMonths,
        const <YearMonth>[
          YearMonth(2026, 11),
          YearMonth(2026, 12),
          YearMonth(2027, 1),
        ],
      );

      controller.selectYearMonth(2026, 8);
      state = container.read(stage1MachineControllerProvider);
      expect(state.activeYearMonth, const YearMonth(2026, 8));
      expect(state.isPastMonth, isTrue);
      expect(state.months.first.ledgerId, '2026-08');
      expect(
        state.quickWindowMonths,
        const <YearMonth>[
          YearMonth(2026, 7),
          YearMonth(2026, 8),
          YearMonth(2026, 9),
        ],
      );

      controller.selectYearMonth(2027, 1);
      controller.switchMonthByDelta(1);
      state = container.read(stage1MachineControllerProvider);
      expect(state.activeYearMonth, const YearMonth(2027, 2));
      expect(state.months.last.ledgerId, '2027-02');
      expect(state.activeSnapshot.fixedBills, hasLength(2));
      expect(state.committedSummary.unpaidEscrowTotal, const Money.fromMajor(84));
      expect(state.headerSpendableTotal, const Money.fromMajor(1416));
      expect(
        state.quickWindowMonths,
        const <YearMonth>[
          YearMonth(2027, 1),
          YearMonth(2027, 2),
          YearMonth(2027, 3),
        ],
      );

      controller.jumpToCurrentMonth();
      state = container.read(stage1MachineControllerProvider);
      expect(state.activeYearMonth, const YearMonth(2026, 12));
      expect(state.headerSpendableTotal, const Money.fromMajor(1416));
    });

    test('real-clock launch carries autoRenew bills across real month rollover on reopen', () async {
      final MemoryLedgerStorage storage = MemoryLedgerStorage();
      DateTime fakeToday = DateTime(2027, 3, 18, 10, 30);

      final ProviderContainer container = createContainer(
        storage: storage,
        clock: () => fakeToday,
      );
      addTearDown(container.dispose);

      final Stage1MachineController controller =
          container.read(stage1MachineControllerProvider.notifier);

      final Stage1MachineState state =
          container.read(stage1MachineControllerProvider);
      expect(state.referenceDate, DateTime(2027, 3, 18));
      expect(state.activeYearMonth, const YearMonth(2027, 3));
      expect(state.remainingDays, 14);
      expect(state.headerSpendableTotal, const Money.fromMajor(1500));
      expect(state.activeSnapshot.transactions, isEmpty);
      expect(state.activeSnapshot.fixedBills, isEmpty);

      controller.addFixedBill(
        categoryId: 'daily',
        title: '宽带月费',
        amount: const Money.fromMajor(60),
        dueDay: 10,
      );
      controller.addFixedBill(
        categoryId: 'other',
        title: '一次性年检',
        amount: const Money.fromMajor(20),
        autoRenew: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));

      fakeToday = DateTime(2027, 5, 4, 9);
      final ProviderContainer reopened = createContainer(
        storage: storage,
        clock: () => fakeToday,
      );
      addTearDown(reopened.dispose);
      reopened.read(stage1MachineControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 25));

      final Stage1MachineState hydrated =
          reopened.read(stage1MachineControllerProvider);
      expect(hydrated.referenceDate, DateTime(2027, 5, 4));
      expect(hydrated.activeYearMonth, const YearMonth(2027, 5));
      expect(hydrated.activeSnapshot.fixedBills, hasLength(1));
      expect(hydrated.activeSnapshot.fixedBills.single.title, '宽带月费');
      expect(hydrated.activeSnapshot.fixedBills.single.isPaid, isFalse);
      expect(hydrated.headerSpendableTotal, const Money.fromMajor(1440));
    });
  });
}
