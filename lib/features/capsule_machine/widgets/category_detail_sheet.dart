import 'dart:async';

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/ledger_transaction.dart';
import 'package:capsule_ledger/domain/services/budget_calculator.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/gooey_selection_track.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Presents the unified 2-tab Category Sheet (`预算详情` | `分类明细`).
///
/// - Pass `initialTab = 0` when opened by tapping a category tube (`预算详情`).
/// - Pass `initialTab = 1` when opened by tapping a category label/counter (`分类明细`).
Future<void> showCategoryDetailSheet(
  BuildContext context, {
  required String categoryId,
  int initialTab = 0,
  required ValueChanged<String> onUnsealEscrow,
  required ValueChanged<String> onOpenCalculator,
  ValueChanged<LedgerTransaction>? onTapTransaction,
}) {
  return showCapsuleModalBottomSheet<void>(
    context: context,
    constraints: const BoxConstraints(maxWidth: 440),
    builder: (BuildContext sheetContext) {
      return CategoryDetailSheet(
        categoryId: categoryId,
        initialTab: initialTab,
        onUnsealEscrow: onUnsealEscrow,
        onOpenCalculator: onOpenCalculator,
        onTapTransaction: onTapTransaction,
      );
    },
  );
}

/// Unified 2-tab Category Detail bottom-sheet widget reading live Riverpod state.
class CategoryDetailSheet extends ConsumerStatefulWidget {
  /// Creates a [CategoryDetailSheet].
  const CategoryDetailSheet({
    required this.categoryId,
    required this.onUnsealEscrow,
    required this.onOpenCalculator,
    super.key,
    this.initialTab = 0,
    this.onTapTransaction,
  });

  /// Target budget category identifier in the active monthly ledger.
  final String categoryId;

  /// Initial active tab index (`0 = 预算详情`, `1 = 分类明细`).
  final int initialTab;

  /// Invoked after closing the sheet when the user confirms unsealing escrow.
  final ValueChanged<String> onUnsealEscrow;

  /// Invoked after closing the sheet when the user taps `精确记一笔`.
  final ValueChanged<String> onOpenCalculator;

  /// Optional callback when the user taps a transaction row in `分类明细`.
  final ValueChanged<LedgerTransaction>? onTapTransaction;

  @override
  ConsumerState<CategoryDetailSheet> createState() =>
      _CategoryDetailSheetState();
}

class _CategoryDetailSheetState extends ConsumerState<CategoryDetailSheet> {
  static const List<int> _quickStepPresets = <int>[5, 10, 15, 20, 30, 50, 100];

  late int _activeTab;
  bool _editingQuota = false;
  bool _editingCustomStep = false;
  String? _quotaError;
  String? _stepError;

  late final TextEditingController _quotaController;
  late final TextEditingController _customStepController;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 1);
    _quotaController = TextEditingController();
    _customStepController = TextEditingController();
  }

  @override
  void dispose() {
    _quotaController.dispose();
    _customStepController.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (_activeTab == index) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _activeTab = index;
    });
  }

  void _stepQuota(BudgetCategory category, int deltaMajor) {
    final int nextMinor =
        (category.quota.minorUnits + deltaMajor * Money.minorUnitsPerMajor)
            .clamp(0, 99999900);
    unawaited(HapticFeedback.selectionClick());
    ref.read(stage1MachineControllerProvider.notifier).updateCategory(
          categoryId: category.id,
          quota: Money.fromMinor(nextMinor),
        );
    if (_editingQuota) {
      _quotaController.text =
          Money.fromMinor(nextMinor).format(withThousandsSeparator: false);
    }
  }

  void _toggleQuotaEditor(BudgetCategory category) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _editingQuota = !_editingQuota;
      _quotaError = null;
      if (_editingQuota) {
        _quotaController.text =
            category.quota.format(withThousandsSeparator: false);
        _editingCustomStep = false;
      }
    });
  }

  void _saveQuotaInput(BudgetCategory category) {
    final String raw = _quotaController.text.trim();
    if (raw.isEmpty) {
      setState(() => _quotaError = '请输入预算金额');
      return;
    }
    try {
      final Money parsed = Money.fromDecimalString(raw);
      if (parsed.isNegative) {
        setState(() => _quotaError = '预算不能为负数');
        return;
      }
      if (parsed.minorUnits > 99999999) {
        setState(() => _quotaError = '上限 ¥999,999.99');
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      ref.read(stage1MachineControllerProvider.notifier).updateCategory(
            categoryId: category.id,
            quota: parsed,
          );
      setState(() {
        _editingQuota = false;
        _quotaError = null;
      });
    } on FormatException {
      setState(() => _quotaError = '格式无效，最多保留两位小数');
    }
  }

  void _selectPresetStep(BudgetCategory category, int majorAmount) {
    unawaited(HapticFeedback.selectionClick());
    ref.read(stage1MachineControllerProvider.notifier).updateCategory(
          categoryId: category.id,
          quickDispenseStep: Money.fromMajor(majorAmount),
        );
    setState(() {
      _editingCustomStep = false;
      _stepError = null;
    });
  }

  void _toggleCustomStepEditor(Money currentStep) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _editingCustomStep = !_editingCustomStep;
      _stepError = null;
      if (_editingCustomStep) {
        _customStepController.text =
            currentStep.format(withThousandsSeparator: false);
        _editingQuota = false;
      }
    });
  }

  void _saveCustomStep(BudgetCategory category) {
    final String raw = _customStepController.text.trim();
    if (raw.isEmpty) {
      setState(() => _stepError = '请输入金额');
      return;
    }
    try {
      final Money parsed = Money.fromDecimalString(raw);
      if (!parsed.isPositive) {
        setState(() => _stepError = '快捷金额需大于 0');
        return;
      }
      if (parsed.minorUnits > 99999999) {
        setState(() => _stepError = '金额超出上限');
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      ref.read(stage1MachineControllerProvider.notifier).updateCategory(
            categoryId: category.id,
            quickDispenseStep: parsed,
          );
      setState(() {
        _editingCustomStep = false;
        _stepError = null;
      });
    } on FormatException {
      setState(() => _stepError = '格式无效，最多两位小数');
    }
  }

  String _formatTxDate(DateTime date, DateTime referenceDate) {
    final DateTime refDay = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );
    final DateTime txDay = DateTime(date.year, date.month, date.day);
    final int diffDays = refDay.difference(txDay).inDays;
    if (diffDays == 0) {
      return '今天';
    }
    if (diffDays == 1) {
      return '昨天';
    }
    return '${date.month}月${date.day}日';
  }

  String _formatTime(DateTime date) {
    final String hh = date.hour.toString().padLeft(2, '0');
    final String mm = date.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _sourceLabel(LedgerTransactionSource source) {
    return switch (source) {
      LedgerTransactionSource.fixedBillSettlement => '固定账单',
      LedgerTransactionSource.knobDispense => '旋钮快记',
      LedgerTransactionSource.manualEntry => '精确记账',
    };
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final Stage1MachineState machineState =
        ref.watch(stage1MachineControllerProvider);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final BudgetCategory? category =
        machineState.categoryById(widget.categoryId);
    final Size screenSize = MediaQuery.sizeOf(context);
    final double keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    if (category == null) {
      return Padding(
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: _SheetChassis(
          manifest: manifest,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '未找到该分类',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final CategoryBalance balance =
        machineState.effectiveBalanceFor(category.id) ??
            CategoryBalance(
              categoryId: category.id,
              quota: category.quota,
              unpaidEscrow: Money.zero,
              spent: Money.zero,
              remaining: category.quota,
              isOverspent: false,
              overspendAmount: Money.zero,
            );
    final CategoryBalance? committedBalance =
        machineState.committedBalanceFor(category.id);
    final Money pendingForCategory = committedBalance != null
        ? balance.spent - committedBalance.spent
        : Money.zero;

    final List<FixedBill> fixedBills =
        machineState.fixedBillsForCategory(category.id);
    final List<LedgerTransaction> transactions =
        machineState.transactionsForCategory(category.id);
    final Money quickStep = machineState.quickStepForCategory(category.id);
    final Color categoryTint = palette.capsuleColorFor(category.colorKey);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenSize.height * 0.88),
        child: _SheetChassis(
          manifest: manifest,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // Drag handle
                      Center(
                        child: Container(
                          width: 38,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFFDCEBFF)
                                    .withValues(alpha: 0.18)
                                : const Color(0xFFA7A69E)
                                    .withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Category header row
                      Row(
                        children: <Widget>[
                          CategoryBadge.fromCategory(
                            manifest: manifest,
                            category: category,
                            size: 40,
                            highlighted: true,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  category.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${machineState.activeSnapshot.month}月管道 · 预算 ${category.quota.formatWithSymbol()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: palette.textSecondary,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Live remaining / overspend badge
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: balance.isOverspent
                                  ? palette.overspendBg
                                  : categoryTint.withValues(
                                      alpha: isDark ? 0.20 : 0.22,
                                    ),
                              border: Border.all(
                                color: balance.isOverspent
                                    ? palette.overspendRed
                                        .withValues(alpha: 0.55)
                                    : categoryTint.withValues(
                                        alpha: isDark ? 0.50 : 0.55,
                                      ),
                              ),
                            ),
                            child: Text(
                              balance.isOverspent
                                  ? '超支 ${balance.overspendAmount.formatWithSymbol(forceDecimals: true)}'
                                  : '剩余 ${balance.remaining.formatWithSymbol()}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: balance.isOverspent
                                    ? palette.overspendRed
                                    : (isDark
                                        ? Color.lerp(
                                            categoryTint,
                                            Colors.white,
                                            0.32,
                                          )
                                        : Color.lerp(
                                            categoryTint,
                                            const Color(0xFF141820),
                                            0.48,
                                          )),
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(context).pop(),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark
                                    ? const Color(0xFF232730)
                                    : (palette.isSpecial
                                        ? palette.housingPrimary
                                        : const Color(0xFFECEAE3)),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFFDCEBFF)
                                          .withValues(alpha: 0.10)
                                      : (palette.isSpecial
                                          ? palette.housingMetallic
                                          : const Color(0xFFD8D5CC)),
                                ),
                              ),
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Segmented 2-tab pill switcher
                      _SegmentedTabBar(
                        manifest: manifest,
                        activeTab: _activeTab,
                        transactionCount: transactions.length,
                        onSelect: _switchTab,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: _activeTab == 0
                        ? _buildBudgetTab(
                            manifest: manifest,
                            category: category,
                            balance: balance,
                            pendingForCategory: pendingForCategory,
                            quickStep: quickStep,
                            fixedBills: fixedBills,
                          )
                        : _buildDetailsTab(
                            manifest: manifest,
                            category: category,
                            transactions: transactions,
                            referenceDate: machineState.referenceDate,
                          ),
                  ),
                ),
                if (_activeTab == 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: _PrimaryActionButton(
                      key: const ValueKey<String>(
                        'cat_sheet_exact_entry_button',
                      ),
                      manifest: manifest,
                      accentColor: palette.accentBlue,
                      icon: Icons.dialpad_rounded,
                      label: '精确记一笔 (${category.name})',
                      onTap: () {
                        unawaited(HapticFeedback.mediumImpact());
                        Navigator.of(context).pop();
                        widget.onOpenCalculator(category.id);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBudgetTab({
    required ThemeManifest manifest,
    required BudgetCategory category,
    required CategoryBalance balance,
    required Money pendingForCategory,
    required Money quickStep,
    required List<FixedBill> fixedBills,
  }) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color categoryTint = palette.capsuleColorFor(category.colorKey);

    final List<FixedBill> unpaidBills = fixedBills
        .where((FixedBill bill) => !bill.isPaid)
        .toList(growable: false);
    final Money unpaidTotal = unpaidBills.fold<Money>(
      Money.zero,
      (Money sum, FixedBill bill) => sum + bill.amount,
    );

    final int quotaStepDelta = category.quota.majorPart >= 200 ? 50 : 20;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 1. Budget progress card
        _BudgetProgressCard(
          manifest: manifest,
          balance: balance,
          pendingForCategory: pendingForCategory,
          categoryTint: categoryTint,
        ),
        const SizedBox(height: 12),
        // 2. Interactive control: Monthly Quota
        _HardwareSectionCard(
          manifest: manifest,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '本月预算配额',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '调整后实时同步管道胶囊容量',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _SmallStepButton(
                    key: const ValueKey<String>('cat_sheet_quota_minus'),
                    manifest: manifest,
                    icon: Icons.remove_rounded,
                    onTap: () => _stepQuota(category, -quotaStepDelta),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    key: const ValueKey<String>('cat_sheet_quota_edit_toggle'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleQuotaEditor(category),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        color: isDark
                            ? const Color(0xFF14171D)
                            : (palette.isSpecial
                                ? palette.housingPrimary
                                : const Color(0xFFECEAE3)),
                        border: Border.all(
                          color: _editingQuota
                              ? palette.accentBlue
                              : (isDark
                                  ? const Color(0xFFDCEBFF)
                                      .withValues(alpha: 0.14)
                                  : (palette.isSpecial
                                      ? palette.housingMetallic
                                      : const Color(0xFFD8D5CC))),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            category.quota.formatWithSymbol(),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_rounded,
                            size: 13,
                            color: palette.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _SmallStepButton(
                    key: const ValueKey<String>('cat_sheet_quota_plus'),
                    manifest: manifest,
                    icon: Icons.add_rounded,
                    onTap: () => _stepQuota(category, quotaStepDelta),
                  ),
                ],
              ),
              if (_editingQuota) ...<Widget>[
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('cat_sheet_quota_input'),
                        controller: _quotaController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d{0,6}(\.\d{0,2})?$'),
                          ),
                        ],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _saveQuotaInput(category),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                        decoration: InputDecoration(
                          prefixText: '¥ ',
                          prefixStyle: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: palette.textSecondary,
                          ),
                          hintText: '输入月预算配额',
                          errorText: _quotaError,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF14171D)
                              : (palette.isSpecial
                                  ? palette.surfaceElevated
                                  : const Color(0xFFF5F4F0)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      key: const ValueKey<String>('cat_sheet_quota_save'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _saveQuotaInput(category),
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.accentBlue,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          '保存',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        // 3. Interactive control: Knob quick-dispense step
        _HardwareSectionCard(
          manifest: manifest,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '旋钮单次快捷金额',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: categoryTint.withValues(
                        alpha: isDark ? 0.22 : 0.22,
                      ),
                    ),
                    child: Text(
                      category.quickDispenseStep == null
                          ? '${quickStep.formatWithSymbol()} · 智能'
                          : quickStep.formatWithSymbol(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  ..._quickStepPresets.map((int preset) {
                    final bool isSelected =
                        quickStep == Money.fromMajor(preset);
                    return GestureDetector(
                      key: ValueKey<String>('cat_sheet_step_$preset'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _selectPresetStep(category, preset),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          color: isSelected
                              ? palette.accentBlue
                                  .withValues(alpha: isDark ? 0.28 : 0.16)
                              : (isDark
                                  ? const Color(0xFF14171D)
                                  : (palette.isSpecial
                                      ? palette.housingPrimary
                                      : const Color(0xFFECEAE3))),
                          border: Border.all(
                            color: isSelected
                                ? palette.accentBlue
                                : (isDark
                                    ? const Color(0xFFDCEBFF)
                                        .withValues(alpha: 0.10)
                                    : (palette.isSpecial
                                        ? palette.housingMetallic
                                        : const Color(0xFFD8D5CC))),
                          ),
                        ),
                        child: Text(
                          '¥$preset',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                isSelected ? FontWeight.w800 : FontWeight.w600,
                            color: isSelected
                                ? palette.accentBlue
                                : palette.textPrimary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  GestureDetector(
                    key: const ValueKey<String>(
                      'cat_sheet_step_custom_toggle',
                    ),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleCustomStepEditor(quickStep),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        color: _editingCustomStep
                            ? palette.accentBlue
                                .withValues(alpha: isDark ? 0.25 : 0.14)
                            : (isDark
                                ? const Color(0xFF14171D)
                                : (palette.isSpecial
                                    ? palette.housingPrimary
                                    : const Color(0xFFECEAE3))),
                        border: Border.all(
                          color: _editingCustomStep
                              ? palette.accentBlue
                              : (isDark
                                  ? const Color(0xFFDCEBFF)
                                      .withValues(alpha: 0.12)
                                  : (palette.isSpecial
                                      ? palette.housingMetallic
                                      : const Color(0xFFD8D5CC))),
                        ),
                      ),
                      child: Text(
                        '自定义',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _editingCustomStep
                              ? palette.accentBlue
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_editingCustomStep) ...<Widget>[
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>(
                          'cat_sheet_step_custom_input',
                        ),
                        controller: _customStepController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d{0,6}(\.\d{0,2})?$'),
                          ),
                        ],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _saveCustomStep(category),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                        decoration: InputDecoration(
                          prefixText: '¥ ',
                          prefixStyle: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: palette.textSecondary,
                          ),
                          hintText: '输入单次旋钮金额',
                          errorText: _stepError,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF14171D)
                              : (palette.isSpecial
                                  ? palette.surfaceElevated
                                  : const Color(0xFFF5F4F0)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      key: const ValueKey<String>('cat_sheet_step_custom_save'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _saveCustomStep(category),
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.accentBlue,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          '应用',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        // 4. Fixed-bill Escrow Zone (shown when fixed bills exist for category)
        if (fixedBills.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          _HardwareSectionCard(
            manifest: manifest,
            highlightBorderColor: unpaidBills.isNotEmpty
                ? palette.accentBlue.withValues(alpha: isDark ? 0.45 : 0.38)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.lock_clock_rounded,
                      size: 16,
                      color: unpaidBills.isNotEmpty
                          ? palette.accentBlue
                          : palette.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '固定账单封存区',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${fixedBills.length} 项',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...fixedBills.map((FixedBill bill) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        color: isDark
                            ? const Color(0xFF14171D)
                            : (palette.isSpecial
                                ? palette.housingPrimary
                                : const Color(0xFFECEAE3)),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFFDCEBFF).withValues(alpha: 0.08)
                              : const Color(0xFFDDDAD1),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${bill.title} · ${bill.amount.formatWithSymbol()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textPrimary,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (bill.dueDay != null) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    '每月${bill.dueDay}日到期',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              color: bill.isPaid
                                  ? (isDark
                                          ? const Color(0xFF34AD86)
                                          : const Color(0xFF238465))
                                      .withValues(alpha: isDark ? 0.20 : 0.14)
                                  : palette.accentBlue
                                      .withValues(alpha: isDark ? 0.22 : 0.14),
                            ),
                            child: Text(
                              bill.isPaid ? '已支付' : '待交封存',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: bill.isPaid
                                    ? (isDark
                                        ? const Color(0xFF34AD86)
                                        : const Color(0xFF238465))
                                    : palette.accentBlue,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                if (unpaidBills.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  _PrimaryActionButton(
                    key: ValueKey<String>(
                      'unseal_escrow_button_${widget.categoryId}',
                    ),
                    manifest: manifest,
                    accentColor: isDark
                        ? const Color(0xFF34AD86)
                        : const Color(0xFF238465),
                    icon: Icons.lock_open_rounded,
                    label: '已支付 · 解除封存 ${unpaidTotal.formatWithSymbol()}',
                    onTap: () {
                      unawaited(HapticFeedback.mediumImpact());
                      Navigator.of(context).pop();
                      widget.onUnsealEscrow(widget.categoryId);
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '标记已支付后将解除封存并按固定金额核销，不会重复扣除「还能花」余额',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDetailsTab({
    required ThemeManifest manifest,
    required BudgetCategory category,
    required List<LedgerTransaction> transactions,
    required DateTime referenceDate,
  }) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Money totalSpent = transactions.fold<Money>(
      Money.zero,
      (Money sum, LedgerTransaction tx) => sum + tx.amount,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // Summary strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: isDark
                ? const Color(0xFF14171D)
                : (palette.isSpecial
                    ? palette.housingPrimary
                    : const Color(0xFFECEAE3)),
            border: Border.all(
              color: isDark
                  ? const Color(0xFFDCEBFF).withValues(alpha: 0.08)
                  : const Color(0xFFDCD9D0),
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.receipt_long_rounded,
                size: 15,
                color: palette.textSecondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '本月共 ${transactions.length} 笔 · 合计支出 ${totalSpent.formatWithSymbol()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (transactions.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: isDark
                  ? const Color(0xFF1A1D23)
                  : (palette.isSpecial
                      ? palette.surface
                      : const Color(0xFFFFFDF9)),
              border: Border.all(
                color: isDark
                    ? const Color(0xFFDCEBFF).withValues(alpha: 0.08)
                    : (palette.isSpecial
                        ? palette.housingMetallic
                        : const Color(0xFFE0DDD4)),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.inbox_rounded,
                  size: 32,
                  color: palette.textSecondary.withValues(alpha: 0.55),
                ),
                const SizedBox(height: 8),
                Text(
                  '本月暂无「${category.name}」支出明细',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '点击下方按钮可直接精确记一笔',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.textSecondary.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          )
        else
          ...transactions.map((LedgerTransaction tx) {
            final bool isRefund = tx.amount.isNegative;
            final String displayNote =
                tx.note.trim().isNotEmpty ? tx.note.trim() : category.name;
            final String formattedAmount = isRefund
                ? '+${tx.amount.abs().format(forceDecimals: true)}'
                : '-${tx.amount.format(forceDecimals: true)}';

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                key: ValueKey<String>('cat_sheet_tx_${tx.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTapTransaction != null
                    ? () {
                        unawaited(HapticFeedback.selectionClick());
                        widget.onTapTransaction?.call(tx);
                      }
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    color: isDark
                        ? const Color(0xFF1A1D23)
                        : (palette.isSpecial
                            ? palette.surface
                            : const Color(0xFFFFFDF9)),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFFDCEBFF).withValues(alpha: 0.09)
                          : (palette.isSpecial
                              ? palette.housingMetallic
                              : const Color(0xFFE0DDD4)),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      // Date & time column
                      SizedBox(
                        width: 52,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _formatTxDate(tx.occurredAt, referenceDate),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _formatTime(tx.occurredAt),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: palette.textSecondary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Note & source pill
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              displayNote,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                color: tx.source ==
                                        LedgerTransactionSource
                                            .fixedBillSettlement
                                    ? palette.accentBlue.withValues(
                                        alpha: isDark ? 0.22 : 0.12,
                                      )
                                    : (isDark
                                        ? const Color(0xFF232730)
                                        : (palette.isSpecial
                                            ? palette.housingPrimary
                                            : const Color(0xFFECEAE3))),
                              ),
                              child: Text(
                                _sourceLabel(tx.source),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: tx.source ==
                                          LedgerTransactionSource
                                              .fixedBillSettlement
                                      ? palette.accentBlue
                                      : palette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Tabular amount
                      Text(
                        formattedAmount,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: isRefund
                              ? (isDark
                                  ? const Color(0xFF34AD86)
                                  : const Color(0xFF238465))
                              : palette.textPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      if (widget.onTapTransaction != null) ...<Widget>[
                        const SizedBox(width: 3),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: palette.textSecondary.withValues(alpha: 0.70),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _SheetChassis extends StatelessWidget {
  const _SheetChassis({
    required this.manifest,
    required this.child,
  });

  final ThemeManifest manifest;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool isDark = manifest.isDark;
    final ThemePalette palette = manifest.palette;
    if (palette.isSpecial) {
      return Container(
        decoration: finishModalSheetDecoration(palette, isDark: isDark),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 6),
            FinishSheetTopAccent(palette: palette, isDark: isDark),
            Flexible(child: child),
          ],
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const <Color>[
                  Color(0xFF1A1D23),
                  Color(0xFF16191F),
                  Color(0xFF14171D),
                ]
              : const <Color>[
                  Color(0xFFF5F4F0),
                  Color(0xFFF0EEE8),
                  Color(0xFFECEAE3),
                ],
        ),
        border: Border(
          top: BorderSide(
            color: isDark
                ? const Color(0xFFDCEBFF).withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.92),
            width: 1.1,
          ),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.22),
            blurRadius: 30,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _SegmentedTabBar extends StatelessWidget {
  const _SegmentedTabBar({
    required this.manifest,
    required this.activeTab,
    required this.transactionCount,
    required this.onSelect,
  });

  final ThemeManifest manifest;
  final int activeTab;
  final int transactionCount;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    Widget buildTab({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      int? count,
    }) {
      return Expanded(
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color:
                          selected ? palette.textPrimary : palette.textSecondary,
                    ),
                  ),
                  if (count != null && count > 0) ...<Widget>[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: selected
                            ? palette.accentBlue
                                .withValues(alpha: isDark ? 0.28 : 0.14)
                            : (isDark
                                ? const Color(0xFF222632)
                                : const Color(0xFFDFDED6)),
                      ),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? palette.accentBlue
                              : palette.textSecondary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final List<Color> pillColors = isDark
        ? const <Color>[Color(0xFF2B303C), Color(0xFF21252F)]
        : (palette.isSpecial
            ? <Color>[Colors.white, palette.surface]
            : const <Color>[Color(0xFFFFFDF9), Color(0xFFF6F2EA)]);
    final Color pillBorder = isDark
        ? const Color(0xFFDCEBFF).withValues(alpha: 0.16)
        : (palette.isSpecial
            ? palette.housingMetallic
            : const Color(0xFFE0DDD4));

    return Container(
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        color: isDark
            ? const Color(0xFF14171D)
            : (palette.isSpecial
                ? palette.housingPrimary
                : const Color(0xFFECEAE3)),
        border: Border.all(
          color: isDark
              ? Colors.black.withValues(alpha: 0.65)
              : const Color(0xFFDAD7CE),
        ),
      ),
      child: GooeyEqualTrack(
        itemCount: 2,
        selectedIndex: activeTab,
        gap: 4.0,
        cornerRadius: 10.0,
        fillColors: pillColors,
        borderColor: pillBorder,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.35 : 0.09),
        sheenAlpha: isDark ? 0.10 : 0.45,
        shadowBlur: 5.5,
        peakSigma: 4.6,
        child: Row(
          children: <Widget>[
            buildTab(
              key: const ValueKey<String>('cat_sheet_tab_budget'),
              label: '预算详情',
              selected: activeTab == 0,
              onTap: () => onSelect(0),
            ),
            const SizedBox(width: 4),
            buildTab(
              key: const ValueKey<String>('cat_sheet_tab_details'),
              label: '分类明细',
              count: transactionCount,
              selected: activeTab == 1,
              onTap: () => onSelect(1),
            ),
          ],
        ),
      ),
    );
  }
}

class _BudgetProgressCard extends StatelessWidget {
  const _BudgetProgressCard({
    required this.manifest,
    required this.balance,
    required this.pendingForCategory,
    required this.categoryTint,
  });

  final ThemeManifest manifest;
  final CategoryBalance balance;
  final Money pendingForCategory;
  final Color categoryTint;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final bool hasEscrow = balance.unpaidEscrow.isPositive;

    final double quotaMinor = balance.quota.minorUnits.toDouble();
    final double spentRatio = quotaMinor > 0
        ? (balance.spent.minorUnits / quotaMinor).clamp(0.0, 1.0)
        : (balance.spent.isPositive ? 1.0 : 0.0);
    final double escrowRatio = quotaMinor > 0
        ? (balance.unpaidEscrow.minorUnits / quotaMinor)
            .clamp(0.0, 1.0 - spentRatio)
        : 0.0;

    final double usedPercent = quotaMinor > 0
        ? ((balance.spent.minorUnits + balance.unpaidEscrow.minorUnits) /
                quotaMinor *
                100.0)
            .clamp(0.0, 999.0)
        : 0.0;

    Widget buildMetric(String label, String value, {Color? valueColor}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: valueColor ?? palette.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _HardwareSectionCard(
      manifest: manifest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              buildMetric('月度配额', balance.quota.formatWithSymbol()),
              const SizedBox(width: 8),
              buildMetric('已支出', balance.spent.formatWithSymbol()),
              if (hasEscrow) ...<Widget>[
                const SizedBox(width: 8),
                buildMetric(
                  '待交封存',
                  balance.unpaidEscrow.formatWithSymbol(),
                  valueColor: palette.accentBlue,
                ),
              ],
              const SizedBox(width: 8),
              buildMetric(
                balance.isOverspent ? '超支' : '剩余可用',
                balance.isOverspent
                    ? '-${balance.overspendAmount.formatWithSymbol()}'
                    : balance.remaining.formatWithSymbol(),
                valueColor: balance.isOverspent ? palette.overspendRed : null,
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Stacked progress bar: spent + hatched frosted escrow
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: SizedBox(
              height: 13,
              child: CustomPaint(
                painter: _StackedBudgetBarPainter(
                  isDark: isDark,
                  spentRatio: spentRatio,
                  escrowRatio: escrowRatio,
                  spentColor:
                      balance.isOverspent ? palette.overspendRed : categoryTint,
                  escrowColor: palette.accentBlue,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  balance.isOverspent
                      ? '已超出月预算 ${balance.overspendAmount.formatWithSymbol()}'
                      : '已占用 ${usedPercent.toStringAsFixed(1)}%${hasEscrow ? '（含待交封存）' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: balance.isOverspent
                        ? palette.overspendRed
                        : palette.textSecondary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              if (pendingForCategory.isPositive) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: palette.accentBlue
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                  ),
                  child: Text(
                    '含待记 ${pendingForCategory.formatWithSymbol()}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: palette.accentBlue,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StackedBudgetBarPainter extends CustomPainter {
  const _StackedBudgetBarPainter({
    required this.isDark,
    required this.spentRatio,
    required this.escrowRatio,
    required this.spentColor,
    required this.escrowColor,
  });

  final bool isDark;
  final double spentRatio;
  final double escrowRatio;
  final Color spentColor;
  final Color escrowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect fullRect = Offset.zero & size;

    // Recessed track background.
    final Paint trackPaint = Paint()
      ..color = isDark ? const Color(0xFF14171D) : const Color(0xFFECEAE3);
    canvas.drawRect(fullRect, trackPaint);

    // Spent fill segment.
    final double spentWidth = size.width * spentRatio;
    if (spentWidth > 0.5) {
      final Rect spentRect = Rect.fromLTWH(0, 0, spentWidth, size.height);
      final Paint spentPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color.lerp(spentColor, Colors.white, isDark ? 0.14 : 0.22)!,
            spentColor,
          ],
        ).createShader(spentRect);
      canvas.drawRect(spentRect, spentPaint);
    }

    // Hatched frosted escrow segment.
    final double escrowWidth = size.width * escrowRatio;
    if (escrowWidth > 0.5) {
      final Rect escrowRect = Rect.fromLTWH(
        spentWidth,
        0,
        escrowWidth,
        size.height,
      );
      final Paint frostBase = Paint()
        ..color = escrowColor.withValues(alpha: isDark ? 0.28 : 0.24);
      canvas.drawRect(escrowRect, frostBase);

      canvas.save();
      canvas.clipRect(escrowRect);
      final Paint hatchPaint = Paint()
        ..color = Colors.white.withValues(alpha: isDark ? 0.36 : 0.70)
        ..strokeWidth = 1.6;
      const double step = 6.5;
      for (double x = escrowRect.left - size.height;
          x < escrowRect.right + size.height;
          x += step) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          hatchPaint,
        );
      }
      canvas.restore();
    }

    // Subtle recessed top groove shadow.
    final Paint topShade = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Colors.black.withValues(alpha: isDark ? 0.38 : 0.10),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, 4));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 4), topShade);
  }

  @override
  bool shouldRepaint(_StackedBudgetBarPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.spentRatio != spentRatio ||
        oldDelegate.escrowRatio != escrowRatio ||
        oldDelegate.spentColor != spentColor ||
        oldDelegate.escrowColor != escrowColor;
  }
}

class _HardwareSectionCard extends StatelessWidget {
  const _HardwareSectionCard({
    required this.manifest,
    required this.child,
    this.highlightBorderColor,
  });

  final ThemeManifest manifest;
  final Widget child;
  final Color? highlightBorderColor;

  @override
  Widget build(BuildContext context) {
    final bool isDark = manifest.isDark;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: isDark ? const Color(0xFF1A1D23) : const Color(0xFFFFFDF9),
        border: Border.all(
          color: highlightBorderColor ??
              (isDark
                  ? const Color(0xFFDCEBFF).withValues(alpha: 0.10)
                  : const Color(0xFFE0DDD4)),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _SmallStepButton extends StatelessWidget {
  const _SmallStepButton({
    required this.manifest,
    required this.icon,
    required this.onTap,
    super.key,
  });

  final ThemeManifest manifest;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool isDark = manifest.isDark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: isDark ? const Color(0xFF232730) : const Color(0xFFECEAE3),
          border: Border.all(
            color: isDark
                ? const Color(0xFFDCEBFF).withValues(alpha: 0.12)
                : const Color(0xFFD8D5CC),
          ),
        ),
        child: Icon(
          icon,
          size: 16,
          color: manifest.palette.textPrimary,
        ),
      ),
    );
  }
}

class _PrimaryActionButton extends StatefulWidget {
  const _PrimaryActionButton({
    required this.manifest,
    required this.accentColor,
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final ThemeManifest manifest;
  final Color accentColor;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_PrimaryActionButton> createState() => _PrimaryActionButtonState();
}

class _PrimaryActionButtonState extends State<_PrimaryActionButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool isDark = widget.manifest.isDark;
    final Color top = Color.lerp(
      widget.accentColor,
      Colors.white,
      _pressed ? 0.04 : 0.16,
    )!;
    final Color bottom = Color.lerp(
      widget.accentColor,
      const Color(0xFF0A245E),
      _pressed ? 0.34 : 0.24,
    )!;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 85),
        height: 46,
        transformAlignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(0.0, _pressed ? 1.8 : 0.0, 0.0, 1.0)
          ..scaleByDouble(
            _pressed ? 0.97 : 1.0,
            _pressed ? 0.97 : 1.0,
            1.0,
            1.0,
          ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[top, widget.accentColor, bottom],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.26 : 0.42),
          ),
          boxShadow: _pressed
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  BoxShadow(
                    color: widget.accentColor.withValues(
                      alpha: isDark ? 0.42 : 0.34,
                    ),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                    spreadRadius: -2,
                  ),
                ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(widget.icon, size: 17, color: Colors.white),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: Colors.white,
                  fontFeatures: <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
