import 'dart:async';

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/domain/models/monthly_budget_snapshot.dart';
import 'package:capsule_ledger/features/capsule_machine/audio/capsule_sound_engine.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/dashed_receipt_divider.dart';
import 'package:capsule_ledger/shared/widgets/gooey_selection_track.dart';
import 'package:capsule_ledger/shared/widgets/ink_drop_theme_flip.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// ④ 设置页 — Theme finish picker, monthly total budget & 6-tube category
/// configuration, and fixed-bill escrow management.
class SettingsPage extends ConsumerStatefulWidget {
  /// Creates a [SettingsPage].
  const SettingsPage({
    super.key,
    this.isVisible = true,
    this.onSettleFixedBill,
    this.onSelectFinish,
    this.onToggleTheme,
  });

  /// Whether this tab is currently visible in the host `IndexedStack`.
  final bool isVisible;

  /// Optional custom handler for settling an unpaid fixed bill by ID so the
  /// machine stage can play its escrow unseal cascade if active.
  final ValueChanged<String>? onSettleFixedBill;

  /// Optional callback invoked when the user selects a new material finish so
  /// the host shell can play the center-out radial theme transition.
  final ValueChanged<HousingFinish>? onSelectFinish;

  /// Optional callback invoked with the top-right theme button's global center
  /// to trigger the Ink Drop Circular Theme Flip transition.
  final ValueChanged<Offset>? onToggleTheme;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  Widget? _cachedBuiltTree;

  void _showFeedback(String message) {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) {
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 2200),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _handleSelectFinish(HousingFinish finish) {
    unawaited(HapticFeedback.selectionClick());
    if (widget.onSelectFinish != null) {
      widget.onSelectFinish!(finish);
    } else {
      unawaited(ref.read(activeThemeProvider.notifier).selectFinish(finish));
    }
  }

  void _handleSettleBill(FixedBill bill) {
    unawaited(HapticFeedback.mediumImpact());
    if (widget.onSettleFixedBill != null) {
      widget.onSettleFixedBill!(bill.id);
    } else {
      ref.read(stage1MachineControllerProvider.notifier).settleFixedBillById(
            bill.id,
            bumpRevision: true,
          );
    }
    _showFeedback('账单已支付「${bill.title}」${bill.amount.formatWithSymbol()}');
  }

  Future<void> _openMonthlyBudgetEditor(MonthlyBudgetSnapshot snapshot) async {
    unawaited(HapticFeedback.selectionClick());
    final Money? updated = await showModalBottomSheet<Money>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return _MonthlyBudgetEditorSheet(snapshot: snapshot);
      },
    );
    if (updated != null && mounted) {
      _showFeedback(
        '已将 ${snapshot.month}月总预算调整为 ${updated.formatWithSymbol()}',
      );
    }
  }

  Future<void> _openCategoryEditor(BudgetCategory category) {
    unawaited(HapticFeedback.selectionClick());
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return _CategoryEditorSheet(category: category);
      },
    );
  }

  Future<void> _openFixedBillEditor({FixedBill? existing}) {
    unawaited(HapticFeedback.selectionClick());
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return _FixedBillEditorSheet(existing: existing);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isVisible) {
      return _cachedBuiltTree ?? const SizedBox.shrink();
    }
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final bool soundEnabled = ref.watch(soundEffectsEnabledProvider);
    final ({
      MonthlyBudgetSnapshot activeSnapshot,
      DateTime referenceDate,
    }) committed = ref.watch(
      stage1MachineControllerProvider.select(
        (Stage1MachineState s) => (
          activeSnapshot: s.activeSnapshot,
          referenceDate: s.referenceDate,
        ),
      ),
    );
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final MonthlyBudgetSnapshot snapshot = committed.activeSnapshot;
    final List<BudgetCategory> categories = snapshot.categories;
    final Map<String, BudgetCategory> categoryMap = <String, BudgetCategory>{
      for (final BudgetCategory cat in categories) cat.id: cat,
    };
    final bool canPop = Navigator.of(context).canPop();
    final bool isCompact = MediaQuery.sizeOf(context).height < 730.0;

    return _cachedBuiltTree = Scaffold(
      backgroundColor: palette.isSpecial && !canPop
          ? Colors.transparent
          : palette.background,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (palette.isSpecial && canPop) MaterialBackdrop(palette: palette),
          SafeArea(
            bottom: canPop,
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Top bar (aligned with Home header metrics)
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 10 : 12,
                isCompact ? 4 : 8,
                isCompact ? 10 : 12,
                10,
              ),
              child: Row(
                children: <Widget>[
                  if (canPop) ...<Widget>[
                    SizedBox(
                      width: isCompact ? 30 : 32,
                      height: isCompact ? 30 : 32,
                      child: IconButton(
                        key: const ValueKey<String>('settings_back_button'),
                        tooltip: '返回',
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        style: IconButton.styleFrom(
                          backgroundColor: isDark
                              ? palette.surfaceElevated
                              : palette.housingPrimary,
                          foregroundColor: palette.textPrimary,
                          side: BorderSide(
                            color: palette.housingMetallic.withValues(
                              alpha: isDark ? 0.45 : 0.70,
                            ),
                            width: 0.75,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      '设置',
                      style: TextStyle(
                        fontSize: isCompact ? 16 : 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: palette.housingMetallic
                            .withValues(alpha: isDark ? 0.45 : 0.72),
                        width: 0.85,
                      ),
                    ),
                    child: Text(
                      snapshot.year == committed.referenceDate.year
                          ? '${snapshot.month}月配置'
                          : '${snapshot.year}年${snapshot.month}月配置',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                  if (widget.onToggleTheme != null) ...<Widget>[
                    const SizedBox(width: 6),
                    InkThemeToggleButton(
                      key: const ValueKey<String>(
                        'settings_theme_toggle_button',
                      ),
                      manifest: manifest,
                      size: isCompact ? 30 : 32,
                      onToggleFromOrigin: widget.onToggleTheme!,
                    ),
                  ],
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 48),
                children: <Widget>[
                  // ===========================================================
                  // Section 1: 外观与手感 (3 大材质预览卡 + 机械音效)
                  // ===========================================================
                  _SettingsSectionCard(
                    manifest: manifest,
                    title: '外观与手感',
                    icon: Icons.palette_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        // 3 equal material finish preview cards with sticky gooey selector
                        GooeyEqualTrack(
                          key: const ValueKey<String>(
                            'settings_theme_gooey_track',
                          ),
                          itemCount: 3,
                          selectedIndex: switch (palette.finish) {
                            HousingFinish.original => 0,
                            HousingFinish.silver => 1,
                            HousingFinish.crystal => 2,
                          },
                          gap: 8.0,
                          cornerRadius: 14.0,
                          borderWidth: 1.55,
                          peakSigma: 6.0,
                          fillColors: <Color>[
                            (isDark
                                    ? palette.successGreen
                                    : const Color(0xFF238465))
                                .withValues(alpha: isDark ? 0.24 : 0.13),
                            (isDark
                                    ? palette.successGreen
                                    : const Color(0xFF238465))
                                .withValues(alpha: isDark ? 0.14 : 0.07),
                          ],
                          borderColor: isDark
                              ? palette.successGreen
                              : const Color(0xFF238465),
                          shadowColor: (isDark
                                  ? palette.successGreen
                                  : const Color(0xFF238465))
                              .withValues(alpha: isDark ? 0.24 : 0.12),
                          sheenAlpha: isDark ? 0.10 : 0.24,
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: _ThemeOptionCard(
                                  key: const ValueKey<String>(
                                    'settings_theme_original',
                                  ),
                                  title: isDark ? '石墨黑机械' : '奶油白陶瓷',
                                  previewManifest:
                                      BuiltInThemeManifests.manifestFor(
                                    HousingFinish.original,
                                    manifest.brightness,
                                  ),
                                  selected:
                                      palette.finish == HousingFinish.original,
                                  activeManifest: manifest,
                                  onTap: () => _handleSelectFinish(
                                    HousingFinish.original,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _ThemeOptionCard(
                                  key: const ValueKey<String>(
                                    'settings_theme_silver',
                                  ),
                                  title: '精密银色',
                                  previewManifest:
                                      BuiltInThemeManifests.manifestFor(
                                    HousingFinish.silver,
                                    manifest.brightness,
                                  ),
                                  selected:
                                      palette.finish == HousingFinish.silver,
                                  activeManifest: manifest,
                                  onTap: () => _handleSelectFinish(
                                    HousingFinish.silver,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _ThemeOptionCard(
                                  key: const ValueKey<String>(
                                    'settings_theme_crystal',
                                  ),
                                  title: '透明水晶',
                                  previewManifest:
                                      BuiltInThemeManifests.manifestFor(
                                    HousingFinish.crystal,
                                    manifest.brightness,
                                  ),
                                  selected:
                                      palette.finish == HousingFinish.crystal,
                                  activeManifest: manifest,
                                  onTap: () => _handleSelectFinish(
                                    HousingFinish.crystal,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Standalone Mechanical Sound Toggle
                        _MechanicalSoundToggleRow(
                          manifest: manifest,
                          enabled: soundEnabled,
                          onChanged: (bool next) {
                            unawaited(HapticFeedback.selectionClick());
                            ref
                                .read(soundEffectsEnabledProvider.notifier)
                                .setEnabled(next);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ===========================================================
                  // Section 2: 预算与分类配置 (每月总预算 + 2×3 管道配额网格)
                  // ===========================================================
                  _SettingsSectionCard(
                    manifest: manifest,
                    title: '预算与分类配置',
                    icon: Icons.view_column_rounded,
                    trailing: TextButton.icon(
                      key: const ValueKey<String>(
                        'settings_edit_monthly_budget',
                      ),
                      onPressed: () =>
                          unawaited(_openMonthlyBudgetEditor(snapshot)),
                      style: TextButton.styleFrom(
                        foregroundColor: palette.accentBlue,
                        backgroundColor: palette.accentBlue
                            .withValues(alpha: isDark ? 0.16 : 0.10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 14),
                      label: const Text(
                        '设置月预算',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        _MonthlyBudgetSummaryCard(
                          manifest: manifest,
                          month: snapshot.month,
                          totalBudget: snapshot.totalBudget,
                          onTap: () =>
                              unawaited(_openMonthlyBudgetEditor(snapshot)),
                        ),
                        const SizedBox(height: 10),
                        for (int rowIndex = 0;
                            rowIndex < categories.length;
                            rowIndex += 2) ...<Widget>[
                          if (rowIndex > 0) const SizedBox(height: 9),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: _CategoryQuotaTile(
                                  manifest: manifest,
                                  category: categories[rowIndex],
                                  step: controller.quickStepForCategory(
                                    categories[rowIndex].id,
                                  ),
                                  totalBudget: snapshot.totalBudget,
                                  onTap: () => unawaited(
                                    _openCategoryEditor(categories[rowIndex]),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                              if (rowIndex + 1 < categories.length)
                                Expanded(
                                  child: _CategoryQuotaTile(
                                    manifest: manifest,
                                    category: categories[rowIndex + 1],
                                    step: controller.quickStepForCategory(
                                      categories[rowIndex + 1].id,
                                    ),
                                    totalBudget: snapshot.totalBudget,
                                    onTap: () => unawaited(
                                      _openCategoryEditor(
                                        categories[rowIndex + 1],
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const Expanded(child: SizedBox.shrink()),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ===========================================================
                  // Section 3: 固定账单管理 (封存票据样式 & 统一「已支付」)
                  // ===========================================================
                  _SettingsSectionCard(
                    manifest: manifest,
                    title: '固定账单管理',
                    icon: Icons.lock_outline_rounded,
                    trailing: TextButton.icon(
                      key: const ValueKey<String>('settings_add_fixed_bill'),
                      onPressed: () => unawaited(_openFixedBillEditor()),
                      style: TextButton.styleFrom(
                        foregroundColor: palette.accentBlue,
                        backgroundColor: palette.accentBlue
                            .withValues(alpha: isDark ? 0.16 : 0.10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 15),
                      label: const Text(
                        '新增固定账单',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    child: snapshot.fixedBills.isEmpty
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 18,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? palette.housingPrimary
                                  : palette.surfaceElevated,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: palette.housingMetallic.withValues(
                                  alpha: isDark ? 0.40 : 0.65,
                                ),
                                width: 0.75,
                              ),
                            ),
                            child: Text(
                              '暂无固定账单',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.textSecondary,
                              ),
                            ),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? palette.housingPrimary
                                      .withValues(alpha: 0.78)
                                  : palette.surfaceElevated
                                      .withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: palette.housingMetallic.withValues(
                                  alpha: isDark ? 0.42 : 0.68,
                                ),
                                width: 0.8,
                              ),
                            ),
                            child: Column(
                              children: List<Widget>.generate(
                                snapshot.fixedBills.length,
                                (int index) {
                                  final FixedBill bill =
                                      snapshot.fixedBills[index];
                                  final BudgetCategory? cat =
                                      categoryMap[bill.categoryId];
                                  final bool isLast =
                                      index == snapshot.fixedBills.length - 1;
                                  final Color paidGreen = palette.successGreen;

                                  return Column(
                                    children: <Widget>[
                                      InkWell(
                                        key: ValueKey<String>(
                                          'settings_bill_${bill.id}',
                                        ),
                                        borderRadius: BorderRadius.vertical(
                                          top: index == 0
                                              ? const Radius.circular(13)
                                              : Radius.zero,
                                          bottom: isLast
                                              ? const Radius.circular(13)
                                              : Radius.zero,
                                        ),
                                        onTap: () => unawaited(
                                          _openFixedBillEditor(existing: bill),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                            vertical: 10,
                                          ),
                                          child: Row(
                                            children: <Widget>[
                                              if (cat != null)
                                                CategoryBadge.fromCategory(
                                                  manifest: manifest,
                                                  category: cat,
                                                  size: 32,
                                                )
                                              else
                                                CategoryBadge(
                                                  manifest: manifest,
                                                  colorKey: CapsuleColorKey.sky,
                                                  iconKey: 'daily',
                                                  size: 32,
                                                ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: <Widget>[
                                                    Row(
                                                      children: <Widget>[
                                                        Flexible(
                                                          child: Text(
                                                            bill.title,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 13.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: palette
                                                                  .textPrimary,
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 6,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 6,
                                                            vertical: 1.5,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: bill.isPaid
                                                                ? paidGreen
                                                                    .withValues(
                                                                    alpha: isDark
                                                                        ? 0.22
                                                                        : 0.12,
                                                                  )
                                                                : palette
                                                                    .surface,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                              5,
                                                            ),
                                                            border: Border.all(
                                                              color: bill.isPaid
                                                                  ? paidGreen
                                                                      .withValues(
                                                                      alpha: isDark
                                                                          ? 0.45
                                                                          : 0.30,
                                                                    )
                                                                  : palette
                                                                      .housingMetallic
                                                                      .withValues(
                                                                      alpha: isDark
                                                                          ? 0.50
                                                                          : 0.78,
                                                                    ),
                                                              width: 0.7,
                                                            ),
                                                          ),
                                                          child: Text(
                                                            bill.isPaid
                                                                ? '已支付'
                                                                : '待交封存',
                                                            style: TextStyle(
                                                              fontSize: 9.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: bill.isPaid
                                                                  ? paidGreen
                                                                  : palette
                                                                      .textSecondary,
                                                            ),
                                                          ),
                                                        ),
                                                        if (bill
                                                            .autoRenew) ...<Widget>[
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Container(
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                              horizontal: 5.5,
                                                              vertical: 1.5,
                                                            ),
                                                            decoration:
                                                                BoxDecoration(
                                                              color: palette
                                                                  .housingMetallic
                                                                  .withValues(
                                                                alpha: isDark
                                                                    ? 0.34
                                                                    : 0.42,
                                                              ),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                5,
                                                              ),
                                                            ),
                                                            child: Text(
                                                              '每月续期',
                                                              style: TextStyle(
                                                                fontSize: 9.0,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: palette
                                                                    .textSecondary,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2.5),
                                                    Text(
                                                      '${cat?.name ?? '未分类'}'
                                                      '${bill.dueDay != null ? ' · 每月 ${bill.dueDay} 日' : ''}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: palette
                                                            .textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: <Widget>[
                                                  Text(
                                                    bill.amount
                                                        .formatWithSymbol(),
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontFeatures: const <FontFeature>[
                                                        FontFeature
                                                            .tabularFigures(),
                                                      ],
                                                      color: bill.isPaid
                                                          ? palette
                                                              .textSecondary
                                                          : palette.textPrimary,
                                                    ),
                                                  ),
                                                  if (!bill.isPaid) ...<Widget>[
                                                    const SizedBox(height: 4),
                                                    GestureDetector(
                                                      key: ValueKey<String>(
                                                        'settings_settle_bill_${bill.id}',
                                                      ),
                                                      behavior: HitTestBehavior
                                                          .opaque,
                                                      onTap: () =>
                                                          _handleSettleBill(
                                                        bill,
                                                      ),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                          vertical: 3.5,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: paidGreen,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(7),
                                                        ),
                                                        child: const Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: <Widget>[
                                                            Icon(
                                                              Icons
                                                                  .check_rounded,
                                                              size: 11.5,
                                                              color:
                                                                  Colors.white,
                                                            ),
                                                            SizedBox(
                                                              width: 2.5,
                                                            ),
                                                            Text(
                                                              '已支付',
                                                              style: TextStyle(
                                                                fontSize: 10.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: Colors
                                                                    .white,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!isLast)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                          ),
                                          child: DashedReceiptDivider(
                                            color: palette.housingMetallic
                                                .withValues(
                                              alpha: isDark ? 0.45 : 0.72,
                                            ),
                                            dashWidth: 4.0,
                                            strokeWidth: 0.85,
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
        ],
      ),
    );
  }
}

class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({
    required this.manifest,
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  final ThemeManifest manifest;
  final String title;
  final IconData icon;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final content = Container(
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 15),
      decoration: palette.isSpecial
          ? null
          : BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: palette.housingMetallic
                    .withValues(alpha: isDark ? 0.44 : 0.68),
                width: 0.85,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color:
                      isDark ? palette.surfaceElevated : palette.housingPrimary,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: palette.housingMetallic.withValues(
                      alpha: isDark ? 0.55 : 0.80,
                    ),
                    width: 0.75,
                  ),
                ),
                child: Icon(icon, size: 14, color: palette.textPrimary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 11),
          child,
        ],
      ),
    );
    return palette.isSpecial
        ? FinishPanel(
            palette: palette,
            radius: 18,
            child: content,
          )
        : content;
  }
}

class _ThemeOptionCard extends StatelessWidget {
  const _ThemeOptionCard({
    required this.title,
    required this.previewManifest,
    required this.selected,
    required this.activeManifest,
    required this.onTap,
    super.key,
  });

  final String title;
  final ThemeManifest previewManifest;
  final bool selected;
  final ThemeManifest activeManifest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette activePalette = activeManifest.palette;
    final ThemePalette previewPalette = previewManifest.palette;
    final bool isDarkActive = activeManifest.isDark;
    final bool isPreviewDark = previewManifest.isDark;
    const Color activeIndicatorGreen = Color(0xFF238465);
    final Color frameAccent =
        isDarkActive ? activePalette.successGreen : activeIndicatorGreen;

    final Widget miniChassisInner = Container(
      height: 46,
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 5),
      decoration: previewPalette.isSpecial
          ? null
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isPreviewDark
                    ? const <Color>[Color(0xFF222630), Color(0xFF171A21)]
                    : const <Color>[Color(0xFFFFFDF9), Color(0xFFEBE8E0)],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: previewPalette.housingMetallic.withValues(
                  alpha: isPreviewDark ? 0.62 : 0.82,
                ),
                width: 0.85,
              ),
            ),
      child: Column(
        children: <Widget>[
          // Mini top anodized bezel / flip-counter bar
          Container(
            height: 5,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: previewPalette.housingMetallic.withValues(
                alpha: isPreviewDark ? 0.55 : 0.72,
              ),
              borderRadius: BorderRadius.circular(2.5),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 9,
                  height: 2,
                  decoration: BoxDecoration(
                    color: previewPalette.textPrimary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
                const Spacer(),
                Container(
                  width: 2.5,
                  height: 2.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: previewPalette.accentBlue,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          // 6 mini capsule dots from this theme's capsuleColors
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: CapsuleColorKey.values.map(
                (CapsuleColorKey key) {
                  return _MiniJellyDot(
                    color: previewPalette.capsuleColorFor(key),
                    isDarkPreview: isPreviewDark,
                  );
                },
              ).toList(growable: false),
            ),
          ),
        ],
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected
              ? Colors.transparent
              : (isDarkActive
                  ? activePalette.housingPrimary
                  : activePalette.surfaceElevated),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? Colors.transparent
                : activePalette.housingMetallic
                    .withValues(alpha: isDarkActive ? 0.42 : 0.65),
            width: 0.85,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Mini stylized hardware chassis swatch + 6 capsule dots
            previewPalette.isSpecial
                ? FinishPanel(
                    palette: previewPalette,
                    radius: previewPalette.isSilver ? 8 : 10,
                    child: miniChassisInner,
                  )
                : miniChassisInner,
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: activePalette.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 13,
                  height: 13,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? frameAccent.withValues(alpha: 0.16)
                        : Colors.transparent,
                    border: Border.all(
                      color: selected
                          ? frameAccent
                          : activePalette.textSecondary.withValues(alpha: 0.38),
                      width: selected ? 1.4 : 1.1,
                    ),
                  ),
                  child: selected
                      ? Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: frameAccent,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniJellyDot extends StatelessWidget {
  const _MiniJellyDot({
    required this.color,
    required this.isDarkPreview,
  });

  final Color color;
  final bool isDarkPreview;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 9.5,
      height: 20,
      alignment: Alignment.bottomCenter,
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        color: isDarkPreview
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isDarkPreview
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.07),
          width: 0.55,
        ),
      ),
      child: Container(
        width: 7,
        height: 11,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3.5),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color.lerp(color, Colors.white, 0.36)!,
              color,
            ],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: color.withValues(alpha: isDarkPreview ? 0.45 : 0.32),
              blurRadius: 3.5,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }
}

class _MechanicalSoundToggleRow extends StatelessWidget {
  const _MechanicalSoundToggleRow({
    required this.manifest,
    required this.enabled,
    required this.onChanged,
  });

  final ThemeManifest manifest;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 7, 7, 7),
      decoration: BoxDecoration(
        color: isDark ? palette.housingPrimary : palette.surfaceElevated,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: palette.housingMetallic.withValues(
            alpha: isDark ? 0.42 : 0.66,
          ),
          width: 0.8,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: enabled
                  ? palette.successGreen.withValues(alpha: isDark ? 0.22 : 0.12)
                  : palette.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: enabled
                    ? palette.successGreen.withValues(
                        alpha: isDark ? 0.45 : 0.30,
                      )
                    : palette.housingMetallic.withValues(
                        alpha: isDark ? 0.45 : 0.70,
                      ),
                width: 0.75,
              ),
            ),
            child: Icon(
              enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              size: 15,
              color: enabled ? palette.successGreen : palette.textSecondary,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              '机械音效',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Switch.adaptive(
            key: const ValueKey<String>('settings_sound_effects_switch'),
            value: enabled,
            activeTrackColor: palette.successGreen,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _CategoryQuotaTile extends StatelessWidget {
  const _CategoryQuotaTile({
    required this.manifest,
    required this.category,
    required this.step,
    required this.totalBudget,
    required this.onTap,
  });

  final ThemeManifest manifest;
  final BudgetCategory category;
  final Money step;
  final Money totalBudget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color capsuleColor = palette.capsuleColorFor(category.colorKey);
    final double shareRatio = totalBudget.minorUnits > 0
        ? (category.quota.minorUnits / totalBudget.minorUnits).clamp(0.0, 1.0)
        : 0.0;

    return Material(
      color: isDark ? palette.housingPrimary : palette.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('settings_cat_${category.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9.5, 10, 9.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: palette.housingMetallic.withValues(
                alpha: isDark ? 0.42 : 0.66,
              ),
              width: 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Top row: badge + category name + subtle edit chevron
              Row(
                children: <Widget>[
                  CategoryBadge.fromCategory(
                    manifest: manifest,
                    category: category,
                    size: 30,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: palette.textSecondary.withValues(alpha: 0.65),
                  ),
                ],
              ),
              const SizedBox(height: 9),

              // Middle row: prominent tabular budget quota + subtle per-tap step tag
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      category.quota.formatWithSymbol(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5.5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: palette.housingMetallic.withValues(
                          alpha: isDark ? 0.40 : 0.65,
                        ),
                        width: 0.65,
                      ),
                    ),
                    child: Text(
                      '${step.formatWithSymbol()}/次',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7.5),

              // Bottom: fine 3.5px rounded progress/share bar
              Container(
                height: 3.5,
                decoration: BoxDecoration(
                  color: palette.housingMetallic.withValues(
                    alpha: isDark ? 0.35 : 0.48,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: shareRatio > 0 ? shareRatio.clamp(0.05, 1.0) : 0,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: LinearGradient(
                        colors: <Color>[
                          Color.lerp(
                            capsuleColor,
                            Colors.white,
                            isDark ? 0.18 : 0.22,
                          )!,
                          capsuleColor,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthlyBudgetSummaryCard extends StatelessWidget {
  const _MonthlyBudgetSummaryCard({
    required this.manifest,
    required this.month,
    required this.totalBudget,
    required this.onTap,
  });

  final ThemeManifest manifest;
  final int month;
  final Money totalBudget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Material(
      color: isDark ? palette.housingPrimary : palette.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey<String>('settings_monthly_budget_card'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: palette.accentBlue.withValues(alpha: isDark ? 0.42 : 0.34),
              width: 0.9,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: palette.accentBlue
                      .withValues(alpha: isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: palette.accentBlue
                        .withValues(alpha: isDark ? 0.45 : 0.28),
                    width: 0.75,
                  ),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 16,
                  color: palette.accentBlue,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$month月总预算',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                totalBudget.formatWithSymbol(),
                key: const ValueKey<String>('settings_monthly_budget_value'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: palette.textSecondary.withValues(alpha: 0.75),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Inline Monthly Total Budget Editor Sheet
// =============================================================================

class _MonthlyBudgetEditorSheet extends ConsumerStatefulWidget {
  const _MonthlyBudgetEditorSheet({
    required this.snapshot,
  });

  final MonthlyBudgetSnapshot snapshot;

  @override
  ConsumerState<_MonthlyBudgetEditorSheet> createState() =>
      _MonthlyBudgetEditorSheetState();
}

class _MonthlyBudgetEditorSheetState
    extends ConsumerState<_MonthlyBudgetEditorSheet> {
  static const List<int> _presetYuanValues = <int>[
    1500,
    2000,
    3000,
    5000,
    8000,
  ];

  late final TextEditingController _budgetController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final Money current = widget.snapshot.totalBudget;
    _budgetController = TextEditingController(
      text: current.format(
        withThousandsSeparator: false,
        forceDecimals: current.hasFraction,
      ),
    );
  }

  @override
  void dispose() {
    _budgetController.dispose();
    super.dispose();
  }

  Money? _tryParseInput() {
    final String raw = _budgetController.text.trim();
    if (raw.isEmpty) {
      return null;
    }
    try {
      final Money parsed = Money.fromDecimalString(raw);
      return parsed.isPositive ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  void _selectPreset(int yuan) {
    unawaited(HapticFeedback.selectionClick());
    final String text = yuan.toString();
    _budgetController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {
      _errorText = null;
    });
  }

  void _handleSave() {
    final Money? parsed = _tryParseInput();
    if (parsed == null) {
      setState(() {
        _errorText = '请输入大于 0 的有效月预算金额';
      });
      return;
    }
    if (parsed.minorUnits > 999999900) {
      setState(() {
        _errorText = '单月预算金额不能超过 ¥9,999,999';
      });
      return;
    }

    unawaited(HapticFeedback.mediumImpact());
    ref
        .read(stage1MachineControllerProvider.notifier)
        .setMonthlyTotalBudget(parsed);
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color recessedBg =
        isDark ? palette.housingPrimary : palette.surfaceElevated;
    final Color borderColor =
        palette.housingMetallic.withValues(alpha: isDark ? 0.48 : 0.72);
    final List<BudgetCategory> categories = widget.snapshot.categories;
    final Money previewBudget = _tryParseInput() ?? widget.snapshot.totalBudget;
    final List<Money> previewQuotas =
        Stage1MachineController.allocateMonthlyBudgetQuotas(
      categories,
      previewBudget,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        decoration: finishModalSheetDecoration(
          palette,
          isDark: isDark,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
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
                    color: palette.housingMetallic,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: palette.accentBlue
                          .withValues(alpha: isDark ? 0.20 : 0.12),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: palette.accentBlue
                            .withValues(alpha: isDark ? 0.48 : 0.30),
                      ),
                    ),
                    child: Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 19,
                      color: palette.accentBlue,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '设置 ${widget.snapshot.month}月总预算',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          '保存后按当前比例自动同步至 ${categories.length} 个分类管道',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 19,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _FieldLabel(label: '每月总预算金额 (¥)', palette: palette),
              const SizedBox(height: 6),
              _RecessedInputBox(
                recessedBg: recessedBg,
                borderColor: borderColor,
                child: TextField(
                  key: const ValueKey<String>('monthly_budget_input'),
                  controller: _budgetController,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: <TextInputFormatter>[
                    _unsignedDecimalFormatter,
                  ],
                  onChanged: (_) {
                    setState(() {
                      _errorText = null;
                    });
                  },
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                    color: palette.textPrimary,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    prefixText: '¥ ',
                    prefixStyle: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: palette.textSecondary,
                    ),
                    hintText: '例如：3000',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _FieldLabel(label: '快捷档位', palette: palette),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _presetYuanValues.map((int yuan) {
                  final Money presetMoney = Money(yuan * 100);
                  final bool isSelected =
                      previewBudget.minorUnits == presetMoney.minorUnits;
                  return GestureDetector(
                    key: ValueKey<String>('monthly_budget_preset_$yuan'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _selectPreset(yuan),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6.5,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? palette.accentBlue
                                .withValues(alpha: isDark ? 0.24 : 0.14)
                            : recessedBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected
                              ? palette.accentBlue
                              : borderColor.withValues(alpha: 0.72),
                          width: isSelected ? 1.3 : 0.85,
                        ),
                      ),
                      child: Text(
                        presetMoney.formatWithSymbol(),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: isSelected
                              ? palette.accentBlue
                              : palette.textPrimary,
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
              if (categories.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                _FieldLabel(label: '各管道同步分配预览', palette: palette),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: recessedBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor, width: 0.85),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: List<Widget>.generate(
                      categories.length,
                      (int index) {
                        final BudgetCategory cat = categories[index];
                        final Color dotColor =
                            palette.capsuleColorFor(cat.colorKey);
                        final Money quota = previewQuotas[index];
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${cat.name} ${quota.formatWithSymbol()}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                                color: palette.textPrimary,
                              ),
                            ),
                          ],
                        );
                      },
                      growable: false,
                    ),
                  ),
                ),
              ],
              if (_errorText != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.overspendRed,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                key: const ValueKey<String>('monthly_budget_save_button'),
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
                  '保存每月总预算',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Inline Category Editor Sheet
// =============================================================================

final RegExp _unsignedDecimalPattern = RegExp(r'^\d*\.?\d{0,2}$');

final TextInputFormatter _unsignedDecimalFormatter =
    TextInputFormatter.withFunction(
  (TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.isEmpty ||
        _unsignedDecimalPattern.hasMatch(newValue.text)) {
      return newValue;
    }
    return oldValue;
  },
);

class _CategoryEditorSheet extends ConsumerStatefulWidget {
  const _CategoryEditorSheet({
    required this.category,
  });

  final BudgetCategory category;

  @override
  ConsumerState<_CategoryEditorSheet> createState() =>
      _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends ConsumerState<_CategoryEditorSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _quotaController;
  late final TextEditingController _stepController;
  late CapsuleColorKey _colorKey;
  late String _iconKey;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.category.name);
    _quotaController = TextEditingController(
      text: widget.category.quota.format(
        withThousandsSeparator: false,
        forceDecimals: widget.category.quota.hasFraction,
      ),
    );
    final Money? step = widget.category.quickDispenseStep;
    _stepController = TextEditingController(
      text: step != null
          ? step.format(
              withThousandsSeparator: false,
              forceDecimals: step.hasFraction,
            )
          : '',
    );
    _colorKey = widget.category.colorKey;
    _iconKey = widget.category.iconKey;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _quotaController.dispose();
    _stepController.dispose();
    super.dispose();
  }

  void _handleSave() {
    final String trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() {
        _errorText = '分类名称不能为空';
      });
      return;
    }

    Money parsedQuota;
    try {
      parsedQuota = Money.fromDecimalString(_quotaController.text.trim());
    } catch (_) {
      setState(() {
        _errorText = '请输入有效的月预算金额';
      });
      return;
    }
    if (parsedQuota.isNegative) {
      setState(() {
        _errorText = '月预算不能为负数';
      });
      return;
    }

    final String rawStep = _stepController.text.trim();
    Money? parsedStep;
    bool clearStep = false;
    if (rawStep.isEmpty) {
      clearStep = true;
    } else {
      try {
        parsedStep = Money.fromDecimalString(rawStep);
      } catch (_) {
        setState(() {
          _errorText = '请输入有效的旋钮步长（或留空自动推导）';
        });
        return;
      }
      if (!parsedStep.isPositive) {
        setState(() {
          _errorText = '旋钮快捷步长必须大于 0';
        });
        return;
      }
    }

    unawaited(HapticFeedback.mediumImpact());
    ref.read(stage1MachineControllerProvider.notifier).updateCategory(
          categoryId: widget.category.id,
          name: trimmedName,
          quota: parsedQuota,
          colorKey: _colorKey,
          iconKey: _iconKey,
          quickDispenseStep: parsedStep,
          clearQuickDispenseStep: clearStep,
        );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color recessedBg =
        isDark ? palette.housingPrimary : palette.surfaceElevated;
    final Color borderColor =
        palette.housingMetallic.withValues(alpha: isDark ? 0.48 : 0.72);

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
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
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
                    color: palette.housingMetallic,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  CategoryBadge(
                    manifest: manifest,
                    colorKey: _colorKey,
                    iconKey: _iconKey,
                    size: 40,
                    highlighted: true,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      '编辑分类管道',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 19,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _FieldLabel(label: '分类名称', palette: palette),
              const SizedBox(height: 6),
              _RecessedInputBox(
                recessedBg: recessedBg,
                borderColor: borderColor,
                child: TextField(
                  key: const ValueKey<String>('cat_edit_name_input'),
                  controller: _nameController,
                  maxLength: 8,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    counterText: '',
                    hintText: '例如：吃饭、水果',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _FieldLabel(label: '月预算配额 (¥)', palette: palette),
                        const SizedBox(height: 6),
                        _RecessedInputBox(
                          recessedBg: recessedBg,
                          borderColor: borderColor,
                          child: TextField(
                            key: const ValueKey<String>('cat_edit_quota_input'),
                            controller: _quotaController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: <TextInputFormatter>[
                              _unsignedDecimalFormatter,
                            ],
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: palette.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              hintText: '600',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _FieldLabel(label: '旋钮步长 (¥)', palette: palette),
                        const SizedBox(height: 6),
                        _RecessedInputBox(
                          recessedBg: recessedBg,
                          borderColor: borderColor,
                          child: TextField(
                            key: const ValueKey<String>('cat_edit_step_input'),
                            controller: _stepController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: <TextInputFormatter>[
                              _unsignedDecimalFormatter,
                            ],
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: palette.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              hintText: '留空自动',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              _FieldLabel(label: '果冻色系', palette: palette),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: CapsuleColorKey.values.map((CapsuleColorKey key) {
                  final Color swatch = palette.capsuleColorFor(key);
                  final bool isSelected = _colorKey == key;
                  return GestureDetector(
                    key: ValueKey<String>('cat_edit_color_${key.name}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      unawaited(HapticFeedback.selectionClick());
                      setState(() {
                        _colorKey = key;
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            Color.lerp(swatch, Colors.white, 0.32)!,
                            swatch,
                          ],
                        ),
                        border: Border.all(
                          color: isSelected
                              ? palette.textPrimary
                              : swatch.withValues(alpha: 0.45),
                          width: isSelected ? 2.4 : 1.0,
                        ),
                        boxShadow: isSelected
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: swatch.withValues(alpha: 0.45),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: isSelected
                          ? const Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 15),
              _FieldLabel(label: '分类图标', palette: palette),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  const double gap = 8.0;
                  final double tileW =
                      ((constraints.maxWidth - gap * 5) / 6).floorToDouble();
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: kSelectableCategoryIconKeys.map((String iconKey) {
                      final bool isSelected = _iconKey == iconKey;
                      final Color tint = palette.capsuleColorFor(_colorKey);
                      return SizedBox(
                        width: tileW,
                        height: 44,
                        child: GestureDetector(
                          key: ValueKey<String>('cat_edit_icon_$iconKey'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _iconKey = iconKey;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? tint.withValues(
                                      alpha: isDark ? 0.25 : 0.18,
                                    )
                                  : recessedBg,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isSelected
                                    ? tint
                                    : borderColor.withValues(alpha: 0.65),
                                width: isSelected ? 1.4 : 0.85,
                              ),
                            ),
                            child: Icon(
                              iconForCategoryKey(iconKey),
                              size: 20,
                              color: isSelected
                                  ? (isDark
                                      ? Color.lerp(tint, Colors.white, 0.25)
                                      : Color.lerp(
                                          tint,
                                          palette.textPrimary,
                                          0.35,
                                        ))
                                  : palette.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  );
                },
              ),
              if (_errorText != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.overspendRed,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                key: const ValueKey<String>('cat_edit_save_button'),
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
                  '保存管道配置',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Inline Fixed Bill Add / Edit Sheet
// =============================================================================

class _FixedBillEditorSheet extends ConsumerStatefulWidget {
  const _FixedBillEditorSheet({
    this.existing,
  });

  final FixedBill? existing;

  @override
  ConsumerState<_FixedBillEditorSheet> createState() =>
      _FixedBillEditorSheetState();
}

class _FixedBillEditorSheetState extends ConsumerState<_FixedBillEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _dueDayController;
  late String _categoryId;
  late bool _autoRenew;
  String? _errorText;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final Stage1MachineState machineState =
        ref.read(stage1MachineControllerProvider);
    final FixedBill? existing = widget.existing;
    _titleController = TextEditingController(text: existing?.title ?? '');
    _amountController = TextEditingController(
      text: existing != null
          ? existing.amount.format(
              withThousandsSeparator: false,
              forceDecimals: existing.amount.hasFraction,
            )
          : '',
    );
    _dueDayController = TextEditingController(
      text: existing?.dueDay?.toString() ?? '',
    );
    _categoryId = existing?.categoryId ??
        (machineState.categories.isNotEmpty
            ? machineState.categories.first.id
            : 'daily');
    _autoRenew = existing?.autoRenew ?? true;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _dueDayController.dispose();
    super.dispose();
  }

  void _handleSave() {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _errorText = '请输入固定账单名称，例如：话费宽带、视频会员';
      });
      return;
    }

    Money amount;
    try {
      amount = Money.fromDecimalString(_amountController.text.trim());
    } catch (_) {
      setState(() {
        _errorText = '请输入有效金额';
      });
      return;
    }
    if (!amount.isPositive) {
      setState(() {
        _errorText = '金额必须大于 0';
      });
      return;
    }

    int? dueDay;
    final String rawDue = _dueDayController.text.trim();
    if (rawDue.isNotEmpty) {
      final int? parsed = int.tryParse(rawDue);
      if (parsed == null || parsed < 1 || parsed > 31) {
        setState(() {
          _errorText = '扣款日需为 1–31 之间的整数';
        });
        return;
      }
      dueDay = parsed;
    }

    unawaited(HapticFeedback.mediumImpact());
    final Stage1MachineController controller =
        ref.read(stage1MachineControllerProvider.notifier);

    if (_isEditing) {
      final FixedBill updated = widget.existing!.copyWith(
        categoryId: _categoryId,
        title: title,
        amount: amount,
        dueDay: dueDay,
        clearDueDay: dueDay == null,
        autoRenew: _autoRenew,
      );
      controller.updateFixedBill(updated);
    } else {
      controller.addFixedBill(
        categoryId: _categoryId,
        title: title,
        amount: amount,
        dueDay: dueDay,
        autoRenew: _autoRenew,
      );
    }
    Navigator.of(context).pop();
  }

  void _handleDelete() {
    if (widget.existing == null) {
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    ref
        .read(stage1MachineControllerProvider.notifier)
        .deleteFixedBill(widget.existing!.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final List<BudgetCategory> categories = ref.watch(
      stage1MachineControllerProvider.select(
        (Stage1MachineState s) => s.categories,
      ),
    );
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color recessedBg =
        isDark ? palette.housingPrimary : palette.surfaceElevated;
    final Color borderColor =
        palette.housingMetallic.withValues(alpha: isDark ? 0.48 : 0.72);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        decoration: finishModalSheetDecoration(
          palette,
          isDark: isDark,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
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
                    color: palette.housingMetallic,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _isEditing ? '编辑固定账单' : '新增固定账单',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 19,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _FieldLabel(label: '归属管道', palette: palette),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  const double spacing = 8.0;
                  final double tileW =
                      ((constraints.maxWidth - spacing * 2) / 3)
                          .floorToDouble();
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: categories.map((BudgetCategory cat) {
                      final bool isSelected = cat.id == _categoryId;
                      final Color tint = palette.capsuleColorFor(cat.colorKey);
                      return SizedBox(
                        width: tileW,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _categoryId = cat.id;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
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
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isSelected
                                    ? tint
                                    : borderColor.withValues(alpha: 0.7),
                                width: isSelected ? 1.3 : 0.85,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                CategoryBadge.fromCategory(
                                  manifest: manifest,
                                  category: cat,
                                  size: 22,
                                  highlighted: isSelected,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    cat.name,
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
              const SizedBox(height: 14),
              _FieldLabel(label: '账单名称', palette: palette),
              const SizedBox(height: 6),
              _RecessedInputBox(
                recessedBg: recessedBg,
                borderColor: borderColor,
                child: TextField(
                  key: const ValueKey<String>('bill_edit_title_input'),
                  controller: _titleController,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: '例如：话费宽带、云盘会员',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _FieldLabel(label: '每月金额 (¥)', palette: palette),
                        const SizedBox(height: 6),
                        _RecessedInputBox(
                          recessedBg: recessedBg,
                          borderColor: borderColor,
                          child: TextField(
                            key: const ValueKey<String>(
                              'bill_edit_amount_input',
                            ),
                            controller: _amountController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: <TextInputFormatter>[
                              _unsignedDecimalFormatter,
                            ],
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: palette.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              hintText: '59',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _FieldLabel(label: '扣款日 (选填)', palette: palette),
                        const SizedBox(height: 6),
                        _RecessedInputBox(
                          recessedBg: recessedBg,
                          borderColor: borderColor,
                          child: TextField(
                            key: const ValueKey<String>(
                              'bill_edit_dueday_input',
                            ),
                            controller: _dueDayController,
                            keyboardType: TextInputType.number,
                            inputFormatters: <TextInputFormatter>[
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(2),
                            ],
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: palette.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              hintText: '1-31',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                decoration: BoxDecoration(
                  color: recessedBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor, width: 0.85),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '每月自动延续',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      key: const ValueKey<String>('bill_edit_autorenew_switch'),
                      value: _autoRenew,
                      activeTrackColor: palette.accentBlue,
                      onChanged: (bool next) {
                        setState(() {
                          _autoRenew = next;
                        });
                      },
                    ),
                  ],
                ),
              ),
              if (_errorText != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.overspendRed,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  if (_isEditing) ...<Widget>[
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey<String>('bill_edit_delete_button'),
                        onPressed: _handleDelete,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.overspendRed,
                          backgroundColor:
                              palette.overspendBg.withValues(alpha: 0.65),
                          side: BorderSide(
                            color: palette.overspendRed
                                .withValues(alpha: isDark ? 0.65 : 0.45),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        child: const Text(
                          '删除',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const ValueKey<String>('bill_edit_save_button'),
                      onPressed: _handleSave,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accentBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      child: Text(
                        _isEditing ? '保存账单' : '添加固定账单',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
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

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({
    required this.label,
    required this.palette,
  });

  final String label;
  final ThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: palette.textSecondary,
      ),
    );
  }
}

class _RecessedInputBox extends StatelessWidget {
  const _RecessedInputBox({
    required this.recessedBg,
    required this.borderColor,
    required this.child,
  });

  final Color recessedBg;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        color: recessedBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: child,
    );
  }
}
