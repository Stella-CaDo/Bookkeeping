import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/gooey_selection_track.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Callback invoked when the user chooses a calendar `(year, month)`.
typedef YearMonthSelectedCallback = void Function(int year, int month);

/// Compact 3-pill month switcher shared across ① 机台, ② 流水, and ③ 统计.
///
/// Always renders a 3-month sliding window `[prevMonth, activeMonth, nextMonth]`
/// (defaulting to `[上月, 本月, 下月]` on initial load). Tapping left/right
/// jumps immediately to the adjacent month; tapping the active center pill
/// opens [showMonthPickerSheet] to jump to any calendar year & month freely.
class CompactMonthSwitcher extends StatefulWidget {
  /// Creates a [CompactMonthSwitcher].
  const CompactMonthSwitcher({
    required this.manifest,
    required this.windowMonths,
    required this.currentCalendarMonth,
    required this.monthsWithTransactions,
    required this.onSelectYearMonth,
    super.key,
    this.keyPrefix = 'month_tab_',
    this.compact = false,
  }) : assert(
          windowMonths.length == 3,
          'windowMonths must contain [prev, active, next]',
        );

  /// Active theme pack manifest.
  final ThemeManifest manifest;

  /// Three-slot month window `[previous, active, next]`.
  final List<YearMonth> windowMonths;

  /// Reference "this month" (`本月`) used for cross-year labeling and picker shortcuts.
  final YearMonth currentCalendarMonth;

  /// Ledger IDs (`'YYYY-MM'`) containing recorded transactions (dot indicator).
  final Set<String> monthsWithTransactions;

  /// Invoked when the user switches to a target `(year, month)`.
  final YearMonthSelectedCallback onSelectYearMonth;

  /// ValueKey prefix applied to each pill (`'$keyPrefix$index'`).
  final String keyPrefix;

  /// Compact density for narrow screens (`375×667`).
  final bool compact;

  @override
  State<CompactMonthSwitcher> createState() => _CompactMonthSwitcherState();
}

class _CompactMonthSwitcherState extends State<CompactMonthSwitcher>
    with SingleTickerProviderStateMixin {
  static const Duration _slideDuration = Duration(milliseconds: 340);

  late final AnimationController _slideController;
  int _slideFromDirection = 0; // -1 from left slot, +1 from right slot, 0 idle
  int? _pressedIndex;
  YearMonth? _lastTappedTargetMonth;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      vsync: this,
      duration: _slideDuration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(CompactMonthSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    final YearMonth oldActive = oldWidget.windowMonths[1];
    final YearMonth newActive = widget.windowMonths[1];
    if (newActive != oldActive) {
      if (_lastTappedTargetMonth == newActive) {
        _lastTappedTargetMonth = null;
        return;
      }
      _lastTappedTargetMonth = null;
      final int cmp = newActive.compareTo(oldActive);
      if (cmp != 0) {
        _slideFromDirection = cmp > 0 ? 1 : -1;
        _triggerSlide();
      }
    }
  }

  @override
  void dispose() {
    _slideController.dispose();
    super.dispose();
  }

  void _triggerSlide() {
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _slideController.value = 1.0;
      return;
    }
    unawaited(_slideController.forward(from: 0.0));
  }

  void _setPressedIndex(int? index) {
    if (_pressedIndex == index) {
      return;
    }
    setState(() {
      _pressedIndex = index;
    });
  }

  void _handleSlotTap(int index) {
    final YearMonth item = widget.windowMonths[index];
    final YearMonth active = widget.windowMonths[1];
    unawaited(HapticFeedback.selectionClick());
    if (index == 1) {
      unawaited(
        showMonthPickerSheet(
          context,
          manifest: widget.manifest,
          activeMonth: active,
          currentCalendarMonth: widget.currentCalendarMonth,
          monthsWithTransactions: widget.monthsWithTransactions,
          onSelectYearMonth: widget.onSelectYearMonth,
        ),
      );
      return;
    }
    _slideFromDirection = index == 0 ? -1 : 1;
    _lastTappedTargetMonth = item;
    _triggerSlide();
    widget.onSelectYearMonth(item.year, item.month);
  }

  String _pillLabel(YearMonth item, {required bool isSelected}) {
    if (isSelected && item.year != widget.currentCalendarMonth.year) {
      final String shortYear = (item.year % 100).toString().padLeft(2, '0');
      return '$shortYear/${item.month}月';
    }
    return item.monthLabel;
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;
    final bool compact = widget.compact;
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final Widget pillIndicator = IgnorePointer(
      child: DecoratedBox(
        key: const ValueKey<String>('month_switcher_active_pill'),
        decoration: BoxDecoration(
          gradient: palette.isSpecial
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isDark
                      ? (palette.isSilver
                          ? const <Color>[
                              Color(0xFF393F4D),
                              Color(0xFF282D38),
                              Color(0xFF333846),
                            ]
                          : const <Color>[
                              Color(0xFF334080),
                              Color(0xFF232C5C),
                              Color(0xFF2F3A75),
                            ])
                      : <Color>[
                          Colors.white,
                          palette.surfaceElevated,
                          Colors.white,
                        ],
                )
              : null,
          color: isDark ? palette.surfaceElevated : palette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: palette.housingMetallic.withValues(
              alpha: isDark ? 0.72 : 0.62,
            ),
            width: 0.75,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(
                alpha: isDark ? 0.36 : 0.07,
              ),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      ),
    );

    final List<Widget> slots = List<Widget>.generate(
      widget.windowMonths.length,
      (int index) {
        final YearMonth item = widget.windowMonths[index];
        final bool isSelected = index == 1;
        final bool isPressed = _pressedIndex == index;

        return Semantics(
          button: true,
          selected: isSelected,
          label: index == 0
              ? '上月 ${item.monthLabel}'
              : index == 2
                  ? '下月 ${item.monthLabel}'
                  : '当前 ${item.monthLabel}，点击选择任意月份',
          child: GestureDetector(
            key: ValueKey<String>('${widget.keyPrefix}$index'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setPressedIndex(index),
            onTapUp: (_) => _setPressedIndex(null),
            onTapCancel: () => _setPressedIndex(null),
            onTap: () => _handleSlotTap(index),
            child: AnimatedScale(
              scale: isPressed ? 0.92 : 1.0,
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 90),
              curve: Curves.easeOutCubic,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isSelected
                      ? (compact ? 7.0 : 9.0)
                      : (compact ? 4.5 : 5.5),
                  vertical: compact ? 3.5 : 4.0,
                ),
                child: isSelected
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            _pillLabel(item, isSelected: true),
                            style: TextStyle(
                              fontSize: compact ? 11.8 : 12.4,
                              fontWeight: FontWeight.w700,
                              color: palette.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 1.5),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: compact ? 13.0 : 14.0,
                            color: palette.textSecondary,
                          ),
                        ],
                      )
                    : Icon(
                        index == 0
                            ? Icons.chevron_left_rounded
                            : Icons.chevron_right_rounded,
                        size: compact ? 15.0 : 16.0,
                        color: palette.textSecondary.withValues(
                          alpha: isDark ? 0.85 : 0.80,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );

    final track = Container(
      padding: EdgeInsets.all(compact ? 2.5 : 3.0),
      decoration: palette.isSpecial
          ? null
          : BoxDecoration(
              color: palette.housingPrimary,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: palette.housingMetallic.withValues(
                  alpha: isDark ? 0.48 : 0.72,
                ),
                width: 0.75,
              ),
            ),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _slideController,
          builder: (BuildContext context, Widget? _) {
            final List<Color> gooeyColors = palette.isSpecial
                ? (isDark
                    ? (palette.isSilver
                        ? const <Color>[
                            Color(0xFF393F4D),
                            Color(0xFF282D38),
                            Color(0xFF333846),
                          ]
                        : const <Color>[
                            Color(0xFF334080),
                            Color(0xFF232C5C),
                            Color(0xFF2F3A75),
                          ])
                    : <Color>[
                        Colors.white,
                        palette.surfaceElevated,
                        Colors.white,
                      ])
                : <Color>[
                    isDark ? palette.surfaceElevated : palette.surface,
                    isDark
                        ? Color.lerp(palette.surfaceElevated, Colors.black, 0.14)!
                        : Color.lerp(palette.surface, palette.housingPrimary, 0.30)!,
                  ];
            return _SlidingPillRow(
              slideDirection: _slideFromDirection,
              progress: _slideController.value,
              gooeyFillColors: gooeyColors,
              gooeyBorderColor: palette.housingMetallic.withValues(
                alpha: isDark ? 0.72 : 0.62,
              ),
              gooeyShadowColor: Colors.black.withValues(
                alpha: isDark ? 0.36 : 0.08,
              ),
              gooeySheenAlpha: isDark ? 0.10 : 0.42,
              children: <Widget>[
                pillIndicator,
                ...slots,
              ],
            );
          },
        ),
      ),
    );
    return palette.isSpecial
        ? FinishPanel(palette: palette, radius: 10, child: track)
        : track;
  }
}

/// Custom intrinsic-sizing 3-slot row that lays out the elevated active pill
/// behind all 3 slots and smoothly springs it from slot `0` or slot `2` into
/// center slot `1` without duplicating any text nodes.
class _SlidingPillRow extends MultiChildRenderObjectWidget {
  const _SlidingPillRow({
    required this.slideDirection,
    required this.progress,
    required this.gooeyFillColors,
    required this.gooeyBorderColor,
    required this.gooeyShadowColor,
    required this.gooeySheenAlpha,
    required super.children,
  });

  final int slideDirection;
  final double progress;
  final List<Color> gooeyFillColors;
  final Color gooeyBorderColor;
  final Color gooeyShadowColor;
  final double gooeySheenAlpha;

  @override
  _RenderSlidingPillRow createRenderObject(BuildContext context) {
    return _RenderSlidingPillRow(
      slideDirection: slideDirection,
      progress: progress,
      gooeyFillColors: gooeyFillColors,
      gooeyBorderColor: gooeyBorderColor,
      gooeyShadowColor: gooeyShadowColor,
      gooeySheenAlpha: gooeySheenAlpha,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSlidingPillRow renderObject,
  ) {
    renderObject
      ..slideDirection = slideDirection
      ..progress = progress
      ..gooeyFillColors = gooeyFillColors
      ..gooeyBorderColor = gooeyBorderColor
      ..gooeyShadowColor = gooeyShadowColor
      ..gooeySheenAlpha = gooeySheenAlpha;
  }
}

class _SlidingPillParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSlidingPillRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SlidingPillParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SlidingPillParentData> {
  _RenderSlidingPillRow({
    required int slideDirection,
    required double progress,
    required List<Color> gooeyFillColors,
    required Color gooeyBorderColor,
    required Color gooeyShadowColor,
    required double gooeySheenAlpha,
  })  : _slideDirection = slideDirection,
        _progress = progress,
        _gooeyFillColors = gooeyFillColors,
        _gooeyBorderColor = gooeyBorderColor,
        _gooeyShadowColor = gooeyShadowColor,
        _gooeySheenAlpha = gooeySheenAlpha;

  int _slideDirection;
  double _progress;
  List<Color> _gooeyFillColors;
  Color _gooeyBorderColor;
  Color _gooeyShadowColor;
  double _gooeySheenAlpha;
  Rect _fromRect = Rect.zero;
  Rect _toRect = Rect.zero;

  set slideDirection(int value) {
    if (_slideDirection == value) {
      return;
    }
    _slideDirection = value;
    markNeedsLayout();
  }

  set progress(double value) {
    if (_progress == value) {
      return;
    }
    _progress = value;
    markNeedsLayout();
  }

  set gooeyFillColors(List<Color> value) {
    _gooeyFillColors = value;
    markNeedsPaint();
  }

  set gooeyBorderColor(Color value) {
    if (_gooeyBorderColor == value) return;
    _gooeyBorderColor = value;
    markNeedsPaint();
  }

  set gooeyShadowColor(Color value) {
    if (_gooeyShadowColor == value) return;
    _gooeyShadowColor = value;
    markNeedsPaint();
  }

  set gooeySheenAlpha(double value) {
    if (_gooeySheenAlpha == value) return;
    _gooeySheenAlpha = value;
    markNeedsPaint();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SlidingPillParentData) {
      child.parentData = _SlidingPillParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    double total = 0.0;
    RenderBox? child = firstChild;
    if (child != null) {
      child = childAfter(child); // skip background pill
    }
    while (child != null) {
      total += child.getMinIntrinsicWidth(height);
      child = childAfter(child);
    }
    return total;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    double total = 0.0;
    RenderBox? child = firstChild;
    if (child != null) {
      child = childAfter(child); // skip background pill
    }
    while (child != null) {
      total += child.getMaxIntrinsicWidth(height);
      child = childAfter(child);
    }
    return total;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    double maxHeight = 0.0;
    RenderBox? child = firstChild;
    if (child != null) {
      child = childAfter(child);
    }
    while (child != null) {
      maxHeight = math.max(maxHeight, child.getMinIntrinsicHeight(width));
      child = childAfter(child);
    }
    return maxHeight;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    double maxHeight = 0.0;
    RenderBox? child = firstChild;
    if (child != null) {
      child = childAfter(child);
    }
    while (child != null) {
      maxHeight = math.max(maxHeight, child.getMaxIntrinsicHeight(width));
      child = childAfter(child);
    }
    return maxHeight;
  }

  @override
  void performLayout() {
    final RenderBox? pill = firstChild;
    final RenderBox? slot0 = pill != null ? childAfter(pill) : null;
    final RenderBox? slot1 = slot0 != null ? childAfter(slot0) : null;
    final RenderBox? slot2 = slot1 != null ? childAfter(slot1) : null;

    if (pill == null || slot0 == null || slot1 == null || slot2 == null) {
      size = constraints.smallest;
      return;
    }

    final BoxConstraints slotConstraints = BoxConstraints(
      maxHeight: constraints.maxHeight,
    );
    slot0.layout(slotConstraints, parentUsesSize: true);
    slot1.layout(slotConstraints, parentUsesSize: true);
    slot2.layout(slotConstraints, parentUsesSize: true);

    final double w0 = slot0.size.width;
    final double w1 = slot1.size.width;
    final double w2 = slot2.size.width;
    final double totalWidth = w0 + w1 + w2;
    final double maxHeight = math.max(
      slot0.size.height,
      math.max(slot1.size.height, slot2.size.height),
    );

    (slot0.parentData! as _SlidingPillParentData).offset = Offset(
      0.0,
      (maxHeight - slot0.size.height) * 0.5,
    );
    (slot1.parentData! as _SlidingPillParentData).offset = Offset(
      w0,
      (maxHeight - slot1.size.height) * 0.5,
    );
    (slot2.parentData! as _SlidingPillParentData).offset = Offset(
      w0 + w1,
      (maxHeight - slot2.size.height) * 0.5,
    );

    _toRect = Rect.fromLTWH(w0, 0.0, w1, maxHeight);
    _fromRect = _slideDirection < 0
        ? Rect.fromLTWH(0.0, 0.0, w0, maxHeight)
        : Rect.fromLTWH(w0 + w1, 0.0, w2, maxHeight);

    final double pillW;
    final double pillX;
    if (_slideDirection == 0 || _progress >= 1.0) {
      pillW = w1;
      pillX = w0;
    } else {
      final GooeyRectGeometry geo = GooeyRectGeometry.computeRectTransition(
        fromRect: _fromRect,
        toRect: _toRect,
        t: _progress.clamp(0.0, 1.0),
        cornerRadius: 8.0,
        peakSigma: 3.6,
      );
      pillW = geo.mainRect.width.clamp(16.0, totalWidth);
      pillX = geo.mainRect.left.clamp(0.0, math.max(0.0, totalWidth - pillW));
    }

    pill.layout(
      BoxConstraints.tightFor(width: pillW, height: maxHeight),
      parentUsesSize: true,
    );
    (pill.parentData! as _SlidingPillParentData).offset = Offset(pillX, 0.0);

    size = constraints.constrain(Size(totalWidth, maxHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final bool isAnimatingGooey =
        _slideDirection != 0 && _progress > 0.0 && _progress < 1.0;
    if (!isAnimatingGooey) {
      defaultPaint(context, offset);
      return;
    }
    // Paint viscous gooey stretch-and-snap liquid pill behind the 3 slots.
    final GooeyRectGeometry geo = GooeyRectGeometry.computeRectTransition(
      fromRect: _fromRect,
      toRect: _toRect,
      t: _progress.clamp(0.0, 1.0),
      cornerRadius: 8.0,
      peakSigma: 3.6,
    );
    context.canvas.save();
    context.canvas.translate(offset.dx, offset.dy);
    GooeyLiquidPainter(
      geometry: geo,
      fillColors: _gooeyFillColors,
      borderColor: _gooeyBorderColor,
      shadowColor: _gooeyShadowColor,
      borderWidth: 0.75,
      sheenAlpha: _gooeySheenAlpha,
      shadowBlur: 4.5,
      shadowOffsetY: 1.0,
    ).paint(context.canvas, size);
    context.canvas.restore();

    // Paint foreground slots (skip static pill child while gooey pass is active).
    RenderBox? child = firstChild;
    if (child != null) {
      child = childAfter(child);
    }
    while (child != null) {
      final _SlidingPillParentData pd =
          child.parentData! as _SlidingPillParentData;
      context.paintChild(child, pd.offset + offset);
      child = pd.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}

/// Opens a frosted modal bottom sheet allowing the user to select any calendar
/// year and month, or jump directly to `上月` / `本月` / `下月`.
Future<void> showMonthPickerSheet(
  BuildContext context, {
  required ThemeManifest manifest,
  required YearMonth activeMonth,
  required YearMonth currentCalendarMonth,
  required Set<String> monthsWithTransactions,
  required YearMonthSelectedCallback onSelectYearMonth,
}) {
  return showCapsuleModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (BuildContext sheetContext) {
      return _MonthPickerSheet(
        manifest: manifest,
        activeMonth: activeMonth,
        currentCalendarMonth: currentCalendarMonth,
        monthsWithTransactions: monthsWithTransactions,
        onSelectYearMonth: (int year, int month) {
          Navigator.of(sheetContext).pop();
          onSelectYearMonth(year, month);
        },
      );
    },
  );
}

class _MonthPickerSheet extends StatefulWidget {
  const _MonthPickerSheet({
    required this.manifest,
    required this.activeMonth,
    required this.currentCalendarMonth,
    required this.monthsWithTransactions,
    required this.onSelectYearMonth,
  });

  final ThemeManifest manifest;
  final YearMonth activeMonth;
  final YearMonth currentCalendarMonth;
  final Set<String> monthsWithTransactions;
  final YearMonthSelectedCallback onSelectYearMonth;

  @override
  State<_MonthPickerSheet> createState() => _MonthPickerSheetState();
}

class _MonthPickerSheetState extends State<_MonthPickerSheet> {
  static const int _minYear = 2000;
  static const int _maxYear = 2100;

  late int _displayYear;

  @override
  void initState() {
    super.initState();
    _displayYear = widget.activeMonth.year;
  }

  void _stepYear(int delta) {
    final int next = (_displayYear + delta).clamp(_minYear, _maxYear);
    if (next == _displayYear) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _displayYear = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;
    final YearMonth prevCal = widget.currentCalendarMonth.shift(-1);
    final YearMonth curCal = widget.currentCalendarMonth;
    final YearMonth nextCal = widget.currentCalendarMonth.shift(1);
    final Color recessedBg =
        isDark ? palette.housingPrimary : palette.surfaceElevated;
    final Color insetTrackBg = palette.housingPrimary;
    final Color borderColor =
        palette.housingMetallic.withValues(alpha: isDark ? 0.50 : 0.75);

    return Container(
      key: const ValueKey<String>('month_picker_sheet'),
      decoration: finishModalSheetDecoration(palette, isDark: isDark),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FinishSheetTopAccent(palette: palette, isDark: isDark),
            if (palette.isSpecial) const SizedBox(height: 6),
            // Grab handle
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.housingMetallic.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Header row
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '选择月份',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                if (widget.activeMonth != curCal)
                  GestureDetector(
                    key: const ValueKey<String>('month_picker_back_to_current'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      unawaited(HapticFeedback.selectionClick());
                      widget.onSelectYearMonth(curCal.year, curCal.month);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? palette.surfaceElevated
                            : palette.housingPrimary,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: borderColor,
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        '回到本月',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 30,
                  height: 30,
                  child: IconButton(
                    tooltip: '关闭',
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? palette.surfaceElevated
                          : palette.housingPrimary,
                      foregroundColor: palette.textSecondary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Quick shortcuts: 上月 / 本月 / 下月
            Row(
              children: <Widget>[
                _QuickJumpChip(
                  key: const ValueKey<String>('month_picker_jump_prev'),
                  label: '上月',
                  subLabel: '${prevCal.month}月',
                  selected: widget.activeMonth == prevCal,
                  manifest: widget.manifest,
                  onTap: () =>
                      widget.onSelectYearMonth(prevCal.year, prevCal.month),
                ),
                const SizedBox(width: 8),
                _QuickJumpChip(
                  key: const ValueKey<String>('month_picker_jump_current'),
                  label: '本月',
                  subLabel: '${curCal.month}月',
                  selected: widget.activeMonth == curCal,
                  manifest: widget.manifest,
                  onTap: () =>
                      widget.onSelectYearMonth(curCal.year, curCal.month),
                ),
                const SizedBox(width: 8),
                _QuickJumpChip(
                  key: const ValueKey<String>('month_picker_jump_next'),
                  label: '下月',
                  subLabel: '${nextCal.month}月',
                  selected: widget.activeMonth == nextCal,
                  manifest: widget.manifest,
                  onTap: () =>
                      widget.onSelectYearMonth(nextCal.year, nextCal.month),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Year stepper bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: insetTrackBg,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: borderColor.withValues(alpha: 0.75),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 34,
                    height: 32,
                    child: IconButton(
                      key: const ValueKey<String>('month_picker_prev_year'),
                      tooltip: '上一年',
                      padding: EdgeInsets.zero,
                      onPressed:
                          _displayYear > _minYear ? () => _stepYear(-1) : null,
                      icon: Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        '$_displayYear 年',
                        key: const ValueKey<String>('month_picker_year_label'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 34,
                    height: 32,
                    child: IconButton(
                      key: const ValueKey<String>('month_picker_next_year'),
                      tooltip: '下一年',
                      padding: EdgeInsets.zero,
                      onPressed:
                          _displayYear < _maxYear ? () => _stepYear(1) : null,
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 4×3 Month grid
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 12,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.65,
              ),
              itemBuilder: (BuildContext context, int index) {
                final int month = index + 1;
                final YearMonth cell = YearMonth(_displayYear, month);
                final bool isSelected = cell == widget.activeMonth;
                final bool isCurrent = cell == curCal;
                final bool hasRecords =
                    widget.monthsWithTransactions.contains(cell.ledgerId);

                return GestureDetector(
                  key: ValueKey<String>(
                    'month_picker_cell_${_displayYear}_$month',
                  ),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    unawaited(HapticFeedback.selectionClick());
                    widget.onSelectYearMonth(_displayYear, month);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? (isDark
                              ? palette.surfaceElevated
                              : palette.textPrimary)
                          : isCurrent
                              ? (isDark
                                  ? palette.surfaceElevated
                                      .withValues(alpha: 0.45)
                                  : palette.housingPrimary)
                              : recessedBg,
                      borderRadius: BorderRadius.circular(12),
                      border: isSelected
                          ? Border.all(
                              color: isDark
                                  ? Color.lerp(
                                      palette.housingMetallic,
                                      palette.textPrimary,
                                      0.45,
                                    )!
                                  : palette.textPrimary,
                              width: isDark ? 1.25 : 1.0,
                            )
                          : isCurrent
                              ? Border.all(
                                  color: palette.housingMetallic.withValues(
                                    alpha: isDark ? 0.85 : 0.95,
                                  ),
                                  width: 1.05,
                                )
                              : Border.all(
                                  color: palette.housingMetallic.withValues(
                                    alpha: isDark ? 0.30 : 0.48,
                                  ),
                                  width: 0.75,
                                ),
                      boxShadow: isSelected
                          ? <BoxShadow>[
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.36 : 0.14,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          '$month月',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected || isCurrent
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: isSelected
                                ? (isDark
                                    ? palette.textPrimary
                                    : palette.surface)
                                : palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        if (isCurrent)
                          Text(
                            '本月',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? (isDark
                                      ? palette.successGreen
                                      : palette.surface.withValues(alpha: 0.86))
                                  : palette.successGreen,
                            ),
                          )
                        else if (hasRecords)
                          Container(
                            width: 4.5,
                            height: 4.5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? (isDark
                                      ? palette.accentBlue
                                      : palette.surface.withValues(alpha: 0.85))
                                  : palette.textSecondary
                                      .withValues(alpha: 0.62),
                            ),
                          )
                        else
                          const SizedBox(height: 4.5),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              '圆点表示已有记账记录 · 选择任意新月份将自动沿用当前预算模板',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickJumpChip extends StatelessWidget {
  const _QuickJumpChip({
    required this.label,
    required this.subLabel,
    required this.selected,
    required this.manifest,
    required this.onTap,
    super.key,
  });

  final String label;
  final String subLabel;
  final bool selected;
  final ThemeManifest manifest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? palette.surfaceElevated : palette.textPrimary)
                : (isDark ? palette.housingPrimary : palette.surfaceElevated),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? (isDark
                      ? Color.lerp(
                          palette.housingMetallic,
                          palette.textPrimary,
                          0.45,
                        )!
                      : palette.textPrimary)
                  : palette.housingMetallic.withValues(
                      alpha: isDark ? 0.42 : 0.68,
                    ),
              width: selected ? 1.1 : 0.85,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? (isDark ? palette.textPrimary : palette.surface)
                      : palette.textPrimary,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                subLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? (isDark
                          ? palette.textSecondary
                          : palette.surface.withValues(alpha: 0.80))
                      : palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
