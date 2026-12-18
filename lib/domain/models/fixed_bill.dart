import 'package:capsule_ledger/core/money/money.dart';

/// A fixed monthly bill that reserves ("escrows") part of a category's budget
/// until the user confirms payment ("交了").
///
/// While [isPaid] is `false`, [amount] is deducted as unpaid escrow so the user
/// cannot accidentally spend reserved money. Once settled (`isPaid == true`),
/// the escrow lock is released and the actual payment is recorded as a
/// [LedgerTransaction], preventing double deduction.
class FixedBill {
  /// Creates a [FixedBill].
  const FixedBill({
    required this.id,
    required this.ledgerId,
    required this.categoryId,
    required this.title,
    required this.amount,
    this.dueDay,
    this.isPaid = false,
    this.paidAt,
    this.linkedTransactionId,
    this.autoRenew = true,
  });

  /// Deserializes a [FixedBill] from a JSON map.
  factory FixedBill.fromJson(Map<String, Object?> json) {
    final Object? rawDueDay = json['dueDay'];
    final Object? rawPaidAt = json['paidAt'];
    final Object? rawLinkedTx = json['linkedTransactionId'];
    final Object? rawIsPaid = json['isPaid'];
    final Object? rawAutoRenew = json['autoRenew'];

    return FixedBill(
      id: _readString(json, 'id'),
      ledgerId: _readString(json, 'ledgerId'),
      categoryId: _readString(json, 'categoryId'),
      title: _readString(json, 'title'),
      amount: Money.fromMinor(_readInt(json, 'amountMinor')),
      dueDay: rawDueDay is num ? rawDueDay.toInt() : null,
      isPaid: rawIsPaid is bool && rawIsPaid,
      paidAt: rawPaidAt is String ? DateTime.tryParse(rawPaidAt) : null,
      linkedTransactionId: rawLinkedTx is String && rawLinkedTx.isNotEmpty
          ? rawLinkedTx
          : null,
      autoRenew: rawAutoRenew is bool ? rawAutoRenew : true,
    );
  }

  /// Unique identifier for this fixed bill record.
  final String id;

  /// Parent monthly ledger identifier (e.g. `'2026-12'`).
  final String ledgerId;

  /// Category tube this fixed bill belongs to (e.g. daily tube).
  final String categoryId;

  /// Display title shown on the frosted escrow block (e.g. `'话费宽带'`).
  final String title;

  /// Scheduled amount reserved in escrow before settlement.
  final Money amount;

  /// Optional day-of-month due date (`1..31`).
  final int? dueDay;

  /// Whether this bill has already been settled ("交了").
  final bool isPaid;

  /// Timestamp when the user confirmed settlement.
  final DateTime? paidAt;

  /// Optional transaction ID created upon settlement for traceability/rollback.
  final String? linkedTransactionId;

  /// Whether this fixed bill automatically carries over as an unpaid escrow
  /// item whenever a new current or future monthly ledger is created.
  final bool autoRenew;

  /// Serializes this [FixedBill] into a JSON-compatible map.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'ledgerId': ledgerId,
      'categoryId': categoryId,
      'title': title,
      'amountMinor': amount.minorUnits,
      'dueDay': dueDay,
      'isPaid': isPaid,
      'paidAt': paidAt?.toIso8601String(),
      'linkedTransactionId': linkedTransactionId,
      'autoRenew': autoRenew,
    };
  }

  /// Returns a copy with selectively updated fields.
  FixedBill copyWith({
    String? id,
    String? ledgerId,
    String? categoryId,
    String? title,
    Money? amount,
    int? dueDay,
    bool clearDueDay = false,
    bool? isPaid,
    DateTime? paidAt,
    bool clearPaidAt = false,
    String? linkedTransactionId,
    bool clearLinkedTransactionId = false,
    bool? autoRenew,
  }) {
    return FixedBill(
      id: id ?? this.id,
      ledgerId: ledgerId ?? this.ledgerId,
      categoryId: categoryId ?? this.categoryId,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      dueDay: clearDueDay ? null : (dueDay ?? this.dueDay),
      isPaid: isPaid ?? this.isPaid,
      paidAt: clearPaidAt ? null : (paidAt ?? this.paidAt),
      linkedTransactionId: clearLinkedTransactionId
          ? null
          : (linkedTransactionId ?? this.linkedTransactionId),
      autoRenew: autoRenew ?? this.autoRenew,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is FixedBill &&
            other.id == id &&
            other.ledgerId == ledgerId &&
            other.categoryId == categoryId &&
            other.title == title &&
            other.amount == amount &&
            other.dueDay == dueDay &&
            other.isPaid == isPaid &&
            other.paidAt == paidAt &&
            other.linkedTransactionId == linkedTransactionId &&
            other.autoRenew == autoRenew);
  }

  @override
  int get hashCode => Object.hash(
        id,
        ledgerId,
        categoryId,
        title,
        amount,
        dueDay,
        isPaid,
        paidAt,
        linkedTransactionId,
        autoRenew,
      );

  @override
  String toString() =>
      'FixedBill(id: $id, title: $title, amount: $amount, isPaid: $isPaid)';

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
