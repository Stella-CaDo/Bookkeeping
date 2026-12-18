import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/ledger_analytics.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/capsule_rack_painter.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/split_flap_header.dart';
import 'package:capsule_ledger/features/statistics/widgets/stats_motion.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:capsule_ledger/shared/widgets/month_switcher.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// ③ 统计 — Multi-module monthly analytics dashboard powered by
/// [LedgerAnalytics] and crisp `CustomPainter` vector charts.
class StatisticsPage extends ConsumerStatefulWidget {
  /// Creates a [StatisticsPage].
  const StatisticsPage({
    super.key,
    this.onToggleTheme,
    this.isVisible = true,
  });

  /// Invoked with the top-right theme button's global center for Ink Drop flip.
  final ValueChanged<Offset>? onToggleTheme;

  /// Whether this tab is currently active/visible on screen. When hosted inside
  /// an `IndexedStack`, chart entrance animations stay paused until `true`.
  final bool isVisible;

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  static const LedgerAnalytics _analytics = LedgerAnalytics();

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();

  int _lastMonthIndex = -1;
  String? _selectedSliceCategoryId;
  int? _selectedDay;
  bool _isMoreAnalyticsExpanded = false;

  // Memoized analytics report cache to skip recomputation on chart selection /
  // theme switches / panel expansion.
  List<MonthlyBudgetSnapshot>? _cachedReportMonths;
  int _cachedReportMonthIndex = -1;
  DateTime? _cachedReportRefDate;
  MonthlyAnalyticsReport? _cachedReport;
  Widget? _cachedBuiltTree;

  MonthlyAnalyticsReport _resolveReport({
    required List<MonthlyBudgetSnapshot> months,
    required int activeMonthIndex,
    required DateTime referenceDate,
  }) {
    if (_cachedReport != null &&
        identical(_cachedReportMonths, months) &&
        _cachedReportMonthIndex == activeMonthIndex &&
        _cachedReportRefDate == referenceDate) {
      return _cachedReport!;
    }
    final MonthlyAnalyticsReport built = _analytics.buildFullReport(
      months: months,
      activeMonthIndex: activeMonthIndex,
      referenceDate: referenceDate,
    );
    _cachedReportMonths = months;
    _cachedReportMonthIndex = activeMonthIndex;
    _cachedReportRefDate = referenceDate;
    _cachedReport = built;
    return built;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _syncSelectionForMonth(int activeMonthIndex) {
    if (_lastMonthIndex != activeMonthIndex) {
      _lastMonthIndex = activeMonthIndex;
      _selectedSliceCategoryId = null;
      _selectedDay = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isVisible) {
      return _cachedBuiltTree ?? const SizedBox.shrink();
    }
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final ({
      List<MonthlyBudgetSnapshot> months,
      int activeMonthIndex,
      DateTime referenceDate,
    }) committed = ref.watch(
      stage1MachineControllerProvider.select(
        (Stage1MachineState s) => (
          months: s.months,
          activeMonthIndex: s.activeMonthIndex,
          referenceDate: s.referenceDate,
        ),
      ),
    );
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    final ThemePalette palette = manifest.palette;

    _syncSelectionForMonth(committed.activeMonthIndex);

    final MonthlyBudgetSnapshot snapshot =
        committed.months[committed.activeMonthIndex];
    final MonthlyBudgetSnapshot? previousSnapshot =
        committed.activeMonthIndex > 0
            ? committed.months[committed.activeMonthIndex - 1]
            : null;
    final MonthlyAnalyticsReport report = _resolveReport(
      months: committed.months,
      activeMonthIndex: committed.activeMonthIndex,
      referenceDate: committed.referenceDate,
    );

    final YearMonth activeYearMonth = YearMonth(snapshot.year, snapshot.month);
    final List<YearMonth> quickWindowMonths = <YearMonth>[
      activeYearMonth.shift(-1),
      activeYearMonth,
      activeYearMonth.shift(1),
    ];
    final YearMonth currentCalendarMonth = YearMonth(
      committed.referenceDate.year,
      committed.referenceDate.month,
    );
    final Set<String> monthsWithTransactions = <String>{
      for (final MonthlyBudgetSnapshot month in committed.months)
        if (month.transactions.isNotEmpty) month.ledgerId,
    };

    final CategorySpendSlice? selectedSlice = _resolveSelectedSlice(
      report.categorySlices,
    );
    final DailySpendPoint? selectedDailyPoint = _resolveSelectedDailyPoint(
      report.dailySeries,
      report.peakDailyPoint,
    );
    final bool isCompact = MediaQuery.sizeOf(context).height < 730.0;
    final String resetToken = snapshot.ledgerId;

    return _cachedBuiltTree = ColoredBox(
      color: palette.isSpecial ? Colors.transparent : palette.background,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 10 : 12,
                isCompact ? 4 : 8,
                isCompact ? 10 : 12,
                8,
              ),
              child: _StatisticsTopBar(
                manifest: manifest,
                title: snapshot.year == committed.referenceDate.year
                    ? '${snapshot.month}月统计'
                    : '${snapshot.year % 100}年${snapshot.month}月统计',
                windowMonths: quickWindowMonths,
                currentCalendarMonth: currentCalendarMonth,
                monthsWithTransactions: monthsWithTransactions,
                compact: isCompact,
                onSelectYearMonth: controller.selectYearMonth,
                onToggleTheme: widget.onToggleTheme,
              ),
            ),
            Expanded(
              child: ColoredBox(
                key: _viewportKey,
                color: Colors.transparent,
                child: ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 112),
                  children: <Widget>[
                    // ─────────────────────────────────────────────────────────
                    // Core 1 (Image 2 Top): 本月剩余可用（胶囊翻页牌 + 三列汇总）
                    // ─────────────────────────────────────────────────────────
                    ViewportRevealCard(
                      viewportKey: _viewportKey,
                      scrollListenable: _scrollController,
                      isPageVisible: widget.isVisible,
                      resetToken: resetToken,
                      duration: const Duration(milliseconds: 820),
                      builder: (BuildContext context, double progress) {
                        return _Tier1RemainingHeroCard(
                          key: const ValueKey<String>('stats_tier1_hero'),
                          manifest: manifest,
                          month: snapshot.month,
                          report: report,
                          revealProgress: progress,
                          isPageVisible: widget.isVisible,
                          resetToken: resetToken,
                        );
                      },
                    ),
                    const SizedBox(height: 14),

                    // ─────────────────────────────────────────────────────────
                    // Core 2 (Image 2 Middle): 消费节奏（分段立体胶囊进度条）
                    // ─────────────────────────────────────────────────────────
                    ViewportRevealCard(
                      viewportKey: _viewportKey,
                      scrollListenable: _scrollController,
                      isPageVisible: widget.isVisible,
                      resetToken: resetToken,
                      leadInFraction: 0.05,
                      builder: (BuildContext context, double progress) {
                        return _ConsumptionPaceCard(
                          key: const ValueKey<String>('stats_card_pace'),
                          manifest: manifest,
                          report: report,
                          revealProgress: progress,
                          isPageVisible: widget.isVisible,
                          resetToken: resetToken,
                        );
                      },
                    ),
                    const SizedBox(height: 14),

                    // ─────────────────────────────────────────────────────────
                    // Core 3 (Image 2 Bottom): 分类支出（3D 果冻环形图 + 胶囊明细）
                    // ─────────────────────────────────────────────────────────
                    ViewportRevealCard(
                      viewportKey: _viewportKey,
                      scrollListenable: _scrollController,
                      isPageVisible: widget.isVisible,
                      resetToken: resetToken,
                      duration: const Duration(milliseconds: 960),
                      builder: (BuildContext context, double progress) {
                        return _CategoryShareCard(
                          key: const ValueKey<String>(
                            'stats_card_category_share',
                          ),
                          manifest: manifest,
                          slices: report.categorySlices,
                          totalSpent: report.budgetExecution.actualSpent,
                          transactionCount: report.activeTransactionCount,
                          selectedSlice: selectedSlice,
                          revealProgress: progress,
                          isPageVisible: widget.isVisible,
                          resetToken: resetToken,
                          onSelectCategory: (String? categoryId) {
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _selectedSliceCategoryId =
                                  _selectedSliceCategoryId == categoryId
                                      ? null
                                      : categoryId;
                            });
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 14),

                    // ─────────────────────────────────────────────────────────
                    // Core 4: 每日消费趋势 & 最大单笔支出（核心 4 卡收尾）
                    // ─────────────────────────────────────────────────────────
                    ViewportRevealCard(
                      viewportKey: _viewportKey,
                      scrollListenable: _scrollController,
                      isPageVisible: widget.isVisible,
                      resetToken: resetToken,
                      duration: const Duration(milliseconds: 960),
                      builder: (BuildContext context, double progress) {
                        return _DailySpendCard(
                          key: const ValueKey<String>('stats_card_daily'),
                          manifest: manifest,
                          month: snapshot.month,
                          dailySeries: report.dailySeries,
                          peakPoint: report.peakDailyPoint,
                          selectedPoint: selectedDailyPoint,
                          largestExpense: report.largestExpense,
                          largestExpenseCategory: report.largestExpenseCategory,
                          revealProgress: progress,
                          isPageVisible: widget.isVisible,
                          resetToken: resetToken,
                          onSelectDay: (int day) {
                            if (_selectedDay == day) {
                              return;
                            }
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _selectedDay = day;
                            });
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // ─────────────────────────────────────────────────────────
                    // 可折叠「更多深度分析」（默认收起，保持首屏清爽不臃肿）
                    // ─────────────────────────────────────────────────────────
                    _MoreAnalyticsToggleBar(
                      key: const ValueKey<String>(
                        'stats_more_analytics_toggle',
                      ),
                      manifest: manifest,
                      expanded: _isMoreAnalyticsExpanded,
                      onToggle: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _isMoreAnalyticsExpanded = !_isMoreAnalyticsExpanded;
                        });
                      },
                    ),
                    if (_isMoreAnalyticsExpanded) ...<Widget>[
                      const SizedBox(height: 12),

                      // 上月同期对比
                      ViewportRevealCard(
                        viewportKey: _viewportKey,
                        scrollListenable: _scrollController,
                        isPageVisible: widget.isVisible,
                        resetToken: resetToken,
                        duration: const Duration(milliseconds: 900),
                        leadInFraction: 0.06,
                        builder: (BuildContext context, double progress) {
                          return _MonthOverMonthCard(
                            key: const ValueKey<String>('stats_card_mom'),
                            manifest: manifest,
                            currentMonth: snapshot.month,
                            previousMonth: previousSnapshot?.month,
                            report: report,
                            revealProgress: progress,
                            isPageVisible: widget.isVisible,
                            resetToken: resetToken,
                          );
                        },
                      ),
                      const SizedBox(height: 14),

                      // 分类预算进度与超支分类
                      ViewportRevealCard(
                        viewportKey: _viewportKey,
                        scrollListenable: _scrollController,
                        isPageVisible: widget.isVisible,
                        resetToken: resetToken,
                        duration: const Duration(milliseconds: 940),
                        builder: (BuildContext context, double progress) {
                          return _BudgetExecutionCard(
                            key: const ValueKey<String>('stats_card_budget'),
                            manifest: manifest,
                            execution: report.budgetExecution,
                            overspentCategories: report.overspentCategories,
                            revealProgress: progress,
                            isPageVisible: widget.isVisible,
                            resetToken: resetToken,
                          );
                        },
                      ),
                      const SizedBox(height: 14),

                      // 月度消费趋势
                      ViewportRevealCard(
                        viewportKey: _viewportKey,
                        scrollListenable: _scrollController,
                        isPageVisible: widget.isVisible,
                        resetToken: resetToken,
                        duration: const Duration(milliseconds: 1000),
                        builder: (BuildContext context, double progress) {
                          return _MonthlyTrendCard(
                            key: const ValueKey<String>(
                              'stats_card_monthly_trend',
                            ),
                            manifest: manifest,
                            trendPoints: report.monthlyTrend,
                            activeMonthIndex: committed.activeMonthIndex,
                            activeBudget: snapshot.totalBudget,
                            revealProgress: progress,
                            isPageVisible: widget.isVisible,
                            resetToken: resetToken,
                            onSelectMonth: (int index) {
                              unawaited(HapticFeedback.selectionClick());
                              controller.switchMonth(index);
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 14),

                      // 固定支出占比
                      ViewportRevealCard(
                        viewportKey: _viewportKey,
                        scrollListenable: _scrollController,
                        isPageVisible: widget.isVisible,
                        resetToken: resetToken,
                        builder: (BuildContext context, double progress) {
                          return _FixedExpenseRatioCard(
                            key: const ValueKey<String>(
                              'stats_card_fixed_ratio',
                            ),
                            manifest: manifest,
                            breakdown: report.fixedExpenseBreakdown,
                            revealProgress: progress,
                            isPageVisible: widget.isVisible,
                            resetToken: resetToken,
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  CategorySpendSlice? _resolveSelectedSlice(List<CategorySpendSlice> slices) {
    if (_selectedSliceCategoryId == null) {
      return null;
    }
    for (final CategorySpendSlice slice in slices) {
      if (slice.category.id == _selectedSliceCategoryId) {
        return slice;
      }
    }
    return null;
  }

  DailySpendPoint? _resolveSelectedDailyPoint(
    List<DailySpendPoint> series,
    DailySpendPoint? peakPoint,
  ) {
    if (series.isEmpty) {
      return null;
    }
    if (_selectedDay != null) {
      for (final DailySpendPoint point in series) {
        if (point.day == _selectedDay) {
          return point;
        }
      }
    }
    if (peakPoint != null) {
      return peakPoint;
    }
    return series.last;
  }
}

class _StatisticsTopBar extends StatelessWidget {
  const _StatisticsTopBar({
    required this.manifest,
    required this.title,
    required this.windowMonths,
    required this.currentCalendarMonth,
    required this.monthsWithTransactions,
    required this.compact,
    required this.onSelectYearMonth,
    this.onToggleTheme,
  });

  final ThemeManifest manifest;
  final String title;
  final List<YearMonth> windowMonths;
  final YearMonth currentCalendarMonth;
  final Set<String> monthsWithTransactions;
  final bool compact;
  final YearMonthSelectedCallback onSelectYearMonth;
  final ValueChanged<Offset>? onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;

    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 16 : 18,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: palette.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 6),
        CompactMonthSwitcher(
          manifest: manifest,
          windowMonths: windowMonths,
          currentCalendarMonth: currentCalendarMonth,
          monthsWithTransactions: monthsWithTransactions,
          onSelectYearMonth: onSelectYearMonth,
          keyPrefix: 'stats_month_tab_',
          compact: compact,
        ),
        if (onToggleTheme != null) ...<Widget>[
          const SizedBox(width: 6),
          InkThemeToggleButton(
            key: const ValueKey<String>('stats_theme_toggle_button'),
            manifest: manifest,
            size: compact ? 30 : 32,
            onToggleFromOrigin: onToggleTheme!,
          ),
        ],
      ],
    );
  }
}

class _MoreAnalyticsToggleBar extends StatelessWidget {
  const _MoreAnalyticsToggleBar({
    required this.manifest,
    required this.expanded,
    required this.onToggle,
    super.key,
  });

  final ThemeManifest manifest;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final Widget bar = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.insights_rounded,
            size: 16,
            color: palette.accentBlue,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  expanded ? '收起更多深度分析' : '展开更多深度分析',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                Text(
                  '上月对比 · 分类进度 · 月度趋势 · 固定占比',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          AnimatedRotation(
            turns: expanded ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      expanded: expanded,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: palette.isSpecial
            ? FinishPanel(
                palette: palette,
                radius: palette.isSilver ? 11 : 16,
                child: bar,
              )
            : Container(
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: palette.housingMetallic
                        .withValues(alpha: isDark ? 0.40 : 0.65),
                    width: 0.85,
                  ),
                ),
                child: bar,
              ),
      ),
    );
  }
}

/// Tactile 3D warm-cream ceramic (light) / sculpted obsidian (dark) card
/// surface shared across all Statistics cards to match Image 2 1:1.
class _TactileCreamCard extends StatelessWidget {
  const _TactileCreamCard({
    required this.palette,
    required this.isDark,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 18),
    this.radius = 24.0,
    this.isSecondary = false,
    this.borderOverride,
  });

  final ThemePalette palette;
  final bool isDark;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool isSecondary;
  final Color? borderOverride;

  @override
  Widget build(BuildContext context) {
    if (palette.isSpecial) {
      return FinishPanel(
        palette: palette,
        radius: palette.isSilver ? 12 : 17,
        child: Padding(
          padding: padding,
          child: child,
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.45, 1.0],
          colors: isDark
              ? (isSecondary
                  ? const <Color>[
                      Color(0xFF221E23),
                      Color(0xFF1C191D),
                      Color(0xFF161418),
                    ]
                  : const <Color>[
                      Color(0xFF282429),
                      Color(0xFF201D21),
                      Color(0xFF181519),
                    ])
              : (isSecondary
                  ? const <Color>[
                      Color(0xFFFFFAF3),
                      Color(0xFFFBF2E6),
                      Color(0xFFF4E7D8),
                    ]
                  : const <Color>[
                      Color(0xFFFFFBF5),
                      Color(0xFFFDF3E6),
                      Color(0xFFF6E9D9),
                    ]),
        ),
        border: Border.all(
          color: borderOverride ??
              (isDark
                  ? const Color(0xFFF3E2D2)
                      .withValues(alpha: isSecondary ? 0.08 : 0.12)
                  : Colors.white.withValues(alpha: isSecondary ? 0.80 : 0.94)),
          width: isDark ? 0.95 : 1.2,
        ),
        boxShadow: isDark
            ? <BoxShadow>[
                BoxShadow(
                  color:
                      Colors.black.withValues(alpha: isSecondary ? 0.34 : 0.54),
                  blurRadius: isSecondary ? 14 : 22,
                  offset: Offset(0, isSecondary ? 5 : 9),
                  spreadRadius: -2,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF8B6443)
                      .withValues(alpha: isSecondary ? 0.10 : 0.16),
                  blurRadius: isSecondary ? 14 : 22,
                  offset: Offset(0, isSecondary ? 5 : 9),
                  spreadRadius: -3,
                ),
                BoxShadow(
                  color: const Color(0xFF6E4E33)
                      .withValues(alpha: isSecondary ? 0.05 : 0.08),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.78),
                  blurRadius: 4,
                  offset: const Offset(0, -1.5),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: <Widget>[
            // Soft luminous top ceramic rim catch-light.
            Positioned(
              top: 0,
              left: 18,
              right: 18,
              height: 1.5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0.0),
                        Colors.white.withValues(
                          alpha: isDark
                              ? (isSecondary ? 0.10 : 0.16)
                              : (isSecondary ? 0.72 : 0.96),
                        ),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsCardShell extends StatelessWidget {
  const _StatsCardShell({
    required this.manifest,
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
    this.isSecondary = false,
  });

  final ThemeManifest manifest;
  final String title;
  final IconData icon;
  final Widget? trailing;
  final Widget child;
  final bool isSecondary;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return _TactileCreamCard(
      palette: palette,
      isDark: isDark,
      isSecondary: isSecondary,
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isSecondary
                        ? <Color>[
                            palette.textSecondary.withValues(
                              alpha: isDark ? 0.20 : 0.12,
                            ),
                            palette.textSecondary.withValues(
                              alpha: isDark ? 0.10 : 0.05,
                            ),
                          ]
                        : <Color>[
                            palette.accentBlue.withValues(
                              alpha: isDark ? 0.26 : 0.16,
                            ),
                            palette.accentBlue.withValues(
                              alpha: isDark ? 0.12 : 0.07,
                            ),
                          ],
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (isSecondary
                            ? palette.textSecondary
                            : palette.accentBlue)
                        .withValues(alpha: isDark ? 0.24 : 0.18),
                    width: 0.75,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 14.5,
                  color:
                      isSecondary ? palette.textSecondary : palette.accentBlue,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isSecondary ? 14.5 : 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.15,
                    color: isSecondary
                        ? palette.textPrimary.withValues(alpha: 0.90)
                        : palette.textPrimary,
                  ),
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

// =============================================================================
// Core 1 (Image 2 Top): 本月剩余可用 — 3D 胶囊 + 机械翻页牌 + 三列汇总
// =============================================================================

class _Tier1RemainingHeroCard extends StatelessWidget {
  const _Tier1RemainingHeroCard({
    required this.manifest,
    required this.month,
    required this.report,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    super.key,
  });

  final ThemeManifest manifest;
  final int month;
  final MonthlyAnalyticsReport report;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final BudgetExecutionSummary execution = report.budgetExecution;

    final Color alertRed = palette.overspendRed;
    final String heroEyebrow;
    if (execution.isOverspent) {
      heroEyebrow = report.isPastMonth ? '$month月已超支' : '本月已超支';
    } else if (report.isPastMonth) {
      heroEyebrow = '$month月结余';
    } else if (report.isCurrentMonth) {
      heroEyebrow = '本月剩余可用';
    } else {
      heroEyebrow = '$month月预计可用';
    }

    final Money heroAmount =
        execution.isOverspent ? execution.overspendAmount : execution.remaining;

    return IncrementalMapBuilder<String>(
      values: <String, double>{
        'heroMinor': heroAmount.minorUnits.toDouble(),
        'totalBudget': execution.totalBudget.minorUnits.toDouble(),
        'actualSpent': execution.actualSpent.minorUnits.toDouble(),
        'unpaidEscrow': execution.unpaidEscrow.minorUnits.toDouble(),
      },
      isActive: isPageVisible,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        final String heroDigits = _formatAnimatedDigitsOnly(
          heroAmount,
          anim['heroMinor'] ?? 0.0,
          revealProgress,
        );
        final String totalBudgetText = _formatAnimatedMoney(
          execution.totalBudget,
          anim['totalBudget'] ?? 0.0,
          revealProgress,
        );
        final String actualSpentText = _formatAnimatedMoney(
          execution.actualSpent,
          anim['actualSpent'] ?? 0.0,
          revealProgress,
        );
        final String unpaidEscrowText = _formatAnimatedMoney(
          execution.unpaidEscrow,
          anim['unpaidEscrow'] ?? 0.0,
          revealProgress,
        );

        return _TactileCreamCard(
          palette: palette,
          isDark: isDark,
          radius: 26,
          borderOverride: execution.isOverspent
              ? alertRed.withValues(alpha: isDark ? 0.36 : 0.30)
              : null,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Unified sculpted recessed hero balance well across all themes.
              Container(
                height: 76,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: palette.isSpecial
                    ? _inlay(palette)
                    : BoxDecoration(
                        borderRadius: BorderRadius.circular(38),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const <double>[0.0, 0.30, 1.0],
                          colors: isDark
                              ? const <Color>[
                                  Color(0xFF141115),
                                  Color(0xFF1B181D),
                                  Color(0xFF231F25),
                                ]
                              : const <Color>[
                                  Color(0xFFEFDFCC),
                                  Color(0xFFF8EDE0),
                                  Color(0xFFFFFBF5),
                                ],
                        ),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFFF3E2D2).withValues(alpha: 0.10)
                              : Colors.white.withValues(alpha: 0.88),
                          width: 1.15,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: (isDark
                                    ? Colors.black
                                    : const Color(0xFF8B6443))
                                .withValues(alpha: isDark ? 0.45 : 0.10),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                            spreadRadius: -2,
                          ),
                        ],
                      ),
                child: Row(
                  children: <Widget>[
                    // 3D tilted translucent green (or overspend red) jelly pill.
                    SizedBox(
                      width: 44,
                      height: 40,
                      child: CustomPaint(
                        painter: _HeroJellyPillPainter(
                          color: execution.isOverspent
                              ? alertRed
                              : palette.capsuleColorFor(CapsuleColorKey.mint),
                          isDark: isDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      heroEyebrow,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                        color: execution.isOverspent
                            ? alertRed
                            : palette.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: palette.isSpecial
                              ? Text(
                                  '${execution.isOverspent ? "-" : ""}¥$heroDigits',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: execution.isOverspent
                                        ? alertRed
                                        : palette.textPrimary,
                                  ),
                                )
                              : SplitFlapNumberRow(
                                  formattedText: execution.isOverspent
                                      ? '-$heroDigits'
                                      : heroDigits,
                                  palette: palette,
                                  isDark: isDark,
                                  isOverspent: execution.isOverspent,
                                  showCurrencyTile: true,
                                  scale: 0.88,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Clean 3-column summary row: 总预算 | 已花 | 待交封存 (Image 2 1:1).
              Row(
                children: <Widget>[
                  Expanded(
                    child: _HeroTriMetricColumn(
                      label: '总预算',
                      value: totalBudgetText,
                      palette: palette,
                    ),
                  ),
                  if (palette.isSpecial)
                    const SizedBox(width: 2)
                  else
                    _HeroVerticalHairline(isDark: isDark),
                  Expanded(
                    child: _HeroTriMetricColumn(
                      label: '已花',
                      value: actualSpentText,
                      palette: palette,
                    ),
                  ),
                  if (palette.isSpecial)
                    const SizedBox(width: 2)
                  else
                    _HeroVerticalHairline(isDark: isDark),
                  Expanded(
                    child: _HeroTriMetricColumn(
                      label: '待交封存',
                      value: unpaidEscrowText,
                      palette: palette,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  static String _formatAnimatedDigitsOnly(
    Money target,
    double animatedMinor,
    double revealProgress,
  ) {
    final int rolledMinor = StatsMotionSpec.rollInt(
      animatedMinor.round(),
      revealProgress,
    );
    final Money display = Money(rolledMinor);
    final bool hasCents = target.minorUnits.abs() % 100 != 0;
    return display.format(forceDecimals: hasCents);
  }
}

class _HeroTriMetricColumn extends StatelessWidget {
  const _HeroTriMetricColumn({
    required this.label,
    required this.value,
    required this.palette,
  });

  final String label;
  final String value;
  final ThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 5),
          if (palette.isSpecial)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              decoration: _inlay(palette),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
              ),
            )
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: palette.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroVerticalHairline extends StatelessWidget {
  const _HeroVerticalHairline({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1.0,
      height: 32,
      color: isDark
          ? const Color(0xFFF3E2D2).withValues(alpha: 0.10)
          : const Color(0xFFD9C5B0).withValues(alpha: 0.70),
    );
  }
}

class _HeroJellyPillPainter extends CustomPainter {
  const _HeroJellyPillPainter({
    required this.color,
    required this.isDark,
  });

  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    paintJellyCapsule(
      canvas: canvas,
      center: Offset(size.width * 0.48, size.height * 0.50),
      width: size.width * 0.86,
      height: size.height * 0.48,
      angle: -0.58,
      baseColor: color,
      opacity: 1.0,
      isDark: isDark,
      shape: CapsuleShapeKind.pill,
    );
  }

  @override
  bool shouldRepaint(_HeroJellyPillPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.isDark != isDark;
  }
}

// =============================================================================
// Core 2 (Image 2 Middle): 消费节奏 — 分段立体胶囊进度条
// =============================================================================

class _ConsumptionPaceCard extends StatelessWidget {
  const _ConsumptionPaceCard({
    required this.manifest,
    required this.report,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    super.key,
  });

  final ThemeManifest manifest;
  final MonthlyAnalyticsReport report;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final BudgetExecutionSummary execution = report.budgetExecution;

    final double timeRatio = report.monthTimeProgress.clamp(0.0, 1.0);
    final double budgetRatio = execution.committedRatio;
    final double barP = StatsMotionSpec.rollEase(revealProgress);

    final String footnote =
        execution.unpaidEscrow.isPositive ? '已用含封存' : '实际支出占比';

    return IncrementalMapBuilder<String>(
      values: <String, double>{
        'timeRatio': timeRatio,
        'budgetRatio': budgetRatio,
      },
      isActive: isPageVisible,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        final double animTime = (anim['timeRatio'] ?? timeRatio) * barP;
        final double animBudget = (anim['budgetRatio'] ?? budgetRatio) * barP;

        return _TactileCreamCard(
          palette: palette,
          isDark: isDark,
          radius: 24,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '消费节奏',
                style: TextStyle(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              _Image2PaceRow(
                label: '月份进度',
                fraction: animTime.clamp(0.0, 1.0),
                percentText: '${(animTime * 100.0).round()}%',
                isAccentBar: false,
                isOverspent: false,
                isDark: isDark,
                palette: palette,
              ),
              const SizedBox(height: 11),
              _Image2PaceRow(
                label: '预算消耗',
                fraction: animBudget.clamp(0.0, 1.0),
                percentText: '${(animBudget * 100.0).round()}%',
                isAccentBar: true,
                isOverspent: execution.isOverspent,
                isDark: isDark,
                palette: palette,
              ),
              const SizedBox(height: 9),
              Text(
                footnote,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: palette.textSecondary.withValues(alpha: 0.86),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Image2PaceRow extends StatelessWidget {
  const _Image2PaceRow({
    required this.label,
    required this.fraction,
    required this.percentText,
    required this.isAccentBar,
    required this.isOverspent,
    required this.isDark,
    required this.palette,
  });

  final String label;
  final double fraction;
  final String percentText;
  final bool isAccentBar;
  final bool isOverspent;
  final bool isDark;
  final ThemePalette palette;

  @override
  Widget build(BuildContext context) {
    if (palette.isSpecial) {
      final Color ink = isOverspent
          ? palette.overspendRed
          : isAccentBar
              ? palette.accentBlue
              : palette.textPrimary;
      return Row(
        children: [
          Container(
            width: 66,
            height: 30,
            alignment: Alignment.center,
            decoration: _inlay(palette),
            child: Text(
              label,
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: SizedBox(
              height: 26,
              child: CustomPaint(
                painter: _GlassMeter(
                  palette,
                  fraction,
                  isAccentBar
                      ? ink
                      : palette.isSilver
                          ? (isDark
                              ? const Color(0xff788194)
                              : const Color(0xffb8bbc2))
                          : (isDark
                              ? const Color(0xff6b7ee8)
                              : const Color(0xff9bacec)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Container(
            width: 48,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            alignment: Alignment.center,
            decoration: _inlay(palette),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                percentText,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      );
    }
    final Color pillBgTop = isDark
        ? const Color(0xFF2B262C)
        : (isAccentBar && !isOverspent
            ? const Color(0xFFFDF0E2)
            : const Color(0xFFF8EDE0));
    final Color pillBgBottom = isDark
        ? const Color(0xFF211D22)
        : (isAccentBar && !isOverspent
            ? const Color(0xFFF5DFCA)
            : const Color(0xFFEEDFCC));

    return Row(
      children: <Widget>[
        // Left sculpted cream label pill (`月份进度` / `预算消耗`)
        Container(
          width: 72,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? const <Color>[Color(0xFF2A252B), Color(0xFF201C21)]
                  : const <Color>[Color(0xFFF8EDE0), Color(0xFFEFDFCE)],
            ),
            border: Border.all(
              color: isDark
                  ? const Color(0xFFF3E2D2).withValues(alpha: 0.10)
                  : Colors.white.withValues(alpha: 0.85),
              width: 0.9,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: (isDark ? Colors.black : const Color(0xFF8B6443))
                    .withValues(alpha: isDark ? 0.35 : 0.10),
                blurRadius: 4,
                offset: const Offset(0, 1.5),
              ),
            ],
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        // Center deeply recessed capsule groove + glossy segmented jelly pill bar
        Expanded(
          child: SizedBox(
            height: 24,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _SegmentedJellyMeterPainter(
                  fraction: fraction,
                  isAccentBar: isAccentBar,
                  isOverspent: isOverspent,
                  isDark: isDark,
                  accentColor: palette.accentBlue,
                  overspendColor: palette.overspendRed,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        // Right sculpted percentage pill (`48%` / `54%`)
        Container(
          width: 52,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isOverspent
                  ? <Color>[
                      palette.overspendBg,
                      Color.lerp(
                        palette.overspendBg,
                        palette.overspendRed,
                        0.14,
                      )!,
                    ]
                  : <Color>[pillBgTop, pillBgBottom],
            ),
            border: Border.all(
              color: isOverspent
                  ? palette.overspendRed.withValues(alpha: 0.35)
                  : (isDark
                      ? const Color(0xFFF3E2D2).withValues(alpha: 0.10)
                      : Colors.white.withValues(alpha: 0.85)),
              width: 0.9,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: (isDark ? Colors.black : const Color(0xFF8B6443))
                    .withValues(alpha: isDark ? 0.35 : 0.10),
                blurRadius: 4,
                offset: const Offset(0, 1.5),
              ),
            ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                percentText,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color:
                      isOverspent ? palette.overspendRed : palette.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

BoxDecoration _inlay(ThemePalette palette) {
  final bool dark = palette.isDarkSurface;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(palette.isSilver ? 7 : 12),
    border: Border.all(
      color: dark
          ? (palette.isSilver
              ? const Color(0x668A94A8)
              : const Color(0x6684C4FF))
          : Colors.white70,
    ),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: palette.isSilver
          ? (dark
              ? const [
                  Color(0xff14171d),
                  Color(0xff1e222b),
                  Color(0xff272c37),
                  Color(0xff1a1d25),
                ]
              : const [
                  Color(0xff90929a),
                  Color(0xffc4c6cc),
                  Color(0xffedeff2),
                  Color(0xffcacbd1),
                ])
          : (dark
              ? const [
                  Color(0xaa11152c),
                  Color(0xaa1d244a),
                  Color(0x99161c3a),
                  Color(0xbb263063),
                ]
              : const [
                  Color(0x887585cd),
                  Color(0x88ffffff),
                  Color(0x55dbe3ff),
                  Color(0xaaffffff),
                ]),
      stops: const [0, .09, .83, 1],
    ),
    boxShadow: [
      BoxShadow(
        color: dark ? const Color(0x6602040c) : const Color(0x280c1640),
        offset: const Offset(0, 1),
        blurRadius: 3,
      ),
    ],
  );
}

class _GlassMeter extends CustomPainter {
  const _GlassMeter(this.palette, this.fraction, this.tint);
  final ThemePalette palette;
  final double fraction;
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 6) return;
    final bool dark = palette.isDarkSurface;
    final Rect rect = Offset.zero & size;
    const Radius edge = Radius.circular(16);
    final RRect track = RRect.fromRectAndRadius(rect.deflate(.6), edge);
    final Paint p = Paint();
    canvas.drawRRect(
      track,
      p
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: palette.isSilver
              ? (dark
                  ? const [
                      Color(0xff0d0f14),
                      Color(0xff1b1f28),
                      Color(0xff252a36),
                      Color(0xff343b4a),
                    ]
                  : const [
                      Color(0xff444852),
                      Color(0xff979aa3),
                      Color(0xffd1d3d8),
                      Color(0xffffffff),
                    ])
              : (dark
                  ? const [
                      Color(0xff0d1126),
                      Color(0xff182047),
                      Color(0xff222d5e),
                      Color(0xff334385),
                    ]
                  : const [
                      Color(0xff8390d4),
                      Color(0xffbbc9ff),
                      Color(0xffecf1ff),
                      Color(0xffffffff),
                    ]),
          stops: const [0, .2, .82, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      track,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = dark
            ? (palette.isSilver
                ? const Color(0x668C96AA)
                : const Color(0x7788CEFF))
            : Colors.white,
    );
    final Rect inner = rect.deflate(3);
    if (palette.isSilver) {
      for (int i = 1; i < 20; i++) {
        final double x = inner.left + inner.width * i / 20;
        canvas.drawLine(
          Offset(x, 4),
          Offset(x, i % 5 == 0 ? 10 : 7),
          Paint()..color = dark ? Colors.white38 : Colors.white70,
        );
      }
    }
    if (fraction <= 0) return;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(inner, edge));
    final double end = inner.left + inner.width * fraction;
    final int count =
        palette.isSilver ? (inner.width / 24).round().clamp(1, 24) : 1;
    final double step = inner.width / count;
    for (int i = 0; i < count; i++) {
      final double left = inner.left + step * i;
      if (left >= end) break;
      final Rect cell = Rect.fromLTRB(
        left,
        inner.top + (palette.isSilver ? 3 : 0),
        math.min(end, left + step),
        inner.bottom,
      );
      final RRect body = RRect.fromRectAndRadius(cell, edge);
      if (palette.isSilver) {
        canvas.drawShadow(Path()..addRRect(body), Colors.black54, 1.5, false);
      }
      canvas.drawRRect(
        body,
        p
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              dark ? Color.lerp(tint, Colors.white, .75)! : Colors.white,
              Color.lerp(tint, Colors.white, dark ? .38 : .55)!,
              tint,
              Color.lerp(tint, Colors.black, dark ? .24 : .15)!,
              tint,
              dark ? Color.lerp(tint, Colors.white, .55)! : Colors.white,
            ],
            stops: const [0, .12, .37, .72, .91, 1],
          ).createShader(cell),
      );
      canvas.drawRRect(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7
          ..color = dark ? Colors.white38 : Colors.white70,
      );
      if (cell.width > 8) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left + 4, cell.top + 2.2, cell.width * .48, 1.5),
            edge,
          ),
          Paint()..color = dark ? Colors.white70 : Colors.white,
        );
        canvas.drawCircle(
          Offset(left + 2.5, cell.center.dy),
          .8,
          Paint()..color = dark ? Colors.white38 : Colors.white70,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassMeter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.palette != palette ||
      oldDelegate.tint != tint;
}

/// Paints Image 2's deeply recessed pill groove filled with a glossy segmented
/// 3D capsule progress bar (champagne-beige for month progress, luminous
/// tangerine-orange for budget consumption).
class _SegmentedJellyMeterPainter extends CustomPainter {
  const _SegmentedJellyMeterPainter({
    required this.fraction,
    required this.isAccentBar,
    required this.isOverspent,
    required this.isDark,
    required this.accentColor,
    required this.overspendColor,
  });

  final double fraction;
  final bool isAccentBar;
  final bool isOverspent;
  final bool isDark;
  final Color accentColor;
  final Color overspendColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect trackRect = Offset.zero & size;
    final double radius = size.height * 0.5;
    final RRect trackRRect = RRect.fromRectAndRadius(
      trackRect,
      Radius.circular(radius),
    );

    // 1. Deep recessed pill groove with realistic top inner shadow & bottom lip.
    final Paint trackFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const <Color>[
                Color(0xFF100E12),
                Color(0xFF18151A),
                Color(0xFF221E24),
              ]
            : const <Color>[
                Color(0xFFE7D6C2),
                Color(0xFFF3E6D6),
                Color(0xFFFFFBF5),
              ],
      ).createShader(trackRect);
    canvas.drawRRect(trackRRect, trackFill);

    canvas.save();
    canvas.clipRRect(trackRRect);

    // Top inner cast shadow inside the milled groove.
    final Paint grooveShadow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          (isDark ? Colors.black : const Color(0xFF8B6443))
              .withValues(alpha: isDark ? 0.58 : 0.22),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.42));
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.42),
      grooveShadow,
    );

    // 2. Plump glossy segmented fill capsule bar inside the groove.
    final double clamped = fraction.clamp(0.0, 1.0);
    if (clamped > 0.005) {
      const double inset = 2.4;
      final double innerH = size.height - inset * 2.0;
      final double maxW = size.width - inset * 2.0;
      final double fillW = math.max(innerH, maxW * clamped);
      final Rect fillRect = Rect.fromLTWH(inset, inset, fillW, innerH);
      final RRect fillRRect = RRect.fromRectAndRadius(
        fillRect,
        Radius.circular(innerH * 0.5),
      );

      final List<Color> barColors;
      if (isOverspent) {
        barColors = <Color>[
          Color.lerp(overspendColor, Colors.white, 0.32)!,
          overspendColor,
          Color.lerp(overspendColor, const Color(0xFF6B1410), 0.24)!,
        ];
      } else if (isAccentBar) {
        barColors = const <Color>[
          Color(0xFFFFC484),
          Color(0xFFF3984B),
          Color(0xFFDB7628),
        ];
      } else {
        barColors = isDark
            ? const <Color>[
                Color(0xFF7B6F67),
                Color(0xFF5D534D),
                Color(0xFF433B36),
              ]
            : const <Color>[
                Color(0xFFF8ECE0),
                Color(0xFFE7D3BC),
                Color(0xFFD0B699),
              ];
      }

      // Soft warm ambient drop shadow beneath the glossy bar.
      final Paint barShadow = Paint()
        ..color = (isAccentBar && !isOverspent
                ? const Color(0xFFDF7B32)
                : (isDark ? Colors.black : const Color(0xFF7B573A)))
            .withValues(alpha: isAccentBar ? 0.30 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);
      canvas.drawRRect(fillRRect.shift(const Offset(0, 1.2)), barShadow);

      // Base 3D cylindrical capsule gradient.
      final Paint barPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.52, 1.0],
          colors: barColors,
        ).createShader(fillRect);
      canvas.drawRRect(fillRRect, barPaint);

      // Vertical translucent segment ribs matching Image 2's capsule meter!
      canvas.save();
      canvas.clipRRect(fillRRect);
      const double segSpacing = 12.0;
      final Paint ribLight = Paint()
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: isAccentBar ? 0.44 : 0.52);
      final Paint ribDark = Paint()
        ..strokeWidth = 0.75
        ..color =
            (isAccentBar ? const Color(0xFF8C3B08) : const Color(0xFF8B6B4D))
                .withValues(alpha: isDark ? 0.30 : 0.16);
      for (double x = inset + segSpacing;
          x < fillRect.right - 5.0;
          x += segSpacing) {
        canvas.drawLine(
          Offset(x - 0.5, fillRect.top + 2.0),
          Offset(x - 0.5, fillRect.bottom - 2.0),
          ribDark,
        );
        canvas.drawLine(
          Offset(x + 0.5, fillRect.top + 2.0),
          Offset(x + 0.5, fillRect.bottom - 2.0),
          ribLight,
        );
      }

      // Glossy continuous top specular highlight ribbon along the bar crest.
      final Rect topGlossRect = Rect.fromLTWH(
        fillRect.left + 3.0,
        fillRect.top + 1.2,
        math.max(0.0, fillRect.width - 6.0),
        fillRect.height * 0.36,
      );
      final Paint topGloss = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.white.withValues(alpha: isAccentBar ? 0.58 : 0.74),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(topGlossRect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          topGlossRect,
          Radius.circular(topGlossRect.height * 0.5),
        ),
        topGloss,
      );
      canvas.restore();

      // Delicate translucent rim contour around the filled bar.
      final Paint barRim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: isDark ? 0.22 : 0.65);
      canvas.drawRRect(fillRRect.deflate(0.4), barRim);
    }

    canvas.restore();

    // Outer recessed groove rim highlight along the bottom edge.
    final Paint trackBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? <Color>[
                Colors.black.withValues(alpha: 0.72),
                const Color(0xFFF3E2D2).withValues(alpha: 0.14),
              ]
            : <Color>[
                const Color(0xFFCBB6A0).withValues(alpha: 0.70),
                Colors.white.withValues(alpha: 0.94),
              ],
      ).createShader(trackRect);
    canvas.drawRRect(trackRRect.deflate(0.45), trackBorder);
  }

  @override
  bool shouldRepaint(_SegmentedJellyMeterPainter oldDelegate) {
    return (oldDelegate.fraction - fraction).abs() > 0.0005 ||
        oldDelegate.isAccentBar != isAccentBar ||
        oldDelegate.isOverspent != isOverspent ||
        oldDelegate.isDark != isDark ||
        oldDelegate.accentColor != accentColor;
  }
}

// =============================================================================
// Secondary Module: 上月同期对比（从原消费节奏卡独立，保留完整对比分析）
// =============================================================================

class _MonthOverMonthCard extends StatelessWidget {
  const _MonthOverMonthCard({
    required this.manifest,
    required this.currentMonth,
    required this.previousMonth,
    required this.report,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    super.key,
  });

  final ThemeManifest manifest;
  final int currentMonth;
  final int? previousMonth;
  final MonthlyAnalyticsReport report;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final MonthOverMonthComparison comparison = report.monthOverMonth;
    final BudgetExecutionSummary execution = report.budgetExecution;

    final Color recessedBg = palette.isSpecial
        ? palette.surfaceElevated
        : isDark
            ? const Color(0xFF282329)
            : const Color(0xFFF3E7D8);
    final Color calmGreen = palette.successGreen;
    final Color warmAmber = palette.accentBlue;
    final Color alertRed = palette.overspendRed;

    final double timeRatio = report.monthTimeProgress;
    final double budgetRatio = execution.committedRatio;
    final double paceDelta = budgetRatio - timeRatio;

    final String paceVerdictText;
    final Color paceVerdictColor;
    if (!report.isCurrentMonth && !report.isPastMonth) {
      paceVerdictText = '尚未开始';
      paceVerdictColor = palette.textSecondary;
    } else if (execution.isOverspent) {
      paceVerdictText = '预算超支';
      paceVerdictColor = alertRed;
    } else if (report.isPastMonth) {
      paceVerdictText = '当月达标';
      paceVerdictColor = calmGreen;
    } else if (paceDelta > 0.08) {
      final int pctAhead = (paceDelta * 100.0).round();
      paceVerdictText = '消费偏快 +$pctAhead%';
      paceVerdictColor = paceDelta > 0.20 ? alertRed : warmAmber;
    } else if (paceDelta >= -0.08) {
      paceVerdictText = '节奏稳健';
      paceVerdictColor = calmGreen;
    } else {
      paceVerdictText = '进度充裕';
      paceVerdictColor = calmGreen;
    }

    final bool hasPrev = comparison.hasPreviousMonth;
    final bool isDown = comparison.deltaAmount.isNegative;
    final bool isUp = comparison.deltaAmount.isPositive;
    final Color deltaColor = !hasPrev
        ? palette.textSecondary
        : (isDown ? calmGreen : (isUp ? alertRed : palette.textSecondary));

    final String comparisonHeader;
    if (hasPrev && previousMonth != null) {
      comparisonHeader = comparison.isSamePeriodComparison
          ? '相比 $previousMonth月同期（1–${comparison.comparisonPeriodDays}日）'
          : '相比 $previousMonth月整月';
    } else {
      comparisonHeader = '上月同期对比';
    }

    return IncrementalMapBuilder<String>(
      values: <String, double>{
        'currentSpent': comparison.currentSpent.minorUnits.toDouble(),
        'previousSpent': comparison.previousSpent.minorUnits.toDouble(),
        'previousFullSpent':
            comparison.previousFullMonthSpent.minorUnits.toDouble(),
        'deltaAbs': comparison.deltaAmount.abs().minorUnits.toDouble(),
        'deltaPercent': comparison.deltaPercent ?? 0.0,
        'currentDailyAvg': comparison.currentDailyAvg.minorUnits.toDouble(),
        'previousDailyAvg': comparison.previousDailyAvg.minorUnits.toDouble(),
        'topMoverAbs': comparison.topMoverDelta.abs().minorUnits.toDouble(),
      },
      isActive: isPageVisible,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        final double animCurrentSpent = anim['currentSpent'] ?? 0.0;
        final double animPrevSpent = anim['previousSpent'] ?? 0.0;
        final double animPrevFullSpent = anim['previousFullSpent'] ?? 0.0;
        final double animDeltaAbs = anim['deltaAbs'] ?? 0.0;
        final double animDeltaPct = anim['deltaPercent'] ?? 0.0;
        final double animCurrentDaily = anim['currentDailyAvg'] ?? 0.0;
        final double animPrevDaily = anim['previousDailyAvg'] ?? 0.0;
        final double animTopMoverAbs = anim['topMoverAbs'] ?? 0.0;

        final String deltaPillText;
        if (!hasPrev) {
          deltaPillText = '暂无上月数据';
        } else if (comparison.deltaPercent != null) {
          deltaPillText = StatsMotionSpec.formatRollingRawPercent(
            animDeltaPct,
            revealProgress,
            includeSign: true,
          );
        } else {
          final String amt = _formatAnimatedMoney(
            comparison.deltaAmount.abs(),
            animDeltaAbs,
            revealProgress,
          );
          deltaPillText = comparison.deltaAmount.isNegative ? '-$amt' : '+$amt';
        }

        final String signedDeltaAmt =
            '${comparison.deltaAmount.isNegative ? '-' : '+'}'
            '${_formatAnimatedMoney(comparison.deltaAmount.abs(), animDeltaAbs, revealProgress)}';

        return _StatsCardShell(
          manifest: manifest,
          title: '上月同期对比',
          icon: Icons.compare_arrows_rounded,
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: paceVerdictColor.withValues(alpha: isDark ? 0.18 : 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: paceVerdictColor.withValues(alpha: isDark ? 0.38 : 0.25),
                width: 0.8,
              ),
            ),
            child: Text(
              paceVerdictText,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                color: paceVerdictColor,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      comparisonHeader,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: hasPrev
                          ? deltaColor.withValues(alpha: isDark ? 0.16 : 0.11)
                          : recessedBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (hasPrev) ...<Widget>[
                          Icon(
                            isDown
                                ? Icons.trending_down_rounded
                                : (isUp
                                    ? Icons.trending_up_rounded
                                    : Icons.trending_flat_rounded),
                            size: 13,
                            color: deltaColor,
                          ),
                          const SizedBox(width: 3),
                        ],
                        Text(
                          deltaPillText,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: deltaColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          comparison.isSamePeriodComparison
                              ? '$currentMonth月至今'
                              : '$currentMonth月实际支出',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _formatAnimatedMoney(
                              comparison.currentSpent,
                              animCurrentSpent,
                              revealProgress,
                            ),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '日均 ${_formatAnimatedMoney(comparison.currentDailyAvg, animCurrentDaily, revealProgress)}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 48,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: palette.housingMetallic
                        .withValues(alpha: isDark ? 0.28 : 0.65),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          hasPrev && previousMonth != null
                              ? (comparison.isSamePeriodComparison
                                  ? '$previousMonth月同期'
                                  : '$previousMonth月支出')
                              : '上月基线',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            hasPrev
                                ? _formatAnimatedMoney(
                                    comparison.previousSpent,
                                    animPrevSpent,
                                    revealProgress,
                                  )
                                : '—',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color:
                                  palette.textPrimary.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          hasPrev
                              ? '日均 ${_formatAnimatedMoney(comparison.previousDailyAvg, animPrevDaily, revealProgress)} · $signedDeltaAmt'
                              : '首月尚无对比基线',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: hasPrev ? deltaColor : palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (hasPrev &&
                  previousMonth != null &&
                  comparison.isSamePeriodComparison) ...<Widget>[
                const SizedBox(height: 11),
                Text(
                  '辅助参考 · $previousMonth月整月共支出 '
                  '${_formatAnimatedMoney(comparison.previousFullMonthSpent, animPrevFullSpent, revealProgress)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                    color: palette.textSecondary.withValues(alpha: 0.85),
                  ),
                ),
              ],
              if (hasPrev &&
                  comparison.topMoverCategoryName != null) ...<Widget>[
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.bolt_rounded,
                      size: 13.5,
                      color: comparison.topMoverDelta.isNegative
                          ? calmGreen
                          : alertRed,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '同期变动最大：${comparison.topMoverCategoryName} '
                        '${comparison.topMoverDelta.isNegative ? '减少' : '增加'} '
                        '${_formatAnimatedMoney(comparison.topMoverDelta.abs(), animTopMoverAbs, revealProgress)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// =============================================================================
// Tier 3B: 分类预算进度与超支分类
// =============================================================================

class _BudgetExecutionCard extends StatelessWidget {
  const _BudgetExecutionCard({
    required this.manifest,
    required this.execution,
    required this.overspentCategories,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    super.key,
  });

  final ThemeManifest manifest;
  final BudgetExecutionSummary execution;
  final List<CategorySpendSlice> overspentCategories;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color escrowTint =
        isDark ? const Color(0xFF7B93C4) : const Color(0xFF6B84B6);
    final Color alertRed =
        isDark ? palette.overspendRed : const Color(0xFFC84444);
    final Color calmGreen =
        isDark ? const Color(0xFF34AD86) : const Color(0xFF238465);
    final Color trackBg =
        isDark ? const Color(0xFF232730) : const Color(0xFFECEAE3);

    final bool hasOverspent = overspentCategories.isNotEmpty;
    final String overspentSummaryText = overspentCategories
        .map(
          (CategorySpendSlice s) =>
              '${s.category.name} 超了 ${s.overspendAmount.formatWithSymbol()}',
        )
        .join(' · ');

    return _StatsCardShell(
      manifest: manifest,
      title: '分类预算进度',
      icon: Icons.tune_rounded,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: (hasOverspent ? alertRed : calmGreen)
              .withValues(alpha: isDark ? 0.18 : 0.11),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          hasOverspent ? '超支 ${overspentCategories.length} 项' : '全部在预算内',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            color: hasOverspent ? alertRed : calmGreen,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hasOverspent) ...<Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: alertRed.withValues(alpha: isDark ? 0.16 : 0.09),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: alertRed.withValues(alpha: isDark ? 0.35 : 0.22),
                  width: 0.85,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: alertRed,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '超支分类：$overspentSummaryText',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: alertRed,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 13),
          ],
          for (int i = 0;
              i < execution.categoryProgressList.length;
              i++) ...<Widget>[
            _CategoryBudgetRow(
              key: ValueKey<String>(
                'budget_row_${execution.categoryProgressList[i].category.id}',
              ),
              manifest: manifest,
              slice: execution.categoryProgressList[i],
              escrowTint: escrowTint,
              trackBg: trackBg,
              alertRed: alertRed,
              rowProgress: StatsMotionSpec.staggeredEase(
                revealProgress,
                index: i,
                totalCount: execution.categoryProgressList.length,
              ),
              isPageVisible: isPageVisible,
              resetToken: resetToken,
            ),
            if (i < execution.categoryProgressList.length - 1)
              const SizedBox(height: 11),
          ],
        ],
      ),
    );
  }
}

class _CategoryBudgetRow extends StatelessWidget {
  const _CategoryBudgetRow({
    required this.manifest,
    required this.slice,
    required this.escrowTint,
    required this.trackBg,
    required this.alertRed,
    required this.rowProgress,
    required this.isPageVisible,
    required this.resetToken,
    super.key,
  });

  final ThemeManifest manifest;
  final CategorySpendSlice slice;
  final Color escrowTint;
  final Color trackBg;
  final Color alertRed;
  final double rowProgress;
  final bool isPageVisible;
  final Object resetToken;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color catColor = palette.capsuleColorFor(slice.category.colorKey);
    final Color barSpentColor = slice.isOverspent ? alertRed : catColor;

    final double rawUsage = slice.spentRatio + slice.escrowRatio;
    final double spentFrac;
    final double escrowFrac;
    if (rawUsage <= 1.0) {
      spentFrac = slice.spentRatio.clamp(0.0, 1.0);
      escrowFrac = slice.escrowRatio.clamp(0.0, 1.0 - spentFrac);
    } else {
      spentFrac = (slice.spentRatio / rawUsage).clamp(0.0, 1.0);
      escrowFrac = (1.0 - spentFrac).clamp(0.0, 1.0);
    }
    final double barP = rowProgress.clamp(0.0, 1.0);

    return IncrementalMapBuilder<String>(
      values: <String, double>{
        'spent': slice.spent.minorUnits.toDouble(),
        'unpaidEscrow': slice.unpaidEscrow.minorUnits.toDouble(),
        'overspend': slice.overspendAmount.minorUnits.toDouble(),
        'spentFrac': spentFrac,
        'escrowFrac': escrowFrac,
      },
      isActive: isPageVisible,
      snapImmediately: barP <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        return Row(
          children: <Widget>[
            CategoryBadge.fromCategory(
              manifest: manifest,
              category: slice.category,
              size: 26,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                slice.category.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            if (slice.unpaidEscrow.isPositive) ...<Widget>[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: escrowTint.withValues(
                                    alpha: isDark ? 0.22 : 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '封存 ${_formatAnimatedMoney(slice.unpaidEscrow, anim['unpaidEscrow'] ?? 0.0, barP)}',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: escrowTint,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (slice.isOverspent)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: palette.overspendBg,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '超支 ${_formatAnimatedMoney(slice.overspendAmount, anim['overspend'] ?? 0.0, barP)}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: alertRed,
                            ),
                          ),
                        )
                      else
                        Text(
                          '${_formatAnimatedMoney(slice.spent, anim['spent'] ?? 0.0, barP)} / ${slice.quota.formatWithSymbol()}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: palette.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 6.5,
                      child: CustomPaint(
                        painter: _StackedProgressPainter(
                          segments: <_BarSegmentSpec>[
                            _BarSegmentSpec(
                              fraction: (anim['spentFrac'] ?? 0.0) * barP,
                              color: barSpentColor,
                            ),
                            _BarSegmentSpec(
                              fraction: (anim['escrowFrac'] ?? 0.0) * barP,
                              color: escrowTint,
                              striped: true,
                            ),
                          ],
                          trackColor: trackBg,
                          isDark: isDark,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// =============================================================================
// Core 3 (Image 2 Bottom): 分类支出 — 1:1 3D 果冻环形图 + 右侧倾斜胶囊列表
// =============================================================================

class _CategoryShareCard extends StatelessWidget {
  const _CategoryShareCard({
    required this.manifest,
    required this.slices,
    required this.totalSpent,
    required this.transactionCount,
    required this.selectedSlice,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    required this.onSelectCategory,
    super.key,
  });

  final ThemeManifest manifest;
  final List<CategorySpendSlice> slices;
  final Money totalSpent;
  final int transactionCount;
  final CategorySpendSlice? selectedSlice;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;
  final ValueChanged<String?> onSelectCategory;

  void _handleDonutTap(TapUpDetails details, Size size) {
    final List<CategorySpendSlice> positiveSlices = slices
        .where((CategorySpendSlice s) => s.spent.isPositive)
        .toList(growable: false);
    if (positiveSlices.isEmpty) {
      return;
    }

    final Offset center = Offset(size.width / 2, size.height / 2);
    final double dx = details.localPosition.dx - center.dx;
    final double dy = details.localPosition.dy - center.dy;
    final double dist = math.sqrt(dx * dx + dy * dy);
    final double outerR = size.width * 0.46;
    final double innerR = size.width * 0.24;

    if (dist < innerR) {
      onSelectCategory(null);
      return;
    }
    if (dist > outerR + 10) {
      return;
    }

    double angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) {
      angle += math.pi * 2;
    }

    double cursor = 0.0;
    for (final CategorySpendSlice slice in positiveSlices) {
      final double sweep = slice.shareOfSpent * math.pi * 2;
      if (angle >= cursor && angle <= cursor + sweep) {
        onSelectCategory(slice.category.id);
        return;
      }
      cursor += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final bool hasSpending = totalSpent.isPositive;

    final List<CategorySpendSlice> displaySlices = hasSpending
        ? slices.where((CategorySpendSlice s) => s.spent.isPositive).toList()
        : slices;

    final Map<String, double> donutTargets = <String, double>{
      '__totalSpent': totalSpent.minorUnits.toDouble(),
      '__txCount': transactionCount.toDouble(),
      '__selectedSpent': (selectedSlice?.spent.minorUnits ?? 0).toDouble(),
      '__selectedShare': selectedSlice?.shareOfSpent ?? 0.0,
      for (final CategorySpendSlice slice in slices)
        'slice_${slice.category.id}': slice.shareOfSpent,
    };

    return _TactileCreamCard(
      palette: palette,
      isDark: isDark,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '分类支出',
                style: TextStyle(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: palette.textPrimary,
                ),
              ),
              const Spacer(),
              if (selectedSlice != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelectCategory(null),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: palette
                          .capsuleColorFor(selectedSlice!.category.colorKey)
                          .withValues(alpha: isDark ? 0.22 : 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: palette
                            .capsuleColorFor(selectedSlice!.category.colorKey)
                            .withValues(alpha: 0.45),
                        width: 0.85,
                      ),
                    ),
                    child: Text(
                      '${selectedSlice!.category.name} · 点此重置',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double availW =
                  constraints.maxWidth.isFinite ? constraints.maxWidth : 330.0;
              final double donutSize = palette.isSpecial
                  ? math.min(availW * 0.485, 174)
                  : (availW * 0.49).clamp(146.0, 174.0);

              return Row(
                children: <Widget>[
                  // Left: 3D glossy translucent jelly donut chart
                  IncrementalMapBuilder<String>(
                    values: donutTargets,
                    isActive: isPageVisible,
                    snapImmediately: revealProgress <= 0.0,
                    resetToken: resetToken,
                    builder: (BuildContext context, Map<String, double> anim) {
                      final Map<String, double> animatedShares =
                          <String, double>{
                        for (final CategorySpendSlice slice in slices)
                          slice.category.id:
                              anim['slice_${slice.category.id}'] ??
                                  slice.shareOfSpent,
                      };
                      final Color? selectedTint = selectedSlice != null
                          ? palette
                              .capsuleColorFor(selectedSlice!.category.colorKey)
                          : null;

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (TapUpDetails details) => _handleDonutTap(
                          details,
                          Size(donutSize, donutSize),
                        ),
                        child: SizedBox(
                          width: donutSize,
                          height: donutSize,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: Size(donutSize, donutSize),
                                  painter: _CategoryDonutPainter(
                                    manifest: manifest,
                                    slices: slices,
                                    animatedShares: animatedShares,
                                    selectedCategoryId:
                                        selectedSlice?.category.id,
                                    revealProgress: revealProgress,
                                  ),
                                ),
                              ),
                              // Inner sculpted warm cream disc showing 已花 / selected category
                              Container(
                                width: donutSize * 0.45,
                                height: donutSize * 0.45,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                decoration: palette.isSpecial
                                    ? null
                                    : BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: isDark
                                              ? const <Color>[
                                                  Color(0xFF1D1A1F),
                                                  Color(0xFF252127),
                                                ]
                                              : const <Color>[
                                                  Color(0xFFF6E9D8),
                                                  Color(0xFFFFFBF5),
                                                ],
                                        ),
                                        boxShadow: <BoxShadow>[
                                          BoxShadow(
                                            color: (isDark
                                                    ? Colors.black
                                                    : const Color(0xFF8B6443))
                                                .withValues(
                                              alpha: isDark ? 0.35 : 0.12,
                                            ),
                                            blurRadius: 6,
                                            offset: const Offset(0, 1.5),
                                          ),
                                        ],
                                      ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      selectedSlice != null
                                          ? selectedSlice!.category.name
                                          : (hasSpending ? '已花' : '暂无消费'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: selectedTint ??
                                            palette.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 1.5),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        selectedSlice != null
                                            ? _formatAnimatedMoney(
                                                selectedSlice!.spent,
                                                anim['__selectedSpent'] ?? 0.0,
                                                revealProgress,
                                              )
                                            : _formatAnimatedMoney(
                                                totalSpent,
                                                anim['__totalSpent'] ?? 0.0,
                                                revealProgress,
                                              ),
                                        style: TextStyle(
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: palette.textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (selectedSlice != null) ...<Widget>[
                                      const SizedBox(height: 1),
                                      Text(
                                        '${((anim['__selectedShare'] ?? selectedSlice!.shareOfSpent) * 100.0).round()}%',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: selectedTint,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  // Right: Tilted 3D jelly capsule legend list (Image 2 1:1)
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: List<Widget>.generate(
                        displaySlices.length,
                        (int index) {
                          final CategorySpendSlice slice = displaySlices[index];
                          final bool isSelected =
                              selectedSlice?.category.id == slice.category.id;
                          final bool hasAnySelection = selectedSlice != null;
                          final double rowP = StatsMotionSpec.staggeredEase(
                            revealProgress,
                            index: index,
                            totalCount: displaySlices.length,
                          );
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _CategoryShareRow(
                                key: ValueKey<String>(
                                  'stats_slice_row_${slice.category.id}',
                                ),
                                manifest: manifest,
                                slice: slice,
                                isSelected: isSelected,
                                isDimmed: hasAnySelection && !isSelected,
                                rowProgress: rowP,
                                isPageVisible: isPageVisible,
                                resetToken: resetToken,
                                onTap: () =>
                                    onSelectCategory(slice.category.id),
                              ),
                              if (index < displaySlices.length - 1)
                                Divider(
                                  height: 1,
                                  thickness: 0.75,
                                  indent: 6,
                                  endIndent: 4,
                                  color: palette.isSpecial
                                      ? palette.housingMetallic.withValues(
                                          alpha: isDark ? 0.34 : 0.55,
                                        )
                                      : isDark
                                          ? const Color(0xFFF3E2D2)
                                              .withValues(alpha: 0.08)
                                          : const Color(0xFFDDCBB7)
                                              .withValues(alpha: 0.65),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CategoryShareRow extends StatelessWidget {
  const _CategoryShareRow({
    required this.manifest,
    required this.slice,
    required this.isSelected,
    required this.isDimmed,
    required this.rowProgress,
    required this.isPageVisible,
    required this.resetToken,
    required this.onTap,
    super.key,
  });

  final ThemeManifest manifest;
  final CategorySpendSlice slice;
  final bool isSelected;
  final bool isDimmed;
  final double rowProgress;
  final bool isPageVisible;
  final Object resetToken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color tint = palette.capsuleColorFor(slice.category.colorKey);

    return IncrementalMapBuilder<String>(
      values: <String, double>{
        'share': slice.shareOfSpent,
        'spent': slice.spent.minorUnits.toDouble(),
      },
      isActive: isPageVisible,
      snapImmediately: rowProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        final double animSpent =
            anim['spent'] ?? slice.spent.minorUnits.toDouble();

        return GestureDetector(
          key: ValueKey<String>('stats_slice_${slice.category.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 160),
            opacity: isDimmed ? 0.56 : 1.0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 6.5,
              ),
              decoration: BoxDecoration(
                color: isSelected
                    ? tint.withValues(alpha: isDark ? 0.22 : 0.18)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: isSelected
                      ? tint.withValues(alpha: isDark ? 0.72 : 0.65)
                      : Colors.transparent,
                  width: 1.05,
                ),
                boxShadow: isSelected
                    ? <BoxShadow>[
                        BoxShadow(
                          color: tint.withValues(
                            alpha: isDark ? 0.22 : 0.20,
                          ),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : const <BoxShadow>[],
              ),
              child: Row(
                children: <Widget>[
                  // Tilted 3D glossy translucent jelly capsule icon (unified)
                  SizedBox(
                    width: 24,
                    height: 20,
                    child: CustomPaint(
                      painter: _MiniJellyCapsuleLegendPainter(
                        color: tint,
                        isDark: isDark,
                        highlighted: isSelected,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 4,
                    child: Text(
                      slice.category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.0,
                        fontWeight:
                            isSelected ? FontWeight.w800 : FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 5,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          _formatAnimatedMoney(
                            slice.spent,
                            animSpent,
                            rowProgress,
                          ),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 13.0,
                            fontWeight:
                                isSelected ? FontWeight.w900 : FontWeight.w700,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _MiniJellyCapsuleLegendPainter extends CustomPainter {
  const _MiniJellyCapsuleLegendPainter({
    required this.color,
    required this.isDark,
    required this.highlighted,
  });

  final Color color;
  final bool isDark;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = highlighted ? 1.08 : 1.0;
    paintJellyCapsule(
      canvas: canvas,
      center: Offset(size.width * 0.5, size.height * 0.5),
      width: size.width * 0.86 * scale,
      height: size.height * 0.58 * scale,
      angle: -0.52,
      baseColor: color,
      opacity: 1.0,
      isDark: isDark,
      shape: CapsuleShapeKind.pill,
    );
  }

  @override
  bool shouldRepaint(_MiniJellyCapsuleLegendPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.isDark != isDark ||
        oldDelegate.highlighted != highlighted;
  }
}

/// 1:1 3D translucent glossy jelly donut chart painter matching Image 2:
/// plump inflated translucent jelly arcs, radial subsurface volume, glossy wet
/// upper specular ribbons, inner caustic rims, soft ambient floor shadow,
/// crisp white percentage labels on slices, and pop-out interactive highlight.
class _CategoryDonutPainter extends CustomPainter {
  const _CategoryDonutPainter({
    required this.manifest,
    required this.slices,
    required this.animatedShares,
    required this.selectedCategoryId,
    required this.revealProgress,
  });

  final ThemeManifest manifest;
  final List<CategorySpendSlice> slices;
  final Map<String, double> animatedShares;
  final String? selectedCategoryId;
  final double revealProgress;

  Path _buildAnnularSlicePath({
    required Offset center,
    required double innerR,
    required double outerR,
    required double startAngle,
    required double sweepAngle,
  }) {
    final Rect outerRect = Rect.fromCircle(center: center, radius: outerR);
    final Rect innerRect = Rect.fromCircle(center: center, radius: innerR);
    final Path path = Path();
    if (sweepAngle >= math.pi * 1.995) {
      path.addOval(outerRect);
      path.addOval(innerRect);
      path.fillType = PathFillType.evenOdd;
      return path;
    }
    path.arcTo(outerRect, startAngle, sweepAngle, true);
    path.arcTo(innerRect, startAngle + sweepAngle, -sweepAngle, false);
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double outerR = size.width * 0.455;
    final double innerR = size.width * 0.238;
    final double midR = (outerR + innerR) * 0.5;
    final double ringThickness = outerR - innerR;

    final List<CategorySpendSlice> positive = slices
        .where(
          (CategorySpendSlice s) =>
              (animatedShares[s.category.id] ?? s.shareOfSpent) > 0.0005,
        )
        .toList(growable: false);

    // 1. Soft recessed empty track ring + warm studio ambient drop shadow.
    final Paint ringShadow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ringThickness * 0.96
      ..color = (isDark ? Colors.black : const Color(0xFF7B573A))
          .withValues(alpha: isDark ? 0.52 : 0.20)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9.0);
    canvas.drawCircle(center + const Offset(0, 5.5), midR, ringShadow);

    final Paint trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ringThickness
      ..color = palette.isSpecial
          ? palette.housingPrimary
          : isDark
              ? const Color(0xFF282329)
              : const Color(0xFFF0E2D0);
    canvas.drawCircle(center, midR, trackPaint);

    final double sweepBudget =
        math.pi * 2.0 * StatsMotionSpec.rollEase(revealProgress);
    if (positive.isEmpty || sweepBudget <= 0.004) {
      return;
    }

    double startAngle = -math.pi / 2;
    double drawnTotal = 0.0;
    final double gapRad = positive.length > 1 ? 0.022 : 0.0;
    final bool hasAnySelection = selectedCategoryId != null;

    for (final CategorySpendSlice slice in positive) {
      final double remainingBudget = sweepBudget - drawnTotal;
      if (remainingBudget <= 0.002) {
        break;
      }
      final double share =
          (animatedShares[slice.category.id] ?? slice.shareOfSpent)
              .clamp(0.0, 1.0);
      final double fullSliceSweep = share * math.pi * 2.0;
      final double visibleSliceSweep =
          math.min(fullSliceSweep, remainingBudget);
      final double drawSweep = math.max(0.035, visibleSliceSweep - gapRad);
      final double sliceStart = startAngle + gapRad * 0.5;
      final double midAngle = sliceStart + drawSweep * 0.5;

      final bool isSelected = slice.category.id == selectedCategoryId;
      final Color baseColor = palette.capsuleColorFor(slice.category.colorKey);
      final HSLColor hsl = HSLColor.fromColor(baseColor);
      final Color deepTint = hsl
          .withSaturation((hsl.saturation + 0.16).clamp(0.0, 1.0))
          .withLightness((hsl.lightness - 0.16).clamp(0.12, 0.90))
          .toColor();
      final Color paleCore = Color.lerp(
        hsl
            .withSaturation((hsl.saturation + 0.06).clamp(0.0, 1.0))
            .withLightness((hsl.lightness + 0.10).clamp(0.0, 0.92))
            .toColor(),
        const Color(0xFFFFFEFA),
        isDark ? 0.20 : 0.26,
      )!;
      final Color softRim = Color.lerp(baseColor, Colors.white, 0.52)!;

      final double sliceAlpha = hasAnySelection && !isSelected ? 0.44 : 0.94;
      final Offset sliceOffset = isSelected
          ? Offset(math.cos(midAngle) * 4.5, math.sin(midAngle) * 4.5)
          : Offset.zero;
      final Offset c = center + sliceOffset;
      final double sInnerR = isSelected ? innerR - 1.0 : innerR;
      final double sOuterR = isSelected ? outerR + 3.0 : outerR;
      final double sThickness = sOuterR - sInnerR;
      final double sMidR = (sInnerR + sOuterR) * 0.5;

      final Path slicePath = _buildAnnularSlicePath(
        center: c,
        innerR: sInnerR,
        outerR: sOuterR,
        startAngle: sliceStart,
        sweepAngle: drawSweep,
      );

      // Selected slice colored luminous elevation halo.
      if (isSelected) {
        final Paint glowPaint = Paint()
          ..color = baseColor.withValues(alpha: isDark ? 0.42 : 0.36)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9.0);
        canvas.drawPath(slicePath.shift(const Offset(0, 3.0)), glowPaint);
      }

      // Layer 1: Plump radial 3D translucent jelly body gradient across ring thickness.
      final double innerStop = (sInnerR / sOuterR).clamp(0.0, 0.95);
      final Paint bodyPaint = Paint()
        ..shader = RadialGradient(
          stops: <double>[
            0.0,
            innerStop,
            innerStop + (1.0 - innerStop) * 0.22,
            innerStop + (1.0 - innerStop) * 0.54,
            innerStop + (1.0 - innerStop) * 0.86,
            1.0,
          ],
          colors: <Color>[
            Colors.transparent,
            deepTint.withValues(alpha: 0.88 * sliceAlpha),
            paleCore.withValues(alpha: 0.84 * sliceAlpha),
            baseColor.withValues(alpha: 0.92 * sliceAlpha),
            deepTint.withValues(alpha: 0.94 * sliceAlpha),
            softRim.withValues(alpha: 0.88 * sliceAlpha),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: sOuterR));
      canvas.drawPath(slicePath, bodyPaint);

      // Clip inside slice for glossy jelly refraction ribbons & internal depth.
      canvas.save();
      canvas.clipPath(slicePath);

      // Layer 2: Luminous inner translucent subsurface glow along inner belly.
      final Paint innerCaustic = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sThickness * 0.24
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(
          alpha: (isDark ? 0.20 : 0.28) * sliceAlpha,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: sInnerR + sThickness * 0.22),
        sliceStart + 0.04,
        math.max(0.01, drawSweep - 0.08),
        false,
        innerCaustic,
      );

      // Layer 3: Plump outer wet glossy specular highlight ribbon (Image 2 signature!).
      final double specInset = math.min(0.11, drawSweep * 0.16);
      final double specSweep = math.max(0.01, drawSweep - specInset * 2.0);
      final Paint outerSheenHalo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sThickness * 0.22
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(
          alpha: (isDark ? 0.34 : 0.56) * sliceAlpha,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: sOuterR - sThickness * 0.20),
        sliceStart + specInset,
        specSweep,
        false,
        outerSheenHalo,
      );

      final Paint outerSheenCore = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(
          alpha: (isDark ? 0.62 : 0.88) * sliceAlpha,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.55);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: sOuterR - sThickness * 0.18),
        sliceStart + specInset + 0.03,
        math.max(0.01, specSweep - 0.06),
        false,
        outerSheenCore,
      );

      // Layer 4: Subtle saturated outer rim depth stroke inside clip.
      final Paint innerDepthBorder = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = deepTint.withValues(alpha: 0.26 * sliceAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
      canvas.drawPath(slicePath, innerDepthBorder);

      canvas.restore();

      // Layer 5: Crisp luminous translucent glass contour separating segments.
      final Paint rimContour = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 1.35 : 0.95
        ..color = Colors.white.withValues(
          alpha: (isSelected ? 0.90 : (isDark ? 0.32 : 0.72)) * sliceAlpha,
        );
      canvas.drawPath(slicePath, rimContour);

      // Layer 6: Crisp white percentage text printed right on the jelly arc!
      if (revealProgress > 0.65 && visibleSliceSweep >= 0.14) {
        final int pct = (share * 100.0).round();
        if (pct > 0) {
          final double labelAlpha =
              ((revealProgress - 0.65) / 0.35).clamp(0.0, 1.0) *
                  (hasAnySelection && !isSelected ? 0.60 : 1.0);
          final double fontSize = visibleSliceSweep < 0.32 ? 9.5 : 11.8;
          final TextPainter pctPainter = TextPainter(
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            text: TextSpan(
              text: '$pct%',
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                color: Colors.white.withValues(alpha: 0.96 * labelAlpha),
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
                shadows: <Shadow>[
                  Shadow(
                    color: deepTint.withValues(alpha: 0.68 * labelAlpha),
                    blurRadius: 3.0,
                    offset: const Offset(0, 1.0),
                  ),
                ],
              ),
            ),
          )..layout();

          final Offset labelCenter = Offset(
            c.dx + math.cos(midAngle) * sMidR,
            c.dy + math.sin(midAngle) * sMidR,
          );
          pctPainter.paint(
            canvas,
            Offset(
              labelCenter.dx - pctPainter.width * 0.5,
              labelCenter.dy - pctPainter.height * 0.5,
            ),
          );
        }
      }

      startAngle += fullSliceSweep;
      drawnTotal += fullSliceSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _CategoryDonutPainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.slices != slices ||
        oldDelegate.animatedShares != animatedShares ||
        oldDelegate.selectedCategoryId != selectedCategoryId ||
        oldDelegate.revealProgress != revealProgress;
  }
}

// =============================================================================
// Module 4: 每日消费记录 (Interactive Daily Bar Chart)
// =============================================================================

class _DailySpendCard extends StatelessWidget {
  const _DailySpendCard({
    required this.manifest,
    required this.month,
    required this.dailySeries,
    required this.peakPoint,
    required this.selectedPoint,
    required this.largestExpense,
    required this.largestExpenseCategory,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    required this.onSelectDay,
    super.key,
  });

  final ThemeManifest manifest;
  final int month;
  final List<DailySpendPoint> dailySeries;
  final DailySpendPoint? peakPoint;
  final DailySpendPoint? selectedPoint;
  final LedgerTransaction? largestExpense;
  final BudgetCategory? largestExpenseCategory;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;
  final ValueChanged<int> onSelectDay;

  static const double _chartLeftPad = 46.0;
  static const double _chartRightPad = 8.0;

  void _handlePointer(Offset localPos, double chartWidth) {
    if (dailySeries.isEmpty) {
      return;
    }
    final double plotWidth =
        math.max(1.0, chartWidth - _chartLeftPad - _chartRightPad);
    final double relX = (localPos.dx - _chartLeftPad).clamp(0.0, plotWidth);
    final int idx = ((relX / plotWidth) * dailySeries.length)
        .floor()
        .clamp(0, dailySeries.length - 1);
    onSelectDay(dailySeries[idx].day);
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color recessedBg =
        isDark ? const Color(0xFF232730) : const Color(0xFFECEAE3);
    final Color peakAccent = palette.capsuleColorFor(CapsuleColorKey.peach);

    int rawMaxMinor = 0;
    for (final DailySpendPoint point in dailySeries) {
      if (point.totalSpent.minorUnits > rawMaxMinor) {
        rawMaxMinor = point.totalSpent.minorUnits;
      }
    }
    final int targetNiceMax = _niceCeilingMinor(rawMaxMinor);

    final Map<String, double> dailyTargets = <String, double>{
      'niceMax': targetNiceMax.toDouble(),
      'peakMinor': (peakPoint?.totalSpent.minorUnits ?? 0).toDouble(),
      'selMinor': (selectedPoint?.totalSpent.minorUnits ?? 0).toDouble(),
      'selCount': (selectedPoint?.transactionCount ?? 0).toDouble(),
      'largestMinor': (largestExpense?.amount.minorUnits ?? 0).toDouble(),
      for (final DailySpendPoint point in dailySeries)
        'd_${point.day}': point.totalSpent.minorUnits.toDouble(),
    };

    return IncrementalMapBuilder<String>(
      values: dailyTargets,
      isActive: isPageVisible,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        final Map<int, double> animatedMinorByDay = <int, double>{
          for (final DailySpendPoint point in dailySeries)
            point.day: anim['d_${point.day}'] ??
                point.totalSpent.minorUnits.toDouble(),
        };
        final double animNiceMax = anim['niceMax'] ?? targetNiceMax.toDouble();

        return _StatsCardShell(
          manifest: manifest,
          title: '每日消费趋势',
          icon: Icons.bar_chart_rounded,
          trailing: peakPoint != null
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: peakAccent.withValues(alpha: isDark ? 0.20 : 0.15),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    '峰值 ${peakPoint!.day}日 ${_formatAnimatedMoney(peakPoint!.totalSpent, anim['peakMinor'] ?? 0.0, revealProgress)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                      color: isDark
                          ? peakAccent
                          : Color.lerp(
                              peakAccent,
                              const Color(0xFF181C24),
                              0.35,
                            ),
                    ),
                  ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (selectedPoint != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: recessedBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.accentBlue,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '$month月${selectedPoint!.day}日 · '
                          '${StatsMotionSpec.rollInt((anim['selCount'] ?? 0.0).round(), revealProgress)} 笔 · '
                          '${_formatAnimatedMoney(selectedPoint!.totalSpent, anim['selMinor'] ?? 0.0, revealProgress)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                      if (peakPoint != null &&
                          selectedPoint!.day == peakPoint!.day)
                        Text(
                          '本月最高',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? peakAccent
                                : Color.lerp(
                                    peakAccent,
                                    const Color(0xFF181C24),
                                    0.32,
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (TapDownDetails details) =>
                        _handlePointer(details.localPosition, width),
                    onHorizontalDragUpdate: (DragUpdateDetails details) =>
                        _handlePointer(details.localPosition, width),
                    child: SizedBox(
                      height: 164,
                      width: width,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _DailyBarChartPainter(
                                  manifest: manifest,
                                  series: dailySeries,
                                  animatedMinorByDay: animatedMinorByDay,
                                  animatedNiceMaxMinor: animNiceMax,
                                  selectedDay: selectedPoint?.day,
                                  peakDay: peakPoint?.day,
                                  leftPad: _chartLeftPad,
                                  rightPad: _chartRightPad,
                                  revealProgress: revealProgress,
                                ),
                              ),
                            ),
                          ),
                          if (peakPoint == null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: (isDark
                                        ? const Color(0xFF1A1D23)
                                        : const Color(0xFFFFFDF9))
                                    .withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '本月暂无每日消费记录',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              if (largestExpense != null) ...<Widget>[
                const SizedBox(height: 12),
                _LargestExpenseHighlightRow(
                  manifest: manifest,
                  month: month,
                  transaction: largestExpense!,
                  category: largestExpenseCategory,
                  animatedMinor: anim['largestMinor'] ??
                      largestExpense!.amount.minorUnits.toDouble(),
                  revealProgress: revealProgress,
                  recessedBg: recessedBg,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _LargestExpenseHighlightRow extends StatelessWidget {
  const _LargestExpenseHighlightRow({
    required this.manifest,
    required this.month,
    required this.transaction,
    required this.category,
    required this.animatedMinor,
    required this.revealProgress,
    required this.recessedBg,
  });

  final ThemeManifest manifest;
  final int month;
  final LedgerTransaction transaction;
  final BudgetCategory? category;
  final double animatedMinor;
  final double revealProgress;
  final Color recessedBg;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final String categoryName = category?.name ?? '消费';
    final String titleText = transaction.note.trim().isNotEmpty
        ? transaction.note.trim()
        : categoryName;
    final String dateText =
        '$month月${transaction.occurredAt.day}日 · $categoryName';

    return Container(
      key: const ValueKey<String>('stats_largest_expense_row'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: recessedBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          if (category != null)
            CategoryBadge.fromCategory(
              manifest: manifest,
              category: category!,
              size: 28,
            )
          else
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: palette.accentBlue.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.receipt_long_rounded,
                size: 15,
                color: palette.accentBlue,
              ),
            ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      '最大单笔',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: palette.accentBlue,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        dateText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 78,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                _formatAnimatedMoney(
                  transaction.amount,
                  animatedMinor,
                  revealProgress,
                ),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: palette.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyBarChartPainter extends CustomPainter {
  const _DailyBarChartPainter({
    required this.manifest,
    required this.series,
    required this.animatedMinorByDay,
    required this.animatedNiceMaxMinor,
    required this.selectedDay,
    required this.peakDay,
    required this.leftPad,
    required this.rightPad,
    required this.revealProgress,
  });

  final ThemeManifest manifest;
  final List<DailySpendPoint> series;
  final Map<int, double> animatedMinorByDay;
  final double animatedNiceMaxMinor;
  final int? selectedDay;
  final int? peakDay;
  final double leftPad;
  final double rightPad;
  final double revealProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    const double topPad = 14.0;
    const double bottomPad = 24.0;
    final double plotWidth = math.max(1.0, size.width - leftPad - rightPad);
    final double plotHeight = math.max(1.0, size.height - topPad - bottomPad);
    final double baseY = topPad + plotHeight;

    final double niceMaxMinor = math.max(100.0, animatedNiceMaxMinor);

    // Horizontal grid lines + Y labels
    final Paint gridPaint = Paint()
      ..color = palette.housingMetallic.withValues(alpha: isDark ? 0.30 : 0.55)
      ..strokeWidth = 0.8;

    for (int step = 0; step <= 2; step++) {
      final double frac = step / 2.0;
      final double y = baseY - frac * plotHeight;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );

      final int labelMinor = (niceMaxMinor * frac).round();
      final String label = Money(labelMinor).formatWithSymbol();
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            color: palette.textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 6);
      tp.paint(
        canvas,
        Offset(leftPad - tp.width - 6, y - tp.height / 2),
      );
    }

    if (series.isEmpty) {
      return;
    }

    final double slotWidth = plotWidth / series.length;
    final double barWidth = (slotWidth * 0.56).clamp(4.0, 18.0);
    final Color peakColor = palette.capsuleColorFor(CapsuleColorKey.peach);
    final Color defaultBarColor = isDark
        ? palette.accentBlue.withValues(alpha: 0.48)
        : palette.accentBlue.withValues(alpha: 0.42);

    final int labelStride = math.max(1, (series.length / 5).ceil());

    for (int i = 0; i < series.length; i++) {
      final DailySpendPoint point = series[i];
      final double centerX = leftPad + (i + 0.5) * slotWidth;
      final bool isSelected = point.day == selectedDay;
      final double animatedMinor = animatedMinorByDay[point.day] ??
          point.totalSpent.minorUnits.toDouble();
      final bool hasPositive = animatedMinor > 0.5;
      final bool isPeak = point.day == peakDay && hasPositive;

      final double barRise = StatsMotionSpec.barRiseEase(
        revealProgress,
        index: i,
        totalCount: series.length,
        maxStaggerSpread: 0.36,
      );

      final double ratio =
          hasPositive ? (animatedMinor / niceMaxMinor).clamp(0.0, 1.0) : 0.0;
      final double targetHeight =
          ratio > 0 ? math.max(4.0, ratio * plotHeight) : 2.0;
      final double barHeight =
          (targetHeight * barRise).clamp(0.0, plotHeight + 3.0);
      final double barTop = baseY - barHeight;

      if (isSelected) {
        final Paint guidePaint = Paint()
          ..color = palette.accentBlue.withValues(
            alpha: (isDark ? 0.16 : 0.10) * StatsMotionSpec.clamp01(barRise),
          )
          ..style = PaintingStyle.fill;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              centerX - slotWidth * 0.42,
              topPad,
              slotWidth * 0.84,
              plotHeight,
            ),
            const Radius.circular(6),
          ),
          guidePaint,
        );
      }

      if (barHeight > 0.3) {
        final Color fillColor;
        if (ratio == 0) {
          fillColor = palette.housingMetallic.withValues(
            alpha: isDark ? 0.35 : 0.55,
          );
        } else if (isSelected) {
          fillColor = palette.accentBlue;
        } else if (isPeak) {
          fillColor = peakColor;
        } else {
          fillColor = defaultBarColor;
        }

        final RRect barRect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX - barWidth / 2,
            barTop,
            barWidth,
            barHeight,
          ),
          topLeft: Radius.circular(barWidth * 0.44),
          topRight: Radius.circular(barWidth * 0.44),
        );

        if (ratio > 0) {
          final Color topHighlight = Color.lerp(
            fillColor,
            Colors.white,
            isSelected || isPeak ? 0.22 : 0.14,
          )!;
          final Color bottomBody = fillColor.withValues(
            alpha: isSelected || isPeak
                ? (isDark ? 0.78 : 0.84)
                : (isDark ? 0.30 : 0.26),
          );
          final Paint gradPaint = Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[topHighlight, fillColor, bottomBody],
              stops: const <double>[0.0, 0.32, 1.0],
            ).createShader(barRect.outerRect);
          canvas.drawRRect(barRect, gradPaint);

          if ((isSelected || isPeak) && barHeight >= 8.0) {
            final Paint capSheen = Paint()
              ..color = Colors.white.withValues(alpha: isDark ? 0.30 : 0.48)
              ..strokeWidth = 1.4
              ..strokeCap = StrokeCap.round;
            canvas.drawLine(
              Offset(centerX - barWidth * 0.24, barTop + 2.0),
              Offset(centerX + barWidth * 0.24, barTop + 2.0),
              capSheen,
            );
          }
        } else {
          canvas.drawRRect(barRect, Paint()..color = fillColor);
        }
      }

      if (isPeak && barRise > 0.72) {
        final double dotScale =
            StatsMotionSpec.clamp01((barRise - 0.72) / 0.28);
        final Offset dotCenter = Offset(centerX, math.max(6.0, barTop - 6.0));
        canvas.drawCircle(
          dotCenter,
          4.8 * dotScale,
          Paint()
            ..color = peakColor.withValues(alpha: 0.26 * dotScale)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
        );
        canvas.drawCircle(
          dotCenter,
          2.7 * dotScale,
          Paint()..color = peakColor,
        );
      }

      // X-axis day ticks (first, last, stride, or selected)
      final bool showLabel = i == 0 ||
          i == series.length - 1 ||
          (i % labelStride == 0 && (series.length - 1 - i) >= labelStride ~/ 2);
      if (showLabel) {
        final TextPainter xTp = TextPainter(
          text: TextSpan(
            text: '${point.day}日',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              color: isSelected ? palette.accentBlue : palette.textSecondary,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final double labelX = (centerX - xTp.width / 2)
            .clamp(leftPad - 4, size.width - rightPad - xTp.width);
        xTp.paint(canvas, Offset(labelX, baseY + 6));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DailyBarChartPainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.series != series ||
        oldDelegate.animatedMinorByDay != animatedMinorByDay ||
        oldDelegate.animatedNiceMaxMinor != animatedNiceMaxMinor ||
        oldDelegate.selectedDay != selectedDay ||
        oldDelegate.peakDay != peakDay ||
        oldDelegate.revealProgress != revealProgress;
  }
}

// =============================================================================
// Module 5: 月度消费趋势 (Bars + Connecting Trend Line + Budget Line)
// =============================================================================

class _MonthlyTrendCard extends StatelessWidget {
  const _MonthlyTrendCard({
    required this.manifest,
    required this.trendPoints,
    required this.activeMonthIndex,
    required this.activeBudget,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    required this.onSelectMonth,
    super.key,
  });

  final ThemeManifest manifest;
  final List<MonthlyTrendPoint> trendPoints;
  final int activeMonthIndex;
  final Money activeBudget;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;
  final ValueChanged<int> onSelectMonth;

  static const double _leftPad = 48.0;
  static const double _rightPad = 12.0;

  void _handleTap(TapUpDetails details, double width) {
    if (trendPoints.isEmpty) {
      return;
    }
    final double plotWidth = math.max(1.0, width - _leftPad - _rightPad);
    final double relX =
        (details.localPosition.dx - _leftPad).clamp(0.0, plotWidth);
    final int idx = ((relX / plotWidth) * trendPoints.length)
        .floor()
        .clamp(0, trendPoints.length - 1);
    onSelectMonth(idx);
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color alertRed =
        isDark ? palette.overspendRed : const Color(0xFFC84444);

    int maxMinor = activeBudget.minorUnits;
    for (final MonthlyTrendPoint p in trendPoints) {
      if (p.totalSpent.minorUnits > maxMinor) {
        maxMinor = p.totalSpent.minorUnits;
      }
      if (p.totalBudget.minorUnits > maxMinor) {
        maxMinor = p.totalBudget.minorUnits;
      }
    }
    final int targetChartMax = _niceCeilingMinor((maxMinor * 1.15).round());

    final Map<String, double> trendTargets = <String, double>{
      'budget': activeBudget.minorUnits.toDouble(),
      'chartMax': targetChartMax.toDouble(),
      for (final MonthlyTrendPoint p in trendPoints)
        'm_${p.ledgerId}': p.totalSpent.minorUnits.toDouble(),
    };

    return IncrementalMapBuilder<String>(
      values: trendTargets,
      isActive: isPageVisible,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        final Map<String, double> animatedMinorByLedger = <String, double>{
          for (final MonthlyTrendPoint p in trendPoints)
            p.ledgerId:
                anim['m_${p.ledgerId}'] ?? p.totalSpent.minorUnits.toDouble(),
        };
        final double animBudget =
            anim['budget'] ?? activeBudget.minorUnits.toDouble();
        final double animChartMax =
            anim['chartMax'] ?? targetChartMax.toDouble();

        return _StatsCardShell(
          manifest: manifest,
          title: '月度消费趋势',
          icon: Icons.show_chart_rounded,
          isSecondary: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _SwatchDot(color: alertRed.withValues(alpha: 0.78)),
              const SizedBox(width: 4),
              Text(
                '预算 ${_formatAnimatedMoney(activeBudget, animBudget, revealProgress)}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double width = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (TapUpDetails details) => _handleTap(details, width),
                child: SizedBox(
                  height: 178,
                  width: width,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _MonthlyTrendPainter(
                        manifest: manifest,
                        points: trendPoints,
                        animatedMinorByLedger: animatedMinorByLedger,
                        animatedBudgetMinor: animBudget,
                        animatedChartMaxMinor: animChartMax,
                        activeIndex: activeMonthIndex,
                        budgetReference: activeBudget,
                        leftPad: _leftPad,
                        rightPad: _rightPad,
                        revealProgress: revealProgress,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _MonthlyTrendPainter extends CustomPainter {
  const _MonthlyTrendPainter({
    required this.manifest,
    required this.points,
    required this.animatedMinorByLedger,
    required this.animatedBudgetMinor,
    required this.animatedChartMaxMinor,
    required this.activeIndex,
    required this.budgetReference,
    required this.leftPad,
    required this.rightPad,
    required this.revealProgress,
  });

  final ThemeManifest manifest;
  final List<MonthlyTrendPoint> points;
  final Map<String, double> animatedMinorByLedger;
  final double animatedBudgetMinor;
  final double animatedChartMaxMinor;
  final int activeIndex;
  final Money budgetReference;
  final double leftPad;
  final double rightPad;
  final double revealProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color cardSurface =
        isDark ? const Color(0xFF1A1D23) : const Color(0xFFFFFDF9);
    final Color alertRed =
        isDark ? palette.overspendRed : const Color(0xFFC84444);
    const double topPad = 24.0;
    const double bottomPad = 28.0;
    final double plotWidth = math.max(1.0, size.width - leftPad - rightPad);
    final double plotHeight = math.max(1.0, size.height - topPad - bottomPad);
    final double baseY = topPad + plotHeight;

    final double chartMaxMinor = math.max(100.0, animatedChartMaxMinor);

    // Baseline & mid grid
    final Paint gridPaint = Paint()
      ..color = palette.housingMetallic.withValues(alpha: isDark ? 0.28 : 0.55)
      ..strokeWidth = 0.8;

    for (int step = 0; step <= 2; step++) {
      final double frac = step / 2.0;
      final double y = baseY - frac * plotHeight;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );
      final int valueMinor = (chartMaxMinor * frac).round();
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: Money(valueMinor).formatWithSymbol(),
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            color: palette.textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 6);
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    // Dashed budget reference line sweeping smoothly left-to-right
    final double refSweep = StatsMotionSpec.rollEase(revealProgress);
    if (animatedBudgetMinor > 0.5 && refSweep > 0.01) {
      final double budgetY = baseY -
          (animatedBudgetMinor / chartMaxMinor).clamp(0.0, 1.0) * plotHeight;
      final Paint dashPaint = Paint()
        ..color = alertRed.withValues(alpha: isDark ? 0.72 : 0.65)
        ..strokeWidth = 1.2;
      double dashX = leftPad;
      final double maxDashX = leftPad + plotWidth * refSweep;
      const double dashLen = 5.0;
      const double gapLen = 4.0;
      while (dashX < maxDashX) {
        final double nextX = math.min(dashX + dashLen, maxDashX);
        canvas.drawLine(
          Offset(dashX, budgetY),
          Offset(nextX, budgetY),
          dashPaint,
        );
        dashX += dashLen + gapLen;
      }
    }

    if (points.isEmpty) {
      return;
    }

    final double slotWidth = plotWidth / points.length;
    final double barWidth = (slotWidth * 0.42).clamp(24.0, 44.0);
    final List<Offset> nodeCenters = <Offset>[];
    final List<double> barProgresses = <double>[];

    // Bars growing from 0 height at baseline
    for (int i = 0; i < points.length; i++) {
      final MonthlyTrendPoint point = points[i];
      final bool isActive = i == activeIndex;
      final double centerX = leftPad + (i + 0.5) * slotWidth;
      final double barRise = StatsMotionSpec.barRiseEase(
        revealProgress,
        index: i,
        totalCount: points.length,
        maxStaggerSpread: 0.26,
      );
      barProgresses.add(StatsMotionSpec.clamp01(barRise));

      final double animMinor = animatedMinorByLedger[point.ledgerId] ??
          point.totalSpent.minorUnits.toDouble();
      final double ratio =
          animMinor > 0.5 ? (animMinor / chartMaxMinor).clamp(0.0, 1.0) : 0.0;
      final double targetHeight =
          ratio > 0 ? math.max(5.0, ratio * plotHeight) : 3.0;
      final double barHeight =
          (targetHeight * barRise).clamp(0.0, plotHeight + 4.0);
      final double topY = baseY - barHeight;

      nodeCenters.add(Offset(centerX, ratio > 0 ? topY : baseY - 2.0));

      if (barHeight > 0.4) {
        final RRect rRect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX - barWidth / 2,
            topY,
            barWidth,
            barHeight,
          ),
          topLeft: const Radius.circular(9),
          topRight: const Radius.circular(9),
        );

        if (isActive && barHeight > 6.0) {
          canvas.drawRRect(
            rRect.shift(const Offset(0.0, 2.0)),
            Paint()
              ..color =
                  palette.accentBlue.withValues(alpha: isDark ? 0.24 : 0.16)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0),
          );
        }

        final Paint barPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isActive
                ? <Color>[
                    Color.lerp(palette.accentBlue, Colors.white, 0.16)!,
                    palette.accentBlue,
                    palette.accentBlue.withValues(alpha: isDark ? 0.58 : 0.70),
                  ]
                : <Color>[
                    palette.housingMetallic
                        .withValues(alpha: isDark ? 0.76 : 0.88),
                    palette.housingMetallic
                        .withValues(alpha: isDark ? 0.34 : 0.48),
                  ],
          ).createShader(rRect.outerRect);
        canvas.drawRRect(rRect, barPaint);

        // Subtle luminous top bevel on rising bars
        if (barHeight >= 10.0) {
          canvas.drawLine(
            Offset(centerX - barWidth * 0.28, topY + 2.2),
            Offset(centerX + barWidth * 0.28, topY + 2.2),
            Paint()
              ..color = Colors.white.withValues(
                alpha:
                    isActive ? (isDark ? 0.32 : 0.46) : (isDark ? 0.14 : 0.34),
              )
              ..strokeWidth = 1.6
              ..strokeCap = StrokeCap.round,
          );
        }
      }

      // Month label
      final TextPainter monthTp = TextPainter(
        text: TextSpan(
          text: point.label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
            color: isActive ? palette.accentBlue : palette.textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      monthTp.paint(canvas, Offset(centerX - monthTp.width / 2, baseY + 8));
    }

    // Smooth connecting trend line tracing dynamically left-to-right
    final double lineSweep = StatsMotionSpec.rollEase(
      StatsMotionSpec.clamp01((revealProgress - 0.10) / 0.85),
    );
    if (nodeCenters.length >= 2 && lineSweep > 0.01) {
      final Path fullPath = Path()
        ..moveTo(nodeCenters.first.dx, nodeCenters.first.dy);
      for (int i = 0; i < nodeCenters.length - 1; i++) {
        final Offset p0 = nodeCenters[i];
        final Offset p1 = nodeCenters[i + 1];
        final double midX = (p0.dx + p1.dx) / 2;
        fullPath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      final Path drawnPath = Path();
      for (final ui.PathMetric metric in fullPath.computeMetrics()) {
        drawnPath.addPath(
          metric.extractPath(0.0, metric.length * lineSweep),
          Offset.zero,
        );
      }

      final Paint linePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.82)
            : palette.textPrimary.withValues(alpha: 0.74);
      canvas.drawPath(drawnPath, linePaint);
    }

    // Nodes + rolling value labels riding smoothly atop each growing pillar
    for (int i = 0; i < points.length; i++) {
      final MonthlyTrendPoint point = points[i];
      final bool isActive = i == activeIndex;
      final Offset center = nodeCenters[i];
      final double itemP = barProgresses[i];
      if (itemP <= 0.04) {
        continue;
      }

      final double nodeScale = StatsMotionSpec.clamp01(itemP / 0.35);
      canvas.drawCircle(
        center,
        (isActive ? 5.0 : 3.8) * nodeScale,
        Paint()..color = cardSurface,
      );
      canvas.drawCircle(
        center,
        (isActive ? 3.5 : 2.5) * nodeScale,
        Paint()
          ..color = isActive
              ? palette.accentBlue
              : palette.textSecondary.withValues(alpha: 0.85),
      );

      final double animMinor = animatedMinorByLedger[point.ledgerId] ??
          point.totalSpent.minorUnits.toDouble();
      final String rollingLabel = _formatAnimatedMoney(
        point.totalSpent,
        animMinor,
        itemP,
      );
      final TextPainter valTp = TextPainter(
        text: TextSpan(
          text: rollingLabel,
          style: TextStyle(
            fontSize: 10,
            fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            color: (isActive ? palette.textPrimary : palette.textSecondary)
                .withValues(alpha: nodeScale),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double labelX = (center.dx - valTp.width / 2)
          .clamp(leftPad, size.width - rightPad - valTp.width);
      final double labelY = math.max(2.0, center.dy - valTp.height - 7);
      final RRect labelHalo = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          labelX - 3.5,
          labelY - 1.5,
          valTp.width + 7.0,
          valTp.height + 3.0,
        ),
        const Radius.circular(4.0),
      );
      canvas.drawRRect(
        labelHalo,
        Paint()..color = cardSurface.withValues(alpha: 0.92 * nodeScale),
      );
      valTp.paint(canvas, Offset(labelX, labelY));
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyTrendPainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.points != points ||
        oldDelegate.animatedMinorByLedger != animatedMinorByLedger ||
        oldDelegate.animatedBudgetMinor != animatedBudgetMinor ||
        oldDelegate.animatedChartMaxMinor != animatedChartMaxMinor ||
        oldDelegate.activeIndex != activeIndex ||
        oldDelegate.budgetReference != budgetReference ||
        oldDelegate.revealProgress != revealProgress;
  }
}

// =============================================================================
// Module 6: 固定支出占比 (Paid Fixed + Escrowed Fixed + Flexible Spend)
// =============================================================================

class _FixedExpenseRatioCard extends StatelessWidget {
  const _FixedExpenseRatioCard({
    required this.manifest,
    required this.breakdown,
    required this.revealProgress,
    required this.isPageVisible,
    required this.resetToken,
    super.key,
  });

  final ThemeManifest manifest;
  final FixedExpenseBreakdown breakdown;
  final double revealProgress;
  final bool isPageVisible;
  final Object resetToken;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color paidFixedColor = palette.capsuleColorFor(CapsuleColorKey.sky);
    final Color escrowColor =
        isDark ? const Color(0xFF8B9FD4) : const Color(0xFF6B84B6);
    final Color flexibleColor = palette.capsuleColorFor(CapsuleColorKey.peach);
    final Color trackBg =
        isDark ? const Color(0xFF232730) : const Color(0xFFECEAE3);
    final Color recessedBg =
        isDark ? const Color(0xFF232730) : const Color(0xFFECEAE3);

    final double totalFixedShare =
        breakdown.paidFixedShare + breakdown.escrowedFixedShare;
    final Money totalFixedAmount = breakdown.totalFixedCommitment;
    final double barP = StatsMotionSpec.rollEase(revealProgress);

    return IncrementalMapBuilder<String>(
      values: <String, double>{
        'paidShare': breakdown.paidFixedShare,
        'escrowShare': breakdown.escrowedFixedShare,
        'flexShare': breakdown.flexibleShare,
        'paidMinor': breakdown.paidFixedAmount.minorUnits.toDouble(),
        'escrowMinor': breakdown.escrowedFixedAmount.minorUnits.toDouble(),
        'flexMinor': breakdown.flexibleSpentAmount.minorUnits.toDouble(),
        'totalFixedShare': totalFixedShare,
        'totalFixedMinor': totalFixedAmount.minorUnits.toDouble(),
      },
      isActive: isPageVisible,
      snapImmediately: revealProgress <= 0.0,
      resetToken: resetToken,
      builder: (BuildContext context, Map<String, double> anim) {
        return _StatsCardShell(
          manifest: manifest,
          title: '固定支出占比',
          icon: Icons.lock_clock_rounded,
          isSecondary: true,
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: palette.accentBlue.withValues(alpha: isDark ? 0.18 : 0.11),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '固定合计 ${StatsMotionSpec.formatRollingPercent(anim['totalFixedShare'] ?? 0.0, revealProgress)} · '
              '${_formatAnimatedMoney(totalFixedAmount, anim['totalFixedMinor'] ?? 0.0, revealProgress, forceDecimals: true)}',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                color: palette.accentBlue,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: SizedBox(
                  height: 14,
                  child: CustomPaint(
                    painter: _StackedProgressPainter(
                      segments: <_BarSegmentSpec>[
                        _BarSegmentSpec(
                          fraction: (anim['paidShare'] ?? 0.0) * barP,
                          color: paidFixedColor,
                        ),
                        _BarSegmentSpec(
                          fraction: (anim['escrowShare'] ?? 0.0) * barP,
                          color: escrowColor,
                          striped: true,
                        ),
                        _BarSegmentSpec(
                          fraction: (anim['flexShare'] ?? 0.0) * barP,
                          color: flexibleColor,
                        ),
                      ],
                      trackColor: trackBg,
                      isDark: isDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              _FixedBreakdownRow(
                label: '已核销固定支出',
                targetAmount: breakdown.paidFixedAmount,
                animatedAmountMinor: anim['paidMinor'] ?? 0.0,
                share: anim['paidShare'] ?? 0.0,
                color: paidFixedColor,
                palette: palette,
                revealProgress: StatsMotionSpec.staggeredEase(
                  revealProgress,
                  index: 0,
                  totalCount: 3,
                  maxStaggerSpread: 0.24,
                ),
              ),
              const SizedBox(height: 8),
              _FixedBreakdownRow(
                label: '待交封存固定支出',
                targetAmount: breakdown.escrowedFixedAmount,
                animatedAmountMinor: anim['escrowMinor'] ?? 0.0,
                share: anim['escrowShare'] ?? 0.0,
                color: escrowColor,
                striped: true,
                palette: palette,
                revealProgress: StatsMotionSpec.staggeredEase(
                  revealProgress,
                  index: 1,
                  totalCount: 3,
                  maxStaggerSpread: 0.24,
                ),
              ),
              const SizedBox(height: 8),
              _FixedBreakdownRow(
                label: '弹性日常消费',
                targetAmount: breakdown.flexibleSpentAmount,
                animatedAmountMinor: anim['flexMinor'] ?? 0.0,
                share: anim['flexShare'] ?? 0.0,
                color: flexibleColor,
                palette: palette,
                revealProgress: StatsMotionSpec.staggeredEase(
                  revealProgress,
                  index: 2,
                  totalCount: 3,
                  maxStaggerSpread: 0.24,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: recessedBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.info_outline_rounded,
                        size: 14,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '待交封存的固定账单已提前预留并计入固定支出占比，避免月初尚未扣款时固定占比误显为 0%。',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FixedBreakdownRow extends StatelessWidget {
  const _FixedBreakdownRow({
    required this.label,
    required this.targetAmount,
    required this.animatedAmountMinor,
    required this.share,
    required this.color,
    required this.palette,
    required this.revealProgress,
    this.striped = false,
  });

  final String label;
  final Money targetAmount;
  final double animatedAmountMinor;
  final double share;
  final Color color;
  final bool striped;
  final ThemePalette palette;
  final double revealProgress;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        _SwatchDot(color: color, striped: striped, size: 10),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(
            StatsMotionSpec.formatRollingPercent(share, revealProgress),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              color: palette.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 76,
          child: Text(
            _formatAnimatedMoney(
              targetAmount,
              animatedAmountMinor,
              revealProgress,
              forceDecimals: true,
            ),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              color: palette.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Shared Vector Painting Primitives
// =============================================================================

class _BarSegmentSpec {
  const _BarSegmentSpec({
    required this.fraction,
    required this.color,
    this.striped = false,
  });

  final double fraction;
  final Color color;
  final bool striped;
}

class _StackedProgressPainter extends CustomPainter {
  const _StackedProgressPainter({
    required this.segments,
    required this.trackColor,
    required this.isDark,
  });

  final List<_BarSegmentSpec> segments;
  final Color trackColor;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect fullRect = Offset.zero & size;
    canvas.drawRect(fullRect, Paint()..color = trackColor);

    double cursorX = 0.0;
    for (final _BarSegmentSpec seg in segments) {
      final double clamped = seg.fraction.clamp(0.0, 1.0);
      if (clamped <= 0.0) {
        continue;
      }
      final double segWidth = math.min(
        size.width - cursorX,
        clamped * size.width,
      );
      if (segWidth <= 0.0) {
        continue;
      }
      final Rect segRect = Rect.fromLTWH(cursorX, 0, segWidth, size.height);
      canvas.drawRect(
        segRect,
        Paint()
          ..color = seg.striped
              ? seg.color.withValues(alpha: isDark ? 0.45 : 0.38)
              : seg.color,
      );

      if (seg.striped) {
        canvas.save();
        canvas.clipRect(segRect);
        final Paint stripePaint = Paint()
          ..color = Colors.white.withValues(alpha: isDark ? 0.32 : 0.62)
          ..strokeWidth = 2.0;
        for (double sx = cursorX - size.height;
            sx < cursorX + segWidth + size.height;
            sx += 6.5) {
          canvas.drawLine(
            Offset(sx, size.height),
            Offset(sx + size.height, 0),
            stripePaint,
          );
        }
        canvas.restore();
      }

      cursorX += segWidth;
    }

    // Subtle top jelly-glass specular sheen across filled progress portion.
    if (cursorX > 2.0 && size.height >= 6.0) {
      final Rect sheenRect = Rect.fromLTWH(0, 0, cursorX, size.height * 0.45);
      canvas.drawRect(
        sheenRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Colors.white.withValues(alpha: isDark ? 0.18 : 0.34),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(sheenRect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StackedProgressPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.isDark != isDark;
  }
}

class _SwatchDot extends StatelessWidget {
  const _SwatchDot({
    required this.color,
    this.striped = false,
    this.size = 9,
  });

  final Color color;
  final bool striped;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _StackedProgressPainter(
            segments: <_BarSegmentSpec>[
              _BarSegmentSpec(
                fraction: 1.0,
                color: color,
                striped: striped,
              ),
            ],
            trackColor: Colors.transparent,
            isDark: false,
          ),
        ),
      ),
    );
  }
}

String _formatAnimatedMoney(
  Money target,
  double animatedMinor,
  double revealProgress, {
  bool forceDecimals = false,
}) {
  final bool keepDecimals =
      forceDecimals || (target.minorUnits.abs() % 100 != 0);
  return StatsMotionSpec.rollMoney(
    Money(animatedMinor.round()),
    revealProgress,
  ).formatWithSymbol(forceDecimals: keepDecimals);
}

int _niceCeilingMinor(int rawMinor) {
  if (rawMinor <= 0) {
    return 10000; // ¥100
  }
  final double major = rawMinor / 100.0;
  final double exponent =
      math.pow(10, (math.log(major) / math.ln10).floor()).toDouble();
  final double fraction = major / exponent;
  final double niceFraction;
  if (fraction <= 1.0) {
    niceFraction = 1.0;
  } else if (fraction <= 1.5) {
    niceFraction = 1.5;
  } else if (fraction <= 2.0) {
    niceFraction = 2.0;
  } else if (fraction <= 3.0) {
    niceFraction = 3.0;
  } else if (fraction <= 5.0) {
    niceFraction = 5.0;
  } else if (fraction <= 8.0) {
    niceFraction = 8.0;
  } else {
    niceFraction = 10.0;
  }
  return (niceFraction * exponent * 100).round();
}
