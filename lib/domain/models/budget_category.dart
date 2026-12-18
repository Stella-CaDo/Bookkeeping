import 'package:capsule_ledger/core/money/money.dart';

/// Semantic capsule color keys aligned with `theme_manifest.json` (`palette.capsuleColors`
/// and `layers.capsuleSprites`).
enum CapsuleColorKey {
  mint,
  peach,
  sky,
  sage,
  rose,
  lavender;

  /// Parses a theme manifest key string into a [CapsuleColorKey].
  ///
  /// Falls back to [CapsuleColorKey.mint] only when [allowFallback] is true;
  /// otherwise throws an [ArgumentError].
  static CapsuleColorKey fromKey(
    String value, {
    bool allowFallback = false,
  }) {
    for (final CapsuleColorKey item in CapsuleColorKey.values) {
      if (item.name == value) {
        return item;
      }
    }
    if (allowFallback) {
      return CapsuleColorKey.mint;
    }
    throw ArgumentError.value(value, 'value', 'Unknown CapsuleColorKey');
  }
}

/// A budget category represented by one transparent acrylic tube on the capsule machine.
class BudgetCategory {
  /// Creates a [BudgetCategory].
  const BudgetCategory({
    required this.id,
    required this.ledgerId,
    required this.name,
    required this.colorKey,
    required this.quota,
    required this.sortOrder,
    this.iconKey = 'category',
    this.quickDispenseStep,
  });

  /// Deserializes a [BudgetCategory] from a JSON map.
  factory BudgetCategory.fromJson(Map<String, Object?> json) {
    final Object? rawStep = json['quickDispenseStepMinor'];
    return BudgetCategory(
      id: _readString(json, 'id'),
      ledgerId: _readString(json, 'ledgerId'),
      name: _readString(json, 'name'),
      colorKey: CapsuleColorKey.fromKey(
        _readString(json, 'colorKey', fallback: CapsuleColorKey.mint.name),
        allowFallback: true,
      ),
      iconKey: _readString(json, 'iconKey', fallback: 'category'),
      quota: Money.fromMinor(_readInt(json, 'quotaMinor')),
      sortOrder: _readInt(json, 'sortOrder'),
      quickDispenseStep:
          rawStep is num ? Money.fromMinor(rawStep.toInt()) : null,
    );
  }

  /// Unique identifier of this category within the ledger.
  final String id;

  /// Parent monthly ledger identifier (e.g. `'2026-12'`).
  final String ledgerId;

  /// Short user-facing label shown below the rotary knob (e.g. `'吃饭'`, `'水果'`).
  final String name;

  /// Semantic jelly-capsule color token resolved by the active theme pack.
  final CapsuleColorKey colorKey;

  /// Semantic linear icon key (e.g. `'food'`, `'fruit'`, `'clothes'`, `'daily'`, `'snack'`, `'other'`).
  final String iconKey;

  /// Monthly budget quota allocated to this category.
  final Money quota;

  /// Horizontal ordering index in the tube rack (`0..N-1`).
  final int sortOrder;

  /// Optional override for a single rotary knob dispense step.
  ///
  /// When null, the calculator derives a clean step from [quota].
  final Money? quickDispenseStep;

  /// Returns 4 sensible quick-amount major-unit chips scaled to [quota] and
  /// category semantics for fast keypad entry.
  List<int> get smartQuickChips {
    final int majorQuota = quota.majorPart;
    if (iconKey == 'food' || id == 'food') {
      if (majorQuota >= 1200) {
        return const <int>[20, 50, 100, 200];
      }
      if (majorQuota >= 300) {
        return const <int>[10, 20, 30, 50];
      }
      return const <int>[5, 10, 20, 30];
    }

    if (iconKey == 'clothes' || id == 'clothes') {
      if (majorQuota >= 1000) {
        return const <int>[50, 100, 200, 500];
      }
      if (majorQuota >= 200) {
        return const <int>[30, 50, 100, 200];
      }
      return const <int>[20, 30, 50, 100];
    }

    if (majorQuota >= 2000) {
      return const <int>[50, 100, 200, 500];
    }
    if (majorQuota >= 800) {
      return const <int>[20, 50, 100, 200];
    }
    if (majorQuota >= 400) {
      return const <int>[10, 20, 30, 50];
    }
    if (majorQuota >= 200) {
      return const <int>[10, 20, 35, 60];
    }
    if (majorQuota >= 160) {
      return const <int>[10, 15, 25, 40];
    }
    if (majorQuota >= 120) {
      return const <int>[5, 10, 16, 25];
    }
    return const <int>[5, 10, 20, 50];
  }

  /// Serializes this [BudgetCategory] into a JSON-compatible map.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'ledgerId': ledgerId,
      'name': name,
      'colorKey': colorKey.name,
      'iconKey': iconKey,
      'quotaMinor': quota.minorUnits,
      'sortOrder': sortOrder,
      'quickDispenseStepMinor': quickDispenseStep?.minorUnits,
    };
  }

  /// Returns a copy with selectively updated fields.
  BudgetCategory copyWith({
    String? id,
    String? ledgerId,
    String? name,
    CapsuleColorKey? colorKey,
    String? iconKey,
    Money? quota,
    int? sortOrder,
    Money? quickDispenseStep,
    bool clearQuickDispenseStep = false,
  }) {
    return BudgetCategory(
      id: id ?? this.id,
      ledgerId: ledgerId ?? this.ledgerId,
      name: name ?? this.name,
      colorKey: colorKey ?? this.colorKey,
      iconKey: iconKey ?? this.iconKey,
      quota: quota ?? this.quota,
      sortOrder: sortOrder ?? this.sortOrder,
      quickDispenseStep: clearQuickDispenseStep
          ? null
          : (quickDispenseStep ?? this.quickDispenseStep),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is BudgetCategory &&
            other.id == id &&
            other.ledgerId == ledgerId &&
            other.name == name &&
            other.colorKey == colorKey &&
            other.iconKey == iconKey &&
            other.quota == quota &&
            other.sortOrder == sortOrder &&
            other.quickDispenseStep == quickDispenseStep);
  }

  @override
  int get hashCode => Object.hash(
        id,
        ledgerId,
        name,
        colorKey,
        iconKey,
        quota,
        sortOrder,
        quickDispenseStep,
      );

  @override
  String toString() =>
      'BudgetCategory(id: $id, name: $name, icon: $iconKey, quota: $quota, color: ${colorKey.name})';

  static String _readString(
    Map<String, Object?> json,
    String key, {
    String? fallback,
  }) {
    final Object? value = json[key];
    if (value is String && value.isNotEmpty) {
      return value;
    }
    if (fallback != null) {
      return fallback;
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
