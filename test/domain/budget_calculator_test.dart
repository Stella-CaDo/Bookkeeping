import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const BudgetCalculator calculator = BudgetCalculator();

  group('Money', () {
    test('formats whole, fractional, negative, and large amounts accurately', () {
      expect(const Money.fromMajor(8310).format(), '8,310');
      expect(const Money.fromMinor(26850).format(), '268.50');
      expect(const Money.fromMinor(26805).format(), '268.05');
      expect(const Money.fromMajor(-188).format(), '-188');
      expect(const Money.fromMinor(-50).format(), '-0.50');
      expect(Money.zero.format(), '0');
      expect(const Money.fromMajor(1000000).format(), '1,000,000');
      expect(
        const Money.fromMajor(3528).format(withThousandsSeparator: false),
        '3528',
      );
      expect(
        const Money.fromMajor(8310).format(forceDecimals: true),
        '8,310.00',
      );
      expect(
        const Money.fromMajor(100).format(showPlusSign: true),
        '+100',
      );
      expect(const Money.fromMajor(8310).formatWithSymbol(), '¥8,310');
      expect(const Money.fromMajor(-188).formatWithSymbol(), '-¥188');
    });

    test('supports exact integer arithmetic and negation', () {
      const Money a = Money.fromMinor(1860);
      const Money b = Money.fromMinor(140);
      expect(a + b, const Money.fromMajor(20));
      expect(a - b, const Money.fromMinor(1720));
      expect(-a, const Money.fromMinor(-1860));
      expect((-a).abs(), a);
      expect(const Money.fromMinor(250) * 4, const Money.fromMajor(10));
      expect(a > b, isTrue);
      expect(b < a, isTrue);
    });

    test('parses decimal strings without floating-point drift', () {
      expect(Money.fromDecimalString('8,310'), const Money.fromMajor(8310));
      expect(Money.fromDecimalString('268.5'), const Money.fromMinor(26850));
      expect(Money.fromDecimalString('268.50'), const Money.fromMinor(26850));
      expect(Money.fromDecimalString('18.6'), const Money.fromMinor(1860));
      expect(Money.fromDecimalString('-188'), const Money.fromMajor(-188));
      expect(Money.fromDecimalString('-0.05'), const Money.fromMinor(-5));
      expect(
        () => Money.fromDecimalString('12.345'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => Money.fromDecimalString(''),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('BudgetCalculator.calculateCategoryBalance', () {
    const String ledgerId = '2026-12';
    final DateTime txTime = DateTime(2026, 12, 10, 12);

    test('calculates normal remaining balance without fixed bills', () {
      const BudgetCategory food = BudgetCategory(
        id: 'cat_food',
        ledgerId: ledgerId,
        name: '吃饭',
        colorKey: CapsuleColorKey.peach,
        quota: Money.fromMajor(4500),
        sortOrder: 1,
      );

      final CategoryBalance balance = calculator.calculateCategoryBalance(
        category: food,
        fixedBills: const <FixedBill>[],
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 'tx_1',
            ledgerId: ledgerId,
            categoryId: 'cat_food',
            amount: const Money.fromMinor(26850),
            occurredAt: txTime,
            note: '和朋友吃火锅',
          ),
          LedgerTransaction(
            id: 'tx_2',
            ledgerId: ledgerId,
            categoryId: 'cat_food',
            amount: const Money.fromMinor(70350),
            occurredAt: txTime,
          ),
          // Transaction from another category must be ignored.
          LedgerTransaction(
            id: 'tx_other',
            ledgerId: ledgerId,
            categoryId: 'cat_fun',
            amount: const Money.fromMajor(500),
            occurredAt: txTime,
          ),
        ],
      );

      expect(balance.quota, const Money.fromMajor(4500));
      expect(balance.unpaidEscrow, Money.zero);
      expect(balance.spent, const Money.fromMajor(972));
      expect(balance.remaining, const Money.fromMajor(3528));
      expect(balance.isOverspent, isFalse);
      expect(balance.overspendAmount, Money.zero);
      expect(balance.hasUnpaidEscrow, isFalse);
    });

    test('deducts unpaid fixed bill escrow before settlement', () {
      const BudgetCategory rent = BudgetCategory(
        id: 'cat_rent',
        ledgerId: ledgerId,
        name: '房租',
        colorKey: CapsuleColorKey.mint,
        quota: Money.fromMajor(5500),
        sortOrder: 0,
      );
      const FixedBill unpaidRent = FixedBill(
        id: 'bill_rent',
        ledgerId: ledgerId,
        categoryId: 'cat_rent',
        title: '房租',
        amount: Money.fromMajor(5400),
        dueDay: 25,
      );

      final CategoryBalance balance = calculator.calculateCategoryBalance(
        category: rent,
        fixedBills: const <FixedBill>[unpaidRent],
        transactions: const <LedgerTransaction>[],
      );

      expect(balance.unpaidEscrow, const Money.fromMajor(5400));
      expect(balance.spent, Money.zero);
      expect(balance.remaining, const Money.fromMajor(100));
      expect(balance.hasUnpaidEscrow, isTrue);
      expect(balance.isOverspent, isFalse);
    });

    test('does not double-deduct when fixed bill is marked paid and settled', () {
      const BudgetCategory rent = BudgetCategory(
        id: 'cat_rent',
        ledgerId: ledgerId,
        name: '房租',
        colorKey: CapsuleColorKey.mint,
        quota: Money.fromMajor(5500),
        sortOrder: 0,
      );
      final FixedBill paidRent = FixedBill(
        id: 'bill_rent',
        ledgerId: ledgerId,
        categoryId: 'cat_rent',
        title: '房租',
        amount: const Money.fromMajor(5400),
        dueDay: 25,
        isPaid: true,
        paidAt: DateTime(2026, 12, 15, 9),
        linkedTransactionId: 'tx_rent_settled',
      );
      final LedgerTransaction settlementTx = LedgerTransaction(
        id: 'tx_rent_settled',
        ledgerId: ledgerId,
        categoryId: 'cat_rent',
        amount: const Money.fromMajor(5400),
        occurredAt: DateTime(2026, 12, 15, 9),
        note: '房租核销',
        source: LedgerTransactionSource.fixedBillSettlement,
        linkedFixedBillId: 'bill_rent',
      );

      final CategoryBalance afterSettlement =
          calculator.calculateCategoryBalance(
        category: rent,
        fixedBills: <FixedBill>[paidRent],
        transactions: <LedgerTransaction>[settlementTx],
      );

      expect(afterSettlement.unpaidEscrow, Money.zero);
      expect(afterSettlement.spent, const Money.fromMajor(5400));
      expect(afterSettlement.remaining, const Money.fromMajor(100));
      expect(afterSettlement.hasUnpaidEscrow, isFalse);
      expect(afterSettlement.isOverspent, isFalse);
    });

    test('computes overspend flag and positive overspendAmount when negative', () {
      const BudgetCategory clothes = BudgetCategory(
        id: 'cat_clothes',
        ledgerId: ledgerId,
        name: '衣服',
        colorKey: CapsuleColorKey.rose,
        quota: Money.fromMajor(2000),
        sortOrder: 4,
      );

      final CategoryBalance balance = calculator.calculateCategoryBalance(
        category: clothes,
        fixedBills: const <FixedBill>[],
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 'tx_clothes_1',
            ledgerId: ledgerId,
            categoryId: 'cat_clothes',
            amount: const Money.fromMajor(2188),
            occurredAt: txTime,
          ),
        ],
      );

      expect(balance.remaining, const Money.fromMajor(-188));
      expect(balance.isOverspent, isTrue);
      expect(balance.overspendAmount, const Money.fromMajor(188));
    });

    test('supports negative refund transactions restoring category balance', () {
      const BudgetCategory clothes = BudgetCategory(
        id: 'cat_clothes',
        ledgerId: ledgerId,
        name: '衣服',
        colorKey: CapsuleColorKey.rose,
        quota: Money.fromMajor(2000),
        sortOrder: 4,
      );

      final CategoryBalance balance = calculator.calculateCategoryBalance(
        category: clothes,
        fixedBills: const <FixedBill>[],
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 'tx_buy',
            ledgerId: ledgerId,
            categoryId: 'cat_clothes',
            amount: const Money.fromMajor(2188),
            occurredAt: txTime,
          ),
          LedgerTransaction(
            id: 'tx_refund',
            ledgerId: ledgerId,
            categoryId: 'cat_clothes',
            amount: const Money.fromMajor(-300),
            occurredAt: txTime,
            note: '退货退款',
          ),
        ],
      );

      expect(balance.spent, const Money.fromMajor(1888));
      expect(balance.remaining, const Money.fromMajor(112));
      expect(balance.isOverspent, isFalse);
    });
  });

  group('BudgetCalculator.calculateMonthlySummary', () {
    MonthlyBudgetSnapshot buildBaselineSnapshot() {
      const String ledgerId = '2026-12';
      final DateTime txTime = DateTime(2026, 12, 10, 18);
      return MonthlyBudgetSnapshot(
        ledgerId: ledgerId,
        year: 2026,
        month: 12,
        categories: const <BudgetCategory>[
          BudgetCategory(
            id: 'cat_rent',
            ledgerId: ledgerId,
            name: '房租',
            colorKey: CapsuleColorKey.mint,
            quota: Money.fromMajor(5500),
            sortOrder: 0,
          ),
          BudgetCategory(
            id: 'cat_food',
            ledgerId: ledgerId,
            name: '吃饭',
            colorKey: CapsuleColorKey.peach,
            quota: Money.fromMajor(4500),
            sortOrder: 1,
          ),
          BudgetCategory(
            id: 'cat_travel',
            ledgerId: ledgerId,
            name: '旅行',
            colorKey: CapsuleColorKey.sky,
            quota: Money.fromMajor(4000),
            sortOrder: 2,
          ),
          BudgetCategory(
            id: 'cat_utilities',
            ledgerId: ledgerId,
            name: '水电',
            colorKey: CapsuleColorKey.sage,
            quota: Money.fromMajor(1000),
            sortOrder: 3,
          ),
          BudgetCategory(
            id: 'cat_clothes',
            ledgerId: ledgerId,
            name: '衣服',
            colorKey: CapsuleColorKey.rose,
            quota: Money.fromMajor(2000),
            sortOrder: 4,
          ),
          BudgetCategory(
            id: 'cat_fun',
            ledgerId: ledgerId,
            name: '玩',
            colorKey: CapsuleColorKey.lavender,
            quota: Money.fromMajor(3000),
            sortOrder: 5,
          ),
        ],
        fixedBills: const <FixedBill>[
          FixedBill(
            id: 'bill_rent',
            ledgerId: ledgerId,
            categoryId: 'cat_rent',
            title: '房租',
            amount: Money.fromMajor(5400),
            dueDay: 25,
          ),
        ],
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 't1',
            ledgerId: ledgerId,
            categoryId: 'cat_food',
            amount: const Money.fromMajor(972),
            occurredAt: txTime,
          ),
          LedgerTransaction(
            id: 't2',
            ledgerId: ledgerId,
            categoryId: 'cat_travel',
            amount: const Money.fromMajor(840),
            occurredAt: txTime,
          ),
          LedgerTransaction(
            id: 't3',
            ledgerId: ledgerId,
            categoryId: 'cat_utilities',
            amount: const Money.fromMajor(552),
            occurredAt: txTime,
          ),
          LedgerTransaction(
            id: 't4',
            ledgerId: ledgerId,
            categoryId: 'cat_clothes',
            amount: const Money.fromMajor(2188),
            occurredAt: txTime,
          ),
          LedgerTransaction(
            id: 't5',
            ledgerId: ledgerId,
            categoryId: 'cat_fun',
            amount: const Money.fromMajor(1738),
            occurredAt: txTime,
          ),
        ],
      );
    }

    test('computes baseline spendableTotal (8,310) and dailyAllowance (554)', () {
      final MonthlyBudgetSnapshot snapshot = buildBaselineSnapshot();
      // Dec 17..Dec 31 inclusive = 15 remaining days.
      final MonthlySummary summary = calculator.calculateMonthlySummary(
        snapshot: snapshot,
        referenceDate: DateTime(2026, 12, 17),
      );

      expect(summary.totalBudget, const Money.fromMajor(20000));
      expect(summary.unpaidEscrowTotal, const Money.fromMajor(5400));
      expect(summary.totalSpent, const Money.fromMajor(6290));
      expect(summary.spendableTotal, const Money.fromMajor(8310));
      expect(summary.remainingDays, 15);
      expect(summary.dailyAllowance, const Money.fromMajor(554));
      expect(summary.isCurrentMonth, isTrue);
      expect(summary.isPastMonth, isFalse);
      expect(summary.isOverspent, isFalse);
      expect(summary.categoryBalances.length, 6);
    });

    test('preserves spendableTotal when fixed bill is settled', () {
      final MonthlyBudgetSnapshot base = buildBaselineSnapshot();
      final DateTime settleTime = DateTime(2026, 12, 17, 10);
      final MonthlyBudgetSnapshot afterSettle = base.copyWith(
        fixedBills: <FixedBill>[
          base.fixedBills.first.copyWith(
            isPaid: true,
            paidAt: settleTime,
            linkedTransactionId: 'tx_rent_paid',
          ),
        ],
        transactions: <LedgerTransaction>[
          ...base.transactions,
          LedgerTransaction(
            id: 'tx_rent_paid',
            ledgerId: base.ledgerId,
            categoryId: 'cat_rent',
            amount: const Money.fromMajor(5400),
            occurredAt: settleTime,
            source: LedgerTransactionSource.fixedBillSettlement,
            linkedFixedBillId: 'bill_rent',
          ),
        ],
      );

      final MonthlySummary summary = calculator.calculateMonthlySummary(
        snapshot: afterSettle,
        referenceDate: DateTime(2026, 12, 17),
      );

      expect(summary.unpaidEscrowTotal, Money.zero);
      expect(summary.totalSpent, const Money.fromMajor(11690));
      expect(summary.spendableTotal, const Money.fromMajor(8310));
      expect(summary.dailyAllowance, const Money.fromMajor(554));
    });

    test('handles past month, future month, and floor daily division', () {
      final MonthlyBudgetSnapshot snapshot = MonthlyBudgetSnapshot(
        ledgerId: '2026-12',
        year: 2026,
        month: 12,
        categories: const <BudgetCategory>[
          BudgetCategory(
            id: 'c1',
            ledgerId: '2026-12',
            name: '吃饭',
            colorKey: CapsuleColorKey.peach,
            quota: Money.fromMajor(1000),
            sortOrder: 0,
          ),
        ],
        fixedBills: const <FixedBill>[],
        transactions: const <LedgerTransaction>[],
      );

      // Dec 29..31 = 3 remaining days -> 1000 / 3 = 333.33 (floor in minor units)
      final MonthlySummary current = calculator.calculateMonthlySummary(
        snapshot: snapshot,
        referenceDate: DateTime(2026, 12, 29),
      );
      expect(current.remainingDays, 3);
      expect(current.dailyAllowance, const Money.fromMinor(33333));

      // Viewing December 2026 from January 2027 (past month)
      final MonthlySummary past = calculator.calculateMonthlySummary(
        snapshot: snapshot,
        referenceDate: DateTime(2027, 1, 5),
      );
      expect(past.isPastMonth, isTrue);
      expect(past.isCurrentMonth, isFalse);
      expect(past.remainingDays, 0);
      expect(past.dailyAllowance, Money.zero);

      // Viewing December 2026 from November 2026 (future month)
      final MonthlySummary future = calculator.calculateMonthlySummary(
        snapshot: snapshot,
        referenceDate: DateTime(2026, 11, 20),
      );
      expect(future.isPastMonth, isFalse);
      expect(future.isCurrentMonth, isFalse);
      expect(future.remainingDays, 31);
      expect(future.dailyAllowance, const Money.fromMinor(3225));
    });

    test('returns zero dailyAllowance when monthly total is overspent', () {
      final MonthlyBudgetSnapshot overspentMonth = MonthlyBudgetSnapshot(
        ledgerId: '2026-12',
        year: 2026,
        month: 12,
        categories: const <BudgetCategory>[
          BudgetCategory(
            id: 'c1',
            ledgerId: '2026-12',
            name: '衣服',
            colorKey: CapsuleColorKey.rose,
            quota: Money.fromMajor(1000),
            sortOrder: 0,
          ),
        ],
        fixedBills: const <FixedBill>[],
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 't1',
            ledgerId: '2026-12',
            categoryId: 'c1',
            amount: const Money.fromMajor(1250),
            occurredAt: DateTime(2026, 12, 10),
          ),
        ],
      );

      final MonthlySummary summary = calculator.calculateMonthlySummary(
        snapshot: overspentMonth,
        referenceDate: DateTime(2026, 12, 17),
      );

      expect(summary.spendableTotal, const Money.fromMajor(-250));
      expect(summary.isOverspent, isTrue);
      expect(summary.overspendAmount, const Money.fromMajor(250));
      expect(summary.dailyAllowance, Money.zero);
    });
  });

  group('BudgetCalculator.calculateCapsuleMetrics', () {
    test('normalizes small budget (448) to 16 full capsules', () {
      final CapsuleMetrics full = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(448),
        remaining: const Money.fromMajor(448),
      );
      expect(full.maxVisualCapsules, 16);
      expect(full.unitPerCapsuleMinor, 2800); // 28.00 元/颗
      expect(full.visibleCapsuleCount, 16);
      expect(full.fractionalProgress, 0.0);
      expect(full.fillRatio, 1.0);
      expect(full.recommendedQuickStep, const Money.fromMajor(20));

      final CapsuleMetrics half = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(448),
        remaining: const Money.fromMajor(224),
      );
      expect(half.visibleCapsuleCount, 8);
      expect(half.fractionalProgress, 0.0);
      expect(half.fillRatio, 0.5);

      final CapsuleMetrics eightAndHalf = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(448),
        remaining: const Money.fromMajor(238),
      );
      expect(eightAndHalf.visibleCapsuleCount, 8);
      expect(eightAndHalf.fractionalProgress, closeTo(0.5, 1e-9));
    });

    test('normalizes large budget (5,500) to 16 full capsules and preserves 1 capsule for small remaining', () {
      final CapsuleMetrics fullRent = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(5500),
        remaining: const Money.fromMajor(5500),
      );
      expect(fullRent.maxVisualCapsules, 16);
      expect(fullRent.unitPerCapsuleMinor, 34375); // 343.75 元/颗
      expect(fullRent.visibleCapsuleCount, 16);
      expect(fullRent.fractionalProgress, 0.0);
      expect(fullRent.recommendedQuickStep, const Money.fromMajor(200));

      // Rent baseline: 5,500 quota, 5,400 unpaid escrow, 100 remaining
      final CapsuleMetrics rentWithEscrow = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(5500),
        remaining: const Money.fromMajor(100),
        unpaidEscrow: const Money.fromMajor(5400),
      );
      expect(rentWithEscrow.unitPerCapsuleMinor, 34375);
      // 100 / 5500 * 16 = 0.2909... -> keeps 1 visible capsule while remaining > 0
      expect(rentWithEscrow.visibleCapsuleCount, 1);
      expect(rentWithEscrow.fractionalProgress, closeTo(1600 / 5500, 1e-9));
      expect(rentWithEscrow.escrowVisualSlots, 16);
    });

    test('computes utilities baseline (448 remaining of 1,000 quota)', () {
      final CapsuleMetrics utilities = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(1000),
        remaining: const Money.fromMajor(448),
      );
      expect(utilities.unitPerCapsuleMinor, 6250); // 62.50 元/颗
      expect(utilities.visibleCapsuleCount, 7);
      expect(utilities.fractionalProgress, closeTo(0.168, 1e-9));
      expect(utilities.recommendedQuickStep, const Money.fromMajor(50));
    });

    test('handles zero quota, overspent negative balance, and refund overflow', () {
      final CapsuleMetrics zeroQuota = calculator.calculateCapsuleMetrics(
        quota: Money.zero,
        remaining: Money.zero,
      );
      expect(zeroQuota.unitPerCapsuleMinor, 0);
      expect(zeroQuota.visibleCapsuleCount, 0);
      expect(zeroQuota.fractionalProgress, 0.0);

      final CapsuleMetrics overspent = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(2000),
        remaining: const Money.fromMajor(-188),
      );
      expect(overspent.unitPerCapsuleMinor, 12500);
      expect(overspent.visibleCapsuleCount, 0);
      expect(overspent.fractionalProgress, 0.0);
      expect(overspent.fillRatio, 0.0);

      final CapsuleMetrics overflow = calculator.calculateCapsuleMetrics(
        quota: const Money.fromMajor(1000),
        remaining: const Money.fromMajor(1250),
      );
      expect(overflow.visibleCapsuleCount, 16);
      expect(overflow.fractionalProgress, 0.0);
      expect(overflow.fillRatio, 1.0);
    });

    test('caps active rigid-body drop count when unsealing large fixed bills', () {
      final int capped = calculator.calculateEscrowDropCapsuleCount(
        billAmount: const Money.fromMajor(54000),
        unitPerCapsuleMinor: 10000,
      );
      expect(capped, 16);

      final int small = calculator.calculateEscrowDropCapsuleCount(
        billAmount: const Money.fromMajor(120),
        unitPerCapsuleMinor: 6250,
      );
      expect(small, 2);
    });
  });
}
