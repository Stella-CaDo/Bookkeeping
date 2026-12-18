import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';

/// Test-only sample snapshots used by physics & analytics unit tests to
/// exercise unpaid escrow, overspent tubes, and same-period MoM logic.
class SampleLedgerFixtures {
  const SampleLedgerFixtures._();

  static final DateTime referenceDate = DateTime(2026, 12, 12);

  static LedgerTransaction _tx(
    String ledgerId,
    String id,
    String categoryId,
    Money amount,
    DateTime at,
    String note, {
    String? linkedBillId,
  }) {
    return LedgerTransaction(
      id: id,
      ledgerId: ledgerId,
      categoryId: categoryId,
      amount: amount,
      occurredAt: at,
      note: note,
      source: linkedBillId == null
          ? LedgerTransactionSource.manualEntry
          : LedgerTransactionSource.fixedBillSettlement,
      linkedFixedBillId: linkedBillId,
    );
  }

  static MonthlyBudgetSnapshot buildNovemberSnapshot() {
    const String id = '2026-11';
    final MonthlyBudgetSnapshot base =
        Stage1MachineController.buildDefaultMonthSnapshot(year: 2026, month: 11);
    return base.copyWith(
      fixedBills: <FixedBill>[
        FixedBill(
          id: 'bill_2026_11_daily_net',
          ledgerId: id,
          categoryId: 'daily',
          title: '话费宽带',
          amount: const Money.fromMajor(59),
          dueDay: 15,
          isPaid: true,
          paidAt: DateTime(2026, 11, 15, 10),
          linkedTransactionId: 'tx_2026_11_daily_net',
        ),
        FixedBill(
          id: 'bill_2026_11_other_vip',
          ledgerId: id,
          categoryId: 'other',
          title: '云盘会员',
          amount: const Money.fromMajor(25),
          dueDay: 3,
          isPaid: true,
          paidAt: DateTime(2026, 11, 3, 9),
          linkedTransactionId: 'tx_2026_11_other_vip',
        ),
      ],
      transactions: <LedgerTransaction>[
        _tx(id, 'tx_2026_11_food_1', 'food', const Money.fromMinor(4250), DateTime(2026, 11, 2, 12, 20), '午餐'),
        _tx(id, 'tx_2026_11_other_vip', 'other', const Money.fromMajor(25), DateTime(2026, 11, 3, 9), '云盘会员', linkedBillId: 'bill_2026_11_other_vip'),
        _tx(id, 'tx_2026_11_snack_1', 'snack', const Money.fromMajor(34), DateTime(2026, 11, 4, 15, 30), '拿铁'),
        _tx(id, 'tx_2026_11_fruit_1', 'fruit', const Money.fromMinor(4850), DateTime(2026, 11, 5, 17, 40), '梨'),
        _tx(id, 'tx_2026_11_food_2', 'food', const Money.fromMajor(68), DateTime(2026, 11, 6, 19, 15), '拉面'),
        _tx(id, 'tx_2026_11_daily_1', 'daily', const Money.fromMajor(65), DateTime(2026, 11, 8, 15, 15), '洗发水'),
        _tx(id, 'tx_2026_11_food_3', 'food', const Money.fromMinor(8950), DateTime(2026, 11, 10, 12, 30), '沙拉'),
        _tx(id, 'tx_2026_11_clothes_1', 'clothes', const Money.fromMajor(219), DateTime(2026, 11, 11, 20, 30), '开衫'),
        _tx(id, 'tx_2026_11_snack_2', 'snack', const Money.fromMajor(42), DateTime(2026, 11, 13, 16, 10), '红薯'),
        _tx(id, 'tx_2026_11_food_4', 'food', const Money.fromMajor(116), DateTime(2026, 11, 14, 18, 45), '聚餐'),
        _tx(id, 'tx_2026_11_daily_net', 'daily', const Money.fromMajor(59), DateTime(2026, 11, 15, 10), '话费宽带', linkedBillId: 'bill_2026_11_daily_net'),
        _tx(id, 'tx_2026_11_fruit_2', 'fruit', const Money.fromMajor(54), DateTime(2026, 11, 16, 18, 20), '蓝莓'),
        _tx(id, 'tx_2026_11_other_1', 'other', const Money.fromMajor(60), DateTime(2026, 11, 19, 8, 30), '通勤'),
        _tx(id, 'tx_2026_11_food_5', 'food', const Money.fromMajor(94), DateTime(2026, 11, 21, 13), '早午餐'),
        _tx(id, 'tx_2026_11_daily_2', 'daily', const Money.fromMajor(54), DateTime(2026, 11, 22, 16, 40), '卷纸'),
        _tx(id, 'tx_2026_11_snack_3', 'snack', const Money.fromMajor(46), DateTime(2026, 11, 24, 15, 20), '坚果'),
        _tx(id, 'tx_2026_11_fruit_3', 'fruit', const Money.fromMajor(44), DateTime(2026, 11, 25, 17, 10), '橙子'),
        _tx(id, 'tx_2026_11_food_6', 'food', const Money.fromMajor(108), DateTime(2026, 11, 27, 19, 10), '外卖'),
      ],
    );
  }

  static MonthlyBudgetSnapshot buildDecemberSnapshot() {
    const String id = '2026-12';
    final MonthlyBudgetSnapshot base =
        Stage1MachineController.buildDefaultMonthSnapshot(year: 2026, month: 12);
    return base.copyWith(
      fixedBills: <FixedBill>[
        const FixedBill(
          id: 'bill_2026_12_daily_net',
          ledgerId: id,
          categoryId: 'daily',
          title: '话费宽带',
          amount: Money.fromMajor(59),
          dueDay: 15,
        ),
        FixedBill(
          id: 'bill_2026_12_other_vip',
          ledgerId: id,
          categoryId: 'other',
          title: '云盘会员',
          amount: const Money.fromMajor(25),
          dueDay: 3,
          isPaid: true,
          paidAt: DateTime(2026, 12, 3, 9),
          linkedTransactionId: 'tx_2026_12_other_vip',
        ),
      ],
      transactions: <LedgerTransaction>[
        _tx(id, 'tx_2026_12_food_1', 'food', const Money.fromMinor(4650), DateTime(2026, 12, 1, 12, 30), '牛肉拉面'),
        _tx(id, 'tx_2026_12_other_1', 'other', const Money.fromMajor(30), DateTime(2026, 12, 1, 8, 25), '公交充值'),
        _tx(id, 'tx_2026_12_other_vip', 'other', const Money.fromMajor(25), DateTime(2026, 12, 3, 9), '云盘会员', linkedBillId: 'bill_2026_12_other_vip'),
        _tx(id, 'tx_2026_12_daily_1', 'daily', const Money.fromMinor(2980), DateTime(2026, 12, 3, 19, 10), '牙刷'),
        _tx(id, 'tx_2026_12_food_2', 'food', const Money.fromMajor(64), DateTime(2026, 12, 5, 12, 15), '便当'),
        _tx(id, 'tx_2026_12_fruit_1', 'fruit', const Money.fromMajor(42), DateTime(2026, 12, 5, 18, 20), '车厘子'),
        _tx(id, 'tx_2026_12_clothes_1', 'clothes', const Money.fromMajor(278), DateTime(2026, 12, 7, 20, 40), '卫衣'),
        _tx(id, 'tx_2026_12_food_3', 'food', const Money.fromMajor(86), DateTime(2026, 12, 9, 19, 30), '烤肉'),
        _tx(id, 'tx_2026_12_snack_1', 'snack', const Money.fromMinor(2450), DateTime(2026, 12, 9, 21, 10), '薯片'),
        _tx(id, 'tx_2026_12_food_4', 'food', const Money.fromMinor(1850), DateTime(2026, 12, 11, 18, 25), '晚餐'),
        _tx(id, 'tx_2026_12_fruit_2', 'fruit', const Money.fromMinor(2880), DateTime(2026, 12, 11, 19, 15), '橘子'),
        _tx(id, 'tx_2026_12_daily_2', 'daily', const Money.fromMinor(3620), DateTime(2026, 12, 11, 20), '洗衣液'),
        _tx(id, 'tx_2026_12_food_5', 'food', const Money.fromMinor(850), DateTime(2026, 12, 12, 8, 15), '早餐'),
        _tx(id, 'tx_2026_12_food_6', 'food', const Money.fromMinor(2368), DateTime(2026, 12, 12, 12, 20), '午餐'),
        _tx(id, 'tx_2026_12_snack_2', 'snack', const Money.fromMajor(16), DateTime(2026, 12, 12, 15, 30), '奶茶'),
      ],
    );
  }

  static MonthlyBudgetSnapshot buildJanuarySnapshot() =>
      Stage1MachineController.buildDefaultMonthSnapshot(year: 2027, month: 1);
}
