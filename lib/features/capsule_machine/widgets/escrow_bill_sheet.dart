import 'dart:async';

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/domain/models/fixed_bill.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Presents the lightweight Fixed-Bill Escrow floating detail card for a
/// category tube's frosted escrow block.
Future<void> showEscrowBillSheet(
  BuildContext context, {
  required String categoryId,
  required ValueChanged<String> onMarkPaid,
  VoidCallback? onOpenCategoryDetails,
}) {
  return showCapsuleModalBottomSheet<void>(
    context: context,
    constraints: const BoxConstraints(maxWidth: 440),
    builder: (BuildContext sheetContext) {
      return EscrowBillSheet(
        categoryId: categoryId,
        onMarkPaid: onMarkPaid,
        onOpenCategoryDetails: onOpenCategoryDetails,
      );
    },
  );
}

/// Lightweight tactile floating card displaying unpaid fixed-bill escrow
/// details and a single decisive 「已支付」 action to unseal the escrow block.
class EscrowBillSheet extends ConsumerWidget {
  /// Creates an [EscrowBillSheet].
  const EscrowBillSheet({
    required this.categoryId,
    required this.onMarkPaid,
    super.key,
    this.onOpenCategoryDetails,
  });

  /// Target budget category identifier in the active monthly ledger.
  final String categoryId;

  /// Invoked after dismissing the sheet when the user taps 「已支付」.
  final ValueChanged<String> onMarkPaid;

  /// Optional callback to open the full 2-tab category budget detail sheet.
  final VoidCallback? onOpenCategoryDetails;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final Stage1MachineState machineState =
        ref.watch(stage1MachineControllerProvider);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final Color cardBg = palette.isSpecial
        ? palette.surface
        : (isDark ? const Color(0xFF1A1D23) : const Color(0xFFFFFDF9));
    final Color insetBg = palette.isSpecial
        ? palette.housingPrimary
        : (isDark ? const Color(0xFF232730) : const Color(0xFFECEAE3));
    final Color primaryInk = palette.isSpecial
        ? palette.textPrimary
        : (isDark ? palette.textPrimary : const Color(0xFF242622));
    final Color secondaryInk = palette.isSpecial
        ? palette.textSecondary
        : (isDark ? palette.textSecondary : const Color(0xFF666B70));
    final Color borderHairline = palette.isSpecial
        ? palette.housingMetallic.withValues(alpha: isDark ? 0.55 : 0.80)
        : (isDark
            ? const Color(0xFFDCEBFF).withValues(alpha: 0.12)
            : const Color(0xFFE0DDD4));
    final Color sealGreen = palette.isSpecial
        ? palette.successGreen
        : (isDark ? const Color(0xFF34AD86) : const Color(0xFF238465));

    final BudgetCategory? category = machineState.categoryById(categoryId);
    final List<FixedBill> allBills =
        machineState.fixedBillsForCategory(categoryId);
    final List<FixedBill> unpaidBills = allBills
        .where((FixedBill bill) => !bill.isPaid)
        .toList(growable: false);
    final Money unpaidTotal = unpaidBills.fold<Money>(
      Money.zero,
      (Money sum, FixedBill bill) => sum + bill.amount,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Container(
          decoration: palette.isSpecial
              ? finishModalSheetDecoration(
                  palette,
                  isDark: isDark,
                  borderRadius: BorderRadius.circular(24),
                  fullBorder: true,
                )
              : BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: borderHairline),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.56 : 0.16),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                      spreadRadius: -4,
                    ),
                    if (!isDark)
                      BoxShadow(
                        color: Colors.white.withValues(alpha: 0.85),
                        blurRadius: 1,
                        offset: const Offset(0, 1),
                      ),
                  ],
                ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              child: category == null
                  ? _buildMissingState(
                      context,
                      primaryInk: primaryInk,
                      secondaryInk: secondaryInk,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        // Tactile drag handle
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFFDCEBFF)
                                      .withValues(alpha: 0.18)
                                  : const Color(0xFFB5B2A8)
                                      .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Header: CategoryBadge + Category Name + Status Pill
                        Row(
                          children: <Widget>[
                            CategoryBadge.fromCategory(
                              manifest: manifest,
                              category: category,
                              size: 40,
                              highlighted: true,
                            ),
                            const SizedBox(width: 11),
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
                                      letterSpacing: -0.2,
                                      color: primaryInk,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(7),
                                      color: unpaidBills.isNotEmpty
                                          ? palette.accentBlue.withValues(
                                              alpha: isDark ? 0.20 : 0.12,
                                            )
                                          : sealGreen.withValues(
                                              alpha: isDark ? 0.20 : 0.12,
                                            ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Icon(
                                          unpaidBills.isNotEmpty
                                              ? Icons.lock_clock_rounded
                                              : Icons.check_circle_rounded,
                                          size: 12,
                                          color: unpaidBills.isNotEmpty
                                              ? palette.accentBlue
                                              : sealGreen,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          unpaidBills.isNotEmpty
                                              ? '封存中 · 已预扣'
                                              : '已支付 · 封存解除',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: unpaidBills.isNotEmpty
                                                ? palette.accentBlue
                                                : sealGreen,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => Navigator.of(context).pop(),
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: insetBg,
                                  border: Border.all(
                                    color: borderHairline,
                                    width: 0.9,
                                  ),
                                ),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: secondaryInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 15),

                        // Unpaid fixed bill details list
                        if (unpaidBills.isNotEmpty) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: insetBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: borderHairline,
                                width: 0.85,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                for (int i = 0;
                                    i < unpaidBills.length;
                                    i++) ...<Widget>[
                                  _EscrowBillRow(
                                    bill: unpaidBills[i],
                                    primaryInk: primaryInk,
                                    secondaryInk: secondaryInk,
                                  ),
                                  if (i < unpaidBills.length - 1) ...<Widget>[
                                    const SizedBox(height: 9),
                                    Divider(
                                      height: 1,
                                      thickness: 0.8,
                                      color: borderHairline,
                                    ),
                                    const SizedBox(height: 9),
                                  ],
                                ],
                                if (unpaidBills.length > 1) ...<Widget>[
                                  const SizedBox(height: 10),
                                  Divider(
                                    height: 1,
                                    thickness: 0.8,
                                    color: borderHairline,
                                  ),
                                  const SizedBox(height: 9),
                                  Row(
                                    children: <Widget>[
                                      Text(
                                        '本次解除封存合计',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: secondaryInk,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        unpaidTotal.formatWithSymbol(),
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: primaryInk,
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 11),
                        ] else ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 16,
                            ),
                            decoration: BoxDecoration(
                              color: insetBg,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  Icons.verified_rounded,
                                  size: 18,
                                  color: sealGreen,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    '该分类本月固定账单已全部解除封存',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: primaryInk,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 11),
                        ],

                        // Calm informational banner
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF232730)
                                    .withValues(alpha: 0.72)
                                : (palette.isSpecial
                                    ? palette.surfaceElevated
                                    : const Color(0xFFF5F4F0)),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: borderHairline,
                              width: 0.75,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.only(top: 1.5),
                                child: Icon(
                                  Icons.info_outline_rounded,
                                  size: 14.5,
                                  color: secondaryInk,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '该笔固定账单已从本月预算预先扣留，标记已支付仅解除封存状态，不会再次扣除『还能花』余额',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.45,
                                    fontWeight: FontWeight.w500,
                                    color: secondaryInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Primary action button: 「已支付」
                        if (unpaidBills.isNotEmpty)
                          _EscrowPayButton(
                            key: ValueKey<String>(
                              'escrow_pay_button_$categoryId',
                            ),
                            accentColor: sealGreen,
                            isDark: isDark,
                            label: '已支付',
                            onTap: () {
                              unawaited(HapticFeedback.mediumImpact());
                              Navigator.of(context).pop();
                              onMarkPaid(categoryId);
                            },
                          ),

                        // Subtle secondary text button
                        if (onOpenCategoryDetails != null) ...<Widget>[
                          const SizedBox(height: 8),
                          Center(
                            child: GestureDetector(
                              key: ValueKey<String>(
                                'escrow_open_category_$categoryId',
                              ),
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                unawaited(HapticFeedback.selectionClick());
                                Navigator.of(context).pop();
                                onOpenCategoryDetails?.call();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      '查看完整分类预算',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: secondaryInk,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 15,
                                      color: secondaryInk,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMissingState(
    BuildContext context, {
    required Color primaryInk,
    required Color secondaryInk,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '未找到对应封存分类',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: primaryInk,
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              '关闭',
              style: TextStyle(color: secondaryInk),
            ),
          ),
        ],
      ),
    );
  }
}

class _EscrowBillRow extends StatelessWidget {
  const _EscrowBillRow({
    required this.bill,
    required this.primaryInk,
    required this.secondaryInk,
  });

  final FixedBill bill;
  final Color primaryInk;
  final Color secondaryInk;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                bill.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: primaryInk,
                ),
              ),
              if (bill.dueDay != null) ...<Widget>[
                const SizedBox(height: 2.5),
                Text(
                  '每月${bill.dueDay}日到期',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: secondaryInk,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          bill.amount.formatWithSymbol(),
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: primaryInk,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}

class _EscrowPayButton extends StatefulWidget {
  const _EscrowPayButton({
    required this.accentColor,
    required this.isDark,
    required this.label,
    required this.onTap,
    super.key,
  });

  final Color accentColor;
  final bool isDark;
  final String label;
  final VoidCallback onTap;

  @override
  State<_EscrowPayButton> createState() => _EscrowPayButtonState();
}

class _EscrowPayButtonState extends State<_EscrowPayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color top = Color.lerp(
      widget.accentColor,
      Colors.white,
      _pressed ? 0.03 : 0.14,
    )!;
    final Color bottom = Color.lerp(
      widget.accentColor,
      const Color(0xFF0E3D2E),
      _pressed ? 0.28 : 0.18,
    )!;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 85),
        height: 48,
        transformAlignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(0.0, _pressed ? 1.6 : 0.0, 0.0, 1.0)
          ..scaleByDouble(
            _pressed ? 0.975 : 1.0,
            _pressed ? 0.975 : 1.0,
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
            color: Colors.white.withValues(alpha: widget.isDark ? 0.22 : 0.36),
          ),
          boxShadow: _pressed
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  BoxShadow(
                    color: widget.accentColor.withValues(
                      alpha: widget.isDark ? 0.38 : 0.28,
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
            const Icon(
              Icons.check_circle_outline_rounded,
              size: 18,
              color: Colors.white,
            ),
            const SizedBox(width: 7),
            Text(
              widget.label,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
