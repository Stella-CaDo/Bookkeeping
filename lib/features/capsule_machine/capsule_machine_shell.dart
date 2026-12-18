import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_physics_world.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/capsule_rack_painter.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/category_detail_sheet.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/commit_pill_button.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/escrow_bill_sheet.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/frosted_catch_tray.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/mechanical_calculator_sheet.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/pending_tray_editor_sheet.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/rotary_knob_bar.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/split_flap_header.dart';
import 'package:capsule_ledger/features/ledger/widgets/transaction_detail_sheet.dart';
import 'package:capsule_ledger/shared/widgets/capsule_custom_icons.dart';
import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:capsule_ledger/shared/widgets/micro_grain_surface.dart';
import 'package:capsule_ledger/shared/widgets/month_switcher.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Interactive CAPSULE Ledger v2 physical capsule-machine page (`① 机台`).
///
/// Adapts vertically to fit cleanly in a single screen even on compact
/// `375×667` viewports without scrolling, while wiring all dual-mode gestures:
/// - Single tap rotary knob -> quick dispense step into catch tray;
/// - Long press rotary knob / empty bar tap -> Braun mechanical calculator
///   direct exact entry with capsule drop animation;
/// - Tap acrylic tube -> 2-tab Category Sheet (`预算详情` + safe escrow unseal);
/// - Tap category label/counter -> 2-tab Category Sheet (`分类明细`);
/// - Tap tray capsule -> quadratic-Bezier fly-back undo;
/// - Tap pending summary or top pending badge -> Pending Tray Editor Sheet;
/// - Tap vivid `记下` CTA -> 3D tray commit flip + global 5-second Undo banner.
class CapsuleMachineShell extends ConsumerStatefulWidget {
  /// Creates a [CapsuleMachineShell].
  const CapsuleMachineShell({
    super.key,
    this.isVisible = true,
    this.onToggleTheme,
  });

  /// Whether this tab is currently active/visible on screen.
  final bool isVisible;

  /// Callback invoked with the top-right theme button's global center when
  /// triggering the Ink Drop Circular Theme Flip transition.
  final ValueChanged<Offset>? onToggleTheme;

  @override
  ConsumerState<CapsuleMachineShell> createState() =>
      CapsuleMachineShellState();
}

/// Public state handle for [CapsuleMachineShell] exposing Lab physics hooks
/// and exact-entry triggers to the parent 3-tab navigation shell.
class CapsuleMachineShellState extends ConsumerState<CapsuleMachineShell>
    with TickerProviderStateMixin {
  static const double _rackHorizontalPadding = 6.0;
  static const double _accelerometerDeadzone = 0.05;
  static const double _tiltSmoothingAlpha = 0.28;
  static const double _shakeAccelThreshold = 11.5;
  static const int _shakeCooldownMs = 380;
  static const int _rapidUndoWindowMs = 950;
  static const Duration _ambientSheenPeriod = Duration(seconds: 26);

  final GlobalKey _stageKey = GlobalKey();
  final GlobalKey _rackKey = GlobalKey();
  final GlobalKey _trayKey = GlobalKey();

  late final CapsulePhysicsWorld _physicsWorld;
  late final CapsuleSoundEngine _soundEngine;
  late final Ticker _ticker;
  late final AnimationController _sheenController;
  late final AnimationController _shakeBoostController;
  late final ValueNotifier<int> _physicsTick;
  late final ValueNotifier<int> _rackFxTick;
  late final Listenable _rackFxListenable;
  final Map<String, AnimationController> _nozzleFlashControllers =
      <String, AnimationController>{};
  final Map<String, AnimationController> _escrowShardControllers =
      <String, AnimationController>{};
  bool _sheenDesiredRunning = false;
  bool _sheenSyncScheduled = false;
  double _shakeBoostPeak = 0.0;

  // Brand choreography & undo states.
  bool _reverseFlipHeader = false;
  final Map<String, int> _reverseTurnTokens = <String, int>{};
  DateTime? _lastUndoAt;
  int _rapidUndoStreak = 0;

  Duration? _lastTickElapsed;
  int _loadedRevision = -1;
  String? _highlightedCategoryId;
  Timer? _highlightTimer;
  Timer? _statusToastTimer;
  String? _statusToastMessage;

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<UserAccelerometerEvent>? _userAccelerometerSub;
  double _smoothedTiltX = 0.0;
  DateTime? _lastShakeAt;

  @override
  void initState() {
    super.initState();
    final ThemeManifest initialManifest = ref.read(activeThemeProvider);
    final Stage1MachineState initialState =
        ref.read(stage1MachineControllerProvider);

    _soundEngine = ref.read(capsuleSoundEngineProvider);
    _physicsWorld = CapsulePhysicsWorld(
      manifest: initialManifest,
      trayWidth: initialManifest.referenceCanvas.width - 32.0,
      onCollisionImpact: _soundEngine.playCollision,
    );
    _ticker = createTicker(_onPhysicsTick);
    _sheenController = AnimationController(
      vsync: this,
      duration: _ambientSheenPeriod,
    );
    _shakeBoostController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _physicsTick = ValueNotifier<int>(0);
    _rackFxTick = ValueNotifier<int>(0);
    _rackFxListenable = Listenable.merge(<Listenable>[
      _sheenController,
      _shakeBoostController,
      _physicsTick,
      _rackFxTick,
    ]);

    _loadPhysicsFromState(initialState, preSettle: true);
    _initMotionSensorsIfSupported();
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _statusToastTimer?.cancel();
    unawaited(_accelerometerSub?.cancel());
    unawaited(_userAccelerometerSub?.cancel());
    for (final AnimationController controller
        in _nozzleFlashControllers.values) {
      controller.dispose();
    }
    _nozzleFlashControllers.clear();
    for (final AnimationController controller
        in _escrowShardControllers.values) {
      controller.dispose();
    }
    _escrowShardControllers.clear();
    _sheenController.dispose();
    _shakeBoostController.dispose();
    _physicsTick.dispose();
    _rackFxTick.dispose();
    _ticker.dispose();
    super.dispose();
  }

  void _notifyPhysicsTick() {
    if (mounted) {
      _physicsTick.value++;
    }
  }

  /// Triggers a shake-to-bounce impulse with acrylic capsule rattle audio
  /// (used by real phone shaking and visual-FX tests).
  void triggerShake({
    double intensity = 1.0,
    double directionX = 0.0,
  }) {
    _physicsWorld.applyShakeImpulse(
      intensity: intensity,
      directionX: directionX,
    );
    _soundEngine.playShake(intensity: intensity);
    final bool disableAnimations =
        mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (!disableAnimations) {
      _shakeBoostPeak = intensity.clamp(0.45, 1.0);
      unawaited(_shakeBoostController.forward(from: 0.0));
    }
    _ensureTickerRunning();
    _notifyPhysicsTick();
  }

  /// Settles a specific unpaid fixed bill by [billId] with the pouring cascade
  /// animation if it belongs to the active month.
  void settleFixedBillWithAnimation(String billId) {
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    final SettledEscrowInfo? settled = controller.settleFixedBillById(billId);
    if (settled == null) {
      _showStatusToast('该固定账单已核销');
      return;
    }
    _playEscrowCascade(settled);
  }

  /// Opens the Braun mechanical calculator sheet pre-selected to [categoryId]
  /// (defaults to the first category in the active month).
  Future<void> openMechanicalCalculator({String? categoryId}) async {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    if (current.categories.isEmpty) {
      return;
    }
    final String resolvedCategoryId = categoryId ?? current.categories.first.id;
    final ThemeManifest manifest = ref.read(activeThemeProvider);

    final ExactEntryResult? result = await showMechanicalCalculatorSheet(
      context,
      manifest: manifest,
      categories: current.categories,
      initialCategoryId: resolvedCategoryId,
      referenceDate: current.referenceDate,
    );
    if (result == null || !mounted) {
      return;
    }

    _commitExactEntryResult(result);
  }

  void _initMotionSensorsIfSupported() {
    if (kIsWeb) {
      return;
    }
    final bool isMobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) {
      return;
    }

    try {
      _accelerometerSub = accelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(
        (AccelerometerEvent event) {
          if (!mounted || !widget.isVisible) {
            return;
          }
          final double rawNormalized = (-event.x / 5.5).clamp(-1.0, 1.0);
          _smoothedTiltX = _smoothedTiltX * (1.0 - _tiltSmoothingAlpha) +
              rawNormalized * _tiltSmoothingAlpha;
          final double filtered = _smoothedTiltX.abs() < _accelerometerDeadzone
              ? 0.0
              : _smoothedTiltX;
          if ((filtered - _physicsWorld.snapshot.tiltX).abs() < 0.025) {
            return;
          }
          _physicsWorld.setTilt(filtered);
          _ensureTickerRunning();
          _notifyPhysicsTick();
        },
        onError: (Object _) {
          // Safely ignore unavailable accelerometer channels.
        },
        cancelOnError: true,
      );
    } catch (_) {
      // Safe fallback on platforms without sensor plugin support.
    }

    try {
      _userAccelerometerSub = userAccelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(
        (UserAccelerometerEvent event) {
          if (!mounted || !widget.isVisible) {
            return;
          }
          final double magnitude = math.sqrt(
            event.x * event.x + event.y * event.y + event.z * event.z,
          );
          if (magnitude < _shakeAccelThreshold) {
            return;
          }
          final DateTime now = DateTime.now();
          if (_lastShakeAt != null &&
              now.difference(_lastShakeAt!).inMilliseconds < _shakeCooldownMs) {
            return;
          }
          _lastShakeAt = now;
          final double intensity = ((magnitude - 8.5) / 14.0).clamp(0.45, 1.4);
          final double directionX = (-event.x / 10.0).clamp(-1.0, 1.0);
          triggerShake(
            intensity: intensity,
            directionX: directionX,
          );
        },
        onError: (Object _) {
          // Safely ignore unavailable user-accelerometer channels.
        },
        cancelOnError: true,
      );
    } catch (_) {
      // Safe fallback on platforms without sensor plugin support.
    }
  }

  void _loadPhysicsFromState(
    Stage1MachineState machineState, {
    required bool preSettle,
  }) {
    _loadedRevision = machineState.revision;
    _physicsWorld.loadMonthlySnapshot(
      snapshot: machineState.activeSnapshot,
      summary: machineState.effectiveSummary,
      preSettle: preSettle,
    );
    _ensureTickerRunning();
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive && !_physicsWorld.snapshot.isSleeping) {
      _lastTickElapsed = null;
      _ticker.start();
    }
  }

  void _onPhysicsTick(Duration elapsed) {
    final Duration? previous = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final double dt = previous == null
        ? 1.0 / 60.0
        : (elapsed - previous).inMicroseconds / 1000000.0;

    final CapsuleSimulationSnapshot nextSnapshot = _physicsWorld.step(dt);
    if (nextSnapshot.isSleeping && _ticker.isActive) {
      _ticker.stop();
      _lastTickElapsed = null;
    }

    _notifyPhysicsTick();
  }

  void _notifyRackFxTick() {
    if (mounted) {
      _rackFxTick.value++;
    }
  }

  void _syncSheenMotion({required bool shouldRun}) {
    _sheenDesiredRunning = shouldRun;
    if (!shouldRun) {
      if (_sheenController.isAnimating) {
        _sheenController.stop();
      }
      return;
    }
    if (_sheenController.isAnimating || _sheenSyncScheduled) {
      return;
    }
    _sheenSyncScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((Duration _) {
      _sheenSyncScheduled = false;
      if (!mounted) {
        return;
      }
      if (_sheenDesiredRunning && !_sheenController.isAnimating) {
        unawaited(_sheenController.repeat());
      } else if (!_sheenDesiredRunning && _sheenController.isAnimating) {
        _sheenController.stop();
      }
    });
  }

  /// Registers an undo gesture to detect rapid consecutive undos so multi-step
  /// rollbacks automatically simplify flying capsule clutter.
  int _registerUndoStreak() {
    final DateTime now = DateTime.now();
    if (_lastUndoAt != null &&
        now.difference(_lastUndoAt!).inMilliseconds <= _rapidUndoWindowMs) {
      _rapidUndoStreak++;
    } else {
      _rapidUndoStreak = 1;
    }
    _lastUndoAt = now;
    return _rapidUndoStreak;
  }

  /// Triggers a counter-clockwise reverse turn on [categoryId]'s rotary knob.
  void _triggerKnobReverseTurn(String categoryId) {
    _reverseTurnTokens[categoryId] = (_reverseTurnTokens[categoryId] ?? 0) + 1;
  }

  /// Briefly nudges overspend hanging tags after an interactive action so they
  /// sway naturally and then settle calmly to rest (never infinitely swinging).
  void _nudgeOverspentTagsOnAction({
    String? primaryCategoryId,
    double impulse = 1.35,
  }) {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    if (current.overspentCategoryIds.isEmpty) {
      return;
    }
    if (primaryCategoryId != null &&
        current.overspentCategoryIds.contains(primaryCategoryId)) {
      _physicsWorld.nudgePendulum(primaryCategoryId, impulse: impulse);
    } else {
      _physicsWorld.nudgeAllPendulums(impulse: impulse * 0.72);
    }
    final bool disableAnimations =
        mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (!disableAnimations) {
      _shakeBoostPeak = 0.28;
      unawaited(_shakeBoostController.forward(from: 0.0));
    }
  }

  /// Executes a committed global Undo with brand choreography:
  /// - Restores accounting state immediately;
  /// - Flips the mechanical split-flap header in reverse (upward);
  /// - Spins affected category knob(s) counter-clockwise;
  /// - Refills capsules back into their tubes (animated Bezier arcs for 1–2
  ///   capsules, automatically simplified for 3+ capsules or rapid undo streaks).
  void handleCommittedUndo(UndoableAction action) {
    final Stage1MachineState beforeState =
        ref.read(stage1MachineControllerProvider);
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);

    final int streak = _registerUndoStreak();
    final bool sameMonth =
        action.previousActiveMonthIndex == beforeState.activeMonthIndex;
    final bool isExpenseRollback = action.kind == UndoActionKind.quickCommit ||
        action.kind == UndoActionKind.exactEntry;
    final bool canAnimateInPlace = isExpenseRollback &&
        sameMonth &&
        action.affectedCapsuleCounts.isNotEmpty;

    _reverseFlipHeader = action.kind != UndoActionKind.fixedBillSettlement;

    final bool undone = controller.undoLastAction(
      preservePhysics: canAnimateInPlace,
    );
    if (!undone) {
      return;
    }

    _soundEngine.playCapsuleUndo();

    if (canAnimateInPlace) {
      final Stage1MachineState updated =
          ref.read(stage1MachineControllerProvider);

      int totalCapsules = 0;
      for (final MapEntry<String, int> entry
          in action.affectedCapsuleCounts.entries) {
        totalCapsules += entry.value;
        _triggerKnobReverseTurn(entry.key);
      }

      final bool simplifyAnimation = totalCapsules >= 3 || streak >= 3;
      final Offset trayCenterInStage = _resolveStageOffset(
        sourceKey: _trayKey,
        localPoint: Offset(
          _physicsWorld.trayWidth * 0.5,
          _physicsWorld.trayHeight * 0.45,
        ),
        fallback: const Offset(195.0, 520.0),
      );
      final Map<String, Offset> tubeTopsInStage = <String, Offset>{
        for (final String categoryId in action.affectedCapsuleCounts.keys)
          categoryId: _resolveTubeTopInStage(categoryId, updated.categories),
      };

      _physicsWorld.restoreCapsulesToTubes(
        countByCategoryId: action.affectedCapsuleCounts,
        colorByCategoryId: action.affectedCapsuleColors,
        simplified: simplifyAnimation,
        launchOriginInStage: trayCenterInStage,
        tubeTopsInStage: tubeTopsInStage,
      );
      _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
      _nudgeOverspentTagsOnAction(impulse: 1.0);
      if (action.affectedCapsuleCounts.length == 1) {
        _flashCategoryHighlight(action.affectedCapsuleCounts.keys.first);
      }
      _ensureTickerRunning();
    }

    if (mounted) {
      setState(() {});
    }
  }

  void _triggerNozzleFlash(String categoryId) {
    final bool disableAnimations =
        mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disableAnimations) {
      return;
    }
    final AnimationController controller = _nozzleFlashControllers.putIfAbsent(
      categoryId,
      () => AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 360),
      )..addListener(_notifyRackFxTick),
    );
    unawaited(controller.forward(from: 0.0));
  }

  void _triggerEscrowShardBurst(String categoryId) {
    final bool disableAnimations =
        mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disableAnimations) {
      return;
    }
    final AnimationController controller = _escrowShardControllers.putIfAbsent(
      categoryId,
      () => AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 680),
      )..addListener(_notifyRackFxTick),
    );
    unawaited(controller.forward(from: 0.0));
  }

  Map<String, double> _buildNozzleFlashMap() {
    if (_nozzleFlashControllers.isEmpty) {
      return const <String, double>{};
    }
    Map<String, double>? active;
    for (final MapEntry<String, AnimationController> entry
        in _nozzleFlashControllers.entries) {
      if (!entry.value.isAnimating) {
        continue;
      }
      final double intensity = computeNozzleFlashIntensity(entry.value.value);
      if (intensity > 0.005) {
        (active ??= <String, double>{})[entry.key] = intensity;
      }
    }
    return active ?? const <String, double>{};
  }

  Map<String, double> _buildEscrowShardMap() {
    if (_escrowShardControllers.isEmpty) {
      return const <String, double>{};
    }
    Map<String, double>? active;
    for (final MapEntry<String, AnimationController> entry
        in _escrowShardControllers.entries) {
      if (!entry.value.isAnimating) {
        continue;
      }
      final double progress = entry.value.value;
      if (progress > 0.001 && progress < 0.999) {
        (active ??= <String, double>{})[entry.key] = progress;
      }
    }
    return active ?? const <String, double>{};
  }

  void _flashCategoryHighlight(String categoryId) {
    _highlightTimer?.cancel();
    setState(() {
      _highlightedCategoryId = categoryId;
    });
    _highlightTimer = Timer(const Duration(milliseconds: 280), () {
      if (mounted && _highlightedCategoryId == categoryId) {
        setState(() {
          _highlightedCategoryId = null;
        });
      }
    });
  }

  void _showStatusToast(String message) {
    _statusToastTimer?.cancel();
    setState(() {
      _statusToastMessage = message;
    });
    _statusToastTimer = Timer(const Duration(milliseconds: 2000), () {
      if (mounted && _statusToastMessage == message) {
        setState(() {
          _statusToastMessage = null;
        });
      }
    });
  }

  double _nozzleXInTrayForCategory(
    String categoryId,
    List<BudgetCategory> categories,
  ) {
    final double trayW = _physicsWorld.trayWidth;
    final int index = categories.indexWhere(
      (BudgetCategory category) => category.id == categoryId,
    );
    if (index < 0 || categories.isEmpty) {
      return trayW * 0.5;
    }
    final double usableWidth =
        math.max(1.0, trayW - _rackHorizontalPadding * 2.0);
    final double slotWidth = usableWidth / categories.length;
    return _rackHorizontalPadding + slotWidth * (index + 0.5);
  }

  Offset _resolveStageOffset({
    required GlobalKey sourceKey,
    required Offset localPoint,
    required Offset fallback,
  }) {
    final RenderObject? stageObj = _stageKey.currentContext?.findRenderObject();
    final RenderObject? sourceObj =
        sourceKey.currentContext?.findRenderObject();
    if (stageObj is RenderBox &&
        sourceObj is RenderBox &&
        stageObj.hasSize &&
        sourceObj.hasSize) {
      final Offset global = sourceObj.localToGlobal(localPoint);
      return stageObj.globalToLocal(global);
    }
    return fallback;
  }

  Offset _resolveTubeTopInStage(
    String categoryId,
    List<BudgetCategory> categories,
  ) {
    final RenderObject? rackObj = _rackKey.currentContext?.findRenderObject();
    final int index = categories.indexWhere(
      (BudgetCategory category) => category.id == categoryId,
    );
    if (rackObj is RenderBox && rackObj.hasSize && index >= 0) {
      final double usableWidth = math.max(
        1.0,
        rackObj.size.width - _rackHorizontalPadding * 2.0,
      );
      final double slotWidth = usableWidth / categories.length;
      final double centerX = _rackHorizontalPadding + slotWidth * (index + 0.5);
      return _resolveStageOffset(
        sourceKey: _rackKey,
        localPoint: Offset(centerX, 14.0),
        fallback: Offset(centerX + 16.0, 150.0),
      );
    }
    return const Offset(195.0, 150.0);
  }

  void _handleDispense(String categoryId) {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    if (current.pendingTrayEntries.length >=
        Stage1MachineController.maxPendingTrayEntries) {
      _showStatusToast('接盘已放满 16 颗，请先点「记下」或点胶囊撤销');
      return;
    }

    final BudgetCategory? target = current.categoryById(categoryId);
    if (target == null) {
      return;
    }

    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    final Money step = controller.quickStepForCategory(categoryId);
    final double nozzleX =
        _nozzleXInTrayForCategory(categoryId, current.categories);

    final String capsuleId = _physicsWorld.dispenseFromTube(
      categoryId: categoryId,
      colorKey: target.colorKey,
      amount: step,
      nozzleXInTray: nozzleX,
    );
    _reverseFlipHeader = false;
    _soundEngine.playKnobClick();

    final PendingTrayEntry? entry = controller.dispenseQuickStep(
      categoryId,
      capsuleId: capsuleId,
    );
    if (entry == null) {
      return;
    }

    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
    _nudgeOverspentTagsOnAction(primaryCategoryId: categoryId, impulse: 1.45);
    _triggerNozzleFlash(categoryId);
    _flashCategoryHighlight(categoryId);
    _ensureTickerRunning();
    setState(() {});
  }

  void _commitExactEntryResult(ExactEntryResult result) {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    final BudgetCategory? target = current.categoryById(result.categoryId);
    if (target == null) {
      return;
    }

    _reverseFlipHeader = false;
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    controller.addExactTransaction(
      categoryId: result.categoryId,
      amount: result.amount,
      occurredAt: result.occurredAt,
      note: result.note,
    );

    final double nozzleX =
        _nozzleXInTrayForCategory(result.categoryId, current.categories);
    unawaited(HapticFeedback.mediumImpact());
    _soundEngine.playTrayCommit();
    _physicsWorld.dispenseExactDirectCommit(
      categoryId: result.categoryId,
      colorKey: target.colorKey,
      amount: result.amount,
      nozzleXInTray: nozzleX,
    );

    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
    _nudgeOverspentTagsOnAction(
      primaryCategoryId: result.categoryId,
      impulse: 1.4,
    );
    _triggerNozzleFlash(result.categoryId);
    _flashCategoryHighlight(result.categoryId);
    _ensureTickerRunning();
    setState(() {});
  }

  void _handleTrayTap(Offset trayLocalPos) {
    final RenderedTrayCapsule? hit =
        _physicsWorld.hitTestTrayCapsule(trayLocalPos);
    if (hit == null) {
      return;
    }

    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    final int streak = _registerUndoStreak();
    final bool simplifyAnimation = streak >= 3;

    if (simplifyAnimation) {
      final bool removed =
          _physicsWorld.removePendingTrayCapsuleImmediate(hit.id);
      if (!removed) {
        return;
      }
    } else {
      final Offset startInStage = _resolveStageOffset(
        sourceKey: _trayKey,
        localPoint: Offset(hit.x, hit.y),
        fallback: Offset(hit.x + 16.0, 520.0),
      );
      final Offset tubeTopInStage =
          _resolveTubeTopInStage(hit.categoryId, current.categories);

      final FlyingUndoCapsule? flight = _physicsWorld.undoTrayCapsule(
        capsuleId: hit.id,
        startInStage: startInStage,
        tubeTopInStage: tubeTopInStage,
      );
      if (flight == null) {
        return;
      }
    }

    _reverseFlipHeader = true;
    _triggerKnobReverseTurn(hit.categoryId);
    unawaited(HapticFeedback.selectionClick());
    _soundEngine.playCapsuleUndo();
    ref
        .read(stage1MachineControllerProvider.notifier)
        .undoPendingCapsule(hit.id);

    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
    _nudgeOverspentTagsOnAction(
      primaryCategoryId: hit.categoryId,
      impulse: 1.0,
    );
    _flashCategoryHighlight(hit.categoryId);
    _ensureTickerRunning();
    setState(() {});
  }

  void _handleRemovePendingById(String capsuleId) {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    final PendingTrayEntry? entry =
        current.pendingTrayEntries.cast<PendingTrayEntry?>().firstWhere(
              (PendingTrayEntry? item) => item?.capsuleId == capsuleId,
              orElse: () => null,
            );
    _reverseFlipHeader = true;
    if (entry != null) {
      _triggerKnobReverseTurn(entry.categoryId);
    }
    _physicsWorld.removePendingTrayCapsuleImmediate(capsuleId);
    ref
        .read(stage1MachineControllerProvider.notifier)
        .undoPendingCapsule(capsuleId);
    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
    _ensureTickerRunning();
    setState(() {});
  }

  void _handleClearAllPending() {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    _reverseFlipHeader = true;
    final Set<String> affectedIds = current.pendingTrayEntries
        .map((PendingTrayEntry e) => e.categoryId)
        .toSet();
    for (final String categoryId in affectedIds) {
      _triggerKnobReverseTurn(categoryId);
    }
    _physicsWorld.clearPendingTrayCapsules();
    ref.read(stage1MachineControllerProvider.notifier).clearPendingTray();
    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
    _ensureTickerRunning();
    setState(() {});
  }

  void _handleCommitTray() {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    if (!current.hasPendingTray) {
      return;
    }

    _reverseFlipHeader = false;
    ref.read(stage1MachineControllerProvider.notifier).commitPendingTray();
    _soundEngine.playTrayCommit();
    _physicsWorld.startTrayCommitFlip();

    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    _physicsWorld.syncOverspentCategories(updated.overspentCategoryIds);
    _nudgeOverspentTagsOnAction(impulse: 1.2);
    _ensureTickerRunning();
    setState(() {});
  }

  void _openEscrowBillSheet(String categoryId) {
    unawaited(HapticFeedback.selectionClick());
    _flashCategoryHighlight(categoryId);
    unawaited(
      showEscrowBillSheet(
        context,
        categoryId: categoryId,
        onMarkPaid: _settleEscrowForCategory,
        onOpenCategoryDetails: () {
          _openCategoryDetailSheet(categoryId, initialTab: 0);
        },
      ),
    );
  }

  void _openCategoryDetailSheet(String categoryId, {required int initialTab}) {
    unawaited(HapticFeedback.selectionClick());
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    if (initialTab == 0 && current.isCategoryOverspent(categoryId)) {
      _physicsWorld.nudgePendulum(categoryId);
      _ensureTickerRunning();
    }
    _flashCategoryHighlight(categoryId);

    unawaited(
      showCategoryDetailSheet(
        context,
        categoryId: categoryId,
        initialTab: initialTab,
        onUnsealEscrow: _settleEscrowForCategory,
        onOpenCalculator: (String targetCategoryId) {
          unawaited(openMechanicalCalculator(categoryId: targetCategoryId));
        },
        onTapTransaction: (LedgerTransaction tx) {
          unawaited(showTransactionDetailSheet(context, transaction: tx));
        },
      ),
    );
  }

  void _openPendingTrayEditor() {
    final Stage1MachineState current =
        ref.read(stage1MachineControllerProvider);
    if (!current.hasPendingTray) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      showPendingTrayEditorSheet(
        context,
        onRemovePendingCapsule: _handleRemovePendingById,
        onClearAllPending: _handleClearAllPending,
        onCommitAllPending: _handleCommitTray,
      ),
    );
  }

  void _settleEscrowForCategory(String categoryId) {
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    final SettledEscrowInfo? settled =
        controller.settleEscrowForCategory(categoryId);
    if (settled == null) {
      _showStatusToast('本月该分类固定账单已核销完毕');
      return;
    }
    _playEscrowCascade(settled);
  }

  void _playEscrowCascade(SettledEscrowInfo settled) {
    final Stage1MachineState updated =
        ref.read(stage1MachineControllerProvider);
    final double nozzleX =
        _nozzleXInTrayForCategory(settled.categoryId, updated.categories);

    // Escrow was already pre-deducted: keep header calm (no deduction flip).
    _reverseFlipHeader = false;
    unawaited(HapticFeedback.mediumImpact());
    _soundEngine.playEscrowUnseal();
    _physicsWorld.unsealEscrowAndPour(
      categoryId: settled.categoryId,
      colorKey: settled.colorKey,
      dropCount: settled.dropCapsuleCount,
      nozzleXInTray: nozzleX,
    );
    _triggerEscrowShardBurst(settled.categoryId);
    _triggerNozzleFlash(settled.categoryId);
    _ensureTickerRunning();
    _flashCategoryHighlight(settled.categoryId);
    setState(() {});
  }

  void _handleSelectYearMonth(int year, int month) {
    _reverseFlipHeader = false;
    ref
        .read(stage1MachineControllerProvider.notifier)
        .selectYearMonth(year, month);
  }

  void _handleSwipeMonth(int delta) {
    _reverseFlipHeader = false;
    ref
        .read(stage1MachineControllerProvider.notifier)
        .switchMonthByDelta(delta);
  }

  void _handleHeaderTap(Stage1MachineState machineState) {
    unawaited(HapticFeedback.selectionClick());
    if (machineState.hasPendingTray) {
      _openPendingTrayEditor();
      return;
    }
    if (machineState.isPastMonth) {
      _showStatusToast(
        '${machineState.activeSnapshot.month}月结余 ${machineState.headerSpendableTotal.formatWithSymbol()} · 共支出 ${machineState.committedSummary.totalSpent.formatWithSymbol()}',
      );
      return;
    }
    final Money totalBudget = machineState.committedSummary.totalBudget;
    final Money spent = machineState.committedSummary.totalSpent;
    _showStatusToast(
      '预算 ${totalBudget.formatWithSymbol()} · 已花 ${spent.formatWithSymbol()}',
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Stage1MachineState>(
      stage1MachineControllerProvider,
      (Stage1MachineState? previous, Stage1MachineState next) {
        if (next.revision != _loadedRevision) {
          _loadPhysicsFromState(next, preSettle: true);
          _notifyPhysicsTick();
        }
      },
    );

    ref.listen<ThemeManifest>(
      activeThemeProvider,
      (ThemeManifest? previous, ThemeManifest next) {
        _physicsWorld.updateTheme(next);
      },
    );

    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final Stage1MachineState machineState =
        ref.watch(stage1MachineControllerProvider);
    final ThemePalette palette = manifest.palette;
    final CapsuleSimulationSnapshot simSnapshot = _physicsWorld.snapshot;

    final List<CapsuleTubeMetadata> tubeMetadata =
        machineState.categories.map((BudgetCategory category) {
      final CategoryBalance balance =
          machineState.effectiveBalanceFor(category.id) ??
              CategoryBalance(
                categoryId: category.id,
                quota: category.quota,
                unpaidEscrow: Money.zero,
                spent: Money.zero,
                remaining: category.quota,
                isOverspent: false,
                overspendAmount: Money.zero,
              );
      final FixedBill? unpaidBill =
          machineState.primaryUnpaidBillFor(category.id);
      return CapsuleTubeMetadata(
        category: category,
        balance: balance,
        escrowLabel: unpaidBill?.title ?? category.name,
        escrowDisplayAmount: unpaidBill?.amount,
      );
    }).toList(growable: false);

    final List<RotaryKnobItem> knobItems =
        machineState.categories.map((BudgetCategory category) {
      final CategoryBalance? balance =
          machineState.effectiveBalanceFor(category.id);
      return RotaryKnobItem(
        category: category,
        remaining: balance?.remaining ?? category.quota,
        isOverspent: balance?.isOverspent,
        quickStep: machineState.quickStepForCategory(category.id),
      );
    }).toList(growable: false);

    final PendingTrayEntry? latestPending = machineState.hasPendingTray
        ? machineState.pendingTrayEntries.last
        : null;
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // Keep subtle ambient catch-light & overspend pendulum motion unified
    // across all material finishes while visible unless animations are disabled.
    _syncSheenMotion(shouldRun: widget.isVisible && !disableAnimations);

    final Widget stageBody = SafeArea(
      bottom: false,
      child: Stack(
        key: _stageKey,
        fit: StackFit.expand,
        children: <Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double availableHeight = constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 720.0;
              final bool isCompact = availableHeight < 660.0;
              final bool needsScrollFallback = availableHeight < 500.0;

              final double topPad = isCompact ? 4.0 : 8.0;
              final double bottomPad = isCompact ? 6.0 : 10.0;
              final double horizontalPad = isCompact ? 10.0 : 12.0;
              final double sectionGap = isCompact ? 6.0 : 10.0;
              final double trayHeight =
                  isCompact ? 62.0 : manifest.layout.trayHeight;

              // Estimate fixed chrome heights so tubes fill remaining height
              // cleanly in ONE screen with zero overflow down to 375x667!
              final double topBarEstimate = isCompact ? 34.0 : 38.0;
              final double headerEstimate = isCompact ? 98.0 : 112.0;
              final double knobBarEstimate = isCompact ? 102.0 : 118.0;
              final double commitBarEstimate = isCompact ? 48.0 : 54.0;
              final double chromeSum = topPad +
                  bottomPad +
                  topBarEstimate +
                  headerEstimate +
                  knobBarEstimate +
                  trayHeight +
                  commitBarEstimate +
                  sectionGap * 4.0;

              final double dynamicRackHeight =
                  (availableHeight - chromeSum).clamp(142.0, 296.0);

              final Widget machineColumn = Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPad,
                  topPad,
                  horizontalPad,
                  bottomPad,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _StageTopBar(
                      manifest: manifest,
                      windowMonths: machineState.quickWindowMonths,
                      currentCalendarMonth: machineState.currentCalendarMonth,
                      monthsWithTransactions:
                          machineState.monthsWithTransactions,
                      compact: isCompact,
                      onSelectYearMonth: _handleSelectYearMonth,
                      onToggleTheme: widget.onToggleTheme,
                    ),
                    SizedBox(height: sectionGap),
                    SplitFlapHeader(
                      key: const ValueKey<String>('split_flap_header'),
                      manifest: manifest,
                      amount: machineState.headerSpendableTotal,
                      isPastMonth: machineState.isPastMonth,
                      pendingAmount: machineState.hasPendingTray
                          ? machineState.pendingTrayTotal
                          : null,
                      onTapPending: _openPendingTrayEditor,
                      remainingDays: machineState.remainingDays,
                      dailyAllowance: machineState.dailyAllowance,
                      unpaidEscrow:
                          machineState.committedSummary.unpaidEscrowTotal,
                      totalSpent: machineState.committedSummary.totalSpent,
                      compact: isCompact,
                      reverseFlip: _reverseFlipHeader,
                      ambientSheenListenable:
                          disableAnimations ? null : _sheenController,
                      onSwipeMonth: _handleSwipeMonth,
                      onTap: () => _handleHeaderTap(machineState),
                    ),
                    SizedBox(height: sectionGap),
                    if (needsScrollFallback)
                      _buildRackAndKnobs(
                        manifest: manifest,
                        tubeMetadata: tubeMetadata,
                        knobItems: knobItems,
                        simSnapshot: simSnapshot,
                        rackHeight: dynamicRackHeight,
                        isCompact: isCompact,
                        disableAnimations: disableAnimations,
                      )
                    else
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Expanded(
                              child: LayoutBuilder(
                                builder: (
                                  BuildContext context,
                                  BoxConstraints rackConstraints,
                                ) {
                                  final double resolvedRackH =
                                      rackConstraints.maxHeight.isFinite
                                          ? rackConstraints.maxHeight
                                              .clamp(120.0, 320.0)
                                          : dynamicRackHeight;
                                  return _buildAnimatedRackView(
                                    manifest: manifest,
                                    tubeMetadata: tubeMetadata,
                                    simSnapshot: simSnapshot,
                                    rackHeight: resolvedRackH,
                                    disableAnimations: disableAnimations,
                                  );
                                },
                              ),
                            ),
                            RotaryKnobBar(
                              manifest: manifest,
                              items: knobItems,
                              compact: isCompact,
                              highlightedCategoryId: _highlightedCategoryId,
                              reverseTurnTokenByCategoryId: _reverseTurnTokens,
                              onDispense: _handleDispense,
                              onCategoryTap: (String categoryId) =>
                                  _openCategoryDetailSheet(
                                categoryId,
                                initialTab: 1,
                              ),
                              onCategoryLongPress: (String categoryId) {
                                unawaited(
                                  openMechanicalCalculator(
                                    categoryId: categoryId,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    SizedBox(height: sectionGap),
                    AnimatedBuilder(
                      animation: _physicsTick,
                      builder: (BuildContext context, Widget? _) {
                        final CapsuleSimulationSnapshot liveSnap =
                            _physicsWorld.snapshot;
                        return FrostedCatchTray(
                          key: _trayKey,
                          manifest: manifest,
                          trayCapsules: liveSnap.trayCapsules,
                          trayFlipProgress: liveSnap.trayFlipProgress,
                          trayRecoilProgress: liveSnap.trayRecoilProgress,
                          tiltX: liveSnap.tiltX,
                          height: trayHeight,
                          physicsTrayWidth: _physicsWorld.trayWidth,
                          onTapTray: _handleTrayTap,
                          onTraySizeChanged: (Size size) {
                            _physicsWorld.updateTrayDimensions(
                              trayWidth: size.width,
                              trayHeight: size.height,
                            );
                            _ensureTickerRunning();
                          },
                        );
                      },
                    ),
                    SizedBox(height: sectionGap),
                    CommitPillButton(
                      manifest: manifest,
                      hasPending: machineState.hasPendingTray,
                      activeLabel: machineState.commitButtonLabel,
                      primaryCategoryName: latestPending?.categoryName,
                      pendingAmount: machineState.pendingTrayTotal,
                      pendingCount: machineState.pendingTrayEntries.length,
                      accentColorKey: latestPending?.colorKey,
                      compact: isCompact,
                      onCommit: _handleCommitTray,
                      onEditPending: _openPendingTrayEditor,
                      onEmptyTap: () {
                        unawaited(openMechanicalCalculator());
                      },
                    ),
                  ],
                ),
              );

              if (needsScrollFallback) {
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: machineColumn,
                );
              }
              return machineColumn;
            },
          ),
          if (_statusToastMessage != null)
            Positioned(
              bottom: 12,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: manifest.isDark
                          ? const Color(0xEE22262F)
                          : const Color(0xEE242622),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Text(
                      _statusToastMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _physicsTick,
              builder: (BuildContext context, Widget? _) {
                return FlyingUndoCapsuleLayer(
                  manifest: manifest,
                  flyingCapsules: _physicsWorld.snapshot.flyingUndoCapsules,
                );
              },
            ),
          ),
        ],
      ),
    );

    if (palette.isSpecial) return stageBody;
    return MicroGrainBackdrop(
      key: const ValueKey<String>('machine_micro_grain_backdrop'),
      baseColor: palette.background,
      isDark: manifest.isDark,
      ambientSheenListenable: disableAnimations ? null : _sheenController,
      child: stageBody,
    );
  }

  Widget _buildAnimatedRackView({
    required ThemeManifest manifest,
    required List<CapsuleTubeMetadata> tubeMetadata,
    required CapsuleSimulationSnapshot simSnapshot,
    required double rackHeight,
    required bool disableAnimations,
  }) {
    return CapsuleRackView(
      key: _rackKey,
      manifest: manifest,
      tubes: tubeMetadata,
      snapshot: simSnapshot,
      height: rackHeight,
      highlightedCategoryId: _highlightedCategoryId,
      calmIdleMode: true,
      disableAnimations: disableAnimations,
      repaintListenable: _rackFxListenable,
      snapshotProvider: () => _physicsWorld.snapshot,
      ambientSheenProvider: () =>
          disableAnimations ? 0.0 : _sheenController.value,
      shakeBoostProvider: () => (!disableAnimations &&
              _shakeBoostController.isAnimating)
          ? Curves.easeOutCubic.transform(1.0 - _shakeBoostController.value) *
              _shakeBoostPeak
          : 0.0,
      nozzleFlashProvider: _buildNozzleFlashMap,
      escrowShardProvider: _buildEscrowShardMap,
      onEscrowTap: _openEscrowBillSheet,
      onTubeTap: (String categoryId) =>
          _openCategoryDetailSheet(categoryId, initialTab: 0),
      onTubeLongPress: (String categoryId) {
        unawaited(openMechanicalCalculator(categoryId: categoryId));
      },
    );
  }

  Widget _buildRackAndKnobs({
    required ThemeManifest manifest,
    required List<CapsuleTubeMetadata> tubeMetadata,
    required List<RotaryKnobItem> knobItems,
    required CapsuleSimulationSnapshot simSnapshot,
    required double rackHeight,
    required bool isCompact,
    required bool disableAnimations,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildAnimatedRackView(
          manifest: manifest,
          tubeMetadata: tubeMetadata,
          simSnapshot: simSnapshot,
          rackHeight: rackHeight,
          disableAnimations: disableAnimations,
        ),
        RotaryKnobBar(
          manifest: manifest,
          items: knobItems,
          compact: isCompact,
          highlightedCategoryId: _highlightedCategoryId,
          reverseTurnTokenByCategoryId: _reverseTurnTokens,
          onDispense: _handleDispense,
          onCategoryTap: (String categoryId) =>
              _openCategoryDetailSheet(categoryId, initialTab: 1),
          onCategoryLongPress: (String categoryId) {
            unawaited(openMechanicalCalculator(categoryId: categoryId));
          },
        ),
      ],
    );
  }
}

class _StageTopBar extends StatelessWidget {
  const _StageTopBar({
    required this.manifest,
    required this.windowMonths,
    required this.currentCalendarMonth,
    required this.monthsWithTransactions,
    required this.compact,
    required this.onSelectYearMonth,
    this.onToggleTheme,
  });

  final ThemeManifest manifest;
  final List<YearMonth> windowMonths;
  final YearMonth currentCalendarMonth;
  final Set<String> monthsWithTransactions;
  final bool compact;
  final YearMonthSelectedCallback onSelectYearMonth;
  final ValueChanged<Offset>? onToggleTheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: CapsuleBrandWordmark(
            manifest: manifest,
            compact: compact,
          ),
        ),
        const SizedBox(width: 6),
        CompactMonthSwitcher(
          manifest: manifest,
          windowMonths: windowMonths,
          currentCalendarMonth: currentCalendarMonth,
          monthsWithTransactions: monthsWithTransactions,
          onSelectYearMonth: onSelectYearMonth,
          compact: compact,
        ),
        if (onToggleTheme != null) ...<Widget>[
          const SizedBox(width: 6),
          InkThemeToggleButton(
            key: const ValueKey<String>('top_theme_toggle_button'),
            manifest: manifest,
            size: compact ? 30 : 32,
            onToggleFromOrigin: onToggleTheme!,
          ),
        ],
      ],
    );
  }
}
