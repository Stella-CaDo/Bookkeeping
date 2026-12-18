import 'dart:ui' show Offset;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';

/// Auto-sleep lifecycle state of the 2D physics simulation.
///
/// The UI ticker runs while [awake] or [settling] and pauses automatically once
/// the simulation enters [sleeping] after all bodies and animations stay idle
/// for `ThemePhysics.sleepDelayMs` (default `500ms`).
enum PhysicsSleepState {
  /// Simulation is actively stepping rigid bodies or animations.
  awake,

  /// All rigid bodies are below the velocity threshold and awaiting the idle
  /// confirmation delay before transitioning to [sleeping].
  settling,

  /// Simulation is paused (`world.stepDt` is skipped) until `wake()` is called.
  sleeping,
}

/// Visual geometry variant of a jelly capsule rendered inside an acrylic tube.
enum CapsuleShapeKind {
  /// Spherical translucent jelly bead / gachapon marble.
  marble,

  /// Elongated rounded jelly pill capsule.
  pill,
}

/// Immutable render state for one jelly capsule inside a category acrylic tube.
///
/// Coordinates [x] and [y] are tube-local logical pixels in
/// `[0..tubeWidth]` × `[0..tubeHeight]`, with `(0, 0)` at the tube's top-left.
class RenderedTubeCapsule {
  /// Creates a [RenderedTubeCapsule].
  const RenderedTubeCapsule({
    required this.id,
    required this.categoryId,
    required this.colorKey,
    required this.x,
    required this.y,
    required this.radius,
    required this.angle,
    required this.opacity,
    required this.shape,
    this.squash = 0.0,
    this.squashAxisAngle = 0.0,
  });

  /// Stable identifier of this physical capsule body.
  final String id;

  /// Category identifier of the acrylic tube owning this capsule.
  final String categoryId;

  /// Semantic jelly-capsule color token resolved via `ThemePalette.capsuleColors`.
  final CapsuleColorKey colorKey;

  /// Tube-local center X coordinate (`0..tubeWidth`).
  final double x;

  /// Tube-local center Y coordinate (`0..tubeHeight`).
  final double y;

  /// Visual collision radius in logical pixels.
  final double radius;

  /// Rotation angle in radians.
  final double angle;

  /// Render opacity in `0.0..1.0`.
  final double opacity;

  /// Visual shape kind ([CapsuleShapeKind.marble] or [CapsuleShapeKind.pill]).
  final CapsuleShapeKind shape;

  /// Soft jelly landing squash factor in `0.0..0.28` (`0.0` = undeformed;
  /// positive values compress along the impact normal and widen perpendicularly).
  final double squash;

  /// Impact tangent axis angle in radians along which [squash] widens the
  /// capsule (`0.0` = horizontal floor impact).
  final double squashAxisAngle;

  /// Returns a copy with selectively updated fields.
  RenderedTubeCapsule copyWith({
    String? id,
    String? categoryId,
    CapsuleColorKey? colorKey,
    double? x,
    double? y,
    double? radius,
    double? angle,
    double? opacity,
    CapsuleShapeKind? shape,
    double? squash,
    double? squashAxisAngle,
  }) {
    return RenderedTubeCapsule(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      colorKey: colorKey ?? this.colorKey,
      x: x ?? this.x,
      y: y ?? this.y,
      radius: radius ?? this.radius,
      angle: angle ?? this.angle,
      opacity: opacity ?? this.opacity,
      shape: shape ?? this.shape,
      squash: squash ?? this.squash,
      squashAxisAngle: squashAxisAngle ?? this.squashAxisAngle,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RenderedTubeCapsule &&
            other.id == id &&
            other.categoryId == categoryId &&
            other.colorKey == colorKey &&
            other.x == x &&
            other.y == y &&
            other.radius == radius &&
            other.angle == angle &&
            other.opacity == opacity &&
            other.shape == shape &&
            other.squash == squash &&
            other.squashAxisAngle == squashAxisAngle);
  }

  @override
  int get hashCode => Object.hash(
        id,
        categoryId,
        colorKey,
        x,
        y,
        radius,
        angle,
        opacity,
        shape,
        squash,
        squashAxisAngle,
      );

  @override
  String toString() =>
      'RenderedTubeCapsule(id: $id, categoryId: $categoryId, '
      'pos: (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}), '
      'shape: ${shape.name})';
}

/// Immutable render state for one rounded pill capsule resting or rolling inside
/// the bottom frosted catch tray.
///
/// Coordinates [x] and [y] are tray-local logical pixels in
/// `[0..trayWidth]` × `[0..trayHeight]`, with `(0, 0)` at the tray's top-left.
class RenderedTrayCapsule {
  /// Creates a [RenderedTrayCapsule].
  const RenderedTrayCapsule({
    required this.id,
    required this.categoryId,
    required this.colorKey,
    required this.amount,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.angle,
    required this.opacity,
    required this.isEscrowDrop,
    this.isTransientDirectCommit = false,
    this.squash = 0.0,
    this.squashAxisAngle = 0.0,
  });

  /// Stable identifier of this tray capsule (also used for tap-to-undo).
  final String id;

  /// Originating budget category identifier.
  final String categoryId;

  /// Semantic jelly-capsule color token.
  final CapsuleColorKey colorKey;

  /// Monetary amount represented by this pending quick-entry capsule
  /// ([Money.zero] for visual-only escrow settlement drops).
  final Money amount;

  /// Tray-local center X coordinate (`0..trayWidth`).
  final double x;

  /// Tray-local center Y coordinate (`0..trayHeight`).
  final double y;

  /// Overall pill capsule width in logical pixels.
  final double width;

  /// Overall pill capsule height in logical pixels.
  final double height;

  /// Rotation angle in radians.
  final double angle;

  /// Render opacity in `0.0..1.0` (fades out smoothly during escrow pool eviction).
  final double opacity;

  /// `true` when spawned as part of a fixed-bill escrow unseal cascade (not undoable).
  final bool isEscrowDrop;

  /// `true` when spawned for a transient exact-entry direct-commit visual drop
  /// that bounces briefly and fades out without affecting staged pending items.
  final bool isTransientDirectCommit;

  /// Soft jelly landing squash factor in `0.0..0.28` (`0.0` = undeformed;
  /// positive values flatten horizontally and compress vertically on impact).
  final double squash;

  /// Impact tangent axis angle in radians along which [squash] widens the
  /// capsule (`0.0` = horizontal floor impact).
  final double squashAxisAngle;

  /// Returns a copy with selectively updated fields.
  RenderedTrayCapsule copyWith({
    String? id,
    String? categoryId,
    CapsuleColorKey? colorKey,
    Money? amount,
    double? x,
    double? y,
    double? width,
    double? height,
    double? angle,
    double? opacity,
    bool? isEscrowDrop,
    bool? isTransientDirectCommit,
    double? squash,
    double? squashAxisAngle,
  }) {
    return RenderedTrayCapsule(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      colorKey: colorKey ?? this.colorKey,
      amount: amount ?? this.amount,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      angle: angle ?? this.angle,
      opacity: opacity ?? this.opacity,
      isEscrowDrop: isEscrowDrop ?? this.isEscrowDrop,
      isTransientDirectCommit:
          isTransientDirectCommit ?? this.isTransientDirectCommit,
      squash: squash ?? this.squash,
      squashAxisAngle: squashAxisAngle ?? this.squashAxisAngle,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RenderedTrayCapsule &&
            other.id == id &&
            other.categoryId == categoryId &&
            other.colorKey == colorKey &&
            other.amount == amount &&
            other.x == x &&
            other.y == y &&
            other.width == width &&
            other.height == height &&
            other.angle == angle &&
            other.opacity == opacity &&
            other.isEscrowDrop == isEscrowDrop &&
            other.isTransientDirectCommit == isTransientDirectCommit &&
            other.squash == squash &&
            other.squashAxisAngle == squashAxisAngle);
  }

  @override
  int get hashCode => Object.hash(
        id,
        categoryId,
        colorKey,
        amount,
        x,
        y,
        width,
        height,
        angle,
        opacity,
        isEscrowDrop,
        isTransientDirectCommit,
        squash,
        squashAxisAngle,
      );

  @override
  String toString() =>
      'RenderedTrayCapsule(id: $id, categoryId: $categoryId, amount: $amount, '
      'pos: (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}), '
      'escrow: $isEscrowDrop, transientDirectCommit: $isTransientDirectCommit)';
}

/// Immutable render state for a capsule flying along a quadratic Bezier arc
/// from the catch tray back into the top of its category tube upon undo.
///
/// All offsets are expressed in the main machine stage container's local space.
class FlyingUndoCapsule {
  /// Creates a [FlyingUndoCapsule].
  const FlyingUndoCapsule({
    required this.id,
    required this.categoryId,
    required this.colorKey,
    required this.startOffset,
    required this.controlOffset,
    required this.endOffset,
    required this.progress,
    required this.rotation,
  });

  /// Identifier of the undone tray capsule.
  final String id;

  /// Target category tube identifier.
  final String categoryId;

  /// Semantic jelly-capsule color token.
  final CapsuleColorKey colorKey;

  /// Starting stage-local position in the catch tray.
  final Offset startOffset;

  /// Quadratic Bezier arc apex control point in stage-local coordinates.
  final Offset controlOffset;

  /// Destination stage-local position at the top opening of the category tube.
  final Offset endOffset;

  /// Normalized flight progress in `0.0..1.0`.
  final double progress;

  /// Current spin angle in radians.
  final double rotation;

  /// Evaluates the current stage-local center along the quadratic Bezier curve.
  Offset get currentOffset {
    final double t = progress.clamp(0.0, 1.0);
    final double inv = 1.0 - t;
    final double dx = inv * inv * startOffset.dx +
        2.0 * inv * t * controlOffset.dx +
        t * t * endOffset.dx;
    final double dy = inv * inv * startOffset.dy +
        2.0 * inv * t * controlOffset.dy +
        t * t * endOffset.dy;
    return Offset(dx, dy);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is FlyingUndoCapsule &&
            other.id == id &&
            other.categoryId == categoryId &&
            other.colorKey == colorKey &&
            other.startOffset == startOffset &&
            other.controlOffset == controlOffset &&
            other.endOffset == endOffset &&
            other.progress == progress &&
            other.rotation == rotation);
  }

  @override
  int get hashCode => Object.hash(
        id,
        categoryId,
        colorKey,
        startOffset,
        controlOffset,
        endOffset,
        progress,
        rotation,
      );

  @override
  String toString() =>
      'FlyingUndoCapsule(id: $id, categoryId: $categoryId, '
      'progress: ${progress.toStringAsFixed(2)})';
}

/// Damped pendulum angle state for an overspent category's hanging warning tag.
class PendulumTagState {
  /// Creates a [PendulumTagState].
  const PendulumTagState({
    required this.categoryId,
    required this.angleRad,
    required this.angularVelocity,
  });

  /// Identifier of the overspent category displaying this hanging tag.
  final String categoryId;

  /// Current swing angle in radians (clamped within `±22°`).
  final double angleRad;

  /// Current angular velocity in radians per second.
  final double angularVelocity;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PendulumTagState &&
            other.categoryId == categoryId &&
            other.angleRad == angleRad &&
            other.angularVelocity == angularVelocity);
  }

  @override
  int get hashCode => Object.hash(categoryId, angleRad, angularVelocity);

  @override
  String toString() =>
      'PendulumTagState(categoryId: $categoryId, '
      'angleRad: ${angleRad.toStringAsFixed(3)})';
}

/// Visual animation state of a category tube's frosted fixed-bill escrow block.
class EscrowPourVisual {
  /// Creates an [EscrowPourVisual].
  const EscrowPourVisual({
    required this.categoryId,
    required this.unsealProgress,
    required this.isSettled,
  });

  /// Category tube owning this fixed-bill escrow block.
  final String categoryId;

  /// Unseal peel/dissolve animation progress in `0.0..1.0`.
  ///
  /// `0.0` indicates sealed/unpaid; animates `0.0 -> 1.0` over `350ms` when
  /// the user settles the fixed bill ("交了").
  final double unsealProgress;

  /// Whether the fixed bill has been settled (or is completing settlement).
  final bool isSettled;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is EscrowPourVisual &&
            other.categoryId == categoryId &&
            other.unsealProgress == unsealProgress &&
            other.isSettled == isSettled);
  }

  @override
  int get hashCode => Object.hash(categoryId, unsealProgress, isSettled);

  @override
  String toString() =>
      'EscrowPourVisual(categoryId: $categoryId, '
      'unsealProgress: ${unsealProgress.toStringAsFixed(2)}, '
      'isSettled: $isSettled)';
}

/// Complete immutable frame snapshot emitted by `CapsulePhysicsWorld` for the
/// 2.5D UI layers (`CapsuleRackPainter`, `FrostedCatchTray`, and
/// `FlyingUndoCapsuleLayer`).
class CapsuleSimulationSnapshot {
  /// Creates a [CapsuleSimulationSnapshot] with unmodifiable collections.
  CapsuleSimulationSnapshot({
    required this.sleepState,
    required Map<String, List<RenderedTubeCapsule>> tubeCapsules,
    required List<RenderedTrayCapsule> trayCapsules,
    required List<FlyingUndoCapsule> flyingUndoCapsules,
    required Map<String, PendulumTagState> pendulums,
    required Map<String, EscrowPourVisual> escrowVisuals,
    required this.trayFlipProgress,
    required this.tiltX,
    required this.activeRigidBodyCount,
    this.trayRecoilProgress = 0.0,
  })  : tubeCapsules = Map<String, List<RenderedTubeCapsule>>.unmodifiable(
          tubeCapsules.map(
            (String key, List<RenderedTubeCapsule> value) =>
                MapEntry<String, List<RenderedTubeCapsule>>(
              key,
              List<RenderedTubeCapsule>.unmodifiable(value),
            ),
          ),
        ),
        trayCapsules = List<RenderedTrayCapsule>.unmodifiable(trayCapsules),
        flyingUndoCapsules =
            List<FlyingUndoCapsule>.unmodifiable(flyingUndoCapsules),
        pendulums = Map<String, PendulumTagState>.unmodifiable(pendulums),
        escrowVisuals =
            Map<String, EscrowPourVisual>.unmodifiable(escrowVisuals);

  /// Creates an empty, sleeping initial snapshot suitable as a `const` default.
  const CapsuleSimulationSnapshot.empty()
      : sleepState = PhysicsSleepState.sleeping,
        tubeCapsules = const <String, List<RenderedTubeCapsule>>{},
        trayCapsules = const <RenderedTrayCapsule>[],
        flyingUndoCapsules = const <FlyingUndoCapsule>[],
        pendulums = const <String, PendulumTagState>{},
        escrowVisuals = const <String, EscrowPourVisual>{},
        trayFlipProgress = 0.0,
        trayRecoilProgress = 0.0,
        tiltX = 0.0,
        activeRigidBodyCount = 0;

  /// Current auto-sleep state of the physics world.
  final PhysicsSleepState sleepState;

  /// Active capsules in each acrylic tube, keyed by `categoryId`.
  final Map<String, List<RenderedTubeCapsule>> tubeCapsules;

  /// Active capsules currently inside the bottom catch tray.
  final List<RenderedTrayCapsule> trayCapsules;

  /// Capsules currently flying back to their tube top after an undo tap.
  final List<FlyingUndoCapsule> flyingUndoCapsules;

  /// Hanging pendulum states for overspent categories, keyed by `categoryId`.
  final Map<String, PendulumTagState> pendulums;

  /// Fixed-bill escrow block visual states, keyed by `categoryId`.
  final Map<String, EscrowPourVisual> escrowVisuals;

  /// Tray commit-flip animation progress in `0.0..1.0` (`0.0` at rest).
  final double trayFlipProgress;

  /// Damped vertical tray landing-recoil animation progress in `0.0..1.0`
  /// (`0.0` at rest; triggers briefly for ~200ms when capsules land in the tray).
  final double trayRecoilProgress;

  /// Current horizontal tilt input in `-1.0..+1.0`.
  final double tiltX;

  /// Total number of dynamic rigid bodies currently active in the Forge2D world.
  final int activeRigidBodyCount;

  /// Convenience flag indicating whether the physics ticker may pause.
  bool get isSleeping => sleepState == PhysicsSleepState.sleeping;

  /// Returns all rendered capsules inside [categoryId]'s tube (empty if absent).
  List<RenderedTubeCapsule> capsulesForTube(String categoryId) =>
      tubeCapsules[categoryId] ?? const <RenderedTubeCapsule>[];

  /// Returns the damped pendulum state for [categoryId], if registered.
  PendulumTagState? pendulumForCategory(String categoryId) =>
      pendulums[categoryId];

  /// Returns the fixed-bill escrow visual state for [categoryId], if registered.
  EscrowPourVisual? escrowVisualForCategory(String categoryId) =>
      escrowVisuals[categoryId];
}
