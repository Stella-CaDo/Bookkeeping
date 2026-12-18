import 'package:capsule_ledger/core/money/money.dart';

/// How a [LedgerTransaction] was created.
enum LedgerTransactionSource {
  /// Quick entry committed from the rotary knob and catch tray.
  knobDispense,

  /// Exact amount entry via the slide-up "记一笔" drawer.
  manualEntry,

  /// Automatic settlement generated when unsealing a fixed bill ("交了").
  fixedBillSettlement;

  /// Parses a serialized enum name into [LedgerTransactionSource], falling back
  /// to [LedgerTransactionSource.manualEntry] when unrecognized.
  static LedgerTransactionSource fromName(String value) {
    for (final LedgerTransactionSource item in LedgerTransactionSource.values) {
      if (item.name == value) {
        return item;
      }
    }
    return LedgerTransactionSource.manualEntry;
  }
}

/// An immutable expense (or refund) record belonging to a monthly ledger category.
///
/// Positive [amount] values represent spending that reduces remaining budget;
/// negative [amount] values represent refunds/adjustments that restore budget.
class LedgerTransaction {
  /// Creates a [LedgerTransaction].
  const LedgerTransaction({
    required this.id,
    required this.ledgerId,
    required this.categoryId,
    required this.amount,
    required this.occurredAt,
    this.note = '',
    this.source = LedgerTransactionSource.manualEntry,
    this.linkedFixedBillId,
    this.currencyCode = 'CNY',
    this.originalAmount,
  });

  /// Deserializes a [LedgerTransaction] from a JSON map.
  factory LedgerTransaction.fromJson(Map<String, Object?> json) {
    final Object? rawOccurredAt = json['occurredAt'];
    if (rawOccurredAt is! String) {
      throw const FormatException('Missing or invalid "occurredAt" timestamp.');
    }
    final DateTime? parsedDate = DateTime.tryParse(rawOccurredAt);
    if (parsedDate == null) {
      throw FormatException('Unparseable "occurredAt": $rawOccurredAt');
    }

    final Object? rawNote = json['note'];
    final Object? rawSource = json['source'];
    final Object? rawLinkedBill = json['linkedFixedBillId'];
    final Object? rawCurrency = json['currencyCode'];
    final Object? rawOriginalMinor = json['originalAmountMinor'];

    return LedgerTransaction(
      id: _readString(json, 'id'),
      ledgerId: _readString(json, 'ledgerId'),
      categoryId: _readString(json, 'categoryId'),
      amount: Money.fromMinor(_readInt(json, 'amountMinor')),
      occurredAt: parsedDate,
      note: rawNote is String ? rawNote : '',
      source: rawSource is String
          ? LedgerTransactionSource.fromName(rawSource)
          : LedgerTransactionSource.manualEntry,
      linkedFixedBillId:
          rawLinkedBill is String && rawLinkedBill.isNotEmpty
              ? rawLinkedBill
              : null,
      currencyCode:
          rawCurrency is String && rawCurrency.isNotEmpty ? rawCurrency : 'CNY',
      originalAmount: rawOriginalMinor is num
          ? Money.fromMinor(rawOriginalMinor.toInt())
          : null,
    );
  }

  /// Unique identifier for this transaction.
  final String id;

  /// Parent monthly ledger identifier (e.g. `'2026-12'`).
  final String ledgerId;

  /// Target budget category identifier.
  final String categoryId;

  /// Ledger-base amount in minor units (positive = spend, negative = refund).
  final Money amount;

  /// Local or UTC timestamp when the expense occurred.
  final DateTime occurredAt;

  /// Optional user memo (e.g. `'和朋友吃火锅'`).
  final String note;

  /// Origin of this transaction entry.
  final LedgerTransactionSource source;

  /// Links back to [FixedBill.id] when [source] is [LedgerTransactionSource.fixedBillSettlement].
  final String? linkedFixedBillId;

  /// ISO-4217 currency code of the original user input (e.g. `'CNY'`, `'JPY'`).
  final String currencyCode;

  /// Optional original foreign-currency amount prior to conversion into base currency.
  final Money? originalAmount;

  /// Serializes this [LedgerTransaction] into a JSON-compatible map.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'ledgerId': ledgerId,
      'categoryId': categoryId,
      'amountMinor': amount.minorUnits,
      'occurredAt': occurredAt.toIso8601String(),
      'note': note,
      'source': source.name,
      'linkedFixedBillId': linkedFixedBillId,
      'currencyCode': currencyCode,
      'originalAmountMinor': originalAmount?.minorUnits,
    };
  }

  /// Returns a copy with selectively updated fields.
  LedgerTransaction copyWith({
    String? id,
    String? ledgerId,
    String? categoryId,
    Money? amount,
    DateTime? occurredAt,
    String? note,
    LedgerTransactionSource? source,
    String? linkedFixedBillId,
    bool clearLinkedFixedBillId = false,
    String? currencyCode,
    Money? originalAmount,
    bool clearOriginalAmount = false,
  }) {
    return LedgerTransaction(
      id: id ?? this.id,
      ledgerId: ledgerId ?? this.ledgerId,
      categoryId: categoryId ?? this.categoryId,
      amount: amount ?? this.amount,
      occurredAt: occurredAt ?? this.occurredAt,
      note: note ?? this.note,
      source: source ?? this.source,
      linkedFixedBillId: clearLinkedFixedBillId
          ? null
          : (linkedFixedBillId ?? this.linkedFixedBillId),
      currencyCode: currencyCode ?? this.currencyCode,
      originalAmount: clearOriginalAmount
          ? null
          : (originalAmount ?? this.originalAmount),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is LedgerTransaction &&
            other.id == id &&
            other.ledgerId == ledgerId &&
            other.categoryId == categoryId &&
            other.amount == amount &&
            other.occurredAt == occurredAt &&
            other.note == note &&
            other.source == source &&
            other.linkedFixedBillId == linkedFixedBillId &&
            other.currencyCode == currencyCode &&
            other.originalAmount == originalAmount);
  }

  @override
  int get hashCode => Object.hash(
        id,
        ledgerId,
        categoryId,
        amount,
        occurredAt,
        note,
        source,
        linkedFixedBillId,
        currencyCode,
        originalAmount,
      );

  @override
  String toString() =>
      'LedgerTransaction(id: $id, categoryId: $categoryId, amount: $amount, source: ${source.name})';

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
}
