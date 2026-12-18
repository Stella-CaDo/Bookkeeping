import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/features/ledger/widgets/transaction_detail_sheet.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/dashed_receipt_divider.dart';
import 'package:capsule_ledger/shared/widgets/gooey_selection_track.dart';
import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:capsule_ledger/shared/widgets/month_switcher.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// ② 流水 — Grouped-by-day transaction ledger page with live search, category
/// filtering, month switching, and 1-tap transaction editing.
class LedgerPage extends ConsumerStatefulWidget {
  /// Creates a [LedgerPage].
  const LedgerPage({
    super.key,
    this.isVisible = true,
    this.onToggleTheme,
    this.onOpenQuickEntry,
  });

  /// Whether this tab is currently visible in the host `IndexedStack`.
  final bool isVisible;

  /// Invoked with the top-right theme button's global center for Ink Drop flip.
  final ValueChanged<Offset>? onToggleTheme;

  /// Optional callback invoked from the empty state CTA to open quick entry.
  final VoidCallback? onOpenQuickEntry;

  @override
  ConsumerState<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends ConsumerState<LedgerPage> {
  static const List<String> _weekdayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  bool _isSearchExpanded = false;
  String _searchQuery = '';
  String? _selectedCategoryId;

  String? _knownLedgerId;
  final Set<String> _knownTxIds = <String>{};
  final Set<String> _newlyAddedTxIds = <String>{};
  final Map<String, Timer> _newTxCleanupTimers = <String, Timer>{};

  // Memoized filter & day-grouping cache to avoid re-sorting on unrelated rebuilds.
  List<LedgerTransaction>? _cachedSourceTxs;
  List<BudgetCategory>? _cachedCategories;
  String? _cachedCategoryFilter;
  String? _cachedQuery;
  List<LedgerTransaction> _cachedFilteredTxs = const <LedgerTransaction>[];
  List<_DayTransactionGroup> _cachedDayGroups = const <_DayTransactionGroup>[];
  Money _cachedFilteredSpent = Money.zero;
  Widget? _cachedBuiltTree;

  @override
  void dispose() {
    for (final Timer timer in _newTxCleanupTimers.values) {
      timer.cancel();
    }
    _newTxCleanupTimers.clear();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _syncKnownTransactions(MonthlyBudgetSnapshot snapshot) {
    final Set<String> currentIds = <String>{
      for (final LedgerTransaction tx in snapshot.transactions) tx.id,
    };

    if (_knownLedgerId != snapshot.ledgerId) {
      for (final Timer timer in _newTxCleanupTimers.values) {
        timer.cancel();
      }
      _newTxCleanupTimers.clear();
      _newlyAddedTxIds.clear();
      _knownLedgerId = snapshot.ledgerId;
      _knownTxIds
        ..clear()
        ..addAll(currentIds);
      return;
    }

    for (final LedgerTransaction tx in snapshot.transactions) {
      if (_knownTxIds.add(tx.id)) {
        _newlyAddedTxIds.add(tx.id);
        _newTxCleanupTimers[tx.id]?.cancel();
        _newTxCleanupTimers[tx.id] = Timer(
          const Duration(milliseconds: 420),
          () {
            _newTxCleanupTimers.remove(tx.id);
            if (!mounted) {
              return;
            }
            if (_newlyAddedTxIds.remove(tx.id)) {
              setState(() {});
            }
          },
        );
      }
    }

    _knownTxIds.removeWhere((String id) => !currentIds.contains(id));
    for (final String id in _newlyAddedTxIds.toList(growable: false)) {
      if (!currentIds.contains(id)) {
        _newlyAddedTxIds.remove(id);
        _newTxCleanupTimers.remove(id)?.cancel();
      }
    }
  }

  void _toggleSearch() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _isSearchExpanded = !_isSearchExpanded;
      if (_isSearchExpanded) {
        _searchFocusNode.requestFocus();
      } else {
        _searchController.clear();
        _searchQuery = '';
        _searchFocusNode.unfocus();
      }
    });
  }

  void _clearFilters() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectedCategoryId = null;
      _searchController.clear();
      _searchQuery = '';
    });
  }

  bool _isSameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dayHeaderLabel(DateTime day, DateTime referenceDate) {
    if (_isSameCalendarDay(day, referenceDate)) {
      return '今天';
    }
    final DateTime yesterday = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day - 1,
    );
    if (_isSameCalendarDay(day, yesterday)) {
      return '昨天';
    }
    final String weekday = _weekdayLabels[(day.weekday - 1).clamp(0, 6)];
    return '${day.month}月${day.day}日 $weekday';
  }

  String _daySecondaryDate(DateTime day, DateTime referenceDate) {
    final DateTime yesterday = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day - 1,
    );
    if (_isSameCalendarDay(day, referenceDate) ||
        _isSameCalendarDay(day, yesterday)) {
      return '${day.month}月${day.day}日';
    }
    return '';
  }

  String _sourceLabel(LedgerTransactionSource source) {
    return switch (source) {
      LedgerTransactionSource.knobDispense => '旋钮快记',
      LedgerTransactionSource.manualEntry => '精确记账',
      LedgerTransactionSource.fixedBillSettlement => '固定账单核销',
    };
  }

  String _formatTime(DateTime dt) {
    final String hh = dt.hour.toString().padLeft(2, '0');
    final String mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  List<_DayTransactionGroup> _buildDayGroups(
    List<LedgerTransaction> transactions,
  ) {
    final Map<DateTime, List<LedgerTransaction>> grouped =
        <DateTime, List<LedgerTransaction>>{};
    for (final LedgerTransaction tx in transactions) {
      final DateTime dayKey = DateTime(
        tx.occurredAt.year,
        tx.occurredAt.month,
        tx.occurredAt.day,
      );
      grouped.putIfAbsent(dayKey, () => <LedgerTransaction>[]).add(tx);
    }

    final List<DateTime> sortedDays = grouped.keys.toList(growable: false)
      ..sort((DateTime a, DateTime b) => b.compareTo(a));

    return sortedDays.map((DateTime day) {
      final List<LedgerTransaction> dayTxs =
          List<LedgerTransaction>.of(grouped[day]!)
            ..sort((LedgerTransaction a, LedgerTransaction b) {
              final int byTime = b.occurredAt.compareTo(a.occurredAt);
              if (byTime != 0) {
                return byTime;
              }
              return b.id.compareTo(a.id);
            });
      final Money totalSpent = dayTxs.fold<Money>(
        Money.zero,
        (Money sum, LedgerTransaction tx) => sum + tx.amount,
      );
      return _DayTransactionGroup(
        date: day,
        transactions: dayTxs,
        totalSpent: totalSpent,
      );
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isVisible) {
      return _cachedBuiltTree ?? const SizedBox.shrink();
    }
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final ({
      MonthlyBudgetSnapshot activeSnapshot,
      MonthlySummary committedSummary,
      DateTime referenceDate,
      List<MonthlyBudgetSnapshot> months,
    }) committed = ref.watch(
      stage1MachineControllerProvider.select(
        (Stage1MachineState s) => (
          activeSnapshot: s.activeSnapshot,
          committedSummary: s.committedSummary,
          referenceDate: s.referenceDate,
          months: s.months,
        ),
      ),
    );
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final MonthlyBudgetSnapshot snapshot = committed.activeSnapshot;
    _syncKnownTransactions(snapshot);
    final List<BudgetCategory> categories = snapshot.categories;
    final Map<String, BudgetCategory> categoryMap = <String, BudgetCategory>{
      for (final BudgetCategory cat in categories) cat.id: cat,
    };

    final String? effectiveCategoryId = _selectedCategoryId != null &&
            categoryMap.containsKey(_selectedCategoryId)
        ? _selectedCategoryId
        : null;
    final String normalizedQuery = _searchQuery.trim().toLowerCase();

    if (!identical(_cachedSourceTxs, snapshot.transactions) ||
        !identical(_cachedCategories, categories) ||
        _cachedCategoryFilter != effectiveCategoryId ||
        _cachedQuery != normalizedQuery) {
      _cachedSourceTxs = snapshot.transactions;
      _cachedCategories = categories;
      _cachedCategoryFilter = effectiveCategoryId;
      _cachedQuery = normalizedQuery;
      _cachedFilteredTxs = snapshot.transactions.where(
        (LedgerTransaction tx) {
          if (effectiveCategoryId != null &&
              tx.categoryId != effectiveCategoryId) {
            return false;
          }
          if (normalizedQuery.isEmpty) {
            return true;
          }
          final String catName =
              (categoryMap[tx.categoryId]?.name ?? '').toLowerCase();
          final String note = tx.note.toLowerCase();
          final String formattedPlain = tx.amount
              .format(withThousandsSeparator: false, forceDecimals: true)
              .toLowerCase();
          final String formattedCompact =
              tx.amount.format(withThousandsSeparator: false).toLowerCase();
          final String sourceText = _sourceLabel(tx.source).toLowerCase();
          return note.contains(normalizedQuery) ||
              catName.contains(normalizedQuery) ||
              formattedPlain.contains(normalizedQuery) ||
              formattedCompact.contains(normalizedQuery) ||
              sourceText.contains(normalizedQuery);
        },
      ).toList(growable: false);
      _cachedDayGroups = _buildDayGroups(_cachedFilteredTxs);
      _cachedFilteredSpent = _cachedFilteredTxs.fold<Money>(
        Money.zero,
        (Money sum, LedgerTransaction tx) => sum + tx.amount,
      );
    }

    final List<LedgerTransaction> filtered = _cachedFilteredTxs;
    final bool hasActiveFilters =
        effectiveCategoryId != null || normalizedQuery.isNotEmpty;
    final Money summarySpent = hasActiveFilters
        ? _cachedFilteredSpent
        : committed.committedSummary.totalSpent;
    Money summaryEscrow = committed.committedSummary.unpaidEscrowTotal;
    if (effectiveCategoryId != null) {
      summaryEscrow = Money.zero;
      for (final CategoryBalance balance
          in committed.committedSummary.categoryBalances) {
        if (balance.categoryId == effectiveCategoryId) {
          summaryEscrow = balance.unpaidEscrow;
          break;
        }
      }
    }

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

    final List<_DayTransactionGroup> dayGroups = _cachedDayGroups;
    final bool isCompact = MediaQuery.sizeOf(context).height < 730.0;

    return _cachedBuiltTree = ColoredBox(
      color: palette.isSpecial ? Colors.transparent : palette.background,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Top bar (aligned with Home header metrics)
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 10 : 12,
                isCompact ? 4 : 8,
                isCompact ? 10 : 12,
                8,
              ),
              child: _LedgerTopBar(
                manifest: manifest,
                title: '流水',
                windowMonths: quickWindowMonths,
                currentCalendarMonth: currentCalendarMonth,
                monthsWithTransactions: monthsWithTransactions,
                isSearchExpanded: _isSearchExpanded,
                compact: isCompact,
                onSelectYearMonth: controller.selectYearMonth,
                onToggleSearch: _toggleSearch,
                onToggleTheme: widget.onToggleTheme,
              ),
            ),

            // Expandable Search bar
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: _isSearchExpanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: palette.accentBlue
                                .withValues(alpha: isDark ? 0.55 : 0.40),
                            width: 0.95,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: isDark ? 0.28 : 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: palette.accentBlue,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                key: const ValueKey<String>(
                                  'ledger_search_input',
                                ),
                                controller: _searchController,
                                focusNode: _searchFocusNode,
                                onChanged: (String value) {
                                  setState(() {
                                    _searchQuery = value;
                                  });
                                },
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: palette.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  hintText: '搜索备注、分类名或金额…',
                                  hintStyle: TextStyle(
                                    fontSize: 13,
                                    color: palette.textSecondary
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ),
                            if (_searchQuery.isNotEmpty)
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  setState(() {
                                    _searchController.clear();
                                    _searchQuery = '';
                                  });
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.cancel_rounded,
                                    size: 16,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            // Horizontally scrollable sticky-gooey Category Filter Strip (全部 + all 6 categories)
            _GooeyCategoryFilterBar(
              manifest: manifest,
              categories: categories,
              selectedCategoryId: effectiveCategoryId,
              onSelectCategory: (String? nextId) {
                unawaited(HapticFeedback.selectionClick());
                setState(() {
                  _selectedCategoryId = nextId;
                });
              },
            ),
            const SizedBox(height: 10),

            // Compact Monthly Summary Strip (unified position across all themes)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _MonthlySummaryStrip(
                manifest: manifest,
                spentLabel: hasActiveFilters ? '筛选支出' : '本月支出',
                spent: summarySpent,
                transactionCount: filtered.length,
                unpaidEscrow: summaryEscrow,
              ),
            ),
            const SizedBox(height: 10),

            // Grouped-by-day Transaction List or Empty State
            Expanded(
              child: dayGroups.isEmpty
                  ? _LedgerEmptyState(
                      manifest: manifest,
                      month: snapshot.month,
                      hasActiveFilters: hasActiveFilters,
                      onClearFilters: _clearFilters,
                      onOpenQuickEntry: widget.onOpenQuickEntry,
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                      itemCount: dayGroups.length,
                      itemBuilder: (BuildContext context, int index) {
                        final _DayTransactionGroup group = dayGroups[index];
                        final bool isEntireDayNew =
                            group.transactions.isNotEmpty &&
                                group.transactions.every(
                                  (LedgerTransaction tx) =>
                                      _newlyAddedTxIds.contains(tx.id),
                                );
                        final Widget receiptCard = RepaintBoundary(
                          child: _DailyReceiptCard(
                            manifest: manifest,
                            date: group.date,
                            dayTitle: _dayHeaderLabel(
                              group.date,
                              committed.referenceDate,
                            ),
                            daySubtitle: _daySecondaryDate(
                              group.date,
                              committed.referenceDate,
                            ),
                            dayTotal: group.totalSpent,
                            transactions: group.transactions,
                            newlyAddedTxIds: isEntireDayNew
                                ? const <String>{}
                                : _newlyAddedTxIds,
                            categoryMap: categoryMap,
                            sourceLabelBuilder: _sourceLabel,
                            timeFormatter: _formatTime,
                            onTapTransaction: (LedgerTransaction tx) {
                              unawaited(HapticFeedback.selectionClick());
                              unawaited(
                                showTransactionDetailSheet(
                                  context,
                                  transaction: tx,
                                ),
                              );
                            },
                          ),
                        );

                        return Padding(
                          padding: EdgeInsets.only(
                            bottom: index == dayGroups.length - 1 ? 0 : 16,
                          ),
                          child: isEntireDayNew
                              ? _ReceiptPrintInTransition(
                                  key: ValueKey<String>(
                                    'receipt_print_day_${group.date.year}_${group.date.month}_${group.date.day}',
                                  ),
                                  child: receiptCard,
                                )
                              : receiptCard,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayTransactionGroup {
  const _DayTransactionGroup({
    required this.date,
    required this.transactions,
    required this.totalSpent,
  });

  final DateTime date;
  final List<LedgerTransaction> transactions;
  final Money totalSpent;
}

class _LedgerTopBar extends StatelessWidget {
  const _LedgerTopBar({
    required this.manifest,
    required this.title,
    required this.windowMonths,
    required this.currentCalendarMonth,
    required this.monthsWithTransactions,
    required this.isSearchExpanded,
    required this.compact,
    required this.onSelectYearMonth,
    required this.onToggleSearch,
    this.onToggleTheme,
  });

  final ThemeManifest manifest;
  final String title;
  final List<YearMonth> windowMonths;
  final YearMonth currentCalendarMonth;
  final Set<String> monthsWithTransactions;
  final bool isSearchExpanded;
  final bool compact;
  final YearMonthSelectedCallback onSelectYearMonth;
  final VoidCallback onToggleSearch;
  final ValueChanged<Offset>? onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final double buttonSize = compact ? 30.0 : 32.0;
    final Color controlBg =
        isDark ? palette.surfaceElevated : palette.housingPrimary;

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
          keyPrefix: 'ledger_month_tab_',
          compact: compact,
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: buttonSize,
          height: buttonSize,
          child: IconButton(
            key: const ValueKey<String>('ledger_search_toggle'),
            tooltip: isSearchExpanded ? '收起搜索' : '搜索流水',
            padding: EdgeInsets.zero,
            onPressed: onToggleSearch,
            style: IconButton.styleFrom(
              backgroundColor: isSearchExpanded
                  ? palette.accentBlue.withValues(alpha: isDark ? 0.24 : 0.14)
                  : controlBg,
              foregroundColor:
                  isSearchExpanded ? palette.accentBlue : palette.textPrimary,
              side: BorderSide(
                color: isSearchExpanded
                    ? palette.accentBlue.withValues(alpha: 0.55)
                    : palette.housingMetallic.withValues(
                        alpha: isDark ? 0.42 : 0.65,
                      ),
                width: 0.75,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: Icon(
              isSearchExpanded
                  ? Icons.search_off_rounded
                  : Icons.search_rounded,
              size: compact ? 16.5 : 17.5,
            ),
          ),
        ),
        if (onToggleTheme != null) ...<Widget>[
          const SizedBox(width: 6),
          InkThemeToggleButton(
            key: const ValueKey<String>('ledger_theme_toggle_button'),
            manifest: manifest,
            size: buttonSize,
            onToggleFromOrigin: onToggleTheme!,
          ),
        ],
      ],
    );
  }
}

class _GooeyCategoryFilterBar extends StatefulWidget {
  const _GooeyCategoryFilterBar({
    required this.manifest,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelectCategory,
  });

  final ThemeManifest manifest;
  final List<BudgetCategory> categories;
  final String? selectedCategoryId;
  final ValueChanged<String?> onSelectCategory;

  @override
  State<_GooeyCategoryFilterBar> createState() =>
      _GooeyCategoryFilterBarState();
}

class _GooeyCategoryFilterBarState extends State<_GooeyCategoryFilterBar>
    with SingleTickerProviderStateMixin {
  static const double _chipHeight = 36.0;
  static const double _chipGap = 7.0;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _trackKey = GlobalKey();
  final Map<int, GlobalKey> _slotKeys = <int, GlobalKey>{};

  late final AnimationController _slideController;
  Rect? _fromRect;
  Rect? _toRect;
  List<Color>? _fromColors;
  List<Color>? _toColors;
  int _selectedIndex = 0;

  int _resolveIndex(String? categoryId, List<BudgetCategory> categories) {
    if (categoryId == null) {
      return 0;
    }
    final int idx =
        categories.indexWhere((BudgetCategory c) => c.id == categoryId);
    return idx >= 0 ? idx + 1 : 0;
  }

  GlobalKey _keyForSlot(int index) =>
      _slotKeys.putIfAbsent(index, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _selectedIndex =
        _resolveIndex(widget.selectedCategoryId, widget.categories);
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _captureRestRect());
  }

  @override
  void didUpdateWidget(_GooeyCategoryFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int nextIndex =
        _resolveIndex(widget.selectedCategoryId, widget.categories);
    final bool indexChanged = nextIndex != _selectedIndex;
    final bool themeChanged =
        widget.manifest.id != oldWidget.manifest.id ||
        widget.categories.length != oldWidget.categories.length;

    if (indexChanged) {
      final Rect? currentRect = _currentVisualRect() ??
          _measureSlotRect(_selectedIndex);
      final List<Color> currentColors = _colorsForIndex(
        _selectedIndex,
        oldWidget.manifest,
        oldWidget.categories,
      );
      _selectedIndex = nextIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        final Rect? targetRect = _measureSlotRect(nextIndex);
        if (targetRect == null) {
          return;
        }
        final List<Color> targetColors = _colorsForIndex(
          nextIndex,
          widget.manifest,
          widget.categories,
        );
        final bool disableAnimations =
            MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        _fromRect = currentRect ?? targetRect;
        _toRect = targetRect;
        _fromColors = currentColors;
        _toColors = targetColors;
        if (disableAnimations ||
            (_fromRect!.center.dx - _toRect!.center.dx).abs() < 1.0) {
          _slideController.value = 1.0;
        } else {
          _slideController.duration = GooeyRectGeometry.durationForTravel(
            _toRect!.center.dx - _fromRect!.center.dx,
            targetRect.width,
          );
          unawaited(_slideController.forward(from: 0.0));
        }
        _ensureSlotVisible(nextIndex);
        setState(() {});
      });
    } else if (themeChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _captureRestRect());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  void _captureRestRect() {
    if (!mounted) {
      return;
    }
    final Rect? measured = _measureSlotRect(_selectedIndex);
    if (measured != null) {
      final List<Color> colors = _colorsForIndex(
        _selectedIndex,
        widget.manifest,
        widget.categories,
      );
      setState(() {
        _fromRect = measured;
        _toRect = measured;
        _fromColors = colors;
        _toColors = colors;
      });
    }
  }

  Rect? _measureSlotRect(int index) {
    final RenderObject? trackObj = _trackKey.currentContext?.findRenderObject();
    final RenderObject? slotObj =
        _slotKeys[index]?.currentContext?.findRenderObject();
    if (trackObj is RenderBox &&
        slotObj is RenderBox &&
        trackObj.hasSize &&
        slotObj.hasSize) {
      final Offset offset = slotObj.localToGlobal(
        Offset.zero,
        ancestor: trackObj,
      );
      return offset & slotObj.size;
    }
    return null;
  }

  Rect? _currentVisualRect() {
    if (_fromRect == null || _toRect == null) {
      return null;
    }
    if (!_slideController.isAnimating) {
      return _toRect;
    }
    final GooeyRectGeometry geo = GooeyRectGeometry.computeRectTransition(
      fromRect: _fromRect!,
      toRect: _toRect!,
      t: _slideController.value,
      cornerRadius: _chipHeight * 0.5,
    );
    return geo.mainRect;
  }

  void _ensureSlotVisible(int index) {
    final BuildContext? slotCtx = _slotKeys[index]?.currentContext;
    if (slotCtx == null) {
      return;
    }
    unawaited(
      Scrollable.ensureVisible(
        slotCtx,
        alignment: 0.45,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  List<Color> _colorsForIndex(
    int index,
    ThemeManifest manifest,
    List<BudgetCategory> categories,
  ) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final BudgetCategory? category =
        (index > 0 && index - 1 < categories.length)
            ? categories[index - 1]
            : null;
    if (category == null) {
      if (palette.isSpecial) {
        return <Color>[
          Color.lerp(palette.accentBlue, Colors.white, isDark ? 0.18 : 0.30)!,
          palette.accentBlue,
          Color.lerp(palette.accentBlue, Colors.black, 0.20)!,
        ];
      }
      return isDark
          ? <Color>[
              Color.lerp(palette.surfaceElevated, Colors.white, 0.08)!,
              palette.surfaceElevated,
            ]
          : <Color>[
              Color.lerp(palette.textPrimary, Colors.white, 0.10)!,
              palette.textPrimary,
            ];
    }
    final Color tint = palette.capsuleColorFor(category.colorKey);
    if (palette.isSpecial) {
      return <Color>[
        Color.lerp(tint, Colors.white, isDark ? 0.20 : 0.34)!,
        tint,
        Color.lerp(tint, Colors.black, 0.18)!,
      ];
    }
    return <Color>[
      Color.lerp(tint, Colors.white, isDark ? 0.10 : 0.24)!,
      Color.lerp(tint, Colors.black, isDark ? 0.12 : 0.06)!,
    ];
  }

  Color _borderForIndex(int index) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;
    if (palette.isSpecial) {
      return Colors.white.withValues(alpha: isDark ? 0.36 : 0.78);
    }
    final BudgetCategory? category =
        (index > 0 && index - 1 < widget.categories.length)
            ? widget.categories[index - 1]
            : null;
    if (category == null) {
      return isDark
          ? palette.housingMetallic.withValues(alpha: 0.70)
          : palette.textPrimary;
    }
    return palette
        .capsuleColorFor(category.colorKey)
        .withValues(alpha: isDark ? 0.85 : 0.78);
  }

  List<Color> _lerpColors(List<Color> a, List<Color> b, double t) {
    final int len = math.max(a.length, b.length);
    return List<Color>.generate(len, (int i) {
      final Color ca = a[math.min(i, a.length - 1)];
      final Color cb = b[math.min(i, b.length - 1)];
      return Color.lerp(ca, cb, t)!;
    });
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && _scrollController.hasClients) {
      final double delta = event.scrollDelta.dx.abs() > 0.1
          ? event.scrollDelta.dx
          : event.scrollDelta.dy;
      final ScrollPosition pos = _scrollController.position;
      final double target =
          (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((target - pos.pixels).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = widget.manifest;
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final double chipRadius = palette.isSilver ? 10.0 : _chipHeight * 0.5;
    final List<Color> fallbackColors =
        _colorsForIndex(_selectedIndex, manifest, widget.categories);

    return SizedBox(
      height: _chipHeight + 4.0,
      child: Listener(
        onPointerSignal: _handlePointerSignal,
        child: SingleChildScrollView(
          key: const ValueKey<String>('ledger_category_scroll'),
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Stack(
            key: _trackKey,
            alignment: Alignment.centerLeft,
            children: <Widget>[
              // Sticky gooey liquid selection pill sliding & color-morphing behind chips.
              if (_fromRect != null && _toRect != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _slideController,
                        builder: (BuildContext context, Widget? _) {
                          final double t = _slideController.value;
                          final GooeyRectGeometry geo =
                              GooeyRectGeometry.computeRectTransition(
                            fromRect: _fromRect!,
                            toRect: _toRect!,
                            t: t,
                            cornerRadius: chipRadius,
                            peakSigma: 4.8,
                          );
                          final List<Color> activeColors = _lerpColors(
                            _fromColors ?? fallbackColors,
                            _toColors ?? fallbackColors,
                            Curves.easeInOut.transform(t),
                          );
                          return CustomPaint(
                            key: const ValueKey<String>(
                              'ledger_gooey_filter_indicator',
                            ),
                            painter: GooeyLiquidPainter(
                              geometry: geo,
                              fillColors: activeColors,
                              borderColor: _borderForIndex(_selectedIndex),
                              shadowColor: activeColors.first.withValues(
                                alpha: isDark ? 0.42 : 0.24,
                              ),
                              sheenAlpha: isDark ? 0.16 : 0.34,
                              shadowBlur: 6.5,
                              shadowOffsetY: 1.8,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

              // Row of `全部` + all 6 categories (`吃饭`, `水果`, `衣物`, `日用`, `零食`, `其他`).
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  KeyedSubtree(
                    key: _keyForSlot(0),
                    child: _CategoryFilterChip(
                      key: const ValueKey<String>('ledger_filter_all'),
                      label: '全部',
                      selected: _selectedIndex == 0,
                      manifest: manifest,
                      onTap: () => widget.onSelectCategory(null),
                    ),
                  ),
                  for (int i = 0; i < widget.categories.length; i++) ...<Widget>[
                    const SizedBox(width: _chipGap),
                    KeyedSubtree(
                      key: _keyForSlot(i + 1),
                      child: _CategoryFilterChip(
                        key: ValueKey<String>(
                          'ledger_filter_${widget.categories[i].id}',
                        ),
                        label: widget.categories[i].name,
                        category: widget.categories[i],
                        selected: _selectedIndex == i + 1,
                        manifest: manifest,
                        onTap: () {
                          final String id = widget.categories[i].id;
                          widget.onSelectCategory(
                            widget.selectedCategoryId == id ? null : id,
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryFilterChip extends StatelessWidget {
  const _CategoryFilterChip({
    required this.label,
    required this.selected,
    required this.manifest,
    required this.onTap,
    super.key,
    this.category,
  });

  final String label;
  final BudgetCategory? category;
  final bool selected;
  final ThemeManifest manifest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final double chipRadius = palette.isSilver ? 10.0 : 18.0;

    final Color textColor = selected
        ? (category == null && !palette.isSpecial && isDark
            ? palette.textPrimary
            : Colors.white)
        : (palette.isSpecial ? palette.textPrimary : palette.textSecondary);

    final Widget innerContent = SizedBox(
      height: 36,
      child: Padding(
        padding: EdgeInsets.fromLTRB(category != null ? 6 : 13, 0, 12, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (category != null) ...<Widget>[
              CategoryBadge.fromCategory(
                manifest: manifest,
                category: category!,
                size: 22,
                isCircular: true,
                highlighted: selected,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );

    // When selected, let the animated gooey liquid blob behind render the fill!
    if (selected) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: innerContent,
      );
    }

    if (palette.isSpecial) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: FinishPanel(
          palette: palette,
          radius: chipRadius,
          child: innerContent,
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(chipRadius),
          border: Border.all(
            color: palette.housingMetallic.withValues(
              alpha: isDark ? 0.48 : 0.72,
            ),
            width: 0.85,
          ),
        ),
        child: innerContent,
      ),
    );
  }
}

class _MonthlySummaryStrip extends StatelessWidget {
  const _MonthlySummaryStrip({
    required this.manifest,
    required this.spentLabel,
    required this.spent,
    required this.transactionCount,
    required this.unpaidEscrow,
  });

  final ThemeManifest manifest;
  final String spentLabel;
  final Money spent;
  final int transactionCount;
  final Money unpaidEscrow;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Widget strip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: palette.isSpecial
          ? null
          : BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: palette.housingMetallic
                    .withValues(alpha: isDark ? 0.42 : 0.65),
                width: 0.85,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                spentLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                spent.formatWithSymbol(),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
          Text(
            '·',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: palette.textSecondary.withValues(alpha: 0.55),
            ),
          ),
          Text(
            '共 $transactionCount 笔',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
              color: palette.textSecondary,
            ),
          ),
          if (unpaidEscrow.isPositive)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color:
                    isDark ? palette.surfaceElevated : palette.housingPrimary,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: palette.housingMetallic
                      .withValues(alpha: isDark ? 0.60 : 0.85),
                  width: 0.75,
                ),
              ),
              child: Text(
                '待交封存 ${unpaidEscrow.formatWithSymbol()}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: palette.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
    return palette.isSpecial
        ? FinishPanel(
            palette: palette,
            radius: palette.isSilver ? 11 : 14,
            child: strip,
          )
        : strip;
  }
}

Path _buildReceiptPath(
  Size size, {
  required double topRadius,
  required double toothDepth,
  required double targetToothWidth,
}) {
  final Path path = Path();
  if (size.width <= 0 || size.height <= toothDepth) {
    path.addRect(Offset.zero & size);
    return path;
  }

  final double r = topRadius.clamp(0.0, size.width / 2.0);
  final double bottomBaseY = size.height - toothDepth;

  path
    ..moveTo(0, r)
    ..arcToPoint(
      Offset(r, 0),
      radius: Radius.circular(r),
    )
    ..lineTo(size.width - r, 0)
    ..arcToPoint(
      Offset(size.width, r),
      radius: Radius.circular(r),
    )
    ..lineTo(size.width, bottomBaseY);

  final int teethCount = (size.width / targetToothWidth).round().clamp(12, 64);
  final double step = size.width / teethCount;

  for (int i = 0; i < teethCount; i++) {
    final double rightX = size.width - i * step;
    final double midX = rightX - step * 0.5;
    final double leftX = i == teethCount - 1 ? 0.0 : rightX - step;
    path
      ..lineTo(midX, size.height)
      ..lineTo(leftX, bottomBaseY);
  }

  path.close();
  return path;
}

class _ReceiptEdgeClipper extends CustomClipper<Path> {
  const _ReceiptEdgeClipper({
    required this.topRadius,
    required this.toothDepth,
    required this.targetToothWidth,
  });

  final double topRadius;
  final double toothDepth;
  final double targetToothWidth;

  @override
  Path getClip(Size size) => _buildReceiptPath(
        size,
        topRadius: topRadius,
        toothDepth: toothDepth,
        targetToothWidth: targetToothWidth,
      );

  @override
  bool shouldReclip(covariant _ReceiptEdgeClipper oldClipper) {
    return oldClipper.topRadius != topRadius ||
        oldClipper.toothDepth != toothDepth ||
        oldClipper.targetToothWidth != targetToothWidth;
  }
}

class _ReceiptPaperPainter extends CustomPainter {
  const _ReceiptPaperPainter({
    required this.surfaceColor,
    required this.bottomTintColor,
    required this.borderColor,
    required this.isDark,
    required this.topRadius,
    required this.toothDepth,
    required this.targetToothWidth,
  });

  final Color surfaceColor;
  final Color bottomTintColor;
  final Color borderColor;
  final bool isDark;
  final double topRadius;
  final double toothDepth;
  final double targetToothWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= toothDepth) {
      return;
    }

    final Path receiptPath = _buildReceiptPath(
      size,
      topRadius: topRadius,
      toothDepth: toothDepth,
      targetToothWidth: targetToothWidth,
    );

    // 1. Soft elevated receipt shadow + tight contact shadow hugging serration.
    final Paint ambientShadow = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.34 : 0.075)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        isDark ? 9.5 : 8.0,
      );
    canvas.drawPath(
      receiptPath.shift(Offset(0, isDark ? 5.0 : 4.2)),
      ambientShadow,
    );

    final Paint contactShadow = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.22 : 0.042)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    canvas.drawPath(
      receiptPath.shift(const Offset(0, 1.4)),
      contactShadow,
    );

    // 2. Crisp ceramic/thermal paper surface fill with subtle vertical warmth.
    final Paint paperFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[surfaceColor, bottomTintColor],
      ).createShader(Offset.zero & size);
    canvas.drawPath(receiptPath, paperFill);

    // 3. Delicate top specular edge lip inside receipt silhouette.
    canvas.save();
    canvas.clipPath(receiptPath);
    final Paint topSpecular = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.07 : 0.85)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(topRadius * 0.5, 0.75),
      Offset(size.width - topRadius * 0.5, 0.75),
      topSpecular,
    );
    canvas.restore();

    // 4. Precision perimeter hairline stroke along top, sides, and serrated teeth.
    final Paint borderStroke = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(receiptPath, borderStroke);
  }

  @override
  bool shouldRepaint(covariant _ReceiptPaperPainter oldDelegate) {
    return oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.bottomTintColor != bottomTintColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.topRadius != topRadius ||
        oldDelegate.toothDepth != toothDepth ||
        oldDelegate.targetToothWidth != targetToothWidth;
  }
}

/// Crisp thermal receipt print-out animation sliding newly recorded items
/// downward out of a mechanical feed slot.
class _ReceiptPrintInTransition extends StatefulWidget {
  const _ReceiptPrintInTransition({
    required this.child,
    super.key,
  });

  final Widget child;

  @override
  State<_ReceiptPrintInTransition> createState() =>
      _ReceiptPrintInTransitionState();
}

class _ReceiptPrintInTransitionState extends State<_ReceiptPrintInTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );
  late final Animation<double> _heightAnimation = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slideAnimation = Tween<Offset>(
    begin: const Offset(0, -0.22),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ),
  );
  late final Animation<double> _opacityAnimation = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started) {
      _started = true;
      if (disableAnimations) {
        _controller.value = 1.0;
      } else {
        unawaited(_controller.forward());
      }
    } else if (disableAnimations && _controller.isAnimating) {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: FadeTransition(
        opacity: _opacityAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: widget.child,
        ),
      ),
      builder: (BuildContext context, Widget? child) {
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: _heightAnimation.value.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  }
}

class _DailyReceiptCard extends StatelessWidget {
  const _DailyReceiptCard({
    required this.manifest,
    required this.date,
    required this.dayTitle,
    required this.daySubtitle,
    required this.dayTotal,
    required this.transactions,
    required this.newlyAddedTxIds,
    required this.categoryMap,
    required this.sourceLabelBuilder,
    required this.timeFormatter,
    required this.onTapTransaction,
  });

  static const double _topRadius = 14.0;
  static const double _toothDepth = 5.5;
  static const double _targetToothWidth = 11.0;
  static const double _horizontalPadding = 15.0;

  final ThemeManifest manifest;
  final DateTime date;
  final String dayTitle;
  final String daySubtitle;
  final Money dayTotal;
  final List<LedgerTransaction> transactions;
  final Set<String> newlyAddedTxIds;
  final Map<String, BudgetCategory> categoryMap;
  final String Function(LedgerTransactionSource) sourceLabelBuilder;
  final String Function(DateTime) timeFormatter;
  final ValueChanged<LedgerTransaction> onTapTransaction;

  Widget _buildSourcePill({
    required String label,
    required ThemePalette palette,
    required bool isDark,
    required bool emphasized,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: emphasized
            ? (isDark ? palette.surfaceElevated : palette.housingPrimary)
            : (isDark
                ? palette.surfaceElevated.withValues(alpha: 0.72)
                : palette.housingPrimary.withValues(alpha: 0.65)),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: palette.housingMetallic.withValues(
            alpha: emphasized ? (isDark ? 0.58 : 0.82) : (isDark ? 0.36 : 0.56),
          ),
          width: 0.65,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: palette.textSecondary.withValues(
            alpha: emphasized ? 0.95 : 0.82,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color refundGreen = palette.successGreen;

    final Color paperBottomTint = Color.lerp(
      palette.surface,
      isDark ? palette.background : palette.housingPrimary,
      isDark ? 0.14 : 0.16,
    )!;
    final Color receiptBorderColor = palette.housingMetallic.withValues(
      alpha: isDark ? 0.44 : 0.62,
    );
    final Color perforationColor = palette.housingMetallic.withValues(
      alpha: isDark ? 0.48 : 0.68,
    );
    final Color rowDividerColor = palette.housingMetallic.withValues(
      alpha: isDark ? 0.28 : 0.44,
    );

    final String daySubtotalPrefix = dayTotal.isNegative ? '净退' : '小计';
    final String daySubtotalAmount = dayTotal.isNegative
        ? '+¥${dayTotal.abs().format(forceDecimals: true)}'
        : '¥${dayTotal.format(forceDecimals: true)}';
    final String receiptCode =
        'RECEIPT · ${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

    final Widget receiptContent = Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Subtle top mechanical thermal-slot registration strip
          if (!palette.isSpecial)
            Padding(
              padding: const EdgeInsets.only(top: 7, bottom: 2),
              child: Center(
                child: Container(
                  width: 28,
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: palette.housingMetallic.withValues(
                      alpha: isDark ? 0.36 : 0.44,
                    ),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),

          // Receipt Header Strip
          Padding(
            padding: EdgeInsets.fromLTRB(
              _horizontalPadding,
              palette.isSpecial ? 10 : 5,
              _horizontalPadding,
              10,
            ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              dayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.1,
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          if (daySubtitle.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            Text(
                              daySubtitle,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                                color: palette.textSecondary,
                              ),
                            ),
                          ],
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? palette.surfaceElevated
                                  : palette.housingPrimary,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: palette.housingMetallic.withValues(
                                  alpha: isDark ? 0.45 : 0.65,
                                ),
                                width: 0.65,
                              ),
                            ),
                            child: Text(
                              '${transactions.length} 笔',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Text(
                          daySubtotalPrefix,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: dayTotal.isNegative
                                ? refundGreen.withValues(alpha: 0.85)
                                : palette.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          daySubtotalAmount,
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: dayTotal.isNegative
                                ? refundGreen
                                : palette.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Crisp dashed perforation separating header from items
              DashedReceiptDivider(
                color: palette.isSpecial
                    ? palette.housingMetallic
                        .withValues(alpha: isDark ? 0.42 : 0.62)
                    : perforationColor,
                leftIndent: 10,
                rightIndent: 10,
              ),

              // Receipt Transaction Rows
              ...List<Widget>.generate(
                transactions.length,
                (int index) {
                  final LedgerTransaction tx = transactions[index];
                  final BudgetCategory? category = categoryMap[tx.categoryId];
                  final bool isLast = index == transactions.length - 1;
                  final bool isRefund = tx.amount.isNegative;
                  final bool isNewlyAdded = newlyAddedTxIds.contains(tx.id);
                  final String trimmedNote = tx.note.trim();
                  final String noteText = trimmedNote.isNotEmpty
                      ? trimmedNote
                      : sourceLabelBuilder(tx.source);
                  final String amountText = isRefund
                      ? '+¥${tx.amount.abs().format(forceDecimals: true)}'
                      : '-¥${tx.amount.format(forceDecimals: true)}';

                  final bool showFixedPill =
                      tx.source == LedgerTransactionSource.fixedBillSettlement;
                  final bool showKnobPill =
                      tx.source == LedgerTransactionSource.knobDispense &&
                          trimmedNote.isNotEmpty;

                  final Widget rowBody = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      InkWell(
                        key: ValueKey<String>('ledger_tx_${tx.id}'),
                        onTap: () => onTapTransaction(tx),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _horizontalPadding,
                            vertical: 11,
                          ),
                          child: Row(
                            children: <Widget>[
                              if (category != null)
                                CategoryBadge.fromCategory(
                                  manifest: manifest,
                                  category: category,
                                  size: 36,
                                )
                              else
                                CategoryBadge(
                                  manifest: manifest,
                                  colorKey: CapsuleColorKey.sage,
                                  iconKey: 'other',
                                  size: 36,
                                ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Flexible(
                                          child: Text(
                                            category?.name ?? '未分类',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: palette.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (showFixedPill) ...<Widget>[
                                          const SizedBox(width: 6),
                                          _buildSourcePill(
                                            label: '固定',
                                            palette: palette,
                                            isDark: isDark,
                                            emphasized: true,
                                          ),
                                        ] else if (showKnobPill) ...<Widget>[
                                          const SizedBox(width: 6),
                                          _buildSourcePill(
                                            label: '旋钮快记',
                                            palette: palette,
                                            isDark: isDark,
                                            emphasized: false,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: <Widget>[
                                        Text(
                                          timeFormatter(tx.occurredAt),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const <FontFeature>[
                                              FontFeature.tabularFigures(),
                                            ],
                                            color: palette.textSecondary
                                                .withValues(alpha: 0.78),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                          ),
                                          child: Text(
                                            '·',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: palette.textSecondary
                                                  .withValues(alpha: 0.50),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            noteText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: palette.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 76),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      amountText,
                                      textAlign: TextAlign.right,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.25,
                                        fontFeatures: const <FontFeature>[
                                          FontFeature.tabularFigures(),
                                        ],
                                        color: isRefund
                                            ? refundGreen
                                            : palette.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!isLast)
                        DashedReceiptDivider(
                          color: palette.isSpecial
                              ? palette.housingMetallic
                                  .withValues(alpha: isDark ? 0.30 : 0.45)
                              : rowDividerColor,
                          leftIndent: _horizontalPadding + 36 + 11,
                          rightIndent: _horizontalPadding,
                          dashWidth: 3.0,
                          dashGap: 3.0,
                          strokeWidth: 0.75,
                        ),
                    ],
                  );

                  if (isNewlyAdded) {
                    return _ReceiptPrintInTransition(
                      key: ValueKey<String>('receipt_print_tx_${tx.id}'),
                      child: rowBody,
                    );
                  }
                  return rowBody;
                },
              ),

              // Quiet bottom perforation + minimal receipt serial stamp
              // (avoids duplicating the top-right day subtotal).
              DashedReceiptDivider(
                color: palette.isSpecial
                    ? palette.housingMetallic
                        .withValues(alpha: isDark ? 0.30 : 0.45)
                    : perforationColor.withValues(alpha: isDark ? 0.32 : 0.44),
                leftIndent: 10,
                rightIndent: 10,
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  _horizontalPadding,
                  5.5,
                  _horizontalPadding,
                  palette.isSpecial ? 8 : (7 + _toothDepth),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        receiptCode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.8,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.95,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: palette.textSecondary.withValues(
                            alpha: isDark ? 0.50 : 0.56,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '点击任意项编辑',
                      style: TextStyle(
                        fontSize: 9.8,
                        fontWeight: FontWeight.w500,
                        color: palette.textSecondary.withValues(
                          alpha: isDark ? 0.42 : 0.48,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    if (palette.isSpecial) {
      return FinishPanel(
        palette: palette,
        radius: 14,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(palette.isSilver ? 14 * 0.74 : 14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
            child: receiptContent,
          ),
        ),
      );
    }

    return CustomPaint(
      painter: _ReceiptPaperPainter(
        surfaceColor: palette.surface,
        bottomTintColor: paperBottomTint,
        borderColor: receiptBorderColor,
        isDark: isDark,
        topRadius: _topRadius,
        toothDepth: _toothDepth,
        targetToothWidth: _targetToothWidth,
      ),
      child: ClipPath(
        clipper: const _ReceiptEdgeClipper(
          topRadius: _topRadius,
          toothDepth: _toothDepth,
          targetToothWidth: _targetToothWidth,
        ),
        child: receiptContent,
      ),
    );
  }
}

class _LedgerEmptyState extends StatelessWidget {
  const _LedgerEmptyState({
    required this.manifest,
    required this.month,
    required this.hasActiveFilters,
    required this.onClearFilters,
    this.onOpenQuickEntry,
  });

  final ThemeManifest manifest;
  final int month;
  final bool hasActiveFilters;
  final VoidCallback onClearFilters;
  final VoidCallback? onOpenQuickEntry;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 12, 28, 84),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: palette.housingMetallic
                  .withValues(alpha: isDark ? 0.42 : 0.68),
              width: 0.9,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color:
                      isDark ? palette.surfaceElevated : palette.housingPrimary,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: palette.housingMetallic
                        .withValues(alpha: isDark ? 0.55 : 0.80),
                    width: 0.85,
                  ),
                ),
                child: Icon(
                  hasActiveFilters
                      ? Icons.filter_list_off_rounded
                      : Icons.receipt_long_rounded,
                  size: 26,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                hasActiveFilters ? '没有匹配的流水记录' : '$month月还没有记账记录',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                hasActiveFilters
                    ? '试试更换搜索关键词，或重置分类筛选查看全部账目。'
                    : '回到胶囊机转动旋钮快速掉出一颗胶囊，或点击下方直接精确记一笔。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              if (hasActiveFilters)
                OutlinedButton.icon(
                  onPressed: onClearFilters,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.accentBlue,
                    side: BorderSide(
                      color: palette.accentBlue.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text(
                    '清除筛选',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                )
              else if (onOpenQuickEntry != null)
                FilledButton.icon(
                  key: const ValueKey<String>('ledger_empty_quick_entry'),
                  onPressed: onOpenQuickEntry,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text(
                    '记一笔',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
