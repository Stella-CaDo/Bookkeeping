import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';

/// Complete immutable snapshot of a single monthly ledger, serving as the
/// pure input to [BudgetCalculator].
class MonthlyBudgetSnapshot {
  /// Creates a [MonthlyBudgetSnapshot].
  MonthlyBudgetSnapshot({
    required this.ledgerId,
    required this.year,
    required this.month,
    required List<BudgetCategory> categories,
    required List<FixedBill> fixedBills,
    required List<LedgerTransaction> transactions,
    this.currencyCode = 'CNY',
    this.currencySymbol = '¥',
  })  : assert(month >= 1 && month <= 12, 'month must be in 1..12'),
        categories = List<BudgetCategory>.unmodifiable(categories),
        fixedBills = List<FixedBill>.unmodifiable(fixedBills),
        transactions = List<LedgerTransaction>.unmodifiable(transactions);

  /// Deserializes a [MonthlyBudgetSnapshot] from a JSON map.
  factory MonthlyBudgetSnapshot.fromJson(Map<String, Object?> json) {
    final Object? rawCategories = json['categories'];
    final Object? rawBills = json['fixedBills'];
    final Object? rawTransactions = json['transactions'];
    final Object? rawCurrencyCode = json['currencyCode'];
    final Object? rawCurrencySymbol = json['currencySymbol'];

    final List<BudgetCategory> parsedCategories = <BudgetCategory>[
      if (rawCategories is List<Object?>)
        for (final Object? item in rawCategories)
          BudgetCategory.fromJson(_requireMap(item, 'categories[]')),
    ];

    final List<FixedBill> parsedBills = <FixedBill>[
      if (rawBills is List<Object?>)
        for (final Object? item in rawBills)
          FixedBill.fromJson(_requireMap(item, 'fixedBills[]')),
    ];

    final List<LedgerTransaction> parsedTransactions = <LedgerTransaction>[
      if (rawTransactions is List<Object?>)
        for (final Object? item in rawTransactions)
          LedgerTransaction.fromJson(_requireMap(item, 'transactions[]')),
    ];

    return MonthlyBudgetSnapshot(
      ledgerId: _readString(json, 'ledgerId'),
      year: _readInt(json, 'year'),
      month: _readInt(json, 'month'),
      categories: parsedCategories,
      fixedBills: parsedBills,
      transactions: parsedTransactions,
      currencyCode: rawCurrencyCode is String && rawCurrencyCode.isNotEmpty
          ? rawCurrencyCode
          : 'CNY',
      currencySymbol:
          rawCurrencySymbol is String && rawCurrencySymbol.isNotEmpty
              ? rawCurrencySymbol
              : '¥',
    );
  }

  /// Ledger identifier in `YYYY-MM` format (e.g. `'2026-12'`).
  final String ledgerId;

  /// Calendar year of this monthly ledger.
  final int year;

  /// Calendar month (`1..12`) of this monthly ledger.
  final int month;

  /// Ordered categories displayed as acrylic tubes.
  final List<BudgetCategory> categories;

  /// All fixed bills (both unpaid escrow and settled) for this month.
  final List<FixedBill> fixedBills;

  /// All posted transactions for this month.
  final List<LedgerTransaction> transactions;

  /// Base currency ISO-4217 code (defaults to `'CNY'`).
  final String currencyCode;

  /// Base currency display symbol (defaults to `'¥'`).
  final String currencySymbol;

  /// Number of calendar days in `[year]-[month]`.
  int get daysInMonth => DateTime(year, month + 1, 0).day;

  /// Sum of monthly budget quotas across all categories.
  Money get totalBudget => categories.fold<Money>(
        Money.zero,
        (Money sum, BudgetCategory category) => sum + category.quota,
      );

  /// Serializes this [MonthlyBudgetSnapshot] into a JSON-compatible map.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'ledgerId': ledgerId,
      'year': year,
      'month': month,
      'currencyCode': currencyCode,
      'currencySymbol': currencySymbol,
      'categories': categories
          .map((BudgetCategory category) => category.toJson())
          .toList(growable: false),
      'fixedBills': fixedBills
          .map((FixedBill bill) => bill.toJson())
          .toList(growable: false),
      'transactions': transactions
          .map((LedgerTransaction tx) => tx.toJson())
          .toList(growable: false),
    };
  }

  /// Returns fixed bills belonging to [categoryId].
  List<FixedBill> billsForCategory(String categoryId) {
    return fixedBills
        .where((FixedBill bill) => bill.categoryId == categoryId)
        .toList(growable: false);
  }

  /// Returns transactions belonging to [categoryId].
  List<LedgerTransaction> transactionsForCategory(String categoryId) {
    return transactions
        .where((LedgerTransaction tx) => tx.categoryId == categoryId)
        .toList(growable: false);
  }

  /// Returns a copy with selectively replaced lists or metadata.
  MonthlyBudgetSnapshot copyWith({
    String? ledgerId,
    int? year,
    int? month,
    List<BudgetCategory>? categories,
    List<FixedBill>? fixedBills,
    List<LedgerTransaction>? transactions,
    String? currencyCode,
    String? currencySymbol,
  }) {
    return MonthlyBudgetSnapshot(
      ledgerId: ledgerId ?? this.ledgerId,
      year: year ?? this.year,
      month: month ?? this.month,
      categories: categories ?? this.categories,
      fixedBills: fixedBills ?? this.fixedBills,
      transactions: transactions ?? this.transactions,
      currencyCode: currencyCode ?? this.currencyCode,
      currencySymbol: currencySymbol ?? this.currencySymbol,
    );
  }

  static String _readString(Map<String, Object?> json, String key) {
    final Object? value = json[key];
    if (value is String && value.isNotEmpty) {
      return value;
    }
    throw FormatException('Missing or invalid string field "$key".');
  }

  static int _readInt(Map<String, Object?> json, String key) {
    final Object? value = json[key];
    if (value is num) {
      return value.toInt();
    }
    throw FormatException('Missing or invalid int field "$key".');
  }

  static Map<String, Object?> _requireMap(Object? raw, String fieldName) {
    if (raw is! Map<Object?, Object?>) {
      throw FormatException('Expected JSON object for "$fieldName".');
    }
    final Map<String, Object?> result = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in raw.entries) {
      final Object? key = entry.key;
      if (key is! String) {
        throw FormatException('Expected string key in "$fieldName".');
      }
      result[key] = entry.value;
    }
    return result;
  }
}
