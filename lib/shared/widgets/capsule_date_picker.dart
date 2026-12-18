import 'dart:async';

import 'package:capsule_ledger/shared/widgets/depth_modal_host.dart';
import 'package:capsule_ledger/shared/widgets/gooey_selection_track.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Presents a theme-adapted, Chinese-localized tactile calendar bottom sheet
/// matching all 6 CAPSULE material finishes (Original, Silver, Crystal ×
/// Light/Dark).
Future<DateTime?> showCapsuleDatePicker(
  BuildContext context, {
  required ThemeManifest manifest,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? referenceDate,
  Color? accentColor,
}) {
  return showCapsuleModalBottomSheet<DateTime>(
    context: context,
    constraints: const BoxConstraints(maxWidth: 440),
    builder: (BuildContext sheetContext) {
      return _CapsuleDatePickerSheet(
        manifest: manifest,
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
        referenceDate: referenceDate ?? DateTime.now(),
        accentColor: accentColor,
      );
    },
  );
}

class _CapsuleDatePickerSheet extends StatefulWidget {
  const _CapsuleDatePickerSheet({
    required this.manifest,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.referenceDate,
    this.accentColor,
  });

  final ThemeManifest manifest;
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime referenceDate;
  final Color? accentColor;

  @override
  State<_CapsuleDatePickerSheet> createState() =>
      _CapsuleDatePickerSheetState();
}

class _CapsuleDatePickerSheetState extends State<_CapsuleDatePickerSheet> {
  static const List<String> _weekdays = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  late DateTime _selectedDate;
  late int _displayYear;
  late int _displayMonth;
  int _monthSlideDir = 0;

  DateTime get _firstDay => DateTime(
        widget.firstDate.year,
        widget.firstDate.month,
        widget.firstDate.day,
      );

  DateTime get _lastDay => DateTime(
        widget.lastDate.year,
        widget.lastDate.month,
        widget.lastDate.day,
      );

  DateTime get _today => DateTime(
        widget.referenceDate.year,
        widget.referenceDate.month,
        widget.referenceDate.day,
      );

  @override
  void initState() {
    super.initState();
    _selectedDate = _clampDay(
      DateTime(
        widget.initialDate.year,
        widget.initialDate.month,
        widget.initialDate.day,
      ),
    );
    _displayYear = _selectedDate.year;
    _displayMonth = _selectedDate.month;
  }

  DateTime _clampDay(DateTime day) {
    if (day.isBefore(_firstDay)) {
      return _firstDay;
    }
    if (day.isAfter(_lastDay)) {
      return _lastDay;
    }
    return day;
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _isDaySelectable(DateTime day) =>
      !day.isBefore(_firstDay) && !day.isAfter(_lastDay);

  bool get _canGoPrevMonth {
    final DateTime prevLast = DateTime(_displayYear, _displayMonth, 0);
    return !prevLast.isBefore(_firstDay);
  }

  bool get _canGoNextMonth {
    final DateTime nextFirst = DateTime(_displayYear, _displayMonth + 1);
    return !nextFirst.isAfter(_lastDay);
  }

  void _shiftMonth(int delta) {
    if (delta < 0 && !_canGoPrevMonth) {
      return;
    }
    if (delta > 0 && !_canGoNextMonth) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    final DateTime next = DateTime(_displayYear, _displayMonth + delta);
    setState(() {
      _monthSlideDir = delta;
      _displayYear = next.year;
      _displayMonth = next.month;
    });
  }

  void _selectDay(DateTime day) {
    if (!_isDaySelectable(day)) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectedDate = day;
      if (day.year != _displayYear || day.month != _displayMonth) {
        final int curKey = _displayYear * 12 + _displayMonth;
        final int nextKey = day.year * 12 + day.month;
        _monthSlideDir = nextKey >= curKey ? 1 : -1;
        _displayYear = day.year;
        _displayMonth = day.month;
      }
    });
  }

  void _confirm() {
    unawaited(HapticFeedback.mediumImpact());
    Navigator.of(context).pop(_selectedDate);
  }

  String _formatFooterDate(DateTime day) {
    final String weekday = _weekdays[(day.weekday - 1).clamp(0, 6)];
    if (day.year == _today.year) {
      return '${day.month}月${day.day}日 · 周$weekday';
    }
    return '${day.year}年${day.month}月${day.day}日 · 周$weekday';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = widget.manifest;
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final Color accent = widget.accentColor ?? palette.accentBlue;
    final Color recessedBg =
        isDark ? palette.housingPrimary : palette.surfaceElevated;
    final Color rimColor =
        palette.housingMetallic.withValues(alpha: isDark ? 0.50 : 0.78);
    final bool isViewingTodayMonth =
        _displayYear == _today.year && _displayMonth == _today.month;

    final int daysInMonth = DateTime(_displayYear, _displayMonth + 1, 0).day;
    final int firstWeekdayOffset = DateTime(_displayYear, _displayMonth).weekday - 1;
    final int totalCells = ((firstWeekdayOffset + daysInMonth + 6) ~/ 7) * 7;

    return Container(
      key: const ValueKey<String>('capsule_date_picker_sheet'),
      decoration: finishModalSheetDecoration(
        palette,
        isDark: isDark,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
                    color: palette.housingMetallic.withValues(
                      alpha: isDark ? 0.72 : 0.88,
                    ),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Month navigation header
              Row(
                children: <Widget>[
                  _CalendarNavButton(
                    key: const ValueKey<String>('date_picker_prev_month'),
                    icon: Icons.chevron_left_rounded,
                    enabled: _canGoPrevMonth,
                    recessedBg: recessedBg,
                    rimColor: rimColor,
                    palette: palette,
                    onTap: () => _shiftMonth(-1),
                  ),
                  Expanded(
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '$_displayYear年$_displayMonth月',
                            key: const ValueKey<String>(
                              'date_picker_month_label',
                            ),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: palette.textPrimary,
                            ),
                          ),
                          if (!isViewingTodayMonth && _isDaySelectable(_today)) ...<Widget>[
                            const SizedBox(width: 8),
                            GestureDetector(
                              key: const ValueKey<String>('date_picker_back_today'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _selectDay(_today),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(
                                    alpha: isDark ? 0.22 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  '回今天',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  _CalendarNavButton(
                    key: const ValueKey<String>('date_picker_next_month'),
                    icon: Icons.chevron_right_rounded,
                    enabled: _canGoNextMonth,
                    recessedBg: recessedBg,
                    rimColor: rimColor,
                    palette: palette,
                    onTap: () => _shiftMonth(1),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Quick relative day chips with sticky gooey selection pill
              GooeyEqualTrack(
                itemCount: 3,
                selectedIndex: _isSameDay(_selectedDate, _today)
                    ? 0
                    : _isSameDay(
                        _selectedDate,
                        _today.subtract(const Duration(days: 1)),
                      )
                        ? 1
                        : _isSameDay(
                            _selectedDate,
                            _today.subtract(const Duration(days: 2)),
                          )
                            ? 2
                            : -1,
                gap: 8.0,
                cornerRadius: 10.0,
                borderWidth: 1.2,
                peakSigma: 4.5,
                fillColors: <Color>[
                  accent.withValues(alpha: isDark ? 0.28 : 0.18),
                  accent.withValues(alpha: isDark ? 0.20 : 0.12),
                ],
                borderColor: accent,
                shadowColor: accent.withValues(alpha: isDark ? 0.24 : 0.12),
                sheenAlpha: isDark ? 0.10 : 0.22,
                shadowBlur: 5.0,
                child: Row(
                  children: <Widget>[
                    _buildQuickDayChip(
                      label: '今天',
                      day: _today,
                      accent: accent,
                      recessedBg: recessedBg,
                      rimColor: rimColor,
                      palette: palette,
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _buildQuickDayChip(
                      label: '昨天',
                      day: _today.subtract(const Duration(days: 1)),
                      accent: accent,
                      recessedBg: recessedBg,
                      rimColor: rimColor,
                      palette: palette,
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _buildQuickDayChip(
                      label: '前天',
                      day: _today.subtract(const Duration(days: 2)),
                      accent: accent,
                      recessedBg: recessedBg,
                      rimColor: rimColor,
                      palette: palette,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Recessed calendar matrix panel
              Container(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                decoration: BoxDecoration(
                  color: recessedBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: rimColor, width: 0.85),
                ),
                child: Column(
                  children: <Widget>[
                    // Weekday row (Monday - Sunday)
                    Row(
                      children: _weekdays.map((String wd) {
                        return Expanded(
                          child: Center(
                            child: Text(
                              wd,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: palette.textSecondary.withValues(
                                  alpha: 0.82,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 6),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder:
                          (Widget child, Animation<double> anim) {
                        final Offset beginOffset = Offset(
                          _monthSlideDir == 0
                              ? 0.0
                              : (_monthSlideDir > 0 ? 0.06 : -0.06),
                          0.0,
                        );
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: beginOffset,
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        );
                      },
                      child: Column(
                        key: ValueKey<String>('$_displayYear-$_displayMonth'),
                        children: List<Widget>.generate(
                          totalCells ~/ 7,
                          (int weekRow) {
                            return Padding(
                              padding: EdgeInsets.only(
                                top: weekRow == 0 ? 0 : 2,
                              ),
                              child: Row(
                                children: List<Widget>.generate(7, (int col) {
                                  final int cellIndex = weekRow * 7 + col;
                                  final int dayNum =
                                      cellIndex - firstWeekdayOffset + 1;
                                  if (dayNum < 1 || dayNum > daysInMonth) {
                                    return const Expanded(
                                      child: SizedBox(height: 38),
                                    );
                                  }
                                  final DateTime cellDate = DateTime(
                                    _displayYear,
                                    _displayMonth,
                                    dayNum,
                                  );
                                  final bool selectable =
                                      _isDaySelectable(cellDate);
                                  final bool selected =
                                      _isSameDay(cellDate, _selectedDate);
                                  final bool isToday =
                                      _isSameDay(cellDate, _today);
                                  return Expanded(
                                    child: GestureDetector(
                                      key: ValueKey<String>(
                                        'date_picker_day_${_displayYear}_${_displayMonth}_$dayNum',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: selectable
                                          ? () => _selectDay(cellDate)
                                          : null,
                                      child: SizedBox(
                                        height: 38,
                                        child: Center(
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 150,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            width: 34,
                                            height: 34,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: selected
                                                  ? accent
                                                  : Colors.transparent,
                                              border: !selected && isToday
                                                  ? Border.all(
                                                      color: accent.withValues(
                                                        alpha: 0.72,
                                                      ),
                                                      width: 1.2,
                                                    )
                                                  : null,
                                              boxShadow: selected
                                                  ? <BoxShadow>[
                                                      BoxShadow(
                                                        color: accent.withValues(
                                                          alpha: isDark
                                                              ? 0.42
                                                              : 0.30,
                                                        ),
                                                        blurRadius: 8,
                                                        offset:
                                                            const Offset(0, 2),
                                                      ),
                                                    ]
                                                  : null,
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: <Widget>[
                                                Text(
                                                  '$dayNum',
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: selected ||
                                                            isToday
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                    fontFeatures:
                                                        const <FontFeature>[
                                                      FontFeature
                                                          .tabularFigures(),
                                                    ],
                                                    color: selected
                                                        ? Colors.white
                                                        : selectable
                                                            ? (isToday
                                                                ? accent
                                                                : palette
                                                                    .textPrimary)
                                                            : palette
                                                                .textSecondary
                                                                .withValues(
                                                                alpha: 0.32,
                                                              ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Footer bar: selected summary + Cancel / Confirm
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _formatFooterDate(_selectedDate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey<String>('date_picker_cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.textSecondary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                    ),
                    child: const Text(
                      '取消',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    key: const ValueKey<String>('date_picker_confirm'),
                    onPressed: _confirm,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: const Text(
                      '确定',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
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

  Widget _buildQuickDayChip({
    required String label,
    required DateTime day,
    required Color accent,
    required Color recessedBg,
    required Color rimColor,
    required ThemePalette palette,
    required bool isDark,
  }) {
    final bool selectable = _isDaySelectable(day);
    final bool selected = _isSameDay(day, _selectedDate);

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: selectable ? () => _selectDay(day) : null,
        child: Container(
          height: 32,
          alignment: Alignment.center,
          decoration: selected
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: recessedBg,
                  border: Border.all(color: rimColor, width: 0.8),
                ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: !selectable
                  ? palette.textSecondary.withValues(alpha: 0.35)
                  : (selected ? accent : palette.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

class _CalendarNavButton extends StatelessWidget {
  const _CalendarNavButton({
    required this.icon,
    required this.enabled,
    required this.recessedBg,
    required this.rimColor,
    required this.palette,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final bool enabled;
  final Color recessedBg;
  final Color rimColor;
  final ThemePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: recessedBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: rimColor, width: 0.8),
        ),
        child: Icon(
          icon,
          size: 19,
          color: enabled
              ? palette.textPrimary
              : palette.textSecondary.withValues(alpha: 0.32),
        ),
      ),
    );
  }
}
