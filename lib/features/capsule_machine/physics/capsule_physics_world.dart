import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:forge2d/forge2d.dart';

/// Input specification describing one acrylic category tube to seed into
/// [CapsulePhysicsWorld].
class TubePhysicsSpec {
  /// Creates a [TubePhysicsSpec].
  const TubePhysicsSpec({
    required this.categoryId,
    required this.colorKey,
    required this.capsuleCount,
    this.isOverspent = false,
    this.hasUnpaidEscrow = false,
    this.preferPillShape = false,
  });

  /// Category identifier owning this tube.
  final String categoryId;

  /// Semantic jelly-capsule color token.
  final CapsuleColorKey colorKey;

  /// Initial number of physical capsules to stack inside the tube (`0..16`).
  final int capsuleCount;

  /// Whether the category is overspent and should display a hanging pendulum tag.
  final bool isOverspent;

  /// Whether the category holds an unpaid fixed-bill frosted escrow block.
  final bool hasUnpaidEscrow;

  /// Whether single/bottom capsules in this tube prefer elongated pill geometry.
  final bool preferPillShape;
}

/// Real-time 2D rigid-body physics world for the CAPSULE Ledger jelly machine,
/// powered by Forge2D (`PTM = 30.0`).
///
/// Manages:
/// - Isolated per-category acrylic tubes with thick solid `PolygonShape` walls
///   (`0.6m`), zero-overlap staggered seeding, and post-step hard containment
///   clamping so capsules never escape or clip into walls;
/// - A responsive bottom catch tray holding rounded pill capsules that react to
///   gravity and horizontal tilt (`setTilt`);
/// - Rotary knob dispensing, tap hit-testing with `6px` touch tolerance, `380ms`
///   quadratic-Bezier undo flight back to tube top, `420ms` tray commit flip,
///   `350ms` escrow unseal + staggered `45ms` cascade capped strictly at
///   `maxActiveEscrowDropCapsules` (`16`, retaining a lush full pile in the tray
///   and fading/evicting oldest capsules only when exceeding the cap), and
///   damped overspend pendulums;
/// - An automatic `awake -> settling -> sleeping` state machine that halts
///   `world.stepDt` after `sleepDelayMs` (`500ms`) of stillness so the UI ticker
///   can pause completely.
class CapsulePhysicsWorld {
  /// Creates a [CapsulePhysicsWorld] initialized from [manifest] (or explicit
  /// [layout] / [physics] overrides).
  CapsulePhysicsWorld({
    ThemeManifest? manifest,
    ThemeLayout? layout,
    ThemePhysics? physics,
    double? trayWidth,
    int randomSeed = 42,
    this.onCollisionImpact,
  })  : _layout =
            layout ?? manifest?.layout ?? BuiltInThemeManifests.capsuleLight.layout,
        _physics = physics ??
            manifest?.physics ??
            BuiltInThemeManifests.capsuleLight.physics,
        _trayWidth = trayWidth ??
            ((manifest?.referenceCanvas.width ?? 390.0) - 48.0),
        _trayHeight = (layout ??
                manifest?.layout ??
                BuiltInThemeManifests.capsuleLight.layout)
            .trayHeight,
        _random = math.Random(randomSeed) {
    _world = World(Vector2(0.0, _physics.gravityY));
    _world.setContactListener(_CapsuleContactListener(_handleContact));
    _buildTrayWalls();
    _rebuildSnapshot();
  }

  /// Optional callback invoked at most once per [step] when capsules collide
  /// with acrylic walls or one another above the audible impact threshold.
  ///
  /// The argument is a normalized impact intensity in `0.0..1.0`.
  void Function(double intensity)? onCollisionImpact;

  /// Pixels-per-meter conversion constant between Flutter logical pixels and
  /// Forge2D meters.
  static const double ptm = 30.0;

  static const int _trayCategoryBit = 0x8000;
  static const double _maxFixedSubStep = 1.0 / 60.0;
  static const double _maxFrameDt = 0.05;

  /// Solid `0.6m` (`18px`) wall thickness for all tube and tray `PolygonShape`
  /// boundary walls to eliminate tunneling.
  static const double _solidWallThicknessM = 0.6;

  static const double _undoDurationSec = 0.38;
  static const double _trayFlipDurationSec = 0.42;
  static const double _trayRecoilDurationSec = 0.20;
  static const double _trayRecoilCooldownSec = 0.055;
  static const double _escrowUnsealDurationSec = 0.68;
  static const double _escrowEmitterDelaySec = 0.30;
  static const double _escrowDropIntervalSec = 0.045;
  static const double _escrowFadeDurationSec = 0.18;
  static const double _transientHoldDurationSec = 0.55;
  static const double _transientFadeDurationSec = 0.25;

  static const double _trayPillWidth = 34.0;
  static const double _trayPillHeight = 18.0;
  static const double _hitTestTolerancePx = 6.0;

  static const double _squashMax = 0.28;
  static const double _squashSpringOmega = 26.0;
  static const double _squashSpringDamping = 0.58;
  static const double _minSquashImpactSpeed = 1.25;

  static const double _pendulumMaxAngleRad = 22.0 * math.pi / 180.0;
  static const double _pendulumOmega = 7.6;
  static const double _pendulumDamping = 0.46;
  static const double _pendulumAngleEpsilon = 0.012;
  static const double _pendulumVelEpsilon = 0.04;

  static const double _tubeWallInsetPx = 3.5;
  static const double _tubeCapClearancePx = 14.0;
  static const double _tubeFloorPaddingPx = 4.5;
  static const double _trayWallInsetPx = 5.0;
  static const double _trayFloorPaddingPx = 5.0;
  static const double _trayOriginYWorld = 24.0;
  static const double _tubeSpacingWorld = 6.0;
  static const double _minAudibleImpactSpeed = 1.15;
  static const double _maxAudibleImpactSpeed = 7.6;

  late final World _world;
  ThemeLayout _layout;
  ThemePhysics _physics;
  double _trayWidth;
  double _trayHeight;
  final math.Random _random;
  bool _suppressCollisionEvents = false;
  double _pendingStepMaxImpact = 0.0;
  double _pendingTrayRecoilIntensity = 0.0;

  Body? _trayWallBody;
  final Map<String, _TubeChamber> _tubes = <String, _TubeChamber>{};
  final List<_TrayCapsuleBody> _trayCapsules = <_TrayCapsuleBody>[];
  final Map<Body, _TubeCapsuleBody> _tubeBodyLookup =
      <Body, _TubeCapsuleBody>{};
  final Map<Body, _TrayCapsuleBody> _trayBodyLookup =
      <Body, _TrayCapsuleBody>{};
  final List<_ActiveFlyingUndo> _flyingUndos = <_ActiveFlyingUndo>[];
  final Map<String, _MutablePendulum> _pendulums = <String, _MutablePendulum>{};
  final Map<String, _MutableEscrowVisual> _escrowVisuals =
      <String, _MutableEscrowVisual>{};
  final List<_EscrowPourEmitter> _escrowEmitters = <_EscrowPourEmitter>[];

  PhysicsSleepState _sleepState = PhysicsSleepState.sleeping;
  double _idleElapsedSec = 0.0;
  double _physicsAccumulatorSec = 0.0;
  double _tiltX = 0.0;

  bool _isTrayFlipping = false;
  double _trayFlipElapsedSec = 0.0;
  bool _trayFlipCleared = false;

  bool _isTrayRecoiling = false;
  double _trayRecoilElapsedSec = 0.0;
  double _trayRecoilCooldownRemainingSec = 0.0;

  int _nextBodySequence = 0;
  int _physicsStepCount = 0;
  CapsuleSimulationSnapshot _snapshot = const CapsuleSimulationSnapshot.empty();

  /// Latest immutable simulation snapshot for painters and widgets.
  CapsuleSimulationSnapshot get snapshot => _snapshot;

  /// Current auto-sleep lifecycle state.
  PhysicsSleepState get sleepState => _sleepState;

  /// Active logical width of one acrylic tube.
  double get tubeWidth => _layout.tubeWidth;

  /// Active logical height of one acrylic tube.
  double get tubeHeight => _layout.tubeHeight;

  /// Active logical width of the bottom catch tray.
  double get trayWidth => _trayWidth;

  /// Active logical height of the bottom catch tray.
  double get trayHeight => _trayHeight;

  /// Safe tube-capsule reference radius ensuring two side-by-side capsules have
  /// generous horizontal clearance inside the acrylic cavity.
  double get effectiveTubeCapsuleRadius {
    final double innerWidth =
        math.max(24.0, _layout.tubeWidth - _tubeWallInsetPx * 2.0);
    final double maxSafeRadius = (innerWidth * 0.88) / 4.0;
    return math.min(_physics.capsuleRadius, math.min(maxSafeRadius, 10.0));
  }

  /// Overall logical width of an elongated jelly pill capsule inside a tube
  /// (`~24.5px` at default `54px` tube width, aspect ratio `~1.55:1`).
  double get effectiveTubePillWidth => effectiveTubeCapsuleRadius * 2.45;

  /// Overall logical height of an elongated jelly pill capsule inside a tube
  /// (`~15.8px` at default `54px` tube width, aspect ratio `~1.55:1`).
  double get effectiveTubePillHeight => effectiveTubeCapsuleRadius * 1.58;

  /// Total number of `world.stepDt` invocations executed so far (used to verify
  /// zero stepping while sleeping).
  int get physicsStepCount => _physicsStepCount;

  /// Number of active escrow-pour rigid bodies currently in the catch tray.
  int get activeEscrowDropCount {
    int count = 0;
    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (item.isEscrowDrop) {
        count++;
      }
    }
    return count;
  }

  /// Number of physical capsules currently stacked inside [categoryId]'s tube.
  int tubeCapsuleCount(String categoryId) =>
      _tubes[categoryId]?.capsules.length ?? 0;

  /// Updates theme physics parameters (e.g. when toggling light/dark pack)
  /// without destroying active capsules.
  void updateTheme(ThemeManifest manifest) {
    _layout = manifest.layout;
    _physics = manifest.physics;
    _applyGravity();
  }

  /// Rebuilds the bottom catch tray walls when viewport dimensions change.
  void updateTrayDimensions({
    required double trayWidth,
    double? trayHeight,
  }) {
    final double nextWidth = math.max(120.0, trayWidth);
    final double nextHeight = math.max(48.0, trayHeight ?? _trayHeight);
    if ((nextWidth - _trayWidth).abs() < 0.5 &&
        (nextHeight - _trayHeight).abs() < 0.5) {
      return;
    }

    _trayWidth = nextWidth;
    _trayHeight = nextHeight;
    _buildTrayWalls();
    _enforceTrayContainment();

    for (final _TrayCapsuleBody item in _trayCapsules) {
      item.body.setAwake(true);
    }

    wake();
    _rebuildSnapshot();
  }

  /// Resets all tubes, tray bodies, animations, and pendulums to match a
  /// complete [MonthlyBudgetSnapshot] and [MonthlySummary].
  void loadMonthlySnapshot({
    required MonthlyBudgetSnapshot snapshot,
    required MonthlySummary summary,
    BudgetCalculator calculator = const BudgetCalculator(),
    bool preSettle = false,
  }) {
    final Map<String, CategoryBalance> balanceByCategory =
        <String, CategoryBalance>{
      for (final CategoryBalance balance in summary.categoryBalances)
        balance.categoryId: balance,
    };

    final List<TubePhysicsSpec> specs = <TubePhysicsSpec>[];
    for (final BudgetCategory category in snapshot.categories) {
      final CategoryBalance? balance = balanceByCategory[category.id];
      final Money remaining = balance?.remaining ?? category.quota;
      final Money unpaidEscrow = balance?.unpaidEscrow ?? Money.zero;
      final CapsuleMetrics metrics = calculator.calculateCapsuleMetrics(
        quota: category.quota,
        remaining: remaining,
        unpaidEscrow: unpaidEscrow,
        maxVisualCapsules: _physics.maxVisualCapsulesPerTube,
        customQuickStep: category.quickDispenseStep,
      );

      specs.add(
        TubePhysicsSpec(
          categoryId: category.id,
          colorKey: category.colorKey,
          capsuleCount: metrics.visibleCapsuleCount,
          isOverspent: balance?.isOverspent ?? false,
          hasUnpaidEscrow: balance?.hasUnpaidEscrow ?? false,
          preferPillShape: category.id == 'rent' ||
              (metrics.visibleCapsuleCount == 1 &&
                  (balance?.hasUnpaidEscrow ?? false)),
        ),
      );
    }

    configureTubes(specs, preSettle: preSettle);
  }

  /// Replaces all acrylic tubes and clears the catch tray based on [specs].
  void configureTubes(
    List<TubePhysicsSpec> specs, {
    bool preSettle = false,
  }) {
    _clearAllDynamicAndTubeBodies();

    for (int index = 0; index < specs.length; index++) {
      final TubePhysicsSpec spec = specs[index];
      final int categoryBit = 1 << (index % 15);
      final double originXWorld = index * _tubeSpacingWorld;
      final Body wallBody = _createTubeWalls(
        originXWorld: originXWorld,
        categoryBit: categoryBit,
      );

      final _TubeChamber chamber = _TubeChamber(
        categoryId: spec.categoryId,
        colorKey: spec.colorKey,
        originXWorld: originXWorld,
        categoryBit: categoryBit,
        wallBody: wallBody,
        preferPillShape: spec.preferPillShape,
      );
      _tubes[spec.categoryId] = chamber;

      final int clampedCount =
          spec.capsuleCount.clamp(0, _physics.maxVisualCapsulesPerTube);
      _seedTubeCapsules(chamber, clampedCount);

      if (spec.isOverspent) {
        _pendulums[spec.categoryId] = _MutablePendulum(
          categoryId: spec.categoryId,
          angleRad: 0.0,
          angularVelocity: 0.55,
        );
      }

      if (spec.hasUnpaidEscrow) {
        _escrowVisuals[spec.categoryId] = _MutableEscrowVisual(
          categoryId: spec.categoryId,
          unsealProgress: 0.0,
          isSettled: false,
          isAnimating: false,
          elapsedSec: 0.0,
        );
      }
    }

    if (specs.isEmpty) {
      _sleepState = PhysicsSleepState.sleeping;
      _idleElapsedSec = 0.0;
      _rebuildSnapshot();
      return;
    }

    wake();

    if (preSettle) {
      // Advance a fast bounded settle pass so initial & switched month views
      // open calmly stacked without blocking the UI thread.
      final int savedStepCount = _physicsStepCount;
      _suppressCollisionEvents = true;
      try {
        for (int i = 0; i < 34; i++) {
          _stepPendulums(_maxFixedSubStep);
          _world.stepDt(_maxFixedSubStep);
          _enforceContainment();
          _dampRestingStacks();
          if (i >= 10 && _maxDynamicSpeedSq() < 0.03) {
            break;
          }
        }
        // Calm any residual micro-jitter so switched months enter SLEEPING
        // immediately unless an overspend pendulum is still swinging.
        if (_tiltX.abs() <= 0.02) {
          for (final _TubeChamber chamber in _tubes.values) {
            for (final _TubeCapsuleBody item in chamber.capsules) {
              item.body.linearVelocity = Vector2.zero();
              item.body.angularVelocity = 0.0;
              item.body.setAwake(false);
            }
          }
          if (_pendulums.isEmpty && _trayCapsules.isEmpty) {
            _sleepState = PhysicsSleepState.sleeping;
            _idleElapsedSec = 0.0;
          }
        }
      } finally {
        _suppressCollisionEvents = false;
        _pendingStepMaxImpact = 0.0;
        _pendingTrayRecoilIntensity = 0.0;
      }
      _physicsStepCount = savedStepCount;
    }

    _rebuildSnapshot();
  }

  double _maxDynamicSpeedSq() {
    double maxSq = 0.0;
    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody item in chamber.capsules) {
        final double sq = item.body.linearVelocity.length2;
        if (sq > maxSq) {
          maxSq = sq;
        }
      }
    }
    return maxSq;
  }

  /// Updates which categories are currently overspent so their hanging tags
  /// dynamically appear (with a gentle drop-in swing) or disappear.
  void syncOverspentCategories(Set<String> overspentCategoryIds) {
    bool changed = false;
    final List<String> toRemove = <String>[];
    for (final String categoryId in _pendulums.keys) {
      if (!overspentCategoryIds.contains(categoryId)) {
        toRemove.add(categoryId);
      }
    }
    for (final String categoryId in toRemove) {
      _pendulums.remove(categoryId);
      changed = true;
    }

    for (final String categoryId in overspentCategoryIds) {
      if (!_pendulums.containsKey(categoryId)) {
        _pendulums[categoryId] = _MutablePendulum(
          categoryId: categoryId,
          angleRad: 0.0,
          angularVelocity: 2.1,
        );
        changed = true;
      }
    }

    if (changed) {
      wake();
      _rebuildSnapshot();
    }
  }

  /// Updates horizontal tilt input in `-1.0..+1.0`, mapping directly onto
  /// `ThemePhysics.gyroGravityScale` and nudging hanging overspend tags.
  void setTilt(double tiltX) {
    final double clamped = tiltX.clamp(-1.0, 1.0);
    final double delta = clamped - _tiltX;
    if (delta.abs() < 0.002) {
      return;
    }

    _tiltX = clamped;
    _applyGravity();

    for (final _MutablePendulum pendulum in _pendulums.values) {
      pendulum.angularVelocity =
          (pendulum.angularVelocity - delta * 2.8).clamp(-6.0, 6.0);
    }

    wake(wakeBodies: true);
    _rebuildSnapshot();
  }

  /// Applies a lively shake-to-bounce impulse to every capsule inside all
  /// acrylic tubes and the bottom catch tray, plus overspend pendulum tags.
  ///
  /// [intensity] scales the bounce strength (`0.25..1.5`, default `1.0`).
  /// [directionX] biases horizontal scatter in `-1.0..+1.0` matching the
  /// phone's primary lateral shake direction.
  void applyShakeImpulse({
    double intensity = 1.0,
    double directionX = 0.0,
  }) {
    final double strength = intensity.clamp(0.25, 1.5);
    final double dirX = directionX.clamp(-1.0, 1.0);
    final bool hasAnyDynamic = _tubes.values.any(
          (_TubeChamber chamber) => chamber.capsules.isNotEmpty,
        ) ||
        _trayCapsules.isNotEmpty ||
        _pendulums.isNotEmpty;
    if (!hasAnyDynamic) {
      return;
    }

    wake(wakeBodies: true);

    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody item in chamber.capsules) {
        final double upward = -(3.2 + _random.nextDouble() * 4.4) * strength;
        final double lateral =
            (dirX * 3.6 + (_random.nextDouble() - 0.5) * 4.2) * strength;
        final Vector2 current = item.body.linearVelocity;
        item.body.linearVelocity = Vector2(
          (current.x * 0.35 + lateral).clamp(-8.5, 8.5),
          (current.y * 0.25 + upward).clamp(-9.8, 3.5),
        );
        final double spin = (_random.nextDouble() - 0.5) * 9.5 * strength;
        item.body.angularVelocity =
            (item.body.angularVelocity * 0.3 + spin).clamp(-10.0, 10.0);
      }
    }

    for (final _TrayCapsuleBody item in _trayCapsules) {
      final double upward = -(2.4 + _random.nextDouble() * 2.8) * strength;
      final double lateral =
          (dirX * 4.6 + (_random.nextDouble() - 0.5) * 5.0) * strength;
      final Vector2 current = item.body.linearVelocity;
      item.body.linearVelocity = Vector2(
        (current.x * 0.35 + lateral).clamp(-9.5, 9.5),
        (current.y * 0.25 + upward).clamp(-6.2, 3.0),
      );
      final double spin = (_random.nextDouble() - 0.5) * 11.0 * strength;
      item.body.angularVelocity =
          (item.body.angularVelocity * 0.3 + spin).clamp(-12.0, 12.0);
    }

    for (final _MutablePendulum pendulum in _pendulums.values) {
      final double sign =
          dirX.abs() > 0.1 ? -dirX.sign : (_random.nextBool() ? 1.0 : -1.0);
      final double impulse =
          sign * (2.4 + _random.nextDouble() * 1.6) * strength;
      pendulum.angularVelocity =
          (pendulum.angularVelocity + impulse).clamp(-6.0, 6.0);
    }

    _rebuildSnapshot();
  }

  /// Applies an angular velocity impulse to an overspent category's pendulum tag.
  void nudgePendulum(String categoryId, {double impulse = 1.9}) {
    final _MutablePendulum? pendulum = _pendulums[categoryId];
    if (pendulum == null) {
      return;
    }
    pendulum.angularVelocity =
        (pendulum.angularVelocity + impulse).clamp(-6.0, 6.0);
    wake();
    _rebuildSnapshot();
  }

  /// Applies a subtle angular disturbance to all active overspend tags (e.g.
  /// when scrolling the tube rack or bumping the machine).
  void nudgeAllPendulums({double impulse = 1.4}) {
    if (_pendulums.isEmpty) {
      return;
    }
    for (final _MutablePendulum pendulum in _pendulums.values) {
      pendulum.angularVelocity =
          (pendulum.angularVelocity + impulse).clamp(-6.0, 6.0);
    }
    wake();
    _rebuildSnapshot();
  }

  /// Wakes the physics simulation from [PhysicsSleepState.sleeping] or
  /// [PhysicsSleepState.settling].
  void wake({bool wakeBodies = false}) {
    _sleepState = PhysicsSleepState.awake;
    _idleElapsedSec = 0.0;
    if (wakeBodies) {
      for (final _TubeChamber chamber in _tubes.values) {
        for (final _TubeCapsuleBody capsule in chamber.capsules) {
          capsule.body.setAwake(true);
        }
      }
      for (final _TrayCapsuleBody capsule in _trayCapsules) {
        capsule.body.setAwake(true);
      }
    }
  }

  /// Removes 1 capsule from the bottom of [categoryId]'s tube (allowing the
  /// stack above to fall under gravity) and drops 1 rounded pill capsule into
  /// the catch tray at [nozzleXInTray].
  ///
  /// Returns the newly spawned tray capsule's stable `id`.
  String dispenseFromTube({
    required String categoryId,
    required CapsuleColorKey colorKey,
    required Money amount,
    required double nozzleXInTray,
  }) {
    wake();

    bool removedFromTube = false;
    final _TubeChamber? chamber = _tubes[categoryId];
    if (chamber != null && chamber.capsules.isNotEmpty) {
      _removeBottomTubeCapsule(chamber);
      removedFromTube = true;
    } else if (_pendulums.containsKey(categoryId)) {
      nudgePendulum(categoryId, impulse: 1.8);
    }

    final _TrayCapsuleBody spawned = _spawnTrayPill(
      categoryId: categoryId,
      colorKey: colorKey,
      amount: amount,
      nozzleXInTray: nozzleXInTray,
      isEscrowDrop: false,
      removedFromTube: removedFromTube,
    );

    _rebuildSnapshot();
    return spawned.id;
  }

  /// Pops 1 visual capsule out of [categoryId]'s tube (when present) and spawns
  /// a transient direct-commit pill into the catch tray that bounces and rolls
  /// realistically for ~0.55s, then smoothly fades out over ~0.25s and removes
  /// itself — without clearing or disturbing any existing staged pending
  /// capsules in the tray.
  ///
  /// Returns the transient tray capsule's stable `id`.
  String dispenseExactDirectCommit({
    required String categoryId,
    required CapsuleColorKey colorKey,
    required Money amount,
    required double nozzleXInTray,
  }) {
    wake();

    bool removedFromTube = false;
    final _TubeChamber? chamber = _tubes[categoryId];
    if (chamber != null && chamber.capsules.isNotEmpty) {
      _removeBottomTubeCapsule(chamber);
      removedFromTube = true;
    } else if (_pendulums.containsKey(categoryId)) {
      nudgePendulum(categoryId, impulse: 1.8);
    }

    final _TrayCapsuleBody spawned = _spawnTrayPill(
      categoryId: categoryId,
      colorKey: colorKey,
      amount: amount,
      nozzleXInTray: nozzleXInTray,
      isEscrowDrop: false,
      isTransientDirectCommit: true,
      removedFromTube: removedFromTube,
    );

    _rebuildSnapshot();
    return spawned.id;
  }

  /// Immediately removes a single staged pending tray capsule matching
  /// [capsuleId] (e.g. when deleted from the Pending Tray Editor Sheet) and
  /// restores 1 capsule into its originating tube if one had been popped on
  /// dispense.
  ///
  /// Returns `true` if a matching pending capsule was removed.
  bool removePendingTrayCapsuleImmediate(String capsuleId) {
    final int index = _trayCapsules.indexWhere(
      (_TrayCapsuleBody item) =>
          item.id == capsuleId &&
          !item.isEscrowDrop &&
          !item.isTransientDirectCommit,
    );
    if (index < 0) {
      return false;
    }

    wake();

    final _TrayCapsuleBody removed = _trayCapsules.removeAt(index);
    _trayBodyLookup.remove(removed.body);
    _world.destroyBody(removed.body);

    for (final _TrayCapsuleBody remaining in _trayCapsules) {
      remaining.body.setAwake(true);
    }

    if (removed.removedFromTube) {
      final _TubeChamber? chamber = _tubes[removed.categoryId];
      if (chamber != null) {
        _spawnCapsuleAtTubeTop(
          chamber: chamber,
          colorKey: removed.colorKey,
        );
      }
    }

    _rebuildSnapshot();
    return true;
  }

  /// Immediately removes all staged pending capsules from the catch tray while
  /// preserving any escrow drops or transient direct-commit capsules.
  ///
  /// When [restoreToTubes] is `true` (default), restores each removed pending
  /// capsule that had been popped from a tube back into the top of its tube.
  /// Returns the number of pending capsules removed.
  int clearPendingTrayCapsules({bool restoreToTubes = true}) {
    final List<_TrayCapsuleBody> pendingToRemove = <_TrayCapsuleBody>[];
    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (!item.isEscrowDrop && !item.isTransientDirectCommit) {
        pendingToRemove.add(item);
      }
    }
    if (pendingToRemove.isEmpty) {
      return 0;
    }

    wake();

    for (final _TrayCapsuleBody removed in pendingToRemove) {
      _trayCapsules.remove(removed);
      _trayBodyLookup.remove(removed.body);
      _world.destroyBody(removed.body);
      if (restoreToTubes && removed.removedFromTube) {
        final _TubeChamber? chamber = _tubes[removed.categoryId];
        if (chamber != null) {
          _spawnCapsuleAtTubeTop(
            chamber: chamber,
            colorKey: removed.colorKey,
          );
        }
      }
    }

    for (final _TrayCapsuleBody remaining in _trayCapsules) {
      remaining.body.setAwake(true);
    }

    _rebuildSnapshot();
    return pendingToRemove.length;
  }

  /// Performs touch hit-testing against undoable pending capsules inside the
  /// catch tray using a `6px` expanded pill distance tolerance.
  ///
  /// Skips escrow drops, transient direct-commit drops, and fading capsules.
  RenderedTrayCapsule? hitTestTrayCapsule(Offset trayLocalPos) {
    _TrayCapsuleBody? closest;
    double bestDistance = double.infinity;

    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (item.isEscrowDrop ||
          item.isTransientDirectCommit ||
          item.isFadingOut) {
        continue;
      }

      final double centerX = item.body.position.x * ptm;
      final double centerY = (item.body.position.y - _trayOriginYWorld) * ptm;
      final double dx = trayLocalPos.dx - centerX;
      final double dy = trayLocalPos.dy - centerY;

      final double cosA = math.cos(-item.body.angle);
      final double sinA = math.sin(-item.body.angle);
      final double localX = dx * cosA - dy * sinA;
      final double localY = dx * sinA + dy * cosA;

      final double capRadius = item.heightPx * 0.5;
      final double halfStraight =
          math.max(0.0, (item.widthPx - item.heightPx) * 0.5);
      final double clampedX = localX.clamp(-halfStraight, halfStraight);
      final double distToSpine =
          math.sqrt((localX - clampedX) * (localX - clampedX) + localY * localY);

      if (distToSpine <= capRadius + _hitTestTolerancePx &&
          distToSpine < bestDistance) {
        bestDistance = distToSpine;
        closest = item;
      }
    }

    return closest == null ? null : _toRenderedTrayCapsule(closest);
  }

  /// Removes [capsuleId] from the catch tray and launches a `380ms` quadratic
  /// Bezier flight back to [tubeTopInStage]. Upon arrival, restores 1 capsule
  /// into the originating tube if one had been removed on dispense.
  FlyingUndoCapsule? undoTrayCapsule({
    required String capsuleId,
    required Offset startInStage,
    required Offset tubeTopInStage,
  }) {
    final int index = _trayCapsules.indexWhere(
      (_TrayCapsuleBody item) =>
          item.id == capsuleId &&
          !item.isEscrowDrop &&
          !item.isTransientDirectCommit,
    );
    if (index < 0) {
      return null;
    }

    wake();

    final _TrayCapsuleBody removed = _trayCapsules.removeAt(index);
    final double initialAngle = removed.body.angle;
    _trayBodyLookup.remove(removed.body);
    _world.destroyBody(removed.body);

    for (final _TrayCapsuleBody remaining in _trayCapsules) {
      remaining.body.setAwake(true);
    }

    final double horizontalArcBias =
        tubeTopInStage.dx >= startInStage.dx ? -28.0 : 28.0;
    final Offset controlOffset = Offset(
      (startInStage.dx + tubeTopInStage.dx) * 0.5 + horizontalArcBias,
      math.max(12.0, math.min(startInStage.dy, tubeTopInStage.dy) - 36.0),
    );

    final _ActiveFlyingUndo flight = _ActiveFlyingUndo(
      id: removed.id,
      categoryId: removed.categoryId,
      colorKey: removed.colorKey,
      startOffset: startInStage,
      controlOffset: controlOffset,
      endOffset: tubeTopInStage,
      initialAngle: initialAngle,
      restoreToTube: removed.removedFromTube,
    );
    _flyingUndos.add(flight);

    _rebuildSnapshot();
    return flight.toImmutable();
  }

  /// Starts the `420ms` 3D catch-tray flip animation (`trayFlipProgress: 0 -> 1`).
  ///
  /// At `trayFlipProgress >= 0.5`, all rigid bodies in the catch tray are
  /// cleared; when complete, `trayFlipProgress` resets to `0.0`.
  void startTrayCommitFlip() {
    wake();
    _isTrayFlipping = true;
    _trayFlipElapsedSec = 0.0;
    _trayFlipCleared = false;
    _rebuildSnapshot();
  }

  /// Triggers a subtle damped vertical landing recoil (`~200ms`) on the catch
  /// tray. Also invoked automatically when dropped tray capsules strike the
  /// tray floor.
  void triggerTrayRecoil({double intensity = 1.0}) {
    if (intensity <= 0.05) {
      return;
    }
    if (_isTrayRecoiling && _trayRecoilCooldownRemainingSec > 0.0) {
      return;
    }
    wake();
    _isTrayRecoiling = true;
    _trayRecoilElapsedSec = 0.0;
    _trayRecoilCooldownRemainingSec = _trayRecoilCooldownSec;
    _rebuildSnapshot();
  }

  /// Restores committed capsules back into their originating category tubes
  /// upon undo.
  ///
  /// When [simplified] is `false`, total restored count is `1..2`, and both
  /// [launchOriginInStage] and [tubeTopsInStage] are provided, launches smooth
  /// Bezier fly-back arcs into the top of each tube. When [simplified] is
  /// `true` or `3+` capsules are restored at once (or on rapid consecutive
  /// undo), performs a clean direct refill into each tube without spamming a
  /// storm of flying capsules.
  void restoreCapsulesToTubes({
    required Map<String, int> countByCategoryId,
    required Map<String, CapsuleColorKey> colorByCategoryId,
    bool simplified = false,
    Offset? launchOriginInStage,
    Map<String, Offset>? tubeTopsInStage,
  }) {
    int totalToRestore = 0;
    for (final int count in countByCategoryId.values) {
      if (count > 0) {
        totalToRestore += count;
      }
    }
    if (totalToRestore <= 0) {
      return;
    }

    final bool animateArcs = !simplified &&
        totalToRestore <= 2 &&
        launchOriginInStage != null &&
        tubeTopsInStage != null;

    wake();

    int arcIndex = 0;
    for (final MapEntry<String, int> entry in countByCategoryId.entries) {
      final String categoryId = entry.key;
      final int requested = entry.value;
      if (requested <= 0) {
        continue;
      }
      final _TubeChamber? chamber = _tubes[categoryId];
      if (chamber == null) {
        continue;
      }
      final CapsuleColorKey colorKey =
          colorByCategoryId[categoryId] ?? chamber.colorKey;
      final int availableSlots = math.max(
        0,
        _physics.maxVisualCapsulesPerTube - chamber.capsules.length,
      );
      final int clampedCount = math.min(requested, availableSlots);
      if (clampedCount <= 0) {
        continue;
      }

      final Offset? tubeTop =
          animateArcs ? tubeTopsInStage[categoryId] : null;
      if (animateArcs && tubeTop != null) {
        for (int i = 0; i < clampedCount; i++) {
          final double spreadDx = (arcIndex - (totalToRestore - 1) * 0.5) * 26.0;
          final Offset start = Offset(
            launchOriginInStage.dx + spreadDx,
            launchOriginInStage.dy,
          );
          final double horizontalArcBias =
              tubeTop.dx >= start.dx ? -24.0 : 24.0;
          final Offset control = Offset(
            (start.dx + tubeTop.dx) * 0.5 + horizontalArcBias,
            math.max(12.0, math.min(start.dy, tubeTop.dy) - 34.0),
          );
          _flyingUndos.add(
            _ActiveFlyingUndo(
              id: 'undo_refill_${categoryId}_${++_nextBodySequence}',
              categoryId: categoryId,
              colorKey: colorKey,
              startOffset: start,
              controlOffset: control,
              endOffset: tubeTop,
              initialAngle: (_random.nextDouble() - 0.5) * 0.5,
              restoreToTube: true,
            ),
          );
          arcIndex++;
        }
      } else {
        for (int i = 0; i < clampedCount; i++) {
          _spawnCapsuleAtTubeTop(
            chamber: chamber,
            colorKey: colorKey,
            batchIndex: i,
          );
        }
      }
    }

    _rebuildSnapshot();
  }

  /// Unseals a fixed bill's frosted escrow block over `680ms` (multi-stage seal
  /// peel -> frost clearing -> dissolve) and pours [dropCount] capsules into
  /// the catch tray staggered every `45ms` after an initial `300ms` unseal
  /// reveal delay.
  ///
  /// Capsules remain stacked smoothly in the tray so the user sees a full,
  /// lush pile of settled jelly capsules; active escrow rigid bodies are
  /// strictly capped at `ThemePhysics.maxActiveEscrowDropCapsules` (`16`),
  /// smoothly fading and destroying oldest escrow capsules only when incoming
  /// pours exceed the cap.
  void unsealEscrowAndPour({
    required String categoryId,
    required CapsuleColorKey colorKey,
    required int dropCount,
    required double nozzleXInTray,
  }) {
    wake();

    _escrowVisuals[categoryId] = _MutableEscrowVisual(
      categoryId: categoryId,
      unsealProgress: 0.0,
      isSettled: true,
      isAnimating: true,
      elapsedSec: 0.0,
    );

    if (dropCount > 0) {
      _escrowEmitters.add(
        _EscrowPourEmitter(
          categoryId: categoryId,
          colorKey: colorKey,
          nozzleXInTray: nozzleXInTray,
          remainingToEmit: dropCount,
          cooldownSec: _escrowEmitterDelaySec,
          emittedCount: 0,
        ),
      );
    }

    _rebuildSnapshot();
  }

  /// Advances the physics simulation and animations by [dt] seconds.
  ///
  /// Uses a strict fixed-timestep accumulator (`1/60s`) for Forge2D so
  /// variable browser `requestAnimationFrame` remainders (e.g. `0.08ms`) never
  /// feed tiny `subDt` values into Box2D's `1/dt` Baumgarte position solver.
  ///
  /// Returns immediately without stepping Forge2D when [sleepState] is
  /// [PhysicsSleepState.sleeping].
  CapsuleSimulationSnapshot step(double dt) {
    if (_sleepState == PhysicsSleepState.sleeping || dt <= 0.0) {
      return _snapshot;
    }

    final double clampedDt = math.min(dt, _maxFrameDt);

    // Smoothly step visual animations at native display cadence (60Hz / 120Hz).
    _stepEscrowUnsealVisuals(clampedDt);
    _stepEscrowEmitters(clampedDt);
    _stepEscrowFadeOuts(clampedDt);
    _stepTransientDirectCommits(clampedDt);
    _stepFlyingUndos(clampedDt);
    _stepTrayCommitFlip(clampedDt);
    _stepTrayRecoil(clampedDt);
    _stepSquashDeformations(clampedDt);

    // Accumulate and step Forge2D + pendulum strictly at exact fixed 1/60s dt.
    _physicsAccumulatorSec += clampedDt;
    int subSteps = 0;
    const int maxSubStepsPerFrame = 4;
    while (_physicsAccumulatorSec >= _maxFixedSubStep - 1e-9 &&
        subSteps < maxSubStepsPerFrame) {
      _physicsAccumulatorSec =
          math.max(0.0, _physicsAccumulatorSec - _maxFixedSubStep);
      _stepPendulums(_maxFixedSubStep);
      _world.stepDt(_maxFixedSubStep);
      _processPostStepTrayBounces();
      _enforceContainment();
      _dampRestingStacks();
      _physicsStepCount++;
      subSteps++;
    }

    if (_pendingTrayRecoilIntensity > 0.0) {
      final double recoilIntensity = _pendingTrayRecoilIntensity;
      _pendingTrayRecoilIntensity = 0.0;
      triggerTrayRecoil(intensity: recoilIntensity);
    }

    _updateSleepState(clampedDt);
    _rebuildSnapshot();
    _flushCollisionImpact();
    return _snapshot;
  }

  void _handleContact(
    Body bodyA,
    Body bodyB,
    double relativeSpeed,
    double dvx,
    double dvy,
  ) {
    if (_suppressCollisionEvents) {
      return;
    }

    if (relativeSpeed >= _minAudibleImpactSpeed) {
      final double normalized = ((relativeSpeed - _minAudibleImpactSpeed) /
              (_maxAudibleImpactSpeed - _minAudibleImpactSpeed))
          .clamp(0.08, 1.0);
      if (normalized > _pendingStepMaxImpact) {
        _pendingStepMaxImpact = normalized;
      }
    }

    final _TubeCapsuleBody? tubeA = _tubeBodyLookup[bodyA];
    final _TubeCapsuleBody? tubeB = _tubeBodyLookup[bodyB];
    final _TrayCapsuleBody? trayA = _trayBodyLookup[bodyA];
    final _TrayCapsuleBody? trayB = _trayBodyLookup[bodyB];

    final bool involvesStatic = bodyA.bodyType == BodyType.static ||
        bodyB.bodyType == BodyType.static;
    final double impactAxisAngle;
    if (involvesStatic) {
      impactAxisAngle =
          dvy.abs() >= dvx.abs() * 0.85 ? 0.0 : math.pi * 0.5;
    } else {
      impactAxisAngle = math.atan2(dvx, dvy);
    }

    if (relativeSpeed >= _minSquashImpactSpeed) {
      final double squashAmp =
          ((relativeSpeed - _minSquashImpactSpeed) / 6.8).clamp(0.0, 1.0) *
              0.24;
      if (tubeA != null) {
        _applySquashImpulseTube(tubeA, squashAmp, impactAxisAngle);
      }
      if (tubeB != null) {
        _applySquashImpulseTube(tubeB, squashAmp, impactAxisAngle);
      }
      if (trayA != null) {
        _applySquashImpulseTray(trayA, squashAmp, impactAxisAngle);
      }
      if (trayB != null) {
        _applySquashImpulseTray(trayB, squashAmp, impactAxisAngle);
      }
    }

    // Detect tray capsule landing on the bottom catch tray floor for
    // rapid 2nd-bounce attenuation and gentle tray recoil.
    if (bodyA == _trayWallBody && trayB != null) {
      _recordTrayWallContact(trayB, relativeSpeed, dvx, dvy);
    } else if (bodyB == _trayWallBody && trayA != null) {
      _recordTrayWallContact(trayA, relativeSpeed, dvx, dvy);
    }
  }

  void _applySquashImpulseTube(
    _TubeCapsuleBody item,
    double amplitude,
    double axisAngle,
  ) {
    final double clamped = amplitude.clamp(0.0, _squashMax);
    if (clamped > item.squash) {
      item.squash = clamped;
      item.squashAxisAngle = axisAngle;
    }
    item.squashVelocity = math.max(item.squashVelocity, clamped * 3.8);
  }

  void _applySquashImpulseTray(
    _TrayCapsuleBody item,
    double amplitude,
    double axisAngle,
  ) {
    // Heavier denominations compress slightly deeper with softer recovery feel.
    final double weightScale = (0.90 + item.weightFactor * 0.18).clamp(0.88, 1.12);
    final double clamped = (amplitude * weightScale).clamp(0.0, _squashMax);
    if (clamped > item.squash) {
      item.squash = clamped;
      item.squashAxisAngle = axisAngle;
    }
    item.squashVelocity = math.max(item.squashVelocity, clamped * 4.2);
  }

  void _recordTrayWallContact(
    _TrayCapsuleBody item,
    double relativeSpeed,
    double dvx,
    double dvy,
  ) {
    // Only treat predominantly vertical impacts near the lower half of the tray
    // as floor landings (not glancing side-wall brushes).
    final double localY = (item.body.position.y - _trayOriginYWorld) * ptm;
    final bool nearFloor = localY > _trayHeight * 0.36;
    if (!nearFloor || dvy.abs() < 0.75 || dvy.abs() < dvx.abs() * 0.65) {
      return;
    }
    if (item.floorBounceCooldownSec > 0.0) {
      return;
    }

    item.floorBounceCount++;
    item.floorBounceCooldownSec = 0.075;
    item.pendingBounceAttenuation = true;

    if (item.floorBounceCount == 1 && relativeSpeed >= 1.35) {
      final double recoil =
          ((relativeSpeed - 1.2) / 5.5).clamp(0.35, 1.0) *
              (0.85 + item.weightFactor * 0.25);
      if (recoil > _pendingTrayRecoilIntensity) {
        _pendingTrayRecoilIntensity = recoil;
      }
    }
  }

  void _processPostStepTrayBounces() {
    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (!item.pendingBounceAttenuation) {
        continue;
      }
      item.pendingBounceAttenuation = false;

      // After the lively first floor bounce, drop fixture restitution so the
      // second bounce is rapidly attenuated and rolls cleanly to rest.
      for (final Fixture fixture in item.body.fixtures) {
        fixture.restitution = item.settledRestitution;
      }

      if (item.floorBounceCount >= 2) {
        final Vector2 v = item.body.linearVelocity;
        if (v.y < -0.22) {
          item.body.linearVelocity = Vector2(v.x * 0.92, v.y * 0.45);
        }
      }
    }
  }

  void _flushCollisionImpact() {
    if (_pendingStepMaxImpact <= 0.0) {
      return;
    }
    final double peak = _pendingStepMaxImpact;
    _pendingStepMaxImpact = 0.0;
    onCollisionImpact?.call(peak);
  }

  void _applyGravity() {
    final double absTilt = _tiltX.abs();
    _world.gravity = Vector2(
      _tiltX * _physics.gyroGravityScale * 1.45,
      _physics.gravityY * (1.0 - 0.14 * absTilt),
    );
  }

  void _buildTrayWalls() {
    if (_trayWallBody != null) {
      _world.destroyBody(_trayWallBody!);
      _trayWallBody = null;
    }

    final BodyDef wallDef = BodyDef(
      position: Vector2(0.0, _trayOriginYWorld),
    );
    final Body wallBody = _world.createBody(wallDef);

    final Filter trayFilter = Filter()
      ..categoryBits = _trayCategoryBit
      ..maskBits = _trayCategoryBit;

    const double halfThick = _solidWallThicknessM * 0.5;
    final double widthM = _trayWidth / ptm;
    final double heightM = _trayHeight / ptm;
    const double insetM = _trayWallInsetPx / ptm;
    final double floorY = (_trayHeight - _trayFloorPaddingPx) / ptm;
    const double guardTopM = -180.0 / ptm;
    final double sideHalfHeight = (heightM + _solidWallThicknessM - guardTopM) * 0.5;
    final double sideCenterY = (heightM + _solidWallThicknessM + guardTopM) * 0.5;

    // Solid thick bottom floor extending beyond both side walls (glossy low-
    // friction PMMA acrylic so pills glide & roll responsively under tilt).
    final PolygonShape floorShape = PolygonShape()
      ..setAsBox(
        widthM * 0.5 + _solidWallThicknessM,
        halfThick,
        Vector2(widthM * 0.5, floorY + halfThick),
        0.0,
      );
    wallBody.createFixture(
      FixtureDef(
        floorShape,
        friction: 0.08,
        restitution: 0.14,
        density: 0.0,
        filter: trayFilter,
      ),
    );

    // Solid thick left wall (extended above tray mouth to guide falling drops).
    final PolygonShape leftShape = PolygonShape()
      ..setAsBox(
        halfThick,
        sideHalfHeight,
        Vector2(insetM - halfThick, sideCenterY),
        0.0,
      );
    wallBody.createFixture(
      FixtureDef(
        leftShape,
        friction: 0.28,
        restitution: 0.14,
        density: 0.0,
        filter: trayFilter,
      ),
    );

    // Solid thick right wall.
    final PolygonShape rightShape = PolygonShape()
      ..setAsBox(
        halfThick,
        sideHalfHeight,
        Vector2(widthM - insetM + halfThick, sideCenterY),
        0.0,
      );
    wallBody.createFixture(
      FixtureDef(
        rightShape,
        friction: 0.28,
        restitution: 0.14,
        density: 0.0,
        filter: trayFilter,
      ),
    );

    _trayWallBody = wallBody;
  }

  Body _createTubeWalls({
    required double originXWorld,
    required int categoryBit,
  }) {
    final BodyDef wallDef = BodyDef(
      position: Vector2(originXWorld, 0.0),
    );
    final Body wallBody = _world.createBody(wallDef);

    final Filter tubeFilter = Filter()
      ..categoryBits = categoryBit
      ..maskBits = categoryBit;

    const double halfThick = _solidWallThicknessM * 0.5;
    final double widthM = _layout.tubeWidth / ptm;
    final double heightM = _layout.tubeHeight / ptm;
    const double insetM = _tubeWallInsetPx / ptm;
    final double floorY = (_layout.tubeHeight - _tubeFloorPaddingPx) / ptm;
    const double sideTopM = -120.0 / ptm;
    final double sideHalfHeight = (heightM + _solidWallThicknessM - sideTopM) * 0.5;
    final double sideCenterY = (heightM + _solidWallThicknessM + sideTopM) * 0.5;

    // Solid thick bottom wall overlapping past both side walls.
    final PolygonShape bottomShape = PolygonShape()
      ..setAsBox(
        widthM * 0.5 + _solidWallThicknessM,
        halfThick,
        Vector2(widthM * 0.5, floorY + halfThick),
        0.0,
      );
    wallBody.createFixture(
      FixtureDef(
        bottomShape,
        friction: 0.42,
        restitution: 0.10,
        density: 0.0,
        filter: tubeFilter,
      ),
    );

    // Solid thick left wall (`0.6m`).
    final PolygonShape leftShape = PolygonShape()
      ..setAsBox(
        halfThick,
        sideHalfHeight,
        Vector2(insetM - halfThick, sideCenterY),
        0.0,
      );
    wallBody.createFixture(
      FixtureDef(
        leftShape,
        friction: 0.30,
        restitution: 0.10,
        density: 0.0,
        filter: tubeFilter,
      ),
    );

    // Solid thick right wall (`0.6m`).
    final PolygonShape rightShape = PolygonShape()
      ..setAsBox(
        halfThick,
        sideHalfHeight,
        Vector2(widthM - insetM + halfThick, sideCenterY),
        0.0,
      );
    wallBody.createFixture(
      FixtureDef(
        rightShape,
        friction: 0.30,
        restitution: 0.10,
        density: 0.0,
        filter: tubeFilter,
      ),
    );

    return wallBody;
  }

  void _dampRestingStacks() {
    // Classic Box2D stack micro-jitter stabilizer: when no horizontal tilt is
    // active, gently bleed sub-pixel solver jitter (< 0.28 m/s) in tall stacks
    // so capsules settle like weighted frosted resin and enter SLEEPING fast.
    if (_tiltX.abs() > 0.02) {
      return;
    }
    const double calmThreshold = 0.36;
    const double microThreshold = 0.14;
    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody item in chamber.capsules) {
        final Vector2 v = item.body.linearVelocity;
        final double len2 = v.length2;
        if (len2 < microThreshold * microThreshold) {
          item.body.linearVelocity = Vector2(v.x * 0.55, v.y * 0.55);
          item.body.angularVelocity = item.body.angularVelocity * 0.55;
        } else if (len2 < calmThreshold * calmThreshold) {
          item.body.linearVelocity = Vector2(v.x * 0.78, v.y * 0.78);
          item.body.angularVelocity = item.body.angularVelocity * 0.75;
        }
      }
    }
    for (final _TrayCapsuleBody item in _trayCapsules) {
      final Vector2 v = item.body.linearVelocity;
      final double len2 = v.length2;
      if (len2 < microThreshold * microThreshold) {
        item.body.linearVelocity = Vector2(v.x * 0.55, v.y * 0.55);
        item.body.angularVelocity = item.body.angularVelocity * 0.55;
      } else if (len2 < calmThreshold * calmThreshold) {
        item.body.linearVelocity = Vector2(v.x * 0.84, v.y * 0.84);
        item.body.angularVelocity = item.body.angularVelocity * 0.80;
      }
    }
  }

  void _enforceContainment() {
    _enforceTubeContainment();
    _enforceTrayContainment();
  }

  void _enforceTubeContainment() {
    // Allow normal Forge2D contact compression against the solid 0.6m walls
    // without calling setTransform() (which would inject upward penetration
    // impulses into stacked capsules). Only intervene if a body drifts well
    // past the solid wall plane.
    const double emergencySlopPx = 5.0;

    final double pillW = effectiveTubePillWidth;
    final double pillH = effectiveTubePillHeight;
    final double capR = pillH * 0.5;
    final double halfStraight = math.max(0.0, (pillW - pillH) * 0.5);

    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody item in chamber.capsules) {
        final double halfX;
        final double halfY;
        if (item.shape == CapsuleShapeKind.pill) {
          final double cosA = math.cos(item.body.angle).abs();
          final double sinA = math.sin(item.body.angle).abs();
          halfX = halfStraight * cosA + capR;
          halfY = halfStraight * sinA + capR;
        } else {
          halfX = item.radiusPx;
          halfY = item.radiusPx;
        }

        final double minX = _tubeWallInsetPx + halfX;
        final double maxX =
            math.max(minX, _layout.tubeWidth - _tubeWallInsetPx - halfX);
        final double minY = _tubeCapClearancePx + halfY;
        final double maxY =
            math.max(minY, _layout.tubeHeight - _tubeFloorPaddingPx - halfY);

        final double localX = (item.body.position.x - chamber.originXWorld) * ptm;
        final double localY = item.body.position.y * ptm;

        final bool escapedX =
            localX < minX - emergencySlopPx || localX > maxX + emergencySlopPx;
        final bool escapedY =
            localY < minY - emergencySlopPx || localY > maxY + emergencySlopPx;

        if (escapedX || escapedY) {
          final double clampedX = localX.clamp(minX, maxX);
          final double clampedY = localY.clamp(minY, maxY);
          item.body.setTransform(
            Vector2(chamber.originXWorld + clampedX / ptm, clampedY / ptm),
            item.body.angle,
          );
          final double vx = escapedX ? 0.0 : item.body.linearVelocity.x * 0.5;
          final double vy = escapedY ? 0.0 : item.body.linearVelocity.y * 0.5;
          item.body.linearVelocity = Vector2(vx, vy);
          item.body.angularVelocity = item.body.angularVelocity * 0.3;
        }
      }
    }
  }

  void _enforceTrayContainment() {
    const double emergencySlopPx = 6.0;

    for (final _TrayCapsuleBody item in _trayCapsules) {
      final double capR = item.heightPx * 0.5;
      final double halfStraight =
          math.max(0.0, (item.widthPx - item.heightPx) * 0.5);
      final double cosA = math.cos(item.body.angle).abs();
      final double sinA = math.sin(item.body.angle).abs();
      final double halfX = halfStraight * cosA + capR;
      final double halfY = halfStraight * sinA + capR;

      final double minX = _trayWallInsetPx + halfX;
      final double maxX =
          math.max(minX, _trayWidth - _trayWallInsetPx - halfX);
      const double minY = -48.0;
      final double maxY =
          math.max(0.0, _trayHeight - _trayFloorPaddingPx - halfY);

      final double localX = item.body.position.x * ptm;
      final double localY = (item.body.position.y - _trayOriginYWorld) * ptm;

      final bool escapedX =
          localX < minX - emergencySlopPx || localX > maxX + emergencySlopPx;
      final bool escapedY =
          localY < minY - emergencySlopPx || localY > maxY + emergencySlopPx;

      if (escapedX || escapedY) {
        final double clampedX = localX.clamp(minX, maxX);
        final double clampedY = localY.clamp(minY, maxY);
        item.body.setTransform(
          Vector2(clampedX / ptm, _trayOriginYWorld + clampedY / ptm),
          item.body.angle,
        );
        final double vx = escapedX ? 0.0 : item.body.linearVelocity.x * 0.5;
        final double vy = escapedY ? 0.0 : item.body.linearVelocity.y * 0.5;
        item.body.linearVelocity = Vector2(vx, vy);
        item.body.angularVelocity = item.body.angularVelocity * 0.3;
      }
    }
  }

  void _seedTubeCapsules(_TubeChamber chamber, int count) {
    if (count <= 0) {
      return;
    }

    final double pillW = effectiveTubePillWidth;
    final double pillH = effectiveTubePillHeight;
    final double capR = pillH * 0.5;
    final double halfStraight = math.max(0.0, (pillW - pillH) * 0.5);
    final double floorPx = _layout.tubeHeight - _tubeFloorPaddingPx;

    if (count == 1) {
      final double jitterX = (_random.nextDouble() - 0.5) * 4.5;
      final double tiltDeg = 12.0 + _random.nextDouble() * 12.0;
      final double angle =
          (_random.nextBool() ? 1.0 : -1.0) * tiltDeg * math.pi / 180.0;
      final double halfY = halfStraight * math.sin(angle).abs() + capR;
      _createTubeCapsuleBody(
        chamber: chamber,
        colorKey: chamber.colorKey,
        localX: _layout.tubeWidth * 0.5 + jitterX,
        localY: floorPx - halfY - 1.5,
        shape: CapsuleShapeKind.pill,
        initialAngle: angle,
      );
      return;
    }

    // Zero-overlap organic tilted 2-column staggered pill seeding at natural
    // resting contact pitch so stacks settle in just a few solver steps.
    final double rowPitchPx = pillH * 1.18;
    final double oddStaggerY = pillH * 0.59;
    final double minAllowedY = _tubeCapClearancePx + pillW * 0.5 + 1.0;

    for (int i = 0; i < count; i++) {
      final int row = i ~/ 2;
      final bool isRight = i.isOdd;

      // Alternate tilt directions with deterministic organic jitter (±16°..±36°).
      final double baseTiltDeg = 20.0 + _random.nextDouble() * 16.0;
      final double tiltSign =
          ((isRight ? -1.0 : 1.0) * (row.isEven ? 1.0 : -0.85)).sign;
      final double angle = tiltSign * baseTiltDeg * math.pi / 180.0;

      final double halfX = halfStraight * math.cos(angle).abs() + capR;
      final double halfY = halfStraight * math.sin(angle).abs() + capR;

      final double leftBaseX = _tubeWallInsetPx + halfX + 0.45;
      final double rightBaseX =
          _layout.tubeWidth - _tubeWallInsetPx - halfX - 0.45;
      final double inwardJitter = _random.nextDouble() * 0.95;
      final double localX = isRight
          ? rightBaseX - inwardJitter
          : leftBaseX + inwardJitter;
      final double clampedX = localX.clamp(
        _tubeWallInsetPx + halfX + 0.35,
        _layout.tubeWidth - _tubeWallInsetPx - halfX - 0.35,
      );

      final double staggerY = isRight ? oddStaggerY : 0.0;
      final double localY = math.max(
        minAllowedY,
        floorPx - halfY - 1.4 - row * rowPitchPx - staggerY,
      );

      _createTubeCapsuleBody(
        chamber: chamber,
        colorKey: chamber.colorKey,
        localX: clampedX,
        localY: localY,
        shape: CapsuleShapeKind.pill,
        initialAngle: angle,
      );
    }
  }

  _TubeCapsuleBody _createTubeCapsuleBody({
    required _TubeChamber chamber,
    required CapsuleColorKey colorKey,
    required double localX,
    required double localY,
    required CapsuleShapeKind shape,
    double? initialAngle,
    Vector2? initialVelocity,
  }) {
    final String id = 'tube_${chamber.categoryId}_${++_nextBodySequence}';
    final double radiusPx = effectiveTubeCapsuleRadius;
    final double defaultAngle = shape == CapsuleShapeKind.pill
        ? ((_random.nextBool() ? 1.0 : -1.0) *
            (14.0 + _random.nextDouble() * 20.0) *
            math.pi /
            180.0)
        : (_random.nextDouble() - 0.5) * 0.6;
    final BodyDef bodyDef = BodyDef(
      type: BodyType.dynamic,
      position: Vector2(
        chamber.originXWorld + localX / ptm,
        localY / ptm,
      ),
      angle: initialAngle ?? defaultAngle,
      linearVelocity: initialVelocity ?? Vector2.zero(),
      linearDamping: 0.85,
      angularDamping: 0.98,
    );

    final Body body = _world.createBody(bodyDef);
    final Filter filter = Filter()
      ..categoryBits = chamber.categoryBit
      ..maskBits = chamber.categoryBit;

    if (shape == CapsuleShapeKind.pill) {
      _attachPillFixtures(
        body: body,
        widthPx: effectiveTubePillWidth,
        heightPx: effectiveTubePillHeight,
        filter: filter,
        densityOverride: 1.12,
        restitutionOverride: 0.14,
      );
    } else {
      final CircleShape circle = CircleShape(radius: radiusPx / ptm);
      body.createFixture(
        FixtureDef(
          circle,
          density: 1.15,
          friction: _physics.capsuleFriction,
          restitution: 0.12,
          filter: filter,
        ),
      );
    }

    final _TubeCapsuleBody capsule = _TubeCapsuleBody(
      id: id,
      categoryId: chamber.categoryId,
      colorKey: colorKey,
      body: body,
      radiusPx: radiusPx,
      shape: shape,
    );
    chamber.capsules.add(capsule);
    _tubeBodyLookup[body] = capsule;
    return capsule;
  }

  void _spawnCapsuleAtTubeTop({
    required _TubeChamber chamber,
    required CapsuleColorKey colorKey,
    int batchIndex = 0,
  }) {
    if (chamber.capsules.length >= _physics.maxVisualCapsulesPerTube) {
      return;
    }
    final double pillW = effectiveTubePillWidth;
    final double pillH = effectiveTubePillHeight;
    final double capR = pillH * 0.5;
    final double halfStraight = math.max(0.0, (pillW - pillH) * 0.5);

    final double tiltDeg = 16.0 + _random.nextDouble() * 18.0;
    final double tiltSign =
        batchIndex.isEven ? (_random.nextBool() ? 1.0 : -1.0) : -1.0;
    final double angle = tiltSign * tiltDeg * math.pi / 180.0;
    final double halfX = halfStraight * math.cos(angle).abs() + capR;
    final double halfY = halfStraight * math.sin(angle).abs() + capR;

    final double batchLateral = batchIndex == 0
        ? (_random.nextDouble() - 0.5) * 10.0
        : (batchIndex.isEven ? -8.5 : 8.5) + (_random.nextDouble() - 0.5) * 3.0;
    final double spawnX = (_layout.tubeWidth * 0.5 + batchLateral).clamp(
      _tubeWallInsetPx + halfX + 0.6,
      _layout.tubeWidth - _tubeWallInsetPx - halfX - 0.6,
    );
    final double spawnY =
        _tubeCapClearancePx + halfY + 2.0 + (batchIndex % 3) * 3.5;

    _createTubeCapsuleBody(
      chamber: chamber,
      colorKey: colorKey,
      localX: spawnX,
      localY: spawnY,
      shape: CapsuleShapeKind.pill,
      initialAngle: angle,
      initialVelocity: Vector2(0.0, 2.2),
    );
  }

  void _removeBottomTubeCapsule(_TubeChamber chamber) {
    if (chamber.capsules.isEmpty) {
      return;
    }

    int bottomIndex = 0;
    double maxY = chamber.capsules.first.body.position.y;
    for (int i = 1; i < chamber.capsules.length; i++) {
      final double y = chamber.capsules[i].body.position.y;
      if (y > maxY) {
        maxY = y;
        bottomIndex = i;
      }
    }

    final _TubeCapsuleBody removed = chamber.capsules.removeAt(bottomIndex);
    _tubeBodyLookup.remove(removed.body);
    _world.destroyBody(removed.body);

    // Wake every remaining capsule in this tube so the stack drops naturally.
    for (final _TubeCapsuleBody item in chamber.capsules) {
      item.body.setAwake(true);
    }
  }

  _TrayCapsuleBody _spawnTrayPill({
    required String categoryId,
    required CapsuleColorKey colorKey,
    required Money amount,
    required double nozzleXInTray,
    required bool isEscrowDrop,
    required bool removedFromTube,
    bool isTransientDirectCommit = false,
    double extraHorizontalOffset = 0.0,
    double initialVx = 0.0,
  }) {
    final String id = isEscrowDrop
        ? 'escrow_${categoryId}_${++_nextBodySequence}'
        : isTransientDirectCommit
            ? 'direct_${categoryId}_${++_nextBodySequence}'
            : 'tray_${categoryId}_${++_nextBodySequence}';

    const double minX = _trayWallInsetPx + _trayPillWidth * 0.5 + 2.0;
    final double maxX = math.max(
      minX,
      _trayWidth - _trayWallInsetPx - _trayPillWidth * 0.5 - 2.0,
    );
    final double jitterX = (_random.nextDouble() - 0.5) * 8.0;
    final double spawnX =
        (nozzleXInTray + extraHorizontalOffset + jitterX).clamp(minX, maxX);
    final double spawnY = isEscrowDrop ? -6.0 : -8.0;

    // Subtle denomination weight feel: small <= ¥10 feels light (density 0.86,
    // lively first bounce 0.46), large >= ¥100 feels weightier (density 1.28,
    // more damped landing 0.39), while visual pill size stays uniform.
    final double weightFactor = amount.isPositive
        ? ((amount.minorUnits - 1000) / 9000.0).clamp(0.0, 1.0)
        : 0.35;
    final double density =
        amount.isPositive ? (0.86 + weightFactor * 0.42) : 1.05;
    final double firstBounceRestitution =
        isEscrowDrop ? 0.32 : (0.46 - weightFactor * 0.07);
    final double settledRestitution =
        isEscrowDrop ? 0.08 : (0.12 - weightFactor * 0.04);
    final double linearDamping =
        isEscrowDrop ? 0.62 : (0.48 + weightFactor * 0.14);

    final BodyDef bodyDef = BodyDef(
      type: BodyType.dynamic,
      position: Vector2(
        spawnX / ptm,
        _trayOriginYWorld + spawnY / ptm,
      ),
      angle: (_random.nextDouble() - 0.5) * 0.35,
      linearVelocity: Vector2(
        initialVx + (_random.nextDouble() - 0.5) * 0.6,
        isEscrowDrop ? 3.2 : 3.4,
      ),
      angularVelocity: (_random.nextDouble() - 0.5) * 1.4,
      linearDamping: linearDamping,
      angularDamping: 0.75,
    );

    final Body body = _world.createBody(bodyDef);
    final Filter filter = Filter()
      ..categoryBits = _trayCategoryBit
      ..maskBits = _trayCategoryBit;

    _attachPillFixtures(
      body: body,
      widthPx: _trayPillWidth,
      heightPx: _trayPillHeight,
      filter: filter,
      densityOverride: density,
      restitutionOverride: firstBounceRestitution,
    );

    final _TrayCapsuleBody pill = _TrayCapsuleBody(
      id: id,
      categoryId: categoryId,
      colorKey: colorKey,
      amount: amount,
      body: body,
      widthPx: _trayPillWidth,
      heightPx: _trayPillHeight,
      isEscrowDrop: isEscrowDrop,
      isTransientDirectCommit: isTransientDirectCommit,
      removedFromTube: removedFromTube,
      weightFactor: weightFactor,
      settledRestitution: settledRestitution,
    );
    _trayCapsules.add(pill);
    _trayBodyLookup[body] = pill;
    return pill;
  }

  void _attachPillFixtures({
    required Body body,
    required double widthPx,
    required double heightPx,
    required Filter filter,
    double densityOverride = 1.1,
    double? restitutionOverride,
  }) {
    final double capRadiusM = (heightPx * 0.5) / ptm;
    final double halfStraightM =
        math.max(0.02, ((widthPx - heightPx) * 0.5) / ptm);
    final double restitution = restitutionOverride ?? _physics.capsuleRestitution;

    final PolygonShape centerBox = PolygonShape()
      ..setAsBoxXY(halfStraightM, capRadiusM);
    body.createFixture(
      FixtureDef(
        centerBox,
        density: densityOverride,
        friction: _physics.capsuleFriction,
        restitution: restitution,
        filter: filter,
      ),
    );

    final CircleShape leftCap = CircleShape(
      radius: capRadiusM,
      position: Vector2(-halfStraightM, 0.0),
    );
    body.createFixture(
      FixtureDef(
        leftCap,
        density: densityOverride,
        friction: _physics.capsuleFriction,
        restitution: restitution,
        filter: filter,
      ),
    );

    final CircleShape rightCap = CircleShape(
      radius: capRadiusM,
      position: Vector2(halfStraightM, 0.0),
    );
    body.createFixture(
      FixtureDef(
        rightCap,
        density: densityOverride,
        friction: _physics.capsuleFriction,
        restitution: restitution,
        filter: filter,
      ),
    );
  }

  void _stepEscrowUnsealVisuals(double dt) {
    for (final _MutableEscrowVisual visual in _escrowVisuals.values) {
      if (!visual.isAnimating) {
        continue;
      }
      visual.elapsedSec += dt;
      visual.unsealProgress =
          (visual.elapsedSec / _escrowUnsealDurationSec).clamp(0.0, 1.0);
      if (visual.elapsedSec >= _escrowUnsealDurationSec) {
        visual.unsealProgress = 1.0;
        visual.isAnimating = false;
      }
    }
  }

  void _stepEscrowEmitters(double dt) {
    if (_escrowEmitters.isEmpty) {
      return;
    }

    final int cap = math.max(1, _physics.maxActiveEscrowDropCapsules);
    final List<_EscrowPourEmitter> completed = <_EscrowPourEmitter>[];

    for (final _EscrowPourEmitter emitter in _escrowEmitters) {
      emitter.cooldownSec -= dt;
      while (emitter.remainingToEmit > 0 && emitter.cooldownSec <= 0.0) {
        // Compute total remaining escrow drops queued across all active emitters.
        int totalQueued = 0;
        for (final _EscrowPourEmitter e in _escrowEmitters) {
          totalQueued += e.remainingToEmit;
        }

        // Only fade out oldest escrow capsules when incoming drops will exceed
        // the `cap` (16) limit; when <= 16 total, all capsules stay full & lush
        // inside the catch tray!
        final int currentActive = activeEscrowDropCount;
        final int nonFadingCount = _nonFadingEscrowCount();
        if (currentActive >= cap - 3 && nonFadingCount + totalQueued > cap) {
          _markOldestNonFadingEscrowForFade();
        }

        // Hard invariant: never allow active escrow rigid bodies to exceed `cap` (16).
        while (activeEscrowDropCount >= cap) {
          _evictOldestEscrowCapsule();
        }

        // Fan pouring capsules gently across the entire tray width so all 16
        // capsules settle into a lush, balanced frosted pile inside the tray.
        final double inwardDirection =
            emitter.nozzleXInTray < _trayWidth * 0.5 ? 1.0 : -1.0;
        final double fanStep = (emitter.emittedCount % 8) / 7.0;
        final double spreadX = inwardDirection * (16.0 + fanStep * 220.0);
        final double initialVx =
            inwardDirection * (0.4 + fanStep * 1.4);

        _spawnTrayPill(
          categoryId: emitter.categoryId,
          colorKey: emitter.colorKey,
          amount: Money.zero,
          nozzleXInTray: emitter.nozzleXInTray,
          isEscrowDrop: true,
          removedFromTube: false,
          extraHorizontalOffset: spreadX,
          initialVx: initialVx,
        );

        emitter.emittedCount++;
        emitter.remainingToEmit--;
        emitter.cooldownSec += _escrowDropIntervalSec;
      }

      if (emitter.remainingToEmit <= 0) {
        completed.add(emitter);
      }
    }

    for (final _EscrowPourEmitter done in completed) {
      _escrowEmitters.remove(done);
    }
  }

  int _nonFadingEscrowCount() {
    int count = 0;
    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (item.isEscrowDrop && !item.isFadingOut) {
        count++;
      }
    }
    return count;
  }

  void _markOldestNonFadingEscrowForFade() {
    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (item.isEscrowDrop && !item.isFadingOut) {
        item.isFadingOut = true;
        return;
      }
    }
  }

  void _evictOldestEscrowCapsule() {
    int targetIndex = -1;
    // Prefer evicting an already fading escrow capsule first.
    for (int i = 0; i < _trayCapsules.length; i++) {
      final _TrayCapsuleBody item = _trayCapsules[i];
      if (item.isEscrowDrop && item.isFadingOut) {
        targetIndex = i;
        break;
      }
    }
    if (targetIndex < 0) {
      for (int i = 0; i < _trayCapsules.length; i++) {
        if (_trayCapsules[i].isEscrowDrop) {
          targetIndex = i;
          break;
        }
      }
    }
    if (targetIndex >= 0) {
      final _TrayCapsuleBody evicted = _trayCapsules.removeAt(targetIndex);
      _trayBodyLookup.remove(evicted.body);
      _world.destroyBody(evicted.body);
    }
  }

  void _stepEscrowFadeOuts(double dt) {
    final List<_TrayCapsuleBody> toDestroy = <_TrayCapsuleBody>[];

    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (!item.isEscrowDrop || !item.isFadingOut) {
        continue;
      }
      item.fadeElapsedSec += dt;
      item.opacity =
          (1.0 - item.fadeElapsedSec / _escrowFadeDurationSec).clamp(0.0, 1.0);
      if (item.fadeElapsedSec >= _escrowFadeDurationSec) {
        toDestroy.add(item);
      }
    }

    for (final _TrayCapsuleBody dead in toDestroy) {
      _trayCapsules.remove(dead);
      _trayBodyLookup.remove(dead.body);
      _world.destroyBody(dead.body);
    }
  }

  void _stepTransientDirectCommits(double dt) {
    final List<_TrayCapsuleBody> toDestroy = <_TrayCapsuleBody>[];

    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (!item.isTransientDirectCommit) {
        continue;
      }
      item.ageSec += dt;
      if (item.ageSec >= _transientHoldDurationSec) {
        item.isFadingOut = true;
        final double fadeElapsed = item.ageSec - _transientHoldDurationSec;
        item.opacity =
            (1.0 - fadeElapsed / _transientFadeDurationSec).clamp(0.0, 1.0);
        if (fadeElapsed >= _transientFadeDurationSec) {
          toDestroy.add(item);
        }
      }
    }

    if (toDestroy.isNotEmpty) {
      for (final _TrayCapsuleBody dead in toDestroy) {
        _trayCapsules.remove(dead);
        _trayBodyLookup.remove(dead.body);
        _world.destroyBody(dead.body);
      }
      for (final _TrayCapsuleBody remaining in _trayCapsules) {
        remaining.body.setAwake(true);
      }
    }
  }

  void _stepFlyingUndos(double dt) {
    if (_flyingUndos.isEmpty) {
      return;
    }

    final List<_ActiveFlyingUndo> arrived = <_ActiveFlyingUndo>[];
    for (final _ActiveFlyingUndo flight in _flyingUndos) {
      flight.elapsedSec += dt;
      if (flight.elapsedSec >= _undoDurationSec) {
        arrived.add(flight);
      }
    }

    for (final _ActiveFlyingUndo flight in arrived) {
      _flyingUndos.remove(flight);
      final _TubeChamber? chamber = _tubes[flight.categoryId];
      if (chamber != null && flight.restoreToTube) {
        _spawnCapsuleAtTubeTop(
          chamber: chamber,
          colorKey: flight.colorKey,
        );
      } else if (_pendulums.containsKey(flight.categoryId)) {
        nudgePendulum(flight.categoryId, impulse: -1.4);
      }
    }
  }

  void _stepTrayCommitFlip(double dt) {
    if (!_isTrayFlipping) {
      return;
    }

    _trayFlipElapsedSec += dt;
    final double progress =
        (_trayFlipElapsedSec / _trayFlipDurationSec).clamp(0.0, 1.0);

    if (progress >= 0.5 && !_trayFlipCleared) {
      _clearTrayBodies();
      _trayFlipCleared = true;
    }

    if (_trayFlipElapsedSec >= _trayFlipDurationSec) {
      _isTrayFlipping = false;
      _trayFlipElapsedSec = 0.0;
      _trayFlipCleared = false;
    }
  }

  void _stepTrayRecoil(double dt) {
    if (_trayRecoilCooldownRemainingSec > 0.0) {
      _trayRecoilCooldownRemainingSec =
          math.max(0.0, _trayRecoilCooldownRemainingSec - dt);
    }
    if (!_isTrayRecoiling) {
      return;
    }
    _trayRecoilElapsedSec += dt;
    if (_trayRecoilElapsedSec >= _trayRecoilDurationSec) {
      _isTrayRecoiling = false;
      _trayRecoilElapsedSec = 0.0;
    }
  }

  void _stepSquashDeformations(double dt) {
    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody item in chamber.capsules) {
        if (item.squash == 0.0 && item.squashVelocity == 0.0) {
          continue;
        }
        final double accel = -_squashSpringOmega * _squashSpringOmega * item.squash -
            2.0 * _squashSpringDamping * _squashSpringOmega * item.squashVelocity;
        item.squashVelocity += accel * dt;
        item.squash += item.squashVelocity * dt;
        if (item.squash < 0.0) {
          item.squash = 0.0;
          if (item.squashVelocity < 0.0) {
            item.squashVelocity *= -0.22;
          }
        } else if (item.squash > _squashMax) {
          item.squash = _squashMax;
          if (item.squashVelocity > 0.0) {
            item.squashVelocity = 0.0;
          }
        }
        if (item.squash < 0.002 && item.squashVelocity.abs() < 0.03) {
          item.squash = 0.0;
          item.squashVelocity = 0.0;
        }
      }
    }

    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (item.floorBounceCooldownSec > 0.0) {
        item.floorBounceCooldownSec =
            math.max(0.0, item.floorBounceCooldownSec - dt);
      }
      if (item.squash == 0.0 && item.squashVelocity == 0.0) {
        continue;
      }
      final double accel = -_squashSpringOmega * _squashSpringOmega * item.squash -
          2.0 * _squashSpringDamping * _squashSpringOmega * item.squashVelocity;
      item.squashVelocity += accel * dt;
      item.squash += item.squashVelocity * dt;
      if (item.squash < 0.0) {
        item.squash = 0.0;
        if (item.squashVelocity < 0.0) {
          item.squashVelocity *= -0.22;
        }
      } else if (item.squash > _squashMax) {
        item.squash = _squashMax;
        if (item.squashVelocity > 0.0) {
          item.squashVelocity = 0.0;
        }
      }
      if (item.squash < 0.002 && item.squashVelocity.abs() < 0.03) {
        item.squash = 0.0;
        item.squashVelocity = 0.0;
      }
    }
  }

  void _stepPendulums(double dt) {
    if (_pendulums.isEmpty) {
      return;
    }

    final double targetAngle = (-_tiltX * 14.0 * math.pi / 180.0).clamp(
      -_pendulumMaxAngleRad * 0.75,
      _pendulumMaxAngleRad * 0.75,
    );

    for (final _MutablePendulum pendulum in _pendulums.values) {
      final double displacement = pendulum.angleRad - targetAngle;
      final double angularAccel = -_pendulumOmega * _pendulumOmega * displacement -
          2.0 * _pendulumDamping * _pendulumOmega * pendulum.angularVelocity;

      pendulum.angularVelocity += angularAccel * dt;
      pendulum.angleRad += pendulum.angularVelocity * dt;

      if (pendulum.angleRad > _pendulumMaxAngleRad) {
        pendulum.angleRad = _pendulumMaxAngleRad;
        if (pendulum.angularVelocity > 0.0) {
          pendulum.angularVelocity *= -0.25;
        }
      } else if (pendulum.angleRad < -_pendulumMaxAngleRad) {
        pendulum.angleRad = -_pendulumMaxAngleRad;
        if (pendulum.angularVelocity < 0.0) {
          pendulum.angularVelocity *= -0.25;
        }
      }

      if ((pendulum.angleRad - targetAngle).abs() < _pendulumAngleEpsilon &&
          pendulum.angularVelocity.abs() < _pendulumVelEpsilon) {
        pendulum.angleRad = targetAngle;
        pendulum.angularVelocity = 0.0;
      }
    }
  }

  void _updateSleepState(double elapsedDt) {
    if (_hasActiveAnimations() || !_areAllBodiesCalm()) {
      _sleepState = PhysicsSleepState.awake;
      _idleElapsedSec = 0.0;
      return;
    }

    _sleepState = PhysicsSleepState.settling;
    _idleElapsedSec += elapsedDt;

    final double delaySec = _physics.sleepDelayMs / 1000.0;
    if (_idleElapsedSec >= delaySec) {
      _sleepState = PhysicsSleepState.sleeping;
      _putAllBodiesToSleep();
    }
  }

  bool _hasActiveAnimations() {
    if (_flyingUndos.isNotEmpty ||
        _isTrayFlipping ||
        _isTrayRecoiling ||
        _escrowEmitters.isNotEmpty) {
      return true;
    }
    for (final _MutableEscrowVisual visual in _escrowVisuals.values) {
      if (visual.isAnimating) {
        return true;
      }
    }
    for (final _TrayCapsuleBody item in _trayCapsules) {
      if (item.isFadingOut ||
          item.isTransientDirectCommit ||
          item.squash > 0.004 ||
          item.squashVelocity.abs() > 0.05) {
        return true;
      }
    }
    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody item in chamber.capsules) {
        if (item.squash > 0.004 || item.squashVelocity.abs() > 0.05) {
          return true;
        }
      }
    }

    final double targetAngle = (-_tiltX * 14.0 * math.pi / 180.0).clamp(
      -_pendulumMaxAngleRad * 0.75,
      _pendulumMaxAngleRad * 0.75,
    );
    for (final _MutablePendulum pendulum in _pendulums.values) {
      if ((pendulum.angleRad - targetAngle).abs() >= _pendulumAngleEpsilon ||
          pendulum.angularVelocity.abs() >= _pendulumVelEpsilon) {
        return true;
      }
    }
    return false;
  }

  bool _areAllBodiesCalm() {
    // Allow minor Forge2D stack contact solver residual velocity (~0.16 m/s =
    // < 5 px/s, visually motionless) so tall 12-capsule columns sleep reliably.
    final double linThreshold = math.max(_physics.sleepVelocityThreshold, 0.16);
    final double angThreshold = math.max(_physics.sleepVelocityThreshold * 2.5, 0.45);

    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody capsule in chamber.capsules) {
        if (!_isBodyCalm(capsule.body, linThreshold, angThreshold)) {
          return false;
        }
      }
    }

    for (final _TrayCapsuleBody capsule in _trayCapsules) {
      if (!_isBodyCalm(capsule.body, linThreshold, angThreshold)) {
        return false;
      }
    }

    return true;
  }

  bool _isBodyCalm(Body body, double linThreshold, double angThreshold) {
    if (!body.isAwake) {
      return true;
    }
    return body.linearVelocity.length <= linThreshold &&
        body.angularVelocity.abs() <= angThreshold;
  }

  void _putAllBodiesToSleep() {
    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody capsule in chamber.capsules) {
        capsule.squash = 0.0;
        capsule.squashVelocity = 0.0;
        capsule.body.setAwake(false);
      }
    }
    for (final _TrayCapsuleBody capsule in _trayCapsules) {
      capsule.squash = 0.0;
      capsule.squashVelocity = 0.0;
      capsule.body.setAwake(false);
    }
  }

  void _clearTrayBodies() {
    for (final _TrayCapsuleBody item in _trayCapsules) {
      _trayBodyLookup.remove(item.body);
      _world.destroyBody(item.body);
    }
    _trayCapsules.clear();
  }

  void _clearAllDynamicAndTubeBodies() {
    _clearTrayBodies();
    for (final _TubeChamber chamber in _tubes.values) {
      for (final _TubeCapsuleBody capsule in chamber.capsules) {
        _tubeBodyLookup.remove(capsule.body);
        _world.destroyBody(capsule.body);
      }
      chamber.capsules.clear();
      _world.destroyBody(chamber.wallBody);
    }
    _tubes.clear();
    _tubeBodyLookup.clear();
    _trayBodyLookup.clear();
    _flyingUndos.clear();
    _pendulums.clear();
    _escrowVisuals.clear();
    _escrowEmitters.clear();
    _isTrayFlipping = false;
    _trayFlipElapsedSec = 0.0;
    _trayFlipCleared = false;
    _isTrayRecoiling = false;
    _trayRecoilElapsedSec = 0.0;
    _trayRecoilCooldownRemainingSec = 0.0;
    _pendingTrayRecoilIntensity = 0.0;
    _physicsAccumulatorSec = 0.0;
  }

  void _rebuildSnapshot() {
    final Map<String, List<RenderedTubeCapsule>> renderedTubes =
        <String, List<RenderedTubeCapsule>>{};
    int dynamicCount = 0;

    for (final _TubeChamber chamber in _tubes.values) {
      final List<RenderedTubeCapsule> list = <RenderedTubeCapsule>[];
      for (final _TubeCapsuleBody item in chamber.capsules) {
        dynamicCount++;
        final double localX = (item.body.position.x - chamber.originXWorld) * ptm;
        final double localY = item.body.position.y * ptm;
        list.add(
          RenderedTubeCapsule(
            id: item.id,
            categoryId: item.categoryId,
            colorKey: item.colorKey,
            x: localX,
            y: localY,
            radius: item.radiusPx,
            angle: item.body.angle,
            opacity: item.opacity,
            shape: item.shape,
            squash: item.squash.clamp(0.0, _squashMax),
            squashAxisAngle: item.squashAxisAngle,
          ),
        );
      }
      renderedTubes[chamber.categoryId] = list;
    }

    final List<RenderedTrayCapsule> renderedTray = <RenderedTrayCapsule>[];
    for (final _TrayCapsuleBody item in _trayCapsules) {
      dynamicCount++;
      renderedTray.add(_toRenderedTrayCapsule(item));
    }

    final List<FlyingUndoCapsule> renderedFlights = _flyingUndos
        .map((_ActiveFlyingUndo item) => item.toImmutable())
        .toList(growable: false);

    final Map<String, PendulumTagState> renderedPendulums =
        <String, PendulumTagState>{
      for (final _MutablePendulum item in _pendulums.values)
        item.categoryId: PendulumTagState(
          categoryId: item.categoryId,
          angleRad: item.angleRad,
          angularVelocity: item.angularVelocity,
        ),
    };

    final Map<String, EscrowPourVisual> renderedEscrows =
        <String, EscrowPourVisual>{
      for (final _MutableEscrowVisual item in _escrowVisuals.values)
        item.categoryId: EscrowPourVisual(
          categoryId: item.categoryId,
          unsealProgress: item.unsealProgress,
          isSettled: item.isSettled,
        ),
    };

    final double trayFlipProgress = _isTrayFlipping
        ? (_trayFlipElapsedSec / _trayFlipDurationSec).clamp(0.0, 1.0)
        : 0.0;
    final double trayRecoilProgress = _isTrayRecoiling
        ? (_trayRecoilElapsedSec / _trayRecoilDurationSec).clamp(0.0, 1.0)
        : 0.0;

    _snapshot = CapsuleSimulationSnapshot(
      sleepState: _sleepState,
      tubeCapsules: renderedTubes,
      trayCapsules: renderedTray,
      flyingUndoCapsules: renderedFlights,
      pendulums: renderedPendulums,
      escrowVisuals: renderedEscrows,
      trayFlipProgress: trayFlipProgress,
      trayRecoilProgress: trayRecoilProgress,
      tiltX: _tiltX,
      activeRigidBodyCount: dynamicCount,
    );
  }

  RenderedTrayCapsule _toRenderedTrayCapsule(_TrayCapsuleBody item) {
    final double localX = item.body.position.x * ptm;
    final double localY = (item.body.position.y - _trayOriginYWorld) * ptm;
    return RenderedTrayCapsule(
      id: item.id,
      categoryId: item.categoryId,
      colorKey: item.colorKey,
      amount: item.amount,
      x: localX,
      y: localY,
      width: item.widthPx,
      height: item.heightPx,
      angle: item.body.angle,
      opacity: item.opacity,
      isEscrowDrop: item.isEscrowDrop,
      isTransientDirectCommit: item.isTransientDirectCommit,
      squash: item.squash.clamp(0.0, _squashMax),
      squashAxisAngle: item.squashAxisAngle,
    );
  }
}

class _TubeChamber {
  _TubeChamber({
    required this.categoryId,
    required this.colorKey,
    required this.originXWorld,
    required this.categoryBit,
    required this.wallBody,
    required this.preferPillShape,
  });

  final String categoryId;
  final CapsuleColorKey colorKey;
  final double originXWorld;
  final int categoryBit;
  final Body wallBody;
  final bool preferPillShape;
  final List<_TubeCapsuleBody> capsules = <_TubeCapsuleBody>[];
}

class _TubeCapsuleBody {
  _TubeCapsuleBody({
    required this.id,
    required this.categoryId,
    required this.colorKey,
    required this.body,
    required this.radiusPx,
    required this.shape,
  });

  final String id;
  final String categoryId;
  final CapsuleColorKey colorKey;
  final Body body;
  final double radiusPx;
  final CapsuleShapeKind shape;
  double opacity = 1.0;
  double squash = 0.0;
  double squashVelocity = 0.0;
  double squashAxisAngle = 0.0;
}

class _TrayCapsuleBody {
  _TrayCapsuleBody({
    required this.id,
    required this.categoryId,
    required this.colorKey,
    required this.amount,
    required this.body,
    required this.widthPx,
    required this.heightPx,
    required this.isEscrowDrop,
    required this.removedFromTube,
    required this.weightFactor,
    required this.settledRestitution,
    this.isTransientDirectCommit = false,
  });

  final String id;
  final String categoryId;
  final CapsuleColorKey colorKey;
  final Money amount;
  final Body body;
  final double widthPx;
  final double heightPx;
  final bool isEscrowDrop;
  final bool isTransientDirectCommit;
  final bool removedFromTube;
  final double weightFactor;
  final double settledRestitution;
  double opacity = 1.0;
  bool isFadingOut = false;
  double fadeElapsedSec = 0.0;
  double ageSec = 0.0;
  double squash = 0.0;
  double squashVelocity = 0.0;
  double squashAxisAngle = 0.0;
  int floorBounceCount = 0;
  double floorBounceCooldownSec = 0.0;
  bool pendingBounceAttenuation = false;
}

class _ActiveFlyingUndo {
  _ActiveFlyingUndo({
    required this.id,
    required this.categoryId,
    required this.colorKey,
    required this.startOffset,
    required this.controlOffset,
    required this.endOffset,
    required this.initialAngle,
    required this.restoreToTube,
  });

  final String id;
  final String categoryId;
  final CapsuleColorKey colorKey;
  final Offset startOffset;
  final Offset controlOffset;
  final Offset endOffset;
  final double initialAngle;
  final bool restoreToTube;
  double elapsedSec = 0.0;

  FlyingUndoCapsule toImmutable() {
    final double progress =
        (elapsedSec / CapsulePhysicsWorld._undoDurationSec).clamp(0.0, 1.0);
    return FlyingUndoCapsule(
      id: id,
      categoryId: categoryId,
      colorKey: colorKey,
      startOffset: startOffset,
      controlOffset: controlOffset,
      endOffset: endOffset,
      progress: progress,
      rotation: initialAngle + progress * math.pi * 2.0,
    );
  }
}

class _MutablePendulum {
  _MutablePendulum({
    required this.categoryId,
    required this.angleRad,
    required this.angularVelocity,
  });

  final String categoryId;
  double angleRad;
  double angularVelocity;
}

class _MutableEscrowVisual {
  _MutableEscrowVisual({
    required this.categoryId,
    required this.unsealProgress,
    required this.isSettled,
    required this.isAnimating,
    required this.elapsedSec,
  });

  final String categoryId;
  double unsealProgress;
  bool isSettled;
  bool isAnimating;
  double elapsedSec;
}

class _EscrowPourEmitter {
  _EscrowPourEmitter({
    required this.categoryId,
    required this.colorKey,
    required this.nozzleXInTray,
    required this.remainingToEmit,
    required this.cooldownSec,
    required this.emittedCount,
  });

  final String categoryId;
  final CapsuleColorKey colorKey;
  final double nozzleXInTray;
  int remainingToEmit;
  double cooldownSec;
  int emittedCount;
}

class _CapsuleContactListener extends ContactListener {
  _CapsuleContactListener(this._onContact);

  final void Function(
    Body bodyA,
    Body bodyB,
    double relativeSpeed,
    double dvx,
    double dvy,
  ) _onContact;

  @override
  void beginContact(Contact contact) {
    final Body bodyA = contact.fixtureA.body;
    final Body bodyB = contact.fixtureB.body;
    if (bodyA.bodyType != BodyType.dynamic &&
        bodyB.bodyType != BodyType.dynamic) {
      return;
    }
    final double dvx = bodyA.linearVelocity.x - bodyB.linearVelocity.x;
    final double dvy = bodyA.linearVelocity.y - bodyB.linearVelocity.y;
    final double speed = math.sqrt(dvx * dvx + dvy * dvy);
    if (speed > 0.0) {
      _onContact(bodyA, bodyB, speed, dvx, dvy);
    }
  }
}
