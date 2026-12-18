import 'dart:async';

import 'package:capsule_ledger/features/capsule_machine/capsule_machine_shell.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/features/ledger/ledger_page.dart';
import 'package:capsule_ledger/features/settings/settings_page.dart';
import 'package:capsule_ledger/features/statistics/statistics_page.dart';
import 'package:capsule_ledger/shared/widgets/capsule_custom_icons.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/gooey_bottom_nav_bar.dart';
import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Root 4-tab application shell wiring ① 机台, ② 流水, ③ 统计, ④ 设置, and the
/// global 5-second post-commit Undo floating bar.
class MainNavigationShell extends ConsumerStatefulWidget {
  /// Creates a [MainNavigationShell].
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell>
    with SingleTickerProviderStateMixin {
  static const Duration _undoBannerDuration = Duration(seconds: 5);
  static const Duration _tabTransitionDuration = Duration(milliseconds: 160);
  static const double _tabSlideOffsetPx = 14.0;
  static const double _tabStartOpacity = 0.84;
  static Widget _buildMachineIcon(
    BuildContext context,
    Color color,
    double size,
    double coverage,
  ) =>
      CapsuleNavIcon(
        kind: CapsuleNavIconKind.machine,
        color: color,
        size: size,
        coverage: coverage,
      );

  static Widget _buildLedgerIcon(
    BuildContext context,
    Color color,
    double size,
    double coverage,
  ) =>
      CapsuleNavIcon(
        kind: CapsuleNavIconKind.ledger,
        color: color,
        size: size,
        coverage: coverage,
      );

  static Widget _buildStatsIcon(
    BuildContext context,
    Color color,
    double size,
    double coverage,
  ) =>
      CapsuleNavIcon(
        kind: CapsuleNavIconKind.stats,
        color: color,
        size: size,
        coverage: coverage,
      );

  static Widget _buildSettingsIcon(
    BuildContext context,
    Color color,
    double size,
    double coverage,
  ) =>
      CapsuleNavIcon(
        kind: CapsuleNavIconKind.settings,
        color: color,
        size: size,
        coverage: coverage,
      );

  static const List<GooeyNavItem> _navItems = <GooeyNavItem>[
    GooeyNavItem(
      keyName: 'nav_tab_machine',
      label: '机台',
      icon: Icons.tune_rounded,
      activeIcon: Icons.tune_rounded,
      iconBuilder: _buildMachineIcon,
    ),
    GooeyNavItem(
      keyName: 'nav_tab_ledger',
      label: '流水',
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
      iconBuilder: _buildLedgerIcon,
    ),
    GooeyNavItem(
      keyName: 'nav_tab_stats',
      label: '统计',
      icon: Icons.pie_chart_outline_rounded,
      activeIcon: Icons.pie_chart_rounded,
      iconBuilder: _buildStatsIcon,
    ),
    GooeyNavItem(
      keyName: 'nav_tab_settings',
      label: '设置',
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
      iconBuilder: _buildSettingsIcon,
    ),
  ];

  final GlobalKey<CapsuleMachineShellState> _machineKey =
      GlobalKey<CapsuleMachineShellState>();
  final GlobalKey<InkDropThemeFlipHostState> _inkFlipKey =
      GlobalKey<InkDropThemeFlipHostState>();

  late final AnimationController _tabTransitionController;
  int _currentTabIndex = 0;
  int _tabTransitionDirection = 0; // +1 moving right, -1 moving left
  Timer? _undoDismissTimer;
  String? _activeUndoActionId;

  @override
  void initState() {
    super.initState();
    _tabTransitionController = AnimationController(
      vsync: this,
      duration: _tabTransitionDuration,
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _undoDismissTimer?.cancel();
    _tabTransitionController.dispose();
    super.dispose();
  }

  void _syncUndoTimer(UndoableAction? action) {
    if (action == null) {
      _undoDismissTimer?.cancel();
      _undoDismissTimer = null;
      _activeUndoActionId = null;
      return;
    }
    if (action.id == _activeUndoActionId) {
      return;
    }
    _activeUndoActionId = action.id;
    _undoDismissTimer?.cancel();
    _undoDismissTimer = Timer(_undoBannerDuration, () {
      if (!mounted) {
        return;
      }
      final UndoableAction? latest =
          ref.read(stage1MachineControllerProvider).lastUndoableAction;
      if (latest?.id == action.id) {
        ref.read(stage1MachineControllerProvider.notifier).dismissUndoAction();
      }
    });
  }

  void _handleUndoPressed() {
    _undoDismissTimer?.cancel();
    _undoDismissTimer = null;
    _activeUndoActionId = null;
    unawaited(HapticFeedback.mediumImpact());
    final UndoableAction? action =
        ref.read(stage1MachineControllerProvider).lastUndoableAction;
    final CapsuleMachineShellState? machineState = _machineKey.currentState;
    if (action != null && machineState != null) {
      machineState.handleCommittedUndo(action);
      return;
    }
    ref.read(stage1MachineControllerProvider.notifier).undoLastAction();
  }

  void _handleDismissUndo() {
    _undoDismissTimer?.cancel();
    _undoDismissTimer = null;
    _activeUndoActionId = null;
    ref.read(stage1MachineControllerProvider.notifier).dismissUndoAction();
  }

  void _switchTabInternal(int index, {required bool triggerHaptic}) {
    if (index == _currentTabIndex) {
      return;
    }
    if (triggerHaptic) {
      unawaited(HapticFeedback.selectionClick());
    }
    final int direction = index > _currentTabIndex ? 1 : -1;
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _currentTabIndex = index;
      _tabTransitionDirection = direction;
    });
    if (disableAnimations) {
      _tabTransitionController.value = 1.0;
    } else {
      unawaited(_tabTransitionController.forward(from: 0.0));
    }
  }

  void _selectTab(int index) {
    _switchTabInternal(index, triggerHaptic: true);
  }

  void _handleInkThemeToggle(Offset globalOrigin) {
    final ThemeManifest current = ref.read(activeThemeProvider);
    final InkDropThemeFlipHostState? host = _inkFlipKey.currentState;
    if (host == null) {
      unawaited(ref.read(activeThemeProvider.notifier).toggleLightDark());
      return;
    }
    unawaited(
      host.triggerInkDropFlip(
        globalOrigin: globalOrigin,
        fromDark: current.isDark,
        outgoingBackgroundColor: current.palette.background,
        onSwitchTheme: () =>
            ref.read(activeThemeProvider.notifier).toggleLightDark(),
      ),
    );
  }

  void _handleSelectFinish(HousingFinish finish) {
    final ThemeManifest current = ref.read(activeThemeProvider);
    if (current.palette.finish == finish) {
      return;
    }
    final InkDropThemeFlipHostState? host = _inkFlipKey.currentState;
    if (host == null) {
      unawaited(ref.read(activeThemeProvider.notifier).selectFinish(finish));
      return;
    }
    unawaited(
      host.triggerCenterRippleSwitch(
        fromDark: current.isDark,
        outgoingBackgroundColor: current.palette.background,
        onSwitchTheme: () =>
            ref.read(activeThemeProvider.notifier).selectFinish(finish),
      ),
    );
  }

  void _openQuickEntryFromLedger() {
    _switchTabInternal(0, triggerHaptic: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_machineKey.currentState?.openMechanicalCalculator());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UndoableAction?>(
      stage1MachineControllerProvider
          .select((Stage1MachineState s) => s.lastUndoableAction),
      (UndoableAction? previous, UndoableAction? next) {
        _syncUndoTimer(next);
      },
    );

    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final UndoableAction? undoAction = ref.watch(
      stage1MachineControllerProvider
          .select((Stage1MachineState s) => s.lastUndoableAction),
    );
    final ThemePalette palette = manifest.palette;

    return InkDropThemeFlipHost(
      key: _inkFlipKey,
      child: DepthModalHost(
        isDark: manifest.isDark,
        child: Scaffold(
          backgroundColor: palette.background,
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (palette.isSpecial) MaterialBackdrop(palette: palette),
              AnimatedBuilder(
                animation: _tabTransitionController,
                child: RepaintBoundary(
                  child: IndexedStack(
                    index: _currentTabIndex,
                    children: <Widget>[
                      RepaintBoundary(
                        child: TickerMode(
                          enabled: _currentTabIndex == 0,
                          child: CapsuleMachineShell(
                            key: _machineKey,
                            isVisible: _currentTabIndex == 0,
                            onToggleTheme: _handleInkThemeToggle,
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: TickerMode(
                          enabled: _currentTabIndex == 1,
                          child: LedgerPage(
                            isVisible: _currentTabIndex == 1,
                            onToggleTheme: _handleInkThemeToggle,
                            onOpenQuickEntry: _openQuickEntryFromLedger,
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: TickerMode(
                          enabled: _currentTabIndex == 2,
                          child: StatisticsPage(
                            isVisible: _currentTabIndex == 2,
                            onToggleTheme: _handleInkThemeToggle,
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: TickerMode(
                          enabled: _currentTabIndex == 3,
                          child: SettingsPage(
                            isVisible: _currentTabIndex == 3,
                            onSettleFixedBill: (String billId) {
                              _machineKey.currentState
                                  ?.settleFixedBillWithAnimation(billId);
                            },
                            onSelectFinish: _handleSelectFinish,
                            onToggleTheme: _handleInkThemeToggle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                builder: (BuildContext context, Widget? child) {
                  final double t = Curves.easeOutCubic
                      .transform(_tabTransitionController.value);
                  final double dx =
                      (1.0 - t) * _tabSlideOffsetPx * _tabTransitionDirection;
                  final double opacity =
                      (_tabStartOpacity + (1.0 - _tabStartOpacity) * t)
                          .clamp(0.0, 1.0);
                  return Transform.translate(
                    key: const ValueKey<String>('tab_transition_transform'),
                    offset: Offset(dx, 0.0),
                    child: Opacity(
                      key: const ValueKey<String>('tab_transition_opacity'),
                      opacity: opacity,
                      child: child,
                    ),
                  );
                },
              ),
              if (undoAction != null)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: _currentTabIndex == 0 ? 66 : 12,
                  child: _GlobalUndoBanner(
                    key: const ValueKey<String>('global_undo_banner'),
                    manifest: manifest,
                    action: undoAction,
                    duration: _undoBannerDuration,
                    onUndo: _handleUndoPressed,
                    onDismiss: _handleDismissUndo,
                  ),
                ),
            ],
          ),
          bottomNavigationBar: GooeyBottomNavBar(
            manifest: manifest,
            items: _navItems,
            currentIndex: _currentTabIndex,
            onSelectIndex: _selectTab,
          ),
        ),
      ),
    );
  }
}

/// High-contrast floating Undo toast bar shown for 5 seconds after commits,
/// exact entries, fixed-bill settlements, or transaction deletions, with a
/// smooth luminous countdown progress bar along its bottom edge.
class _GlobalUndoBanner extends StatefulWidget {
  const _GlobalUndoBanner({
    required this.manifest,
    required this.action,
    required this.duration,
    required this.onUndo,
    required this.onDismiss,
    super.key,
  });

  final ThemeManifest manifest;
  final UndoableAction action;
  final Duration duration;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  State<_GlobalUndoBanner> createState() => _GlobalUndoBannerState();
}

class _GlobalUndoBannerState extends State<_GlobalUndoBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _countdownController;
  String? _startedActionId;

  @override
  void initState() {
    super.initState();
    _countdownController = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncCountdown(forceRestart: false);
  }

  @override
  void didUpdateWidget(_GlobalUndoBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.action.id != oldWidget.action.id ||
        widget.duration != oldWidget.duration) {
      _syncCountdown(forceRestart: true);
    }
  }

  @override
  void dispose() {
    _countdownController.dispose();
    super.dispose();
  }

  void _syncCountdown({required bool forceRestart}) {
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _startedActionId = widget.action.id;
      _countdownController
        ..stop()
        ..value = 1.0;
      return;
    }
    if (forceRestart || _startedActionId != widget.action.id) {
      _startedActionId = widget.action.id;
      _countdownController
        ..duration = widget.duration
        ..value = 1.0;
      unawaited(_countdownController.reverse(from: 1.0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;
    final Color statusTint =
        widget.action.kind == UndoActionKind.transactionDelete
            ? palette.overspendRed
            : palette.successGreen;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xF521252E) : const Color(0xF5242622),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.10),
            width: 0.9,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.30),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15.2),
          child: Stack(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 9),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: statusTint,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.action.message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      key: const ValueKey<String>('global_undo_button'),
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onUndo,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accentBlue,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          '撤销',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onDismiss,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2.5,
                child: ColoredBox(
                  color: Colors.white.withValues(alpha: 0.08),
                  child: AnimatedBuilder(
                    animation: _countdownController,
                    builder: (BuildContext context, Widget? _) {
                      final double progress =
                          _countdownController.value.clamp(0.0, 1.0);
                      return FractionallySizedBox(
                        key: const ValueKey<String>(
                          'global_undo_countdown_bar',
                        ),
                        alignment: Alignment.centerLeft,
                        widthFactor: progress,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: <Color>[
                                palette.accentBlue,
                                statusTint,
                              ],
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: statusTint.withValues(alpha: 0.48),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
