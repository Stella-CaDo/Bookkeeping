import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/data/storage/ledger_storage.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Clock provider returning the current system timestamp (overridable in tests).
final Provider<DateTime Function()> ledgerClockProvider =
    Provider<DateTime Function()>((Ref ref) => DateTime.now);

/// Immutable `(year, month)` calendar value used by the dynamic month window
/// switcher and full year/month picker.
class YearMonth implements Comparable<YearMonth> {
  /// Creates a [YearMonth].
  const YearMonth(this.year, this.month)
      : assert(month >= 1 && month <= 12, 'month must be in 1..12');

  /// Four-digit calendar year (e.g. `2026`).
  final int year;

  /// Calendar month (`1..12`).
  final int month;

  /// Canonical ledger key (`'YYYY-MM'`, e.g. `'2026-12'`).
  String get ledgerId =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  /// Short Chinese month label (`'12月'`).
  String get monthLabel => '$month月';

  /// Returns a [YearMonth] shifted by [deltaMonths] calendar months, safely
  /// wrapping across year boundaries.
  YearMonth shift(int deltaMonths) {
    final DateTime shifted = DateTime(year, month + deltaMonths);
    return YearMonth(shifted.year, shifted.month);
  }

  /// Linear month index for chronological ordering.
  int get _ordinal => year * 12 + (month - 1);

  @override
  int compareTo(YearMonth other) => _ordinal.compareTo(other._ordinal);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is YearMonth && other.year == year && other.month == month);
  }

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => ledgerId;
}

/// Classification of the most recent user mutation eligible for 1-tap undo.
enum UndoActionKind {
  /// Batch commit of staged catch-tray capsules ("记下").
  quickCommit,

  /// Immediate exact-amount entry via the mechanical keypad drawer.
  exactEntry,

  /// Unsealing & settling one or more fixed bills ("交了").
  fixedBillSettlement,

  /// Deleting an existing posted transaction (restoring any linked fixed bill).
  transactionDelete,
}

/// Snapshot metadata enabling instant 1-tap rollback of the latest committed
/// accounting action.
class UndoableAction {
  /// Creates an [UndoableAction].
  UndoableAction({
    required this.id,
    required this.kind,
    required this.message,
    required this.amount,
    required List<MonthlyBudgetSnapshot> previousMonths,
    required this.previousActiveMonthIndex,
    required this.createdAt,
    this.requiresPhysicsReload = true,
    Map<String, int> affectedCapsuleCounts = const <String, int>{},
    Map<String, CapsuleColorKey> affectedCapsuleColors =
        const <String, CapsuleColorKey>{},
  })  : previousMonths =
            List<MonthlyBudgetSnapshot>.unmodifiable(previousMonths),
        affectedCapsuleCounts =
            Map<String, int>.unmodifiable(affectedCapsuleCounts),
        affectedCapsuleColors =
            Map<String, CapsuleColorKey>.unmodifiable(affectedCapsuleColors);

  /// Unique action identifier.
  final String id;

  /// Type of committed action that can be rolled back.
  final UndoActionKind kind;

  /// Human-readable toast/banner message (e.g. `'已记入 吃饭 ¥23.68'`).
  final String message;

  /// Monetary amount associated with this action.
  final Money amount;

  /// Immutable snapshot of all months immediately prior to the mutation.
  final List<MonthlyBudgetSnapshot> previousMonths;

  /// Active month index immediately prior to the mutation.
  final int previousActiveMonthIndex;

  /// Timestamp when this action occurred.
  final DateTime createdAt;

  /// Whether undoing this action should increment `revision` to resync Forge2D.
  final bool requiresPhysicsReload;

  /// Per-category capsule counts affected by this action for animated Undo
  /// refill and counter-clockwise rotary knob rewind.
  final Map<String, int> affectedCapsuleCounts;

  /// Semantic capsule color keys per affected category for Undo refill arcs.
  final Map<String, CapsuleColorKey> affectedCapsuleColors;
}

/// A single uncommitted quick-dispense capsule currently resting in the catch
/// tray awaiting commit ("记下"), inline editing, or tap-to-undo.
class PendingTrayEntry {
  /// Creates a [PendingTrayEntry].
  const PendingTrayEntry({
    required this.capsuleId,
    required this.categoryId,
    required this.categoryName,
    required this.colorKey,
    required this.amount,
    required this.createdAt,
    this.note = '',
  });

  /// Identifier matching the physical tray capsule in `CapsulePhysicsWorld`.
  final String capsuleId;

  /// Category identifier that dispensed this capsule.
  final String categoryId;

  /// Human-readable category name (e.g. `'吃饭'`).
  final String categoryName;

  /// Semantic jelly-capsule color token.
  final CapsuleColorKey colorKey;

  /// Quick-dispense monetary amount in minor units.
  final Money amount;

  /// Creation timestamp for ordering and auditability.
  final DateTime createdAt;

  /// Optional per-capsule user memo edited in the pending tray sheet.
  final String note;

  /// Returns a copy with selectively updated fields.
  PendingTrayEntry copyWith({
    String? capsuleId,
    String? categoryId,
    String? categoryName,
    CapsuleColorKey? colorKey,
    Money? amount,
    DateTime? createdAt,
    String? note,
  }) {
    return PendingTrayEntry(
      capsuleId: capsuleId ?? this.capsuleId,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      colorKey: colorKey ?? this.colorKey,
      amount: amount ?? this.amount,
      createdAt: createdAt ?? this.createdAt,
      note: note ?? this.note,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PendingTrayEntry &&
            other.capsuleId == capsuleId &&
            other.categoryId == categoryId &&
            other.categoryName == categoryName &&
            other.colorKey == colorKey &&
            other.amount == amount &&
            other.createdAt == createdAt &&
            other.note == note);
  }

  @override
  int get hashCode => Object.hash(
        capsuleId,
        categoryId,
        categoryName,
        colorKey,
        amount,
        createdAt,
        note,
      );
}

/// Summary returned when an unpaid fixed-bill escrow block is settled ("交了"),
/// providing exact parameters for `CapsulePhysicsWorld.unsealEscrowAndPour`.
class SettledEscrowInfo {
  /// Creates a [SettledEscrowInfo].
  const SettledEscrowInfo({
    required this.categoryId,
    required this.colorKey,
    required this.billIds,
    required this.settledAmount,
    required this.dropCapsuleCount,
  });

  /// Category tube whose escrow block was unsealed.
  final String categoryId;

  /// Semantic capsule color for the pouring cascade.
  final CapsuleColorKey colorKey;

  /// Fixed bill identifiers transitioned to `isPaid == true`.
  final List<String> billIds;

  /// Total settled escrow amount.
  final Money settledAmount;

  /// Capped visual capsule count (`1..16`) to pour into the catch tray.
  final int dropCapsuleCount;
}

/// Immutable UI & accounting state for the CAPSULE Ledger v2 interactive machine,
/// Ledger page, Statistics page, and Settings page.
class Stage1MachineState {
  /// Creates a [Stage1MachineState].
  Stage1MachineState({
    required List<MonthlyBudgetSnapshot> months,
    required this.activeMonthIndex,
    required this.referenceDate,
    required List<PendingTrayEntry> pendingTrayEntries,
    required this.committedSummary,
    required this.effectiveSummary,
    required Map<String, CapsuleMetrics> capsuleMetrics,
    required this.revision,
    this.lastUndoableAction,
  })  : assert(
          activeMonthIndex >= 0 && activeMonthIndex < months.length,
          'activeMonthIndex out of range',
        ),
        months = List<MonthlyBudgetSnapshot>.unmodifiable(months),
        pendingTrayEntries =
            List<PendingTrayEntry>.unmodifiable(pendingTrayEntries),
        capsuleMetrics =
            Map<String, CapsuleMetrics>.unmodifiable(capsuleMetrics);

  /// All 3 coherent monthly snapshots (`11月`, `12月`, `1月`).
  final List<MonthlyBudgetSnapshot> months;

  /// Index of the currently active month in [months] (`0=11月, 1=12月, 2=1月`).
  final int activeMonthIndex;

  /// Reference date anchoring past/current/future month rules and daily allowance
  /// (`2026-12-12` -> `20` remaining days in December).
  final DateTime referenceDate;

  /// Uncommitted quick-dispense capsules currently held in the catch tray.
  final List<PendingTrayEntry> pendingTrayEntries;

  /// Committed accounting summary reflecting posted transactions & unpaid escrow.
  final MonthlySummary committedSummary;

  /// Live preview summary deducting [pendingTrayEntries] from category balances.
  ///
  /// Both the top split-flap header (`headerSpendableTotal`) and per-tube
  /// counter boxes bind to [effectiveSummary] for real-time synced feedback.
  final MonthlySummary effectiveSummary;

  /// Per-category capsule normalization metrics keyed by `categoryId`.
  final Map<String, CapsuleMetrics> capsuleMetrics;

  /// Monotonically incremented on month switches, CRUD mutations, undo, or
  /// hydration so the stage knows to reload the Forge2D tube stack cleanly.
  final int revision;

  /// Most recent committed action eligible for 1-tap undo banner/toast.
  final UndoableAction? lastUndoableAction;

  /// Currently displayed monthly ledger snapshot.
  MonthlyBudgetSnapshot get activeSnapshot => months[activeMonthIndex];

  /// Ordered categories for the active month.
  List<BudgetCategory> get categories => activeSnapshot.categories;

  /// Short month pill labels (e.g. `['11月', '12月', '1月']`).
  List<String> get monthLabels => months
      .map((MonthlyBudgetSnapshot snapshot) => '${snapshot.month}月')
      .toList(growable: false);

  /// Active calendar `(year, month)` currently displayed across all tabs.
  YearMonth get activeYearMonth =>
      YearMonth(activeSnapshot.year, activeSnapshot.month);

  /// Reference "this month" (`本月`) anchored to [referenceDate].
  YearMonth get currentCalendarMonth =>
      YearMonth(referenceDate.year, referenceDate.month);

  /// Three-slot quick switcher window centered on [activeYearMonth]:
  /// `[previousMonth, activeMonth, nextMonth]`.
  ///
  /// On initial load this defaults to `[上月, 本月, 下月]`, and glides cleanly
  /// whenever the user jumps to any other year/month.
  List<YearMonth> get quickWindowMonths => <YearMonth>[
        activeYearMonth.shift(-1),
        activeYearMonth,
        activeYearMonth.shift(1),
      ];

  /// Set of `ledgerId`s (`'YYYY-MM'`) that currently have recorded transactions.
  Set<String> get monthsWithTransactions => <String>{
        for (final MonthlyBudgetSnapshot month in months)
          if (month.transactions.isNotEmpty) month.ledgerId,
      };

  /// Live headline balance displayed in the split-flap header (`还能花` / `剩了`),
  /// synced in real time with staged [pendingTrayEntries].
  Money get headerSpendableTotal => effectiveSummary.spendableTotal;

  /// Committed headline spendable balance excluding uncommitted tray capsules.
  Money get committedSpendableTotal => committedSummary.spendableTotal;

  /// Whether the active month is strictly prior to [referenceDate].
  bool get isPastMonth => committedSummary.isPastMonth;

  /// Whether the active month matches [referenceDate]'s calendar month.
  bool get isCurrentMonth => committedSummary.isCurrentMonth;

  /// Remaining days in the active month (`20` for December baseline, `0` for past).
  int get remainingDays => effectiveSummary.remainingDays;

  /// Live safe daily spendable allowance (`¥34.17` for December baseline).
  Money get dailyAllowance => effectiveSummary.dailyAllowance;

  /// Whether at least one uncommitted capsule is currently resting in the tray.
  bool get hasPendingTray => pendingTrayEntries.isNotEmpty;

  /// Total monetary value of all pending capsules currently in the catch tray.
  Money get pendingTrayTotal => pendingTrayEntries.fold<Money>(
        Money.zero,
        (Money sum, PendingTrayEntry entry) => sum + entry.amount,
      );

  /// Formatted bottom commit pill button label when [hasPendingTray] is true
  /// (e.g. `'吃饭 40 · 记下'` or `'吃饭等 2 类 · 共 60 · 记下'`), or `null` when empty.
  String? get commitButtonLabel {
    if (pendingTrayEntries.isEmpty) {
      return null;
    }
    final Set<String> distinctCategoryIds = <String>{
      for (final PendingTrayEntry entry in pendingTrayEntries) entry.categoryId,
    };
    final PendingTrayEntry latest = pendingTrayEntries.last;
    final String formattedTotal = pendingTrayTotal.format();
    if (distinctCategoryIds.length == 1) {
      return '${latest.categoryName} $formattedTotal · 记下';
    }
    return '${latest.categoryName}等 ${distinctCategoryIds.length} 类 · 共 $formattedTotal · 记下';
  }

  /// Set of category IDs currently in overspent state (`effectiveRemaining < 0`).
  Set<String> get overspentCategoryIds => <String>{
        for (final CategoryBalance balance in effectiveSummary.categoryBalances)
          if (balance.isOverspent) balance.categoryId,
      };

  /// Returns whether [categoryId] currently holds any unpaid fixed-bill escrow.
  bool hasUnpaidEscrowFor(String categoryId) =>
      primaryUnpaidBillFor(categoryId) != null;

  /// Finds a [BudgetCategory] by [categoryId] in the active month.
  BudgetCategory? categoryById(String categoryId) {
    for (final BudgetCategory category in categories) {
      if (category.id == categoryId) {
        return category;
      }
    }
    return null;
  }

  /// Returns the committed [CategoryBalance] for [categoryId], if present.
  CategoryBalance? committedBalanceFor(String categoryId) {
    for (final CategoryBalance balance in committedSummary.categoryBalances) {
      if (balance.categoryId == categoryId) {
        return balance;
      }
    }
    return null;
  }

  /// Returns the live effective [CategoryBalance] (including pending tray
  /// capsules) for [categoryId], if present.
  CategoryBalance? effectiveBalanceFor(String categoryId) {
    for (final CategoryBalance balance in effectiveSummary.categoryBalances) {
      if (balance.categoryId == categoryId) {
        return balance;
      }
    }
    return null;
  }

  /// Returns the displayed remaining balance for [categoryId] shown below its knob.
  Money displayRemainingFor(String categoryId) =>
      effectiveBalanceFor(categoryId)?.remaining ?? Money.zero;

  /// Returns whether [categoryId] is currently overspent.
  bool isCategoryOverspent(String categoryId) =>
      effectiveBalanceFor(categoryId)?.isOverspent ?? false;

  /// Returns the first unpaid [FixedBill] for [categoryId], or `null` if settled.
  FixedBill? primaryUnpaidBillFor(String categoryId) {
    for (final FixedBill bill in activeSnapshot.fixedBills) {
      if (bill.categoryId == categoryId && !bill.isPaid) {
        return bill;
      }
    }
    return null;
  }

  /// Returns all fixed bills belonging to [categoryId] in the active month.
  List<FixedBill> fixedBillsForCategory(String categoryId) =>
      activeSnapshot.billsForCategory(categoryId);

  /// Returns posted transactions for [categoryId] sorted newest-first.
  List<LedgerTransaction> transactionsForCategory(String categoryId) {
    final List<LedgerTransaction> items =
        List<LedgerTransaction>.of(activeSnapshot.transactionsForCategory(categoryId));
    items.sort(
      (LedgerTransaction a, LedgerTransaction b) =>
          b.occurredAt.compareTo(a.occurredAt),
    );
    return List<LedgerTransaction>.unmodifiable(items);
  }

  /// Returns the rotary-knob quick-dispense step for [categoryId].
  Money quickStepForCategory(String categoryId) {
    final BudgetCategory? category = categoryById(categoryId);
    if (category != null &&
        category.quickDispenseStep != null &&
        category.quickDispenseStep!.isPositive) {
      return category.quickDispenseStep!;
    }
    final Money? metricStep = capsuleMetrics[categoryId]?.recommendedQuickStep;
    if (metricStep != null && metricStep.isPositive) {
      return metricStep;
    }
    return const Money.fromMajor(20);
  }
}

/// Riverpod [Notifier] managing CAPSULE Ledger's multi-month snapshots
/// (defaulting to a clean ¥1,500 monthly budget anchored to the system clock),
/// local persistence, pending catch-tray staging/editing, exact entry, 1-tap
/// post-commit undo, transaction CRUD, and category/fixed-bill management.
class Stage1MachineController extends Notifier<Stage1MachineState> {
  /// Default active month index (`1` = current calendar month in `[上月, 本月, 下月]`).
  static const int defaultMonthIndex = 1;

  /// Upper bound on simultaneously staged quick-dispense capsules in the tray.
  static const int maxPendingTrayEntries = 16;

  /// Persistence key used in [LedgerStorage] for serialized ledger state.
  static const String storageKey = 'capsule_ledger_state_v3';

  /// Schema version tag verified during storage hydration.
  static const int storageSchemaVersion = 3;

  static const BudgetCalculator _calculator = BudgetCalculator();

  int _sequence = 0;
  bool _isDisposed = false;
  bool _hasLocalMutation = false;

  DateTime _currentRealDate() {
    final DateTime now = ref.read(ledgerClockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  Stage1MachineState build() {
    _isDisposed = false;
    _hasLocalMutation = false;
    ref.onDispose(() {
      _isDisposed = true;
    });

    final DateTime today = _currentRealDate();
    final YearMonth currentYM = YearMonth(today.year, today.month);
    final YearMonth prevYM = currentYM.shift(-1);
    final YearMonth nextYM = currentYM.shift(1);

    final List<MonthlyBudgetSnapshot> initialMonths = <MonthlyBudgetSnapshot>[
      buildDefaultMonthSnapshot(year: prevYM.year, month: prevYM.month),
      buildDefaultMonthSnapshot(year: currentYM.year, month: currentYM.month),
      buildDefaultMonthSnapshot(year: nextYM.year, month: nextYM.month),
    ];

    unawaited(Future<void>.microtask(_hydrateFromStorage));

    return _composeState(
      months: initialMonths,
      activeMonthIndex: defaultMonthIndex,
      pendingTrayEntries: const <PendingTrayEntry>[],
      revision: 0,
    );
  }

  /// Switches the active monthly machine to [index] inside [Stage1MachineState.months],
  /// clearing any uncommitted catch-tray items.
  void switchMonth(int index) {
    if (index < 0 ||
        index >= state.months.length ||
        index == state.activeMonthIndex) {
      return;
    }
    state = _composeState(
      months: state.months,
      activeMonthIndex: index,
      pendingTrayEntries: const <PendingTrayEntry>[],
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Switches to any arbitrary calendar `(year, month)`.
  ///
  /// If a snapshot for `(year, month)` already exists, switches directly to it;
  /// otherwise creates a clean new monthly ledger inheriting the current
  /// category budget layout (and recurring fixed bills for current/future
  /// months), inserts it chronologically, and persists.
  void selectYearMonth(int year, int month) {
    final int clampedYear = year.clamp(2000, 2100);
    final int clampedMonth = month.clamp(1, 12);
    final MonthlyBudgetSnapshot active = state.activeSnapshot;
    if (active.year == clampedYear && active.month == clampedMonth) {
      return;
    }

    final int existingIndex = _findMonthIndex(state.months, clampedYear, clampedMonth);
    if (existingIndex >= 0) {
      switchMonth(existingIndex);
      return;
    }

    final List<FixedBill> recurringBills = _resolveRecurringBillsForNewMonth(
      state.months,
      year: clampedYear,
      month: clampedMonth,
      referenceDate: state.referenceDate,
      fallbackTemplate: active,
    );
    final MonthlyBudgetSnapshot created = buildCustomMonthSnapshot(
      year: clampedYear,
      month: clampedMonth,
      template: active,
      recurringBills: recurringBills,
    );
    final ({List<MonthlyBudgetSnapshot> months, int insertedIndex}) inserted =
        _insertMonthChronologically(state.months, created);

    state = _composeState(
      months: inserted.months,
      activeMonthIndex: inserted.insertedIndex,
      pendingTrayEntries: const <PendingTrayEntry>[],
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Jumps directly back to the reference current calendar month (`本月`).
  void jumpToCurrentMonth() {
    selectYearMonth(state.referenceDate.year, state.referenceDate.month);
  }

  /// Switches months relative to [state.activeSnapshot] across any past or
  /// future calendar month (used by header swipes and quick prev/next pills).
  void switchMonthByDelta(int delta) {
    if (delta == 0) {
      return;
    }
    final YearMonth target = state.activeYearMonth.shift(delta);
    selectYearMonth(target.year, target.month);
  }

  /// Returns the quick-dispense step amount for [categoryId] in the active month.
  Money quickStepForCategory(String categoryId) =>
      state.quickStepForCategory(categoryId);

  /// Records one rotary-knob quick dispense for [categoryId] in the pending
  /// catch tray, immediately deducting [categoryId]'s displayed balance and
  /// updating the synced split-flap header & bottom commit bar.
  ///
  /// Pass [capsuleId] from `CapsulePhysicsWorld.dispenseFromTube` so tap-to-undo
  /// maps 1:1 back to this pending entry.
  PendingTrayEntry? dispenseQuickStep(
    String categoryId, {
    String? capsuleId,
    Money? amount,
    String note = '',
  }) {
    if (state.pendingTrayEntries.length >= maxPendingTrayEntries) {
      return null;
    }

    final BudgetCategory? targetCategory = state.categoryById(categoryId);
    if (targetCategory == null) {
      return null;
    }

    final Money stepAmount = amount != null && amount.isPositive
        ? amount
        : state.quickStepForCategory(categoryId);
    final PendingTrayEntry entry = PendingTrayEntry(
      capsuleId: capsuleId ?? 'pending_${++_sequence}',
      categoryId: targetCategory.id,
      categoryName: targetCategory.name,
      colorKey: targetCategory.colorKey,
      amount: stepAmount,
      createdAt: _defaultTimestampForSnapshot(state.activeSnapshot),
      note: note.trim(),
    );

    final List<PendingTrayEntry> nextPending = <PendingTrayEntry>[
      ...state.pendingTrayEntries,
      entry,
    ];

    state = _composeState(
      months: state.months,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: nextPending,
      revision: state.revision,
      lastUndoableAction: state.lastUndoableAction,
    );
    return entry;
  }

  /// Edits a single staged pending tray capsule's [amount], [note], and/or
  /// [categoryId] before commit.
  PendingTrayEntry? updatePendingEntry(
    String capsuleId, {
    Money? amount,
    String? note,
    String? categoryId,
  }) {
    final int index = state.pendingTrayEntries.indexWhere(
      (PendingTrayEntry entry) => entry.capsuleId == capsuleId,
    );
    if (index < 0) {
      return null;
    }

    PendingTrayEntry current = state.pendingTrayEntries[index];
    if (categoryId != null && categoryId != current.categoryId) {
      final BudgetCategory? nextCategory = state.categoryById(categoryId);
      if (nextCategory == null) {
        return null;
      }
      current = current.copyWith(
        categoryId: nextCategory.id,
        categoryName: nextCategory.name,
        colorKey: nextCategory.colorKey,
      );
    }

    if (amount != null && amount.isPositive) {
      current = current.copyWith(amount: amount);
    }
    if (note != null) {
      current = current.copyWith(note: note.trim());
    }

    final List<PendingTrayEntry> nextPending =
        List<PendingTrayEntry>.of(state.pendingTrayEntries);
    nextPending[index] = current;

    state = _composeState(
      months: state.months,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: nextPending,
      revision: state.revision,
      lastUndoableAction: state.lastUndoableAction,
    );
    return current;
  }

  /// Removes a pending tray entry by [capsuleId], immediately restoring its
  /// category's displayed balance and synced headline total.
  PendingTrayEntry? undoPendingCapsule(String capsuleId) {
    final int index = state.pendingTrayEntries.indexWhere(
      (PendingTrayEntry entry) => entry.capsuleId == capsuleId,
    );
    if (index < 0) {
      return null;
    }

    final List<PendingTrayEntry> nextPending =
        List<PendingTrayEntry>.of(state.pendingTrayEntries);
    final PendingTrayEntry removed = nextPending.removeAt(index);

    state = _composeState(
      months: state.months,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: nextPending,
      revision: state.revision,
      lastUndoableAction: state.lastUndoableAction,
    );
    return removed;
  }

  /// Clears all uncommitted staged entries from the catch tray.
  void clearPendingTray() {
    if (state.pendingTrayEntries.isEmpty) {
      return;
    }
    state = _composeState(
      months: state.months,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: const <PendingTrayEntry>[],
      revision: state.revision,
      lastUndoableAction: state.lastUndoableAction,
    );
  }

  /// Commits all pending catch-tray entries as posted [LedgerTransaction]s,
  /// preserving individually noted entries and grouping un-noted quick entries
  /// per category. Records an [UndoableAction] and persists to local storage.
  List<LedgerTransaction> commitPendingTray() {
    if (state.pendingTrayEntries.isEmpty) {
      return const <LedgerTransaction>[];
    }

    final List<MonthlyBudgetSnapshot> previousMonths = state.months;
    final int previousActiveMonthIndex = state.activeMonthIndex;
    final MonthlyBudgetSnapshot current = state.activeSnapshot;
    final Money totalCommitted = state.pendingTrayTotal;
    final int totalEntriesCount = state.pendingTrayEntries.length;

    final List<LedgerTransaction> created = <LedgerTransaction>[];
    final Map<String, Money> unnotedAmountByCategory = <String, Money>{};
    final Map<String, int> unnotedCountByCategory = <String, int>{};
    final Map<String, DateTime> unnotedLatestTimeByCategory =
        <String, DateTime>{};

    for (final PendingTrayEntry entry in state.pendingTrayEntries) {
      final String trimmedNote = entry.note.trim();
      if (trimmedNote.isNotEmpty) {
        created.add(
          LedgerTransaction(
            id: 'tx_${current.ledgerId}_knob_${++_sequence}',
            ledgerId: current.ledgerId,
            categoryId: entry.categoryId,
            amount: entry.amount,
            occurredAt: entry.createdAt,
            note: trimmedNote,
            source: LedgerTransactionSource.knobDispense,
          ),
        );
      } else {
        unnotedAmountByCategory[entry.categoryId] =
            (unnotedAmountByCategory[entry.categoryId] ?? Money.zero) +
                entry.amount;
        unnotedCountByCategory[entry.categoryId] =
            (unnotedCountByCategory[entry.categoryId] ?? 0) + 1;
        unnotedLatestTimeByCategory[entry.categoryId] = entry.createdAt;
      }
    }

    for (final MapEntry<String, Money> grouped
        in unnotedAmountByCategory.entries) {
      final int count = unnotedCountByCategory[grouped.key] ?? 1;
      created.add(
        LedgerTransaction(
          id: 'tx_${current.ledgerId}_knob_${++_sequence}',
          ledgerId: current.ledgerId,
          categoryId: grouped.key,
          amount: grouped.value,
          occurredAt: unnotedLatestTimeByCategory[grouped.key] ??
              _defaultTimestampForSnapshot(current),
          note: count > 1 ? '旋钮快记 ×$count' : '旋钮快记',
          source: LedgerTransactionSource.knobDispense,
        ),
      );
    }

    final MonthlyBudgetSnapshot updatedSnapshot = current.copyWith(
      transactions: <LedgerTransaction>[
        ...current.transactions,
        ...created,
      ],
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[state.activeMonthIndex] = updatedSnapshot;

    final Map<String, int> committedCapsulesByCategory = <String, int>{};
    final Map<String, CapsuleColorKey> committedColorsByCategory =
        <String, CapsuleColorKey>{};
    for (final PendingTrayEntry entry in state.pendingTrayEntries) {
      committedCapsulesByCategory[entry.categoryId] =
          (committedCapsulesByCategory[entry.categoryId] ?? 0) + 1;
      committedColorsByCategory[entry.categoryId] = entry.colorKey;
    }

    final UndoableAction undoAction = UndoableAction(
      id: 'undo_${++_sequence}',
      kind: UndoActionKind.quickCommit,
      message:
          '已记下 $totalEntriesCount 笔 · 共 ${totalCommitted.formatWithSymbol()}',
      amount: totalCommitted,
      previousMonths: previousMonths,
      previousActiveMonthIndex: previousActiveMonthIndex,
      createdAt: DateTime.now(),
      affectedCapsuleCounts: committedCapsulesByCategory,
      affectedCapsuleColors: committedColorsByCategory,
    );

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: const <PendingTrayEntry>[],
      revision: state.revision,
      lastUndoableAction: undoAction,
    );
    _persistStateAsync();
    return created;
  }

  /// Appends an exact posted [LedgerTransaction] to the month matching
  /// [occurredAt] (falling back to the active month), leaving
  /// [Stage1MachineState.pendingTrayEntries] strictly UNTOUCHED.
  ///
  /// Records [Stage1MachineState.lastUndoableAction] and persists to storage.
  /// Pass [bumpRevision] `true` when invoked from outside the machine stage so
  /// the physics tubes resync automatically on return.
  LedgerTransaction addExactTransaction({
    required String categoryId,
    required Money amount,
    required DateTime occurredAt,
    String note = '',
    bool bumpRevision = false,
  }) {
    final List<MonthlyBudgetSnapshot> previousMonths = state.months;
    final int previousActiveMonthIndex = state.activeMonthIndex;

    List<MonthlyBudgetSnapshot> workingMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    int nextActiveMonthIndex = state.activeMonthIndex;
    int targetMonthIndex =
        _findMonthIndex(workingMonths, occurredAt.year, occurredAt.month);
    if (targetMonthIndex < 0) {
      final List<FixedBill> recurringBills = _resolveRecurringBillsForNewMonth(
        workingMonths,
        year: occurredAt.year,
        month: occurredAt.month,
        referenceDate: state.referenceDate,
        fallbackTemplate: state.activeSnapshot,
      );
      final MonthlyBudgetSnapshot createdMonth = buildCustomMonthSnapshot(
        year: occurredAt.year,
        month: occurredAt.month,
        template: state.activeSnapshot,
        recurringBills: recurringBills,
      );
      final ({List<MonthlyBudgetSnapshot> months, int insertedIndex}) inserted =
          _insertMonthChronologically(workingMonths, createdMonth);
      workingMonths = inserted.months;
      targetMonthIndex = inserted.insertedIndex;
      if (inserted.insertedIndex <= nextActiveMonthIndex) {
        nextActiveMonthIndex += 1;
      }
    }

    final MonthlyBudgetSnapshot targetMonth = workingMonths[targetMonthIndex];
    final String categoryName =
        _categoryNameInSnapshot(targetMonth, categoryId);

    final LedgerTransaction created = LedgerTransaction(
      id: 'tx_${targetMonth.ledgerId}_manual_${++_sequence}',
      ledgerId: targetMonth.ledgerId,
      categoryId: categoryId,
      amount: amount,
      occurredAt: occurredAt,
      note: note.trim(),
    );

    workingMonths[targetMonthIndex] = targetMonth.copyWith(
      transactions: <LedgerTransaction>[
        ...targetMonth.transactions,
        created,
      ],
    );

    final BudgetCategory? targetCategory = targetMonth.categories
        .cast<BudgetCategory?>()
        .firstWhere(
          (BudgetCategory? c) => c?.id == categoryId,
          orElse: () => null,
        );
    final UndoableAction undoAction = UndoableAction(
      id: 'undo_${++_sequence}',
      kind: UndoActionKind.exactEntry,
      message: '已记入 $categoryName ${amount.formatWithSymbol()}',
      amount: amount,
      previousMonths: previousMonths,
      previousActiveMonthIndex: previousActiveMonthIndex,
      createdAt: DateTime.now(),
      affectedCapsuleCounts: <String, int>{categoryId: 1},
      affectedCapsuleColors: targetCategory != null
          ? <String, CapsuleColorKey>{categoryId: targetCategory.colorKey}
          : const <String, CapsuleColorKey>{},
    );

    state = _composeState(
      months: workingMonths,
      activeMonthIndex: nextActiveMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: bumpRevision ? state.revision + 1 : state.revision,
      lastUndoableAction: undoAction,
    );
    _persistStateAsync();
    return created;
  }

  /// Rolls back the latest committed [Stage1MachineState.lastUndoableAction],
  /// incrementing `revision` so the physics world reloads tube counts & escrow
  /// state cleanly (unless [preservePhysics] is `true`, in which case the host
  /// stage animates the undo refill directly), clears `lastUndoableAction`,
  /// and persists.
  bool undoLastAction({bool preservePhysics = false}) {
    final UndoableAction? action = state.lastUndoableAction;
    if (action == null) {
      return false;
    }

    final int restoredMonthIndex = action.previousActiveMonthIndex.clamp(
      0,
      action.previousMonths.length - 1,
    );
    final List<PendingTrayEntry> nextPending =
        restoredMonthIndex == state.activeMonthIndex
            ? state.pendingTrayEntries
            : const <PendingTrayEntry>[];
    final bool shouldBumpRevision = !preservePhysics &&
        (action.requiresPhysicsReload ||
            restoredMonthIndex != state.activeMonthIndex);

    state = _composeState(
      months: action.previousMonths,
      activeMonthIndex: restoredMonthIndex,
      pendingTrayEntries: nextPending,
      revision: shouldBumpRevision ? state.revision + 1 : state.revision,
    );
    _persistStateAsync();
    return true;
  }

  /// Dismisses the active [Stage1MachineState.lastUndoableAction] banner.
  void dismissUndoAction() {
    if (state.lastUndoableAction == null) {
      return;
    }
    state = _composeState(
      months: state.months,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision,
    );
  }

  /// Updates an existing posted [LedgerTransaction] across months (supporting
  /// edits to category, amount, occurredAt, and note), bumps `revision`, and persists.
  void updateTransaction(LedgerTransaction updated) {
    int sourceMonthIndex = -1;
    int txIndex = -1;

    for (int m = 0; m < state.months.length; m++) {
      final int idx = state.months[m].transactions.indexWhere(
        (LedgerTransaction tx) => tx.id == updated.id,
      );
      if (idx >= 0) {
        sourceMonthIndex = m;
        txIndex = idx;
        break;
      }
    }
    if (sourceMonthIndex < 0 || txIndex < 0) {
      return;
    }

    final int destMonthIndex = _resolveMonthIndexForDate(
      updated.occurredAt,
      fallbackIndex: sourceMonthIndex,
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);

    if (destMonthIndex == sourceMonthIndex) {
      final MonthlyBudgetSnapshot target = nextMonths[sourceMonthIndex];
      final List<LedgerTransaction> nextTxs =
          List<LedgerTransaction>.of(target.transactions);
      nextTxs[txIndex] = updated.copyWith(
        ledgerId: target.ledgerId,
        note: updated.note.trim(),
      );
      nextMonths[sourceMonthIndex] = target.copyWith(transactions: nextTxs);
    } else {
      final MonthlyBudgetSnapshot source = nextMonths[sourceMonthIndex];
      final List<LedgerTransaction> sourceTxs =
          List<LedgerTransaction>.of(source.transactions)..removeAt(txIndex);
      nextMonths[sourceMonthIndex] = source.copyWith(transactions: sourceTxs);

      final MonthlyBudgetSnapshot dest = nextMonths[destMonthIndex];
      final List<LedgerTransaction> destTxs = <LedgerTransaction>[
        ...dest.transactions,
        updated.copyWith(
          ledgerId: dest.ledgerId,
          note: updated.note.trim(),
        ),
      ];
      nextMonths[destMonthIndex] = dest.copyWith(transactions: destTxs);
    }

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Deletes a posted transaction by [transactionId].
  ///
  /// If the deleted transaction settled a [FixedBill], restores that fixed bill
  /// back to unpaid escrow (`isPaid = false`). Records an [UndoableAction],
  /// bumps `revision`, and persists.
  void deleteTransaction(String transactionId) {
    int targetMonthIndex = -1;
    int txIndex = -1;

    for (int m = 0; m < state.months.length; m++) {
      final int idx = state.months[m].transactions.indexWhere(
        (LedgerTransaction tx) => tx.id == transactionId,
      );
      if (idx >= 0) {
        targetMonthIndex = m;
        txIndex = idx;
        break;
      }
    }
    if (targetMonthIndex < 0 || txIndex < 0) {
      return;
    }

    final List<MonthlyBudgetSnapshot> previousMonths = state.months;
    final int previousActiveMonthIndex = state.activeMonthIndex;
    final MonthlyBudgetSnapshot targetMonth = state.months[targetMonthIndex];
    final List<LedgerTransaction> nextTxs =
        List<LedgerTransaction>.of(targetMonth.transactions);
    final LedgerTransaction removed = nextTxs.removeAt(txIndex);

    final List<FixedBill> nextBills = targetMonth.fixedBills.map(
      (FixedBill bill) {
        final bool isLinked = bill.id == removed.linkedFixedBillId ||
            bill.linkedTransactionId == removed.id;
        if (!isLinked) {
          return bill;
        }
        return bill.copyWith(
          isPaid: false,
          clearPaidAt: true,
          clearLinkedTransactionId: true,
        );
      },
    ).toList(growable: false);

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[targetMonthIndex] = targetMonth.copyWith(
      fixedBills: nextBills,
      transactions: nextTxs,
    );

    final String categoryName =
        _categoryNameInSnapshot(targetMonth, removed.categoryId);
    final UndoableAction undoAction = UndoableAction(
      id: 'undo_${++_sequence}',
      kind: UndoActionKind.transactionDelete,
      message: '已删除 $categoryName ${removed.amount.formatWithSymbol()}',
      amount: removed.amount,
      previousMonths: previousMonths,
      previousActiveMonthIndex: previousActiveMonthIndex,
      createdAt: DateTime.now(),
    );

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision + 1,
      lastUndoableAction: undoAction,
    );
    _persistStateAsync();
  }

  /// Updates a category's metadata/quota in the active month, synchronizes any
  /// matching pending tray entries, bumps `revision`, and persists.
  void updateCategory({
    required String categoryId,
    String? name,
    Money? quota,
    CapsuleColorKey? colorKey,
    String? iconKey,
    Money? quickDispenseStep,
    bool clearQuickDispenseStep = false,
  }) {
    final MonthlyBudgetSnapshot current = state.activeSnapshot;
    final int index = current.categories.indexWhere(
      (BudgetCategory category) => category.id == categoryId,
    );
    if (index < 0) {
      return;
    }

    final BudgetCategory existing = current.categories[index];
    final String? trimmedName = name?.trim();
    final BudgetCategory updated = existing.copyWith(
      name: trimmedName != null && trimmedName.isNotEmpty ? trimmedName : null,
      quota: quota != null && !quota.isNegative ? quota : null,
      colorKey: colorKey,
      iconKey: iconKey != null && iconKey.isNotEmpty ? iconKey : null,
      quickDispenseStep: quickDispenseStep,
      clearQuickDispenseStep: clearQuickDispenseStep,
    );

    final List<BudgetCategory> nextCategories =
        List<BudgetCategory>.of(current.categories);
    nextCategories[index] = updated;

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[state.activeMonthIndex] = current.copyWith(
      categories: nextCategories,
    );

    final List<PendingTrayEntry> nextPending = state.pendingTrayEntries
        .map((PendingTrayEntry entry) {
          if (entry.categoryId != categoryId) {
            return entry;
          }
          return entry.copyWith(
            categoryName: updated.name,
            colorKey: updated.colorKey,
          );
        })
        .toList(growable: false);

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: nextPending,
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Proportionally allocates [totalBudget] across [categories] using
  /// largest-remainder rounding (whole-yuan granularity when [totalBudget]
  /// has no cents) so the returned quotas sum to [totalBudget] exactly.
  static List<Money> allocateMonthlyBudgetQuotas(
    List<BudgetCategory> categories,
    Money totalBudget,
  ) {
    if (categories.isEmpty) {
      return const <Money>[];
    }
    final int targetMinor = math.max(0, totalBudget.minorUnits);
    final List<int> weights = <int>[
      for (final BudgetCategory cat in categories)
        math.max(0, cat.quota.minorUnits),
    ];
    int weightSum = weights.fold<int>(0, (int a, int b) => a + b);
    if (weightSum <= 0) {
      const List<int> fallback = <int>[600, 180, 250, 220, 150, 100];
      for (int i = 0; i < weights.length; i++) {
        weights[i] = i < fallback.length ? fallback[i] : 100;
      }
      weightSum = weights.fold<int>(0, (int a, int b) => a + b);
    }

    final bool wholeYuan = targetMinor % 100 == 0;
    final int unitScale = wholeYuan ? 100 : 1;
    final int targetUnits = targetMinor ~/ unitScale;

    final List<int> allocatedUnits = List<int>.filled(categories.length, 0);
    final List<double> remainders = List<double>.filled(categories.length, 0.0);
    int assigned = 0;

    for (int i = 0; i < categories.length; i++) {
      final double exact = targetUnits * weights[i] / weightSum;
      final int floored = exact.floor();
      allocatedUnits[i] = floored;
      remainders[i] = exact - floored;
      assigned += floored;
    }

    final int leftover = targetUnits - assigned;
    if (leftover > 0) {
      final List<int> order = List<int>.generate(categories.length, (int i) => i)
        ..sort((int a, int b) {
          final int cmp = remainders[b].compareTo(remainders[a]);
          if (cmp != 0) {
            return cmp;
          }
          return weights[b].compareTo(weights[a]);
        });
      for (int k = 0; k < leftover; k++) {
        allocatedUnits[order[k % order.length]] += 1;
      }
    }

    return List<Money>.generate(
      categories.length,
      (int i) => Money(allocatedUnits[i] * unitScale),
      growable: false,
    );
  }

  /// Sets the active month's total budget to [totalBudget], proportionally
  /// scaling all category quotas so their sum equals [totalBudget] exactly
  /// (using whole-yuan largest-remainder rounding when [totalBudget] is a
  /// whole-yuan amount), bumps `revision`, and persists.
  void setMonthlyTotalBudget(Money totalBudget) {
    if (totalBudget.isNegative) {
      return;
    }
    final MonthlyBudgetSnapshot current = state.activeSnapshot;
    final List<BudgetCategory> categories = current.categories;
    if (categories.isEmpty) {
      return;
    }

    final List<Money> allocated =
        allocateMonthlyBudgetQuotas(categories, totalBudget);
    final List<BudgetCategory> nextCategories = List<BudgetCategory>.generate(
      categories.length,
      (int i) => categories[i].copyWith(quota: allocated[i]),
      growable: false,
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[state.activeMonthIndex] = current.copyWith(
      categories: nextCategories,
    );

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Adds a new unpaid [FixedBill] escrow item to [categoryId] in the active
  /// month, bumps `revision`, and persists.
  FixedBill? addFixedBill({
    required String categoryId,
    required String title,
    required Money amount,
    int? dueDay,
    bool autoRenew = true,
  }) {
    final String trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty ||
        !amount.isPositive ||
        state.categoryById(categoryId) == null) {
      return null;
    }

    final MonthlyBudgetSnapshot current = state.activeSnapshot;
    final FixedBill created = FixedBill(
      id: 'bill_${current.ledgerId}_${++_sequence}',
      ledgerId: current.ledgerId,
      categoryId: categoryId,
      title: trimmedTitle,
      amount: amount,
      dueDay: dueDay?.clamp(1, 31),
      autoRenew: autoRenew,
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[state.activeMonthIndex] = current.copyWith(
      fixedBills: <FixedBill>[
        ...current.fixedBills,
        created,
      ],
    );

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
    return created;
  }

  /// Updates an existing [FixedBill], bumps `revision`, and persists.
  void updateFixedBill(FixedBill updated) {
    int targetMonthIndex = -1;
    int billIndex = -1;

    for (int m = 0; m < state.months.length; m++) {
      final int idx = state.months[m].fixedBills.indexWhere(
        (FixedBill bill) => bill.id == updated.id,
      );
      if (idx >= 0) {
        targetMonthIndex = m;
        billIndex = idx;
        break;
      }
    }
    if (targetMonthIndex < 0 || billIndex < 0) {
      return;
    }

    final MonthlyBudgetSnapshot target = state.months[targetMonthIndex];
    final List<FixedBill> nextBills = List<FixedBill>.of(target.fixedBills);
    nextBills[billIndex] = updated.copyWith(
      ledgerId: target.ledgerId,
      title: updated.title.trim(),
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[targetMonthIndex] = target.copyWith(fixedBills: nextBills);

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Deletes a [FixedBill] by [billId], bumps `revision`, and persists.
  void deleteFixedBill(String billId) {
    int targetMonthIndex = -1;
    int billIndex = -1;

    for (int m = 0; m < state.months.length; m++) {
      final int idx = state.months[m].fixedBills.indexWhere(
        (FixedBill bill) => bill.id == billId,
      );
      if (idx >= 0) {
        targetMonthIndex = m;
        billIndex = idx;
        break;
      }
    }
    if (targetMonthIndex < 0 || billIndex < 0) {
      return;
    }

    final MonthlyBudgetSnapshot target = state.months[targetMonthIndex];
    final List<FixedBill> nextBills = List<FixedBill>.of(target.fixedBills)
      ..removeAt(billIndex);

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[targetMonthIndex] = target.copyWith(fixedBills: nextBills);

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: state.revision + 1,
      lastUndoableAction: state.lastUndoableAction,
    );
    _persistStateAsync();
  }

  /// Settles a single unpaid [FixedBill] by [billId] in the active month,
  /// converting unpaid escrow 1:1 into a posted settlement transaction so
  /// headline `还能花` remains strictly unchanged. Records an [UndoableAction]
  /// and persists.
  SettledEscrowInfo? settleFixedBillById(
    String billId, {
    bool bumpRevision = false,
  }) {
    final MonthlyBudgetSnapshot current = state.activeSnapshot;
    FixedBill? targetBill;
    for (final FixedBill bill in current.fixedBills) {
      if (bill.id == billId && !bill.isPaid) {
        targetBill = bill;
        break;
      }
    }
    if (targetBill == null) {
      return null;
    }

    final BudgetCategory? targetCategory =
        state.categoryById(targetBill.categoryId);
    if (targetCategory == null) {
      return null;
    }

    final List<MonthlyBudgetSnapshot> previousMonths = state.months;
    final int previousActiveMonthIndex = state.activeMonthIndex;
    final DateTime settledAt = _defaultTimestampForSnapshot(current);
    final String txId = 'tx_${current.ledgerId}_escrow_${++_sequence}';

    final List<FixedBill> nextBills = current.fixedBills.map((FixedBill bill) {
      if (bill.id != targetBill!.id) {
        return bill;
      }
      return bill.copyWith(
        isPaid: true,
        paidAt: settledAt,
        linkedTransactionId: txId,
      );
    }).toList(growable: false);

    final LedgerTransaction settlementTx = LedgerTransaction(
      id: txId,
      ledgerId: current.ledgerId,
      categoryId: targetBill.categoryId,
      amount: targetBill.amount,
      occurredAt: settledAt,
      note: '${targetBill.title}固定账单核销',
      source: LedgerTransactionSource.fixedBillSettlement,
      linkedFixedBillId: targetBill.id,
    );

    final int unitPerCapsuleMinor =
        state.capsuleMetrics[targetBill.categoryId]?.unitPerCapsuleMinor ?? 0;
    final int dropCount = _calculator.calculateEscrowDropCapsuleCount(
      billAmount: targetBill.amount,
      unitPerCapsuleMinor: unitPerCapsuleMinor,
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[state.activeMonthIndex] = current.copyWith(
      fixedBills: nextBills,
      transactions: <LedgerTransaction>[
        ...current.transactions,
        settlementTx,
      ],
    );

    final UndoableAction undoAction = UndoableAction(
      id: 'undo_${++_sequence}',
      kind: UndoActionKind.fixedBillSettlement,
      message:
          '账单已支付 · ${targetBill.title} ${targetBill.amount.formatWithSymbol()}',
      amount: targetBill.amount,
      previousMonths: previousMonths,
      previousActiveMonthIndex: previousActiveMonthIndex,
      createdAt: DateTime.now(),
      affectedCapsuleCounts: <String, int>{targetCategory.id: dropCount},
      affectedCapsuleColors: <String, CapsuleColorKey>{
        targetCategory.id: targetCategory.colorKey,
      },
    );

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: bumpRevision ? state.revision + 1 : state.revision,
      lastUndoableAction: undoAction,
    );
    _persistStateAsync();

    return SettledEscrowInfo(
      categoryId: targetCategory.id,
      colorKey: targetCategory.colorKey,
      billIds: <String>[targetBill.id],
      settledAmount: targetBill.amount,
      dropCapsuleCount: dropCount,
    );
  }

  /// Settles all unpaid fixed bills belonging to [categoryId] in the active
  /// month, converting unpaid escrow 1:1 into posted settlement transactions so
  /// headline `还能花` remains strictly unchanged. Records an [UndoableAction]
  /// and persists.
  SettledEscrowInfo? settleEscrowForCategory(
    String categoryId, {
    bool bumpRevision = false,
  }) {
    final MonthlyBudgetSnapshot current = state.activeSnapshot;
    final BudgetCategory? targetCategory = state.categoryById(categoryId);
    if (targetCategory == null) {
      return null;
    }

    final List<FixedBill> unpaidBills = current.fixedBills
        .where(
          (FixedBill bill) => bill.categoryId == categoryId && !bill.isPaid,
        )
        .toList(growable: false);
    if (unpaidBills.isEmpty) {
      return null;
    }

    final List<MonthlyBudgetSnapshot> previousMonths = state.months;
    final int previousActiveMonthIndex = state.activeMonthIndex;
    final DateTime settledAt = _defaultTimestampForSnapshot(current);

    final List<FixedBill> nextBills = <FixedBill>[];
    final List<LedgerTransaction> settlementTxs = <LedgerTransaction>[];
    final List<String> settledIds = <String>[];
    Money totalSettled = Money.zero;

    for (final FixedBill bill in current.fixedBills) {
      if (bill.categoryId == categoryId && !bill.isPaid) {
        final String txId = 'tx_${current.ledgerId}_escrow_${++_sequence}';
        nextBills.add(
          bill.copyWith(
            isPaid: true,
            paidAt: settledAt,
            linkedTransactionId: txId,
          ),
        );
        settlementTxs.add(
          LedgerTransaction(
            id: txId,
            ledgerId: current.ledgerId,
            categoryId: bill.categoryId,
            amount: bill.amount,
            occurredAt: settledAt,
            note: '${bill.title}固定账单核销',
            source: LedgerTransactionSource.fixedBillSettlement,
            linkedFixedBillId: bill.id,
          ),
        );
        settledIds.add(bill.id);
        totalSettled += bill.amount;
      } else {
        nextBills.add(bill);
      }
    }

    final int unitPerCapsuleMinor =
        state.capsuleMetrics[categoryId]?.unitPerCapsuleMinor ?? 0;
    final int dropCount = _calculator.calculateEscrowDropCapsuleCount(
      billAmount: totalSettled,
      unitPerCapsuleMinor: unitPerCapsuleMinor,
    );

    final MonthlyBudgetSnapshot updatedSnapshot = current.copyWith(
      fixedBills: nextBills,
      transactions: <LedgerTransaction>[
        ...current.transactions,
        ...settlementTxs,
      ],
    );

    final List<MonthlyBudgetSnapshot> nextMonths =
        List<MonthlyBudgetSnapshot>.of(state.months);
    nextMonths[state.activeMonthIndex] = updatedSnapshot;

    final String label = unpaidBills.length == 1
        ? unpaidBills.first.title
        : '${targetCategory.name}固定账单';
    final UndoableAction undoAction = UndoableAction(
      id: 'undo_${++_sequence}',
      kind: UndoActionKind.fixedBillSettlement,
      message: '账单已支付 · $label ${totalSettled.formatWithSymbol()}',
      amount: totalSettled,
      previousMonths: previousMonths,
      previousActiveMonthIndex: previousActiveMonthIndex,
      createdAt: DateTime.now(),
      affectedCapsuleCounts: <String, int>{targetCategory.id: dropCount},
      affectedCapsuleColors: <String, CapsuleColorKey>{
        targetCategory.id: targetCategory.colorKey,
      },
    );

    state = _composeState(
      months: nextMonths,
      activeMonthIndex: state.activeMonthIndex,
      pendingTrayEntries: state.pendingTrayEntries,
      revision: bumpRevision ? state.revision + 1 : state.revision,
      lastUndoableAction: undoAction,
    );
    _persistStateAsync();

    return SettledEscrowInfo(
      categoryId: targetCategory.id,
      colorKey: targetCategory.colorKey,
      billIds: settledIds,
      settledAmount: totalSettled,
      dropCapsuleCount: dropCount,
    );
  }

  Stage1MachineState _composeState({
    required List<MonthlyBudgetSnapshot> months,
    required int activeMonthIndex,
    required List<PendingTrayEntry> pendingTrayEntries,
    required int revision,
    UndoableAction? lastUndoableAction,
  }) {
    final DateTime referenceDate = _currentRealDate();
    final MonthlyBudgetSnapshot activeSnapshot = months[activeMonthIndex];
    final MonthlySummary committedSummary = _calculator.calculateMonthlySummary(
      snapshot: activeSnapshot,
      referenceDate: referenceDate,
    );

    final MonthlySummary effectiveSummary;
    if (pendingTrayEntries.isEmpty) {
      effectiveSummary = committedSummary;
    } else {
      final List<LedgerTransaction> virtualTxs = <LedgerTransaction>[
        ...activeSnapshot.transactions,
        for (final PendingTrayEntry entry in pendingTrayEntries)
          LedgerTransaction(
            id: 'virtual_${entry.capsuleId}',
            ledgerId: activeSnapshot.ledgerId,
            categoryId: entry.categoryId,
            amount: entry.amount,
            occurredAt: entry.createdAt,
            note: entry.note,
            source: LedgerTransactionSource.knobDispense,
          ),
      ];
      effectiveSummary = _calculator.calculateMonthlySummary(
        snapshot: activeSnapshot.copyWith(transactions: virtualTxs),
        referenceDate: referenceDate,
      );
    }

    final Map<String, CategoryBalance> effectiveById =
        <String, CategoryBalance>{
      for (final CategoryBalance balance in effectiveSummary.categoryBalances)
        balance.categoryId: balance,
    };

    final Map<String, CapsuleMetrics> metrics = <String, CapsuleMetrics>{};
    for (final BudgetCategory category in activeSnapshot.categories) {
      final CategoryBalance? balance = effectiveById[category.id];
      metrics[category.id] = _calculator.calculateCapsuleMetrics(
        quota: category.quota,
        remaining: balance?.remaining ?? category.quota,
        unpaidEscrow: balance?.unpaidEscrow ?? Money.zero,
        customQuickStep: category.quickDispenseStep,
      );
    }

    return Stage1MachineState(
      months: months,
      activeMonthIndex: activeMonthIndex,
      referenceDate: referenceDate,
      pendingTrayEntries: pendingTrayEntries,
      committedSummary: committedSummary,
      effectiveSummary: effectiveSummary,
      capsuleMetrics: metrics,
      revision: revision,
      lastUndoableAction: lastUndoableAction,
    );
  }

  Future<void> _hydrateFromStorage() async {
    if (_isDisposed || _hasLocalMutation) {
      return;
    }
    try {
      final LedgerStorage storage = ref.read(ledgerStorageProvider);
      final String? raw = await storage.readString(storageKey);
      if (_isDisposed || _hasLocalMutation || raw == null || raw.isEmpty) {
        return;
      }

      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<Object?, Object?>) {
        return;
      }

      final Object? version = decoded['version'];
      if (version is! num || version.toInt() != storageSchemaVersion) {
        return;
      }

      final Object? rawMonths = decoded['months'];
      if (rawMonths is! List<Object?> || rawMonths.isEmpty) {
        return;
      }

      final List<MonthlyBudgetSnapshot> hydratedMonths =
          <MonthlyBudgetSnapshot>[];
      for (final Object? item in rawMonths) {
        if (item is! Map<Object?, Object?>) {
          return;
        }
        final Map<String, Object?> monthMap = <String, Object?>{};
        for (final MapEntry<Object?, Object?> entry in item.entries) {
          if (entry.key is! String) {
            return;
          }
          monthMap[entry.key! as String] = entry.value;
        }
        hydratedMonths.add(MonthlyBudgetSnapshot.fromJson(monthMap));
      }

      if (hydratedMonths.isEmpty || _isDisposed || _hasLocalMutation) {
        return;
      }

      final Object? rawIndex = decoded['activeMonthIndex'];
      int hydratedIndex = rawIndex is num
          ? rawIndex.toInt().clamp(0, hydratedMonths.length - 1)
          : defaultMonthIndex.clamp(0, hydratedMonths.length - 1);

      final Object? rawSeq = decoded['sequence'];
      if (rawSeq is num) {
        _sequence = math.max(_sequence, rawSeq.toInt());
      }

      // Ensure today's real [prev, current, next] window exists on launch,
      // automatically rolling over auto-renew fixed bills into any newly
      // arrived calendar month.
      List<MonthlyBudgetSnapshot> finalMonths = hydratedMonths;
      final DateTime today = _currentRealDate();
      final YearMonth currentYM = YearMonth(today.year, today.month);
      final String savedActiveLedgerId = finalMonths[hydratedIndex].ledgerId;
      bool createdCurrentMonth = false;

      for (final YearMonth target in <YearMonth>[
        currentYM.shift(-1),
        currentYM,
        currentYM.shift(1),
      ]) {
        if (_findMonthIndex(finalMonths, target.year, target.month) < 0) {
          final MonthlyBudgetSnapshot template = finalMonths.last;
          final List<FixedBill> recurringBills =
              _resolveRecurringBillsForNewMonth(
            finalMonths,
            year: target.year,
            month: target.month,
            referenceDate: today,
            fallbackTemplate: template,
          );
          final MonthlyBudgetSnapshot created = buildCustomMonthSnapshot(
            year: target.year,
            month: target.month,
            template: template,
            recurringBills: recurringBills,
          );
          finalMonths =
              _insertMonthChronologically(finalMonths, created).months;
          if (target == currentYM) {
            createdCurrentMonth = true;
          }
        }
      }

      if (createdCurrentMonth) {
        hydratedIndex =
            _findMonthIndex(finalMonths, currentYM.year, currentYM.month);
      } else {
        final int mapped = finalMonths.indexWhere(
          (MonthlyBudgetSnapshot m) => m.ledgerId == savedActiveLedgerId,
        );
        hydratedIndex = mapped >= 0
            ? mapped
            : _findMonthIndex(finalMonths, currentYM.year, currentYM.month)
                .clamp(0, finalMonths.length - 1);
      }

      state = _composeState(
        months: finalMonths,
        activeMonthIndex: hydratedIndex,
        pendingTrayEntries: const <PendingTrayEntry>[],
        revision: state.revision + 1,
      );
    } catch (_) {
      // Corrupt or unavailable persisted storage safely falls back to clean default state.
    }
  }

  void _persistStateAsync() {
    _hasLocalMutation = true;
    final Map<String, Object?> payload = <String, Object?>{
      'version': storageSchemaVersion,
      'activeMonthIndex': state.activeMonthIndex,
      'sequence': _sequence,
      'months': state.months
          .map((MonthlyBudgetSnapshot month) => month.toJson())
          .toList(growable: false),
    };
    final String encoded = jsonEncode(payload);
    unawaited(_writeSerializedState(encoded));
  }

  Future<void> _writeSerializedState(String encoded) async {
    try {
      await ref.read(ledgerStorageProvider).writeString(storageKey, encoded);
    } catch (_) {
      // Persistence failures never crash user interactions.
    }
  }

  static int _findMonthIndex(
    List<MonthlyBudgetSnapshot> months,
    int year,
    int month,
  ) {
    for (int i = 0; i < months.length; i++) {
      final MonthlyBudgetSnapshot item = months[i];
      if (item.year == year && item.month == month) {
        return i;
      }
    }
    return -1;
  }

  static ({List<MonthlyBudgetSnapshot> months, int insertedIndex})
      _insertMonthChronologically(
    List<MonthlyBudgetSnapshot> existing,
    MonthlyBudgetSnapshot toInsert,
  ) {
    final int targetOrdinal = toInsert.year * 12 + toInsert.month;
    final List<MonthlyBudgetSnapshot> next =
        List<MonthlyBudgetSnapshot>.of(existing);
    int insertAt = next.length;
    for (int i = 0; i < next.length; i++) {
      final int itemOrdinal = next[i].year * 12 + next[i].month;
      if (targetOrdinal < itemOrdinal) {
        insertAt = i;
        break;
      }
    }
    next.insert(insertAt, toInsert);
    return (months: next, insertedIndex: insertAt);
  }

  static List<FixedBill> _resolveRecurringBillsForNewMonth(
    List<MonthlyBudgetSnapshot> months, {
    required int year,
    required int month,
    required DateTime referenceDate,
    required MonthlyBudgetSnapshot fallbackTemplate,
  }) {
    final int targetOrdinal = year * 12 + month;
    final int refOrdinal = referenceDate.year * 12 + referenceDate.month;
    // Past months open cleanly without fabricating unpaid escrow debts.
    if (targetOrdinal < refOrdinal) {
      return const <FixedBill>[];
    }

    // Prefer the chronologically nearest preceding month that defines any
    // auto-renewing fixed bills; fall back to the active template if needed.
    MonthlyBudgetSnapshot? bestSource;
    int bestOrdinal = -1;
    for (final MonthlyBudgetSnapshot candidate in months) {
      final int ord = candidate.year * 12 + candidate.month;
      if (ord < targetOrdinal &&
          ord > bestOrdinal &&
          candidate.fixedBills.any((FixedBill b) => b.autoRenew)) {
        bestOrdinal = ord;
        bestSource = candidate;
      }
    }

    final MonthlyBudgetSnapshot source = bestSource ?? fallbackTemplate;
    return source.fixedBills
        .where((FixedBill b) => b.autoRenew)
        .toList(growable: false);
  }

  /// Builds a clean monthly ledger snapshot for an arbitrary [(year, month)]
  /// inheriting category budgets, icons, colors, and quick steps from [template]
  /// and optionally carrying over unpaid [recurringBills].
  static MonthlyBudgetSnapshot buildCustomMonthSnapshot({
    required int year,
    required int month,
    required MonthlyBudgetSnapshot template,
    List<FixedBill> recurringBills = const <FixedBill>[],
  }) {
    final String ledgerId = YearMonth(year, month).ledgerId;
    final List<BudgetCategory> categories = template.categories.isNotEmpty
        ? template.categories
            .map((BudgetCategory c) => c.copyWith(ledgerId: ledgerId))
            .toList(growable: false)
        : _standardCategories(ledgerId);

    final List<FixedBill> clonedBills = List<FixedBill>.generate(
      recurringBills.length,
      (int i) {
        final FixedBill bill = recurringBills[i];
        return FixedBill(
          id: 'bill_${year}_${month.toString().padLeft(2, '0')}_$i',
          ledgerId: ledgerId,
          categoryId: bill.categoryId,
          title: bill.title,
          amount: bill.amount,
          dueDay: bill.dueDay,
          autoRenew: bill.autoRenew,
        );
      },
    );

    return MonthlyBudgetSnapshot(
      ledgerId: ledgerId,
      year: year,
      month: month,
      categories: categories,
      fixedBills: clonedBills,
      transactions: const <LedgerTransaction>[],
    );
  }

  int _resolveMonthIndexForDate(
    DateTime occurredAt, {
    int? fallbackIndex,
  }) {
    final int found =
        _findMonthIndex(state.months, occurredAt.year, occurredAt.month);
    return found >= 0 ? found : (fallbackIndex ?? state.activeMonthIndex);
  }

  String _categoryNameInSnapshot(
    MonthlyBudgetSnapshot snapshot,
    String categoryId,
  ) {
    for (final BudgetCategory category in snapshot.categories) {
      if (category.id == categoryId) {
        return category.name;
      }
    }
    return state.categoryById(categoryId)?.name ?? categoryId;
  }

  DateTime _defaultTimestampForSnapshot(MonthlyBudgetSnapshot snapshot) {
    final DateTime now = ref.read(ledgerClockProvider)();
    final DateTime refDate = state.referenceDate;
    if (snapshot.year == refDate.year && snapshot.month == refDate.month) {
      return DateTime(
        refDate.year,
        refDate.month,
        refDate.day,
        now.hour,
        now.minute,
      );
    }
    final int snapshotKey = snapshot.year * 12 + snapshot.month;
    final int refKey = refDate.year * 12 + refDate.month;
    final int day = snapshotKey < refKey ? snapshot.daysInMonth : 1;
    return DateTime(snapshot.year, snapshot.month, day, 12);
  }

  static List<BudgetCategory> _standardCategories(String ledgerId) {
    return <BudgetCategory>[
      BudgetCategory(
        id: 'food',
        ledgerId: ledgerId,
        name: '吃饭',
        colorKey: CapsuleColorKey.peach,
        iconKey: 'food',
        quota: const Money.fromMajor(600),
        sortOrder: 0,
        quickDispenseStep: const Money.fromMajor(20),
      ),
      BudgetCategory(
        id: 'fruit',
        ledgerId: ledgerId,
        name: '水果',
        colorKey: CapsuleColorKey.mint,
        iconKey: 'fruit',
        quota: const Money.fromMajor(180),
        sortOrder: 1,
        quickDispenseStep: const Money.fromMajor(15),
      ),
      BudgetCategory(
        id: 'clothes',
        ledgerId: ledgerId,
        name: '衣物',
        colorKey: CapsuleColorKey.rose,
        iconKey: 'clothes',
        quota: const Money.fromMajor(250),
        sortOrder: 2,
        quickDispenseStep: const Money.fromMajor(50),
      ),
      BudgetCategory(
        id: 'daily',
        ledgerId: ledgerId,
        name: '日用',
        colorKey: CapsuleColorKey.sky,
        iconKey: 'daily',
        quota: const Money.fromMajor(220),
        sortOrder: 3,
        quickDispenseStep: const Money.fromMajor(20),
      ),
      BudgetCategory(
        id: 'snack',
        ledgerId: ledgerId,
        name: '零食',
        colorKey: CapsuleColorKey.lavender,
        iconKey: 'snack',
        quota: const Money.fromMajor(150),
        sortOrder: 4,
        quickDispenseStep: const Money.fromMajor(10),
      ),
      BudgetCategory(
        id: 'other',
        ledgerId: ledgerId,
        name: '其他',
        colorKey: CapsuleColorKey.sage,
        iconKey: 'other',
        quota: const Money.fromMajor(100),
        sortOrder: 5,
        quickDispenseStep: const Money.fromMajor(10),
      ),
    ];
  }

  /// Builds a clean monthly snapshot for [(year, month)] with the default
  /// ¥1,500 6-category budget and no pre-populated transactions or fixed bills.
  static MonthlyBudgetSnapshot buildDefaultMonthSnapshot({
    required int year,
    required int month,
  }) {
    final String ledgerId = YearMonth(year, month).ledgerId;
    return MonthlyBudgetSnapshot(
      ledgerId: ledgerId,
      year: year,
      month: month,
      categories: _standardCategories(ledgerId),
      fixedBills: const <FixedBill>[],
      transactions: const <LedgerTransaction>[],
    );
  }
}

/// Riverpod provider exposing [Stage1MachineController] and its [Stage1MachineState].
final NotifierProvider<Stage1MachineController, Stage1MachineState>
    stage1MachineControllerProvider =
    NotifierProvider<Stage1MachineController, Stage1MachineState>(
  Stage1MachineController.new,
);
