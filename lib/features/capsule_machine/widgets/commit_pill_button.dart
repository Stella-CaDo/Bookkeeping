import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Floating hardware commit bar anchored below the transparent catch tray.
///
/// - When [hasPending] is `true`, renders a split dual-zone hardware pill:
///   - Left zone (`ValueKey('pending_summary_button')`): recessed ceramic
///     summary capsule with rotated dual-tone pill icon, pending amount/count,
///     and edit chevron (`onEditPending ?? onCommit`).
///   - Right zone (`ValueKey('commit_pill_button')`): high-contrast saturated
///     primary `记下` CTA button with tactile physical press depression
///     (`scale: 0.95`, `translateY: +2px`, flattened shadow).
/// - When [hasPending] is `false`, renders a restrained recessed empty-state
///   pill (`ValueKey('empty_quick_entry_button')`) that opens exact quick entry
///   when [onEmptyTap] is provided.
class CommitPillButton extends StatefulWidget {
  /// Creates a [CommitPillButton].
  const CommitPillButton({
    required this.manifest,
    required this.hasPending,
    super.key,
    this.activeLabel,
    this.primaryCategoryName,
    this.pendingAmount,
    this.pendingCount = 0,
    this.accentColorKey,
    this.emptyLabel = '记一笔',
    this.onCommit,
    this.onEditPending,
    this.onEmptyTap,
    this.compact = false,
  });

  /// Active theme pack manifest governing colors and brightness.
  final ThemeManifest manifest;

  /// Whether there is at least one pending quick-entry capsule in the tray.
  final bool hasPending;

  /// Optional explicit label when [hasPending] is `true`.
  final String? activeLabel;

  /// Primary category display name used when [activeLabel] is omitted.
  final String? primaryCategoryName;

  /// Aggregated pending amount used for default formatting and pulse triggers.
  final Money? pendingAmount;

  /// Number of pending tray capsules (triggers subtle elastic pulse when incremented).
  final int pendingCount;

  /// Optional capsule color token tinting the rotated dual-tone pill icon.
  final CapsuleColorKey? accentColorKey;

  /// Subtle prompt displayed when the catch tray has no pending capsules.
  final String emptyLabel;

  /// Invoked when the user taps the right-hand primary `记下` commit CTA.
  final VoidCallback? onCommit;

  /// Invoked when the user taps the left-hand pending summary zone to inspect
  /// or edit the staged pending items; falls back to [onCommit] when `null`.
  final VoidCallback? onEditPending;

  /// Invoked when the user taps the empty-state bar to open exact quick entry.
  final VoidCallback? onEmptyTap;

  /// Uses slightly tighter height (`48` vs `54`) for compact screens.
  final bool compact;

  @override
  State<CommitPillButton> createState() => _CommitPillButtonState();
}

class _CommitPillButtonState extends State<CommitPillButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  bool _isSummaryPressed = false;
  bool _isCommitPressed = false;
  bool _isEmptyPressed = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(CommitPillButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool amountChanged = oldWidget.pendingAmount != widget.pendingAmount;
    final bool countChanged = oldWidget.pendingCount != widget.pendingCount;
    final bool labelChanged = oldWidget.activeLabel != widget.activeLabel;
    final bool becameActive = !oldWidget.hasPending && widget.hasPending;

    if (!widget.hasPending) {
      _isSummaryPressed = false;
      _isCommitPressed = false;
    } else {
      _isEmptyPressed = false;
    }

    if (widget.hasPending &&
        (becameActive || amountChanged || countChanged || labelChanged)) {
      unawaited(_pulseController.forward(from: 0.0));
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  String _resolveSummaryLabel() {
    final String? explicit = widget.activeLabel;
    if (explicit != null && explicit.isNotEmpty) {
      String cleaned = explicit.trim();
      const String commitSuffix = ' · 记下';
      if (cleaned.endsWith(commitSuffix)) {
        cleaned =
            cleaned.substring(0, cleaned.length - commitSuffix.length).trim();
      }
      if (cleaned.isNotEmpty) {
        if (widget.pendingCount > 1 && !cleaned.contains('笔')) {
          return '$cleaned (${widget.pendingCount}笔)';
        }
        return cleaned;
      }
    }

    final Money? amount = widget.pendingAmount;
    final String? name = widget.primaryCategoryName;
    if (name != null && name.isNotEmpty && amount != null) {
      final String formatted = amount.formatWithSymbol();
      if (widget.pendingCount > 1) {
        return '$name $formatted (${widget.pendingCount}笔)';
      }
      return '$name $formatted';
    }
    if (amount != null) {
      final String formatted = amount.formatWithSymbol();
      if (widget.pendingCount > 0) {
        return '待记 $formatted · ${widget.pendingCount}笔';
      }
      return '待记 $formatted';
    }
    return '待记清单';
  }

  void _handleSummaryTap() {
    final VoidCallback? action = widget.onEditPending ?? widget.onCommit;
    if (!widget.hasPending || action == null) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    action();
  }

  void _handleCommitTap() {
    if (!widget.hasPending || widget.onCommit == null) {
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    widget.onCommit!();
  }

  void _handleEmptyTap() {
    if (widget.hasPending || widget.onEmptyTap == null) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    widget.onEmptyTap!();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = widget.manifest;
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final double barHeight = widget.compact ? 48.0 : 54.0;
    final double radius = barHeight / 2.0;
    if (!widget.hasPending) {
      return _buildEmptyPill(
        palette: palette,
        isDark: isDark,
        barHeight: barHeight,
        radius: radius,
      );
    }

    return _buildActiveSplitBar(
      palette: palette,
      isDark: isDark,
      barHeight: barHeight,
      radius: radius,
    );
  }

  Widget _buildActiveSplitBar({
    required ThemePalette palette,
    required bool isDark,
    required double barHeight,
    required double radius,
  }) {
    final Color? categoryTint = widget.accentColorKey != null
        ? palette.capsuleColorFor(widget.accentColorKey!)
        : null;
    final Color iconPrimaryColor = categoryTint ?? palette.accentBlue;
    final String summaryLabel = _resolveSummaryLabel();
    final bool summaryEnabled =
        widget.onEditPending != null || widget.onCommit != null;
    final bool commitEnabled = widget.onCommit != null;

    // Warm caramel-orange tactile CTA matching Image 1's iconic `记下` button.
    final Color ctaTop = Color.lerp(
      palette.accentBlue,
      const Color(0xFFFFD8B0),
      _isCommitPressed ? 0.04 : (isDark ? 0.16 : 0.24),
    )!;
    final Color ctaMid = Color.lerp(
      palette.accentBlue,
      const Color(0xFF4A2106),
      _isCommitPressed ? 0.10 : 0.02,
    )!;
    final Color ctaBottom = Color.lerp(
      palette.accentBlue,
      const Color(0xFF6B2B06),
      _isCommitPressed ? 0.34 : (isDark ? 0.26 : 0.24),
    )!;

    final double barRadius = palette.isSilver
        ? 10
        : palette.isCrystal
            ? radius
            : widget.compact
                ? 17.0
                : 19.0;

    final Widget barBody = Container(
      height: barHeight,
      decoration: palette.isSpecial
          ? null
          : BoxDecoration(
                borderRadius: BorderRadius.circular(barRadius),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isDark
                      ? const <Color>[
                          Color(0xFF282329),
                          Color(0xFF201C22),
                          Color(0xFF19161B),
                        ]
                      : const <Color>[
                          Color(0xFFFFFDF9),
                          Color(0xFFFAF1E6),
                          Color(0xFFF0E2D0),
                        ],
                ),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFFF3E2D2).withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.92),
                  width: 0.95,
                ),
                boxShadow: isDark
                    ? <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.58),
                          blurRadius: 18,
                          offset: const Offset(0, 7),
                          spreadRadius: -2,
                        ),
                      ]
                    : <BoxShadow>[
                        BoxShadow(
                          color:
                              const Color(0xFF7B573A).withValues(alpha: 0.18),
                          blurRadius: 18,
                          offset: const Offset(0, 7),
                          spreadRadius: -2,
                        ),
                        BoxShadow(
                          color:
                              const Color(0xFF5D4028).withValues(alpha: 0.08),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
              ),
        child: Row(
          children: <Widget>[
            // Left Zone: Warm ceramic summary zone with delicate hairline divider.
            Expanded(
              flex: 56,
              child: Semantics(
                button: summaryEnabled,
                label: '编辑待记清单，$summaryLabel',
                child: GestureDetector(
                  key: const ValueKey<String>('pending_summary_button'),
                  behavior: HitTestBehavior.opaque,
                  onTapDown: summaryEnabled
                      ? (_) => setState(() => _isSummaryPressed = true)
                      : null,
                  onTapUp: summaryEnabled
                      ? (_) => setState(() => _isSummaryPressed = false)
                      : null,
                  onTapCancel: summaryEnabled
                      ? () => setState(() => _isSummaryPressed = false)
                      : null,
                  onTap: summaryEnabled ? _handleSummaryTap : null,
                  child: AnimatedScale(
                    scale: _isSummaryPressed ? 0.975 : 1.0,
                    duration: const Duration(milliseconds: 90),
                    curve: Curves.easeOut,
                    child: ClipRRect(
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(barRadius),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          if (!palette.isSpecial)
                            Positioned(
                              top: 0,
                              left: 14,
                              right: 8,
                              height: 12,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: <Color>[
                                        Colors.white.withValues(
                                          alpha: isDark ? 0.10 : 0.72,
                                        ),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: widget.compact ? 11 : 14,
                            ),
                            child: Row(
                              children: <Widget>[
                                AnimatedBuilder(
                                  animation: _pulseController,
                                  builder:
                                      (BuildContext context, Widget? child) {
                                    final double p = _pulseController.value;
                                    final double wobble =
                                        math.sin(p * math.pi * 2.0) *
                                            (1.0 - p) *
                                            0.14;
                                    return Transform.rotate(
                                      angle: wobble,
                                      child: child,
                                    );
                                  },
                                  child: CustomPaint(
                                    size: Size(
                                      widget.compact ? 19 : 21,
                                      widget.compact ? 19 : 21,
                                    ),
                                    painter: _DualTonePillIconPainter(
                                      accentColor: iconPrimaryColor,
                                      outlineColor: palette.isSpecial
                                          ? palette.textPrimary
                                          : isDark
                                              ? const Color(0xFFBBAEA2)
                                              : const Color(0xFF7D6551),
                                      isActive: true,
                                      isDark: isDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        summaryLabel,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize:
                                              widget.compact ? 13.8 : 14.8,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.1,
                                          color: palette.textPrimary,
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: widget.compact ? 16 : 17,
                                  color: palette.textSecondary.withValues(
                                    alpha: isDark ? 0.72 : 0.65,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Vertical machined hairline separator like Image 1.
            Container(
              width: 1.0,
              height: barHeight * 0.54,
              color: palette.isSpecial
                  ? palette.textPrimary.withValues(alpha: .2)
                  : isDark
                      ? const Color(0xFFF3E2D2).withValues(alpha: 0.12)
                      : const Color(0xFFCBB6A0).withValues(alpha: 0.55),
            ),
            const SizedBox(width: 5),
            // Right Zone: Sculpted 3D caramel-orange `记下` button integrated
            // flush into the right half of the unified pill bar (Image 1).
            Expanded(
              flex: 44,
              child: Semantics(
                button: true,
                enabled: commitEnabled,
                label: '记下，$summaryLabel',
                child: GestureDetector(
                  key: const ValueKey<String>('commit_pill_button'),
                  behavior: HitTestBehavior.opaque,
                  onTapDown: commitEnabled
                      ? (_) => setState(() => _isCommitPressed = true)
                      : null,
                  onTapUp: commitEnabled
                      ? (_) => setState(() => _isCommitPressed = false)
                      : null,
                  onTapCancel: commitEnabled
                      ? () => setState(() => _isCommitPressed = false)
                      : null,
                  onTap: commitEnabled ? _handleCommitTap : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 95),
                    curve: Curves.easeOutCubic,
                    height: barHeight,
                    transformAlignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..translateByDouble(
                        0.0,
                        _isCommitPressed ? 1.8 : 0.0,
                        0.0,
                        1.0,
                      )
                      ..scaleByDouble(
                        _isCommitPressed ? 0.96 : 1.0,
                        _isCommitPressed ? 0.96 : 1.0,
                        1.0,
                        1.0,
                      ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(barRadius - 1.5),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: palette.isSpecial
                            ? const [0, .07, .24, .72, .94, 1]
                            : const <double>[0.0, 0.48, 1.0],
                        colors: palette.isCrystal
                            ? const [
                                Color(0xffefffff),
                                Color(0xff949cff),
                                Color(0xff494fff),
                                Color(0xff3638d9),
                                Color(0xff5a65ff),
                                Color(0xffcecfff),
                              ]
                            : palette.isSilver
                                ? const [
                                    Color(0xffffab7d),
                                    Color(0xffff621c),
                                    Color(0xffff5104),
                                    Color(0xfffc3a00),
                                    Color(0xffe43100),
                                    Color(0xffaa2d00),
                                  ]
                                : <Color>[ctaTop, ctaMid, ctaBottom],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(
                          alpha:
                              _isCommitPressed ? 0.14 : (isDark ? 0.26 : 0.42),
                        ),
                        width: 0.9,
                      ),
                      boxShadow: palette.isSpecial
                          ? [
                              BoxShadow(
                                color:
                                    palette.accentBlue.withValues(alpha: .26),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : _isCommitPressed
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: palette.accentBlue.withValues(
                                      alpha: isDark ? 0.24 : 0.22,
                                    ),
                                    blurRadius: 5,
                                    offset: const Offset(0, 1.5),
                                  ),
                                ]
                              : <BoxShadow>[
                                  BoxShadow(
                                    color: palette.accentBlue.withValues(
                                      alpha: isDark ? 0.42 : 0.44,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                    spreadRadius: -2,
                                  ),
                                  BoxShadow(
                                    color: const Color(0xFF7B3408).withValues(
                                      alpha: isDark ? 0.48 : 0.22,
                                    ),
                                    blurRadius: 5,
                                    offset: const Offset(0, 2.5),
                                  ),
                                ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(barRadius - 1.5),
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          // Luminous upper bevel catch-light.
                          if (!palette.isSpecial)
                            Positioned(
                              top: 0,
                              left: 12,
                              right: 12,
                              height: 15,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: <Color>[
                                        Colors.white.withValues(
                                          alpha: _isCommitPressed ? 0.14 : 0.38,
                                        ),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Text(
                            '记下',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: widget.compact ? 15.5 : 16.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (BuildContext context, Widget? child) {
        final double p = _pulseController.value;
        final double pulseScale =
            1.0 + math.sin(p * math.pi) * (1.0 - p) * 0.026;
        return Transform.scale(
          scale: pulseScale,
          child: child,
        );
      },
      child: palette.isSpecial
          ? FinishPanel(
              palette: palette,
              radius: palette.isSilver ? 10 : radius,
              child: barBody,
            )
          : barBody,
    );
  }

  Widget _buildEmptyPill({
    required ThemePalette palette,
    required bool isDark,
    required double barHeight,
    required double radius,
  }) {
    final bool canTapEmpty = widget.onEmptyTap != null;
    final Color mutedIconColor =
        palette.textSecondary.withValues(alpha: isDark ? 0.58 : 0.65);
    final Color textColor =
        palette.textSecondary.withValues(alpha: isDark ? 0.78 : 0.84);

    return Semantics(
      button: canTapEmpty,
      enabled: canTapEmpty,
      label: widget.emptyLabel,
      child: GestureDetector(
        key: const ValueKey<String>('empty_quick_entry_button'),
        behavior: HitTestBehavior.opaque,
        onTapDown:
            canTapEmpty ? (_) => setState(() => _isEmptyPressed = true) : null,
        onTapUp:
            canTapEmpty ? (_) => setState(() => _isEmptyPressed = false) : null,
        onTapCancel:
            canTapEmpty ? () => setState(() => _isEmptyPressed = false) : null,
        onTap: canTapEmpty ? _handleEmptyTap : null,
        child: AnimatedScale(
          scale: _isEmptyPressed ? 0.98 : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          child: FinishPanel(
            palette: palette,
            radius: palette.isSilver ? 10 : radius,
            child: Container(
              height: barHeight,
              decoration: palette.isSpecial
                  ? null
                  : BoxDecoration(
                    borderRadius:
                        BorderRadius.circular(widget.compact ? 17.0 : 19.0),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: isDark
                          ? const <Color>[
                              Color(0xFF231F24),
                              Color(0xFF1B181C),
                            ]
                          : const <Color>[
                              Color(0xFFFFFCF7),
                              Color(0xFFF3E7D7),
                            ],
                    ),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFFF3E2D2).withValues(alpha: 0.12)
                          : Colors.white.withValues(alpha: 0.90),
                      width: 0.95,
                    ),
                    boxShadow: isDark
                        ? <BoxShadow>[
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.44),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                              spreadRadius: -2,
                            ),
                          ]
                        : <BoxShadow>[
                            BoxShadow(
                              color: const Color(0xFF7B573A)
                                  .withValues(alpha: 0.14),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                              spreadRadius: -2,
                            ),
                            BoxShadow(
                              color: const Color(0xFF5D4028)
                                  .withValues(alpha: 0.06),
                              blurRadius: 3,
                              offset: const Offset(0, 1.5),
                            ),
                          ],
                  ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                palette.isSilver
                    ? 10 * 0.74
                    : palette.isCrystal
                        ? radius
                        : (widget.compact ? 17.0 : 19.0),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  // Subtle recessed top inner shadow so empty state sits flush
                  // on the default ceramic/graphite bar (omitted on special
                  // metallic/crystal bevel housings so no grey seam appears).
                  if (!palette.isSpecial)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 8,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Colors.black.withValues(
                                  alpha: isDark ? 0.34 : 0.06,
                                ),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.compact ? 14 : 18,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          CustomPaint(
                            size: Size(
                              widget.compact ? 18 : 20,
                              widget.compact ? 18 : 20,
                            ),
                            painter: _DualTonePillIconPainter(
                              accentColor: mutedIconColor,
                              outlineColor:
                                  palette.textSecondary.withValues(alpha: 0.52),
                              isActive: false,
                              isDark: isDark,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            widget.emptyLabel,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: widget.compact ? 12.0 : 12.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.1,
                              color: textColor,
                            ),
                          ),
                          if (canTapEmpty) ...<Widget>[
                            const SizedBox(width: 5),
                            Icon(
                              Icons.dialpad_rounded,
                              size: widget.compact ? 13.5 : 14.5,
                              color: palette.textSecondary
                                  .withValues(alpha: isDark ? 0.62 : 0.65),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// Custom-drawn 45° rotated dual-tone pill icon matching the baseline CTA bar.
class _DualTonePillIconPainter extends CustomPainter {
  const _DualTonePillIconPainter({
    required this.accentColor,
    required this.outlineColor,
    required this.isActive,
    required this.isDark,
  });

  final Color accentColor;
  final Color outlineColor;
  final bool isActive;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2.0, size.height / 2.0);
    final double pillWidth = size.width * 0.94;
    final double pillHeight = size.height * 0.48;
    final double radius = pillHeight / 2.0;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-math.pi / 4.0);

    final Rect pillRect = Rect.fromCenter(
      center: Offset.zero,
      width: pillWidth,
      height: pillHeight,
    );
    final RRect pillRRect = RRect.fromRectAndRadius(
      pillRect,
      Radius.circular(radius),
    );

    // Clip to outer capsule silhouette.
    canvas.save();
    canvas.clipRRect(pillRRect);

    // Right half: translucent frosted ceramic shell.
    final Paint upperShellPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: isActive ? 0.14 : 0.06)
          : Colors.white.withValues(alpha: isActive ? 0.78 : 0.50);
    canvas.drawRect(pillRect, upperShellPaint);

    // Left half: saturated dual-tone jelly fill.
    final Rect leftHalf = Rect.fromLTWH(
      pillRect.left,
      pillRect.top,
      pillRect.width / 2.0,
      pillRect.height,
    );
    final Paint lowerShellPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          accentColor.withValues(alpha: isActive ? 0.94 : 0.52),
          Color.lerp(accentColor, Colors.black, 0.16)!
              .withValues(alpha: isActive ? 0.96 : 0.58),
        ],
      ).createShader(leftHalf);
    canvas.drawRect(leftHalf, lowerShellPaint);

    // Top specular streak along capsule body.
    final Paint glossPaint = Paint()
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: isActive ? 0.68 : 0.35);
    canvas.drawLine(
      Offset(-pillWidth * 0.28, -pillHeight * 0.22),
      Offset(pillWidth * 0.24, -pillHeight * 0.22),
      glossPaint,
    );

    // Precision center seam line dividing the two capsule shells.
    final Paint seamPaint = Paint()
      ..strokeWidth = 1.15
      ..color = outlineColor.withValues(alpha: isActive ? 0.85 : 0.60);
    canvas.drawLine(
      Offset(0, pillRect.top),
      Offset(0, pillRect.bottom),
      seamPaint,
    );

    canvas.restore();

    // Crisp outer silhouette stroke.
    final Paint borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..color = outlineColor.withValues(alpha: isActive ? 0.90 : 0.65);
    canvas.drawRRect(pillRRect, borderPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_DualTonePillIconPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor ||
        oldDelegate.outlineColor != outlineColor ||
        oldDelegate.isActive != isActive ||
        oldDelegate.isDark != isDark;
  }
}
