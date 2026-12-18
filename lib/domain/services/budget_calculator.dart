import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';

/// Calculated accounting balance for a single [BudgetCategory].
class CategoryBalance {
  /// Creates a [CategoryBalance].
  const CategoryBalance({
    required this.categoryId,
    required this.quota,
    required this.unpaidEscrow,
    required this.spent,
    required this.remaining,
    required this.isOverspent,
    required this.overspendAmount,
  });

  /// Identifier of the evaluated [BudgetCategory].
  final String categoryId;

  /// Monthly budget quota allocated to this category.
  final Money quota;

  /// Sum of unpaid [FixedBill] amounts reserved in escrow for this category.
  final Money unpaidEscrow;

  /// Net posted spending from [LedgerTransaction] records in this category.
  final Money spent;

  /// Spendable remaining balance: `quota - unpaidEscrow - spent`.
  final Money remaining;

  /// Whether [remaining] is strictly less than zero.
  final bool isOverspent;

  /// Positive magnitude of overspend (`remaining.abs()`) when [isOverspent] is
  /// true; otherwise [Money.zero].
  final Money overspendAmount;

  /// Whether this category currently holds any unpaid fixed-bill escrow.
  bool get hasUnpaidEscrow => unpaidEscrow.isPositive;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is CategoryBalance &&
            other.categoryId == categoryId &&
            other.quota == quota &&
            other.unpaidEscrow == unpaidEscrow &&
            other.spent == spent &&
            other.remaining == remaining &&
            other.isOverspent == isOverspent &&
            other.overspendAmount == overspendAmount);
  }

  @override
  int get hashCode => Object.hash(
        categoryId,
        quota,
        unpaidEscrow,
        spent,
        remaining,
        isOverspent,
        overspendAmount,
      );

  @override
  String toString() =>
      'CategoryBalance(categoryId: $categoryId, remaining: $remaining, '
      'escrow: $unpaidEscrow, spent: $spent, overspent: $isOverspent)';
}

/// Aggregated monthly budget summary displayed in the split-flap header and receipt view.
class MonthlySummary {
  /// Creates a [MonthlySummary].
  MonthlySummary({
    required this.ledgerId,
    required this.totalBudget,
    required this.unpaidEscrowTotal,
    required this.totalSpent,
    required this.spendableTotal,
    required this.remainingDays,
    required this.dailyAllowance,
    required this.isCurrentMonth,
    required this.isPastMonth,
    required List<CategoryBalance> categoryBalances,
  }) : categoryBalances = List<CategoryBalance>.unmodifiable(categoryBalances);

  /// Ledger identifier (e.g. `'2026-12'`).
  final String ledgerId;

  /// Sum of all category monthly quotas (`一共`).
  final Money totalBudget;

  /// Sum of all unpaid fixed-bill escrow amounts (`单子没交，封着`).
  final Money unpaidEscrowTotal;

  /// Sum of all posted spending transactions in this month.
  final Money totalSpent;

  /// Total spendable balance (`还能花`): `totalBudget - unpaidEscrowTotal - totalSpent`.
  final Money spendableTotal;

  /// Number of remaining days in the month (inclusive of today for current month;
  /// `0` for past months; full month days for future months).
  final int remainingDays;

  /// Safe daily spendable allowance (`spendableTotal ~/ remainingDays` when positive).
  final Money dailyAllowance;

  /// Whether the evaluated month is the same calendar month as the reference date.
  final bool isCurrentMonth;

  /// Whether the evaluated month is strictly before the reference date's month.
  final bool isPastMonth;

  /// Per-category balance breakdown matching the order of snapshot categories.
  final List<CategoryBalance> categoryBalances;

  /// Whether total monthly spendable balance is negative.
  bool get isOverspent => spendableTotal.isNegative;

  /// Positive magnitude of monthly overspend when [isOverspent] is true.
  Money get overspendAmount =>
      spendableTotal.isNegative ? spendableTotal.abs() : Money.zero;
}

/// Normalized visual and physical capsule metrics for one acrylic tube.
class CapsuleMetrics {
  /// Creates a [CapsuleMetrics].
  const CapsuleMetrics({
    required this.maxVisualCapsules,
    required this.unitPerCapsuleMinor,
    required this.visibleCapsuleCount,
    required this.fractionalProgress,
    required this.fillRatio,
    required this.recommendedQuickStep,
    required this.escrowVisualSlots,
  });

  /// Maximum number of visual capsules representing a 100% full tube (default `16`).
  final int maxVisualCapsules;

  /// Minor units (分) represented by a single capsule when the tube is full.
  ///
  /// Equals `0` when the category quota is zero or negative.
  final int unitPerCapsuleMinor;

  /// Number of physical capsules to render inside the tube (`0..maxVisualCapsules`).
  ///
  /// Guarantees at least `1` visible capsule whenever `remaining > 0` and `quota > 0`
  /// so a non-empty budget never appears falsely empty.
  final int visibleCapsuleCount;

  /// Fractional progress toward the next whole capsule in `[0.0, 1.0)`.
  ///
  /// Equals `0.0` when empty, overspent, or completely full.
  final double fractionalProgress;

  /// Clamped fill ratio (`remaining / quota`) in `[0.0, 1.0]`.
  final double fillRatio;

  /// Human-friendly "Nice Step" quick-dispense increment for rotary knob taps.
  final Money recommendedQuickStep;

  /// Number of tube vertical slots occupied by the frosted unpaid-escrow block.
  final int escrowVisualSlots;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is CapsuleMetrics &&
            other.maxVisualCapsules == maxVisualCapsules &&
            other.unitPerCapsuleMinor == unitPerCapsuleMinor &&
            other.visibleCapsuleCount == visibleCapsuleCount &&
            other.fractionalProgress == fractionalProgress &&
            other.fillRatio == fillRatio &&
            other.recommendedQuickStep == recommendedQuickStep &&
            other.escrowVisualSlots == escrowVisualSlots);
  }

  @override
  int get hashCode => Object.hash(
        maxVisualCapsules,
        unitPerCapsuleMinor,
        visibleCapsuleCount,
        fractionalProgress,
        fillRatio,
        recommendedQuickStep,
        escrowVisualSlots,
      );

  @override
  String toString() =>
      'CapsuleMetrics(visible: $visibleCapsuleCount/$maxVisualCapsules, '
      'unitMinor: $unitPerCapsuleMinor, frac: ${fractionalProgress.toStringAsFixed(3)}, '
      'quickStep: $recommendedQuickStep)';
}

/// Pure, stateless accounting and capsule-normalization engine for CAPSULE Ledger.
///
/// All arithmetic operates strictly in integer minor units ([Money]) to prevent
/// floating-point rounding drift.
class BudgetCalculator {
  /// Creates a [BudgetCalculator].
  const BudgetCalculator();

  /// Default visual capsule capacity of a full acrylic tube.
  static const int defaultMaxVisualCapsules = 16;

  /// Candidate human-friendly rotary knob step amounts (in major units / 元).
  static const List<int> _niceMajorSteps = <int>[
    1,
    2,
    5,
    10,
    20,
    50,
    100,
    200,
    500,
    1000,
    2000,
    5000,
    10000,
  ];

  /// Calculates the exact balance for [category]:
  ///
  /// `remaining = category.quota - unpaidEscrow - spent`
  ///
  /// Only [FixedBill] records with `isPaid == false` count toward `unpaidEscrow`.
  /// Once a fixed bill is marked paid (`isPaid == true`) and its settlement
  /// [LedgerTransaction] is recorded, the amount transitions seamlessly from
  /// `unpaidEscrow` into `spent` without double deduction.
  CategoryBalance calculateCategoryBalance({
    required BudgetCategory category,
    required List<FixedBill> fixedBills,
    required List<LedgerTransaction> transactions,
  }) {
    int unpaidEscrowMinor = 0;
    for (final FixedBill bill in fixedBills) {
      if (bill.categoryId == category.id && !bill.isPaid) {
        unpaidEscrowMinor += bill.amount.minorUnits;
      }
    }

    int spentMinor = 0;
    for (final LedgerTransaction tx in transactions) {
      if (tx.categoryId == category.id) {
        spentMinor += tx.amount.minorUnits;
      }
    }

    final Money unpaidEscrow = Money(unpaidEscrowMinor);
    final Money spent = Money(spentMinor);
    final Money remaining = category.quota - unpaidEscrow - spent;
    final bool isOverspent = remaining.isNegative;

    return CategoryBalance(
      categoryId: category.id,
      quota: category.quota,
      unpaidEscrow: unpaidEscrow,
      spent: spent,
      remaining: remaining,
      isOverspent: isOverspent,
      overspendAmount: isOverspent ? remaining.abs() : Money.zero,
    );
  }

  /// Calculates the monthly headline summary for [snapshot] relative to [referenceDate].
  ///
  /// - `spendableTotal = totalBudget - unpaidEscrowTotal - totalSpent`
  /// - `dailyAllowance` divides positive `spendableTotal` across remaining days
  ///   (inclusive of today for the active month) using floor integer division in
  ///   minor units so daily guidance never overshoots the actual balance.
  MonthlySummary calculateMonthlySummary({
    required MonthlyBudgetSnapshot snapshot,
    required DateTime referenceDate,
  }) {
    final List<CategoryBalance> balances = <CategoryBalance>[];
    int totalBudgetMinor = 0;
    int unpaidEscrowMinor = 0;
    int totalSpentMinor = 0;

    for (final BudgetCategory category in snapshot.categories) {
      final CategoryBalance balance = calculateCategoryBalance(
        category: category,
        fixedBills: snapshot.fixedBills,
        transactions: snapshot.transactions,
      );
      balances.add(balance);
      totalBudgetMinor += balance.quota.minorUnits;
      unpaidEscrowMinor += balance.unpaidEscrow.minorUnits;
      totalSpentMinor += balance.spent.minorUnits;
    }

    final Money totalBudget = Money(totalBudgetMinor);
    final Money unpaidEscrowTotal = Money(unpaidEscrowMinor);
    final Money totalSpent = Money(totalSpentMinor);
    final Money spendableTotal = totalBudget - unpaidEscrowTotal - totalSpent;

    final int snapshotMonthKey = snapshot.year * 12 + snapshot.month;
    final int referenceMonthKey = referenceDate.year * 12 + referenceDate.month;
    final bool isCurrentMonth = snapshotMonthKey == referenceMonthKey;
    final bool isPastMonth = snapshotMonthKey < referenceMonthKey;

    final int remainingDays;
    if (isPastMonth) {
      remainingDays = 0;
    } else if (isCurrentMonth) {
      final int daysLeft = snapshot.daysInMonth - referenceDate.day + 1;
      remainingDays = daysLeft.clamp(1, snapshot.daysInMonth);
    } else {
      remainingDays = snapshot.daysInMonth;
    }

    final Money dailyAllowance =
        remainingDays > 0 && spendableTotal.isPositive
            ? Money(spendableTotal.minorUnits ~/ remainingDays)
            : Money.zero;

    return MonthlySummary(
      ledgerId: snapshot.ledgerId,
      totalBudget: totalBudget,
      unpaidEscrowTotal: unpaidEscrowTotal,
      totalSpent: totalSpent,
      spendableTotal: spendableTotal,
      remainingDays: remainingDays,
      dailyAllowance: dailyAllowance,
      isCurrentMonth: isCurrentMonth,
      isPastMonth: isPastMonth,
      categoryBalances: balances,
    );
  }

  /// Normalizes any category budget scale (e.g. ¥448 utilities vs ¥5,500 rent)
  /// into a fixed [maxVisualCapsules] (default `16`) visual tube capacity.
  ///
  /// Uses exact integer scaling (`remaining * maxVisualCapsules ~/ quota`) to
  /// avoid IEEE-754 floor boundary glitches (e.g. `7.999999999999999`).
  CapsuleMetrics calculateCapsuleMetrics({
    required Money quota,
    required Money remaining,
    Money unpaidEscrow = Money.zero,
    int maxVisualCapsules = defaultMaxVisualCapsules,
    Money? customQuickStep,
  }) {
    if (maxVisualCapsules <= 0) {
      throw ArgumentError.value(
        maxVisualCapsules,
        'maxVisualCapsules',
        'Must be greater than zero',
      );
    }

    if (!quota.isPositive) {
      return CapsuleMetrics(
        maxVisualCapsules: maxVisualCapsules,
        unitPerCapsuleMinor: 0,
        visibleCapsuleCount: 0,
        fractionalProgress: 0.0,
        fillRatio: 0.0,
        recommendedQuickStep: customQuickStep ?? Money.zero,
        escrowVisualSlots: 0,
      );
    }

    // Ceiling division in minor units so 16 capsules always cover the full quota.
    final int unitPerCapsuleMinor =
        (quota.minorUnits + maxVisualCapsules - 1) ~/ maxVisualCapsules;

    final Money quickStep =
        customQuickStep ?? _snapToNiceStep(unitPerCapsuleMinor);

    final int escrowVisualSlots;
    if (!unpaidEscrow.isPositive) {
      escrowVisualSlots = 0;
    } else if (unpaidEscrow >= quota) {
      escrowVisualSlots = maxVisualCapsules;
    } else {
      final int scaledEscrow = unpaidEscrow.minorUnits * maxVisualCapsules;
      final int rawSlots = (scaledEscrow / quota.minorUnits).round();
      escrowVisualSlots = rawSlots.clamp(1, maxVisualCapsules);
    }

    if (!remaining.isPositive) {
      return CapsuleMetrics(
        maxVisualCapsules: maxVisualCapsules,
        unitPerCapsuleMinor: unitPerCapsuleMinor,
        visibleCapsuleCount: 0,
        fractionalProgress: 0.0,
        fillRatio: 0.0,
        recommendedQuickStep: quickStep,
        escrowVisualSlots: escrowVisualSlots,
      );
    }

    if (remaining >= quota) {
      return CapsuleMetrics(
        maxVisualCapsules: maxVisualCapsules,
        unitPerCapsuleMinor: unitPerCapsuleMinor,
        visibleCapsuleCount: maxVisualCapsules,
        fractionalProgress: 0.0,
        fillRatio: 1.0,
        recommendedQuickStep: quickStep,
        escrowVisualSlots: escrowVisualSlots,
      );
    }

    final int scaledNumerator = remaining.minorUnits * maxVisualCapsules;
    final int wholeCapsules = scaledNumerator ~/ quota.minorUnits;
    final int remainderMinor = scaledNumerator % quota.minorUnits;
    final double fractionalProgress = remainderMinor / quota.minorUnits;
    final double fillRatio = remaining.minorUnits / quota.minorUnits;

    // Preserve at least 1 physical capsule when remaining > 0 so positive
    // balances (e.g. ¥100 remaining out of ¥5,500 rent quota) stay visible.
    final int visibleCapsuleCount =
        wholeCapsules == 0 ? 1 : wholeCapsules.clamp(1, maxVisualCapsules);

    return CapsuleMetrics(
      maxVisualCapsules: maxVisualCapsules,
      unitPerCapsuleMinor: unitPerCapsuleMinor,
      visibleCapsuleCount: visibleCapsuleCount,
      fractionalProgress: fractionalProgress,
      fillRatio: fillRatio,
      recommendedQuickStep: quickStep,
      escrowVisualSlots: escrowVisualSlots,
    );
  }

  /// Computes how many active physical capsules should drop when unsealing a
  /// fixed bill, capped by [maxActiveEscrowDropCapsules] (default `16`) to
  /// prevent frame drops during large rent unsealing animations.
  int calculateEscrowDropCapsuleCount({
    required Money billAmount,
    required int unitPerCapsuleMinor,
    int maxActiveEscrowDropCapsules = defaultMaxVisualCapsules,
  }) {
    if (!billAmount.isPositive || maxActiveEscrowDropCapsules <= 0) {
      return 0;
    }
    if (unitPerCapsuleMinor <= 0) {
      return 1;
    }
    final int rawCount =
        (billAmount.minorUnits + unitPerCapsuleMinor - 1) ~/ unitPerCapsuleMinor;
    return rawCount.clamp(1, maxActiveEscrowDropCapsules);
  }

  static Money _snapToNiceStep(int unitPerCapsuleMinor) {
    final double targetMajor = unitPerCapsuleMinor / Money.minorUnitsPerMajor;
    int bestStep = _niceMajorSteps.first;
    double smallestDistance = (targetMajor - bestStep).abs();

    for (final int candidate in _niceMajorSteps) {
      final double distance = (targetMajor - candidate).abs();
      if (distance < smallestDistance) {
        smallestDistance = distance;
        bestStep = candidate;
      }
    }
    return Money.fromMajor(bestStep);
  }
}
