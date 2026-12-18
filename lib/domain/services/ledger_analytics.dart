import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';

/// Monthly spending vs budget trend point across multi-month snapshots.
///
/// [totalSpent] reflects strictly posted [LedgerTransaction] amounts and never
/// double-counts [unpaidEscrow].
class MonthlyTrendPoint {
  /// Creates a [MonthlyTrendPoint].
  const MonthlyTrendPoint({
    required this.ledgerId,
    required this.label,
    required this.totalSpent,
    required this.totalBudget,
    required this.unpaidEscrow,
  });

  /// Monthly ledger identifier (e.g. `'2026-12'`).
  final String ledgerId;

  /// Short month display label (e.g. `'12月'`).
  final String label;

  /// Total actual posted spending for this month (excluding unpaid escrow).
  final Money totalSpent;

  /// Total monthly budget quota across all categories.
  final Money totalBudget;

  /// Total unpaid fixed-bill escrow still reserved in this month.
  final Money unpaidEscrow;

  /// Spendable remaining balance (`totalBudget - unpaidEscrow - totalSpent`).
  Money get remaining => totalBudget - unpaidEscrow - totalSpent;

  /// Ratio of actual posted spending to [totalBudget] (`>= 0.0`).
  double get spentRatio => totalBudget.isPositive
      ? math.max(0.0, totalSpent.minorUnits / totalBudget.minorUnits)
      : 0.0;

  /// Ratio of [unpaidEscrow] to [totalBudget] (`>= 0.0`).
  double get escrowRatio => totalBudget.isPositive
      ? math.max(0.0, unpaidEscrow.minorUnits / totalBudget.minorUnits)
      : 0.0;
}

/// Per-category spend, escrow, quota progress, and share breakdown.
class CategorySpendSlice {
  /// Creates a [CategorySpendSlice].
  const CategorySpendSlice({
    required this.category,
    required this.spent,
    required this.unpaidEscrow,
    required this.quota,
    required this.remaining,
    required this.shareOfSpent,
    required this.isOverspent,
  });

  /// Target budget category.
  final BudgetCategory category;

  /// Actual posted spending in this category.
  final Money spent;

  /// Unpaid fixed-bill escrow reserved in this category.
  final Money unpaidEscrow;

  /// Allocated monthly budget quota.
  final Money quota;

  /// Spendable remaining balance (`quota - unpaidEscrow - spent`).
  final Money remaining;

  /// Share of total positive posted spending across the month (`0.0..1.0`).
  final double shareOfSpent;

  /// Whether [remaining] is strictly negative.
  final bool isOverspent;

  /// Positive magnitude of overspend when [isOverspent] is true; otherwise [Money.zero].
  Money get overspendAmount =>
      remaining.isNegative ? remaining.abs() : Money.zero;

  /// Ratio of [spent] against [quota] (`>= 0.0`).
  double get spentRatio => quota.isPositive
      ? math.max(0.0, spent.minorUnits / quota.minorUnits)
      : 0.0;

  /// Ratio of [unpaidEscrow] against [quota] (`>= 0.0`).
  double get escrowRatio => quota.isPositive
      ? math.max(0.0, unpaidEscrow.minorUnits / quota.minorUnits)
      : 0.0;

  /// Combined quota utilization ratio (`(spent + unpaidEscrow) / quota`).
  double get usageRatio => spentRatio + escrowRatio;
}

/// Daily actual posted spending point for calendar day charts.
class DailySpendPoint {
  /// Creates a [DailySpendPoint].
  const DailySpendPoint({
    required this.day,
    required this.date,
    required this.totalSpent,
    required this.transactionCount,
  });

  /// 1-based calendar day of month (`1..31`).
  final int day;

  /// Calendar date (`DateTime(year, month, day)`).
  final DateTime date;

  /// Sum of posted transactions occurring on [date] (never includes unpaid escrow).
  final Money totalSpent;

  /// Number of posted transactions recorded on [date].
  final int transactionCount;
}

/// Monthly budget execution progress summary separating actual posted spending
/// from unpaid escrowed fixed bills.
class BudgetExecutionSummary {
  /// Creates a [BudgetExecutionSummary].
  BudgetExecutionSummary({
    required this.totalBudget,
    required this.actualSpent,
    required this.unpaidEscrow,
    required this.remaining,
    required this.spentRatio,
    required this.escrowRatio,
    required List<CategorySpendSlice> categoryProgressList,
  }) : categoryProgressList =
            List<CategorySpendSlice>.unmodifiable(categoryProgressList);

  /// Sum of monthly budget quotas across all categories.
  final Money totalBudget;

  /// Total actual posted spending (transactions only).
  final Money actualSpent;

  /// Total unpaid fixed-bill escrow still sealed in tubes.
  final Money unpaidEscrow;

  /// Spendable remaining budget (`totalBudget - unpaidEscrow - actualSpent`).
  final Money remaining;

  /// Ratio of [actualSpent] to [totalBudget] (`>= 0.0`).
  final double spentRatio;

  /// Ratio of [unpaidEscrow] to [totalBudget] (`>= 0.0`).
  final double escrowRatio;

  /// Per-category budget execution progress ordered by category `sortOrder`.
  final List<CategorySpendSlice> categoryProgressList;

  /// Combined ratio of spent + unpaid escrow against [totalBudget].
  double get committedRatio => spentRatio + escrowRatio;

  /// Whether overall monthly spendable balance is negative.
  bool get isOverspent => remaining.isNegative;

  /// Positive magnitude of monthly overspend when [isOverspent] is true.
  Money get overspendAmount =>
      remaining.isNegative ? remaining.abs() : Money.zero;
}

/// Month-over-month comparison between the active month and its immediate
/// preceding month snapshot.
///
/// When the active month is still in progress (e.g. day 12 of 31), comparison
/// metrics ([previousSpent], [deltaAmount], [deltaPercent], [previousDailyAvg],
/// and top mover category) are computed apples-to-apples against the same
/// day-of-month window (`1..elapsedDays`) of the preceding month rather than
/// the full preceding month, while [previousFullMonthSpent] preserves the full
/// preceding month total as an auxiliary reference.
class MonthOverMonthComparison {
  /// Creates a [MonthOverMonthComparison].
  const MonthOverMonthComparison({
    required this.currentSpent,
    required this.previousSpent,
    required this.deltaAmount,
    required this.deltaPercent,
    required this.currentDailyAvg,
    required this.previousDailyAvg,
    required this.topMoverCategoryName,
    required this.topMoverDelta,
    required this.hasPreviousMonth,
    this.previousSamePeriodSpent = Money.zero,
    this.previousFullMonthSpent = Money.zero,
    this.isSamePeriodComparison = false,
    this.comparisonPeriodDays = 0,
  });

  /// Actual posted spending in the active month.
  final Money currentSpent;

  /// Preceding month comparison baseline: equals [previousSamePeriodSpent]
  /// during an in-progress month, or [previousFullMonthSpent] for a completed
  /// month ([Money.zero] if absent).
  final Money previousSpent;

  /// Actual posted spending in the preceding month over the same day window
  /// (`1..comparisonPeriodDays`) when [isSamePeriodComparison] is `true`, or
  /// equal to [previousFullMonthSpent] for completed months.
  final Money previousSamePeriodSpent;

  /// Full-month actual posted spending in the preceding month, kept as an
  /// auxiliary reference during in-progress same-period comparisons.
  final Money previousFullMonthSpent;

  /// Whether [previousSpent] and deltas compare against the preceding month's
  /// same day-of-month window (`1..comparisonPeriodDays`) instead of the full
  /// preceding month.
  final bool isSamePeriodComparison;

  /// Number of elapsed calendar days in the comparison window when
  /// [isSamePeriodComparison] is `true` (otherwise elapsed days of active month).
  final int comparisonPeriodDays;

  /// Difference `currentSpent - previousSpent`.
  final Money deltaAmount;

  /// Percentage change `((currentSpent - previousSpent) / previousSpent) * 100.0`,
  /// or `null` when [hasPreviousMonth] is false or [previousSpent] is non-positive.
  final double? deltaPercent;

  /// Average daily posted spending over elapsed days in the active month.
  final Money currentDailyAvg;

  /// Average daily posted spending over the preceding month's comparison window.
  final Money previousDailyAvg;

  /// Name of the category with the largest absolute spending delta vs previous
  /// month (apples-to-apples over the same period when in progress).
  final String? topMoverCategoryName;

  /// Signed spending delta (`current - previous`) for [topMoverCategoryName].
  final Money topMoverDelta;

  /// Whether a preceding month snapshot was available for comparison.
  final bool hasPreviousMonth;
}

/// Structural spending breakdown separating settled fixed bills, pending
/// escrowed fixed bills, and flexible discretionary spending.
class FixedExpenseBreakdown {
  /// Creates a [FixedExpenseBreakdown].
  const FixedExpenseBreakdown({
    required this.paidFixedAmount,
    required this.escrowedFixedAmount,
    required this.flexibleSpentAmount,
    required this.totalCombined,
    required this.paidFixedShare,
    required this.escrowedFixedShare,
    required this.flexibleShare,
  });

  /// Posted fixed-bill settlements (`source == fixedBillSettlement`).
  final Money paidFixedAmount;

  /// Unpaid fixed bills currently sealed in escrow (`!bill.isPaid`).
  final Money escrowedFixedAmount;

  /// Posted flexible spending (`source != fixedBillSettlement`).
  final Money flexibleSpentAmount;

  /// Combined total (`paidFixedAmount + escrowedFixedAmount + flexibleSpentAmount`).
  final Money totalCombined;

  /// Share of [paidFixedAmount] in [totalCombined] (`0.0..1.0`).
  final double paidFixedShare;

  /// Share of [escrowedFixedAmount] in [totalCombined] (`0.0..1.0`).
  final double escrowedFixedShare;

  /// Share of [flexibleSpentAmount] in [totalCombined] (`0.0..1.0`).
  final double flexibleShare;

  /// Total actual posted spending (`paidFixedAmount + flexibleSpentAmount`).
  Money get actualSpentTotal => paidFixedAmount + flexibleSpentAmount;

  /// Total fixed commitment (`paidFixedAmount + escrowedFixedAmount`).
  Money get totalFixedCommitment => paidFixedAmount + escrowedFixedAmount;
}

/// Complete strongly-typed analytics bundle for the active month's Statistics page.
class MonthlyAnalyticsReport {
  /// Creates a [MonthlyAnalyticsReport].
  MonthlyAnalyticsReport({
    required List<MonthlyTrendPoint> monthlyTrend,
    required List<CategorySpendSlice> categorySlices,
    required List<DailySpendPoint> dailySeries,
    required this.budgetExecution,
    required this.monthOverMonth,
    required this.fixedExpenseBreakdown,
    required this.elapsedDays,
    required this.activeTransactionCount,
    required this.peakDailyPoint,
    this.isCurrentMonth = false,
    this.isPastMonth = false,
    this.totalDaysInMonth = 30,
    this.remainingDays = 0,
    this.dailyAllowance = Money.zero,
    this.monthTimeProgress = 0.0,
    this.largestExpense,
    this.largestExpenseCategory,
  })  : monthlyTrend = List<MonthlyTrendPoint>.unmodifiable(monthlyTrend),
        categorySlices = List<CategorySpendSlice>.unmodifiable(categorySlices),
        dailySeries = List<DailySpendPoint>.unmodifiable(dailySeries);

  /// Multi-month trend series across all snapshots.
  final List<MonthlyTrendPoint> monthlyTrend;

  /// Active month category slices sorted descending by posted [CategorySpendSlice.spent].
  final List<CategorySpendSlice> categorySlices;

  /// Daily posted spending points for the active month.
  final List<DailySpendPoint> dailySeries;

  /// Budget vs actual + unpaid escrow execution summary.
  final BudgetExecutionSummary budgetExecution;

  /// Month-over-month comparison against the previous snapshot (when available).
  final MonthOverMonthComparison monthOverMonth;

  /// Paid fixed vs pending escrowed fixed vs flexible spending breakdown.
  final FixedExpenseBreakdown fixedExpenseBreakdown;

  /// Elapsed days counted for the active month (`0` for future months).
  final int elapsedDays;

  /// Total count of posted transactions in the active month.
  final int activeTransactionCount;

  /// Highest-spending single day in [dailySeries], or `null` if no spending occurred.
  final DailySpendPoint? peakDailyPoint;

  /// Whether the active month matches the calendar month of `referenceDate`.
  final bool isCurrentMonth;

  /// Whether the active month is strictly before the calendar month of `referenceDate`.
  final bool isPastMonth;

  /// Total number of calendar days in the active month (`28..31`).
  final int totalDaysInMonth;

  /// Number of remaining days in the active month (matching `BudgetCalculator`:
  /// `0` for past months, `totalDaysInMonth - referenceDate.day + 1` inclusive
  /// of today for the current month, `totalDaysInMonth` for future months).
  final int remainingDays;

  /// Safe daily spendable allowance (`remaining ~/ remainingDays` when both
  /// are strictly positive; otherwise [Money.zero]).
  final Money dailyAllowance;

  /// Fraction of calendar time elapsed in the active month (`0.0..1.0`; `1.0`
  /// for past months, `0.0` for future months).
  final double monthTimeProgress;

  /// Largest single positive posted expense in the active month, or `null`.
  final LedgerTransaction? largestExpense;

  /// Matching [BudgetCategory] for [largestExpense], or `null`.
  final BudgetCategory? largestExpenseCategory;

  /// Categories whose spendable remaining balance is strictly negative.
  List<CategorySpendSlice> get overspentCategories => budgetExecution
      .categoryProgressList
      .where((CategorySpendSlice s) => s.isOverspent)
      .toList(growable: false);
}

/// Pure, stateless analytics engine producing strongly-typed chart and metric
/// models for CAPSULE Ledger's Statistics page.
///
/// Strictly separates actual posted spending ([LedgerTransaction]) from unpaid
/// fixed-bill escrow ([FixedBill] where `isPaid == false`) so charts and daily
/// averages remain accurate without double counting.
class LedgerAnalytics {
  /// Creates a [LedgerAnalytics].
  const LedgerAnalytics();

  /// Computes multi-month trend points in the exact order of [months].
  List<MonthlyTrendPoint> buildMonthlyTrend(
    List<MonthlyBudgetSnapshot> months,
  ) {
    return months.map((MonthlyBudgetSnapshot snapshot) {
      final Money totalSpent = _sumActualSpent(snapshot);
      final Money unpaidEscrow = _sumUnpaidEscrow(snapshot);
      return MonthlyTrendPoint(
        ledgerId: snapshot.ledgerId,
        label: '${snapshot.month}月',
        totalSpent: totalSpent,
        totalBudget: snapshot.totalBudget,
        unpaidEscrow: unpaidEscrow,
      );
    }).toList(growable: false);
  }

  /// Computes per-category spend & escrow slices for [snapshot].
  ///
  /// When [sortBySpentDesc] is `true` (default), slices are sorted descending
  /// by posted [CategorySpendSlice.spent] with `sortOrder` as tie-breaker.
  /// When `false`, preserves the snapshot's category `sortOrder`.
  List<CategorySpendSlice> buildCategorySlices(
    MonthlyBudgetSnapshot snapshot, {
    bool sortBySpentDesc = true,
  }) {
    final Map<String, int> spentByCategory = <String, int>{};
    for (final LedgerTransaction tx in snapshot.transactions) {
      spentByCategory[tx.categoryId] =
          (spentByCategory[tx.categoryId] ?? 0) + tx.amount.minorUnits;
    }

    final Map<String, int> escrowByCategory = <String, int>{};
    for (final FixedBill bill in snapshot.fixedBills) {
      if (!bill.isPaid) {
        escrowByCategory[bill.categoryId] =
            (escrowByCategory[bill.categoryId] ?? 0) + bill.amount.minorUnits;
      }
    }

    int totalPositiveSpentMinor = 0;
    for (final BudgetCategory category in snapshot.categories) {
      final int spentMinor = spentByCategory[category.id] ?? 0;
      if (spentMinor > 0) {
        totalPositiveSpentMinor += spentMinor;
      }
    }

    final List<CategorySpendSlice> slices = snapshot.categories
        .map((BudgetCategory category) {
          final Money spent = Money(spentByCategory[category.id] ?? 0);
          final Money unpaidEscrow = Money(escrowByCategory[category.id] ?? 0);
          final Money remaining = category.quota - unpaidEscrow - spent;
          final double share = totalPositiveSpentMinor > 0 && spent.isPositive
              ? (spent.minorUnits / totalPositiveSpentMinor).clamp(0.0, 1.0)
              : 0.0;

          return CategorySpendSlice(
            category: category,
            spent: spent,
            unpaidEscrow: unpaidEscrow,
            quota: category.quota,
            remaining: remaining,
            shareOfSpent: share,
            isOverspent: remaining.isNegative,
          );
        })
        .toList(growable: true);

    if (sortBySpentDesc) {
      slices.sort((CategorySpendSlice a, CategorySpendSlice b) {
        final int bySpent = b.spent.minorUnits.compareTo(a.spent.minorUnits);
        if (bySpent != 0) {
          return bySpent;
        }
        return a.category.sortOrder.compareTo(b.category.sortOrder);
      });
    } else {
      slices.sort(
        (CategorySpendSlice a, CategorySpendSlice b) =>
            a.category.sortOrder.compareTo(b.category.sortOrder),
      );
    }

    return List<CategorySpendSlice>.unmodifiable(slices);
  }

  /// Builds daily posted spending points for [snapshot].
  ///
  /// For the current calendar month (matching [referenceDate]), stops at
  /// `referenceDate.day` unless [includeFutureDays] is `true`. Past and future
  /// months span `1..snapshot.daysInMonth`.
  List<DailySpendPoint> buildDailySpendSeries(
    MonthlyBudgetSnapshot snapshot, {
    required DateTime referenceDate,
    bool includeFutureDays = false,
  }) {
    final bool isCurrentMonth = snapshot.year == referenceDate.year &&
        snapshot.month == referenceDate.month;
    final int maxDay = isCurrentMonth && !includeFutureDays
        ? referenceDate.day.clamp(1, snapshot.daysInMonth)
        : snapshot.daysInMonth;

    final Map<int, int> spentByDay = <int, int>{};
    final Map<int, int> countByDay = <int, int>{};
    for (final LedgerTransaction tx in snapshot.transactions) {
      if (tx.occurredAt.year == snapshot.year &&
          tx.occurredAt.month == snapshot.month) {
        final int day = tx.occurredAt.day;
        spentByDay[day] = (spentByDay[day] ?? 0) + tx.amount.minorUnits;
        countByDay[day] = (countByDay[day] ?? 0) + 1;
      }
    }

    return List<DailySpendPoint>.generate(
      maxDay,
      (int index) {
        final int day = index + 1;
        return DailySpendPoint(
          day: day,
          date: DateTime(snapshot.year, snapshot.month, day),
          totalSpent: Money(spentByDay[day] ?? 0),
          transactionCount: countByDay[day] ?? 0,
        );
      },
      growable: false,
    );
  }

  /// Computes the monthly budget execution summary separating actual posted
  /// spending from unpaid escrowed fixed bills.
  BudgetExecutionSummary buildBudgetExecution(MonthlyBudgetSnapshot snapshot) {
    final Money totalBudget = snapshot.totalBudget;
    final Money actualSpent = _sumActualSpent(snapshot);
    final Money unpaidEscrow = _sumUnpaidEscrow(snapshot);
    final Money remaining = totalBudget - unpaidEscrow - actualSpent;

    final double spentRatio = totalBudget.isPositive
        ? math.max(0.0, actualSpent.minorUnits / totalBudget.minorUnits)
        : 0.0;
    final double escrowRatio = totalBudget.isPositive
        ? math.max(0.0, unpaidEscrow.minorUnits / totalBudget.minorUnits)
        : 0.0;

    final List<CategorySpendSlice> categoryProgress = buildCategorySlices(
      snapshot,
      sortBySpentDesc: false,
    );

    return BudgetExecutionSummary(
      totalBudget: totalBudget,
      actualSpent: actualSpent,
      unpaidEscrow: unpaidEscrow,
      remaining: remaining,
      spentRatio: spentRatio,
      escrowRatio: escrowRatio,
      categoryProgressList: categoryProgress,
    );
  }

  /// Computes month-over-month spending delta, daily averages, and top mover
  /// category comparing [current] against [previous].
  ///
  /// When [current] is an in-progress month (`elapsedDays < current.daysInMonth`)
  /// and [previous] is available, compares [current] strictly against
  /// [previous]'s matching day window (`1..elapsedDays`) so mid-month spending
  /// is never misleadingly benchmarked against a full prior month.
  MonthOverMonthComparison buildMonthOverMonth({
    required MonthlyBudgetSnapshot current,
    required DateTime referenceDate,
    MonthlyBudgetSnapshot? previous,
  }) {
    final Money currentSpent = _sumActualSpent(current);
    final int currentElapsed = _elapsedDaysFor(current, referenceDate);
    final Money currentDailyAvg = currentElapsed > 0 && currentSpent.isPositive
        ? Money(currentSpent.minorUnits ~/ currentElapsed)
        : Money.zero;

    if (previous == null) {
      return MonthOverMonthComparison(
        currentSpent: currentSpent,
        previousSpent: Money.zero,
        deltaAmount: currentSpent,
        deltaPercent: null,
        currentDailyAvg: currentDailyAvg,
        previousDailyAvg: Money.zero,
        topMoverCategoryName: null,
        topMoverDelta: Money.zero,
        hasPreviousMonth: false,
      );
    }

    final bool isCurrentMonth =
        current.year * 12 + current.month ==
            referenceDate.year * 12 + referenceDate.month;
    final bool isSamePeriodComparison = isCurrentMonth &&
        currentElapsed > 0 &&
        currentElapsed < current.daysInMonth;

    final Money previousFullMonthSpent = _sumActualSpent(previous);
    final int prevCutoffDay = isSamePeriodComparison
        ? currentElapsed.clamp(1, previous.daysInMonth)
        : previous.daysInMonth;
    final Money previousSamePeriodSpent = isSamePeriodComparison
        ? _sumActualSpentUpToDay(previous, prevCutoffDay)
        : previousFullMonthSpent;
    final Money previousBaseline = previousSamePeriodSpent;

    final Money deltaAmount = currentSpent - previousBaseline;
    final double? deltaPercent = previousBaseline.isPositive
        ? (deltaAmount.minorUnits / previousBaseline.minorUnits) * 100.0
        : null;

    final int previousWindowDays = isSamePeriodComparison
        ? prevCutoffDay
        : _elapsedDaysFor(previous, referenceDate);
    final Money previousDailyAvg =
        previousWindowDays > 0 && previousBaseline.isPositive
            ? Money(previousBaseline.minorUnits ~/ previousWindowDays)
            : Money.zero;

    final Map<String, int> currentByCat = _spentMinorByCategory(current);
    final Map<String, int> prevByCat = isSamePeriodComparison
        ? _spentMinorByCategoryUpToDay(previous, prevCutoffDay)
        : _spentMinorByCategory(previous);
    final Map<String, String> nameByCat = <String, String>{
      for (final BudgetCategory cat in previous.categories) cat.id: cat.name,
      for (final BudgetCategory cat in current.categories) cat.id: cat.name,
    };

    String? topMoverName;
    int topMoverDeltaMinor = 0;
    for (final MapEntry<String, String> entry in nameByCat.entries) {
      final int diff =
          (currentByCat[entry.key] ?? 0) - (prevByCat[entry.key] ?? 0);
      if (diff.abs() > topMoverDeltaMinor.abs()) {
        topMoverDeltaMinor = diff;
        topMoverName = entry.value;
      }
    }

    return MonthOverMonthComparison(
      currentSpent: currentSpent,
      previousSpent: previousBaseline,
      previousSamePeriodSpent: previousSamePeriodSpent,
      previousFullMonthSpent: previousFullMonthSpent,
      isSamePeriodComparison: isSamePeriodComparison,
      comparisonPeriodDays: currentElapsed,
      deltaAmount: deltaAmount,
      deltaPercent: deltaPercent,
      currentDailyAvg: currentDailyAvg,
      previousDailyAvg: previousDailyAvg,
      topMoverCategoryName: topMoverDeltaMinor != 0 ? topMoverName : null,
      topMoverDelta: Money(topMoverDeltaMinor),
      hasPreviousMonth: true,
    );
  }

  /// Separates posted fixed-bill settlements, unpaid escrowed fixed bills, and
  /// flexible discretionary spending for structural cost analysis.
  FixedExpenseBreakdown buildFixedExpenseBreakdown(
    MonthlyBudgetSnapshot snapshot,
  ) {
    int paidFixedMinor = 0;
    int flexibleSpentMinor = 0;
    for (final LedgerTransaction tx in snapshot.transactions) {
      if (tx.source == LedgerTransactionSource.fixedBillSettlement) {
        paidFixedMinor += tx.amount.minorUnits;
      } else {
        flexibleSpentMinor += tx.amount.minorUnits;
      }
    }

    int escrowedFixedMinor = 0;
    for (final FixedBill bill in snapshot.fixedBills) {
      if (!bill.isPaid) {
        escrowedFixedMinor += bill.amount.minorUnits;
      }
    }

    final int combinedMinor =
        paidFixedMinor + escrowedFixedMinor + flexibleSpentMinor;
    final int positivePaid = math.max(0, paidFixedMinor);
    final int positiveEscrow = math.max(0, escrowedFixedMinor);
    final int positiveFlexible = math.max(0, flexibleSpentMinor);
    final int shareDenominator =
        positivePaid + positiveEscrow + positiveFlexible;

    return FixedExpenseBreakdown(
      paidFixedAmount: Money(paidFixedMinor),
      escrowedFixedAmount: Money(escrowedFixedMinor),
      flexibleSpentAmount: Money(flexibleSpentMinor),
      totalCombined: Money(combinedMinor),
      paidFixedShare:
          shareDenominator > 0 ? positivePaid / shareDenominator : 0.0,
      escrowedFixedShare:
          shareDenominator > 0 ? positiveEscrow / shareDenominator : 0.0,
      flexibleShare:
          shareDenominator > 0 ? positiveFlexible / shareDenominator : 0.0,
    );
  }

  /// Builds the full [MonthlyAnalyticsReport] for `months[activeMonthIndex]`.
  MonthlyAnalyticsReport buildFullReport({
    required List<MonthlyBudgetSnapshot> months,
    required int activeMonthIndex,
    required DateTime referenceDate,
  }) {
    final int safeIndex = activeMonthIndex.clamp(0, months.length - 1);
    final MonthlyBudgetSnapshot current = months[safeIndex];
    final MonthlyBudgetSnapshot? previous =
        safeIndex > 0 ? months[safeIndex - 1] : null;

    final List<MonthlyTrendPoint> trend = buildMonthlyTrend(months);
    final List<CategorySpendSlice> slices = buildCategorySlices(current);
    final List<DailySpendPoint> daily = buildDailySpendSeries(
      current,
      referenceDate: referenceDate,
    );
    final BudgetExecutionSummary execution = buildBudgetExecution(current);
    final MonthOverMonthComparison mom = buildMonthOverMonth(
      current: current,
      previous: previous,
      referenceDate: referenceDate,
    );
    final FixedExpenseBreakdown fixedBreakdown =
        buildFixedExpenseBreakdown(current);

    DailySpendPoint? peakDay;
    for (final DailySpendPoint point in daily) {
      if (point.totalSpent.isPositive &&
          (peakDay == null || point.totalSpent > peakDay.totalSpent)) {
        peakDay = point;
      }
    }

    final int snapshotMonthKey = current.year * 12 + current.month;
    final int refMonthKey = referenceDate.year * 12 + referenceDate.month;
    final bool isCurrentMonth = snapshotMonthKey == refMonthKey;
    final bool isPastMonth = snapshotMonthKey < refMonthKey;
    final int totalDaysInMonth = current.daysInMonth;
    final int elapsedDays = _elapsedDaysFor(current, referenceDate);

    final int remainingDays;
    if (isPastMonth) {
      remainingDays = 0;
    } else if (isCurrentMonth) {
      remainingDays =
          (totalDaysInMonth - referenceDate.day + 1).clamp(1, totalDaysInMonth);
    } else {
      remainingDays = totalDaysInMonth;
    }

    final Money dailyAllowance =
        execution.remaining.isPositive && remainingDays > 0
            ? Money(execution.remaining.minorUnits ~/ remainingDays)
            : Money.zero;

    final double monthTimeProgress = isPastMonth
        ? 1.0
        : (isCurrentMonth && totalDaysInMonth > 0
            ? (elapsedDays / totalDaysInMonth).clamp(0.0, 1.0)
            : 0.0);

    LedgerTransaction? largestExpense;
    for (final LedgerTransaction tx in current.transactions) {
      if (!tx.amount.isPositive) {
        continue;
      }
      if (largestExpense == null ||
          tx.amount > largestExpense.amount ||
          (tx.amount == largestExpense.amount &&
              tx.occurredAt.isAfter(largestExpense.occurredAt))) {
        largestExpense = tx;
      }
    }

    BudgetCategory? largestExpenseCategory;
    if (largestExpense != null) {
      for (final BudgetCategory category in current.categories) {
        if (category.id == largestExpense.categoryId) {
          largestExpenseCategory = category;
          break;
        }
      }
    }

    return MonthlyAnalyticsReport(
      monthlyTrend: trend,
      categorySlices: slices,
      dailySeries: daily,
      budgetExecution: execution,
      monthOverMonth: mom,
      fixedExpenseBreakdown: fixedBreakdown,
      elapsedDays: elapsedDays,
      activeTransactionCount: current.transactions.length,
      peakDailyPoint: peakDay,
      isCurrentMonth: isCurrentMonth,
      isPastMonth: isPastMonth,
      totalDaysInMonth: totalDaysInMonth,
      remainingDays: remainingDays,
      dailyAllowance: dailyAllowance,
      monthTimeProgress: monthTimeProgress,
      largestExpense: largestExpense,
      largestExpenseCategory: largestExpenseCategory,
    );
  }

  static Money _sumActualSpent(MonthlyBudgetSnapshot snapshot) {
    int totalMinor = 0;
    for (final LedgerTransaction tx in snapshot.transactions) {
      totalMinor += tx.amount.minorUnits;
    }
    return Money(totalMinor);
  }

  static Money _sumActualSpentUpToDay(
    MonthlyBudgetSnapshot snapshot,
    int maxDay,
  ) {
    int totalMinor = 0;
    for (final LedgerTransaction tx in snapshot.transactions) {
      if (tx.occurredAt.day <= maxDay) {
        totalMinor += tx.amount.minorUnits;
      }
    }
    return Money(totalMinor);
  }

  static Money _sumUnpaidEscrow(MonthlyBudgetSnapshot snapshot) {
    int totalMinor = 0;
    for (final FixedBill bill in snapshot.fixedBills) {
      if (!bill.isPaid) {
        totalMinor += bill.amount.minorUnits;
      }
    }
    return Money(totalMinor);
  }

  static Map<String, int> _spentMinorByCategory(
    MonthlyBudgetSnapshot snapshot,
  ) {
    final Map<String, int> totals = <String, int>{};
    for (final LedgerTransaction tx in snapshot.transactions) {
      totals[tx.categoryId] = (totals[tx.categoryId] ?? 0) + tx.amount.minorUnits;
    }
    return totals;
  }

  static Map<String, int> _spentMinorByCategoryUpToDay(
    MonthlyBudgetSnapshot snapshot,
    int maxDay,
  ) {
    final Map<String, int> totals = <String, int>{};
    for (final LedgerTransaction tx in snapshot.transactions) {
      if (tx.occurredAt.day <= maxDay) {
        totals[tx.categoryId] =
            (totals[tx.categoryId] ?? 0) + tx.amount.minorUnits;
      }
    }
    return totals;
  }

  static int _elapsedDaysFor(
    MonthlyBudgetSnapshot snapshot,
    DateTime referenceDate,
  ) {
    final int snapshotKey = snapshot.year * 12 + snapshot.month;
    final int refKey = referenceDate.year * 12 + referenceDate.month;
    if (snapshotKey < refKey) {
      return snapshot.daysInMonth;
    }
    if (snapshotKey == refKey) {
      return referenceDate.day.clamp(1, snapshot.daysInMonth);
    }
    return 0;
  }
}
