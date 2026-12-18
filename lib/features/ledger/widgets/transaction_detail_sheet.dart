import 'dart:async';

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/capsule_date_picker.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Presents a tactile bottom sheet allowing full inspection, editing, and
/// deletion (with global 1-tap undo) of an existing [LedgerTransaction].
Future<void> showTransactionDetailSheet(
  BuildContext context, {
  required LedgerTransaction transaction,
}) {
  return showCapsuleModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (BuildContext sheetContext) {
      return _TransactionDetailSheet(transaction: transaction);
    },
  );
}

class _TransactionDetailSheet extends ConsumerStatefulWidget {
  const _TransactionDetailSheet({
    required this.transaction,
  });

  final LedgerTransaction transaction;

  @override
  ConsumerState<_TransactionDetailSheet> createState() =>
      _TransactionDetailSheetState();
}

class _TransactionDetailSheetState
    extends ConsumerState<_TransactionDetailSheet> {
  static const List<int> _quickAdjustSteps = <int>[-10, -5, 5, 10, 20];
  static final RegExp _signedDecimalPattern = RegExp(r'^[+-]?\d*\.?\d{0,2}$');

  static final TextInputFormatter _signedDecimalFormatter =
      TextInputFormatter.withFunction(
    (TextEditingValue oldValue, TextEditingValue newValue) {
      if (newValue.text.isEmpty ||
          _signedDecimalPattern.hasMatch(newValue.text)) {
        return newValue;
      }
      return oldValue;
    },
  );

  late String _selectedCategoryId;
  late DateTime _selectedDate;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  String? _amountError;

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = widget.transaction.categoryId;
    _selectedDate = widget.transaction.occurredAt;
    _amountController = TextEditingController(
      text: widget.transaction.amount.format(
        withThousandsSeparator: false,
        forceDecimals: widget.transaction.amount.hasFraction,
      ),
    );
    _noteController = TextEditingController(text: widget.transaction.note);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _applyQuickAdjust(int deltaMajor) {
    unawaited(HapticFeedback.selectionClick());
    Money base;
    try {
      base = Money.fromDecimalString(_amountController.text);
    } catch (_) {
      base = widget.transaction.amount;
    }

    final Money candidate = base + Money.fromMajor(deltaMajor);
    final Money adjusted;
    if (base.isNegative) {
      adjusted = candidate.isZero ? const Money(-100) : candidate;
    } else {
      adjusted = candidate.isPositive ? candidate : const Money.fromMajor(1);
    }

    final String nextText = adjusted.format(
      withThousandsSeparator: false,
      forceDecimals: adjusted.hasFraction,
    );
    setState(() {
      _amountController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
      _amountError = null;
    });
  }

  void _setRelativeDay(DateTime referenceDate, int dayOffset) {
    unawaited(HapticFeedback.selectionClick());
    final DateTime targetDay = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day + dayOffset,
      _selectedDate.hour,
      _selectedDate.minute,
    );
    setState(() {
      _selectedDate = targetDay;
    });
  }

  Future<void> _pickCustomDate(ThemeManifest manifest) async {
    unawaited(HapticFeedback.selectionClick());
    final DateTime referenceDate =
        ref.read(stage1MachineControllerProvider).referenceDate;
    final DateTime? picked = await showCapsuleDatePicker(
      context,
      manifest: manifest,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030, 12, 31),
      referenceDate: referenceDate,
    );
    if (picked == null || !mounted) {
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
    });
  }

  void _handleSave() {
    final String rawAmount = _amountController.text.trim();
    Money parsedAmount;
    try {
      parsedAmount = Money.fromDecimalString(rawAmount);
    } catch (_) {
      setState(() {
        _amountError = '请输入有效金额（最多两位小数）';
      });
      return;
    }

    if (parsedAmount.isZero) {
      setState(() {
        _amountError = '金额不能为 0';
      });
      return;
    }

    unawaited(HapticFeedback.mediumImpact());
    final LedgerTransaction updated = widget.transaction.copyWith(
      categoryId: _selectedCategoryId,
      amount: parsedAmount,
      occurredAt: _selectedDate,
      note: _noteController.text.trim(),
    );
    ref
        .read(stage1MachineControllerProvider.notifier)
        .updateTransaction(updated);
    Navigator.of(context).pop();
  }

  void _handleDelete() {
    unawaited(HapticFeedback.mediumImpact());
    ref
        .read(stage1MachineControllerProvider.notifier)
        .deleteTransaction(widget.transaction.id);
    Navigator.of(context).pop();
  }

  bool _isSameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatDateLabel(DateTime date, DateTime referenceDate) {
    if (_isSameCalendarDay(date, referenceDate)) {
      return '今天';
    }
    final DateTime yesterday = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day - 1,
    );
    if (_isSameCalendarDay(date, yesterday)) {
      return '昨天';
    }
    return '${date.year}年${date.month}月${date.day}日';
  }

  String _formatTime(DateTime date) {
    final String hh = date.hour.toString().padLeft(2, '0');
    final String mm = date.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  (String, IconData) _sourceMeta(LedgerTransactionSource source) {
    return switch (source) {
      LedgerTransactionSource.knobDispense => ('旋钮快记', Icons.tune_rounded),
      LedgerTransactionSource.manualEntry => ('精确记账', Icons.dialpad_rounded),
      LedgerTransactionSource.fixedBillSettlement => (
          '固定账单核销',
          Icons.lock_open_rounded,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final Stage1MachineState machineState =
        ref.watch(stage1MachineControllerProvider);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final List<BudgetCategory> categories = machineState.categories;
    final DateTime referenceDate = machineState.referenceDate;
    final DateTime yesterdayDate = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day - 1,
    );

    final bool isToday = _isSameCalendarDay(_selectedDate, referenceDate);
    final bool isYesterday = _isSameCalendarDay(_selectedDate, yesterdayDate);
    final (String sourceLabel, IconData sourceIcon) =
        _sourceMeta(widget.transaction.source);
    final Color recessedBg =
        isDark ? palette.housingPrimary : palette.surfaceElevated;
    final Color controlBg =
        isDark ? palette.surfaceElevated : palette.housingPrimary;
    final Color borderColor =
        palette.housingMetallic.withValues(alpha: isDark ? 0.50 : 0.75);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        decoration: finishModalSheetDecoration(
          palette,
          isDark: isDark,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              FinishSheetTopAccent(palette: palette, isDark: isDark),
              if (palette.isSpecial) const SizedBox(height: 6),
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.housingMetallic
                        .withValues(alpha: isDark ? 0.7 : 0.9),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '交易详情',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '修改后实时同步胶囊余量与统计图表',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      style: IconButton.styleFrom(
                        backgroundColor: controlBg,
                        foregroundColor: palette.textSecondary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 1. Amount editor
              _SheetSectionLabel(
                label: '金额',
                trailing: widget.transaction.amount.isNegative
                    ? '退款记录（负值恢复预算）'
                    : '支持两位小数',
                palette: palette,
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: recessedBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _amountError != null
                        ? palette.overspendRed
                        : borderColor,
                    width: _amountError != null ? 1.2 : 0.9,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      machineState.activeSnapshot.currencySymbol,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('tx_edit_amount_input'),
                        controller: _amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        inputFormatters: <TextInputFormatter>[
                          _signedDecimalFormatter,
                        ],
                        onChanged: (_) {
                          if (_amountError != null) {
                            setState(() {
                              _amountError = null;
                            });
                          }
                        },
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: palette.textPrimary,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 4),
                          hintText: '0.00',
                          hintStyle: TextStyle(
                            color:
                                palette.textSecondary.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_amountError != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _amountError!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: palette.overspendRed,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: _quickAdjustSteps.map((int step) {
                  final String label = step > 0 ? '+$step' : '$step';
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: step == _quickAdjustSteps.last ? 0 : 6,
                      ),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _applyQuickAdjust(step),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: controlBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: borderColor.withValues(alpha: 0.78),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: step > 0
                                  ? palette.textPrimary
                                  : palette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 16),

              // 2. Category picker (6 tactile chips)
              _SheetSectionLabel(
                label: '所属分类',
                palette: palette,
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  const double spacing = 8.0;
                  final double tileWidth =
                      ((constraints.maxWidth - spacing * 2) / 3)
                          .floorToDouble();
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: categories.map((BudgetCategory category) {
                      final bool isSelected =
                          category.id == _selectedCategoryId;
                      final Color tint =
                          palette.capsuleColorFor(category.colorKey);
                      return SizedBox(
                        width: tileWidth,
                        child: GestureDetector(
                          key: ValueKey<String>('tx_edit_cat_${category.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _selectedCategoryId = category.id;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? tint.withValues(
                                      alpha: isDark ? 0.22 : 0.16,
                                    )
                                  : recessedBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? tint.withValues(
                                        alpha: isDark ? 0.85 : 0.78,
                                      )
                                    : borderColor.withValues(alpha: 0.7),
                                width: isSelected ? 1.3 : 0.85,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                CategoryBadge.fromCategory(
                                  manifest: manifest,
                                  category: category,
                                  size: 24,
                                  highlighted: isSelected,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    category.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  );
                },
              ),
              const SizedBox(height: 16),

              // 3. Date picker
              _SheetSectionLabel(
                label: '消费日期',
                trailing: _formatDateLabel(_selectedDate, referenceDate),
                palette: palette,
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _DateQuickChip(
                      label: '今天',
                      selected: isToday,
                      palette: palette,
                      isDark: isDark,
                      recessedBg: recessedBg,
                      borderColor: borderColor,
                      onTap: () => _setRelativeDay(referenceDate, 0),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _DateQuickChip(
                      label: '昨天',
                      selected: isYesterday,
                      palette: palette,
                      isDark: isDark,
                      recessedBg: recessedBg,
                      borderColor: borderColor,
                      onTap: () => _setRelativeDay(referenceDate, -1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: _DateQuickChip(
                      label: (!isToday && !isYesterday)
                          ? _formatDateLabel(_selectedDate, referenceDate)
                          : '选日期',
                      icon: Icons.calendar_today_rounded,
                      selected: !isToday && !isYesterday,
                      palette: palette,
                      isDark: isDark,
                      recessedBg: recessedBg,
                      borderColor: borderColor,
                      onTap: () => unawaited(_pickCustomDate(manifest)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 4. Note editor
              _SheetSectionLabel(
                label: '备注',
                trailing: '选填',
                palette: palette,
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: recessedBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: borderColor,
                    width: 0.9,
                  ),
                ),
                child: TextField(
                  key: const ValueKey<String>('tx_edit_note_input'),
                  controller: _noteController,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(
                    fontSize: 14,
                    color: palette.textPrimary,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '备注',
                    hintStyle: TextStyle(
                      fontSize: 13.5,
                      color: palette.textSecondary.withValues(alpha: 0.65),
                    ),
                    suffixIcon: _noteController.text.isNotEmpty
                        ? IconButton(
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.cancel_rounded,
                              size: 16,
                              color: palette.textSecondary,
                            ),
                            onPressed: () {
                              setState(() {
                                _noteController.clear();
                              });
                            },
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // 5. Metadata footer
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: palette.housingPrimary,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: borderColor.withValues(alpha: 0.65),
                    width: 0.75,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          sourceIcon,
                          size: 14,
                          color: palette.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '记录来源：$sourceLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${widget.transaction.ledgerId} · ${_formatTime(_selectedDate)}',
                          style: TextStyle(
                            fontSize: 11,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (widget.transaction.linkedFixedBillId !=
                        null) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        '删除此核销记录将自动恢复对应固定账单为「待交封存」状态。',
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.accentBlue,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 6. Action buttons
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('tx_delete_button'),
                      onPressed: _handleDelete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.overspendRed,
                        backgroundColor:
                            palette.overspendBg.withValues(alpha: 0.65),
                        side: BorderSide(
                          color: palette.overspendRed.withValues(
                            alpha: isDark ? 0.65 : 0.45,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
                      label: const Text(
                        '删除',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const ValueKey<String>('tx_save_button'),
                      onPressed: _handleSave,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accentBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      child: const Text(
                        '保存修改',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetSectionLabel extends StatelessWidget {
  const _SheetSectionLabel({
    required this.label,
    required this.palette,
    this.trailing = '',
  });

  final String label;
  final String trailing;
  final ThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: palette.textSecondary,
          ),
        ),
        if (trailing.isNotEmpty) ...<Widget>[
          const Spacer(),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: palette.textSecondary.withValues(alpha: 0.82),
            ),
          ),
        ],
      ],
    );
  }
}

class _DateQuickChip extends StatelessWidget {
  const _DateQuickChip({
    required this.label,
    required this.selected,
    required this.palette,
    required this.isDark,
    required this.recessedBg,
    required this.borderColor,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final ThemePalette palette;
  final bool isDark;
  final Color recessedBg;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? palette.surfaceElevated : palette.textPrimary)
              : recessedBg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected
                ? (isDark
                    ? Color.lerp(
                        palette.housingMetallic,
                        palette.textPrimary,
                        0.45,
                      )!
                    : palette.textPrimary)
                : borderColor.withValues(alpha: 0.78),
            width: selected ? 1.2 : 0.85,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(
                icon,
                size: 13.5,
                color: selected
                    ? (isDark ? palette.textPrimary : palette.surface)
                    : palette.textSecondary,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected
                      ? (isDark ? palette.textPrimary : palette.surface)
                      : palette.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
