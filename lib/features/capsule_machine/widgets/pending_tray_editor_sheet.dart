import 'dart:async';

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/features/capsule_machine/state/stage1_machine_controller.dart';
import 'package:capsule_ledger/shared/widgets/category_badge.dart';
import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_loader.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Presents the interactive Pending Tray Editor bottom-sheet drawer (`待记清单`),
/// allowing the user to inspect, edit (category/amount/note), delete individual
/// capsules, clear all, or commit all staged entries.
Future<void> showPendingTrayEditorSheet(
  BuildContext context, {
  required ValueChanged<String> onRemovePendingCapsule,
  required VoidCallback onClearAllPending,
  required VoidCallback onCommitAllPending,
}) {
  return showCapsuleModalBottomSheet<void>(
    context: context,
    constraints: const BoxConstraints(maxWidth: 440),
    builder: (BuildContext sheetContext) {
      return PendingTrayEditorSheet(
        onRemovePendingCapsule: onRemovePendingCapsule,
        onClearAllPending: onClearAllPending,
        onCommitAllPending: onCommitAllPending,
      );
    },
  );
}

/// Live Riverpod-backed bottom-sheet editor for staged catch-tray capsules.
class PendingTrayEditorSheet extends ConsumerStatefulWidget {
  /// Creates a [PendingTrayEditorSheet].
  const PendingTrayEditorSheet({
    required this.onRemovePendingCapsule,
    required this.onClearAllPending,
    required this.onCommitAllPending,
    super.key,
  });

  /// Invoked when the user deletes a single pending entry by `capsuleId` so
  /// both the physics tray and state remove that exact capsule.
  final ValueChanged<String> onRemovePendingCapsule;

  /// Invoked when the user taps `清空` to remove all staged capsules.
  final VoidCallback onClearAllPending;

  /// Invoked after closing the sheet when the user taps `全部记下`.
  final VoidCallback onCommitAllPending;

  @override
  ConsumerState<PendingTrayEditorSheet> createState() =>
      _PendingTrayEditorSheetState();
}

class _PendingTrayEditorSheetState
    extends ConsumerState<PendingTrayEditorSheet> {
  String? _editingCapsuleId;
  String? _draftCategoryId;
  String? _amountError;

  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController();
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _beginEditing(PendingTrayEntry entry) {
    unawaited(HapticFeedback.selectionClick());
    if (_editingCapsuleId == entry.capsuleId) {
      setState(() {
        _editingCapsuleId = null;
        _amountError = null;
      });
      return;
    }
    setState(() {
      _editingCapsuleId = entry.capsuleId;
      _draftCategoryId = entry.categoryId;
      _amountError = null;
      _amountController.text =
          entry.amount.format(withThousandsSeparator: false);
      _noteController.text = entry.note;
    });
  }

  void _cancelEditing() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _editingCapsuleId = null;
      _amountError = null;
    });
  }

  void _nudgeDraftAmount(int deltaMajor) {
    unawaited(HapticFeedback.selectionClick());
    final String raw = _amountController.text.trim();
    int currentMinor = 0;
    try {
      if (raw.isNotEmpty) {
        currentMinor = Money.fromDecimalString(raw).minorUnits;
      }
    } on FormatException {
      currentMinor = 0;
    }
    final int nextMinor =
        (currentMinor + deltaMajor * Money.minorUnitsPerMajor)
            .clamp(100, 99999900);
    setState(() {
      _amountError = null;
      _amountController.text =
          Money.fromMinor(nextMinor).format(withThousandsSeparator: false);
    });
  }

  void _saveEditing(PendingTrayEntry entry) {
    final String raw = _amountController.text.trim();
    if (raw.isEmpty) {
      setState(() => _amountError = '请输入金额');
      return;
    }
    try {
      final Money parsed = Money.fromDecimalString(raw);
      if (!parsed.isPositive) {
        setState(() => _amountError = '金额需大于 0');
        return;
      }
      if (parsed.minorUnits > 99999999) {
        setState(() => _amountError = '单笔上限 ¥999,999.99');
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      ref.read(stage1MachineControllerProvider.notifier).updatePendingEntry(
            entry.capsuleId,
            amount: parsed,
            note: _noteController.text.trim(),
            categoryId: _draftCategoryId,
          );
      setState(() {
        _editingCapsuleId = null;
        _amountError = null;
      });
    } on FormatException {
      setState(() => _amountError = '格式无效，最多两位小数');
    }
  }

  void _handleDeleteEntry(String capsuleId) {
    unawaited(HapticFeedback.selectionClick());
    if (_editingCapsuleId == capsuleId) {
      setState(() {
        _editingCapsuleId = null;
        _amountError = null;
      });
    }
    widget.onRemovePendingCapsule(capsuleId);
  }

  void _handleClearAll() {
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _editingCapsuleId = null;
      _amountError = null;
    });
    widget.onClearAllPending();
  }

  void _handleCommitAll() {
    unawaited(HapticFeedback.mediumImpact());
    Navigator.of(context).pop();
    widget.onCommitAllPending();
  }

  String _formatTime(DateTime dt) {
    final String hh = dt.hour.toString().padLeft(2, '0');
    final String mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = ref.watch(activeThemeProvider);
    final Stage1MachineState machineState =
        ref.watch(stage1MachineControllerProvider);
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    final List<PendingTrayEntry> entries = machineState.pendingTrayEntries;
    final Money total = machineState.pendingTrayTotal;
    final Size screenSize = MediaQuery.sizeOf(context);
    final double keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenSize.height * 0.86),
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
                          : palette.surface.withValues(alpha: 0.92),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      // Drag handle
                      Container(
                        width: 38,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: palette.housingMetallic.withValues(
                            alpha: isDark ? 0.75 : 0.90,
                          ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Header bar
                      Row(
                        children: <Widget>[
                          Text(
                            '待记清单',
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: isDark
                                      ? palette.surfaceElevated
                                      : palette.housingPrimary,
                                  border: Border.all(
                                    color: palette.housingMetallic.withValues(
                                      alpha: isDark ? 0.58 : 0.85,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '${entries.length} 笔 · 共 ${total.formatWithSymbol()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSecondary,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (entries.isNotEmpty) ...<Widget>[
                            GestureDetector(
                              key: const ValueKey<String>(
                                'pending_clear_all_button',
                              ),
                              behavior: HitTestBehavior.opaque,
                              onTap: _handleClearAll,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(9),
                                  color: palette.overspendBg.withValues(
                                    alpha: isDark ? 0.85 : 0.90,
                                  ),
                                  border: Border.all(
                                    color: palette.overspendRed
                                        .withValues(alpha: 0.40),
                                  ),
                                ),
                                child: Text(
                                  '清空',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: palette.overspendRed,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(context).pop(),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark
                                    ? palette.surfaceElevated
                                    : palette.housingPrimary,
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
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: entries.isEmpty
                      ? _buildEmptyState(manifest)
                      : SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: entries.map((PendingTrayEntry entry) {
                              final BudgetCategory? matchedCategory =
                                  machineState.categoryById(entry.categoryId);
                              final bool isEditing =
                                  _editingCapsuleId == entry.capsuleId;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 9),
                                child: _buildPendingEntryCard(
                                  manifest: manifest,
                                  entry: entry,
                                  iconKey:
                                      matchedCategory?.iconKey ?? 'category',
                                  categories: machineState.categories,
                                  isEditing: isEditing,
                                ),
                              );
                            }).toList(growable: false),
                          ),
                        ),
                ),
                if (entries.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                    child: _CommitAllPrimaryButton(
                      key: const ValueKey<String>('pending_commit_all_button'),
                      manifest: manifest,
                      label: '全部记下 ${total.formatWithSymbol()}',
                      onTap: _handleCommitAll,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(ThemeManifest manifest) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: palette.surface,
          border: Border.all(
            color: palette.housingMetallic.withValues(
              alpha: isDark ? 0.52 : 0.78,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.check_circle_outline_rounded,
              size: 36,
              color: palette.textSecondary.withValues(alpha: 0.60),
            ),
            const SizedBox(height: 10),
            Text(
              '接盘中暂无待记胶囊',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '单击主界面旋钮即可快速投入胶囊并汇总于此',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  color: isDark
                      ? palette.surfaceElevated
                      : palette.housingPrimary,
                  border: Border.all(
                    color: palette.housingMetallic.withValues(
                      alpha: isDark ? 0.60 : 0.85,
                    ),
                  ),
                ),
                child: Text(
                  '返回',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingEntryCard({
    required ThemeManifest manifest,
    required PendingTrayEntry entry,
    required String iconKey,
    required List<BudgetCategory> categories,
    required bool isEditing,
  }) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final bool hasNote = entry.note.trim().isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: palette.surface,
        border: Border.all(
          color: isEditing
              ? palette.accentBlue.withValues(alpha: 0.72)
              : palette.housingMetallic.withValues(
                  alpha: isDark ? 0.52 : 0.78,
                ),
          width: isEditing ? 1.25 : 0.95,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
            blurRadius: 7,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              CategoryBadge(
                manifest: manifest,
                colorKey: entry.colorKey,
                iconKey: iconKey,
                size: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _beginEditing(entry),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              entry.categoryName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _formatTime(entry.createdAt),
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.textSecondary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        hasNote ? entry.note : '添加备注...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              hasNote ? FontWeight.w500 : FontWeight.w400,
                          color: hasNote
                              ? palette.textSecondary
                              : palette.textSecondary.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Tabular amount
              Text(
                entry.amount.formatWithSymbol(),
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: palette.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Tap-to-edit toggle button
              GestureDetector(
                key: ValueKey<String>('pending_edit_${entry.capsuleId}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _beginEditing(entry),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    color: isEditing
                        ? palette.accentBlue
                            .withValues(alpha: isDark ? 0.26 : 0.14)
                        : (isDark
                            ? palette.surfaceElevated
                            : palette.housingPrimary),
                  ),
                  child: Icon(
                    isEditing ? Icons.expand_less_rounded : Icons.edit_rounded,
                    size: 15.5,
                    color:
                        isEditing ? palette.accentBlue : palette.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              // Delete single capsule button
              GestureDetector(
                key: ValueKey<String>('pending_delete_${entry.capsuleId}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _handleDeleteEntry(entry.capsuleId),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    color: palette.overspendBg
                        .withValues(alpha: isDark ? 0.72 : 0.85),
                  ),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: palette.overspendRed,
                  ),
                ),
              ),
            ],
          ),
          if (isEditing) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: isDark ? palette.housingPrimary : palette.surfaceElevated,
                border: Border.all(
                  color: palette.housingMetallic.withValues(
                    alpha: isDark ? 0.48 : 0.78,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Category reassignment row
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: categories.map((BudgetCategory cat) {
                        final bool selected = cat.id == _draftCategoryId;
                        final Color tint =
                            palette.capsuleColorFor(cat.colorKey);
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() {
                                _draftCategoryId = cat.id;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(4, 3, 8, 3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                color: selected
                                    ? tint.withValues(
                                        alpha: isDark ? 0.25 : 0.24,
                                      )
                                    : (isDark
                                        ? palette.surfaceElevated
                                        : palette.surface),
                                border: Border.all(
                                  color: selected
                                      ? tint
                                      : palette.housingMetallic.withValues(
                                          alpha: isDark ? 0.50 : 0.78,
                                        ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  CategoryBadge.fromCategory(
                                    manifest: manifest,
                                    category: cat,
                                    size: 20,
                                    highlighted: selected,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    cat.name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ),
                  const SizedBox(height: 9),
                  // Amount editor + quick +/- nudge chips
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: ValueKey<String>(
                            'pending_amount_input_${entry.capsuleId}',
                          ),
                          controller: _amountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d{0,6}(\.\d{0,2})?$'),
                            ),
                          ],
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
                            errorText: _amountError,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            filled: true,
                            fillColor: palette.surface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _NudgeChip(
                        manifest: manifest,
                        label: '-5',
                        onTap: () => _nudgeDraftAmount(-5),
                      ),
                      const SizedBox(width: 4),
                      _NudgeChip(
                        manifest: manifest,
                        label: '+5',
                        onTap: () => _nudgeDraftAmount(5),
                      ),
                      const SizedBox(width: 4),
                      _NudgeChip(
                        manifest: manifest,
                        label: '+10',
                        onTap: () => _nudgeDraftAmount(10),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Note editor
                  TextField(
                    key: ValueKey<String>(
                      'pending_note_input_${entry.capsuleId}',
                    ),
                    controller: _noteController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _saveEditing(entry),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: palette.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: '添加备注（可选）',
                      hintStyle: TextStyle(
                        fontSize: 12.5,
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
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _cancelEditing,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: isDark
                                ? palette.surfaceElevated
                                : palette.housingPrimary,
                          ),
                          child: Text(
                            '取消',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        key: ValueKey<String>(
                          'pending_save_${entry.capsuleId}',
                        ),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _saveEditing(entry),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: palette.accentBlue,
                          ),
                          child: const Text(
                            '保存修改',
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
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NudgeChip extends StatelessWidget {
  const _NudgeChip({
    required this.manifest,
    required this.label,
    required this.onTap,
  });

  final ThemeManifest manifest;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: isDark ? palette.surfaceElevated : palette.surface,
          border: Border.all(
            color: palette.housingMetallic.withValues(
              alpha: isDark ? 0.58 : 0.85,
            ),
          ),
        ),
        child: Text(
          label,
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
    );
  }
}

class _CommitAllPrimaryButton extends StatefulWidget {
  const _CommitAllPrimaryButton({
    required this.manifest,
    required this.label,
    required this.onTap,
    super.key,
  });

  final ThemeManifest manifest;
  final String label;
  final VoidCallback onTap;

  @override
  State<_CommitAllPrimaryButton> createState() =>
      _CommitAllPrimaryButtonState();
}

class _CommitAllPrimaryButtonState extends State<_CommitAllPrimaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;

    final Color top = Color.lerp(
      palette.accentBlue,
      Colors.white,
      _pressed ? 0.04 : 0.18,
    )!;
    final Color bottom = Color.lerp(
      palette.accentBlue,
      Colors.black,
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
          ..translateByDouble(0.0, _pressed ? 1.8 : 0.0, 0.0, 1.0)
          ..scaleByDouble(
            _pressed ? 0.96 : 1.0,
            _pressed ? 0.96 : 1.0,
            1.0,
            1.0,
          ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[top, palette.accentBlue, bottom],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.28 : 0.44),
          ),
          boxShadow: _pressed
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  BoxShadow(
                    color: palette.accentBlue.withValues(
                      alpha: isDark ? 0.44 : 0.36,
                    ),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                    spreadRadius: -2,
                  ),
                ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.check_rounded, size: 19, color: Colors.white),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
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
