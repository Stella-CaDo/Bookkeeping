import 'dart:async';
import 'dart:math' as math;

import 'package:capsule_ledger/core/money/money.dart';
import 'package:capsule_ledger/theme_engine/material_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Floating split-body satin anodized aluminum header with a deeply recessed
/// 3D mechanical split-flap numeric display and optional integrated industrial
/// telemetry status strip.
///
/// Crafted for both `capsule_light` (creamy ceramic + warm matte aluminum) and
/// `capsule_dark` (graphite precision instrument) themes, supporting
/// horizontal swipe-to-change-month gestures, tap callbacks, an interactive
/// real-time pending spend badge, reverse-direction undo flips, and an
/// ultra-slow ambient diagonal catch-light sheen.
class SplitFlapHeader extends StatefulWidget {
  /// Creates a [SplitFlapHeader].
  const SplitFlapHeader({
    required this.manifest,
    required this.amount,
    super.key,
    this.isPastMonth = false,
    this.title,
    this.subtitle,
    this.unitLabel = '元',
    this.onSwipeMonth,
    this.onTap,
    this.pendingAmount,
    this.onTapPending,
    this.remainingDays,
    this.dailyAllowance,
    this.unpaidEscrow,
    this.totalSpent,
    this.compact = false,
    this.reverseFlip = false,
    this.ambientSheenPhase = 0.0,
    this.ambientSheenListenable,
  });

  /// Active theme pack manifest governing geometry and colors.
  final ThemeManifest manifest;

  /// Monetary balance displayed in the mechanical split-flap window.
  final Money amount;

  /// Whether the displayed month is a historical month.
  ///
  /// Defaults the headline to `剩了` / `当月结余` when `true`, or
  /// `还能花` / `本月预算余额` when `false`.
  final bool isPastMonth;

  /// Optional override for the primary label on the left of the display window.
  final String? title;

  /// Optional override for the small caption below [title].
  final String? subtitle;

  /// Currency unit label rendered to the right of the flip digits (default `'元'`).
  final String unitLabel;

  /// Called when the user swipes horizontally across the header to switch months.
  ///
  /// Passes `+1` for swiping left (next month) and `-1` for swiping right
  /// (previous month).
  final ValueChanged<int>? onSwipeMonth;

  /// Called when the user taps the header module.
  final VoidCallback? onTap;

  /// Optional staged pending tray amount; when positive, renders an interactive
  /// compact `待记 -¥xx` pill chip integrated into the header status strip.
  final Money? pendingAmount;

  /// Called when the user taps the interactive pending spend pill chip.
  final VoidCallback? onTapPending;

  /// Optional remaining days in the active budget month for the status strip.
  final int? remainingDays;

  /// Optional daily spendable allowance for the status strip.
  final Money? dailyAllowance;

  /// Optional unpaid fixed-bill escrow total shown as a subtle chip when positive.
  final Money? unpaidEscrow;

  /// Optional total spent amount shown in the past-month summary strip.
  final Money? totalSpent;

  /// Uses slightly tighter vertical geometry suited to 375×667 compact screens.
  final bool compact;

  /// When `true`, digit transitions animate upward in reverse mechanical order
  /// (ideal for post-commit Undo rollbacks).
  final bool reverseFlip;

  /// Normalized ambient catch-light phase (`0.0..1.0`, cyclic) driving an
  /// ultra-slow diagonal surface sheen across the header chassis.
  final double ambientSheenPhase;

  /// Optional live listenable driving the ambient catch-light directly inside
  /// the sheen painter without rebuilding [SplitFlapHeader].
  final ValueListenable<double>? ambientSheenListenable;

  @override
  State<SplitFlapHeader> createState() => _SplitFlapHeaderState();
}

class _SplitFlapHeaderState extends State<SplitFlapHeader> {
  double _dragAccumulatedDx = 0.0;
  double _parallaxOffsetX = 0.0;

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (widget.onSwipeMonth == null) {
      return;
    }
    _dragAccumulatedDx += details.delta.dx;
    final double damped = (_dragAccumulatedDx * 0.22).clamp(-12.0, 12.0);
    setState(() {
      _parallaxOffsetX = damped;
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (widget.onSwipeMonth == null) {
      return;
    }
    final double velocity = details.primaryVelocity ?? 0.0;
    int? delta;
    if (_dragAccumulatedDx <= -36.0 || velocity <= -280.0) {
      delta = 1;
    } else if (_dragAccumulatedDx >= 36.0 || velocity >= 280.0) {
      delta = -1;
    }

    _dragAccumulatedDx = 0.0;
    setState(() {
      _parallaxOffsetX = 0.0;
    });

    if (delta != null) {
      unawaited(HapticFeedback.selectionClick());
      widget.onSwipeMonth?.call(delta);
    }
  }

  void _handleHorizontalDragCancel() {
    _dragAccumulatedDx = 0.0;
    if (_parallaxOffsetX != 0.0) {
      setState(() {
        _parallaxOffsetX = 0.0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeManifest manifest = widget.manifest;
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final double baseHeaderHeight = manifest.layout.headerHeight;

    final String resolvedTitle =
        widget.title ?? (widget.isPastMonth ? '剩了' : '还能花');
    final String resolvedSubtitle =
        widget.subtitle ?? (widget.isPastMonth ? '当月结余' : '本月预算余额');
    final String formattedAmount = widget.amount.format();
    final bool isOverspent = widget.amount.isNegative;

    final bool hasPendingBadge =
        widget.pendingAmount != null && widget.pendingAmount!.isPositive;
    final bool hasCurrentStatus = !widget.isPastMonth &&
        widget.remainingDays != null &&
        widget.dailyAllowance != null;
    final bool hasPastStatus = widget.isPastMonth && widget.totalSpent != null;
    final bool showStatusFooter =
        hasCurrentStatus || hasPastStatus || hasPendingBadge;

    final double mainDeckHeight = widget.compact
        ? (showStatusFooter ? 65.0 : 69.0)
        : (showStatusFooter
            ? math.min(baseHeaderHeight, 76.0)
            : baseHeaderHeight);

    return Semantics(
      button: widget.onTap != null,
      label:
          '$resolvedTitle $formattedAmount ${widget.unitLabel}，$resolvedSubtitle',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
        onHorizontalDragEnd: _handleHorizontalDragEnd,
        onHorizontalDragCancel: _handleHorizontalDragCancel,
        child: AnimatedSlide(
          offset: Offset(_parallaxOffsetX / 360.0, 0.0),
          duration: _parallaxOffsetX == 0.0
              ? const Duration(milliseconds: 220)
              : Duration.zero,
          curve: Curves.easeOutCubic,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double totalWidth =
                  constraints.maxWidth.isFinite ? constraints.maxWidth : 366.0;
              final double endCapWidth = (totalWidth * 0.118).clamp(30.0, 46.0);

              if (palette.isSpecial) {
                return FinishPanel(
                  palette: palette,
                  radius: palette.isSilver ? 11 : 18,
                  screws: palette.isSilver,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      palette.isSilver ? 11 * 0.74 : 18,
                    ),
                    child: Stack(
                      children: <Widget>[
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: mainDeckHeight,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: palette.isSilver ? 25 : 22,
                                  vertical: 6,
                                ),
                                child: FinishPanel(
                                  palette: palette,
                                  radius: 10,
                                  child: _CenterDisplayChassis(
                                    palette: palette,
                                    isDark: isDark,
                                    title: resolvedTitle,
                                    subtitle: resolvedSubtitle,
                                    formattedAmount: formattedAmount,
                                    unitLabel: widget.unitLabel,
                                    isOverspent: isOverspent,
                                    compact: widget.compact,
                                    reverseFlip: widget.reverseFlip,
                                  ),
                                ),
                              ),
                            ),
                            if (showStatusFooter)
                              _IntegratedStatusFooter(
                                palette: palette,
                                isDark: isDark,
                                isPastMonth: widget.isPastMonth,
                                isOverspent: isOverspent,
                                remainingDays: widget.remainingDays,
                                dailyAllowance: widget.dailyAllowance,
                                unpaidEscrow: widget.unpaidEscrow,
                                totalSpent: widget.totalSpent,
                                pendingAmount: widget.pendingAmount,
                                onTapPending: widget.onTapPending,
                                compact: widget.compact,
                              ),
                          ],
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _ChassisAmbientSheenPainter(
                                  isDark: isDark,
                                  phase: widget.ambientSheenPhase,
                                  phaseListenable: widget.ambientSheenListenable,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: isDark
                      ? <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.66),
                            blurRadius: 26,
                            offset: const Offset(0, 12),
                            spreadRadius: -2,
                          ),
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.48),
                            blurRadius: 7,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : <BoxShadow>[
                          BoxShadow(
                            color:
                                const Color(0xFF7B573A).withValues(alpha: 0.22),
                            blurRadius: 24,
                            offset: const Offset(0, 11),
                            spreadRadius: -3,
                          ),
                          BoxShadow(
                            color:
                                const Color(0xFF5D4028).withValues(alpha: 0.13),
                            blurRadius: 7,
                            offset: const Offset(0, 3),
                          ),
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.72),
                            blurRadius: 3,
                            offset: const Offset(0, -1),
                          ),
                        ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFFF3E2D2).withValues(alpha: 0.13)
                            : Colors.white.withValues(alpha: 0.88),
                        width: 0.9,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SizedBox(
                          height: mainDeckHeight,
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _AnodizedEndCap(
                                    width: endCapWidth,
                                    isLeft: true,
                                    isDark: isDark,
                                  ),
                                  Expanded(
                                    child: _CenterDisplayChassis(
                                      palette: palette,
                                      isDark: isDark,
                                      title: resolvedTitle,
                                      subtitle: resolvedSubtitle,
                                      formattedAmount: formattedAmount,
                                      unitLabel: widget.unitLabel,
                                      isOverspent: isOverspent,
                                      compact: widget.compact,
                                      reverseFlip: widget.reverseFlip,
                                    ),
                                  ),
                                  _AnodizedEndCap(
                                    width: endCapWidth,
                                    isLeft: false,
                                    isDark: isDark,
                                  ),
                                ],
                              ),
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _ChassisAmbientSheenPainter(
                                        isDark: isDark,
                                        phase: widget.ambientSheenPhase,
                                        phaseListenable:
                                            widget.ambientSheenListenable,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (showStatusFooter)
                          _IntegratedStatusFooter(
                            palette: palette,
                            isDark: isDark,
                            isPastMonth: widget.isPastMonth,
                            isOverspent: isOverspent,
                            remainingDays: widget.remainingDays,
                            dailyAllowance: widget.dailyAllowance,
                            unpaidEscrow: widget.unpaidEscrow,
                            totalSpent: widget.totalSpent,
                            pendingAmount: widget.pendingAmount,
                            onTapPending: widget.onTapPending,
                            compact: widget.compact,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Bead-blasted matte satin anodized aluminum end-cap with soft chamfer roll-off
/// and precision CNC-milled micro-groove accents.
class _AnodizedEndCap extends StatelessWidget {
  const _AnodizedEndCap({
    required this.width,
    required this.isLeft,
    required this.isDark,
  });

  final double width;
  final bool isLeft;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: CustomPaint(
        painter: _AnodizedCapPainter(
          isLeft: isLeft,
          isDark: isDark,
        ),
      ),
    );
  }
}

class _AnodizedCapPainter extends CustomPainter {
  const _AnodizedCapPainter({
    required this.isLeft,
    required this.isDark,
  });

  final bool isLeft;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;

    // 1. Pillowy cylindrical warm cream ceramic (light) / satin obsidian (dark)
    //    curvature shading matching studio-lit tactile hardware.
    final LinearGradient satinGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const <double>[0.0, 0.16, 0.46, 0.80, 1.0],
      colors: isDark
          ? const <Color>[
              Color(0xFF393338),
              Color(0xFF2F2A2F),
              Color(0xFF252126),
              Color(0xFF1B181C),
              Color(0xFF121013),
            ]
          : const <Color>[
              Color(0xFFFFFDF9),
              Color(0xFFFBF3E8),
              Color(0xFFF1E4D3),
              Color(0xFFDDC8B2),
              Color(0xFFC9B197),
            ],
    );
    canvas.drawRect(rect, Paint()..shader = satinGradient.createShader(rect));

    // 2. Soft outer cylindrical bevel roll-off.
    final LinearGradient sideChamfer = LinearGradient(
      begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
      end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
      stops: const <double>[0.0, 0.18, 0.42, 0.85, 1.0],
      colors: isDark
          ? <Color>[
              const Color(0xFFF5E5D6).withValues(alpha: 0.09),
              const Color(0xFFF5E5D6).withValues(alpha: 0.03),
              Colors.transparent,
              Colors.black.withValues(alpha: 0.14),
              Colors.black.withValues(alpha: 0.40),
            ]
          : <Color>[
              const Color(0xFFB59A80).withValues(alpha: 0.12),
              Colors.white.withValues(alpha: 0.42),
              Colors.transparent,
              const Color(0xFF8C6B4E).withValues(alpha: 0.06),
              const Color(0xFF6B4E34).withValues(alpha: 0.16),
            ],
    );
    canvas.drawRect(rect, Paint()..shader = sideChamfer.createShader(rect));

    // 3. Soft glossy upper ceramic crown specular highlight.
    final Rect topSpecularBand =
        Rect.fromLTWH(0, 1.0, size.width, size.height * 0.22);
    final Paint topSpecularPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? <Color>[
                const Color(0xFFF5E6D6).withValues(alpha: 0.14),
                Colors.transparent,
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.82),
                Colors.white.withValues(alpha: 0.0),
              ],
      ).createShader(topSpecularBand);
    canvas.drawRect(topSpecularBand, topSpecularPaint);

    // 4. Crisp recessed vertical parting seam where end-cap joins center body.
    final double seamX = isLeft ? size.width - 0.8 : 0.8;
    final Paint seamDark = Paint()
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.82)
          : const Color(0xFF8A6C51).withValues(alpha: 0.40)
      ..strokeWidth = 1.3;
    canvas.drawLine(Offset(seamX, 0), Offset(seamX, size.height), seamDark);

    final double highlightX = isLeft ? size.width - 2.2 : 2.2;
    final Paint seamHighlight = Paint()
      ..color = isDark
          ? const Color(0xFFF3E2D2).withValues(alpha: 0.14)
          : const Color(0xFFFFFDF9).withValues(alpha: 0.80)
      ..strokeWidth = 0.85;
    canvas.drawLine(
      Offset(highlightX, 1.5),
      Offset(highlightX, size.height - 1.5),
      seamHighlight,
    );
  }

  @override
  bool shouldRepaint(_AnodizedCapPainter oldDelegate) {
    return oldDelegate.isLeft != isLeft || oldDelegate.isDark != isDark;
  }
}

/// Ultra-slow subtle diagonal ambient catch-light drifting across the header
/// chassis surface as [phase] advances through `0.0..1.0`.
class _ChassisAmbientSheenPainter extends CustomPainter {
  const _ChassisAmbientSheenPainter({
    required this.isDark,
    required this.phase,
    this.phaseListenable,
  }) : super(repaint: phaseListenable);

  final bool isDark;
  final double phase;
  final ValueListenable<double>? phaseListenable;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final Rect rect = Offset.zero & size;
    final double activePhase = phaseListenable?.value ?? phase;
    final double normalized = activePhase - activePhase.floorToDouble();
    // Smooth cyclic drift across the full width with a gentle cosine envelope
    // so wrap-around at 0.0 / 1.0 has zero visible jump.
    final double sweepX = -0.75 + normalized * 2.5;
    final double envelope =
        0.55 + 0.45 * math.sin(normalized * math.pi).clamp(0.0, 1.0);
    final double peakAlpha = (isDark ? 0.055 : 0.13) * envelope;
    final Color sheenColor =
        isDark ? const Color(0xFFDCEBFF) : const Color(0xFFFFFDF9);

    final Paint sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(sweepX - 0.55, -1.0),
        end: Alignment(sweepX + 0.55, 1.0),
        stops: const <double>[0.0, 0.38, 0.50, 0.62, 1.0],
        colors: <Color>[
          Colors.transparent,
          sheenColor.withValues(alpha: peakAlpha * 0.42),
          sheenColor.withValues(alpha: peakAlpha),
          sheenColor.withValues(alpha: peakAlpha * 0.36),
          Colors.transparent,
        ],
      ).createShader(rect);
    canvas.drawRect(rect, sheenPaint);
  }

  @override
  bool shouldRepaint(_ChassisAmbientSheenPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        (oldDelegate.phase - phase).abs() > 0.0005 ||
        oldDelegate.phaseListenable != phaseListenable;
  }
}

/// Creamy ceramic / graphite precision central housing with deeply embedded
/// recessed split-flap window cavity.
class _CenterDisplayChassis extends StatelessWidget {
  const _CenterDisplayChassis({
    required this.palette,
    required this.isDark,
    required this.title,
    required this.subtitle,
    required this.formattedAmount,
    required this.unitLabel,
    required this.isOverspent,
    required this.compact,
    required this.reverseFlip,
  });

  final ThemePalette palette;
  final bool isDark;
  final String title;
  final String subtitle;
  final String formattedAmount;
  final String unitLabel;
  final bool isOverspent;
  final bool compact;
  final bool reverseFlip;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: palette.isSpecial
          ? const BoxDecoration()
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.22, 0.76, 1.0],
                colors: isDark
                    ? const <Color>[
                        Color(0xFF2B262B),
                        Color(0xFF211D22),
                        Color(0xFF1A171B),
                        Color(0xFF131114),
                      ]
                    : const <Color>[
                        Color(0xFFFFFDF9),
                        Color(0xFFFAF2E7),
                        Color(0xFFF0E3D2),
                        Color(0xFFE0CEB8),
                      ],
              ),
            ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7.0 : 8.5,
          vertical: compact ? 5.5 : 7.0,
        ),
        child: _RecessedWindowFrame(
          isDark: isDark,
          special: palette.isSpecial,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6.0 : 7.5,
              vertical: compact ? 2.5 : 3.5,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                // Hidden accessible text so semantic matchers / find.text
                // can locate the full formatted numeric string cleanly.
                IgnorePointer(
                  child: Opacity(
                    opacity: 0.0,
                    child: Text(
                      formattedAmount,
                      maxLines: 1,
                    ),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (palette.isSilver)
                        Container(
                          height: 33,
                          width: 2.4,
                          margin: const EdgeInsets.only(right: 7),
                          color: palette.accentBlue,
                        ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: palette.isSpecial ? 19 : 16.0,
                              fontWeight: FontWeight.w700,
                              height: 1.08,
                              letterSpacing: -0.2,
                              color: palette.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1.5),
                          Text(
                            subtitle,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w500,
                              height: 1.05,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 7),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          ExcludeSemantics(
                            child: SplitFlapNumberRow(
                              formattedText: formattedAmount,
                              palette: palette,
                              isDark: isDark,
                              isOverspent: isOverspent,
                              reverseFlip: reverseFlip,
                            ),
                          ),
                          const SizedBox(width: 4.5),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3.5),
                            child: Text(
                              unitLabel,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: palette.isSpecial ? 17 : 11.8,
                                fontWeight: FontWeight.w500,
                                height: 1.0,
                                color: palette.textSecondary.withValues(
                                  alpha: isDark ? 0.72 : 0.76,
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
            ),
          ),
        ),
      ),
    );
  }
}

/// Multi-step chamfered recessed bezel framing the embedded split-flap cavity:
/// outer beveled shoulder + dark inner inset wall + directional top/left cast
/// recess shadows + crisp bottom ledge catch-light.
class _RecessedWindowFrame extends StatelessWidget {
  const _RecessedWindowFrame({
    required this.isDark,
    this.special = false,
    required this.child,
  });

  final bool isDark;
  final bool special;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Outer chamfered cutout shoulder in the warm ceramic / dark chassis.
    if (special) return child;
    return Container(
      padding: const EdgeInsets.all(2.2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11.5),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const <double>[0.0, 0.45, 0.55, 1.0],
          colors: isDark
              ? <Color>[
                  Colors.black.withValues(alpha: 0.80),
                  const Color(0xFF0B090C).withValues(alpha: 0.86),
                  const Color(0xFF342E34).withValues(alpha: 0.56),
                  const Color(0xFFF3E2D2).withValues(alpha: 0.16),
                ]
              : <Color>[
                  const Color(0xFFC2AE97).withValues(alpha: 0.72),
                  const Color(0xFFD8C6B2).withValues(alpha: 0.58),
                  const Color(0xFFFAF3E9).withValues(alpha: 0.92),
                  Colors.white.withValues(alpha: 0.96),
                ],
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9.5),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // Deep inner recessed cavity floor + warm inset wall border.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isDark
                      ? const <Color>[
                          Color(0xFF0E0C0F),
                          Color(0xFF141115),
                          Color(0xFF19161B),
                        ]
                      : const <Color>[
                          Color(0xFFEBDEC9),
                          Color(0xFFF3E9DB),
                          Color(0xFFFAF4EB),
                        ],
                ),
                borderRadius: BorderRadius.circular(9.5),
                border: Border.all(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.90)
                      : const Color(0xFFBBA48D).withValues(alpha: 0.62),
                ),
              ),
            ),
            // Ultra-subtle dark-mode warm ceramic cavity rim backlight.
            if (isDark)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9.5),
                      gradient: RadialGradient(
                        center: const Alignment(0.12, 0.0),
                        radius: 1.18,
                        colors: <Color>[
                          const Color(0xFFF0D9C0).withValues(alpha: 0.055),
                          const Color(0xFFD6B594).withValues(alpha: 0.018),
                          Colors.transparent,
                        ],
                      ),
                      border: Border.all(
                        color: const Color(0xFFF0D9C0).withValues(alpha: 0.075),
                        width: 0.75,
                      ),
                    ),
                  ),
                ),
              ),
            // Soft top cast recess shadow from the overhanging upper bezel wall.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 12,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const <double>[0.0, 0.35, 1.0],
                      colors: isDark
                          ? <Color>[
                              Colors.black.withValues(alpha: 0.80),
                              Colors.black.withValues(alpha: 0.32),
                              Colors.transparent,
                            ]
                          : <Color>[
                              const Color(0xFF7B5A3C).withValues(alpha: 0.20),
                              const Color(0xFF7B5A3C).withValues(alpha: 0.07),
                              Colors.transparent,
                            ],
                    ),
                  ),
                ),
              ),
            ),
            // Directional left wall recess cast shadow (matching top-left key light).
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              width: 8,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isDark
                          ? <Color>[
                              Colors.black.withValues(alpha: 0.56),
                              Colors.transparent,
                            ]
                          : <Color>[
                              const Color(0xFF7B5A3C).withValues(alpha: 0.12),
                              Colors.transparent,
                            ],
                    ),
                  ),
                ),
              ),
            ),
            // Subtle right inner wall ambient shade.
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: 5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerRight,
                      end: Alignment.centerLeft,
                      colors: isDark
                          ? <Color>[
                              Colors.black.withValues(alpha: 0.32),
                              Colors.transparent,
                            ]
                          : <Color>[
                              const Color(0xFF7B5A3C).withValues(alpha: 0.06),
                              Colors.transparent,
                            ],
                    ),
                  ),
                ),
              ),
            ),
            // Delicate inner bottom catch-light along the recessed floor rim.
            Positioned(
              bottom: 0.5,
              left: 3,
              right: 3,
              height: 1.4,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isDark
                          ? <Color>[
                              Colors.transparent,
                              const Color(0xFFF3E2D2).withValues(alpha: 0.15),
                              Colors.transparent,
                            ]
                          : <Color>[
                              Colors.white.withValues(alpha: 0.35),
                              Colors.white.withValues(alpha: 0.92),
                              Colors.white.withValues(alpha: 0.35),
                            ],
                    ),
                  ),
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Integrated recessed industrial telemetry strip tucked seamlessly into the
/// bottom edge of the split-flap header chassis.
class _IntegratedStatusFooter extends StatelessWidget {
  const _IntegratedStatusFooter({
    required this.palette,
    required this.isDark,
    required this.isPastMonth,
    required this.isOverspent,
    required this.compact,
    this.remainingDays,
    this.dailyAllowance,
    this.unpaidEscrow,
    this.totalSpent,
    this.pendingAmount,
    this.onTapPending,
  });

  final ThemePalette palette;
  final bool isDark;
  final bool isPastMonth;
  final bool isOverspent;
  final bool compact;
  final int? remainingDays;
  final Money? dailyAllowance;
  final Money? unpaidEscrow;
  final Money? totalSpent;
  final Money? pendingAmount;
  final VoidCallback? onTapPending;

  @override
  Widget build(BuildContext context) {
    final bool hasPending = pendingAmount != null && pendingAmount!.isPositive;
    final bool hasEscrow = unpaidEscrow != null && unpaidEscrow!.isPositive;

    final String primaryTelemetry;
    if (isPastMonth && totalSpent != null) {
      primaryTelemetry = '当月共支出 ${totalSpent!.formatWithSymbol()}';
    } else if (!isPastMonth &&
        remainingDays != null &&
        dailyAllowance != null) {
      primaryTelemetry =
          '剩 $remainingDays 天 · 每日可用 ${dailyAllowance!.formatWithSymbol()}';
    } else if (hasPending) {
      primaryTelemetry = '接盘待记';
    } else {
      primaryTelemetry = '';
    }

    final Color dotColor = isOverspent
        ? palette.overspendRed
        : (isDark ? const Color(0xFF34AD86) : const Color(0xFF238465));

    return DecoratedBox(
      decoration: palette.isSpecial
          ? const BoxDecoration()
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? const <Color>[
                        Color(0xFF181519),
                        Color(0xFF1D1A1E),
                      ]
                    : const <Color>[
                        Color(0xFFEEE2D2),
                        Color(0xFFF6ECE0),
                      ],
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Precision machined horizontal parting groove separating decks.
          Container(
            height: 1.0,
            color: palette.isSpecial
                ? palette.textPrimary.withValues(alpha: .22)
                : isDark
                    ? Colors.black.withValues(alpha: 0.78)
                    : const Color(0xFFCBB8A2).withValues(alpha: 0.65),
          ),
          Container(
            height: 0.7,
            color: isDark
                ? const Color(0xFFF3E2D2).withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.78),
          ),
          SizedBox(
            height: compact ? 27.0 : 30.0,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: palette.isSilver
                    ? 17
                    : compact
                        ? 9.0
                        : 11.0,
              ),
              child: Row(
                children: <Widget>[
                  if (primaryTelemetry.isNotEmpty)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 5.5,
                                height: 5.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: dotColor.withValues(
                                    alpha: isDark ? 0.90 : 0.85,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                primaryTelemetry,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: compact ? 10.2 : 10.8,
                                  fontWeight: FontWeight.w600,
                                  height: 1.05,
                                  letterSpacing: 0.05,
                                  color: palette.textSecondary,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (isPastMonth && !hasPending) ...<Widget>[
                    const SizedBox(width: 6),
                    _StatusChip(
                      label: isOverspent ? '当月超支' : '已结清',
                      textColor: isOverspent
                          ? palette.overspendRed
                          : (isDark
                              ? const Color(0xFF7AD6A7)
                              : const Color(0xFF2B7A54)),
                      backgroundColor: isOverspent
                          ? palette.overspendRed.withValues(
                              alpha: isDark ? 0.16 : 0.10,
                            )
                          : (isDark
                              ? const Color(0xFF5EDBA8).withValues(alpha: 0.14)
                              : const Color(0xFF2B7A54)
                                  .withValues(alpha: 0.10)),
                      borderColor: isOverspent
                          ? palette.overspendRed.withValues(
                              alpha: isDark ? 0.34 : 0.24,
                            )
                          : (isDark
                              ? const Color(0xFF5EDBA8).withValues(alpha: 0.28)
                              : const Color(0xFF2B7A54)
                                  .withValues(alpha: 0.22)),
                      compact: compact,
                    ),
                  ],
                  if (!isPastMonth && hasEscrow) ...<Widget>[
                    const SizedBox(width: 6),
                    _StatusChip(
                      label: '封存 ${unpaidEscrow!.formatWithSymbol()}',
                      textColor: isDark
                          ? const Color(0xFFB7C3D6)
                          : const Color(0xFF555B66),
                      backgroundColor: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.white.withValues(alpha: 0.62),
                      borderColor: isDark
                          ? const Color(0xFFDCEBFF).withValues(alpha: 0.14)
                          : const Color(0xFFC5C6BE).withValues(alpha: 0.72),
                      compact: compact,
                    ),
                  ],
                  if (hasPending) ...<Widget>[
                    const SizedBox(width: 6),
                    _PendingStatusBadge(
                      palette: palette,
                      amount: pendingAmount!,
                      isDark: isDark,
                      compact: compact,
                      onTap: onTapPending,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.textColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.compact,
  });

  final String label;
  final Color textColor;
  final Color backgroundColor;
  final Color borderColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5.5 : 6.5,
        vertical: compact ? 2.0 : 2.5,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor, width: 0.75),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: compact ? 9.5 : 10.0,
          fontWeight: FontWeight.w700,
          height: 1.05,
          color: textColor,
          fontFeatures: const <FontFeature>[
            FontFeature.tabularFigures(),
          ],
        ),
      ),
    );
  }
}

class _PendingStatusBadge extends StatelessWidget {
  const _PendingStatusBadge({
    required this.palette,
    required this.amount,
    required this.isDark,
    required this.compact,
    this.onTap,
  });
  final ThemePalette palette;

  final Money amount;
  final bool isDark;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String label = '待记 -${amount.formatWithSymbol()}';
    final Color inkColor = palette.isSpecial
        ? palette.textPrimary
        : isDark
            ? const Color(0xFFD8DEE8)
            : const Color(0xFF594D3B);
    final Color borderColor = palette.isSpecial
        ? palette.textPrimary.withValues(alpha: .25)
        : isDark
            ? const Color(0xFF434A5A)
            : const Color(0xFFD8D0C0);

    return Semantics(
      button: onTap != null,
      label: label,
      child: GestureDetector(
        key: const ValueKey<String>('header_pending_badge'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap != null
            ? () {
                unawaited(HapticFeedback.selectionClick());
                onTap!();
              }
            : null,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6.0 : 7.0,
            vertical: compact ? 2.2 : 2.8,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: palette.isSpecial
                  ? (isDark
                      ? <Color>[
                          palette.surfaceElevated,
                          palette.surface,
                        ]
                      : <Color>[Colors.white, palette.surfaceElevated])
                  : isDark
                      ? const <Color>[
                          Color(0xFF2B303B),
                          Color(0xFF242832),
                        ]
                      : const <Color>[
                          Color(0xFFF5F0E6),
                          Color(0xFFEDE7DA),
                        ],
            ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: borderColor,
              width: 0.85,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: compact ? 9.6 : 10.2,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                  color: inkColor,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              if (onTap != null) ...<Widget>[
                const SizedBox(width: 1.5),
                Icon(
                  Icons.chevron_right_rounded,
                  size: compact ? 11 : 12,
                  color: inkColor,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal strip of individual 3D mechanical split-flap digit tiles and
/// tabular punctuation (thousands comma, decimal point, minus sign, currency
/// prefix) aligned on a unified typographic baseline.
///
/// Exposed publicly so both the home [SplitFlapHeader] and the Statistics
/// hero card share the exact same tactile flip-tile craftsmanship.
class SplitFlapNumberRow extends StatelessWidget {
  /// Creates a [SplitFlapNumberRow].
  const SplitFlapNumberRow({
    required this.formattedText,
    required this.palette,
    required this.isDark,
    required this.isOverspent,
    this.reverseFlip = false,
    this.showCurrencyTile = false,
    this.scale = 1.0,
    super.key,
  });

  final String formattedText;
  final ThemePalette palette;
  final bool isDark;
  final bool isOverspent;
  final bool reverseFlip;
  final bool showCurrencyTile;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final List<String> chars = formattedText.split('');
    final List<Widget> items = <Widget>[];
    final Color digitColor =
        isOverspent ? palette.overspendRed : palette.textPrimary;

    if (showCurrencyTile) {
      items.add(
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 1.4 * scale),
          child: _SplitFlapDigitTile(
            key: const ValueKey<String>('flap_currency_symbol'),
            char: '¥',
            digitColor:
                palette.isSilver && !isOverspent ? Colors.white : digitColor,
            isDark: isDark,
            palette: palette,
            isDecimal: false,
            reverseFlip: false,
            staggerMs: 0,
            scale: scale,
          ),
        ),
      );
    }

    final int dotIndex = chars.indexOf('.');

    int overallDigitFromRight = 0;
    final List<int> rightSlotIndices = List<int>.filled(chars.length, -1);
    for (int i = chars.length - 1; i >= 0; i--) {
      if (_isDigit(chars[i])) {
        rightSlotIndices[i] = overallDigitFromRight++;
      }
    }

    int intDigitFromRight = 0;
    final List<int> intSlotIndices = List<int>.filled(chars.length, -1);
    final int intEnd = dotIndex == -1 ? chars.length - 1 : dotIndex - 1;
    for (int i = intEnd; i >= 0; i--) {
      if (_isDigit(chars[i])) {
        intSlotIndices[i] = intDigitFromRight++;
      }
    }

    int decDigitFromLeft = 0;
    final List<int> decSlotIndices = List<int>.filled(chars.length, -1);
    if (dotIndex != -1) {
      for (int i = dotIndex + 1; i < chars.length; i++) {
        if (_isDigit(chars[i])) {
          decSlotIndices[i] = decDigitFromLeft++;
        }
      }
    }

    for (int i = 0; i < chars.length; i++) {
      final String ch = chars[i];
      if (_isDigit(ch)) {
        final bool isDecimal = dotIndex != -1 && i > dotIndex;
        final int rightIndex = rightSlotIndices[i];
        final String slotKey = isDecimal
            ? 'flap_dec_${decSlotIndices[i]}'
            : 'flap_int_${intSlotIndices[i]}';
        items.add(
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: (isDecimal ? 1.2 : 1.5) * scale,
            ),
            child: _SplitFlapDigitTile(
              key: ValueKey<String>(slotKey),
              char: ch,
              digitColor:
                  palette.isSilver && !isOverspent ? Colors.white : digitColor,
              isDark: isDark,
              palette: palette,
              isDecimal: isDecimal,
              reverseFlip: reverseFlip,
              staggerMs: (rightIndex * 22).clamp(0, 88),
              scale: scale,
            ),
          ),
        );
      } else if (ch == ',') {
        items.add(
          SizedBox(
            width: 7.0 * scale,
            child: Padding(
              padding: EdgeInsets.only(bottom: 1.5 * scale),
              child: Text(
                ',',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20.0 * scale,
                  fontWeight: FontWeight.w800,
                  height: 0.9,
                  color: digitColor,
                ),
              ),
            ),
          ),
        );
      } else if (ch == '.') {
        items.add(
          SizedBox(
            width: 6.5 * scale,
            child: Padding(
              padding: EdgeInsets.only(bottom: 2.5 * scale),
              child: Text(
                '.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 21.5 * scale,
                  fontWeight: FontWeight.w800,
                  height: 0.9,
                  color: digitColor,
                ),
              ),
            ),
          ),
        );
      } else {
        items.add(
          SizedBox(
            height: _SplitFlapDigitTile.integerHeight * scale,
            child: Padding(
              padding: EdgeInsets.only(right: 2.5 * scale),
              child: Center(
                child: Text(
                  ch,
                  style: TextStyle(
                    fontSize: 22.0 * scale,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    color: digitColor,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: items,
    );
  }

  static bool _isDigit(String ch) {
    if (ch.length != 1) {
      return false;
    }
    final int code = ch.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }
}

/// Single mechanical split-flap card animating between [char] changes with
/// clipped top/bottom halves and perspective `Matrix4.rotateX` flip (downward
/// for standard deductions, upward in reverse order for Undo).
class _SplitFlapDigitTile extends StatefulWidget {
  const _SplitFlapDigitTile({
    required this.char,
    required this.digitColor,
    required this.isDark,
    required this.palette,
    required this.isDecimal,
    required this.reverseFlip,
    required this.staggerMs,
    this.scale = 1.0,
    super.key,
  });

  static const double integerWidth = 25.5;
  static const double integerHeight = 41.0;
  static const double integerFontSize = 25.5;

  static const double decimalWidth = 21.5;
  static const double decimalHeight = 34.5;
  static const double decimalFontSize = 21.5;

  final String char;
  final Color digitColor;
  final bool isDark;
  final ThemePalette palette;
  final bool isDecimal;
  final bool reverseFlip;
  final int staggerMs;
  final double scale;

  @override
  State<_SplitFlapDigitTile> createState() => _SplitFlapDigitTileState();
}

class _SplitFlapDigitTileState extends State<_SplitFlapDigitTile>
    with SingleTickerProviderStateMixin {
  static const double _borderWidth = 1.0;

  late final AnimationController _controller;
  late String _currentChar;
  late String _previousChar;
  bool _activeReverseFlip = false;
  Timer? _staggerTimer;

  @override
  void initState() {
    super.initState();
    _currentChar = widget.char;
    _previousChar = widget.char;
    _activeReverseFlip = widget.reverseFlip;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(_SplitFlapDigitTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.char != widget.char) {
      _staggerTimer?.cancel();
      _staggerTimer = null;
      _previousChar = _currentChar;
      _currentChar = widget.char;
      _activeReverseFlip = widget.reverseFlip;

      if (widget.staggerMs <= 0) {
        unawaited(_controller.forward(from: 0.0));
      } else {
        _controller.value = 0.0;
        _staggerTimer = Timer(
          Duration(milliseconds: widget.staggerMs),
          () {
            _staggerTimer = null;
            if (mounted) {
              unawaited(_controller.forward(from: 0.0));
            }
          },
        );
      }
    }
  }

  @override
  void dispose() {
    _staggerTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = widget.isDark || widget.palette.isSilver;
    final bool isDecimal = widget.isDecimal;
    final double sc = widget.scale;
    final double tileWidth = (isDecimal
            ? _SplitFlapDigitTile.decimalWidth
            : _SplitFlapDigitTile.integerWidth) *
        sc;
    final double tileHeight = (isDecimal
            ? _SplitFlapDigitTile.decimalHeight
            : _SplitFlapDigitTile.integerHeight) *
        sc;
    final double fontSize = (isDecimal
            ? _SplitFlapDigitTile.decimalFontSize
            : _SplitFlapDigitTile.integerFontSize) *
        sc;
    final double innerHeight = tileHeight - _borderWidth * 2.0;
    final double halfHeight = innerHeight / 2.0;

    final Color frameBorder = isDark
        ? const Color(0xFF473F45)
        : const Color(0xFFB59B82).withValues(alpha: 0.72);

    return Container(
      width: tileWidth,
      height: tileHeight,
      decoration: widget.palette.isSpecial
          ? _flapFrame(widget.palette, sc)
          : BoxDecoration(
              color: isDark ? const Color(0xFF100E12) : const Color(0xFFE7D7C3),
              borderRadius: BorderRadius.circular((isDecimal ? 4.4 : 5.2) * sc),
              border: Border.all(color: frameBorder),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: (isDark ? Colors.black : const Color(0xFF7B573A))
                      .withValues(alpha: isDark ? 0.62 : 0.18),
                  blurRadius: 3.2,
                  offset: const Offset(0, 1.6),
                ),
              ],
            ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular((isDecimal ? 3.4 : 4.2) * sc),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? _) {
            final double t = _controller.value;
            final bool isActivelyFlipping =
                _controller.isAnimating && t > 0.0 && t < 1.0;

            if (!isActivelyFlipping) {
              // At rest (or waiting for stagger start): render a single
              // unclipped centered digit over the split-card backdrop so
              // there is never any subpixel seam offset between halves.
              final String restingChar =
                  t <= 0.0 ? _previousChar : _currentChar;
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  _FlapStaticBackdrop(
                    palette: widget.palette,
                    halfHeight: halfHeight,
                    isDark: isDark,
                  ),
                  Center(
                    child: _FlapGlyphText(
                      char: restingChar,
                      digitColor: widget.digitColor,
                      fontSize: fontSize,
                    ),
                  ),
                  _FlapCenterHinge(
                    halfHeight: halfHeight,
                    isDark: isDark,
                    isDecimal: isDecimal,
                  ),
                ],
              );
            }

            final bool isFirstHalf = t < 0.5;
            final double firstPhase = Curves.easeIn.transform(
              (t * 2.0).clamp(0.0, 1.0),
            );
            final double secondPhase = Curves.easeOutCubic.transform(
              ((t - 0.5) * 2.0).clamp(0.0, 1.0),
            );

            if (_activeReverseFlip) {
              // Reverse upward mechanical flip for Undo:
              // Phase 1: lower half lifts upward from flat to horizontal (0 -> +pi/2),
              //          revealing restored `_currentChar` on the lower background.
              // Phase 2: upper half unfolds upward from horizontal to flat (-pi/2 -> 0),
              //          covering `_previousChar` with restored `_currentChar`.
              final Matrix4 reverseBottomMatrix = Matrix4.identity()
                ..setEntry(3, 2, 0.0045)
                ..rotateX(firstPhase * (math.pi / 2.0));

              final Matrix4 reverseTopMatrix = Matrix4.identity()
                ..setEntry(3, 2, 0.0045)
                ..rotateX(-(1.0 - secondPhase) * (math.pi / 2.0));

              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // 1. Static background upper half (holds old char until covered).
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: halfHeight,
                    child: _FlapHalfFace(
                      palette: widget.palette,
                      char: _previousChar,
                      fullHeight: innerHeight,
                      fontSize: fontSize,
                      isTop: true,
                      isDark: isDark,
                      digitColor: widget.digitColor,
                      shadeAlpha:
                          !isFirstHalf ? (1.0 - secondPhase) * 0.24 : 0.0,
                    ),
                  ),

                  // 2. Static background lower half (reveals restored new char).
                  Positioned(
                    top: halfHeight,
                    left: 0,
                    right: 0,
                    height: halfHeight,
                    child: _FlapHalfFace(
                      palette: widget.palette,
                      char: _currentChar,
                      fullHeight: innerHeight,
                      fontSize: fontSize,
                      isTop: false,
                      isDark: isDark,
                      digitColor: widget.digitColor,
                      shadeAlpha: isFirstHalf ? (1.0 - firstPhase) * 0.22 : 0.0,
                    ),
                  ),

                  // 3. Moving lower flap folding upward (0 -> +pi/2).
                  if (isFirstHalf)
                    Positioned(
                      top: halfHeight,
                      left: 0,
                      right: 0,
                      height: halfHeight,
                      child: Transform(
                        alignment: Alignment.topCenter,
                        transform: reverseBottomMatrix,
                        child: _FlapHalfFace(
                          palette: widget.palette,
                          char: _previousChar,
                          fullHeight: innerHeight,
                          fontSize: fontSize,
                          isTop: false,
                          isDark: isDark,
                          digitColor: widget.digitColor,
                          shadeAlpha: firstPhase * 0.34,
                        ),
                      ),
                    ),

                  // 4. Moving upper flap unfolding upward onto top half (-pi/2 -> 0).
                  if (!isFirstHalf)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: halfHeight,
                      child: Transform(
                        alignment: Alignment.bottomCenter,
                        transform: reverseTopMatrix,
                        child: _FlapHalfFace(
                          palette: widget.palette,
                          char: _currentChar,
                          fullHeight: innerHeight,
                          fontSize: fontSize,
                          isTop: true,
                          isDark: isDark,
                          digitColor: widget.digitColor,
                          shadeAlpha: (1.0 - secondPhase) * 0.28,
                        ),
                      ),
                    ),

                  // 5. Softened physical split seam & side hinge pins.
                  _FlapCenterHinge(
                    halfHeight: halfHeight,
                    isDark: isDark,
                    isDecimal: isDecimal,
                  ),
                ],
              );
            }

            // Dynamic perspective matrices for forward top-dropping and
            // bottom-landing flaps.
            final Matrix4 topFlapMatrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0045)
              ..rotateX(-firstPhase * (math.pi / 2.0));

            final Matrix4 bottomFlapMatrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0045)
              ..rotateX((1.0 - secondPhase) * (math.pi / 2.0));

            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                // 1. Static background upper half (shows target new char).
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: halfHeight,
                  child: _FlapHalfFace(
                    palette: widget.palette,
                    char: _currentChar,
                    fullHeight: innerHeight,
                    fontSize: fontSize,
                    isTop: true,
                    isDark: isDark,
                    digitColor: widget.digitColor,
                    shadeAlpha: isFirstHalf ? (1.0 - firstPhase) * 0.22 : 0.0,
                  ),
                ),

                // 2. Static background lower half (shows old char until covered).
                Positioned(
                  top: halfHeight,
                  left: 0,
                  right: 0,
                  height: halfHeight,
                  child: _FlapHalfFace(
                    palette: widget.palette,
                    char: _previousChar,
                    fullHeight: innerHeight,
                    fontSize: fontSize,
                    isTop: false,
                    isDark: isDark,
                    digitColor: widget.digitColor,
                    shadeAlpha: !isFirstHalf ? (1.0 - secondPhase) * 0.26 : 0.0,
                  ),
                ),

                // 3. Moving upper flap folding downward (0 -> -pi/2).
                if (isFirstHalf)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: halfHeight,
                    child: Transform(
                      alignment: Alignment.bottomCenter,
                      transform: topFlapMatrix,
                      child: _FlapHalfFace(
                        palette: widget.palette,
                        char: _previousChar,
                        fullHeight: innerHeight,
                        fontSize: fontSize,
                        isTop: true,
                        isDark: isDark,
                        digitColor: widget.digitColor,
                        shadeAlpha: firstPhase * 0.36,
                      ),
                    ),
                  ),

                // 4. Moving lower flap unfolding onto lower half (+pi/2 -> 0).
                if (!isFirstHalf)
                  Positioned(
                    top: halfHeight,
                    left: 0,
                    right: 0,
                    height: halfHeight,
                    child: Transform(
                      alignment: Alignment.topCenter,
                      transform: bottomFlapMatrix,
                      child: _FlapHalfFace(
                        palette: widget.palette,
                        char: _currentChar,
                        fullHeight: innerHeight,
                        fontSize: fontSize,
                        isTop: false,
                        isDark: isDark,
                        digitColor: widget.digitColor,
                        shadeAlpha: (1.0 - secondPhase) * 0.30,
                      ),
                    ),
                  ),

                // 5. Softened physical split seam & side hinge pins.
                _FlapCenterHinge(
                  halfHeight: halfHeight,
                  isDark: isDark,
                  isDecimal: isDecimal,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Unified two-half card surface rendered behind a resting digit with creamy
/// ceramic (light) or graphite precision (dark) shading between upper and
/// lower flip blades.
class _FlapStaticBackdrop extends StatelessWidget {
  const _FlapStaticBackdrop({
    required this.palette,
    required this.halfHeight,
    required this.isDark,
  });
  final ThemePalette palette;

  final double halfHeight;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final List<Color> topColors = _flapFaceColors(palette, true) ??
        (isDark
            ? const <Color>[
                Color(0xFF2D282E),
                Color(0xFF242026),
                Color(0xFF1C181E),
              ]
            : const <Color>[
                Color(0xFFFFFDF9),
                Color(0xFFFAF2E7),
                Color(0xFFF3E6D6),
              ]);
    final List<Color> bottomColors = _flapFaceColors(palette, false) ??
        (isDark
            ? const <Color>[
                Color(0xFF171419),
                Color(0xFF211D23),
                Color(0xFF29242B),
              ]
            : const <Color>[
                Color(0xFFEBDDD0),
                Color(0xFFF5EAE0),
                Color(0xFFFDF8F1),
              ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: halfHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.65, 1.0],
                colors: topColors,
              ),
            ),
          ),
        ),
        SizedBox(
          height: halfHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.42, 1.0],
                colors: bottomColors,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Softened 0.9px mechanical split seam, delicate micro specular lip on the
/// lower half-flap, and subtle side hinge pins that preserve full digit
/// legibility.
class _FlapCenterHinge extends StatelessWidget {
  const _FlapCenterHinge({
    required this.halfHeight,
    required this.isDark,
    required this.isDecimal,
  });

  final double halfHeight;
  final bool isDark;
  final bool isDecimal;

  @override
  Widget build(BuildContext context) {
    final double pinWidth = isDecimal ? 1.5 : 1.8;
    final double pinHeight = isDecimal ? 3.8 : 4.4;

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Subtle inner top specular edge on upper blade.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 0.85,
            child: ColoredBox(
              color: isDark
                  ? const Color(0xFFDCEBFF).withValues(alpha: 0.09)
                  : const Color(0xFFFFFDF9).withValues(alpha: 0.88),
            ),
          ),
          // Softened 0.9px horizontal mechanical split seam.
          Positioned(
            top: halfHeight - 0.45,
            left: 0,
            right: 0,
            height: 0.9,
            child: ColoredBox(
              color: isDark
                  ? Colors.black.withValues(alpha: 0.38)
                  : const Color(0xFF2B2822).withValues(alpha: 0.18),
            ),
          ),
          // Delicate micro specular catch-light lip right below the seam.
          Positioned(
            top: halfHeight + 0.45,
            left: 2.0,
            right: 2.0,
            height: 0.75,
            child: ColoredBox(
              color: isDark
                  ? const Color(0xFFDCEBFF).withValues(alpha: 0.09)
                  : const Color(0xFFFFFDF9).withValues(alpha: 0.58),
            ),
          ),
          // Left softened hinge notch + metallic pivot pin.
          Positioned(
            top: halfHeight - pinHeight / 2.0,
            left: 0,
            width: pinWidth,
            height: pinHeight,
            child: _SideHingePin(isDark: isDark, isLeft: true),
          ),
          // Right softened hinge notch + metallic pivot pin.
          Positioned(
            top: halfHeight - pinHeight / 2.0,
            right: 0,
            width: pinWidth,
            height: pinHeight,
            child: _SideHingePin(isDark: isDark, isLeft: false),
          ),
        ],
      ),
    );
  }
}

class _SideHingePin extends StatelessWidget {
  const _SideHingePin({
    required this.isDark,
    required this.isLeft,
  });

  final bool isDark;
  final bool isLeft;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withValues(alpha: 0.46)
            : const Color(0xFF4A453B).withValues(alpha: 0.28),
        borderRadius: BorderRadius.horizontal(
          right: isLeft ? const Radius.circular(1.0) : Radius.zero,
          left: isLeft ? Radius.zero : const Radius.circular(1.0),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          top: 0.75,
          bottom: 0.75,
          right: isLeft ? 0.5 : 0.0,
          left: isLeft ? 0.0 : 0.5,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? <Color>[
                      const Color(0xFF646E82).withValues(alpha: 0.65),
                      const Color(0xFF3F4655).withValues(alpha: 0.60),
                    ]
                  : <Color>[
                      const Color(0xFFB5B0A4).withValues(alpha: 0.75),
                      const Color(0xFF8C867A).withValues(alpha: 0.65),
                    ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Strictly centered tabular glyph used identically by resting and flipping faces.
class _FlapGlyphText extends StatelessWidget {
  const _FlapGlyphText({
    required this.char,
    required this.digitColor,
    required this.fontSize,
  });

  final String char;
  final Color digitColor;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Text(
      char,
      textAlign: TextAlign.center,
      textHeightBehavior: const TextHeightBehavior(
        applyHeightToFirstAscent: false,
        applyHeightToLastDescent: false,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        height: 1.0,
        leadingDistribution: TextLeadingDistribution.even,
        color: digitColor,
        fontFeatures: const <FontFeature>[
          FontFeature.tabularFigures(),
        ],
      ),
    );
  }
}

/// Renders either the clipped upper or lower half of a mechanical flip card
/// during active 3D transition frames.
class _FlapHalfFace extends StatelessWidget {
  const _FlapHalfFace({
    required this.palette,
    required this.char,
    required this.fullHeight,
    required this.fontSize,
    required this.isTop,
    required this.isDark,
    required this.digitColor,
    required this.shadeAlpha,
  });
  final ThemePalette palette;

  final String char;
  final double fullHeight;
  final double fontSize;
  final bool isTop;
  final bool isDark;
  final Color digitColor;
  final double shadeAlpha;

  @override
  Widget build(BuildContext context) {
    final List<Color> gradientColors = _flapFaceColors(palette, isTop) ??
        (isDark
            ? (isTop
                ? const <Color>[
                    Color(0xFF2D282E),
                    Color(0xFF242026),
                    Color(0xFF1C181E),
                  ]
                : const <Color>[
                    Color(0xFF171419),
                    Color(0xFF211D23),
                    Color(0xFF29242B),
                  ])
            : (isTop
                ? const <Color>[
                    Color(0xFFFFFDF9),
                    Color(0xFFFAF2E7),
                    Color(0xFFF3E6D6),
                  ]
                : const <Color>[
                    Color(0xFFEBDDD0),
                    Color(0xFFF5EAE0),
                    Color(0xFFFDF8F1),
                  ]));

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: isTop
                    ? const <double>[0.0, 0.65, 1.0]
                    : const <double>[0.0, 0.42, 1.0],
                colors: gradientColors,
              ),
            ),
          ),
          OverflowBox(
            minHeight: fullHeight,
            maxHeight: fullHeight,
            alignment: isTop ? Alignment.topCenter : Alignment.bottomCenter,
            child: Center(
              child: _FlapGlyphText(
                char: char,
                digitColor: digitColor,
                fontSize: fontSize,
              ),
            ),
          ),
          if (shadeAlpha > 0.001)
            ColoredBox(
              color:
                  Colors.black.withValues(alpha: shadeAlpha.clamp(0.0, 0.65)),
            ),
        ],
      ),
    );
  }
}

BoxDecoration _flapFrame(ThemePalette palette, double scale) {
  final bool dark = palette.isDarkSurface;
  if (palette.isSilver) {
    return BoxDecoration(
      color: dark ? const Color(0xFF0A0C10) : Colors.black,
      borderRadius: BorderRadius.circular(5 * scale),
      border: Border.all(
        color: dark ? const Color(0xFF474E5D) : Colors.black,
        width: dark ? 0.85 : 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.72 : 0.54),
          blurRadius: 2,
          offset: const Offset(0, -1),
        ),
        BoxShadow(
          color: dark
              ? const Color(0xFF8C95A8).withValues(alpha: 0.25)
              : Colors.white,
          blurRadius: 1,
          offset: const Offset(0, 1),
        ),
      ],
    );
  }
  return BoxDecoration(
    color: dark ? const Color(0xFF171E3E) : const Color(0xFFEFF4FF),
    borderRadius: BorderRadius.circular(5 * scale),
    border: Border.all(
      color: dark
          ? const Color(0xFF84BFFF).withValues(alpha: 0.55)
          : Colors.white,
    ),
    boxShadow: [
      BoxShadow(
        color: dark ? const Color(0xAA040614) : const Color(0x884354AD),
        blurRadius: 2,
        offset: const Offset(0, -1),
      ),
      BoxShadow(
        color: dark
            ? const Color(0xFF9DE6FF).withValues(alpha: 0.24)
            : Colors.white,
        blurRadius: 1,
        offset: const Offset(0, 1),
      ),
    ],
  );
}

List<Color>? _flapFaceColors(ThemePalette palette, bool top) {
  final bool dark = palette.isDarkSurface;
  if (palette.isSilver) {
    if (dark) {
      return top
          ? const [Color(0xFF0B0D12), Color(0xFF1A1E27), Color(0xFF12151C)]
          : const [Color(0xFF0E1016), Color(0xFF161A22), Color(0xFF232834)];
    }
    return top
        ? const [Color(0xFF030305), Color(0xFF17171A), Color(0xFF101012)]
        : const [Color(0xFF050507), Color(0xFF101012), Color(0xFF242427)];
  }
  if (palette.isCrystal) {
    if (dark) {
      return top
          ? const [Color(0xFF253063), Color(0xFF1B234A), Color(0xFF161C3D)]
          : const [Color(0xFF182045), Color(0xFF222C5B), Color(0xFF2D3974)];
    }
    return top
        ? const [Color(0xFFABB5EE), Colors.white, Color(0xFFEEF2FF)]
        : const [Color(0xFFD3DBFF), Colors.white, Color(0xFFB7C4FF)];
  }
  return null;
}
