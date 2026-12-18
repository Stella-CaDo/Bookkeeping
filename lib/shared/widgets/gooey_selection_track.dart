import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// A single metaball oval primitive used by [GooeyLiquidPainter].
class GooeyBlobOval {
  /// Creates a [GooeyBlobOval].
  const GooeyBlobOval({
    required this.cx,
    required this.cy,
    required this.rx,
    required this.ry,
  });

  /// Center X coordinate in local pixels.
  final double cx;

  /// Center Y coordinate in local pixels.
  final double cy;

  /// Horizontal semi-axis radius.
  final double rx;

  /// Vertical semi-axis radius.
  final double ry;

  /// Bounding rectangle for `canvas.drawOval`.
  Rect get rect => Rect.fromLTRB(cx - rx, cy - ry, cx + rx, cy + ry);
}

/// Evaluated per-frame sticky liquid geometry between any two rectangular slots
/// (equal-width OR variable-width, pills OR cards).
class GooeyRectGeometry {
  /// Creates a [GooeyRectGeometry].
  const GooeyRectGeometry({
    required this.mainRect,
    required this.mainRadius,
    required this.metaballSigma,
    required this.useMetaballLayer,
    required this.secondaryOvals,
    required this.stretchIntensity,
  });

  /// Primary launching/settling jelly rectangle.
  final Rect mainRect;

  /// Corner radius of [mainRect].
  final double mainRadius;

  /// Gaussian blur sigma for metaball fusion (`0.0` at rest).
  final double metaballSigma;

  /// Whether the cached metaball `ImageFilter` `saveLayer` pass is active.
  final bool useMetaballLayer;

  /// Clinging origin anchor blob, concave meniscus bridge drops, and detached
  /// snap-back droplet fused with [mainRect].
  final List<GooeyBlobOval> secondaryOvals;

  /// Normalized stretch intensity (`0.0..1.0`).
  final double stretchIntensity;

  /// Pure-math sticky-liquid transition from [fromRect] to [toRect] at
  /// progress [t] (`0.0..1.0`), using the exact same viscous pinch-off,
  /// snap-back slurp, and elastic jelly jiggle physics as `GooeyBottomNavBar`.
  static GooeyRectGeometry computeRectTransition({
    required Rect fromRect,
    required Rect toRect,
    required double t,
    required double cornerRadius,
    double peakSigma = 5.2,
  }) {
    final double clampedT = t.clamp(0.0, 1.0);
    final double deltaX = toRect.center.dx - fromRect.center.dx;
    final double absDeltaX = deltaX.abs();
    final double baseH = toRect.height;
    final double cy = toRect.center.dy;

    if (absDeltaX < 1.0 || clampedT <= 0.0 || clampedT >= 1.0) {
      final Rect settled = clampedT >= 1.0 ? toRect : fromRect;
      return GooeyRectGeometry(
        mainRect: settled,
        mainRadius: math.min(cornerRadius, settled.height * 0.5),
        metaballSigma: 0.0,
        useMetaballLayer: false,
        secondaryOvals: const <GooeyBlobOval>[],
        stretchIntensity: 0.0,
      );
    }

    const double pinchOffT = 0.44;
    const double absorbCompleteT = 0.70;
    const double metaballEndT = 0.78;

    final double dir = deltaX >= 0.0 ? 1.0 : -1.0;
    final double refWidth = math.max(24.0, (fromRect.width + toRect.width) * 0.5);
    final double spanRatio = (absDeltaX / refWidth).clamp(0.45, 3.0);

    // 1. Launching jelly head: surges quickly into destination while transferring
    // mass into the clinging origin blob to open a visible concave neck.
    final double headPhase = (clampedT / 0.58).clamp(0.0, 1.0);
    final double headEase = 1.0 - math.pow(1.0 - headPhase, 3.3).toDouble();

    final double settleU = ((clampedT - 0.46) / 0.54).clamp(0.0, 1.0);
    final double overshoot = settleU > 0.0
        ? math.sin(settleU * math.pi * 2.1) *
            math.exp(-settleU * 4.5) *
            (4.2 + 1.6 * spanRatio) *
            dir
        : 0.0;

    final double headCenterX =
        ui.lerpDouble(fromRect.center.dx, toRect.center.dx, headEase)! +
            overshoot;
    final double targetW =
        ui.lerpDouble(fromRect.width, toRect.width, headEase)!;

    final double splitCurve =
        math.sin((clampedT / absorbCompleteT).clamp(0.0, 1.0) * math.pi);
    final double stretchIntensity =
        (splitCurve * (0.78 + 0.22 * math.min(spanRatio, 2.0))).clamp(0.0, 1.0);

    final double wobbleU = ((clampedT - 0.60) / 0.40).clamp(0.0, 1.0);
    final double landingJiggle = wobbleU > 0.0
        ? math.sin(wobbleU * math.pi * 2.4) *
            math.exp(-wobbleU * 4.6) *
            (0.068 + 0.016 * spanRatio)
        : 0.0;

    final double headW =
        targetW * (1.0 - 0.22 * splitCurve + landingJiggle * 0.85);
    final double headH =
        (baseH * (1.0 - 0.07 * splitCurve - landingJiggle * 0.80))
            .clamp(baseH * 0.80, baseH * 1.05);

    final Rect mainRect = Rect.fromCenter(
      center: Offset(headCenterX, cy),
      width: math.max(18.0, headW),
      height: math.max(18.0, headH),
    );

    // 2. Clinging origin anchor + concave meniscus bridge + snap-back droplet.
    final List<GooeyBlobOval> ovals = <GooeyBlobOval>[];
    if (clampedT < absorbCompleteT) {
      final double headTailX = dir > 0.0
          ? mainRect.left + math.min(headH * 0.42, mainRect.width * 0.32)
          : mainRect.right - math.min(headH * 0.42, mainRect.width * 0.32);

      if (clampedT < pinchOffT) {
        final double u = clampedT / pinchOffT;
        final double anchorPull = _smoothstep(u) * 0.15;
        final double anchorX = fromRect.center.dx + deltaX * anchorPull;
        final double anchorRx =
            (fromRect.width * 0.34) * (1.0 - 0.52 * u) + baseH * 0.12;
        final double anchorRy = (baseH * 0.43) * (1.0 - 0.40 * u) + 3.0;
        ovals.add(
          GooeyBlobOval(cx: anchorX, cy: cy, rx: anchorRx, ry: anchorRy),
        );

        final double gap = (headTailX - anchorX).abs();
        if (gap > 5.0) {
          final int bridgeCount = (gap / 10.0).ceil().clamp(4, 14);
          final double stepSpan = gap / (bridgeCount + 1);
          final double pinchProgress = _smoothstep((u - 0.12) / 0.88);
          for (int i = 1; i <= bridgeCount; i++) {
            final double frac = i / (bridgeCount + 1);
            final double bx = ui.lerpDouble(anchorX, headTailX, frac)!;
            final double waistPinch =
                math.pow(math.sin(frac * math.pi), 0.85).toDouble();
            final double endFlare = 1.0 - waistPinch;
            final double ry = baseH *
                (0.28 * endFlare +
                    0.24 * waistPinch * (1.0 - 0.90 * pinchProgress)) *
                (1.0 - 0.24 * u);
            if (ry >= 3.6) {
              final double rx = math.max(stepSpan * 0.96, ry * 1.12);
              ovals.add(GooeyBlobOval(cx: bx, cy: cy, rx: rx, ry: ry));
            }
          }
        }
      } else {
        final double snapU =
            ((clampedT - pinchOffT) / (absorbCompleteT - pinchOffT))
                .clamp(0.0, 1.0);
        final double snapEase = snapU * snapU * (0.55 + 0.45 * snapU);
        final double anchorStart = fromRect.center.dx + deltaX * 0.15;
        final double dropX = ui.lerpDouble(anchorStart, headTailX, snapEase)!;
        final double dropR = (baseH * 0.26) * (1.0 - 0.30 * snapEase);
        ovals.add(
          GooeyBlobOval(
            cx: dropX,
            cy: cy,
            rx: dropR * (1.28 + 0.42 * math.sin(snapU * math.pi)),
            ry: dropR * (0.90 - 0.18 * math.sin(snapU * math.pi)),
          ),
        );

        if (snapU < 0.74) {
          final double trailU = (snapU / 0.74).clamp(0.0, 1.0);
          final double beadX = ui.lerpDouble(
            anchorStart,
            dropX - dir * dropR * 0.62,
            trailU * 0.88,
          )!;
          final double beadR = (baseH * 0.14) * (1.0 - trailU * 0.62);
          if (beadR > 2.0) {
            ovals.add(
              GooeyBlobOval(
                cx: beadX,
                cy: cy,
                rx: beadR * 1.15,
                ry: beadR * 0.85,
              ),
            );
          }
        }
      }
    }

    final bool useMetaball = clampedT < metaballEndT;
    double sigma = 0.0;
    if (useMetaball) {
      final double rampIn = _smoothstep(clampedT / 0.06);
      final double rampOut =
          1.0 - _smoothstep((clampedT - 0.68) / (metaballEndT - 0.68));
      sigma = (peakSigma * rampIn * rampOut).clamp(0.45, peakSigma);
    }

    return GooeyRectGeometry(
      mainRect: mainRect,
      mainRadius: math.min(cornerRadius, headH * 0.5),
      metaballSigma: sigma,
      useMetaballLayer: useMetaball,
      secondaryOvals: ovals,
      stretchIntensity: stretchIntensity,
    );
  }

  /// Resolves transition duration scaled subtly by pixel travel distance.
  static Duration durationForTravel(double distancePx, double refSlotWidth) {
    final double slots =
        (distancePx.abs() / math.max(24.0, refSlotWidth)).clamp(0.5, 4.0);
    return Duration(milliseconds: (340 + slots * 42).round());
  }

  static double _smoothstep(double x) {
    final double p = x.clamp(0.0, 1.0);
    return p * p * (3.0 - 2.0 * p);
  }
}

/// High-performance cached-filter painter rendering any [GooeyRectGeometry]
/// as a glossy, viscous liquid capsule/card with optional top specular sheen,
/// soft shadow, and resting rim border.
class GooeyLiquidPainter extends CustomPainter {
  /// Creates a [GooeyLiquidPainter].
  const GooeyLiquidPainter({
    required this.geometry,
    required this.fillColors,
    required this.borderColor,
    required this.shadowColor,
    this.borderWidth = 1.0,
    this.sheenAlpha = 0.26,
    this.shadowBlur = 7.0,
    this.shadowOffsetY = 2.0,
  });

  /// Live liquid geometry evaluated for this frame.
  final GooeyRectGeometry geometry;

  /// Vertical gradient colors filling the jelly mass (2 or 3 stops).
  final List<Color> fillColors;

  /// Resting rim border color (drawn when settled).
  final Color borderColor;

  /// Soft drop shadow color under the primary jelly mass + anchor blob.
  final Color shadowColor;

  /// Resting rim stroke width.
  final double borderWidth;

  /// Top specular glaze alpha (`0.0` disables sheen).
  final double sheenAlpha;

  /// Soft shadow blur radius (`0.0` disables shadow).
  final double shadowBlur;

  /// Soft shadow vertical offset.
  final double shadowOffsetY;

  static const double _metaballSlope = 22.0;
  static const double _metaballAlphaOffset255 =
      (0.5 - _metaballSlope / 2.0) * 255.0;

  static final Paint _whiteMaskPaint = Paint()
    ..color = Colors.white
    ..isAntiAlias = true;

  static const ui.ColorFilter _metaballThresholdFilter =
      ui.ColorFilter.matrix(<double>[
    0,
    0,
    0,
    0,
    255,
    0,
    0,
    0,
    0,
    255,
    0,
    0,
    0,
    0,
    255,
    0,
    0,
    0,
    _metaballSlope,
    _metaballAlphaOffset255,
  ]);

  static final Map<int, ui.ImageFilter> _filterCache = <int, ui.ImageFilter>{};

  static ui.ImageFilter _cachedFilter(double sigma) {
    final int q = (sigma * 4.0).round().clamp(1, 36);
    return _filterCache.putIfAbsent(q, () {
      final double qSigma = q * 0.25;
      return ui.ImageFilter.compose(
        outer: _metaballThresholdFilter,
        inner: ui.ImageFilter.blur(
          sigmaX: qSigma,
          sigmaY: qSigma,
          tileMode: TileMode.decal,
        ),
      );
    });
  }

  void _paintFillAndSheen(
    Canvas canvas, {
    required Rect paintBounds,
    required Rect verticalRef,
    required bool isMasked,
  }) {
    final List<double>? stops = fillColors.length == 3
        ? const <double>[0.0, 0.52, 1.0]
        : null;
    final Paint bodyPaint = Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        Offset(verticalRef.center.dx, verticalRef.top),
        Offset(verticalRef.center.dx, verticalRef.bottom),
        fillColors,
        stops,
      );

    if (isMasked) {
      bodyPaint.blendMode = BlendMode.srcIn;
      canvas.drawRect(paintBounds, bodyPaint);
    } else {
      final RRect rrect = RRect.fromRectAndRadius(
        geometry.mainRect,
        Radius.circular(geometry.mainRadius),
      );
      canvas.drawRRect(rrect, bodyPaint);
    }

    if (sheenAlpha > 0.005) {
      final double specH = verticalRef.height * 0.42;
      final Paint sheenPaint = Paint()
        ..isAntiAlias = true
        ..blendMode = isMasked ? BlendMode.srcATop : BlendMode.srcOver
        ..shader = ui.Gradient.linear(
          Offset(verticalRef.center.dx, verticalRef.top),
          Offset(verticalRef.center.dx, verticalRef.top + specH),
          <Color>[
            Colors.white.withValues(alpha: sheenAlpha),
            Colors.white.withValues(alpha: 0.0),
          ],
        );
      if (isMasked) {
        canvas.drawRect(
          Rect.fromLTRB(
            paintBounds.left,
            paintBounds.top,
            paintBounds.right,
            verticalRef.top + specH,
          ),
          sheenPaint,
        );
      } else {
        final RRect rrect = RRect.fromRectAndRadius(
          geometry.mainRect,
          Radius.circular(geometry.mainRadius),
        );
        canvas.save();
        canvas.clipRRect(rrect);
        canvas.drawRect(
          Rect.fromLTWH(
            geometry.mainRect.left,
            geometry.mainRect.top,
            geometry.mainRect.width,
            specH,
          ),
          sheenPaint,
        );
        canvas.restore();
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || geometry.mainRect.isEmpty) {
      return;
    }

    final Rect fullBounds = Offset.zero & size;
    final Rect mainRect = geometry.mainRect;
    final RRect mainRRect = RRect.fromRectAndRadius(
      mainRect,
      Radius.circular(geometry.mainRadius),
    );

    // Soft drop shadow under primary jelly mass + origin anchor blob only.
    if (shadowBlur > 0.0 && shadowColor.a > 0.0) {
      final Paint shadowPaint = Paint()
        ..color = shadowColor
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, shadowBlur);
      final Offset shift = Offset(0.0, shadowOffsetY);
      canvas.drawRRect(mainRRect.shift(shift), shadowPaint);
      if (geometry.secondaryOvals.isNotEmpty) {
        canvas.drawOval(
          geometry.secondaryOvals.first.rect.shift(shift),
          shadowPaint,
        );
      }
    }

    // Crisp zero-saveLayer vector path at rest.
    if (!geometry.useMetaballLayer) {
      _paintFillAndSheen(
        canvas,
        paintBounds: fullBounds,
        verticalRef: mainRect,
        isMasked: false,
      );
      if (borderWidth > 0.0 && borderColor.a > 0.0) {
        final Paint stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..isAntiAlias = true
          ..color = borderColor;
        canvas.drawRRect(mainRRect.deflate(borderWidth * 0.5), stroke);
      }
      return;
    }

    // Tight-bounds metaball fusion pass.
    double minX = mainRect.left;
    double maxX = mainRect.right;
    double minY = mainRect.top;
    double maxY = mainRect.bottom;
    for (final GooeyBlobOval oval in geometry.secondaryOvals) {
      final Rect r = oval.rect;
      if (r.left < minX) minX = r.left;
      if (r.right > maxX) maxX = r.right;
      if (r.top < minY) minY = r.top;
      if (r.bottom > maxY) maxY = r.bottom;
    }
    final double pad = geometry.metaballSigma * 2.8 + 4.0;
    final Rect layerBounds = Rect.fromLTRB(
      math.max(fullBounds.left, minX - pad),
      math.max(fullBounds.top, minY - pad),
      math.min(fullBounds.right, maxX + pad),
      math.min(fullBounds.bottom, maxY + pad),
    );

    canvas.saveLayer(layerBounds, Paint());
    canvas.saveLayer(
      layerBounds,
      Paint()..imageFilter = _cachedFilter(geometry.metaballSigma),
    );
    canvas.drawRRect(mainRRect, _whiteMaskPaint);
    for (final GooeyBlobOval oval in geometry.secondaryOvals) {
      canvas.drawOval(oval.rect, _whiteMaskPaint);
    }
    canvas.restore();

    _paintFillAndSheen(
      canvas,
      paintBounds: layerBounds,
      verticalRef: mainRect,
      isMasked: true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(GooeyLiquidPainter oldDelegate) {
    return oldDelegate.geometry != geometry ||
        !listEquals(oldDelegate.fillColors, fillColors) ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.sheenAlpha != sheenAlpha;
  }
}

/// Reusable equal-width sticky-gooey segmented track (ideal for 2-tab bars,
/// 3-card material theme pickers, and quick-day strips).
class GooeyEqualTrack extends StatefulWidget {
  /// Creates a [GooeyEqualTrack].
  const GooeyEqualTrack({
    required this.itemCount,
    required this.selectedIndex,
    required this.fillColors,
    required this.borderColor,
    required this.shadowColor,
    required this.child,
    super.key,
    this.gap = 0.0,
    this.cornerRadius = 12.0,
    this.borderWidth = 1.0,
    this.sheenAlpha = 0.24,
    this.shadowBlur = 7.0,
    this.peakSigma = 5.2,
  });

  /// Number of equal-width columns laid out inside [child].
  final int itemCount;

  /// Currently selected slot index (`0 .. itemCount - 1`), or `-1` for none.
  final int selectedIndex;

  /// Gradient colors of the gooey selection indicator.
  final List<Color> fillColors;

  /// Resting rim color of the indicator.
  final Color borderColor;

  /// Drop shadow color of the indicator.
  final Color shadowColor;

  /// Foreground row of interactive items rendered above the liquid indicator.
  final Widget child;

  /// Horizontal gap between adjacent equal-width items.
  final double gap;

  /// Corner radius of the selection capsule/card.
  final double cornerRadius;

  /// Resting rim border width.
  final double borderWidth;

  /// Specular sheen opacity.
  final double sheenAlpha;

  /// Drop shadow blur sigma.
  final double shadowBlur;

  /// Peak metaball blur sigma during stretch.
  final double peakSigma;

  @override
  State<GooeyEqualTrack> createState() => _GooeyEqualTrackState();
}

class _GooeyEqualTrackState extends State<GooeyEqualTrack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _fromPos = 0.0;
  double _toPos = 0.0;

  @override
  void initState() {
    super.initState();
    final double initial = widget.selectedIndex.clamp(0, widget.itemCount - 1).toDouble();
    _fromPos = initial;
    _toPos = initial;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(GooeyEqualTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex &&
        widget.selectedIndex >= 0 &&
        widget.selectedIndex < widget.itemCount) {
      final bool disableAnimations =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      final double currentPos = oldWidget.selectedIndex < 0
          ? widget.selectedIndex.toDouble()
          : _currentVisualPos();
      _fromPos = currentPos;
      _toPos = widget.selectedIndex.toDouble();
      if (disableAnimations || (_toPos - _fromPos).abs() < 0.01) {
        _controller.value = 1.0;
      } else {
        final double dist = (_toPos - _fromPos).abs();
        _controller.duration = Duration(
          milliseconds: (340 + dist.clamp(0.5, 3.0) * 52).round(),
        );
        unawaited(_controller.forward(from: 0.0));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _currentVisualPos() {
    if (!_controller.isAnimating) {
      return _toPos;
    }
    final double headPhase = (_controller.value / 0.58).clamp(0.0, 1.0);
    final double headEase = 1.0 - math.pow(1.0 - headPhase, 3.3).toDouble();
    return ui.lerpDouble(_fromPos, _toPos, headEase)!;
  }

  Rect _rectForPos(double pos, Size size) {
    final int n = math.max(1, widget.itemCount);
    final double totalGaps = widget.gap * (n - 1);
    final double slotW = math.max(1.0, (size.width - totalGaps) / n);
    final double left = pos * (slotW + widget.gap);
    return Rect.fromLTWH(left, 0.0, slotW, size.height);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        if (widget.selectedIndex >= 0 &&
            widget.selectedIndex < widget.itemCount)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (BuildContext context, Widget? _) {
                    return LayoutBuilder(
                      builder: (BuildContext ctx, BoxConstraints constraints) {
                        final Size size = constraints.biggest;
                        if (size.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final Rect fromRect = _rectForPos(_fromPos, size);
                        final Rect toRect = _rectForPos(_toPos, size);
                        final GooeyRectGeometry geo =
                            GooeyRectGeometry.computeRectTransition(
                          fromRect: fromRect,
                          toRect: toRect,
                          t: _controller.value,
                          cornerRadius: widget.cornerRadius,
                          peakSigma: widget.peakSigma,
                        );
                        return CustomPaint(
                          painter: GooeyLiquidPainter(
                            geometry: geo,
                            fillColors: widget.fillColors,
                            borderColor: widget.borderColor,
                            shadowColor: widget.shadowColor,
                            borderWidth: widget.borderWidth,
                            sheenAlpha: widget.sheenAlpha,
                            shadowBlur: widget.shadowBlur,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        widget.child,
      ],
    );
  }
}
