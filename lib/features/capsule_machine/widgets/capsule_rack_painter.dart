import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/machine_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:material_ui/material_ui.dart';

/// Maximum ambient sway amplitude for an overspent hanging tag (`4°`).
const double kOverspendAmbientSwayMaxRad = 4.0 * math.pi / 180.0;

/// Maximum horizontal gravity-tilt deflection for an overspent tag (`12°`).
const double kOverspendTiltMaxRad = 12.0 * math.pi / 180.0;

/// Hard physical clamp (`±20°`) keeping the hanging tag inside the tube walls.
const double kOverspendPendulumClampRad = 20.0 * math.pi / 180.0;

/// Seamless 12-second harmonic loop period for ambient overspend animations.
const double kOverspendAmbientLoopSec = 12.0;

/// Computes a deterministic physical pendulum angle (in radians) for an
/// overspent hanging tag pivoted at its top eyelet hole.
///
/// Combines live horizontal tilt ([tiltX], up to `±12°`), gentle continuous
/// harmonic sinusoidal sway driven by [ambientTimeSec] (`±4°`), subtle shake
/// amplification via [shakeBoost] (`0.0..1.0`), and optional damped residual
/// physics deflection ([physicsResidualRad]).
double computeOverspendPendulumAngleRad({
  required double tiltX,
  required double ambientTimeSec,
  double shakeBoost = 0.0,
  double physicsResidualRad = 0.0,
  double phaseOffsetRad = 0.0,
  bool disableAnimations = false,
}) {
  final double clampedTilt = tiltX.clamp(-1.0, 1.0);
  // Positive tiltX leans gravity right -> bottom of tag swings right -> negative canvas rotation.
  final double tiltAngle = -clampedTilt * kOverspendTiltMaxRad;

  if (disableAnimations) {
    return tiltAngle.clamp(
      -kOverspendPendulumClampRad,
      kOverspendPendulumClampRad,
    );
  }

  // Exact integer harmonics of the 12s ambient loop so wrap-around is C∞ continuous.
  const double omegaPrimary = (2.0 * math.pi * 4.0) / kOverspendAmbientLoopSec;
  const double omegaOvertone = (2.0 * math.pi * 7.0) / kOverspendAmbientLoopSec;
  const double omegaShake = (2.0 * math.pi * 19.0) / kOverspendAmbientLoopSec;

  final double primaryWave =
      math.sin(ambientTimeSec * omegaPrimary + phaseOffsetRad);
  final double overtoneWave =
      math.sin(ambientTimeSec * omegaOvertone + phaseOffsetRad * 1.6);
  final double ambientSway =
      (primaryWave * 0.84 + overtoneWave * 0.16) * kOverspendAmbientSwayMaxRad;

  final double clampedShake = shakeBoost.clamp(0.0, 1.0);
  final double shakeSway = clampedShake > 0.0
      ? math.sin(ambientTimeSec * omegaShake + phaseOffsetRad * 0.7) *
          (5.5 * math.pi / 180.0) *
          clampedShake
      : 0.0;

  return (tiltAngle + ambientSway + shakeSway + physicsResidualRad).clamp(
    -kOverspendPendulumClampRad,
    kOverspendPendulumClampRad,
  );
}

/// Computes a restrained crimson breathing glow intensity (`0.26..1.0`)
/// synced to [ambientTimeSec] for overspent acrylic tube floors.
///
/// Returns a calm static intensity (`0.42`) when [disableAnimations] is `true`.
double computeOverspendBreathingIntensity({
  required double ambientTimeSec,
  double phaseOffsetRad = 0.0,
  bool disableAnimations = false,
}) {
  if (disableAnimations) {
    return 0.42;
  }
  const double omegaBreath = (2.0 * math.pi * 5.0) / kOverspendAmbientLoopSec;
  final double wave = 0.5 +
      0.5 *
          math.sin(
            ambientTimeSec * omegaBreath - math.pi / 2.0 + phaseOffsetRad,
          );
  return 0.26 + 0.74 * wave;
}

/// Evaluates the bottom dispense nozzle flash intensity (`0.0..1.0`) for
/// normalized animation [progress] (`0.0..1.0`, ~360ms).
///
/// Peaks rapidly as the jelly capsule exits the nozzle and eases smoothly out.
double computeNozzleFlashIntensity(double progress) {
  final double p = progress.clamp(0.0, 1.0);
  if (p <= 0.001 || p >= 0.999) {
    return 0.0;
  }
  if (p < 0.12) {
    return Curves.easeOut.transform(p / 0.12);
  }
  final double decay = (p - 0.12) / 0.88;
  return (1.0 - Curves.easeOutCubic.transform(decay)).clamp(0.0, 1.0);
}

/// Deterministic specification for one translucent frosted-glass / seal shard
/// particle emitted when a fixed-bill escrow block is unsealed ("撕封条").
class EscrowShardSpec {
  /// Creates an [EscrowShardSpec].
  const EscrowShardSpec({
    required this.index,
    required this.spawnXFraction,
    required this.spawnYFraction,
    required this.vxPx,
    required this.vyPx,
    required this.widthPx,
    required this.heightPx,
    required this.initialAngleRad,
    required this.angularVelocityRad,
    required this.flutterFreq,
    required this.flutterAmpPx,
    required this.maxAlpha,
    required this.polygonVariant,
  });

  /// Stable particle index (`0..15`).
  final int index;

  /// Horizontal spawn offset as a fraction of escrow block width (`-0.5..0.5`).
  final double spawnXFraction;

  /// Vertical spawn offset as a fraction of escrow block height (`-0.5..0.5`).
  final double spawnYFraction;

  /// Initial outward horizontal burst velocity in logical pixels per second.
  final double vxPx;

  /// Initial vertical pop velocity in logical pixels per second (negative = up).
  final double vyPx;

  /// Shard base width in logical pixels.
  final double widthPx;

  /// Shard base height in logical pixels.
  final double heightPx;

  /// Initial rotation angle in radians.
  final double initialAngleRad;

  /// Continuous spin speed in radians per second.
  final double angularVelocityRad;

  /// Gentle air-flutter sinusoidal frequency in radians per second.
  final double flutterFreq;

  /// Lateral air-flutter displacement amplitude in logical pixels.
  final double flutterAmpPx;

  /// Peak opacity in `0.0..1.0`.
  final double maxAlpha;

  /// Shape variant: `0` = diamond glass shard, `1` = skewed seal strip, `2` = triangular splinter.
  final int polygonVariant;
}

/// Precomputed 16-particle frosted-glass & seal-strip burst (zero allocations).
const List<EscrowShardSpec> kEscrowShardSpecs = <EscrowShardSpec>[
  EscrowShardSpec(
    index: 0,
    spawnXFraction: -0.44,
    spawnYFraction: 0.36,
    vxPx: -54.0,
    vyPx: -34.0,
    widthPx: 6.4,
    heightPx: 3.4,
    initialAngleRad: -0.42,
    angularVelocityRad: -4.8,
    flutterFreq: 8.6,
    flutterAmpPx: 3.0,
    maxAlpha: 0.90,
    polygonVariant: 1,
  ),
  EscrowShardSpec(
    index: 1,
    spawnXFraction: -0.36,
    spawnYFraction: 0.14,
    vxPx: -42.0,
    vyPx: -46.0,
    widthPx: 4.8,
    heightPx: 4.0,
    initialAngleRad: 0.65,
    angularVelocityRad: -3.6,
    flutterFreq: 10.2,
    flutterAmpPx: 2.4,
    maxAlpha: 0.84,
    polygonVariant: 0,
  ),
  EscrowShardSpec(
    index: 2,
    spawnXFraction: -0.28,
    spawnYFraction: 0.42,
    vxPx: -32.0,
    vyPx: -18.0,
    widthPx: 5.8,
    heightPx: 2.8,
    initialAngleRad: 1.15,
    angularVelocityRad: 4.1,
    flutterFreq: 7.4,
    flutterAmpPx: 3.6,
    maxAlpha: 0.88,
    polygonVariant: 2,
  ),
  EscrowShardSpec(
    index: 3,
    spawnXFraction: -0.18,
    spawnYFraction: -0.06,
    vxPx: -26.0,
    vyPx: -48.0,
    widthPx: 4.2,
    heightPx: 3.2,
    initialAngleRad: -1.10,
    angularVelocityRad: -5.2,
    flutterFreq: 11.0,
    flutterAmpPx: 2.2,
    maxAlpha: 0.78,
    polygonVariant: 0,
  ),
  EscrowShardSpec(
    index: 4,
    spawnXFraction: -0.12,
    spawnYFraction: 0.38,
    vxPx: -18.0,
    vyPx: -28.0,
    widthPx: 7.2,
    heightPx: 3.0,
    initialAngleRad: 0.28,
    angularVelocityRad: 3.2,
    flutterFreq: 6.8,
    flutterAmpPx: 3.8,
    maxAlpha: 0.92,
    polygonVariant: 1,
  ),
  EscrowShardSpec(
    index: 5,
    spawnXFraction: -0.04,
    spawnYFraction: 0.44,
    vxPx: -8.0,
    vyPx: -12.0,
    widthPx: 5.0,
    heightPx: 3.6,
    initialAngleRad: -0.78,
    angularVelocityRad: -4.4,
    flutterFreq: 9.2,
    flutterAmpPx: 2.6,
    maxAlpha: 0.86,
    polygonVariant: 2,
  ),
  EscrowShardSpec(
    index: 6,
    spawnXFraction: 0.05,
    spawnYFraction: 0.22,
    vxPx: 11.0,
    vyPx: -40.0,
    widthPx: 4.6,
    heightPx: 4.2,
    initialAngleRad: 0.92,
    angularVelocityRad: 4.7,
    flutterFreq: 10.6,
    flutterAmpPx: 2.8,
    maxAlpha: 0.82,
    polygonVariant: 0,
  ),
  EscrowShardSpec(
    index: 7,
    spawnXFraction: 0.14,
    spawnYFraction: 0.40,
    vxPx: 20.0,
    vyPx: -26.0,
    widthPx: 6.8,
    heightPx: 2.9,
    initialAngleRad: -0.35,
    angularVelocityRad: -3.4,
    flutterFreq: 7.2,
    flutterAmpPx: 3.4,
    maxAlpha: 0.92,
    polygonVariant: 1,
  ),
  EscrowShardSpec(
    index: 8,
    spawnXFraction: 0.24,
    spawnYFraction: -0.10,
    vxPx: 29.0,
    vyPx: -44.0,
    widthPx: 4.0,
    heightPx: 3.1,
    initialAngleRad: 1.48,
    angularVelocityRad: 5.1,
    flutterFreq: 11.4,
    flutterAmpPx: 2.1,
    maxAlpha: 0.76,
    polygonVariant: 2,
  ),
  EscrowShardSpec(
    index: 9,
    spawnXFraction: 0.32,
    spawnYFraction: 0.34,
    vxPx: 38.0,
    vyPx: -22.0,
    widthPx: 5.6,
    heightPx: 3.8,
    initialAngleRad: -0.88,
    angularVelocityRad: 4.2,
    flutterFreq: 8.1,
    flutterAmpPx: 3.2,
    maxAlpha: 0.88,
    polygonVariant: 0,
  ),
  EscrowShardSpec(
    index: 10,
    spawnXFraction: 0.42,
    spawnYFraction: 0.28,
    vxPx: 52.0,
    vyPx: -36.0,
    widthPx: 6.2,
    heightPx: 3.2,
    initialAngleRad: 0.48,
    angularVelocityRad: 4.9,
    flutterFreq: 8.9,
    flutterAmpPx: 3.0,
    maxAlpha: 0.90,
    polygonVariant: 1,
  ),
  EscrowShardSpec(
    index: 11,
    spawnXFraction: -0.32,
    spawnYFraction: -0.22,
    vxPx: -46.0,
    vyPx: -32.0,
    widthPx: 3.8,
    heightPx: 2.8,
    initialAngleRad: 2.10,
    angularVelocityRad: -5.4,
    flutterFreq: 12.0,
    flutterAmpPx: 1.8,
    maxAlpha: 0.74,
    polygonVariant: 2,
  ),
  EscrowShardSpec(
    index: 12,
    spawnXFraction: 0.36,
    spawnYFraction: -0.20,
    vxPx: 46.0,
    vyPx: -30.0,
    widthPx: 3.9,
    heightPx: 2.9,
    initialAngleRad: -2.05,
    angularVelocityRad: 5.3,
    flutterFreq: 11.8,
    flutterAmpPx: 1.9,
    maxAlpha: 0.74,
    polygonVariant: 0,
  ),
  EscrowShardSpec(
    index: 13,
    spawnXFraction: -0.20,
    spawnYFraction: 0.46,
    vxPx: -24.0,
    vyPx: 6.0,
    widthPx: 5.2,
    heightPx: 2.6,
    initialAngleRad: 0.16,
    angularVelocityRad: -3.8,
    flutterFreq: 7.8,
    flutterAmpPx: 3.5,
    maxAlpha: 0.82,
    polygonVariant: 1,
  ),
  EscrowShardSpec(
    index: 14,
    spawnXFraction: 0.18,
    spawnYFraction: 0.46,
    vxPx: 25.0,
    vyPx: 8.0,
    widthPx: 5.4,
    heightPx: 2.7,
    initialAngleRad: -0.22,
    angularVelocityRad: 3.9,
    flutterFreq: 7.6,
    flutterAmpPx: 3.5,
    maxAlpha: 0.82,
    polygonVariant: 2,
  ),
  EscrowShardSpec(
    index: 15,
    spawnXFraction: 0.0,
    spawnYFraction: 0.02,
    vxPx: 4.0,
    vyPx: -48.0,
    widthPx: 4.4,
    heightPx: 3.4,
    initialAngleRad: 0.74,
    angularVelocityRad: -4.6,
    flutterFreq: 9.8,
    flutterAmpPx: 2.5,
    maxAlpha: 0.80,
    polygonVariant: 0,
  ),
];

/// Evaluated instantaneous pose of an unseal frosted-glass shard particle.
class EscrowShardState {
  /// Creates an [EscrowShardState].
  const EscrowShardState({
    required this.position,
    required this.angleRad,
    required this.scale,
    required this.opacity,
  });

  /// Particle center position in painter coordinates.
  final Offset position;

  /// Rotation angle in radians.
  final double angleRad;

  /// Uniform scale factor (`0.55..1.0`).
  final double scale;

  /// Render opacity in `0.0..1.0`.
  final double opacity;

  /// Whether the shard should be painted at this progress step.
  bool get isVisible => opacity > 0.005;
}

/// Pure deterministic trajectory evaluator for an unseal [EscrowShardSpec] at
/// normalized [progress] (`0.0..1.0`).
///
/// Models initial outward tear burst with aerodynamic drag, gentle air-flutter,
/// gradual rotational spin, soft downward gravity drift, and clean fade-out.
EscrowShardState evaluateEscrowShard({
  required EscrowShardSpec spec,
  required double progress,
  required Offset origin,
  required Size blockSize,
  double gravityPx = 175.0,
  double durationSec = 0.68,
}) {
  final double p = progress.clamp(0.0, 1.0);
  if (p <= 0.001 || p >= 0.999) {
    return EscrowShardState(
      position: Offset(
        origin.dx + spec.spawnXFraction * blockSize.width,
        origin.dy + spec.spawnYFraction * blockSize.height,
      ),
      angleRad: spec.initialAngleRad,
      scale: 1.0,
      opacity: 0.0,
    );
  }

  final double t = p * durationSec;
  const double dragCoeff = 2.8;
  final double dragTime = (1.0 - math.exp(-dragCoeff * t)) / dragCoeff;

  final double flutterX =
      math.sin(t * spec.flutterFreq + spec.index * 1.1) * spec.flutterAmpPx * p;
  final double x = origin.dx +
      spec.spawnXFraction * blockSize.width +
      spec.vxPx * dragTime +
      flutterX;
  final double y = origin.dy +
      spec.spawnYFraction * blockSize.height +
      spec.vyPx * dragTime +
      0.5 * gravityPx * t * t;

  final double angle = spec.initialAngleRad +
      spec.angularVelocityRad * t +
      math.cos(t * spec.flutterFreq) * 0.16;
  final double scale = (1.0 - 0.34 * p * p).clamp(0.55, 1.0);

  final double fadeIn = (p / 0.08).clamp(0.0, 1.0);
  final double fadeOut = p < 0.42
      ? 1.0
      : math.pow(1.0 - ((p - 0.42) / 0.58), 1.35).toDouble().clamp(0.0, 1.0);
  final double opacity = (spec.maxAlpha * fadeIn * fadeOut).clamp(0.0, 1.0);

  return EscrowShardState(
    position: Offset(x, y),
    angleRad: angle,
    scale: scale,
    opacity: opacity,
  );
}

/// Per-tube domain metadata paired with live physics bodies inside
/// [CapsuleRackPainter] and [CapsuleRackView].
class CapsuleTubeMetadata {
  /// Creates a [CapsuleTubeMetadata].
  const CapsuleTubeMetadata({
    required this.category,
    required this.balance,
    this.escrowLabel,
    this.escrowDisplayAmount,
    this.escrowHeightRatio = 0.34,
  });

  /// Category represented by this acrylic tube.
  final BudgetCategory category;

  /// Current accounting balance for this category.
  final CategoryBalance balance;

  /// Optional custom title inside the frosted fixed-bill escrow block
  /// (defaults to `category.name`).
  final String? escrowLabel;

  /// Optional display amount kept during the unseal peel-off animation after
  /// [balance.unpaidEscrow] transitions to zero.
  final Money? escrowDisplayAmount;

  /// Normalized height fraction (`0.20..0.52`) of the frosted escrow block
  /// relative to the tube cavity height.
  final double escrowHeightRatio;
}

class _JellyColorPalette {
  const _JellyColorPalette({
    required this.deepTint,
    required this.lightTint,
    required this.coreGlowTint,
    required this.velvetEdgeTint,
    required this.causticTint,
    required this.aoBaseColor,
  });

  final Color deepTint;
  final Color lightTint;
  final Color coreGlowTint;
  final Color velvetEdgeTint;
  final Color causticTint;
  final Color aoBaseColor;
}

final Map<int, _JellyColorPalette> _jellyPaletteCache =
    <int, _JellyColorPalette>{};

_JellyColorPalette _resolveJellyPalette(Color baseColor, bool isDark) {
  final int cacheKey = (baseColor.toARGB32() << 1) | (isDark ? 1 : 0);
  final _JellyColorPalette? cached = _jellyPaletteCache[cacheKey];
  if (cached != null) {
    return cached;
  }
  final HSLColor baseHsl = HSLColor.fromColor(baseColor);
  final Color deepTint = baseHsl
      .withSaturation((baseHsl.saturation + 0.16).clamp(0.0, 1.0))
      .withLightness(
        (baseHsl.lightness - (isDark ? 0.22 : 0.19)).clamp(0.10, 0.92),
      )
      .toColor();
  final Color lightTint =
      Color.lerp(baseColor, const Color(0xFFFFFEFA), isDark ? 0.42 : 0.54)!;
  final Color coreGlowTint = Color.lerp(
    baseHsl
        .withSaturation((baseHsl.saturation + 0.08).clamp(0.0, 1.0))
        .withLightness((baseHsl.lightness + 0.22).clamp(0.0, 0.97))
        .toColor(),
    const Color(0xFFFFFEFA),
    isDark ? 0.56 : 0.72,
  )!;
  final Color velvetEdgeTint =
      Color.lerp(baseColor, Colors.white, isDark ? 0.42 : 0.62)!;
  final Color causticTint = Color.lerp(
    baseColor,
    deepTint,
    isDark ? 0.28 : 0.18,
  )!;
  final Color aoBaseColor =
      Color.lerp(deepTint, Colors.black, isDark ? 0.76 : 0.58)!;

  final _JellyColorPalette palette = _JellyColorPalette(
    deepTint: deepTint,
    lightTint: lightTint,
    coreGlowTint: coreGlowTint,
    velvetEdgeTint: velvetEdgeTint,
    causticTint: causticTint,
    aoBaseColor: aoBaseColor,
  );
  if (_jellyPaletteCache.length > 64) {
    _jellyPaletteCache.clear();
  }
  _jellyPaletteCache[cacheKey] = palette;
  return palette;
}

/// Shared 2.5D procedural soft jelly-capsule renderer used across L2 tubes,
/// the bottom catch tray, and the top-level undo flight layer.
///
/// Renders soft gummy/jelly translucency with rich saturated internal color
/// depth, subsurface scattering glow, volume-preserving impact [squash]
/// deformation, strong contact occlusion + colored caustic shadows, and
/// orientation-responsive diffused specular highlights anchored to world
/// top-left lighting as capsules tumble.
void paintJellyCapsule({
  required Canvas canvas,
  required Offset center,
  required double width,
  required double height,
  required double angle,
  required Color baseColor,
  required double opacity,
  required bool isDark,
  required CapsuleShapeKind shape,
  bool polished = false,
  bool drawContactShadow = true,
  double squash = 0.0,
  double squashAxisAngle = 0.0,
}) {
  final double clampedOpacity = opacity.clamp(0.0, 1.0);
  if (clampedOpacity <= 0.01) {
    return;
  }

  // Volume-preserving soft jelly squash deformation (scaleX * scaleY == 1.0).
  final double clampedSquash = squash.clamp(0.0, 0.28);
  final bool hasSquash = clampedSquash > 0.002;
  final double squashScaleX = hasSquash ? 1.0 + clampedSquash : 1.0;
  final double squashScaleY = hasSquash ? 1.0 / squashScaleX : 1.0;

  // Keep the bottom contact face planted slightly during vertical compression.
  final double plantShift =
      hasSquash ? (1.0 - squashScaleY) * math.min(width, height) * 0.34 : 0.0;
  final double centerDx = center.dx + math.sin(squashAxisAngle) * plantShift;
  final double centerDy = center.dy + math.cos(squashAxisAngle) * plantShift;

  // Cached crystal-translucent gummy/jelly palette (avoids HSL conversion per frame).
  final _JellyColorPalette jPal = _resolveJellyPalette(baseColor, isDark);
  final Color deepTint = jPal.deepTint;
  final Color lightTint = jPal.lightTint;
  final Color coreGlowTint = jPal.coreGlowTint;
  final Color velvetEdgeTint = jPal.velvetEdgeTint;
  final Color causticTint = jPal.causticTint;

  // World top-left studio key light direction transformed into capsule-local space.
  const double worldKeyX = -0.58;
  const double worldKeyY = -0.81;
  final double cosNeg = math.cos(-angle);
  final double sinNeg = math.sin(-angle);
  final double localKeyX = worldKeyX * cosNeg - worldKeyY * sinNeg;
  final double localKeyY = worldKeyX * sinNeg + worldKeyY * cosNeg;
  final double localTransX = -localKeyX;
  final double localTransY = -localKeyY;

  // 1. Dual-layer shadow via soft analytical RadialGradients (zero GPU blur passes).
  if (drawContactShadow) {
    // 1A. Soft colored caustic transmission shadow projected opposite key light.
    canvas.save();
    canvas.translate(centerDx + 1.4, centerDy + 3.1);
    if (hasSquash) {
      canvas.rotate(squashAxisAngle);
      canvas.scale(squashScaleX, squashScaleY);
      canvas.rotate(-squashAxisAngle);
    }
    canvas.rotate(angle);
    final Rect causticRect = Rect.fromCenter(
      center: Offset.zero,
      width: width * 1.18,
      height: height * 1.16,
    );
    final double causticAlpha = (isDark ? 0.36 : 0.25) * clampedOpacity;
    final Paint causticPaint = Paint()
      ..shader = RadialGradient(
        stops: const <double>[0.0, 0.56, 1.0],
        colors: <Color>[
          causticTint.withValues(alpha: causticAlpha),
          causticTint.withValues(alpha: causticAlpha * 0.42),
          Colors.transparent,
        ],
      ).createShader(causticRect);
    canvas.drawOval(causticRect, causticPaint);
    canvas.restore();

    // 1B. Stronger tight ambient-occlusion contact core directly underneath.
    canvas.save();
    canvas.translate(centerDx + 0.30, centerDy + 1.45);
    if (hasSquash) {
      canvas.rotate(squashAxisAngle);
      canvas.scale(squashScaleX * 1.04, squashScaleY);
      canvas.rotate(-squashAxisAngle);
    }
    canvas.rotate(angle);
    final Rect aoRect = Rect.fromCenter(
      center: Offset.zero,
      width: width * 0.96,
      height: height * 0.88,
    );
    final double aoAlpha = (isDark ? 0.58 : 0.32) * clampedOpacity;
    final Paint aoPaint = Paint()
      ..shader = RadialGradient(
        stops: const <double>[0.0, 0.62, 1.0],
        colors: <Color>[
          jPal.aoBaseColor.withValues(alpha: aoAlpha),
          jPal.aoBaseColor.withValues(alpha: aoAlpha * 0.40),
          Colors.transparent,
        ],
      ).createShader(aoRect);
    canvas.drawOval(aoRect, aoPaint);
    canvas.restore();
  }

  if (shape == CapsuleShapeKind.marble) {
    final double radius = math.min(width, height) / 2.0;
    final Rect circleRect =
        Rect.fromCircle(center: Offset.zero, radius: radius);

    final double angleShimmerX = math.sin(angle * 2.0) * 0.06;
    final double angleShimmerY = math.cos(angle * 1.5) * 0.05;

    canvas.save();
    canvas.translate(centerDx, centerDy);
    if (hasSquash) {
      canvas.rotate(squashAxisAngle);
      canvas.scale(squashScaleX, squashScaleY);
      canvas.rotate(-squashAxisAngle);
    }

    // 2A. Soft gummy translucent shell with saturated perimeter depth.
    final Paint bodyPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(-0.20 + angleShimmerX, -0.24 + angleShimmerY),
        radius: 1.02,
        stops: const <double>[0.0, 0.44, 0.78, 0.94, 1.0],
        colors: <Color>[
          lightTint.withValues(alpha: (isDark ? 0.88 : 0.82) * clampedOpacity),
          baseColor.withValues(alpha: (isDark ? 0.90 : 0.85) * clampedOpacity),
          deepTint.withValues(alpha: (isDark ? 0.94 : 0.88) * clampedOpacity),
          Color.lerp(deepTint, baseColor, 0.32)!
              .withValues(alpha: (isDark ? 0.90 : 0.82) * clampedOpacity),
          velvetEdgeTint.withValues(
            alpha: (isDark ? 0.60 : 0.66) * clampedOpacity,
          ),
        ],
      ).createShader(circleRect);
    canvas.drawCircle(Offset.zero, radius, bodyPaint);

    // 2B. Deep internal subsurface scattering heart shifted opposite key light.
    final Paint sssHeart = Paint()
      ..shader = RadialGradient(
        center: Alignment(0.24 - angleShimmerX, 0.30 - angleShimmerY),
        radius: 0.80,
        stops: const <double>[0.0, 0.48, 1.0],
        colors: <Color>[
          coreGlowTint.withValues(
            alpha: (isDark ? 0.82 : 0.78) * clampedOpacity,
          ),
          lightTint.withValues(alpha: (isDark ? 0.36 : 0.34) * clampedOpacity),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(center: Offset.zero, radius: radius * 0.90),
      );
    canvas.drawCircle(Offset.zero, radius * 0.90, sssHeart);

    // 2C. Velvety frosted outer rim (softer than crisp glass).
    final Paint rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.46, 0.80, 1.0],
        colors: <Color>[
          velvetEdgeTint.withValues(
            alpha: (isDark ? 0.54 : 0.74) * clampedOpacity,
          ),
          lightTint.withValues(alpha: (isDark ? 0.24 : 0.28) * clampedOpacity),
          deepTint.withValues(alpha: (isDark ? 0.40 : 0.30) * clampedOpacity),
          coreGlowTint.withValues(
            alpha: (isDark ? 0.36 : 0.42) * clampedOpacity,
          ),
        ],
      ).createShader(circleRect);
    canvas.drawCircle(Offset.zero, radius - 0.58, rimPaint);

    // 2D. Soft diffused gummy sheen crescent.
    canvas.save();
    canvas.rotate(-0.60 + math.sin(angle) * 0.10);
    final Rect specRect = Rect.fromCenter(
      center: Offset(0, -radius * 0.44),
      width: radius * 1.02,
      height: radius * 0.48,
    );
    final double specAlpha = (isDark ? 0.56 : 0.66) * clampedOpacity;
    final Paint specArc = Paint()
      ..shader = RadialGradient(
        stops: const <double>[0.0, 0.55, 1.0],
        colors: <Color>[
          const Color(0xFFFFFEFA).withValues(alpha: specAlpha),
          const Color(0xFFFFFEFA).withValues(alpha: specAlpha * 0.42),
          Colors.transparent,
        ],
      ).createShader(specRect);
    canvas.drawOval(specRect, specArc);
    canvas.restore();

    // 2E. Opposite-side luminous caustic bounce.
    canvas.save();
    canvas.rotate(0.55 + math.cos(angle) * 0.08);
    final Rect bounceRect = Rect.fromCenter(
      center: Offset(0, radius * 0.50),
      width: radius * 0.90,
      height: radius * 0.38,
    );
    final double bounceAlpha = (isDark ? 0.54 : 0.52) * clampedOpacity;
    final Paint bounceArc = Paint()
      ..shader = RadialGradient(
        stops: const <double>[0.0, 0.55, 1.0],
        colors: <Color>[
          coreGlowTint.withValues(alpha: bounceAlpha),
          coreGlowTint.withValues(alpha: bounceAlpha * 0.38),
          Colors.transparent,
        ],
      ).createShader(bounceRect);
    canvas.drawOval(bounceRect, bounceArc);
    canvas.restore();

    canvas.restore();
    return;
  }

  // ===========================================================================
  // Soft translucent gummy/jelly pill capsule (angle-aware + squash-capable)
  // ===========================================================================
  canvas.save();
  canvas.translate(centerDx, centerDy);
  if (hasSquash) {
    canvas.rotate(squashAxisAngle);
    canvas.scale(squashScaleX, squashScaleY);
    canvas.rotate(-squashAxisAngle);
  }
  canvas.rotate(angle);

  final double cornerRadius = height / 2.0;
  final Rect pillRect = Rect.fromCenter(
    center: Offset.zero,
    width: width,
    height: height,
  );
  final RRect pillRRect = RRect.fromRectAndRadius(
    pillRect,
    Radius.circular(cornerRadius),
  );

  if (polished) {
    paintPolishedPill(
      canvas,
      pillRRect,
      baseColor,
      deepTint,
      clampedOpacity,
      localKeyX,
      localKeyY,
    );
    canvas.restore();
    return;
  }
  canvas.save();
  canvas.clipRRect(pillRRect);

  final Alignment lightBegin = Alignment(localKeyX * 0.68, localKeyY * 0.96);
  final Alignment lightEnd = Alignment(-localKeyX * 0.68, -localKeyY * 0.96);

  // 3A. Crystal-translucent jelly pill shell: light-transmitting glass core
  //     with rich saturated outer jelly rim matching Image 1's glossy candies.
  final Rect leftHalf = Rect.fromLTWH(
    pillRect.left,
    pillRect.top,
    pillRect.width * 0.5,
    pillRect.height,
  );
  final Rect rightHalf = Rect.fromLTWH(
    0,
    pillRect.top,
    pillRect.width * 0.5,
    pillRect.height,
  );

  final Paint leftShellPaint = Paint()
    ..shader = LinearGradient(
      begin: lightBegin,
      end: lightEnd,
      stops: const <double>[0.0, 0.26, 0.72, 1.0],
      colors: <Color>[
        lightTint.withValues(alpha: (isDark ? 0.86 : 0.78) * clampedOpacity),
        baseColor.withValues(alpha: (isDark ? 0.90 : 0.84) * clampedOpacity),
        deepTint.withValues(alpha: (isDark ? 0.94 : 0.88) * clampedOpacity),
        coreGlowTint.withValues(alpha: (isDark ? 0.84 : 0.86) * clampedOpacity),
      ],
    ).createShader(pillRect);
  canvas.drawRect(leftHalf, leftShellPaint);

  final Paint rightShellPaint = Paint()
    ..shader = LinearGradient(
      begin: lightBegin,
      end: lightEnd,
      stops: const <double>[0.0, 0.28, 0.72, 1.0],
      colors: <Color>[
        coreGlowTint.withValues(alpha: (isDark ? 0.84 : 0.76) * clampedOpacity),
        lightTint.withValues(alpha: (isDark ? 0.82 : 0.72) * clampedOpacity),
        baseColor.withValues(alpha: (isDark ? 0.88 : 0.80) * clampedOpacity),
        coreGlowTint.withValues(alpha: (isDark ? 0.80 : 0.82) * clampedOpacity),
      ],
    ).createShader(pillRect);
  canvas.drawRect(rightHalf, rightShellPaint);

  // 3B. Luminous internal crystal subsurface scattering glow shifted opposite
  //     key light so every capsule glows like real backlit translucent jelly.
  final Paint sssHeart = Paint()
    ..shader = RadialGradient(
      center: Alignment(localTransX * 0.36, localTransY * 0.42),
      radius: 0.98,
      stops: const <double>[0.0, 0.40, 0.78, 1.0],
      colors: <Color>[
        Colors.white.withValues(alpha: (isDark ? 0.52 : 0.64) * clampedOpacity),
        coreGlowTint.withValues(alpha: (isDark ? 0.76 : 0.74) * clampedOpacity),
        baseColor.withValues(alpha: (isDark ? 0.16 : 0.12) * clampedOpacity),
        Colors.transparent,
      ],
    ).createShader(pillRect);
  canvas.drawRect(pillRect, sssHeart);

  // 3C. Saturated glassy wall thickness rim (concentrated tint at edges).
  final Paint shellDepth = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..color =
        deepTint.withValues(alpha: (isDark ? 0.34 : 0.25) * clampedOpacity);
  canvas.drawRRect(pillRRect, shellDepth);

  // 3D. Delicate translucent molded two-half interlocking capsule waist seam.
  final Paint seamDark = Paint()
    ..strokeWidth = 0.8
    ..color =
        deepTint.withValues(alpha: (isDark ? 0.40 : 0.24) * clampedOpacity);
  canvas.drawLine(
    Offset(-0.35, pillRect.top + 1.0),
    Offset(-0.35, pillRect.bottom - 1.0),
    seamDark,
  );

  final Paint seamLight = Paint()
    ..strokeWidth = 0.8
    ..color =
        Colors.white.withValues(alpha: (isDark ? 0.38 : 0.62) * clampedOpacity);
  canvas.drawLine(
    Offset(0.55, pillRect.top + 1.2),
    Offset(0.55, pillRect.bottom - 1.2),
    seamLight,
  );

  // 3E. Dual-stage studio glossy jelly highlight (soft radial gradients, 0 blurs):
  final double flatAlign = math.cos(angle).abs();
  final double verticalAlign = 1.0 - flatAlign;

  final double sheenWidth = width * (0.42 + 0.34 * flatAlign);
  final double sheenHeight = math.max(3.2, height * (0.26 + 0.08 * flatAlign));
  final Offset sheenCenter = Offset(
    localKeyX * width * (0.10 + 0.10 * verticalAlign),
    localKeyY * height * (0.24 + 0.04 * flatAlign),
  );
  final Rect topSheenRect = Rect.fromCenter(
    center: sheenCenter,
    width: sheenWidth,
    height: sheenHeight,
  );
  final double sheenPeakAlpha =
      ((isDark ? 0.56 : 0.70) + 0.08 * flatAlign) * clampedOpacity;
  final Paint sheenPaint = Paint()
    ..shader = RadialGradient(
      stops: const <double>[0.0, 0.55, 1.0],
      colors: <Color>[
        Colors.white.withValues(alpha: sheenPeakAlpha),
        Colors.white.withValues(alpha: sheenPeakAlpha * 0.44),
        Colors.transparent,
      ],
    ).createShader(topSheenRect);
  canvas.drawOval(topSheenRect, sheenPaint);

  // Razor-crisp wet glass specular streak sitting directly inside the top sheen.
  final RRect crispHighlight = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: Offset(
        sheenCenter.dx - localKeyX * 0.6,
        sheenCenter.dy + localKeyY * 0.5,
      ),
      width: sheenWidth * 0.54,
      height: math.max(1.3, sheenHeight * 0.34),
    ),
    Radius.circular(sheenHeight * 0.32),
  );
  final Paint crispPaint = Paint()
    ..color = Colors.white
        .withValues(alpha: (isDark ? 0.72 : 0.88) * clampedOpacity);
  canvas.drawRRect(crispHighlight, crispPaint);

  // Curved dome gleam on the lit rounded end-cap.
  final Offset domeGleamCenter = Offset(
    localKeyX * width * 0.34,
    localKeyY * height * 0.21,
  );
  final double domeAlpha =
      ((isDark ? 0.54 : 0.70) + 0.18 * verticalAlign) * clampedOpacity;
  final Rect domeRect = Rect.fromCenter(
    center: domeGleamCenter,
    width: math.max(3.0, height * (0.32 + 0.08 * verticalAlign)),
    height: math.max(2.2, height * (0.23 + 0.05 * flatAlign)),
  );
  final Paint domeGleamPaint = Paint()
    ..shader = RadialGradient(
      stops: const <double>[0.0, 0.55, 1.0],
      colors: <Color>[
        Colors.white.withValues(alpha: domeAlpha),
        Colors.white.withValues(alpha: domeAlpha * 0.40),
        Colors.transparent,
      ],
    ).createShader(domeRect);
  canvas.drawOval(domeRect, domeGleamPaint);

  // 3F. Opposite-side luminous internal caustic bounce.
  final Rect bottomBounceRect = Rect.fromCenter(
    center: Offset(
      localTransX * width * 0.14,
      localTransY * height * 0.29,
    ),
    width: width * (0.54 + 0.14 * flatAlign),
    height: math.max(2.6, height * 0.24),
  );
  final double bounceAlpha = (isDark ? 0.48 : 0.60) * clampedOpacity;
  final Paint bouncePaint = Paint()
    ..shader = RadialGradient(
      stops: const <double>[0.0, 0.55, 1.0],
      colors: <Color>[
        Colors.white.withValues(alpha: bounceAlpha),
        Colors.white.withValues(alpha: bounceAlpha * 0.36),
        Colors.transparent,
      ],
    ).createShader(bottomBounceRect);
  canvas.drawOval(bottomBounceRect, bouncePaint);

  canvas.restore();

  // 3G. Crisp luminous glass outer contour rim.
  final Paint outerRim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.95
    ..shader = LinearGradient(
      begin: Alignment(localKeyX, localKeyY),
      end: Alignment(localTransX, localTransY),
      colors: <Color>[
        Colors.white.withValues(alpha: (isDark ? 0.56 : 0.86) * clampedOpacity),
        velvetEdgeTint.withValues(
          alpha: (isDark ? 0.28 : 0.40) * clampedOpacity,
        ),
        deepTint.withValues(alpha: (isDark ? 0.42 : 0.34) * clampedOpacity),
        coreGlowTint.withValues(alpha: (isDark ? 0.44 : 0.54) * clampedOpacity),
      ],
    ).createShader(pillRect);
  canvas.drawRRect(pillRRect.deflate(0.42), outerRim);

  canvas.restore();
}

/// Strict L1 + L2 + L3 five-layer sandwich [CustomPainter] rendering the
/// thick optical PMMA 6-tube rack, real-time Forge2D jelly capsules,
/// frosted fixed-bill escrow blocks, swinging overspend tags, and front
/// refractive glass walls, curved softbox reflections & refined silkscreen
/// scale ticks drawn strictly OVER the capsules.
class CapsuleRackPainter extends CustomPainter {
  /// Creates a [CapsuleRackPainter].
  const CapsuleRackPainter({
    required this.manifest,
    required this.tubes,
    required this.snapshot,
    this.horizontalPadding = 6.0,
    this.highlightedCategoryId,
    this.ambientTimeSec = 0.0,
    this.pendulumShakeBoost = 0.0,
    this.disableAnimations = false,
    this.calmIdleMode = false,
    this.ambientSheenPhase = 0.0,
    this.nozzleFlashByCategoryId = const <String, double>{},
    this.escrowShardProgressByCategoryId = const <String, double>{},
    super.repaint,
    this.snapshotProvider,
    this.ambientSheenProvider,
    this.shakeBoostProvider,
    this.nozzleFlashProvider,
    this.escrowShardProvider,
  });

  /// Active theme pack manifest governing colors, brightness, and tube geometry.
  final ThemeManifest manifest;

  /// Ordered metadata for each visible category tube.
  final List<CapsuleTubeMetadata> tubes;

  /// Latest immutable physics simulation frame snapshot.
  final CapsuleSimulationSnapshot snapshot;

  /// Optional live frame callbacks allowing high-frequency physics and FX
  /// repaints directly inside [CustomPaint] without rebuilding [CapsuleRackView].
  final CapsuleSimulationSnapshot Function()? snapshotProvider;
  final double Function()? ambientSheenProvider;
  final double Function()? shakeBoostProvider;
  final Map<String, double> Function()? nozzleFlashProvider;
  final Map<String, double> Function()? escrowShardProvider;

  CapsuleSimulationSnapshot get _liveSnapshot =>
      snapshotProvider?.call() ?? snapshot;
  double get _liveAmbientSheenPhase =>
      ambientSheenProvider?.call() ?? ambientSheenPhase;
  double get _liveAmbientTimeSec => ambientSheenProvider != null
      ? _liveAmbientSheenPhase * kOverspendAmbientLoopSec
      : ambientTimeSec;
  double get _livePendulumShakeBoost =>
      shakeBoostProvider?.call() ?? pendulumShakeBoost;
  Map<String, double> get _liveNozzleFlashMap =>
      nozzleFlashProvider?.call() ?? nozzleFlashByCategoryId;
  Map<String, double> get _liveEscrowShardMap =>
      escrowShardProvider?.call() ?? escrowShardProgressByCategoryId;

  /// Outer acrylic rack end-cap width on left and right (matches [RotaryKnobBar]).
  final double horizontalPadding;

  /// Optional category identifier currently receiving visual highlight feedback.
  final String? highlightedCategoryId;

  /// Continuous ambient clock in seconds (`0..12s` seamless harmonic loop)
  /// driving overspend pendulum sway and restrained crimson breathing glow.
  final double ambientTimeSec;

  /// Decaying shake amplification (`0.0..1.0`) boosting hanging tag swing.
  final double pendulumShakeBoost;

  /// Respects `MediaQuery.maybeDisableAnimationsOf(context)` for ambient motion.
  final bool disableAnimations;

  /// When `true`, keeps idle tubes calm: overspend tubes show a refined static
  /// warning tint (no continuous pulsing) and hanging tags swing only briefly
  /// after tilt/shake/interaction before settling completely still.
  final bool calmIdleMode;

  /// Optional subtle ambient reflection phase (`0.0..1.0`) gently drifting the
  /// left cylindrical glass specular sheen.
  final double ambientSheenPhase;

  /// Per-category bottom dispense nozzle glow intensity (`0.0..1.0`).
  final Map<String, double> nozzleFlashByCategoryId;

  /// Per-category escrow unseal frosted-glass shard burst progress (`0.0..1.0`).
  final Map<String, double> escrowShardProgressByCategoryId;

  /// Computes the rendered bounding rectangle for tube at [index] within [size].
  Rect tubeRectForIndex(Size size, int index) {
    final int count = math.max(1, tubes.length);
    final double gap = manifest.layout.tubeGap;
    final double usableWidth =
        (size.width - horizontalPadding * 2.0 - gap * (count - 1))
            .clamp(24.0 * count, double.infinity);
    final double tubeWidth = usableWidth / count;
    final double left = horizontalPadding + index * (tubeWidth + gap);
    return Rect.fromLTWH(left, 0.0, tubeWidth, size.height);
  }

  /// Computes the exact rack-local [Rect] of the frosted fixed-bill escrow
  /// block inside tube [tubeIndex] so hit targets align pixel-for-pixel with
  /// the painted escrow brick.
  Rect escrowRectForTube(Size size, int tubeIndex) {
    final Rect tubeRect = tubeRectForIndex(size, tubeIndex);
    final CapsuleTubeMetadata meta = tubes[tubeIndex];
    final Rect innerCavity = Rect.fromLTWH(
      tubeRect.left + 2.4,
      12.5,
      tubeRect.width - 4.8,
      tubeRect.height - 15.0,
    );
    final double logicalTubeWidth = manifest.layout.tubeWidth;
    final double logicalTubeHeight = manifest.layout.tubeHeight;
    final double scaleX = tubeRect.width / logicalTubeWidth;
    final double scaleY = tubeRect.height / logicalTubeHeight;
    final double scaleR = math.min(scaleX, scaleY);

    double? highestCapsuleTopY;
    final List<RenderedTubeCapsule> capsules =
        _liveSnapshot.capsulesForTube(meta.category.id);
    for (final RenderedTubeCapsule capsule in capsules) {
      final double cy = tubeRect.top + capsule.y * scaleY;
      final double r = capsule.radius * scaleR;
      final double drawHeight =
          capsule.shape == CapsuleShapeKind.pill ? r * 1.58 : r * 2.02;
      final double capsuleTopY = cy - drawHeight * 0.5;
      if (highestCapsuleTopY == null || capsuleTopY < highestCapsuleTopY) {
        highestCapsuleTopY = capsuleTopY;
      }
    }

    return _resolveEscrowBaseRect(
      innerCavity: innerCavity,
      heightRatio: meta.escrowHeightRatio,
      highestCapsuleTopY: highestCapsuleTopY,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || tubes.isEmpty) {
      return;
    }

    final CapsuleSimulationSnapshot activeSnapshot = _liveSnapshot;
    final double activeSheenPhase = _liveAmbientSheenPhase;
    final double activeAmbientTimeSec = _liveAmbientTimeSec;
    final double activeShakeBoost = _livePendulumShakeBoost;
    final Map<String, double> activeNozzleFlash = _liveNozzleFlashMap;
    final Map<String, double> activeEscrowShard = _liveEscrowShardMap;

    final bool isDark = manifest.isDark;
    final ThemePalette palette = manifest.palette;
    final List<Rect> tubeRects = List<Rect>.generate(
      tubes.length,
      (int i) => tubeRectForIndex(size, i),
    );

    // =========================================================================
    // L1: Seamless optical acrylic rack body, tube interiors, and top stoppers
    // =========================================================================
    if (manifest.isSpecial) {
      paintMachineBack(canvas, size, manifest.isCrystal, dark: isDark);
    } else {
      _paintL1RackCasing(canvas, size, isDark);
    }

    for (int i = 0; i < tubes.length; i++) {
      final CapsuleTubeMetadata meta = tubes[i];
      _paintL1TubeBackAndCap(
        canvas: canvas,
        tubeRect: tubeRects[i],
        isDark: isDark,
        isHighlighted: highlightedCategoryId == meta.category.id,
        accentColor: palette.capsuleColorFor(meta.category.colorKey),
        isOverspent: meta.balance.isOverspent,
        overspendColor: palette.overspendRed,
        nozzleFlash:
            (activeNozzleFlash[meta.category.id] ?? 0.0).clamp(0.0, 1.0),
        ambientTimeSec: activeAmbientTimeSec,
        tubeIndex: i,
      );
    }

    // =========================================================================
    // L2: Live physics capsules, frosted escrow blocks & damped pendulum tags
    // =========================================================================
    for (int i = 0; i < tubes.length; i++) {
      final CapsuleTubeMetadata meta = tubes[i];
      final Rect tubeRect = tubeRects[i];
      _paintL2TubeContents(
        canvas: canvas,
        tubeRect: tubeRect,
        meta: meta,
        activeSnapshot: activeSnapshot,
        activeAmbientTimeSec: activeAmbientTimeSec,
        activeShakeBoost: activeShakeBoost,
        activeEscrowShard: activeEscrowShard,
        palette: palette,
        isDark: isDark,
        tubeIndex: i,
      );
    }

    // =========================================================================
    // L3: Thick PMMA glass wall refraction bands, capsule-edge color refraction,
    //     curved softbox speculars & refined silkscreen ticks (ABOVE L2!)
    // =========================================================================
    for (int i = 0; i < tubes.length; i++) {
      final CapsuleTubeMetadata meta = tubes[i];
      _paintL3TubeFrontGlassAndTicks(
        canvas: canvas,
        tubeRect: tubeRects[i],
        tubeCapsules: activeSnapshot.capsulesForTube(meta.category.id),
        tiltXRaw: activeSnapshot.tiltX,
        activeSheenPhase: activeSheenPhase,
        palette: palette,
        isDark: isDark,
      );
    }

    if (!manifest.isSpecial) _paintL3OuterRackFrontFlange(canvas, size, isDark);
  }

  void _paintL1RackCasing(Canvas canvas, Size size, bool isDark) {
    final Rect frameRect =
        Rect.fromLTWH(0.0, 9.0, size.width, size.height - 9.0);
    final RRect frameRRect = RRect.fromRectAndCorners(
      frameRect,
      topLeft: const Radius.circular(7),
      topRight: const Radius.circular(7),
      bottomLeft: const Radius.circular(3),
      bottomRight: const Radius.circular(3),
    );

    // Warm studio ambient cast shadow behind the monolithic crystal acrylic rack.
    final Paint castShadow = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF7B573A))
          .withValues(alpha: isDark ? 0.56 : 0.14)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16.0);
    canvas.drawRRect(frameRRect.shift(const Offset(1.5, 7.0)), castShadow);

    // Warm crystal-clear backplate letting the cream / dark backdrop breathe.
    final Paint backplate = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.45, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFF282329).withValues(alpha: 0.46),
                const Color(0xFF1A171C).withValues(alpha: 0.54),
                const Color(0xFF242026).withValues(alpha: 0.48),
              ]
            : <Color>[
                const Color(0xFFFDF8F1).withValues(alpha: 0.42),
                const Color(0xFFFFFCF8).withValues(alpha: 0.24),
                const Color(0xFFEBDCC9).withValues(alpha: 0.44),
              ],
      ).createShader(frameRect);
    canvas.drawRRect(frameRRect, backplate);

    // Thick optical acrylic end walls with layered refractive glass thickness.
    final double wallWidth = math.max(5.0, horizontalPadding);
    canvas.save();
    canvas.clipRRect(frameRRect);
    _paintAcrylicEndWall(
      canvas: canvas,
      rect: Rect.fromLTWH(0.0, 9.0, wallWidth, size.height - 9.0),
      isLeft: true,
      isDark: isDark,
    );
    _paintAcrylicEndWall(
      canvas: canvas,
      rect: Rect.fromLTWH(
        size.width - wallWidth,
        9.0,
        wallWidth,
        size.height - 9.0,
      ),
      isLeft: false,
      isDark: isDark,
    );
    canvas.restore();
  }

  void _paintAcrylicEndWall({
    required Canvas canvas,
    required Rect rect,
    required bool isLeft,
    required bool isDark,
  }) {
    final Paint fill = Paint()
      ..shader = LinearGradient(
        begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
        end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
        stops: const <double>[0.0, 0.26, 0.62, 0.86, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFFF5E6D6).withValues(alpha: 0.22),
                const Color(0xFF6B5D56).withValues(alpha: 0.14),
                const Color(0xFF0E0C0F).withValues(alpha: 0.38),
                const Color(0xFFE8D5C4).withValues(alpha: 0.22),
                Colors.transparent,
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.90),
                const Color(0xFFDFCFC0).withValues(alpha: 0.40),
                const Color(0xFFB39C87).withValues(alpha: 0.24),
                Colors.white.withValues(alpha: 0.82),
                Colors.transparent,
              ],
      ).createShader(rect);
    canvas.drawRect(rect, fill);
  }

  void _paintL1TubeBackAndCap({
    required Canvas canvas,
    required Rect tubeRect,
    required bool isDark,
    required bool isHighlighted,
    required Color accentColor,
    required bool isOverspent,
    required Color overspendColor,
    required double nozzleFlash,
    required double ambientTimeSec,
    required int tubeIndex,
  }) {
    const double capHeight = 11.5;
    final Rect glassRect = Rect.fromLTWH(
      tubeRect.left + 0.5,
      capHeight - 1.5,
      tubeRect.width - 1.0,
      tubeRect.height - capHeight + 0.5,
    );
    final RRect glassRRect = RRect.fromRectAndCorners(
      glassRect,
      topLeft: const Radius.circular(6.5),
      topRight: const Radius.circular(6.5),
      bottomLeft: const Radius.circular(7),
      bottomRight: const Radius.circular(7),
    );

    if (manifest.isSpecial) {
      paintTubeFinish(
        canvas,
        tubeRect,
        manifest.isCrystal,
        front: false,
        dark: isDark,
      );
      if (nozzleFlash > 0 || isHighlighted) {
        _paintNozzleFlashGlow(
          canvas: canvas,
          glassRect: glassRect,
          glassRRect: glassRRect,
          accentColor: accentColor,
          intensity: math.max(nozzleFlash, isHighlighted ? 0.44 : 0.0),
          isDark: isDark,
        );
      }
      return;
    }
    // Warm crystal-clear cylindrical cavity interior (zero cold blue cast).
    final Paint cylinderBack = Paint()
      ..shader = LinearGradient(
        stops: const <double>[0.0, 0.12, 0.28, 0.52, 0.76, 0.90, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFF6B5E58).withValues(alpha: 0.20),
                const Color(0xFF262126).withValues(alpha: 0.40),
                const Color(0xFF131015).withValues(alpha: 0.54),
                const Color(0xFF1D191F).withValues(alpha: 0.30),
                const Color(0xFF121014).withValues(alpha: 0.50),
                const Color(0xFF2E282E).withValues(alpha: 0.34),
                const Color(0xFF75675F).withValues(alpha: 0.22),
              ]
            : <Color>[
                const Color(0xFFCBB6A2).withValues(alpha: 0.34),
                const Color(0xFFFFFCF8).withValues(alpha: 0.52),
                const Color(0xFFF3E6D7).withValues(alpha: 0.22),
                const Color(0xFFFFFDF9).withValues(alpha: 0.12),
                const Color(0xFFEDE0D0).withValues(alpha: 0.26),
                const Color(0xFFFFFBF5).withValues(alpha: 0.46),
                const Color(0xFFC4AE98).withValues(alpha: 0.38),
              ],
      ).createShader(glassRect);
    canvas.drawRRect(glassRRect, cylinderBack);

    if (isHighlighted) {
      final Paint glowPaint = Paint()
        ..color = accentColor.withValues(alpha: isDark ? 0.13 : 0.11);
      canvas.drawRRect(glassRRect, glowPaint);
    }

    // Restrained overspend floor warning tint: calm static glow in calmIdleMode,
    // or gentle breathing glow in legacy mode.
    if (isOverspent) {
      final double breath = calmIdleMode
          ? 0.36
          : computeOverspendBreathingIntensity(
              ambientTimeSec: ambientTimeSec,
              phaseOffsetRad: tubeIndex * 0.55,
              disableAnimations: disableAnimations,
            );
      canvas.save();
      canvas.clipRRect(glassRRect);

      final double glowHeight = math.min(glassRect.height * 0.26, 46.0);
      final Rect floorGlowRect = Rect.fromLTWH(
        glassRect.left,
        glassRect.bottom - glowHeight,
        glassRect.width,
        glowHeight,
      );
      final Paint floorRadial = Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, 1.08),
          radius: 1.08,
          stops: const <double>[0.0, 0.48, 1.0],
          colors: <Color>[
            overspendColor.withValues(alpha: (isDark ? 0.32 : 0.19) * breath),
            overspendColor.withValues(alpha: (isDark ? 0.13 : 0.08) * breath),
            Colors.transparent,
          ],
        ).createShader(floorGlowRect);
      canvas.drawRect(floorGlowRect, floorRadial);

      final Rect rimRect = Rect.fromLTWH(
        glassRect.left + 2.0,
        glassRect.bottom - 5.5,
        glassRect.width - 4.0,
        5.5,
      );
      final Paint rimGlow = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.transparent,
            overspendColor.withValues(alpha: (isDark ? 0.52 : 0.34) * breath),
          ],
        ).createShader(rimRect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rimRect, const Radius.circular(3.0)),
        rimGlow,
      );
      canvas.restore();
    }

    // Stronger grounded bottom contact shadow & concave elliptical seat shadow
    // where each cylindrical tube seats into the ceramic/graphite machine deck.
    final Rect seatContactShadow = Rect.fromLTWH(
      glassRect.left + 1.5,
      glassRect.bottom - 5.2,
      glassRect.width - 3.0,
      6.4,
    );
    final Paint seatAoPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.62 : 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4);
    canvas.drawOval(seatContactShadow, seatAoPaint);

    final Rect bottomMeniscus = Rect.fromLTWH(
      glassRect.left + 3.0,
      glassRect.bottom - 9.8,
      glassRect.width - 6.0,
      8.2,
    );
    final Paint meniscusFill = Paint()
      ..shader = RadialGradient(
        colors: isDark
            ? <Color>[
                Colors.black.withValues(alpha: 0.50),
                const Color(0xFF7CA0C9).withValues(alpha: 0.14),
                Colors.transparent,
              ]
            : <Color>[
                const Color(0xFF5D6673).withValues(alpha: 0.28),
                const Color(0xFFA7B0BC).withValues(alpha: 0.14),
                Colors.transparent,
              ],
      ).createShader(bottomMeniscus);
    canvas.drawOval(bottomMeniscus, meniscusFill);

    // Dispense nozzle internal category-colored illumination glow emitted from
    // the tube floor right as a jelly capsule drops out (~360ms pulse).
    if (nozzleFlash > 0.005) {
      _paintNozzleFlashGlow(
        canvas: canvas,
        glassRect: glassRect,
        glassRRect: glassRRect,
        accentColor: accentColor,
        intensity: nozzleFlash,
        isDark: isDark,
      );
    }

    // Inner recessed silicone stopper collar tucked inside top of glass tube.
    final RRect innerCollar = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        glassRect.left + 3.0,
        capHeight - 2.0,
        glassRect.width - 6.0,
        7.0,
      ),
      const Radius.circular(3.5),
    );
    final Paint collarPaint = Paint()
      ..shader = LinearGradient(
        colors: isDark
            ? const <Color>[
                Color(0xFF1D2027),
                Color(0xFF323743),
                Color(0xFF1A1D24),
              ]
            : const <Color>[
                Color(0xFFD6D1C8),
                Color(0xFFF3F0EA),
                Color(0xFFCCC7BD),
              ],
      ).createShader(innerCollar.outerRect);
    canvas.drawRRect(innerCollar, collarPaint);

    // Creamy sculpted cylindrical stopper cap matching Image 1's glossy ivory tops.
    final RRect topCap = RRect.fromRectAndCorners(
      Rect.fromLTWH(
        tubeRect.left + 1.2,
        0.4,
        tubeRect.width - 2.4,
        capHeight,
      ),
      topLeft: const Radius.circular(7.5),
      topRight: const Radius.circular(7.5),
      bottomLeft: const Radius.circular(3.5),
      bottomRight: const Radius.circular(3.5),
    );
    final Paint capShadow = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF7B573A))
          .withValues(alpha: isDark ? 0.58 : 0.18)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4);
    canvas.drawRRect(topCap.shift(const Offset(0, 1.8)), capShadow);

    final Paint capFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.42, 1.0],
        colors: isDark
            ? const <Color>[
                Color(0xFF423C42),
                Color(0xFF2D282E),
                Color(0xFF1E1B20),
              ]
            : const <Color>[
                Color(0xFFFFFFFF),
                Color(0xFFFDF7EE),
                Color(0xFFE7D7C4),
              ],
      ).createShader(topCap.outerRect);
    canvas.drawRRect(topCap, capFill);

    // Crisp grazing highlight along the top crown of the stopper cap.
    final Paint capTopEdge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = isDark
          ? const Color(0xFFF3E2D2).withValues(alpha: 0.24)
          : Colors.white.withValues(alpha: 0.96);
    canvas.drawRRect(topCap.deflate(0.45), capTopEdge);
  }

  void _paintNozzleFlashGlow({
    required Canvas canvas,
    required Rect glassRect,
    required RRect glassRRect,
    required Color accentColor,
    required double intensity,
    required bool isDark,
  }) {
    final double clamped = intensity.clamp(0.0, 1.0);
    final Color brightCore = Color.lerp(
      accentColor,
      Colors.white,
      isDark ? 0.48 : 0.38,
    )!;

    canvas.save();
    canvas.clipRRect(glassRRect);

    // 1. Soft upward internal illumination column inside lower acrylic cavity.
    final double beamHeight = math.min(glassRect.height * 0.38, 72.0);
    final Rect beamRect = Rect.fromLTWH(
      glassRect.left,
      glassRect.bottom - beamHeight,
      glassRect.width,
      beamHeight,
    );
    final Paint beamPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.0, 1.06),
        radius: 1.12,
        stops: const <double>[0.0, 0.36, 0.74, 1.0],
        colors: <Color>[
          brightCore.withValues(alpha: (isDark ? 0.62 : 0.48) * clamped),
          accentColor.withValues(alpha: (isDark ? 0.34 : 0.26) * clamped),
          accentColor.withValues(alpha: (isDark ? 0.10 : 0.08) * clamped),
          Colors.transparent,
        ],
      ).createShader(beamRect);
    canvas.drawRect(beamRect, beamPaint);

    // 2. Luminous aperture ring directly at the bottom dispense seat.
    final Rect apertureRect = Rect.fromCenter(
      center: Offset(glassRect.center.dx, glassRect.bottom - 2.6),
      width: glassRect.width * 0.76,
      height: 8.4,
    );
    final Paint aperturePaint = Paint()
      ..color = brightCore.withValues(alpha: (isDark ? 0.82 : 0.68) * clamped)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2);
    canvas.drawOval(apertureRect, aperturePaint);

    // 3. Crisp specular highlight filament along the bottom rim.
    final Paint rimFilament = Paint()
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color =
          Colors.white.withValues(alpha: (isDark ? 0.72 : 0.62) * clamped);
    canvas.drawLine(
      Offset(glassRect.left + glassRect.width * 0.22, glassRect.bottom - 1.4),
      Offset(glassRect.right - glassRect.width * 0.22, glassRect.bottom - 1.4),
      rimFilament,
    );

    canvas.restore();
  }

  void _paintL2TubeContents({
    required Canvas canvas,
    required Rect tubeRect,
    required CapsuleTubeMetadata meta,
    required CapsuleSimulationSnapshot activeSnapshot,
    required double activeAmbientTimeSec,
    required double activeShakeBoost,
    required Map<String, double> activeEscrowShard,
    required ThemePalette palette,
    required bool isDark,
    required int tubeIndex,
  }) {
    final Rect innerCavity = Rect.fromLTWH(
      tubeRect.left + 2.4,
      12.5,
      tubeRect.width - 4.8,
      tubeRect.height - 15.0,
    );
    final RRect innerClip = RRect.fromRectAndRadius(
      innerCavity,
      const Radius.circular(5.0),
    );

    final double logicalTubeWidth = manifest.layout.tubeWidth;
    final double logicalTubeHeight = manifest.layout.tubeHeight;
    final double scaleX = tubeRect.width / logicalTubeWidth;
    final double scaleY = tubeRect.height / logicalTubeHeight;
    final double scaleR = math.min(scaleX, scaleY);

    canvas.save();
    canvas.clipRRect(innerClip);

    // 1. Live Forge2D jelly capsules inside this tube.
    final List<RenderedTubeCapsule> capsules =
        activeSnapshot.capsulesForTube(meta.category.id);
    double? highestCapsuleTopY;
    for (final RenderedTubeCapsule capsule in capsules) {
      final double cx = tubeRect.left + capsule.x * scaleX;
      final double cy = tubeRect.top + capsule.y * scaleY;
      final double r = capsule.radius * scaleR;
      final Color capsuleColor = palette.capsuleColorFor(capsule.colorKey);

      final double drawWidth;
      final double drawHeight;
      if (capsule.shape == CapsuleShapeKind.pill) {
        drawWidth = math.min(innerCavity.width - 2.5, r * 2.45);
        drawHeight = r * 1.58;
      } else {
        drawWidth = r * 2.02;
        drawHeight = r * 2.02;
      }

      final double capsuleTopY = cy - drawHeight * 0.5;
      if (highestCapsuleTopY == null || capsuleTopY < highestCapsuleTopY) {
        highestCapsuleTopY = capsuleTopY;
      }

      paintJellyCapsule(
        polished: palette.isSpecial,
        canvas: canvas,
        center: Offset(cx, cy),
        width: drawWidth,
        height: drawHeight,
        angle: capsule.angle,
        baseColor: capsuleColor,
        opacity: capsule.opacity,
        isDark: isDark,
        shape: capsule.shape,
        squash: capsule.squash,
        squashAxisAngle: capsule.squashAxisAngle,
      );
    }

    // 2. Frosted fixed-bill escrow brick (multi-stage seal peel -> frost clear -> dissolve).
    final EscrowPourVisual? escrowVisual =
        activeSnapshot.escrowVisualForCategory(meta.category.id);
    final double unsealProgress =
        (escrowVisual?.unsealProgress ?? 0.0).clamp(0.0, 1.0);
    final bool hasActiveUnseal =
        escrowVisual != null && unsealProgress > 0.0 && unsealProgress < 0.999;
    final bool shouldDrawEscrow =
        (meta.balance.hasUnpaidEscrow && unsealProgress < 0.999) ||
            hasActiveUnseal;

    final Rect escrowBaseRect = _resolveEscrowBaseRect(
      innerCavity: innerCavity,
      heightRatio: meta.escrowHeightRatio,
      highestCapsuleTopY: highestCapsuleTopY,
    );

    if (shouldDrawEscrow) {
      final Money escrowAmount = meta.balance.hasUnpaidEscrow
          ? meta.balance.unpaidEscrow
          : (meta.escrowDisplayAmount ?? Money.zero);
      final String escrowTitle = meta.escrowLabel ?? meta.category.name;
      _paintEscrowBlock(
        canvas: canvas,
        escrowBaseRect: escrowBaseRect,
        title: escrowTitle,
        amount: escrowAmount,
        unsealProgress: unsealProgress,
        accentColor: palette.capsuleColorFor(meta.category.colorKey),
        palette: palette,
        isDark: isDark,
      );
    }

    // 3. Overspend red-ink hanging pendulum tag (e.g. `超了 188`), pivoted at
    //    its top eyelet hole. In `calmIdleMode`, swings strictly via damped
    //    Forge2D pendulum physics + decaying shake boost and settles still.
    if (meta.balance.isOverspent) {
      final PendulumTagState? pendulum =
          activeSnapshot.pendulumForCategory(meta.category.id);
      final double resolvedAngleRad;
      if (calmIdleMode) {
        final double basePhysicsAngle = pendulum != null
            ? pendulum.angleRad
            : (-activeSnapshot.tiltX * kOverspendTiltMaxRad);
        final double clampedShake = activeShakeBoost.clamp(0.0, 1.0);
        final double shakeFlutter = (!disableAnimations && clampedShake > 0.005)
            ? math.sin(activeAmbientTimeSec * 12.5 + tubeIndex * 0.72) *
                (4.8 * math.pi / 180.0) *
                clampedShake
            : 0.0;
        resolvedAngleRad = (basePhysicsAngle + shakeFlutter).clamp(
          -kOverspendPendulumClampRad,
          kOverspendPendulumClampRad,
        );
      } else {
        final double physicsTarget =
            (-activeSnapshot.tiltX * 14.0 * math.pi / 180.0)
                .clamp(-0.288, 0.288);
        final double physicsResidual =
            pendulum != null ? (pendulum.angleRad - physicsTarget) * 0.45 : 0.0;
        resolvedAngleRad = computeOverspendPendulumAngleRad(
          tiltX: activeSnapshot.tiltX,
          ambientTimeSec: activeAmbientTimeSec,
          shakeBoost: activeShakeBoost,
          physicsResidualRad: physicsResidual,
          phaseOffsetRad: tubeIndex * 0.72,
          disableAnimations: disableAnimations,
        );
      }
      _paintOverspendPendulumTag(
        canvas: canvas,
        innerCavity: innerCavity,
        overspendAmount: meta.balance.overspendAmount,
        angleRad: resolvedAngleRad,
        palette: palette,
        isDark: isDark,
      );
    }

    canvas.restore();

    // 4. Frosted-glass & seal-strip unseal shard burst ("撕封条") fluttering
    //    outward inside and slightly around the tube cavity as escrow dissolves.
    final double explicitShardProgress =
        (activeEscrowShard[meta.category.id] ?? 0.0).clamp(0.0, 1.0);
    final double shardProgress = explicitShardProgress > 0.0
        ? explicitShardProgress
        : (hasActiveUnseal ? unsealProgress : 0.0);
    if (shardProgress > 0.001 && shardProgress < 0.999) {
      _paintEscrowShardBurst(
        canvas: canvas,
        escrowBaseRect: escrowBaseRect,
        progress: shardProgress,
        accentColor: palette.capsuleColorFor(meta.category.colorKey),
        isDark: isDark,
      );
    }
  }

  Rect _resolveEscrowBaseRect({
    required Rect innerCavity,
    required double heightRatio,
    required double? highestCapsuleTopY,
  }) {
    final double blockWidth = innerCavity.width - 3.6;
    final double preferredHeight =
        (innerCavity.height * heightRatio.clamp(0.22, 0.52)).clamp(58.0, 118.0);
    final double minTopY = innerCavity.top + 8.0;
    final double maxBottomY = innerCavity.bottom - 8.0;

    // Rest the frosted escrow block cleanly on top of the highest capsule in
    // this tube so it never covers or overlaps any spendable capsules.
    final double targetBottomY = highestCapsuleTopY != null
        ? (highestCapsuleTopY - 3.5).clamp(minTopY + 52.0, maxBottomY)
        : maxBottomY;
    final double availableAbove = math.max(52.0, targetBottomY - minTopY);
    final double blockHeight = math.min(preferredHeight, availableAbove);
    final double baseTop =
        (targetBottomY - blockHeight).clamp(minTopY, maxBottomY - blockHeight);

    return Rect.fromLTWH(
      innerCavity.center.dx - blockWidth / 2.0,
      baseTop,
      blockWidth,
      blockHeight,
    );
  }

  void _paintEscrowBlock({
    required Canvas canvas,
    required Rect escrowBaseRect,
    required String title,
    required Money amount,
    required double unsealProgress,
    required Color accentColor,
    required ThemePalette palette,
    required bool isDark,
  }) {
    final double p = unsealProgress.clamp(0.0, 1.0);
    // Multi-stage unseal choreography:
    // Stage 1 (0.00..0.34): Paper/foil seal strip peels & curls from corners.
    // Stage 2 (0.22..0.64): Frosted polycarbonate surface clears to transparent,
    //                       revealing faint inner jelly capsule silhouettes.
    // Stage 3 (0.42..1.00): Block opens at bottom, lifts gently, and dissolves.
    final double sealPeel = (p / 0.34).clamp(0.0, 1.0);
    final double frostClear = ((p - 0.22) / 0.42).clamp(0.0, 1.0);
    final double dissolve = ((p - 0.42) / 0.58).clamp(0.0, 1.0);

    final double easedDissolve = Curves.easeOutCubic.transform(dissolve);
    final double shellOpacity =
        math.pow(1.0 - dissolve, 1.35).toDouble().clamp(0.0, 1.0);
    if (shellOpacity <= 0.01) {
      return;
    }

    final double frostFactor =
        (1.0 - Curves.easeInOut.transform(frostClear)).clamp(0.0, 1.0);
    final double blockWidth = escrowBaseRect.width;
    final double blockHeight = escrowBaseRect.height;

    final double liftY = -easedDissolve * 34.0;
    final double scaleY = 1.0 - easedDissolve * 0.12;
    final double scaleX = 1.0 + easedDissolve * 0.05;

    final Offset center = Offset(
      escrowBaseRect.center.dx,
      escrowBaseRect.center.dy + liftY,
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scaleX, scaleY);

    final Rect rect = Rect.fromCenter(
      center: Offset.zero,
      width: blockWidth,
      height: blockHeight,
    );
    final RRect rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));

    // Soft cast shadow beneath the frosted polycarbonate brick.
    final Paint shadowPaint = Paint()
      ..color =
          Colors.black.withValues(alpha: (isDark ? 0.42 : 0.12) * shellOpacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
    canvas.drawRRect(rrect.shift(const Offset(0, 2.5)), shadowPaint);

    // Subtle translucent jelly capsule silhouettes revealed inside the escrow
    // block during Stage 2 as the frosted surface turns clear right before pour.
    if (frostClear > 0.04) {
      final double revealAlpha =
          (math.sin(frostClear * math.pi * 0.85) * shellOpacity * 0.62)
              .clamp(0.0, 1.0);
      if (revealAlpha > 0.01) {
        canvas.save();
        canvas.clipRRect(rrect);
        final double dropShift = easedDissolve * 14.0;
        final double pillW = math.min(blockWidth * 0.48, 20.0);
        final double pillH = pillW * 0.64;
        for (int row = 0; row < 2; row++) {
          for (int col = 0; col < 2; col++) {
            final double px =
                (col == 0 ? -blockWidth * 0.21 : blockWidth * 0.21);
            final double py = rect.bottom -
                pillH * 0.8 -
                row * (pillH * 0.92) -
                (col == 1 ? 4.0 : 0.0) +
                dropShift;
            paintJellyCapsule(
              polished: palette.isSpecial,
              canvas: canvas,
              center: Offset(px, py),
              width: pillW,
              height: pillH,
              angle: col == 0 ? 0.34 : -0.32,
              baseColor: accentColor,
              opacity: revealAlpha,
              isDark: isDark,
              shape: CapsuleShapeKind.pill,
              drawContactShadow: false,
            );
          }
        }
        canvas.restore();
      }
    }

    // Frosted matte semi-transparent acrylic ice brick that clears smoothly in Stage 2.
    final double bodyFrostAlpha =
        (isDark ? (0.18 + 0.56 * frostFactor) : (0.22 + 0.64 * frostFactor)) *
            shellOpacity;
    final Paint bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: palette.isSpecial
            ? (isDark
                ? (palette.isCrystal
                    ? <Color>[
                        const Color(0xFF394A94)
                            .withValues(alpha: bodyFrostAlpha * 0.92),
                        const Color(0xFF1F2859)
                            .withValues(alpha: bodyFrostAlpha * 0.84),
                        const Color(0xFF2B3573)
                            .withValues(alpha: bodyFrostAlpha * 0.90),
                      ]
                    : <Color>[
                        const Color(0xFF3C4354)
                            .withValues(alpha: bodyFrostAlpha * 0.92),
                        const Color(0xFF232833)
                            .withValues(alpha: bodyFrostAlpha * 0.86),
                        const Color(0xFF2D3342)
                            .withValues(alpha: bodyFrostAlpha * 0.90),
                      ])
                : <Color>[
                    Colors.white.withValues(alpha: bodyFrostAlpha * 0.94),
                    palette.surfaceElevated
                        .withValues(alpha: bodyFrostAlpha * 0.86),
                    palette.surface.withValues(alpha: bodyFrostAlpha * 0.90),
                  ])
            : isDark
                ? <Color>[
                    const Color(0xFF3A4050).withValues(alpha: bodyFrostAlpha),
                    const Color(0xFF242834)
                        .withValues(alpha: bodyFrostAlpha * 0.88),
                    const Color(0xFF1C202A)
                        .withValues(alpha: bodyFrostAlpha * 0.92),
                  ]
                : <Color>[
                    const Color(0xFFFFFDF9).withValues(alpha: bodyFrostAlpha),
                    const Color(0xFFF7EFE4)
                        .withValues(alpha: bodyFrostAlpha * 0.88),
                    const Color(0xFFECE0D0)
                        .withValues(alpha: bodyFrostAlpha * 0.92),
                  ],
      ).createShader(rect);
    canvas.drawRRect(rrect, bodyPaint);

    // Subtle frosted internal specular rim + diagonal acrylic sheen.
    canvas.save();
    canvas.clipRRect(rrect);
    final Paint innerSheen = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          (palette.isCrystal && isDark ? const Color(0xFFA8ECFF) : Colors.white)
              .withValues(
            alpha: (isDark ? 0.24 : 0.72) *
                (0.35 + 0.65 * frostFactor) *
                shellOpacity,
          ),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height * 0.36),
      );
    canvas.drawRRect(rrect, innerSheen);

    final Path diagFrost = Path()
      ..moveTo(rect.left + rect.width * 0.14, rect.top)
      ..lineTo(rect.left + rect.width * 0.44, rect.top)
      ..lineTo(rect.left + rect.width * 0.08, rect.bottom)
      ..lineTo(rect.left - rect.width * 0.16, rect.bottom)
      ..close();
    canvas.drawPath(
      diagFrost,
      Paint()
        ..color = Colors.white.withValues(
          alpha: (isDark ? 0.09 : 0.26) * frostFactor * shellOpacity,
        ),
    );
    canvas.restore();

    // Fine chamfered edge stroke.
    final Paint borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..color = isDark
          ? const Color(0xFFDCEBFF).withValues(alpha: 0.30 * shellOpacity)
          : Colors.white.withValues(alpha: 0.92 * shellOpacity);
    canvas.drawRRect(rrect.deflate(0.45), borderPaint);

    final Paint outerHairline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.48 * shellOpacity)
          : const Color(0xFFBDC3CC).withValues(alpha: 0.58 * shellOpacity);
    canvas.drawRRect(rrect, outerHairline);

    // Paper/foil seal strip spanning the lower edge of the escrow block:
    // At rest (`p == 0`), sits flush across the bottom seam with corner pull
    // tabs; during Stage 1 (`0.00..0.34`), peels & curls open from both corners.
    final double stripFade =
        (1.0 - ((p - 0.24) / 0.22).clamp(0.0, 1.0)).clamp(0.0, 1.0);
    if (stripFade > 0.01) {
      final double peelEased = Curves.easeOutCubic.transform(sealPeel);
      const double stripH = 5.4;
      final double stripBaseY = rect.bottom - stripH - 1.4;
      final double halfStripW = (blockWidth - 4.0) * 0.5;
      final Color foilBase = Color.lerp(
        isDark ? const Color(0xFF4B5568) : const Color(0xFFE7DFD2),
        accentColor,
        isDark ? 0.24 : 0.18,
      )!;
      final Color foilEdge =
          isDark ? const Color(0xFFD2E2F8) : const Color(0xFFFFFEFA);

      for (final int side in const <int>[-1, 1]) {
        canvas.save();
        final double hingeX = side * halfStripW * (1.0 - peelEased * 0.62);
        final double curlLift = peelEased * 7.5;
        final double curlAngle = side * peelEased * 0.58;
        canvas.translate(hingeX, stripBaseY + stripH * 0.5 - curlLift);
        canvas.rotate(curlAngle);

        final Rect halfRect = Rect.fromLTWH(
          side < 0 ? 0.0 : -halfStripW * (1.0 - peelEased * 0.24),
          -stripH * 0.5,
          halfStripW * (1.0 - peelEased * 0.24),
          stripH,
        );
        final RRect halfRRect =
            RRect.fromRectAndRadius(halfRect, const Radius.circular(2.2));
        final Paint foilPaint = Paint()
          ..color = foilBase.withValues(alpha: 0.92 * stripFade);
        canvas.drawRRect(halfRRect, foilPaint);

        final Paint foilBorder = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = foilEdge.withValues(alpha: 0.65 * stripFade);
        canvas.drawRRect(halfRRect, foilBorder);
        canvas.restore();
      }
    }

    // Unseal fracture shimmer line along the bottom seal while peeling open.
    if (p > 0.02 && p < 0.62) {
      final double flash = math.sin(((p - 0.02) / 0.60) * math.pi);
      final Paint sealFlash = Paint()
        ..strokeWidth = 2.0
        ..color = Colors.white.withValues(alpha: 0.80 * flash)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
      canvas.drawLine(
        Offset(rect.left + 4, rect.bottom - 1),
        Offset(rect.right - 4, rect.bottom - 1),
        sealFlash,
      );
    }

    // Crisp centered typography + miniature frosted padlock emblem at top.
    final double textAlpha = (0.25 + 0.75 * frostFactor) * shellOpacity;
    if (blockHeight >= 52.0 && textAlpha > 0.05) {
      const double lockCx = 0.0;
      final double lockTop = rect.top + 6.5;
      final Color lockInk =
          palette.textSecondary.withValues(alpha: 0.78 * textAlpha);
      final Paint shacklePaint = Paint()
        ..color = lockInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(lockCx, lockTop + 3.2),
          width: 4.8,
          height: 5.2,
        ),
        math.pi,
        math.pi,
        false,
        shacklePaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(lockCx, lockTop + 6.2),
            width: 7.4,
            height: 5.2,
          ),
          const Radius.circular(1.5),
        ),
        Paint()..color = lockInk,
      );
    }

    final String balancedTitle = title.length == 4 && !title.contains('\n')
        ? '${title.substring(0, 2)}\n${title.substring(2)}'
        : title;
    final String amountText = amount.isPositive ? amount.format() : '';
    final TextPainter textPainter = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      text: TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: balancedTitle,
            style: TextStyle(
              fontFamily: 'HarmonyOSSansSC',
              fontSize: 10.4,
              fontWeight: FontWeight.w600,
              height: 1.18,
              color: palette.textPrimary.withValues(alpha: 0.92 * textAlpha),
            ),
          ),
          if (amountText.isNotEmpty)
            TextSpan(
              text: '\n$amountText',
              style: TextStyle(
                fontFamily: 'HarmonyOSSansSC',
                fontSize: 11.6,
                fontWeight: FontWeight.w700,
                height: 1.28,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
                color: palette.textPrimary.withValues(alpha: 0.96 * textAlpha),
              ),
            ),
        ],
      ),
    )..layout(maxWidth: blockWidth - 4.0);

    textPainter.paint(
      canvas,
      Offset(
        -textPainter.width / 2.0,
        -textPainter.height / 2.0 + (blockHeight >= 52.0 ? 2.5 : -2.0),
      ),
    );

    canvas.restore();
  }

  void _paintEscrowShardBurst({
    required Canvas canvas,
    required Rect escrowBaseRect,
    required double progress,
    required Color accentColor,
    required bool isDark,
  }) {
    final Offset origin = escrowBaseRect.center;
    final Size blockSize = escrowBaseRect.size;
    final Color frostedTint = Color.lerp(
      isDark ? const Color(0xFFDCEBFF) : const Color(0xFFF6F8FB),
      accentColor,
      isDark ? 0.22 : 0.16,
    )!;
    final Color highlightEdge = isDark ? const Color(0xFFF2F8FF) : Colors.white;

    // Reuse a single Path and two Paint objects across all 16 shards.
    final Path shardPath = Path();
    final Paint fillPaint = Paint()..style = PaintingStyle.fill;
    final Paint edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    for (final EscrowShardSpec spec in kEscrowShardSpecs) {
      final EscrowShardState state = evaluateEscrowShard(
        spec: spec,
        progress: progress,
        origin: origin,
        blockSize: blockSize,
      );
      if (!state.isVisible) {
        continue;
      }

      final double halfW = (spec.widthPx * state.scale) * 0.5;
      final double halfH = (spec.heightPx * state.scale) * 0.5;

      shardPath.reset();
      if (spec.polygonVariant == 0) {
        // Faceted frosted-glass rhombus shard.
        shardPath
          ..moveTo(0.0, -halfH)
          ..lineTo(halfW, -halfH * 0.15)
          ..lineTo(halfW * 0.25, halfH)
          ..lineTo(-halfW, halfH * 0.20)
          ..close();
      } else if (spec.polygonVariant == 1) {
        // Torn matte seal-strip trapezoid.
        shardPath
          ..moveTo(-halfW, -halfH * 0.72)
          ..lineTo(halfW * 0.85, -halfH)
          ..lineTo(halfW, halfH * 0.78)
          ..lineTo(-halfW * 0.78, halfH)
          ..close();
      } else {
        // Crisp triangular frosted glass splinter.
        shardPath
          ..moveTo(-halfW, halfH * 0.75)
          ..lineTo(0.0, -halfH)
          ..lineTo(halfW, halfH * 0.55)
          ..close();
      }

      fillPaint.color = frostedTint.withValues(
        alpha: (isDark ? 0.76 : 0.86) * state.opacity,
      );
      edgePaint.color = highlightEdge.withValues(
        alpha: (isDark ? 0.62 : 0.92) * state.opacity,
      );

      canvas.save();
      canvas.translate(state.position.dx, state.position.dy);
      canvas.rotate(state.angleRad);
      canvas.drawPath(shardPath, fillPaint);
      canvas.drawPath(shardPath, edgePaint);
      canvas.restore();
    }
  }

  Paint _frostedTag(ThemePalette palette, Rect bounds, bool isDark) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: isDark
          ? <Color>[
              palette.overspendBg.withValues(alpha: 0.88),
              palette.surface.withValues(alpha: 0.82),
              palette.overspendBg.withValues(alpha: 0.86),
            ]
          : <Color>[
              const Color(0xf0ffffff),
              palette.surfaceElevated.withValues(alpha: .90),
              const Color(0xdeffffff),
            ],
    ).createShader(bounds);
  void _paintOverspendPendulumTag({
    required Canvas canvas,
    required Rect innerCavity,
    required Money overspendAmount,
    required double angleRad,
    required ThemePalette palette,
    required bool isDark,
  }) {
    final Offset ceilingAnchor = Offset(innerCavity.center.dx, innerCavity.top);
    final double stringLength = (innerCavity.height * 0.12).clamp(22.0, 36.0);
    final double tagWidth = (innerCavity.width * 0.86).clamp(32.0, 44.0);
    final double tagHeight = (innerCavity.height * 0.25).clamp(58.0, 74.0);
    const double chamfer = 8.5;
    const double eyeletOffsetFromTop = 9.0;
    final double cordLengthToEyelet = stringLength - 4.0 + eyeletOffsetFromTop;

    // Gentle cord deflection so the suspended label pivots physically at its
    // top eyelet hole while the taut cord connects cleanly to the ceiling cap.
    final double cordAngleRad = angleRad * 0.44;
    final Offset eyeletPivot = Offset(
      ceilingAnchor.dx - math.sin(cordAngleRad) * cordLengthToEyelet,
      ceilingAnchor.dy + math.cos(cordAngleRad) * cordLengthToEyelet,
    );

    // 1. Top suspension string shadow & braided cord (ceiling anchor -> eyelet).
    final Paint cordShadow = Paint()
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = Colors.black.withValues(alpha: isDark ? 0.50 : 0.14);
    canvas.drawLine(
      ceilingAnchor + const Offset(0.8, 0.0),
      eyeletPivot + const Offset(0.8, 0.0),
      cordShadow,
    );

    final Paint cordPaint = Paint()
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..color = isDark ? const Color(0xFFB4BDCB) : const Color(0xFFF3F3F0);
    canvas.drawLine(ceilingAnchor, eyeletPivot, cordPaint);

    // Pivot the hanging luggage tag directly around its top eyelet hole!
    canvas.save();
    canvas.translate(eyeletPivot.dx, eyeletPivot.dy);
    canvas.rotate(angleRad);

    // 2. Classic luggage-style chamfered hang-tag path in eyelet-local space.
    final double halfW = tagWidth / 2.0;
    const double tagTopY = -eyeletOffsetFromTop;
    final double bottomY = tagTopY + tagHeight;
    final Path tagPath = Path()
      ..moveTo(-halfW + chamfer, tagTopY)
      ..lineTo(halfW - chamfer, tagTopY)
      ..lineTo(halfW, tagTopY + chamfer)
      ..lineTo(halfW, bottomY - 5.0)
      ..quadraticBezierTo(halfW, bottomY, halfW - 5.0, bottomY)
      ..lineTo(-halfW + 5.0, bottomY)
      ..quadraticBezierTo(-halfW, bottomY, -halfW, bottomY - 5.0)
      ..lineTo(-halfW, tagTopY + chamfer)
      ..close();

    // Soft cast shadow or dark-mode crimson ambient glow behind the tag.
    if (isDark) {
      final Paint redGlow = Paint()
        ..color = palette.overspendRed.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9.0);
      canvas.drawPath(tagPath, redGlow);
    } else {
      final Paint tagShadow = Paint()
        ..color = Colors.black.withValues(alpha: 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
      canvas.drawPath(tagPath.shift(const Offset(1.0, 3.0)), tagShadow);
    }

    // Tag frosted translucent body fill.
    final Rect tagBounds = Rect.fromLTRB(-halfW, tagTopY, halfW, bottomY);
    final Paint tagFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const <Color>[
                Color(0xEE3E2022),
                Color(0xE22D1618),
              ]
            : const <Color>[
                Color(0xF6FFFDF8),
                Color(0xEEF5EADF),
              ],
      ).createShader(tagBounds);
    canvas.drawPath(
      tagPath,
      palette.isSpecial ? _frostedTag(palette, tagBounds, isDark) : tagFill,
    );

    // Tag perimeter warm cream/red-accented hairline border.
    final Paint tagBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..color = isDark
          ? palette.overspendRed.withValues(alpha: 0.65)
          : const Color(0xFFD9C7B4).withValues(alpha: 0.85);
    canvas.drawPath(tagPath, tagBorder);

    // Eyelet ring hole anchored at local origin (0, 0).
    const Offset holeCenter = Offset.zero;
    final Paint holeFill = Paint()
      ..color = isDark
          ? const Color(0xFF14161D)
          : const Color(0xFFDADCE2).withValues(alpha: 0.85);
    canvas.drawCircle(holeCenter, 2.4, holeFill);

    final Paint holeRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = isDark
          ? palette.overspendRed.withValues(alpha: 0.55)
          : const Color(0xFFB5B8C0);
    canvas.drawCircle(holeCenter, 2.7, holeRing);

    // Knot loop visually anchoring the cord inside the eyelet.
    canvas.drawLine(
      const Offset(0.0, tagTopY + 1.0),
      const Offset(0.0, 0.2),
      cordPaint,
    );

    // Crisp overspend red copy (`超了` / `188`).
    final String amountStr = overspendAmount.format(
      withThousandsSeparator: false,
    );
    final TextPainter tagText = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      text: TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: '超了\n',
            style: TextStyle(
              fontFamily: 'HarmonyOSSansSC',
              fontSize: 11.2,
              fontWeight: FontWeight.w700,
              height: 1.28,
              color: palette.overspendRed,
            ),
          ),
          TextSpan(
            text: amountStr,
            style: TextStyle(
              fontFamily: 'HarmonyOSSansSC',
              fontSize: 12.6,
              fontWeight: FontWeight.w800,
              height: 1.24,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
              color: palette.overspendRed,
            ),
          ),
        ],
      ),
    )..layout(maxWidth: tagWidth - 4.0);

    final double textCenterY = tagTopY + 14.0 + (tagHeight - 16.0) / 2.0;
    tagText.paint(
      canvas,
      Offset(
        -tagText.width / 2.0,
        textCenterY - tagText.height / 2.0,
      ),
    );

    canvas.restore();
  }

  /// Renders thick 3D transparent PMMA cylindrical glass walls via layered
  /// refractive bands (left slender soft reflection + right slightly darker
  /// refractive edge), capsule wall edge color refraction, transparent rounded
  /// upper glass mouth lip & meniscus, and finer frosted silkscreen scale ticks
  /// strictly OVER L2 capsules.
  void _paintL3TubeFrontGlassAndTicks({
    required Canvas canvas,
    required Rect tubeRect,
    required List<RenderedTubeCapsule> tubeCapsules,
    required double tiltXRaw,
    required double activeSheenPhase,
    required ThemePalette palette,
    required bool isDark,
  }) {
    if (palette.isSpecial) {
      paintTubeFinish(
        canvas,
        tubeRect,
        palette.isCrystal,
        front: true,
        dark: isDark,
      );
      return;
    }
    final Rect glassRect = Rect.fromLTWH(
      tubeRect.left + 0.5,
      11.0,
      tubeRect.width - 1.0,
      tubeRect.height - 11.5,
    );
    final RRect glassRRect = RRect.fromRectAndCorners(
      glassRect,
      topLeft: const Radius.circular(6.5),
      topRight: const Radius.circular(6.5),
      bottomLeft: const Radius.circular(7),
      bottomRight: const Radius.circular(7),
    );

    canvas.save();
    canvas.clipRRect(glassRRect);

    // 1. Thick optical PMMA left & right cylindrical glass wall refraction bands:
    //    - Left edge catches clean top-left studio light.
    //    - Right edge rolls off into a slightly darker refractive depth band
    //      giving unmistakable 3D cylindrical volume.
    final double tiltX = tiltXRaw.clamp(-1.0, 1.0);
    final double leftWallBoost = (1.0 - tiltX * 0.16).clamp(0.84, 1.16);
    final double rightWallBoost = (1.0 + tiltX * 0.16).clamp(0.84, 1.16);
    final double wallThickness = (glassRect.width * 0.12).clamp(4.6, 6.8);

    // Left glass wall: outer crystal edge -> bright inner caustic -> soft shade.
    final Rect leftWallRect = Rect.fromLTWH(
      glassRect.left,
      glassRect.top,
      wallThickness,
      glassRect.height,
    );
    final Paint leftWallPaint = Paint()
      ..shader = LinearGradient(
        stops: const <double>[0.0, 0.24, 0.50, 0.78, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFFE6D4C2)
                    .withValues(alpha: (0.24 * leftWallBoost).clamp(0.0, 1.0)),
                const Color(0xFF262127).withValues(alpha: 0.22),
                const Color(0xFFFFF2E5)
                    .withValues(alpha: (0.34 * leftWallBoost).clamp(0.0, 1.0)),
                const Color(0xFF121014).withValues(alpha: 0.24),
                Colors.transparent,
              ]
            : <Color>[
                const Color(0xFFB59E88).withValues(alpha: 0.30),
                const Color(0xFFF6ECE0).withValues(alpha: 0.32),
                Colors.white
                    .withValues(alpha: (0.94 * leftWallBoost).clamp(0.0, 1.0)),
                const Color(0xFFB6A08A).withValues(alpha: 0.16),
                Colors.transparent,
              ],
      ).createShader(leftWallRect);
    canvas.drawRect(leftWallRect, leftWallPaint);

    // Right glass wall: richer warm refractive depth roll-off.
    final Rect rightWallRect = Rect.fromLTWH(
      glassRect.right - wallThickness * 1.15,
      glassRect.top,
      wallThickness * 1.15,
      glassRect.height,
    );
    final Paint rightWallPaint = Paint()
      ..shader = LinearGradient(
        stops: const <double>[0.0, 0.26, 0.52, 0.78, 1.0],
        colors: isDark
            ? <Color>[
                Colors.transparent,
                const Color(0xFF0B090C).withValues(alpha: 0.38),
                const Color(0xFFF0DFCE)
                    .withValues(alpha: (0.18 * rightWallBoost).clamp(0.0, 1.0)),
                const Color(0xFF151217).withValues(alpha: 0.44),
                const Color(0xFF8C7A6C)
                    .withValues(alpha: (0.24 * rightWallBoost).clamp(0.0, 1.0)),
              ]
            : <Color>[
                Colors.transparent,
                const Color(0xFF9C836B).withValues(alpha: 0.22),
                Colors.white
                    .withValues(alpha: (0.68 * rightWallBoost).clamp(0.0, 1.0)),
                const Color(0xFFCBB6A0).withValues(alpha: 0.34),
                const Color(0xFF998068).withValues(alpha: 0.40),
              ],
      ).createShader(rightWallRect);
    canvas.drawRect(rightWallRect, rightWallPaint);

    // 2. Capsule wall edge refraction: when any jelly capsule rests within
    //    ~4.5px of the left or right inner tube wall, paint a subtle optical
    //    color-tinted crescent glow inside the thick side glass wall beside it!
    if (tubeCapsules.isNotEmpty) {
      final double logicalTubeWidth = manifest.layout.tubeWidth;
      final double logicalTubeHeight = manifest.layout.tubeHeight;
      final double scaleX = tubeRect.width / logicalTubeWidth;
      final double scaleY = tubeRect.height / logicalTubeHeight;
      final double scaleR = math.min(scaleX, scaleY);
      final double innerLeft = tubeRect.left + 2.4;
      final double innerRight = tubeRect.right - 2.4;
      const double wallRefractThresholdPx = 4.5;

      for (final RenderedTubeCapsule capsule in tubeCapsules) {
        if (capsule.opacity <= 0.05) {
          continue;
        }
        final double cx = tubeRect.left + capsule.x * scaleX;
        final double cy = tubeRect.top + capsule.y * scaleY;
        final double r = capsule.radius * scaleR;
        final double drawW = capsule.shape == CapsuleShapeKind.pill
            ? math.min((innerRight - innerLeft) - 2.5, r * 2.45)
            : r * 2.02;
        final double drawH =
            capsule.shape == CapsuleShapeKind.pill ? r * 1.58 : r * 2.02;
        final double capR = drawH * 0.5;
        final double halfStraight = math.max(0.0, (drawW - drawH) * 0.5);
        final double halfX =
            halfStraight * math.cos(capsule.angle).abs() + capR;

        final double leftDist = (cx - halfX) - innerLeft;
        final double rightDist = innerRight - (cx + halfX);
        final Color tintColor = palette.capsuleColorFor(capsule.colorKey);

        if (leftDist <= wallRefractThresholdPx) {
          final double prox =
              (1.0 - (leftDist / wallRefractThresholdPx).clamp(0.0, 1.0));
          final double glowAlpha =
              (isDark ? 0.34 : 0.28) * prox * capsule.opacity;
          if (glowAlpha > 0.01) {
            final Rect refractRect = Rect.fromCenter(
              center: Offset(glassRect.left + wallThickness * 0.42, cy),
              width: wallThickness * 1.08,
              height: drawH * 1.38,
            );
            final Paint refractPaint = Paint()
              ..shader = RadialGradient(
                colors: <Color>[
                  tintColor.withValues(alpha: glowAlpha),
                  tintColor.withValues(alpha: glowAlpha * 0.35),
                  Colors.transparent,
                ],
              ).createShader(refractRect);
            canvas.drawOval(refractRect, refractPaint);
          }
        }

        if (rightDist <= wallRefractThresholdPx) {
          final double prox =
              (1.0 - (rightDist / wallRefractThresholdPx).clamp(0.0, 1.0));
          final double glowAlpha =
              (isDark ? 0.30 : 0.24) * prox * capsule.opacity;
          if (glowAlpha > 0.01) {
            final Rect refractRect = Rect.fromCenter(
              center: Offset(glassRect.right - wallThickness * 0.44, cy),
              width: wallThickness * 1.08,
              height: drawH * 1.38,
            );
            final Paint refractPaint = Paint()
              ..shader = RadialGradient(
                colors: <Color>[
                  tintColor.withValues(alpha: glowAlpha),
                  tintColor.withValues(alpha: glowAlpha * 0.35),
                  Colors.transparent,
                ],
              ).createShader(refractRect);
            canvas.drawOval(refractRect, refractPaint);
          }
        }
      }
    }

    // 3. Left slender soft cylindrical reflection + delicate hairline catch-light
    //    subtly gliding with `tiltX` and optional `ambientSheenPhase`.
    final double sheenDrift =
        math.sin(activeSheenPhase * 2.0 * math.pi) * 0.032;
    final double softboxParallax = tiltX * 0.12 + sheenDrift;
    final Rect primarySoftbox = Rect.fromLTWH(
      glassRect.left + glassRect.width * (0.14 + softboxParallax * 0.85),
      glassRect.top + 5.0,
      math.max(4.0, glassRect.width * 0.145),
      glassRect.height - 11.0,
    );
    final Paint softboxHorizontal = Paint()
      ..shader = LinearGradient(
        stops: const <double>[0.0, 0.35, 0.72, 1.0],
        colors: isDark
            ? <Color>[
                Colors.transparent,
                const Color(0xFFDCEBFF).withValues(alpha: 0.18),
                const Color(0xFFDCEBFF).withValues(alpha: 0.07),
                Colors.transparent,
              ]
            : <Color>[
                Colors.transparent,
                Colors.white.withValues(alpha: 0.54),
                Colors.white.withValues(alpha: 0.18),
                Colors.transparent,
              ],
      ).createShader(primarySoftbox);
    canvas.drawRRect(
      RRect.fromRectAndRadius(primarySoftbox, const Radius.circular(4.0)),
      softboxHorizontal,
    );

    // Delicate slender vertical hairline catch-light inside the left softbox.
    final Rect softboxCore = Rect.fromLTWH(
      glassRect.left + glassRect.width * (0.175 + softboxParallax),
      glassRect.top + 9.0,
      math.max(1.2, glassRect.width * 0.028),
      glassRect.height - 20.0,
    );
    final Paint softboxCorePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.10, 0.88, 1.0],
        colors: isDark
            ? <Color>[
                Colors.transparent,
                const Color(0xFFEAF4FF).withValues(alpha: 0.25),
                const Color(0xFFDCEBFF).withValues(alpha: 0.12),
                Colors.transparent,
              ]
            : <Color>[
                Colors.transparent,
                Colors.white.withValues(alpha: 0.76),
                Colors.white.withValues(alpha: 0.38),
                Colors.transparent,
              ],
      ).createShader(softboxCore);
    canvas.drawRect(softboxCore, softboxCorePaint);

    // 4. Transparent rounded glass mouth lip & curved meniscus refraction
    //    directly beneath the ceramic/graphite top stopper cap.
    final Rect glassLipBand = Rect.fromLTWH(
      glassRect.left + 1.0,
      glassRect.top + 0.5,
      glassRect.width - 2.0,
      6.4,
    );
    final RRect glassLipRRect = RRect.fromRectAndCorners(
      glassLipBand,
      topLeft: const Radius.circular(5.5),
      topRight: const Radius.circular(5.5),
      bottomLeft: const Radius.circular(4.0),
      bottomRight: const Radius.circular(4.0),
    );
    final Paint glassLipFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.36, 0.72, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFFE6F2FF).withValues(alpha: 0.28),
                const Color(0xFF9AC0EB).withValues(alpha: 0.12),
                Colors.black.withValues(alpha: 0.26),
                Colors.transparent,
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.84),
                const Color(0xFFE4E9F1).withValues(alpha: 0.42),
                const Color(0xFF98A2B0).withValues(alpha: 0.20),
                Colors.transparent,
              ],
      ).createShader(glassLipBand);
    canvas.drawRRect(glassLipRRect, glassLipFill);

    // Curved meniscus highlight arc right under the rounded glass mouth lip.
    final Path meniscusArc = Path()
      ..moveTo(glassRect.left + 4.0, glassRect.top + 5.8)
      ..quadraticBezierTo(
        glassRect.center.dx,
        glassRect.top + 8.6,
        glassRect.right - 4.0,
        glassRect.top + 5.8,
      );
    final Paint meniscusHighlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: isDark
            ? <Color>[
                Colors.transparent,
                const Color(0xFFE6F2FF).withValues(alpha: 0.36),
                Colors.transparent,
              ]
            : <Color>[
                Colors.transparent,
                Colors.white.withValues(alpha: 0.86),
                Colors.transparent,
              ],
      ).createShader(glassLipBand);
    canvas.drawPath(meniscusArc, meniscusHighlight);

    // Soft glass dome shoulder fade below the mouth lip.
    final Rect topShoulderRect = Rect.fromLTWH(
      glassRect.left,
      glassRect.top + 4.5,
      glassRect.width,
      13.0,
    );
    final Paint topGloss = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          (isDark ? const Color(0xFFDCEBFF) : Colors.white)
              .withValues(alpha: isDark ? 0.12 : 0.34),
          Colors.transparent,
        ],
      ).createShader(topShoulderRect);
    canvas.drawRect(topShoulderRect, topGloss);

    // 5. Finer frosted laboratory silkscreen graduation ticks (delicate
    //    micro-graduations, refined lengths, subtle frosted opacity).
    final double tickTop = glassRect.top + glassRect.height * 0.13;
    final double tickBottom = glassRect.bottom - glassRect.height * 0.085;
    const int tickIntervals = 16;
    final double stepY = (tickBottom - tickTop) / tickIntervals;
    final double cx = glassRect.center.dx;
    final double majorHalfW = (glassRect.width * 0.132).clamp(4.6, 7.2);
    final double minorHalfW = (glassRect.width * 0.068).clamp(2.4, 3.9);

    final Paint tickShadowPaint = Paint()
      ..strokeWidth = 0.70
      ..strokeCap = StrokeCap.round
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.28)
          : const Color(0xFF8C735B).withValues(alpha: 0.22);

    final Paint tickMajorPaint = Paint()
      ..strokeWidth = 0.95
      ..strokeCap = StrokeCap.round
      ..color = isDark
          ? const Color(0xFFF3E2D2).withValues(alpha: 0.42)
          : Colors.white.withValues(alpha: 0.84);

    final Paint tickMinorPaint = Paint()
      ..strokeWidth = 0.70
      ..strokeCap = StrokeCap.round
      ..color = isDark
          ? const Color(0xFFF3E2D2).withValues(alpha: 0.24)
          : Colors.white.withValues(alpha: 0.58);

    for (int step = 0; step <= tickIntervals; step++) {
      final double y = tickTop + step * stepY;
      final bool isMajor = step % 4 == 0;
      final double halfW = isMajor ? majorHalfW : minorHalfW;

      canvas.drawLine(
        Offset(cx - halfW, y + 0.45),
        Offset(cx + halfW, y + 0.45),
        tickShadowPaint,
      );
      canvas.drawLine(
        Offset(cx - halfW, y),
        Offset(cx + halfW, y),
        isMajor ? tickMajorPaint : tickMinorPaint,
      );
    }

    canvas.restore();
  }

  void _paintL3OuterRackFrontFlange(Canvas canvas, Size size, bool isDark) {
    // Upper translucent PMMA optical collar bridge spanning across the rack.
    final Rect topBridge = Rect.fromLTWH(2.0, 9.5, size.width - 4.0, 8.5);
    final Paint bridgePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? <Color>[
                const Color(0xFFDCEBFF).withValues(alpha: 0.14),
                Colors.transparent,
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.54),
                Colors.transparent,
              ],
      ).createShader(topBridge);
    canvas.drawRect(topBridge, bridgePaint);

    // Dark-mode subtle precision-instrument edge illumination along the lower
    // tube seat & rack base (calm, restrained satin light).
    if (isDark) {
      final Rect instrumentWash =
          Rect.fromLTWH(6.0, size.height - 13.0, size.width - 12.0, 12.5);
      final Paint instrumentWashPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          stops: const <double>[0.0, 0.45, 1.0],
          colors: <Color>[
            const Color(0xFFB8D4F4).withValues(alpha: 0.11),
            const Color(0xFF9AC0EB).withValues(alpha: 0.04),
            Colors.transparent,
          ],
        ).createShader(instrumentWash);
      canvas.drawRect(instrumentWash, instrumentWashPaint);

      final Paint instrumentLine = Paint()
        ..strokeWidth = 0.85
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: <Color>[
            Colors.transparent,
            const Color(0xFFC8E0FA).withValues(alpha: 0.24),
            const Color(0xFFDCEBFF).withValues(alpha: 0.30),
            const Color(0xFFC8E0FA).withValues(alpha: 0.24),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromLTWH(6.0, size.height - 2.0, size.width - 12.0, 2.0),
        );
      canvas.drawLine(
        Offset(8.0, size.height - 1.4),
        Offset(size.width - 8.0, size.height - 1.4),
        instrumentLine,
      );
    }

    // Soft optical bottom glass prism band where tubes seat on the matte deck.
    final Rect bottomPrism =
        Rect.fromLTWH(2.0, size.height - 4.8, size.width - 4.0, 4.8);
    final Paint bottomPrismPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? <Color>[
                Colors.transparent,
                const Color(0xFF9AC0EB).withValues(alpha: 0.15),
                Colors.black.withValues(alpha: 0.42),
              ]
            : <Color>[
                Colors.transparent,
                Colors.white.withValues(alpha: 0.50),
                const Color(0xFF8E97A6).withValues(alpha: 0.32),
              ],
      ).createShader(bottomPrism);
    canvas.drawRect(bottomPrism, bottomPrismPaint);
  }

  static bool _doubleMapEquals(
    Map<String, double> a,
    Map<String, double> b,
  ) {
    if (identical(a, b)) {
      return true;
    }
    if (a.length != b.length) {
      return false;
    }
    for (final MapEntry<String, double> entry in a.entries) {
      final double? other = b[entry.key];
      if (other == null || (other - entry.value).abs() > 0.0005) {
        return false;
      }
    }
    return true;
  }

  @override
  bool shouldRepaint(CapsuleRackPainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.tubes != tubes ||
        oldDelegate.snapshot != snapshot ||
        oldDelegate.horizontalPadding != horizontalPadding ||
        oldDelegate.highlightedCategoryId != highlightedCategoryId ||
        (oldDelegate.ambientTimeSec - ambientTimeSec).abs() > 0.0005 ||
        (oldDelegate.pendulumShakeBoost - pendulumShakeBoost).abs() > 0.0005 ||
        oldDelegate.disableAnimations != disableAnimations ||
        oldDelegate.calmIdleMode != calmIdleMode ||
        (oldDelegate.ambientSheenPhase - ambientSheenPhase).abs() > 0.0005 ||
        !_doubleMapEquals(
          oldDelegate.nozzleFlashByCategoryId,
          nozzleFlashByCategoryId,
        ) ||
        !_doubleMapEquals(
          oldDelegate.escrowShardProgressByCategoryId,
          escrowShardProgressByCategoryId,
        );
  }
}

/// Interactive wrapper around [CapsuleRackPainter] providing per-tube tap,
/// long-press, and dedicated frosted escrow-block tap callbacks plus automatic
/// retention of the last unpaid escrow amount during the multi-stage unseal
/// peel-off animation.
class CapsuleRackView extends StatefulWidget {
  /// Creates a [CapsuleRackView].
  const CapsuleRackView({
    required this.manifest,
    required this.tubes,
    required this.snapshot,
    super.key,
    this.height,
    this.horizontalPadding = 6.0,
    this.highlightedCategoryId,
    this.ambientTimeSec = 0.0,
    this.pendulumShakeBoost = 0.0,
    this.disableAnimations = false,
    this.calmIdleMode = false,
    this.ambientSheenPhase = 0.0,
    this.nozzleFlashByCategoryId = const <String, double>{},
    this.escrowShardProgressByCategoryId = const <String, double>{},
    this.repaintListenable,
    this.snapshotProvider,
    this.ambientSheenProvider,
    this.shakeBoostProvider,
    this.nozzleFlashProvider,
    this.escrowShardProvider,
    this.onTubeTap,
    this.onTubeLongPress,
    this.onEscrowTap,
  });

  /// Active theme pack manifest.
  final ThemeManifest manifest;

  /// Ordered metadata for each category tube.
  final List<CapsuleTubeMetadata> tubes;

  /// Live physics simulation snapshot.
  final CapsuleSimulationSnapshot snapshot;

  /// Explicit rack height; defaults to `manifest.layout.tubeHeight` (`296`).
  final double? height;

  /// Outer horizontal padding matching [RotaryKnobBar].
  final double horizontalPadding;

  /// Optional currently highlighted category tube.
  final String? highlightedCategoryId;

  /// Continuous ambient clock in seconds (`0..12s`) for overspend effects.
  final double ambientTimeSec;

  /// Decaying shake amplification (`0.0..1.0`) for overspend pendulum swing.
  final double pendulumShakeBoost;

  /// Respects `MediaQuery.maybeDisableAnimationsOf(context)` for ambient motion.
  final bool disableAnimations;

  /// When `true`, keeps idle tubes calm: overspend tubes display a quiet static
  /// warning tint and hanging tags only swing briefly after user interaction.
  final bool calmIdleMode;

  /// Optional subtle ambient reflection phase (`0.0..1.0`) drifting the left
  /// tube specular highlight gently.
  final double ambientSheenPhase;

  /// Per-category bottom dispense nozzle illumination intensities (`0.0..1.0`).
  final Map<String, double> nozzleFlashByCategoryId;

  /// Per-category frosted escrow unseal shard burst progress (`0.0..1.0`).
  final Map<String, double> escrowShardProgressByCategoryId;

  /// Optional live listenable & frame providers driving the inner [CustomPaint]
  /// directly at 60–120fps without rebuilding [CapsuleRackView].
  final Listenable? repaintListenable;
  final CapsuleSimulationSnapshot Function()? snapshotProvider;
  final double Function()? ambientSheenProvider;
  final double Function()? shakeBoostProvider;
  final Map<String, double> Function()? nozzleFlashProvider;
  final Map<String, double> Function()? escrowShardProvider;

  /// Invoked with `categoryId` when the user taps an acrylic tube.
  final ValueChanged<String>? onTubeTap;

  /// Invoked with `categoryId` when the user long-presses an acrylic tube.
  final ValueChanged<String>? onTubeLongPress;

  /// Optional dedicated callback invoked with `categoryId` when the user taps
  /// directly on an unpaid frosted fixed-bill escrow block inside a tube.
  final ValueChanged<String>? onEscrowTap;

  @override
  State<CapsuleRackView> createState() => _CapsuleRackViewState();
}

class _CapsuleRackViewState extends State<CapsuleRackView> {
  final Map<String, Money> _lastEscrowByCategory = <String, Money>{};
  late List<CapsuleTubeMetadata> _enrichedTubes;

  void _syncCachedEscrowAmounts() {
    for (final CapsuleTubeMetadata meta in widget.tubes) {
      if (meta.balance.hasUnpaidEscrow) {
        _lastEscrowByCategory[meta.category.id] = meta.balance.unpaidEscrow;
      } else if (meta.escrowDisplayAmount != null &&
          meta.escrowDisplayAmount!.isPositive) {
        _lastEscrowByCategory[meta.category.id] = meta.escrowDisplayAmount!;
      }
    }
    _enrichedTubes = widget.tubes
        .map(
          (CapsuleTubeMetadata meta) => CapsuleTubeMetadata(
            category: meta.category,
            balance: meta.balance,
            escrowLabel: meta.escrowLabel,
            escrowDisplayAmount: meta.escrowDisplayAmount ??
                _lastEscrowByCategory[meta.category.id],
            escrowHeightRatio: meta.escrowHeightRatio,
          ),
        )
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _syncCachedEscrowAmounts();
  }

  @override
  void didUpdateWidget(CapsuleRackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tubes, widget.tubes)) {
      _syncCachedEscrowAmounts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final double resolvedHeight =
        widget.height ?? widget.manifest.layout.tubeHeight;
    final List<CapsuleTubeMetadata> enrichedTubes = _enrichedTubes;

    return SizedBox(
      height: resolvedHeight,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final Size rackSize = Size(
            constraints.maxWidth.isFinite ? constraints.maxWidth : 366.0,
            resolvedHeight,
          );
          final CapsuleRackPainter painter = CapsuleRackPainter(
            manifest: widget.manifest,
            tubes: enrichedTubes,
            snapshot: widget.snapshot,
            horizontalPadding: widget.horizontalPadding,
            highlightedCategoryId: widget.highlightedCategoryId,
            ambientTimeSec: widget.ambientTimeSec,
            pendulumShakeBoost: widget.pendulumShakeBoost,
            disableAnimations: widget.disableAnimations,
            calmIdleMode: widget.calmIdleMode,
            ambientSheenPhase: widget.ambientSheenPhase,
            nozzleFlashByCategoryId: widget.nozzleFlashByCategoryId,
            escrowShardProgressByCategoryId:
                widget.escrowShardProgressByCategoryId,
            repaint: widget.repaintListenable,
            snapshotProvider: widget.snapshotProvider,
            ambientSheenProvider: widget.ambientSheenProvider,
            shakeBoostProvider: widget.shakeBoostProvider,
            nozzleFlashProvider: widget.nozzleFlashProvider,
            escrowShardProvider: widget.escrowShardProvider,
          );

          final List<Widget> escrowHitTargets = <Widget>[];
          if (widget.onEscrowTap != null) {
            for (int i = 0; i < enrichedTubes.length; i++) {
              final CapsuleTubeMetadata meta = enrichedTubes[i];
              if (!meta.balance.hasUnpaidEscrow) {
                continue;
              }
              final EscrowPourVisual? visual =
                  widget.snapshot.escrowVisualForCategory(meta.category.id);
              if (visual != null && visual.unsealProgress >= 0.999) {
                continue;
              }
              final Rect escrowRect = painter.escrowRectForTube(rackSize, i);
              final Rect hitRect = escrowRect.inflate(2.0).intersect(
                    Offset.zero & rackSize,
                  );
              if (hitRect.isEmpty) {
                continue;
              }
              final String label = meta.escrowLabel ?? meta.category.name;
              escrowHitTargets.add(
                Positioned.fromRect(
                  rect: hitRect,
                  child: Semantics(
                    button: true,
                    label:
                        '$label固定封存 ${meta.balance.unpaidEscrow.format()}，点击核销',
                    child: GestureDetector(
                      key: ValueKey<String>('escrow_block_${meta.category.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onEscrowTap!(meta.category.id),
                    ),
                  ),
                ),
              );
            }
          }

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              RepaintBoundary(
                child: CustomPaint(
                  size: rackSize,
                  painter: painter,
                ),
              ),
              // Transparent per-tube hit targets carrying keys and semantics for
              // reliable touch handling and accessibility / widget tests.
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.horizontalPadding,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children:
                      List<Widget>.generate(enrichedTubes.length, (int i) {
                    final CapsuleTubeMetadata meta = enrichedTubes[i];
                    final double gap = widget.manifest.layout.tubeGap;
                    final String semanticState = meta.balance.isOverspent
                        ? '超了 ${meta.balance.overspendAmount.format(withThousandsSeparator: false)}'
                        : meta.balance.hasUnpaidEscrow
                            ? '封存 ${meta.balance.unpaidEscrow.format()}'
                            : '余量 ${meta.balance.remaining.format()}';

                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: i == 0 ? 0.0 : gap / 2.0,
                          right:
                              i == enrichedTubes.length - 1 ? 0.0 : gap / 2.0,
                        ),
                        child: Semantics(
                          button: widget.onTubeTap != null,
                          label: '${meta.category.name}胶囊管，$semanticState',
                          child: GestureDetector(
                            key: ValueKey<String>(
                              'capsule_tube_${meta.category.id}',
                            ),
                            behavior: HitTestBehavior.translucent,
                            onTap: widget.onTubeTap != null
                                ? () => widget.onTubeTap!(meta.category.id)
                                : null,
                            onLongPress: widget.onTubeLongPress != null
                                ? () =>
                                    widget.onTubeLongPress!(meta.category.id)
                                : null,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              // Dedicated frosted escrow-block hit targets mounted above the base
              // tube gesture detectors so tapping the escrow brick fires
              // `onEscrowTap` while taps outside still hit `capsule_tube_*`.
              ...escrowHitTargets,
            ],
          );
        },
      ),
    );
  }
}
