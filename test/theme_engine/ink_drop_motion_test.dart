import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('InkDropMotionSpec', () {
    test('preserves exact reference timing, easing, and metaball parameters', () {
      expect(InkDropMotionSpec.halfLoopSec, 2.75);
      expect(InkDropMotionSpec.swellStartSec, 0.22);
      expect(InkDropMotionSpec.pinchSec, 0.90);
      expect(InkDropMotionSpec.impactSec, 1.26);
      expect(InkDropMotionSpec.pourDurationSec, 1.02);
      expect(InkDropMotionSpec.hangDistancePx, 40.0);
      expect(InkDropMotionSpec.beatPeriodSec, 1.375);
      expect(InkDropMotionSpec.sunDegPerSec, closeTo(135.0 / 5.5, 1e-9));
      expect(InkDropMotionSpec.metaballBlurSigma, 5.0);
      expect(InkDropMotionSpec.metaballSlope, 20.0);
      expect(InkDropMotionSpec.metaballAlphaOffset255, -2422.5);
      expect(InkDropMotionSpec.shadowBlurSigma, 9.0);
      expect(InkDropMotionSpec.shadowOffsetY, 5.0);
      expect(InkDropMotionSpec.shadowOpacity, 0.30);

      // Hermite smoothstep checks.
      expect(InkDropMotionSpec.smooth(-0.2), 0.0);
      expect(InkDropMotionSpec.smooth(0.0), 0.0);
      expect(InkDropMotionSpec.smooth(0.5), 0.5);
      expect(InkDropMotionSpec.smooth(1.0), 1.0);
      expect(InkDropMotionSpec.smooth(1.5), 1.0);
    });

    test('progresses through swell, bulge/neck, pinch/fall, impact/pour, and full coverage', () {
      const double w = 390.0;
      const double h = 844.0;
      const double tx = 310.0;
      const double ty = 32.0;

      // 1. Swell inside toggle (u = 0.40)
      final InkDropGeometry swell = InkDropMotionSpec.computeScriptedDrop(
        u: 0.40,
        tx: tx,
        ty: ty,
        width: w,
        height: h,
        seed: 0.7,
      );
      expect(swell.isFull, isFalse);
      expect(swell.hasPool, isFalse);
      expect(swell.ovals.length ~/ 4, 1);

      // 2. Bulge + 5-step metaball neck (u = 0.72)
      final InkDropGeometry bulge = InkDropMotionSpec.computeScriptedDrop(
        u: 0.72,
        tx: tx,
        ty: ty,
        width: w,
        height: h,
        seed: 0.7,
      );
      expect(bulge.isFull, isFalse);
      expect(bulge.hasPool, isFalse);
      expect(bulge.ovals.length ~/ 4, 6); // toggle + bulge + 4 neck ovals

      // 3. Pinch-off & stretched drop falling with thread & recoil (u = 1.08)
      final InkDropGeometry fall = InkDropMotionSpec.computeScriptedDrop(
        u: 1.08,
        tx: tx,
        ty: ty,
        width: w,
        height: h,
        seed: 0.7,
      );
      expect(fall.isFull, isFalse);
      expect(fall.hasPool, isFalse);
      expect(fall.ovals.length ~/ 4, greaterThanOrEqualTo(4));

      // 4. Impact splat + organic puddle + 11 crown & 11 satellite droplets (u = 1.45)
      final InkDropGeometry pour = InkDropMotionSpec.computeScriptedDrop(
        u: 1.45,
        tx: tx,
        ty: ty,
        width: w,
        height: h,
        seed: 0.7,
      );
      expect(pour.isFull, isFalse);
      expect(pour.hasPool, isTrue);
      expect(pour.poolPath, isNotNull);
      expect(pour.ovals.length ~/ 4, greaterThanOrEqualTo(22));

      // 5. Full screen coverage after impact + pourDuration (u >= 2.28)
      final InkDropGeometry done = InkDropMotionSpec.computeScriptedDrop(
        u: InkDropMotionSpec.impactSec + InkDropMotionSpec.pourDurationSec,
        tx: tx,
        ty: ty,
        width: w,
        height: h,
        seed: 0.7,
      );
      expect(done.isFull, isTrue);
    });
  });
}
