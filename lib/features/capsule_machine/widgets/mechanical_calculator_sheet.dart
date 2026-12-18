import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/sculptural_calculator_motion.dart';
import 'package:capsule_ledger/shared/widgets/capsule_date_picker.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/gooey_selection_track.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Confirmed result returned by [showMechanicalCalculatorSheet].
class ExactEntryResult {
  /// Creates an [ExactEntryResult].
  const ExactEntryResult({
    required this.categoryId,
    required this.amount,
    required this.occurredAt,
    required this.note,
  });

  /// Selected budget category identifier.
  final String categoryId;

  /// Confirmed exact monetary amount (strictly positive).
  final Money amount;

  /// Selected transaction date and time.
  final DateTime occurredAt;

  /// Optional trimmed user memo.
  final String note;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ExactEntryResult &&
            other.categoryId == categoryId &&
            other.amount == amount &&
            other.occurredAt == occurredAt &&
            other.note == note);
  }

  @override
  int get hashCode => Object.hash(categoryId, amount, occurredAt, note);

  @override
  String toString() =>
      'ExactEntryResult(categoryId: $categoryId, amount: $amount, '
      'occurredAt: $occurredAt, note: $note)';
}

/// Presents the Braun-inspired tactile mechanical calculator bottom-sheet drawer
/// for exact-amount expense entry.
///
/// Returns an [ExactEntryResult] when confirmed, or `null` if dismissed.
Future<ExactEntryResult?> showMechanicalCalculatorSheet(
  BuildContext context, {
  required ThemeManifest manifest,
  required List<BudgetCategory> categories,
  required String initialCategoryId,
  required DateTime referenceDate,
  Money? initialAmount,
  DateTime? initialDate,
  String initialNote = '',
  String confirmLabel = '记下',
}) {
  return showCapsuleModalBottomSheet<ExactEntryResult>(
    context: context,
    constraints: const BoxConstraints(maxWidth: 440),
    builder: (BuildContext sheetContext) {
      return MechanicalCalculatorSheet(
        manifest: manifest,
        categories: categories,
        initialCategoryId: initialCategoryId,
        referenceDate: referenceDate,
        initialAmount: initialAmount,
        initialDate: initialDate,
        initialNote: initialNote,
        confirmLabel: confirmLabel,
      );
    },
  );
}

/// Tactile Braun-inspired mechanical calculator sheet widget.
class MechanicalCalculatorSheet extends StatefulWidget {
  /// Creates a [MechanicalCalculatorSheet].
  const MechanicalCalculatorSheet({
    required this.manifest,
    required this.categories,
    required this.initialCategoryId,
    required this.referenceDate,
    super.key,
    this.initialAmount,
    this.initialDate,
    this.initialNote = '',
    this.confirmLabel = '记下',
  });

  /// Active theme pack manifest governing light/dark hardware finishes.
  final ThemeManifest manifest;

  /// Available budget categories shown in the inline category switcher.
  final List<BudgetCategory> categories;

  /// Initially selected category ID.
  final String initialCategoryId;

  /// Reference date anchoring relative labels (`今天`, `昨天`, `前天`).
  final DateTime referenceDate;

  /// Optional initial amount pre-populated in the LCD readout.
  final Money? initialAmount;

  /// Optional initial occurred date (defaults to [referenceDate]).
  final DateTime? initialDate;

  /// Optional initial memo text.
  final String initialNote;

  /// Confirm CTA button label when ready to submit (defaults to `'记下'`).
  final String confirmLabel;

  @override
  State<MechanicalCalculatorSheet> createState() =>
      _MechanicalCalculatorSheetState();
}

class _MechanicalCalculatorSheetState extends State<MechanicalCalculatorSheet> {
  static const int _maxAmountMinor = 99999999; // ¥999,999.99
  static const int _maxIntegerDigits = 6;

  late String _selectedCategoryId;
  late DateTime _selectedDate;
  late final TextEditingController _noteController;
  late final FocusNode _noteFocusNode;

  String _leftRaw = '';
  String? _operator; // '+' or '-'
  String _rightRaw = '';

  bool _showCategoryStrip = false;
  bool _showDateStrip = false;
  bool _showNoteEditor = false;
  bool _lastChangeWasEval = false;
  String? _feedbackMessage;
  Timer? _feedbackTimer;

  CapsuleSoundEngine? _resolveSoundEngine() {
    try {
      return ProviderScope.containerOf(context, listen: false)
          .read(capsuleSoundEngineProvider);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = _resolveInitialCategoryId();
    _selectedDate = widget.initialDate ??
        DateTime(
          widget.referenceDate.year,
          widget.referenceDate.month,
          widget.referenceDate.day,
          12,
        );
    _noteController = TextEditingController(text: widget.initialNote.trim());
    _noteFocusNode = FocusNode();

    final Money? initial = widget.initialAmount;
    if (initial != null && initial.isPositive) {
      final int clampedMinor = initial.minorUnits.clamp(0, _maxAmountMinor);
      _leftRaw = _minorToEditableString(clampedMinor);
    }
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _noteController.dispose();
    _noteFocusNode.dispose();
    super.dispose();
  }

  String _resolveInitialCategoryId() {
    for (final BudgetCategory cat in widget.categories) {
      if (cat.id == widget.initialCategoryId) {
        return cat.id;
      }
    }
    if (widget.categories.isNotEmpty) {
      return widget.categories.first.id;
    }
    return widget.initialCategoryId;
  }

  BudgetCategory? get _selectedCategory {
    for (final BudgetCategory cat in widget.categories) {
      if (cat.id == _selectedCategoryId) {
        return cat;
      }
    }
    return widget.categories.isNotEmpty ? widget.categories.first : null;
  }

  bool get _hasPendingEvaluation => _operator != null && _rightRaw.isNotEmpty;

  int get _effectiveMinorUnits {
    final int leftMinor = _parseRawToMinor(_leftRaw);
    if (_operator == null || _rightRaw.isEmpty) {
      return leftMinor;
    }
    final int rightMinor = _parseRawToMinor(_rightRaw);
    return _operator == '+' ? leftMinor + rightMinor : leftMinor - rightMinor;
  }

  bool get _canConfirm {
    if (_hasPendingEvaluation) {
      return true;
    }
    final int minor = _parseRawToMinor(_leftRaw);
    return minor > 0 && minor <= _maxAmountMinor;
  }

  void _showFeedback(String message) {
    _feedbackTimer?.cancel();
    setState(() {
      _feedbackMessage = message;
    });
    _feedbackTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted && _feedbackMessage == message) {
        setState(() {
          _feedbackMessage = null;
        });
      }
    });
  }

  void _clearFeedback() {
    if (_feedbackMessage != null) {
      _feedbackTimer?.cancel();
      _feedbackMessage = null;
    }
  }

  int _parseRawToMinor(String raw) {
    if (raw.isEmpty || raw == '-' || raw == '.') {
      return 0;
    }
    final bool negative = raw.startsWith('-');
    final String unsigned = negative ? raw.substring(1) : raw;
    if (unsigned.isEmpty) {
      return 0;
    }
    final List<String> parts = unsigned.split('.');
    final int major = parts[0].isEmpty ? 0 : (int.tryParse(parts[0]) ?? 0);
    int minor = 0;
    if (parts.length > 1 && parts[1].isNotEmpty) {
      final String frac = parts[1].length >= 2
          ? parts[1].substring(0, 2)
          : parts[1].padRight(2, '0');
      minor = int.tryParse(frac) ?? 0;
    }
    final int total = major * 100 + minor;
    return negative ? -total : total;
  }

  String _minorToEditableString(int minorUnits) {
    if (minorUnits == 0) {
      return '';
    }
    final bool negative = minorUnits < 0;
    final int absMinor = minorUnits.abs();
    final int whole = absMinor ~/ 100;
    final int cents = absMinor % 100;
    final String sign = negative ? '-' : '';
    if (cents == 0) {
      return '$sign$whole';
    }
    if (cents % 10 == 0) {
      return '$sign$whole.${cents ~/ 10}';
    }
    return '$sign$whole.${cents.toString().padLeft(2, '0')}';
  }

  String _formatUnsignedWithCommas(String unsignedRaw) {
    if (unsignedRaw.isEmpty) {
      return '0';
    }
    final int dotIndex = unsignedRaw.indexOf('.');
    final String wholeRaw =
        dotIndex >= 0 ? unsignedRaw.substring(0, dotIndex) : unsignedRaw;
    final String fracSuffix =
        dotIndex >= 0 ? unsignedRaw.substring(dotIndex) : '';
    final String normalizedWhole = wholeRaw.isEmpty ? '0' : wholeRaw;

    if (normalizedWhole.length <= 3) {
      return '$normalizedWhole$fracSuffix';
    }
    final StringBuffer buffer = StringBuffer();
    final int firstGroup = normalizedWhole.length % 3;
    int idx = 0;
    if (firstGroup > 0) {
      buffer.write(normalizedWhole.substring(0, firstGroup));
      idx = firstGroup;
    }
    while (idx < normalizedWhole.length) {
      if (buffer.isNotEmpty) {
        buffer.write(',');
      }
      buffer.write(normalizedWhole.substring(idx, idx + 3));
      idx += 3;
    }
    buffer.write(fracSuffix);
    return buffer.toString();
  }

  String _formatMainReadout() {
    if (_hasPendingEvaluation) {
      final int previewMinor = _effectiveMinorUnits;
      final bool isNeg = previewMinor < 0;
      final String formatted = Money.fromMinor(previewMinor.abs()).format();
      return isNeg ? '-¥ $formatted' : '¥ $formatted';
    }

    if (_leftRaw.isEmpty) {
      return '¥ 0';
    }
    final bool isNeg = _leftRaw.startsWith('-');
    final String unsigned = isNeg ? _leftRaw.substring(1) : _leftRaw;
    final String formatted = _formatUnsignedWithCommas(unsigned);
    return isNeg ? '-¥ $formatted' : '¥ $formatted';
  }

  String? _buildExpressionLine() {
    if (_operator == null) {
      return null;
    }
    final String leftDisplay = _leftRaw.isEmpty ? '0' : _leftRaw;
    if (_rightRaw.isEmpty) {
      return '$leftDisplay $_operator';
    }
    return '$leftDisplay $_operator $_rightRaw';
  }

  String _appendDigitToOperand(String current, String token) {
    // Starting a new digit after a negative result resets cleanly to positive.
    final String value = current.startsWith('-') ? '' : current;

    if (token == '.') {
      if (value.contains('.')) {
        return value;
      }
      if (value.isEmpty) {
        return '0.';
      }
      return '$value.';
    }

    if (token == '00') {
      if (value.isEmpty || value == '0') {
        return '0';
      }
      final int dotIndex = value.indexOf('.');
      if (dotIndex >= 0) {
        final int fracLen = value.length - dotIndex - 1;
        if (fracLen >= 2) {
          return value;
        }
        if (fracLen == 1) {
          return '${value}0';
        }
        return '${value}00';
      }
      if (value.length + 2 <= _maxIntegerDigits) {
        return '${value}00';
      }
      if (value.length + 1 <= _maxIntegerDigits) {
        return '${value}0';
      }
      _showFeedback('单笔上限 ¥999,999.99');
      return value;
    }

    // Single digit '0'..'9'.
    final int dotIndex = value.indexOf('.');
    if (dotIndex >= 0) {
      final int fracLen = value.length - dotIndex - 1;
      if (fracLen >= 2) {
        return value;
      }
      return '$value$token';
    }

    if (value == '0') {
      return token == '0' ? '0' : token;
    }
    if (value.length >= _maxIntegerDigits) {
      _showFeedback('单笔上限 ¥999,999.99');
      return value;
    }
    return '$value$token';
  }

  void _handleDigitPress(String token) {
    unawaited(HapticFeedback.selectionClick());
    _resolveSoundEngine()?.playCalcDigit(keyToken: token);
    setState(() {
      _clearFeedback();
      _lastChangeWasEval = false;
      if (_operator == null) {
        _leftRaw = _appendDigitToOperand(_leftRaw, token);
      } else {
        _rightRaw = _appendDigitToOperand(_rightRaw, token);
      }
    });
  }

  void _handleOperatorPress(String op) {
    unawaited(HapticFeedback.selectionClick());
    _resolveSoundEngine()?.playCalcOperator();
    setState(() {
      _clearFeedback();
      _lastChangeWasEval = false;
      if (_leftRaw.isEmpty) {
        _leftRaw = '0';
      }
      if (_operator != null && _rightRaw.isNotEmpty) {
        final bool evaluated = _evaluatePendingExpression();
        if (!evaluated) {
          return;
        }
        _lastChangeWasEval = true;
        if (_leftRaw.isEmpty) {
          _leftRaw = '0';
        }
      }
      _operator = op;
      _rightRaw = '';
    });
  }

  void _handleBackspace() {
    unawaited(HapticFeedback.selectionClick());
    _resolveSoundEngine()?.playCalcOperator();
    setState(() {
      _clearFeedback();
      _lastChangeWasEval = false;
      if (_rightRaw.isNotEmpty) {
        _rightRaw = _rightRaw.substring(0, _rightRaw.length - 1);
      } else if (_operator != null) {
        _operator = null;
      } else if (_leftRaw.isNotEmpty) {
        _leftRaw = _leftRaw.substring(0, _leftRaw.length - 1);
        if (_leftRaw == '-') {
          _leftRaw = '';
        }
      }
    });
  }

  void _handleClearAll() {
    unawaited(HapticFeedback.mediumImpact());
    _resolveSoundEngine()?.playCalcOperator();
    setState(() {
      _clearFeedback();
      _lastChangeWasEval = false;
      _leftRaw = '';
      _operator = null;
      _rightRaw = '';
    });
  }

  void _handleQuickChipTap(int majorAmount) {
    unawaited(HapticFeedback.selectionClick());
    _resolveSoundEngine()?.playCalcOperator();
    setState(() {
      _clearFeedback();
      _lastChangeWasEval = true;
      if (_operator == null) {
        _leftRaw = majorAmount.toString();
      } else {
        _rightRaw = majorAmount.toString();
      }
    });
  }

  bool _evaluatePendingExpression() {
    if (_operator == null || _rightRaw.isEmpty) {
      return true;
    }
    final int resultMinor = _effectiveMinorUnits;
    if (resultMinor > _maxAmountMinor) {
      _leftRaw = _minorToEditableString(_maxAmountMinor);
      _operator = null;
      _rightRaw = '';
      _showFeedback('已限制为上限 ¥999,999.99');
      return false;
    }
    if (resultMinor < -_maxAmountMinor) {
      _leftRaw = _minorToEditableString(-_maxAmountMinor);
      _operator = null;
      _rightRaw = '';
      _showFeedback('金额需大于 ¥0');
      return false;
    }
    _leftRaw = _minorToEditableString(resultMinor);
    _operator = null;
    _rightRaw = '';
    if (resultMinor <= 0) {
      _showFeedback('金额需大于 ¥0');
    }
    return true;
  }

  void _handleConfirmOrEquals() {
    if (_hasPendingEvaluation) {
      unawaited(HapticFeedback.selectionClick());
      _resolveSoundEngine()?.playCalcConfirm();
      setState(() {
        _lastChangeWasEval = true;
        _evaluatePendingExpression();
      });
      return;
    }

    final int minor = _parseRawToMinor(_leftRaw);
    if (minor <= 0) {
      unawaited(HapticFeedback.lightImpact());
      _showFeedback('请输入大于 ¥0 的金额');
      return;
    }
    if (minor > _maxAmountMinor) {
      unawaited(HapticFeedback.lightImpact());
      _showFeedback('单笔上限 ¥999,999.99');
      return;
    }

    unawaited(HapticFeedback.mediumImpact());
    _resolveSoundEngine()?.playCalcConfirm();
    Navigator.of(context).pop(
      ExactEntryResult(
        categoryId: _selectedCategoryId,
        amount: Money.fromMinor(minor),
        occurredAt: _selectedDate,
        note: _noteController.text.trim(),
      ),
    );
  }

  String _formatDateLabel(DateTime date) {
    final DateTime refDay = DateTime(
      widget.referenceDate.year,
      widget.referenceDate.month,
      widget.referenceDate.day,
    );
    final DateTime targetDay = DateTime(date.year, date.month, date.day);
    final int diffDays = refDay.difference(targetDay).inDays;

    if (diffDays == 0) {
      return '今天';
    }
    if (diffDays == 1) {
      return '昨天';
    }
    if (diffDays == 2) {
      return '前天';
    }
    if (date.year == widget.referenceDate.year) {
      return '${date.month}月${date.day}日';
    }
    return '${date.year}年${date.month}月${date.day}日';
  }

  void _selectRelativeDay(int daysAgo) {
    unawaited(HapticFeedback.selectionClick());
    final DateTime base = DateTime(
      widget.referenceDate.year,
      widget.referenceDate.month,
      widget.referenceDate.day,
    ).subtract(Duration(days: daysAgo));
    setState(() {
      _selectedDate = DateTime(
        base.year,
        base.month,
        base.day,
        _selectedDate.hour,
        _selectedDate.minute,
      );
      _showDateStrip = false;
    });
  }

  Future<void> _openCalendarPicker() async {
    unawaited(HapticFeedback.selectionClick());
    final DateTime firstDate = DateTime(widget.referenceDate.year - 2);
    final DateTime lastDate = DateTime(widget.referenceDate.year + 2, 12, 31);
    DateTime clampedInitial = _selectedDate;
    if (clampedInitial.isBefore(firstDate)) {
      clampedInitial = firstDate;
    } else if (clampedInitial.isAfter(lastDate)) {
      clampedInitial = lastDate;
    }

    final DateTime? picked = await showCapsuleDatePicker(
      context,
      manifest: widget.manifest,
      initialDate: clampedInitial,
      firstDate: firstDate,
      lastDate: lastDate,
      referenceDate: widget.referenceDate,
      accentColor: _richAccentForCategory(
        _selectedCategory,
        widget.manifest.palette,
      ),
    );
    if (!mounted || picked == null) {
      return;
    }
    setState(() {
      _selectedDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _selectedDate.hour,
        _selectedDate.minute,
      );
      _showDateStrip = false;
    });
  }

  List<String> _noteSuggestionsForCategory(BudgetCategory? category) {
    final String key = category?.iconKey ?? '';
    return switch (key) {
      'food' => const <String>['早餐', '午餐', '晚餐', '外卖', '食堂'],
      'fruit' => const <String>['苹果', '橘子', '葡萄', '水果拼盘', '超市'],
      'clothes' => const <String>['上衣', '裤子', '鞋袜', '配饰', '网购'],
      'daily' => const <String>['日用品', '抽纸', '话费', '洗衣液', '交通'],
      'snack' => const <String>['奶茶', '咖啡', '零食', '甜品', '夜宵'],
      _ => const <String>['早餐', '午餐', '外卖', '奶茶', '日用品'],
    };
  }

  Color _richAccentForCategory(BudgetCategory? category, ThemePalette palette) {
    if (category == null) {
      return palette.accentBlue;
    }
    final Color raw = palette.capsuleColorFor(category.colorKey);
    final HSLColor hsl = HSLColor.fromColor(raw);
    return hsl
        .withSaturation((hsl.saturation + 0.16).clamp(0.48, 0.78))
        .withLightness(widget.manifest.isDark ? 0.44 : 0.40)
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = widget.manifest;
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final BudgetCategory? selectedCategory = _selectedCategory;
    final List<int> quickChips =
        selectedCategory?.smartQuickChips ?? const <int>[10, 20, 30, 50];
    final Color categoryRichAccent =
        _richAccentForCategory(selectedCategory, palette);

    final Size screenSize = MediaQuery.sizeOf(context);
    final double keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bool isCompactHeight = screenSize.height < 710;
    final double keyHeight = isCompactHeight ? 44.0 : 49.0;

    final String? expressionLine = _buildExpressionLine();
    final String mainReadout = _formatMainReadout();
    final bool isResultNegative = _hasPendingEvaluation
        ? _effectiveMinorUnits < 0
        : _leftRaw.startsWith('-');

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenSize.height * 0.92),
        child: Container(
          decoration: palette.isSpecial
              ? finishModalSheetDecoration(palette, isDark: isDark)
              : BoxDecoration(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isDark
                        ? <Color>[
                            palette.surface,
                            palette.housingPrimary,
                            palette.background,
                          ]
                        : <Color>[
                            palette.background,
                            palette.surfaceElevated,
                            palette.housingPrimary,
                          ],
                  ),
                  border: Border(
                    top: BorderSide(
                      color: isDark
                          ? palette.housingMetallic.withValues(alpha: 0.72)
                          : palette.surface.withValues(alpha: 0.94),
                      width: 1.1,
                    ),
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.65 : 0.22),
                      blurRadius: 30,
                      offset: const Offset(0, -8),
                    ),
                  ],
                ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                14,
                8,
                14,
                isCompactHeight ? 10 : 14,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  FinishSheetTopAccent(palette: palette, isDark: isDark),
                  if (palette.isSpecial) const SizedBox(height: 6),
                  // Top matte industrial drag handle.
                  Center(
                    child: Container(
                      width: 38,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: palette.housingMetallic.withValues(
                          alpha: isDark ? 0.75 : 0.92,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  SizedBox(height: isCompactHeight ? 8 : 10),
                  // Top bar: clickable category selector pill + close button.
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _CategorySelectorPill(
                            manifest: manifest,
                            category: selectedCategory,
                            expanded: _showCategoryStrip,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() {
                                _showCategoryStrip = !_showCategoryStrip;
                                if (_showCategoryStrip) {
                                  _showDateStrip = false;
                                }
                              });
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _SheetCloseButton(
                        manifest: manifest,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  // Expandable inline category strip.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: _showCategoryStrip
                        ? Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: _InlineCategoryStrip(
                              manifest: manifest,
                              categories: widget.categories,
                              selectedCategoryId: _selectedCategoryId,
                              onSelect: (String id) {
                                unawaited(HapticFeedback.selectionClick());
                                setState(() {
                                  _selectedCategoryId = id;
                                  _showCategoryStrip = false;
                                });
                              },
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  SizedBox(height: isCompactHeight ? 8 : 10),
                  // Sculptural extruded large-numeral display window.
                  SculpturalNumeralDisplay(
                    key: const ValueKey<String>('calc_display'),
                    manifest: manifest,
                    expressionLine: expressionLine,
                    mainReadout: mainReadout,
                    feedbackMessage: _feedbackMessage,
                    isNegative: isResultNegative,
                    isEvaluationResult: _lastChangeWasEval,
                    activeOperator: _operator,
                    categoryAccent: categoryRichAccent,
                    compact: isCompactHeight,
                  ),
                  SizedBox(height: isCompactHeight ? 8 : 10),
                  // 4 smart category-aware quick-amount chips.
                  Row(
                    children: List<Widget>.generate(
                      quickChips.length,
                      (int index) {
                        final int chipAmount = quickChips[index];
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: index == 0 ? 0 : 6,
                            ),
                            child: _QuickAmountChip(
                              key: ValueKey<String>('calc_chip_$chipAmount'),
                              manifest: manifest,
                              amount: chipAmount,
                              accentColor: selectedCategory != null
                                  ? palette.capsuleColorFor(
                                      selectedCategory.colorKey,
                                    )
                                  : palette.accentBlue,
                              onTap: () => _handleQuickChipTap(chipAmount),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SizedBox(height: isCompactHeight ? 8 : 10),
                  // Recessed keypad chassis housing the 4×4 sculpted mechanical keycaps.
                  _MechanicalKeypadBezel(
                    manifest: manifest,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _buildKeyRow(
                          height: keyHeight,
                          children: <Widget>[
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_1'),
                              manifest: manifest,
                              label: '1',
                              onTap: () => _handleDigitPress('1'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_2'),
                              manifest: manifest,
                              label: '2',
                              onTap: () => _handleDigitPress('2'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_3'),
                              manifest: manifest,
                              label: '3',
                              onTap: () => _handleDigitPress('3'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_backspace'),
                              manifest: manifest,
                              label: '删除',
                              icon: Icons.backspace_outlined,
                              variant: _KeycapVariant.utility,
                              onTap: _handleBackspace,
                              onLongPress: _handleClearAll,
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        _buildKeyRow(
                          height: keyHeight,
                          children: <Widget>[
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_4'),
                              manifest: manifest,
                              label: '4',
                              onTap: () => _handleDigitPress('4'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_5'),
                              manifest: manifest,
                              label: '5',
                              onTap: () => _handleDigitPress('5'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_6'),
                              manifest: manifest,
                              label: '6',
                              onTap: () => _handleDigitPress('6'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_plus'),
                              manifest: manifest,
                              label: '+',
                              variant: _KeycapVariant.operator,
                              active: _operator == '+',
                              accentColor: categoryRichAccent,
                              onTap: () => _handleOperatorPress('+'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        _buildKeyRow(
                          height: keyHeight,
                          children: <Widget>[
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_7'),
                              manifest: manifest,
                              label: '7',
                              onTap: () => _handleDigitPress('7'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_8'),
                              manifest: manifest,
                              label: '8',
                              onTap: () => _handleDigitPress('8'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_9'),
                              manifest: manifest,
                              label: '9',
                              onTap: () => _handleDigitPress('9'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_minus'),
                              manifest: manifest,
                              label: '-',
                              variant: _KeycapVariant.operator,
                              active: _operator == '-',
                              accentColor: categoryRichAccent,
                              onTap: () => _handleOperatorPress('-'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        _buildKeyRow(
                          height: keyHeight,
                          children: <Widget>[
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_dot'),
                              manifest: manifest,
                              label: '.',
                              onTap: () => _handleDigitPress('.'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_0'),
                              manifest: manifest,
                              label: '0',
                              onTap: () => _handleDigitPress('0'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_00'),
                              manifest: manifest,
                              label: '00',
                              onTap: () => _handleDigitPress('00'),
                            ),
                            _MechanicalKeycap(
                              key: const ValueKey<String>('calc_key_confirm'),
                              manifest: manifest,
                              label: _hasPendingEvaluation
                                  ? '='
                                  : widget.confirmLabel,
                              variant: _hasPendingEvaluation
                                  ? _KeycapVariant.equals
                                  : _KeycapVariant.confirm,
                              active: _canConfirm,
                              accentColor: categoryRichAccent,
                              onTap: _handleConfirmOrEquals,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Optional inline date choice strip.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: _showDateStrip
                        ? Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _InlineDateChoiceStrip(
                              manifest: manifest,
                              selectedDate: _selectedDate,
                              referenceDate: widget.referenceDate,
                              onSelectRelativeDay: _selectRelativeDay,
                              onPickCustomDate: _openCalendarPicker,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  // Optional inline note editor with category suggestions.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: _showNoteEditor
                        ? Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _InlineNoteEditor(
                              manifest: manifest,
                              controller: _noteController,
                              focusNode: _noteFocusNode,
                              suggestions:
                                  _noteSuggestionsForCategory(selectedCategory),
                              onChanged: () => setState(() {}),
                              onDone: () {
                                _noteFocusNode.unfocus();
                                setState(() {
                                  _showNoteEditor = false;
                                });
                              },
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  SizedBox(height: isCompactHeight ? 8 : 10),
                  // Bottom metadata bar: Date pill · Note pill.
                  Row(
                    children: <Widget>[
                      _MetadataPillButton(
                        key: const ValueKey<String>('calc_date_button'),
                        manifest: manifest,
                        icon: Icons.calendar_today_rounded,
                        label: _formatDateLabel(_selectedDate),
                        active: _showDateStrip,
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          setState(() {
                            _showDateStrip = !_showDateStrip;
                            if (_showDateStrip) {
                              _showCategoryStrip = false;
                              _showNoteEditor = false;
                              _noteFocusNode.unfocus();
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetadataPillButton(
                          key: const ValueKey<String>('calc_note_button'),
                          manifest: manifest,
                          icon: Icons.edit_note_rounded,
                          label: _noteController.text.trim().isEmpty
                              ? '添加备注'
                              : _noteController.text.trim(),
                          isPlaceholder: _noteController.text.trim().isEmpty,
                          active: _showNoteEditor,
                          expandText: true,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _showNoteEditor = !_showNoteEditor;
                              if (_showNoteEditor) {
                                _showDateStrip = false;
                                _showCategoryStrip = false;
                              }
                            });
                            if (_showNoteEditor) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) {
                                  _noteFocusNode.requestFocus();
                                }
                              });
                            } else {
                              _noteFocusNode.unfocus();
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeyRow({
    required double height,
    required List<Widget> children,
  }) {
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List<Widget>.generate(
          children.length,
          (int index) {
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: index == 0 ? 0 : 7),
                child: children[index],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CategorySelectorPill extends StatelessWidget {
  const _CategorySelectorPill({
    required this.manifest,
    required this.category,
    required this.expanded,
    required this.onTap,
  });

  final ThemeManifest manifest;
  final BudgetCategory? category;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color tint = category != null
        ? palette.capsuleColorFor(category!.colorKey)
        : palette.accentBlue;

    return GestureDetector(
      key: const ValueKey<String>('calc_category_selector'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: isDark
              ? (expanded
                  ? Color.lerp(
                      palette.surfaceElevated,
                      palette.housingMetallic,
                      0.24,
                    )!
                  : palette.surfaceElevated)
              : (expanded ? palette.surface : palette.surfaceElevated),
          border: Border.all(
            color: expanded
                ? tint.withValues(alpha: isDark ? 0.70 : 0.65)
                : palette.housingMetallic.withValues(
                    alpha: isDark ? 0.62 : 0.88,
                  ),
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (category != null)
              CategoryBadge.fromCategory(
                manifest: manifest,
                category: category!,
                size: 28,
                highlighted: true,
              ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                category?.name ?? '选择分类',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 3),
            AnimatedRotation(
              turns: expanded ? 0.5 : 0.0,
              duration: const Duration(milliseconds: 180),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineCategoryStrip extends StatelessWidget {
  const _InlineCategoryStrip({
    required this.manifest,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelect,
  });

  final ThemeManifest manifest;
  final List<BudgetCategory> categories;
  final String selectedCategoryId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? palette.background : palette.housingPrimary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: palette.housingMetallic.withValues(
            alpha: isDark ? 0.52 : 0.85,
          ),
        ),
      ),
      child: Wrap(
        spacing: 7,
        runSpacing: 7,
        children: categories.map((BudgetCategory cat) {
          final bool isSelected = cat.id == selectedCategoryId;
          final Color tint = palette.capsuleColorFor(cat.colorKey);
          return GestureDetector(
            key: ValueKey<String>('calc_cat_${cat.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelect(cat.id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: isSelected
                    ? tint.withValues(alpha: isDark ? 0.24 : 0.22)
                    : (isDark ? palette.surfaceElevated : palette.surface),
                border: Border.all(
                  color: isSelected
                      ? tint.withValues(alpha: isDark ? 0.85 : 0.80)
                      : palette.housingMetallic.withValues(
                          alpha: isDark ? 0.48 : 0.80,
                        ),
                  width: isSelected ? 1.3 : 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  CategoryBadge.fromCategory(
                    manifest: manifest,
                    category: cat,
                    size: 22,
                    highlighted: isSelected,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    cat.name,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: palette.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

class _QuickAmountChip extends StatefulWidget {
  const _QuickAmountChip({
    required this.manifest,
    required this.amount,
    required this.accentColor,
    required this.onTap,
    super.key,
  });

  final ThemeManifest manifest;
  final int amount;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  State<_QuickAmountChip> createState() => _QuickAmountChipState();
}

class _QuickAmountChipState extends State<_QuickAmountChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool isDark = widget.manifest.isDark;
    final ThemePalette palette = widget.manifest.palette;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 80),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? <Color>[
                      palette.surfaceElevated,
                      palette.surface,
                    ]
                  : <Color>[
                      palette.surface,
                      palette.surfaceElevated,
                    ],
            ),
            border: Border.all(
              color: widget.accentColor.withValues(
                alpha: isDark ? 0.34 : 0.45,
              ),
            ),
            boxShadow: _pressed
                ? null
                : <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.32 : 0.06,
                      ),
                      blurRadius: 4,
                      offset: const Offset(0, 1.5),
                    ),
                  ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.accentColor,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '¥${widget.amount}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MechanicalKeypadBezel extends StatelessWidget {
  const _MechanicalKeypadBezel({
    required this.manifest,
    required this.child,
  });

  final ThemeManifest manifest;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: isDark
            ? palette.background
            : Color.lerp(
                palette.housingPrimary,
                palette.housingMetallic,
                0.55,
              )!,
        border: Border.all(
          color: isDark
              ? Colors.black.withValues(alpha: 0.72)
              : palette.housingMetallic,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: isDark
                ? palette.housingMetallic.withValues(alpha: 0.16)
                : palette.surface.withValues(alpha: 0.82),
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }
}

enum _KeycapVariant {
  digit,
  utility,
  operator,
  equals,
  confirm,
}

class _MechanicalKeycap extends StatefulWidget {
  const _MechanicalKeycap({
    required this.manifest,
    required this.label,
    required this.onTap,
    super.key,
    this.icon,
    this.variant = _KeycapVariant.digit,
    this.active = false,
    this.accentColor,
    this.onLongPress,
  });

  final ThemeManifest manifest;
  final String label;
  final IconData? icon;
  final _KeycapVariant variant;
  final bool active;
  final Color? accentColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_MechanicalKeycap> createState() => _MechanicalKeycapState();
}

class _MechanicalKeycapState extends State<_MechanicalKeycap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bumpController;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _bumpController = AnimationController(
      vsync: this,
      duration: Duration(
        milliseconds: (SculpturalCalcMotion.keyPressSettleSec * 1000).round(),
      ),
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _bumpController.dispose();
    super.dispose();
  }

  void _triggerSpringBump() {
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      return;
    }
    unawaited(_bumpController.forward(from: 0.0));
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = widget.manifest.isDark;
    final ThemePalette palette = widget.manifest.palette;
    final Color accent = widget.accentColor ?? palette.accentBlue;
    final Color glowTint = switch (widget.variant) {
      _KeycapVariant.digit => isDark ? palette.textPrimary : accent,
      _KeycapVariant.utility => palette.textSecondary,
      _KeycapVariant.operator => accent,
      _KeycapVariant.equals =>
        isDark ? const Color(0xFFD98B2B) : const Color(0xFFD97B1E),
      _KeycapVariant.confirm => accent,
    };

    final List<Color> gradientColors;
    final Color borderColor;
    final Color foregroundColor;
    final List<BoxShadow> shadows;

    switch (widget.variant) {
      case _KeycapVariant.digit:
        gradientColors = isDark
            ? (_pressed
                ? <Color>[palette.surface, palette.housingPrimary]
                : <Color>[
                    Color.lerp(
                      palette.surfaceElevated,
                      palette.housingMetallic,
                      0.28,
                    )!,
                    palette.surfaceElevated,
                  ])
            : (_pressed
                ? <Color>[
                    palette.housingPrimary,
                    Color.lerp(
                      palette.housingPrimary,
                      palette.housingMetallic,
                      0.38,
                    )!,
                  ]
                : <Color>[palette.surface, palette.surfaceElevated]);
        borderColor = isDark
            ? palette.housingMetallic.withValues(alpha: _pressed ? 0.35 : 0.68)
            : palette.surface.withValues(alpha: _pressed ? 0.55 : 0.95);
        foregroundColor = palette.textPrimary;
        shadows = _pressed
            ? const <BoxShadow>[]
            : <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.11),
                  blurRadius: 4,
                  offset: const Offset(0, 2.2),
                ),
              ];
      case _KeycapVariant.utility:
        gradientColors = isDark
            ? (_pressed
                ? <Color>[palette.housingPrimary, palette.background]
                : <Color>[palette.surfaceElevated, palette.surface])
            : (_pressed
                ? <Color>[
                    palette.housingMetallic,
                    Color.lerp(
                      palette.housingMetallic,
                      palette.textSecondary,
                      0.12,
                    )!,
                  ]
                : <Color>[palette.housingPrimary, palette.housingMetallic]);
        borderColor = palette.housingMetallic.withValues(
          alpha: isDark ? 0.55 : 0.90,
        );
        foregroundColor = palette.textPrimary;
        shadows = _pressed
            ? const <BoxShadow>[]
            : <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.10),
                  blurRadius: 4,
                  offset: const Offset(0, 2.2),
                ),
              ];
      case _KeycapVariant.operator:
        if (widget.active) {
          final Color top = Color.lerp(accent, Colors.white, 0.14)!;
          final Color bottom = Color.lerp(accent, Colors.black, 0.18)!;
          gradientColors = <Color>[top, bottom];
          borderColor = Colors.white.withValues(alpha: 0.34);
          foregroundColor = Colors.white;
          shadows = _pressed
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  BoxShadow(
                    color: accent.withValues(alpha: 0.36),
                    blurRadius: 8,
                    offset: const Offset(0, 2.5),
                  ),
                ];
        } else {
          gradientColors = isDark
              ? (_pressed
                  ? <Color>[palette.surface, palette.housingPrimary]
                  : <Color>[
                      Color.lerp(
                        palette.surfaceElevated,
                        palette.housingMetallic,
                        0.20,
                      )!,
                      palette.surface,
                    ])
              : (_pressed
                  ? <Color>[
                      palette.housingMetallic,
                      Color.lerp(
                        palette.housingMetallic,
                        palette.textSecondary,
                        0.10,
                      )!,
                    ]
                  : <Color>[
                      palette.housingPrimary,
                      Color.lerp(
                        palette.housingPrimary,
                        palette.housingMetallic,
                        0.68,
                      )!,
                    ]);
          borderColor = palette.housingMetallic.withValues(
            alpha: isDark ? 0.60 : 0.90,
          );
          foregroundColor = palette.textPrimary;
          shadows = _pressed
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.10),
                    blurRadius: 4,
                    offset: const Offset(0, 2.2),
                  ),
                ];
        }
      case _KeycapVariant.equals:
        final Color base =
            isDark ? const Color(0xFFD98B2B) : const Color(0xFFD97B1E);
        gradientColors = <Color>[
          Color.lerp(base, Colors.white, _pressed ? 0.04 : 0.16)!,
          Color.lerp(base, Colors.black, _pressed ? 0.24 : 0.14)!,
        ];
        borderColor = Colors.white.withValues(alpha: 0.34);
        foregroundColor = Colors.white;
        shadows = _pressed
            ? const <BoxShadow>[]
            : <BoxShadow>[
                BoxShadow(
                  color: base.withValues(alpha: 0.38),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ];
      case _KeycapVariant.confirm:
        if (widget.active) {
          gradientColors = <Color>[
            Color.lerp(accent, Colors.white, _pressed ? 0.04 : 0.16)!,
            Color.lerp(accent, Colors.black, _pressed ? 0.26 : 0.16)!,
          ];
          borderColor = Colors.white.withValues(alpha: 0.34);
          foregroundColor = Colors.white;
          shadows = _pressed
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  BoxShadow(
                    color: accent.withValues(alpha: isDark ? 0.42 : 0.34),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ];
        } else {
          gradientColors = isDark
              ? <Color>[palette.surfaceElevated, palette.surface]
              : <Color>[palette.housingPrimary, palette.housingMetallic];
          borderColor = palette.housingMetallic.withValues(
            alpha: isDark ? 0.45 : 0.85,
          );
          foregroundColor = palette.textSecondary.withValues(alpha: 0.72);
          shadows = const <BoxShadow>[];
        }
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        setState(() => _pressed = true);
        _triggerSpringBump();
      },
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        if (!_bumpController.isAnimating) {
          _triggerSpringBump();
        }
        widget.onTap();
      },
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _bumpController,
        builder: (BuildContext context, Widget? _) {
          final double elapsed = _bumpController.isAnimating
              ? _bumpController.value * SculpturalCalcMotion.keyPressSettleSec
              : 10.0;
          final double pb = elapsed < SculpturalCalcMotion.keyPressSettleSec
              ? SculpturalCalcMotion.pressBump(elapsed)
              : 0.0;
          final double posPb = math.max(0.0, pb);
          final double capScale = 1.0 - 0.055 * pb;
          final double legendScale = (1.0 - 0.18 * pb).clamp(0.80, 1.08);
          final double capTranslateY = _pressed ? 1.8 : (1.9 * posPb);
          final double extrudeDepth = 2.1 * (1.0 - posPb);
          final double glowAlpha = SculpturalCalcMotion.keyGlowAlpha(elapsed);
          final double glowRadius = SculpturalCalcMotion.keyGlowRadius(elapsed);
          final Color liftedFg = posPb > 0.01
              ? Color.lerp(
                  foregroundColor,
                  isDark ? Colors.white : accent,
                  (0.32 * posPb).clamp(0.0, 0.35),
                )!
              : foregroundColor;
          final List<Shadow> sculptedShadows = extrudeDepth > 0.25
              ? <Shadow>[
                  Shadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.46 : 0.16),
                    offset: Offset(
                      math.cos(SculpturalCalcMotion.extrusionAngleRad) *
                          extrudeDepth,
                      math.sin(SculpturalCalcMotion.extrusionAngleRad) *
                          extrudeDepth,
                    ),
                    blurRadius: 0.8,
                  ),
                ]
              : const <Shadow>[];

          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translateByDouble(0.0, capTranslateY, 0.0, 1.0)
              ..scaleByDouble(capScale, capScale, 1.0, 1.0),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: gradientColors,
                ),
                border: Border.all(
                  color: posPb > 0.05
                      ? Color.lerp(borderColor, glowTint, 0.35 * posPb)!
                      : borderColor,
                  width: 0.9,
                ),
                boxShadow: shadows,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    // Reference radial impact halo (`exp(-e*7)` decay, expanding radius).
                    if (glowAlpha > 0.004)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                radius: (glowRadius / 34.0).clamp(0.55, 1.35),
                                colors: <Color>[
                                  glowTint.withValues(
                                    alpha: (glowAlpha * (isDark ? 1.55 : 1.15))
                                        .clamp(0.0, 0.30),
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Subtle top inner specular catch-light on the sculpted keycap.
                    Positioned(
                      top: 0,
                      left: 6,
                      right: 6,
                      height: 10,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Colors.white.withValues(
                                  alpha: _pressed
                                      ? 0.04
                                      : (widget.variant ==
                                                  _KeycapVariant.confirm &&
                                              widget.active
                                          ? 0.28
                                          : (isDark ? 0.10 : 0.65)),
                                ),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: legendScale,
                      child: widget.icon != null
                          ? Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      widget.icon,
                                      size: 16,
                                      color: liftedFg,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      widget.label,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: liftedFg,
                                        shadows: sculptedShadows,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : Text(
                              widget.label,
                              style: TextStyle(
                                fontSize: widget.variant ==
                                        _KeycapVariant.confirm
                                    ? 15.5
                                    : (widget.variant ==
                                                _KeycapVariant.operator ||
                                            widget.variant ==
                                                _KeycapVariant.equals
                                        ? 21
                                        : 19),
                                fontWeight: FontWeight.w800,
                                color: liftedFg,
                                shadows: sculptedShadows,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MetadataPillButton extends StatelessWidget {
  const _MetadataPillButton({
    required this.manifest,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    super.key,
    this.isPlaceholder = false,
    this.expandText = false,
  });

  final ThemeManifest manifest;
  final IconData icon;
  final String label;
  final bool active;
  final bool isPlaceholder;
  final bool expandText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: active
              ? palette.accentBlue.withValues(alpha: isDark ? 0.22 : 0.12)
              : (isDark ? palette.surfaceElevated : palette.surface),
          border: Border.all(
            color: active
                ? palette.accentBlue.withValues(alpha: 0.65)
                : palette.housingMetallic.withValues(
                    alpha: isDark ? 0.58 : 0.88,
                  ),
          ),
        ),
        child: Row(
          mainAxisSize: expandText ? MainAxisSize.max : MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 15,
              color: active ? palette.accentBlue : palette.textSecondary,
            ),
            const SizedBox(width: 6),
            if (expandText)
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight:
                        isPlaceholder ? FontWeight.w500 : FontWeight.w600,
                    color: isPlaceholder
                        ? palette.textSecondary
                        : palette.textPrimary,
                  ),
                ),
              )
            else
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InlineDateChoiceStrip extends StatelessWidget {
  const _InlineDateChoiceStrip({
    required this.manifest,
    required this.selectedDate,
    required this.referenceDate,
    required this.onSelectRelativeDay,
    required this.onPickCustomDate,
  });

  final ThemeManifest manifest;
  final DateTime selectedDate;
  final DateTime referenceDate;
  final ValueChanged<int> onSelectRelativeDay;
  final VoidCallback onPickCustomDate;

  bool _isDaysAgo(int daysAgo) {
    final DateTime target = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    ).subtract(Duration(days: daysAgo));
    return selectedDate.year == target.year &&
        selectedDate.month == target.month &&
        selectedDate.day == target.day;
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final int selectedSlot = _isDaysAgo(0)
        ? 0
        : _isDaysAgo(1)
            ? 1
            : _isDaysAgo(2)
                ? 2
                : 3;

    Widget buildChoice(String label, bool selected, VoidCallback onTap) {
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 32,
            alignment: Alignment.center,
            decoration: selected
                ? null
                : BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    color: palette.surface,
                    border: Border.all(
                      color: palette.housingMetallic.withValues(
                        alpha: isDark ? 0.50 : 0.80,
                      ),
                    ),
                  ),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected
                    ? (isDark ? palette.textPrimary : palette.surface)
                    : palette.textPrimary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: isDark ? palette.background : palette.housingPrimary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: palette.housingMetallic.withValues(
            alpha: isDark ? 0.45 : 0.78,
          ),
          width: 0.8,
        ),
      ),
      child: GooeyEqualTrack(
        itemCount: 4,
        selectedIndex: selectedSlot,
        gap: 6.0,
        cornerRadius: 9.0,
        peakSigma: 4.4,
        fillColors: isDark
            ? <Color>[
                Color.lerp(palette.surfaceElevated, Colors.white, 0.08)!,
                palette.surfaceElevated,
              ]
            : <Color>[
                Color.lerp(palette.textPrimary, Colors.white, 0.10)!,
                palette.textPrimary,
              ],
        borderColor: isDark
            ? Color.lerp(palette.housingMetallic, palette.textPrimary, 0.45)!
            : palette.textPrimary,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
        sheenAlpha: isDark ? 0.10 : 0.22,
        shadowBlur: 5.0,
        child: Row(
          children: <Widget>[
            buildChoice('今天', selectedSlot == 0, () => onSelectRelativeDay(0)),
            const SizedBox(width: 6),
            buildChoice('昨天', selectedSlot == 1, () => onSelectRelativeDay(1)),
            const SizedBox(width: 6),
            buildChoice('前天', selectedSlot == 2, () => onSelectRelativeDay(2)),
            const SizedBox(width: 6),
            buildChoice('选择日期', selectedSlot == 3, onPickCustomDate),
          ],
        ),
      ),
    );
  }
}

class _InlineNoteEditor extends StatelessWidget {
  const _InlineNoteEditor({
    required this.manifest,
    required this.controller,
    required this.focusNode,
    required this.suggestions,
    required this.onChanged,
    required this.onDone,
  });

  final ThemeManifest manifest;
  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> suggestions;
  final VoidCallback onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? palette.background : palette.housingPrimary,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: palette.housingMetallic.withValues(
            alpha: isDark ? 0.52 : 0.85,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('calc_note_input'),
                  controller: controller,
                  focusNode: focusNode,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => onChanged(),
                  onSubmitted: (_) => onDone(),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: palette.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: '备注',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: palette.textSecondary.withValues(alpha: 0.75),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    filled: true,
                    fillColor: palette.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide(
                        color: palette.housingMetallic.withValues(
                          alpha: isDark ? 0.65 : 0.88,
                        ),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide(
                        color: palette.housingMetallic.withValues(
                          alpha: isDark ? 0.65 : 0.88,
                        ),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide(color: palette.accentBlue),
                    ),
                    suffixIcon: controller.text.isNotEmpty
                        ? IconButton(
                            iconSize: 16,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              color: palette.textSecondary,
                            ),
                            onPressed: () {
                              controller.clear();
                              onChanged();
                            },
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDone,
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.accentBlue,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Text(
                    '完成',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: suggestions.map((String suggestion) {
                final bool selected = controller.text.trim() == suggestion;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      unawaited(HapticFeedback.selectionClick());
                      controller.text = suggestion;
                      controller.selection = TextSelection.collapsed(
                        offset: suggestion.length,
                      );
                      onChanged();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: selected
                            ? palette.accentBlue.withValues(
                                alpha: isDark ? 0.25 : 0.14,
                              )
                            : (isDark
                                ? palette.surfaceElevated
                                : palette.surface),
                        border: Border.all(
                          color: selected
                              ? palette.accentBlue
                              : palette.housingMetallic.withValues(
                                  alpha: isDark ? 0.50 : 0.82,
                                ),
                        ),
                      ),
                      child: Text(
                        suggestion,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? palette.accentBlue
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetCloseButton extends StatelessWidget {
  const _SheetCloseButton({
    required this.manifest,
    required this.onTap,
  });

  final ThemeManifest manifest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isDark ? palette.surfaceElevated : palette.housingPrimary,
          border: Border.all(
            color: palette.housingMetallic.withValues(
              alpha: isDark ? 0.58 : 0.85,
            ),
          ),
        ),
        child: Icon(
          Icons.close_rounded,
          size: 16,
          color: palette.textSecondary,
        ),
      ),
    );
  }
}
