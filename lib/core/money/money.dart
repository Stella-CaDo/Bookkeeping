/// Immutable integer-based monetary value stored in minor units (分, 1 元 = 100 分).
///
/// Using integer minor units eliminates floating-point drift across budget
/// allocations, escrow reservations, daily allowance division, and ledger totals.
class Money implements Comparable<Money> {
  /// Creates a [Money] value from raw [minorUnits] (cents / 分).
  const Money(this.minorUnits);

  /// Alias constructor for clarity when constructing from minor units.
  const Money.fromMinor(this.minorUnits);

  /// Creates a [Money] value from whole major units (e.g. `Money.fromMajor(100)` = 100.00).
  const Money.fromMajor(int majorUnits) : minorUnits = majorUnits * 100;

  /// Parses a decimal string such as `'8,310'`, `'268.50'`, or `'-188'` without
  /// floating-point arithmetic.
  ///
  /// Throws a [FormatException] if [input] is malformed or has more than 2 decimal digits.
  factory Money.fromDecimalString(String input) {
    final String normalized = input.trim().replaceAll(',', '');
    if (normalized.isEmpty) {
      throw FormatException('Empty money string: "$input"');
    }

    final RegExp pattern = RegExp(r'^([+-])?(\d+)(?:\.(\d{1,2}))?$');
    final RegExpMatch? match = pattern.firstMatch(normalized);
    if (match == null) {
      throw FormatException('Invalid money format: "$input"');
    }

    final bool isNegative = match.group(1) == '-';
    final int major = int.parse(match.group(2)!);
    final String fracGroup = match.group(3) ?? '';
    final int minor = fracGroup.isEmpty
        ? 0
        : int.parse(fracGroup.padRight(2, '0'));

    final int totalMinor = major * 100 + minor;
    return Money(isNegative ? -totalMinor : totalMinor);
  }

  /// Zero amount constant.
  static const Money zero = Money(0);

  /// Minor units per major unit (100 分 = 1 元).
  static const int minorUnitsPerMajor = 100;

  /// Exact monetary amount in minor units (分).
  final int minorUnits;

  /// Whether this amount equals zero.
  bool get isZero => minorUnits == 0;

  /// Whether this amount is strictly greater than zero.
  bool get isPositive => minorUnits > 0;

  /// Whether this amount is strictly less than zero.
  bool get isNegative => minorUnits < 0;

  /// Whole major unit portion truncated toward zero (e.g. `-18850` -> `-188`).
  int get majorPart => minorUnits ~/ minorUnitsPerMajor;

  /// Absolute fractional minor units in `0..99`.
  int get fractionalPart => minorUnits.abs() % minorUnitsPerMajor;

  /// Whether this amount has a non-zero fractional part.
  bool get hasFraction => fractionalPart != 0;

  /// Returns the non-negative magnitude of this amount.
  Money abs() => Money(minorUnits.abs());

  Money operator +(Money other) => Money(minorUnits + other.minorUnits);

  Money operator -(Money other) => Money(minorUnits - other.minorUnits);

  Money operator -() => Money(-minorUnits);

  Money operator *(int factor) => Money(minorUnits * factor);

  bool operator <(Money other) => minorUnits < other.minorUnits;

  bool operator <=(Money other) => minorUnits <= other.minorUnits;

  bool operator >(Money other) => minorUnits > other.minorUnits;

  bool operator >=(Money other) => minorUnits >= other.minorUnits;

  @override
  int compareTo(Money other) => minorUnits.compareTo(other.minorUnits);

  /// Formats this amount for UI display.
  ///
  /// Examples (with default options):
  /// - `Money.fromMajor(8310).format()` -> `'8,310'`
  /// - `Money.fromMinor(26850).format()` -> `'268.50'`
  /// - `Money.fromMajor(-188).format()` -> `'-188'`
  /// - `Money.fromMinor(-50).format()` -> `'-0.50'`
  String format({
    bool withThousandsSeparator = true,
    bool forceDecimals = false,
    bool showPlusSign = false,
  }) {
    final bool negative = minorUnits < 0;
    final int absMinor = minorUnits.abs();
    final int whole = absMinor ~/ minorUnitsPerMajor;
    final int cents = absMinor % minorUnitsPerMajor;

    final String wholeStr = withThousandsSeparator
        ? _formatWithCommas(whole)
        : whole.toString();

    final String sign;
    if (negative) {
      sign = '-';
    } else if (showPlusSign && minorUnits > 0) {
      sign = '+';
    } else {
      sign = '';
    }

    if (forceDecimals || cents != 0) {
      final String centsStr = cents.toString().padLeft(2, '0');
      return '$sign$wholeStr.$centsStr';
    }
    return '$sign$wholeStr';
  }

  /// Formats this amount prefixed with a currency [symbol], placing any sign
  /// before the symbol (e.g. `'-¥188'`, `'¥8,310'`).
  String formatWithSymbol({
    String symbol = '¥',
    bool withThousandsSeparator = true,
    bool forceDecimals = false,
  }) {
    final String sign = minorUnits < 0 ? '-' : '';
    final String unsignedFormatted = abs().format(
      withThousandsSeparator: withThousandsSeparator,
      forceDecimals: forceDecimals,
    );
    return '$sign$symbol$unsignedFormatted';
  }

  static String _formatWithCommas(int nonNegativeWhole) {
    final String digits = nonNegativeWhole.toString();
    if (digits.length <= 3) {
      return digits;
    }

    final StringBuffer buffer = StringBuffer();
    final int firstGroupLength = digits.length % 3;
    int index = 0;

    if (firstGroupLength > 0) {
      buffer.write(digits.substring(0, firstGroupLength));
      index = firstGroupLength;
    }

    while (index < digits.length) {
      if (buffer.isNotEmpty) {
        buffer.write(',');
      }
      buffer.write(digits.substring(index, index + 3));
      index += 3;
    }
    return buffer.toString();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Money && other.minorUnits == minorUnits);

  @override
  int get hashCode => minorUnits.hashCode;

  @override
  String toString() => 'Money(${format()})';
}
