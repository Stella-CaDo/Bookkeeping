import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Signature for custom icon builders rendered inside [GooeyBottomNavBar].
typedef GooeyNavIconBuilder = Widget Function(
  BuildContext context,
  Color color,
  double size,
  double coverage,
);

/// Descriptor for a single tab item inside [GooeyBottomNavBar].
class GooeyNavItem {
  /// Creates a [GooeyNavItem].
  const GooeyNavItem({
    required this.keyName,
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.iconBuilder,
  });

  /// Stable `ValueKey<String>` identifier used for testing and semantics.
  final String keyName;

  /// Short tab label rendered below the icon.
  final String label;

  /// Outlined / resting icon displayed when unselected.
  final IconData icon;

  /// Filled / emphasized icon displayed when engulfed by the active jelly blob.
  final IconData activeIcon;

  /// Optional custom vector icon builder driven by continuous gooey [coverage].
  final GooeyNavIconBuilder? iconBuilder;
}

/// A single metaball primitive (axis-aligned oval) contributing to the sticky
/// gooey liquid silhouette during a tab switch.
class GooeyMetaballOval {
  /// Creates a [GooeyMetaballOval].
  const GooeyMetaballOval({
    required this.cx,
    required this.cy,
    required this.rx,
    required this.ry,
  });

  /// Center X coordinate in track-local logical pixels.
  final double cx;

  /// Center Y coordinate in track-local logical pixels.
  final double cy;

  /// Horizontal semi-axis radius.
  final double rx;

  /// Vertical semi-axis radius.
  final double ry;

  /// Bounding rectangle for `canvas.drawOval`.
  Rect get rect => Rect.fromLTRB(cx - rx, cy - ry, cx + rx, cy + ry);
}

/// Complete per-frame geometry snapshot for the sticky gooey jelly indicator.
class GooeyNavGeometry {
  /// Creates a [GooeyNavGeometry].
  const GooeyNavGeometry({
    required this.mainPillRect,
    required this.mainPillRadius,
    required this.visualCenterX,
    required this.metaballSigma,
    required this.useMetaballLayer,
    required this.secondaryOvals,
    required this.stretchIntensity,
  });

  /// Primary elastic jelly capsule rectangle (the launching head capsule that
  /// compacts slightly in flight, absorbs the trailing snap-back droplet, and
  /// settles with a volume-preserving jelly jiggle).
  final Rect mainPillRect;

  /// Corner radius of [mainPillRect].
  final double mainPillRadius;

  /// Effective horizontal center of the primary jelly mass (used for
  /// interruptible mid-flight retargeting and tab highlight coverage).
  final double visualCenterX;

  /// Active Gaussian blur sigma for the metaball threshold filter (`0.0` idle).
  final double metaballSigma;

  /// Whether the GPU metaball threshold `saveLayer` should be used this frame.
  final bool useMetaballLayer;

  /// Sticky origin anchor blob, concave meniscus bridge drops, and detached
  /// snap-back droplet fused with [mainPillRect] via the metaball filter.
  final List<GooeyMetaballOval> secondaryOvals;

  /// Normalized stretch intensity in `0.0..1.0` for subtle specular & glow cues.
  final double stretchIntensity;
}

/// Pure-math sticky/gooey liquid physics kernel for [GooeyBottomNavBar].
///
/// Models a viscous jelly capsule moving along a recessed hardware rail:
/// 1. **Adhesive Hourglass Stretch (`0.00..0.44`)**: The main jelly head
///    contracts slightly and launches decisively toward the destination slot,
///    while a plump adhesive anchor blob clings at the origin slot. A tapering
///    chain of bridge metaballs spans the open gap between them, fusing under
///    Gaussian blur + alpha thresholding into an unmistakable concave liquid
///    meniscus neck.
/// 2. **Meniscus Snap-Off & Slurp (`0.44..0.70`)**: The waist thins past the
///    metaball threshold and visibly snaps apart; the detached anchor droplet
///    accelerates forward under surface tension and merges back into the rear
///    of the arriving capsule.
/// 3. **Elastic Jelly Settle (`0.70..1.00`)**: Once absorbed into a single
///    capsule, the metaball sigma ramps seamlessly to zero and the crisp vector
///    pill finishes with a damped, volume-preserving squash-and-stretch jiggle.
abstract final class GooeyNavMotionSpec {
  /// Peak Gaussian blur sigma used during sticky metaball fusion.
  static const double peakMetaballSigma = 5.6;

  /// Alpha-threshold ramp slope for crisp liquid metaball edges.
  static const double metaballSlope = 22.0;

  /// 5th-column alpha offset matching [metaballSlope] at the 0.50 contour.
  static const double metaballAlphaOffset255 =
      (0.5 - metaballSlope / 2.0) * 255.0;

  /// Normalized timeline instant when the concave viscous neck snaps apart.
  static const double pinchOffT = 0.44;

  /// Normalized timeline instant when the detached droplet finishes merging
  /// back into the arriving jelly capsule.
  static const double absorbCompleteT = 0.70;

  /// Normalized timeline instant when the metaball layer hands off seamlessly
  /// to direct vector rendering for the final damped settle.
  static const double metaballEndT = 0.78;

  /// Clamps [x] into `0.0..1.0`.
  static double clamp01(double x) => x.clamp(0.0, 1.0);

  /// Hermite smoothstep (`3p^2 - 2p^3`).
  static double smoothstep(double x) {
    final double p = clamp01(x);
    return p * p * (3.0 - 2.0 * p);
  }

  /// Resolves transition duration scaled subtly by slot travel distance so
  /// rapid switches feel crisp while cross-bar jumps showcase gooey stretch.
  static Duration durationForDistance(double slotDistance) {
    final double clamped = slotDistance.abs().clamp(0.0, 3.0);
    final int ms = (360 + clamped * 55).round();
    return Duration(milliseconds: ms);
  }

  /// Computes the horizontal center of a continuous slot index [slotPos].
  static double slotCenterX({
    required double slotPos,
    required Rect trackRect,
    required int tabCount,
  }) {
    final double slotWidth = trackRect.width / tabCount;
    return trackRect.left + slotWidth * (slotPos + 0.5);
  }

  /// Computes the resting capsule dimensions inside [trackRect].
  static Size restingPillSize({
    required Rect trackRect,
    required int tabCount,
  }) {
    final double slotWidth = trackRect.width / tabCount;
    final double width = math.max(24.0, slotWidth - 4.0);
    final double height = math.max(24.0, trackRect.height);
    return Size(width, height);
  }

  /// Evaluates how strongly the jelly blob currently covers tab [tabIndex]
  /// (`0.0` = uncovered, `1.0` = centered inside the active jelly pill).
  static double tabCoverage({
    required int tabIndex,
    required Rect trackRect,
    required int tabCount,
    required GooeyNavGeometry geometry,
  }) {
    final double cx = slotCenterX(
      slotPos: tabIndex.toDouble(),
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double pillLeft = geometry.mainPillRect.left;
    final double pillRight = geometry.mainPillRect.right;
    final double pillHalfW = geometry.mainPillRect.width * 0.5;
    if (pillHalfW <= 0.0) {
      return 0.0;
    }

    double coverage;
    if (cx >= pillLeft && cx <= pillRight) {
      final double edgeDist = math.min(cx - pillLeft, pillRight - cx);
      final double innerNorm =
          clamp01(edgeDist / math.max(12.0, pillHalfW * 0.44));
      coverage = 0.55 + 0.45 * smoothstep(innerNorm);
    } else {
      final double outsideDist =
          cx < pillLeft ? (pillLeft - cx) : (cx - pillRight);
      final double falloff = 1.0 - clamp01(outsideDist / (pillHalfW * 0.52));
      coverage = 0.55 * smoothstep(falloff);
    }

    // Keep outgoing tab icon/label legible in active contrast while the plump
    // clinging anchor blob still sits directly behind it.
    if (geometry.secondaryOvals.isNotEmpty) {
      final GooeyMetaballOval anchor = geometry.secondaryOvals.first;
      if (anchor.rx >= 16.0 && anchor.ry >= 12.0) {
        final double dist = (cx - anchor.cx).abs();
        if (dist < anchor.rx) {
          final double massWeight = clamp01((anchor.ry - 12.0) / 8.0);
          final double radial = 1.0 - clamp01(dist / anchor.rx);
          final double anchorCov = smoothstep(radial) * massWeight * 0.92;
          if (anchorCov > coverage) {
            coverage = anchorCov;
          }
        }
      }
    }

    return coverage;
  }

  /// Evaluates the full gooey geometry at transition progress [t] (`0.0..1.0`)
  /// from continuous [fromPos] to [toPos], with optional live press-squish
  /// factor [pressSquish] (`0.0..1.0`).
  static GooeyNavGeometry computeTransition({
    required double fromPos,
    required double toPos,
    required double t,
    required Rect trackRect,
    required int tabCount,
    double pressSquish = 0.0,
  }) {
    final Size restSize = restingPillSize(
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double baseW = restSize.width;
    final double baseH = restSize.height;
    final double cy = trackRect.center.dy;
    final double fromX = slotCenterX(
      slotPos: fromPos,
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double toX = slotCenterX(
      slotPos: toPos,
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double deltaX = toX - fromX;
    final double absDeltaX = deltaX.abs();
    final double clampedT = clamp01(t);

    // Resting state (idle or zero-distance): crisp vector capsule with optional
    // tactile press squish.
    if (absDeltaX < 0.5 || clampedT <= 0.0 || clampedT >= 1.0) {
      final double settledX = clampedT >= 1.0 ? toX : fromX;
      final double sq = clamp01(pressSquish);
      final double w = baseW * (1.0 + 0.038 * sq);
      final double h = baseH * (1.0 - 0.068 * sq);
      final Rect rect = Rect.fromCenter(
        center: Offset(settledX, cy),
        width: w,
        height: h,
      );
      return GooeyNavGeometry(
        mainPillRect: rect,
        mainPillRadius: h * 0.5,
        visualCenterX: settledX,
        metaballSigma: 0.0,
        useMetaballLayer: false,
        secondaryOvals: const <GooeyMetaballOval>[],
        stretchIntensity: 0.0,
      );
    }

    final double dir = deltaX >= 0.0 ? 1.0 : -1.0;
    final double slotWidth = trackRect.width / tabCount;
    final double spanRatio =
        (absDeltaX / math.max(1.0, slotWidth)).clamp(0.45, 3.0);

    // 1. Launching jelly head: surges quickly into the target slot (`0..0.58`)
    // while temporarily contracting horizontally (~26%) to transfer mass into
    // the clinging origin blob — opening a real concave meniscus gap!
    final double headPhase = clamp01(clampedT / 0.58);
    final double headEase = 1.0 - math.pow(1.0 - headPhase, 3.3).toDouble();

    // Gentle elastic overshoot on arrival (`0.46..1.00`).
    final double settleU = clamp01((clampedT - 0.46) / 0.54);
    final double overshoot = settleU > 0.0
        ? math.sin(settleU * math.pi * 2.1) *
            math.exp(-settleU * 4.5) *
            (5.5 + 2.0 * spanRatio) *
            dir
        : 0.0;

    final double headCenterX = fromX + deltaX * headEase + overshoot;

    // Mass-split bell curve: peaks mid-stretch (`t ~ 0.28`), smoothly restores
    // full resting width as the detached droplet slurps back in (`t -> 0.72`).
    final double splitCurve =
        math.sin(clamp01(clampedT / absorbCompleteT) * math.pi);
    final double stretchIntensity =
        clamp01(splitCurve * (0.78 + 0.22 * math.min(spanRatio, 2.0)));

    // Damped jelly jiggle triggered as the tail droplet merges into the head
    // (`t >= 0.60`).
    final double wobbleU = clamp01((clampedT - 0.60) / 0.40);
    final double landingJiggle = wobbleU > 0.0
        ? math.sin(wobbleU * math.pi * 2.4) *
            math.exp(-wobbleU * 4.6) *
            (0.072 + 0.018 * spanRatio)
        : 0.0;

    final double headWidth =
        baseW * (1.0 - 0.26 * splitCurve + landingJiggle * 0.90);
    final double headHeight =
        (baseH * (1.0 - 0.07 * splitCurve - landingJiggle * 0.85))
            .clamp(baseH * 0.82, baseH * 1.05);

    double pillLeft = headCenterX - headWidth * 0.5;
    double pillRight = headCenterX + headWidth * 0.5;
    if (pillLeft < trackRect.left - 1.5) {
      final double shift = (trackRect.left - 1.5) - pillLeft;
      pillLeft += shift;
      pillRight += shift;
    } else if (pillRight > trackRect.right + 1.5) {
      final double shift = pillRight - (trackRect.right + 1.5);
      pillLeft -= shift;
      pillRight -= shift;
    }

    final Rect mainRect = Rect.fromLTRB(
      pillLeft,
      cy - headHeight * 0.5,
      pillRight,
      cy + headHeight * 0.5,
    );

    // 2. Sticky origin anchor blob + concave thinning meniscus neck + snap-back.
    final List<GooeyMetaballOval> ovals = <GooeyMetaballOval>[];
    if (clampedT < absorbCompleteT) {
      // Point near the trailing rounded cap of the moving head capsule.
      final double headTailX = dir > 0.0
          ? mainRect.left + headHeight * 0.45
          : mainRect.right - headHeight * 0.45;

      if (clampedT < pinchOffT) {
        final double u = clampedT / pinchOffT; // 0..1 leading up to snap-off.

        // Clinging origin blob: lingers strongly at fromX, draining volume as
        // tension builds.
        final double anchorPull = smoothstep(u) * 0.14;
        final double anchorX = fromX + deltaX * anchorPull;
        final double anchorRx =
            (baseW * 0.34) * (1.0 - 0.54 * u) + baseH * 0.12;
        final double anchorRy = (baseH * 0.43) * (1.0 - 0.42 * u) + 3.0;
        ovals.add(
          GooeyMetaballOval(
            cx: anchorX,
            cy: cy,
            rx: anchorRx,
            ry: anchorRy,
          ),
        );

        // Silky-smooth concave thinning meniscus neck bridging the gap between
        // anchorX and headTailX. Dense horizontal overlap eliminates ridge
        // bumps and guarantees a single clean midpoint pinch-off with zero
        // stray floating micro-dots!
        final double gap = (headTailX - anchorX).abs();
        if (gap > 6.0) {
          final int bridgeCount = (gap / 9.5).ceil().clamp(5, 18);
          final double stepSpan = gap / (bridgeCount + 1);
          final double pinchProgress = smoothstep((u - 0.12) / 0.88);
          for (int i = 1; i <= bridgeCount; i++) {
            final double frac = i / (bridgeCount + 1);
            final double bx = ui.lerpDouble(anchorX, headTailX, frac)!;
            // `waistPinch` peaks sharply at 1.0 in the dead center of the gap
            // so the filament thins smoothly from both ends toward one crisp
            // center snap point.
            final double waistPinch =
                math.pow(math.sin(frac * math.pi), 0.85).toDouble();
            final double endFlare = 1.0 - waistPinch;
            final double ry = baseH *
                (0.28 * endFlare +
                    0.24 * waistPinch * (1.0 - 0.92 * pinchProgress)) *
                (1.0 - 0.24 * u);
            // Only emit bridge ovals thick enough to fuse cleanly without
            // spawning isolated micro-dots right at snap-off.
            if (ry >= 4.2) {
              final double rx = math.max(stepSpan * 0.96, ry * 1.15);
              ovals.add(GooeyMetaballOval(cx: bx, cy: cy, rx: rx, ry: ry));
            }
          }
        }
      } else {
        // Post-pinch snap-back (`pinchOffT .. absorbCompleteT`):
        // The detached anchor droplet rockets forward and slurps into the rear
        // of the head capsule!
        final double snapU =
            clamp01((clampedT - pinchOffT) / (absorbCompleteT - pinchOffT));
        final double snapEase = snapU * snapU * (0.55 + 0.45 * snapU);
        final double anchorStart = fromX + deltaX * 0.14;
        final double dropX = ui.lerpDouble(anchorStart, headTailX, snapEase)!;
        final double dropR = (baseH * 0.26) * (1.0 - 0.30 * snapEase);
        ovals.add(
          GooeyMetaballOval(
            cx: dropX,
            cy: cy,
            rx: dropR * (1.28 + 0.45 * math.sin(snapU * math.pi)),
            ry: dropR * (0.90 - 0.18 * math.sin(snapU * math.pi)),
          ),
        );

        // Secondary micro-satellite bead snapping in behind the main droplet.
        if (snapU < 0.76) {
          final double trailU = clamp01(snapU / 0.76);
          final double beadX = ui.lerpDouble(
            anchorStart,
            dropX - dir * dropR * 0.65,
            trailU * 0.88,
          )!;
          final double beadR = (baseH * 0.145) * (1.0 - trailU * 0.62);
          if (beadR > 2.2) {
            ovals.add(
              GooeyMetaballOval(
                cx: beadX,
                cy: cy,
                rx: beadR * 1.18,
                ry: beadR * 0.86,
              ),
            );
          }
        }
      }
    }

    // 3. Smoothly ramp metaball blur sigma in at launch (0.00..0.06) and out
    // once secondary droplets have fully merged (0.68..0.78) so the handoff to
    // crisp vector rendering has zero visible pop.
    final bool useMetaball = clampedT < metaballEndT;
    double sigma = 0.0;
    if (useMetaball) {
      final double rampIn = smoothstep(clampedT / 0.06);
      final double rampOut =
          1.0 - smoothstep((clampedT - 0.68) / (metaballEndT - 0.68));
      sigma =
          (peakMetaballSigma * rampIn * rampOut).clamp(0.45, peakMetaballSigma);
    }

    return GooeyNavGeometry(
      mainPillRect: mainRect,
      mainPillRadius: headHeight * 0.5,
      visualCenterX: mainRect.center.dx,
      metaballSigma: sigma,
      useMetaballLayer: useMetaball,
      secondaryOvals: ovals,
      stretchIntensity: stretchIntensity,
    );
  }

  /// Evaluates live interactive sticky-drag geometry when the user pulls the
  /// jelly capsule horizontally across the dock toward [dragSlotPos].
  static GooeyNavGeometry computeInteractiveDrag({
    required int anchorIndex,
    required double dragSlotPos,
    required Rect trackRect,
    required int tabCount,
  }) {
    final Size restSize = restingPillSize(
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double baseW = restSize.width;
    final double baseH = restSize.height;
    final double cy = trackRect.center.dy;
    final double clampedPos = dragSlotPos.clamp(0.0, (tabCount - 1).toDouble());
    final double anchorX = slotCenterX(
      slotPos: anchorIndex.toDouble(),
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double dragX = slotCenterX(
      slotPos: clampedPos,
      trackRect: trackRect,
      tabCount: tabCount,
    );
    final double delta = dragX - anchorX;
    final double absDelta = delta.abs();
    final double slotWidth = trackRect.width / tabCount;
    final double pullNorm = clamp01(absDelta / math.max(1.0, slotWidth * 0.85));

    final double headW = baseW * (1.0 - 0.14 * pullNorm);
    final double pillH = baseH * (1.0 - 0.08 * pullNorm);
    final double left = (dragX - headW * 0.5)
        .clamp(trackRect.left - 1.0, trackRect.right - headW);
    final Rect mainRect = Rect.fromLTWH(
      left,
      cy - pillH * 0.5,
      headW,
      pillH,
    );

    final List<GooeyMetaballOval> ovals = <GooeyMetaballOval>[];
    if (absDelta > 6.0 && pullNorm < 0.90) {
      final double adhesion = 1.0 - smoothstep((pullNorm - 0.30) / 0.60);
      final double blobR = baseH * 0.35 * adhesion;
      if (blobR > 3.0) {
        ovals.add(
          GooeyMetaballOval(
            cx: ui.lerpDouble(anchorX, dragX, 0.16)!,
            cy: cy,
            rx: blobR * 1.18,
            ry: blobR * 0.88,
          ),
        );
        ovals.add(
          GooeyMetaballOval(
            cx: ui.lerpDouble(anchorX, dragX, 0.52)!,
            cy: cy,
            rx: blobR * 0.84,
            ry: blobR * 0.56,
          ),
        );
      }
    }

    final bool useMetaball = ovals.isNotEmpty;
    return GooeyNavGeometry(
      mainPillRect: mainRect,
      mainPillRadius: pillH * 0.5,
      visualCenterX: mainRect.center.dx,
      metaballSigma: useMetaball ? 5.0 : 0.0,
      useMetaballLayer: useMetaball,
      secondaryOvals: ovals,
      stretchIntensity: pullNorm,
    );
  }
}

/// Tactile floating bottom navigation dock with a gooey, viscous jelly-capsule
/// selection indicator.
///
/// Clicking any tab launches a liquid-sticky metaball transition: the active
/// jelly capsule launches forward while leaving a clinging anchor blob and
/// concave meniscus bridge that visibly thins, snaps apart under surface
/// tension, slurps into the arriving capsule, and settles with a damped
/// elastic jelly jiggle. Supports mid-flight tap interruption, tactile press
/// squish, horizontal drag-to-switch, light & dark themes, and reduced-motion
/// accessibility.
class GooeyBottomNavBar extends StatefulWidget {
  /// Creates a [GooeyBottomNavBar].
  const GooeyBottomNavBar({
    required this.manifest,
    required this.items,
    required this.currentIndex,
    required this.onSelectIndex,
    super.key,
  }) : assert(
          items.length >= 2,
          'GooeyBottomNavBar requires at least 2 items',
        );

  /// Active theme pack manifest governing light/dark palette tokens.
  final ThemeManifest manifest;

  /// Ordered navigation tab descriptors.
  final List<GooeyNavItem> items;

  /// Currently selected tab index (`0 .. items.length - 1`).
  final int currentIndex;

  /// Callback invoked when the user taps or drags to a new tab index.
  final ValueChanged<int> onSelectIndex;

  @override
  State<GooeyBottomNavBar> createState() => _GooeyBottomNavBarState();
}

class _GooeyBottomNavBarState extends State<GooeyBottomNavBar>
    with TickerProviderStateMixin {
  late final AnimationController _slideController;
  late final AnimationController _pressController;
  late final Listenable _motionListenable;

  double _fromSlotPos = 0.0;
  double _toSlotPos = 0.0;
  int? _pressedIndex;

  // Interactive horizontal drag state.
  bool _isDragging = false;
  int _dragAnchorIndex = 0;
  double _dragSlotPos = 0.0;

  @override
  void initState() {
    super.initState();
    _fromSlotPos = widget.currentIndex.toDouble();
    _toSlotPos = widget.currentIndex.toDouble();
    _slideController = AnimationController(
      vsync: this,
      duration: GooeyNavMotionSpec.durationForDistance(1.0),
      value: 1.0,
    );
    _pressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
    );
    _motionListenable = Listenable.merge(<Listenable>[
      _slideController,
      _pressController,
    ]);
  }

  @override
  void didUpdateWidget(GooeyBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex && !_isDragging) {
      _animateToIndex(widget.currentIndex);
    }
  }

  @override
  void dispose() {
    _slideController.dispose();
    _pressController.dispose();
    super.dispose();
  }

  /// Resolves the current continuous slot position of the jelly blob for
  /// seamless mid-flight retargeting.
  double _currentVisualSlotPos() {
    if (_isDragging) {
      return _dragSlotPos;
    }
    if (!_slideController.isAnimating) {
      return _toSlotPos;
    }
    final double headPhase =
        GooeyNavMotionSpec.clamp01(_slideController.value / 0.58);
    final double headEase = 1.0 - math.pow(1.0 - headPhase, 3.3).toDouble();
    return ui.lerpDouble(_fromSlotPos, _toSlotPos, headEase)!;
  }

  void _animateToIndex(int targetIndex, {double? explicitStartPos}) {
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final double startPos = explicitStartPos ?? _currentVisualSlotPos();
    final double endPos = targetIndex.toDouble();

    _fromSlotPos = startPos;
    _toSlotPos = endPos;

    if (reduceMotion || (endPos - startPos).abs() < 0.01) {
      _slideController.value = 1.0;
      setState(() {});
      return;
    }

    _slideController.duration = GooeyNavMotionSpec.durationForDistance(
      endPos - startPos,
    );
    unawaited(_slideController.forward(from: 0.0));
  }

  void _handleTabTap(int index) {
    _setPressedIndex(null);
    if (index == widget.currentIndex) {
      // Gentle tactile jelly squish when tapping the already-active tab.
      unawaited(HapticFeedback.selectionClick());
      unawaited(
        _pressController.forward(from: 0.0).then((_) {
          if (mounted) {
            unawaited(_pressController.reverse());
          }
        }),
      );
      return;
    }
    widget.onSelectIndex(index);
  }

  void _setPressedIndex(int? index) {
    if (_pressedIndex == index) {
      return;
    }
    _pressedIndex = index;
    if (index == widget.currentIndex) {
      unawaited(_pressController.forward());
    } else {
      unawaited(_pressController.reverse());
    }
  }

  void _handleHorizontalDragStart(DragStartDetails details, double trackWidth) {
    if (trackWidth <= 0.0) {
      return;
    }
    _setPressedIndex(null);
    _slideController.stop();
    setState(() {
      _isDragging = true;
      _dragAnchorIndex = widget.currentIndex;
      _dragSlotPos = _slotPosFromDx(details.localPosition.dx, trackWidth);
    });
  }

  void _handleHorizontalDragUpdate(
    DragUpdateDetails details,
    double trackWidth,
  ) {
    if (!_isDragging || trackWidth <= 0.0) {
      return;
    }
    final double nextPos = _slotPosFromDx(details.localPosition.dx, trackWidth);
    final int nearest = nextPos.round().clamp(0, widget.items.length - 1);
    if (nearest != _dragAnchorIndex &&
        (nextPos - _dragAnchorIndex).abs() > 0.62) {
      unawaited(HapticFeedback.selectionClick());
      _dragAnchorIndex = nearest;
    }
    setState(() {
      _dragSlotPos = nextPos;
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (!_isDragging) {
      return;
    }
    final double releasePos = _dragSlotPos;
    final int targetIndex =
        releasePos.round().clamp(0, widget.items.length - 1);
    setState(() {
      _isDragging = false;
    });
    if (targetIndex != widget.currentIndex) {
      _fromSlotPos = releasePos;
      _toSlotPos = targetIndex.toDouble();
      widget.onSelectIndex(targetIndex);
      _animateToIndex(targetIndex, explicitStartPos: releasePos);
    } else {
      _animateToIndex(targetIndex, explicitStartPos: releasePos);
    }
  }

  void _handleHorizontalDragCancel() {
    if (!_isDragging) {
      return;
    }
    final double releasePos = _dragSlotPos;
    setState(() {
      _isDragging = false;
    });
    _animateToIndex(widget.currentIndex, explicitStartPos: releasePos);
  }

  double _slotPosFromDx(double dx, double trackWidth) {
    final double slotWidth = trackWidth / widget.items.length;
    final double raw = (dx / slotWidth) - 0.5;
    return raw.clamp(0.0, (widget.items.length - 1).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;
    final double viewportHeight = MediaQuery.sizeOf(context).height;
    final bool isCompact = viewportHeight < 700.0;

    final double dockHeight = isCompact ? 52.0 : 56.0;
    final double dockRadius = dockHeight * 0.5;
    final EdgeInsets trackPadding = EdgeInsets.all(isCompact ? 4.0 : 4.5);

    final BoxDecoration dockDecoration;
    if (palette.isSilver) {
      dockDecoration = BoxDecoration(
        borderRadius: BorderRadius.circular(dockRadius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const <Color>[
                  Color(0xFF171A21),
                  Color(0xFF232732),
                  Color(0xFF1B1E26),
                ]
              : const <Color>[
                  Color(0xFFCACBD1),
                  Color(0xFFE3E4E8),
                  Color(0xFFD2D3D9),
                ],
        ),
        border: Border.all(
          color: isDark
              ? const Color(0xFF5D6474).withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.90),
        ),
        boxShadow: isDark
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.58),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                  spreadRadius: -3,
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF1C2028).withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                  spreadRadius: -3,
                ),
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.88),
                  blurRadius: 2,
                  offset: const Offset(0, -0.5),
                ),
              ],
      );
    } else if (palette.isCrystal) {
      dockDecoration = BoxDecoration(
        borderRadius: BorderRadius.circular(dockRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const <Color>[
                  Color(0xCC161B36),
                  Color(0xCC212852),
                  Color(0xCC181E3E),
                ]
              : const <Color>[
                  Color(0xCCE6EEFF),
                  Color(0xDDF4F7FF),
                  Color(0xCCDADFFF),
                ],
        ),
        border: Border.all(
          color: isDark
              ? const Color(0xFF7D93FF).withValues(alpha: 0.52)
              : Colors.white.withValues(alpha: 0.95),
          width: 1.05,
        ),
        boxShadow: isDark
            ? <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF040718).withValues(alpha: 0.65),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                  spreadRadius: -2,
                ),
                BoxShadow(
                  color: const Color(0xFF72D9FF).withValues(alpha: 0.14),
                  blurRadius: 8,
                  offset: const Offset(0, -0.5),
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF4756B8).withValues(alpha: 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                  spreadRadius: -3,
                ),
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.92),
                  blurRadius: 3,
                  offset: const Offset(0, -0.5),
                ),
              ],
      );
    } else {
      dockDecoration = BoxDecoration(
        borderRadius: BorderRadius.circular(dockRadius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const <Color>[
                  Color(0xFF181519),
                  Color(0xFF201C21),
                ]
              : const <Color>[
                  Color(0xFFEDE0D0),
                  Color(0xFFF6ECE0),
                ],
        ),
        border: Border.all(
          color: isDark
              ? const Color(0xFF443C43).withValues(alpha: 0.72)
              : const Color(0xFFDCCBB7).withValues(alpha: 0.88),
          width: 0.95,
        ),
        boxShadow: isDark
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.52),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                  spreadRadius: -3,
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF7B573A).withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                  spreadRadius: -3,
                ),
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.84),
                  blurRadius: 2,
                  offset: const Offset(0, -0.5),
                ),
              ],
      );
    }

    return ColoredBox(
      color: palette.isSpecial ? Colors.transparent : palette.background,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            isCompact ? 3 : 5,
            14,
            isCompact ? 6 : 9,
          ),
          child: Container(
            key: const ValueKey<String>('gooey_bottom_nav_dock'),
            height: dockHeight,
            decoration: dockDecoration,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(dockRadius),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double dockWidth = constraints.maxWidth;
                  final Rect trackRect = Rect.fromLTWH(
                    trackPadding.left,
                    trackPadding.top,
                    math.max(1.0, dockWidth - trackPadding.horizontal),
                    math.max(1.0, dockHeight - trackPadding.vertical),
                  );

                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: (DragStartDetails details) =>
                        _handleHorizontalDragStart(details, trackRect.width),
                    onHorizontalDragUpdate: (DragUpdateDetails details) =>
                        _handleHorizontalDragUpdate(details, trackRect.width),
                    onHorizontalDragEnd: _handleHorizontalDragEnd,
                    onHorizontalDragCancel: _handleHorizontalDragCancel,
                    child: RepaintBoundary(
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 9,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: <Color>[
                                      Colors.black.withValues(
                                        alpha: isDark ? 0.34 : 0.055,
                                      ),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          AnimatedBuilder(
                            animation: _motionListenable,
                            builder: (BuildContext context, Widget? _) {
                              final GooeyNavGeometry geo = _isDragging
                                  ? GooeyNavMotionSpec.computeInteractiveDrag(
                                      anchorIndex: _dragAnchorIndex,
                                      dragSlotPos: _dragSlotPos,
                                      trackRect: trackRect,
                                      tabCount: widget.items.length,
                                    )
                                  : GooeyNavMotionSpec.computeTransition(
                                      fromPos: _fromSlotPos,
                                      toPos: _toSlotPos,
                                      t: _slideController.value,
                                      trackRect: trackRect,
                                      tabCount: widget.items.length,
                                      pressSquish: Curves.easeOutCubic
                                          .transform(_pressController.value),
                                    );

                              return Stack(
                                fit: StackFit.expand,
                                children: <Widget>[
                                  IgnorePointer(
                                    child: CustomPaint(
                                      key: const ValueKey<String>(
                                        'gooey_bottom_nav_indicator',
                                      ),
                                      painter: _GooeyJellyIndicatorPainter(
                                        geometry: geo,
                                        trackRect: trackRect,
                                        isDark: isDark,
                                        finish: palette.finish,
                                      ),
                                    ),
                                  ),

                                  // Interactive tab slots layered cleanly above the blob.
                                  Padding(
                                    padding: trackPadding,
                                    child: Row(
                                      children: List<Widget>.generate(
                                        widget.items.length,
                                        (int index) {
                                          final GooeyNavItem item =
                                              widget.items[index];
                                          final bool isSelected =
                                              index == widget.currentIndex;
                                          final double coverage =
                                              GooeyNavMotionSpec.tabCoverage(
                                            tabIndex: index,
                                            trackRect: trackRect,
                                            tabCount: widget.items.length,
                                            geometry: geo,
                                          );
                                          return _buildTabSlot(
                                            item: item,
                                            index: index,
                                            isSelected: isSelected,
                                            coverage: coverage,
                                            palette: palette,
                                            isDark: isDark,
                                            isCompact: isCompact,
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabSlot({
    required GooeyNavItem item,
    required int index,
    required bool isSelected,
    required double coverage,
    required ThemePalette palette,
    required bool isDark,
    required bool isCompact,
  }) {
    final Color inactiveColor = palette.isSpecial
        ? palette.textSecondary
        : isDark
            ? const Color(0xFFA09489)
            : const Color(0xFF8C7765);
    final Color activeColor = palette.isSpecial
        ? palette.accentBlue
        : isDark
            ? const Color(0xFFF6EFE7)
            : const Color(0xFF3A2B20);
    final Color fgColor = Color.lerp(inactiveColor, activeColor, coverage)!;
    final double liftY = -1.1 * coverage;
    final double iconScale = 1.0 + 0.08 * coverage;

    return Expanded(
      child: Semantics(
        selected: isSelected,
        button: true,
        label: item.label,
        child: GestureDetector(
          key: ValueKey<String>(item.keyName),
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressedIndex(index),
          onTapCancel: () => _setPressedIndex(null),
          onTap: () => _handleTabTap(index),
          child: Transform.translate(
            offset: Offset(0, liftY),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Transform.scale(
                  scale: iconScale,
                  child: item.iconBuilder != null
                      ? item.iconBuilder!(
                          context,
                          fgColor,
                          isCompact ? 19.0 : 20.5,
                          coverage,
                        )
                      : Icon(
                          coverage >= 0.52 ? item.activeIcon : item.icon,
                          size: isCompact ? 18.0 : 19.0,
                          color: fgColor,
                        ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: isCompact ? 10.0 : 10.5,
                    fontWeight:
                        coverage >= 0.52 ? FontWeight.w700 : FontWeight.w500,
                    letterSpacing: coverage >= 0.52 ? 0.25 : 0.0,
                    color: fgColor,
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

class _GooeyJellyIndicatorPainter extends CustomPainter {
  const _GooeyJellyIndicatorPainter({
    required this.geometry,
    required this.trackRect,
    required this.isDark,
    required this.finish,
  });

  final GooeyNavGeometry geometry;
  final Rect trackRect;
  final bool isDark;
  final HousingFinish finish;

  static final Paint _whiteMaskPaint = Paint()
    ..color = Colors.white
    ..isAntiAlias = true;

  static final Map<int, ui.ImageFilter> _metaballFilterCache =
      <int, ui.ImageFilter>{};

  static ui.ImageFilter _metaballFilterForSigma(double sigma) {
    final int quantized = (sigma * 4.0).round().clamp(1, 32);
    return _metaballFilterCache.putIfAbsent(quantized, () {
      final double qSigma = quantized * 0.25;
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
    GooeyNavMotionSpec.metaballSlope,
    GooeyNavMotionSpec.metaballAlphaOffset255,
  ]);

  void _paintJellyFillAndSpecular(
    Canvas canvas, {
    required Rect fullBounds,
    required Rect gradientVerticalRef,
    required bool isMasked,
  }) {
    // Tactile material-matched jelly pill:
    // - Original: creamy ceramic (light) / machined graphite (dark)
    // - Silver: brushed satin aluminum (light) / anodized space titanium (dark)
    // - Crystal: iridescent clear glass (light) / obsidian aurora glass (dark)
    final List<Color> bodyColors = switch (finish) {
      HousingFinish.silver => isDark
          ? const <Color>[
              Color(0xFF3B414F),
              Color(0xFF2C313C),
              Color(0xFF21252E),
            ]
          : const <Color>[
              Color(0xFFF9FAFC),
              Color(0xFFE7E9EE),
              Color(0xFFD2D5DC),
            ],
      HousingFinish.crystal => isDark
          ? const <Color>[
              Color(0xFF354282),
              Color(0xFF252E5E),
              Color(0xFF1D244D),
            ]
          : const <Color>[
              Color(0xFFFFFFFF),
              Color(0xFFEEF3FF),
              Color(0xFFDCE4FF),
            ],
      HousingFinish.original => isDark
          ? const <Color>[
              Color(0xFF3B353C),
              Color(0xFF2E2930),
              Color(0xFF242026),
            ]
          : const <Color>[
              Color(0xFFFFFDF9),
              Color(0xFFF8EFE3),
              Color(0xFFEDE0CF),
            ],
    };

    final Paint bodyPaint = Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        Offset(gradientVerticalRef.center.dx, gradientVerticalRef.top),
        Offset(gradientVerticalRef.center.dx, gradientVerticalRef.bottom),
        bodyColors,
        isDark
            ? const <double>[0.0, 0.52, 1.0]
            : const <double>[0.0, 0.54, 1.0],
      );
    if (isMasked) {
      bodyPaint.blendMode = BlendMode.srcIn;
      canvas.drawRect(fullBounds, bodyPaint);
    } else {
      final RRect rrect = RRect.fromRectAndRadius(
        geometry.mainPillRect,
        Radius.circular(geometry.mainPillRadius),
      );
      canvas.drawRRect(rrect, bodyPaint);
    }

    // Soft top ceramic glaze / anodized micro-instrument sheen.
    final double specHeight = gradientVerticalRef.height * 0.42;
    final Color sheenColor = isDark ? const Color(0xFFD8E6F8) : Colors.white;
    final Paint specularPaint = Paint()
      ..isAntiAlias = true
      ..blendMode = isMasked ? BlendMode.srcATop : BlendMode.srcOver
      ..shader = ui.Gradient.linear(
        Offset(gradientVerticalRef.center.dx, gradientVerticalRef.top),
        Offset(
          gradientVerticalRef.center.dx,
          gradientVerticalRef.top + specHeight,
        ),
        <Color>[
          sheenColor.withValues(alpha: isDark ? 0.14 : 0.62),
          sheenColor.withValues(alpha: 0.0),
        ],
      );

    if (isMasked) {
      canvas.drawRect(
        Rect.fromLTRB(
          fullBounds.left,
          fullBounds.top,
          fullBounds.right,
          gradientVerticalRef.top + specHeight,
        ),
        specularPaint,
      );
    } else {
      final RRect rrect = RRect.fromRectAndRadius(
        geometry.mainPillRect,
        Radius.circular(geometry.mainPillRadius),
      );
      canvas.save();
      canvas.clipRRect(rrect);
      canvas.drawRect(
        Rect.fromLTWH(
          geometry.mainPillRect.left,
          geometry.mainPillRect.top,
          geometry.mainPillRect.width,
          specHeight,
        ),
        specularPaint,
      );
      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final Rect fullBounds = Offset.zero & size;
    final Rect mainRect = geometry.mainPillRect;
    final RRect mainRRect = RRect.fromRectAndRadius(
      mainRect,
      Radius.circular(geometry.mainPillRadius),
    );

    // 1. Subtle elevated pill shadow tracking only the primary mass + anchor
    // blob (skipping thin bridge drops to cut blur draw calls by ~90%).
    final Paint shadowPaint = Paint()
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.52)
          : const Color(0xFF242622).withValues(alpha: 0.14)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        isDark ? 7.5 : 6.5,
      );
    final Offset shadowOffset = Offset(0.0, isDark ? 2.5 : 2.2);
    canvas.drawRRect(mainRRect.shift(shadowOffset), shadowPaint);
    if (geometry.secondaryOvals.isNotEmpty) {
      canvas.drawOval(
        geometry.secondaryOvals.first.rect.shift(shadowOffset),
        shadowPaint,
      );
    }

    // 2. Fast crisp vector path at rest (zero saveLayer / blur overhead).
    if (!geometry.useMetaballLayer) {
      _paintJellyFillAndSpecular(
        canvas,
        fullBounds: fullBounds,
        gradientVerticalRef: mainRect,
        isMasked: false,
      );

      if (isDark) {
        // Precision machined top micro-instrument / crystal rim highlight.
        final Paint rimPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            Offset(mainRect.center.dx, mainRect.top),
            Offset(mainRect.center.dx, mainRect.bottom),
            switch (finish) {
              HousingFinish.silver => <Color>[
                  const Color(0xFFDCE4F2).withValues(alpha: 0.36),
                  const Color(0xFF565E70).withValues(alpha: 0.55),
                ],
              HousingFinish.crystal => <Color>[
                  const Color(0xFF9BEAFF).withValues(alpha: 0.58),
                  const Color(0xFFA68BFF).withValues(alpha: 0.42),
                ],
              HousingFinish.original => <Color>[
                  const Color(0xFFF3E2D2).withValues(alpha: 0.24),
                  const Color(0xFF473F46).withValues(alpha: 0.42),
                ],
            },
          );
        canvas.drawRRect(mainRRect.deflate(0.48), rimPaint);
      } else {
        // Fine crisp border + delicate upper inner lip.
        final Paint borderPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..isAntiAlias = true
          ..color = switch (finish) {
            HousingFinish.silver => const Color(0xFFB5B8C2),
            HousingFinish.crystal => const Color(0xFFAAB8F5),
            HousingFinish.original => const Color(0xFFDDCBB7),
          };
        canvas.drawRRect(mainRRect.deflate(0.5), borderPaint);

        final Paint innerLipPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            Offset(mainRect.center.dx, mainRect.top),
            Offset(mainRect.center.dx, mainRect.top + mainRect.height * 0.55),
            <Color>[
              Colors.white.withValues(alpha: 0.78),
              Colors.white.withValues(alpha: 0.0),
            ],
          );
        canvas.drawRRect(mainRRect.deflate(1.35), innerLipPaint);
      }
      return;
    }

    // 3. Active gooey metaball pass with tight layer bounds + cached filter.
    double minX = mainRect.left;
    double maxX = mainRect.right;
    double minY = mainRect.top;
    double maxY = mainRect.bottom;
    for (final GooeyMetaballOval oval in geometry.secondaryOvals) {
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
    final ui.ImageFilter metaballFilter =
        _metaballFilterForSigma(geometry.metaballSigma);

    canvas.saveLayer(layerBounds, Paint());

    // Inner metaball alpha silhouette layer.
    canvas.saveLayer(layerBounds, Paint()..imageFilter = metaballFilter);
    canvas.drawRRect(mainRRect, _whiteMaskPaint);
    for (final GooeyMetaballOval oval in geometry.secondaryOvals) {
      canvas.drawOval(oval.rect, _whiteMaskPaint);
    }
    canvas.restore();

    // Paint tactile ceramic / graphite gradient + sheen strictly inside the
    // fused liquid silhouette without clipping any secondary droplets.
    _paintJellyFillAndSpecular(
      canvas,
      fullBounds: layerBounds,
      gradientVerticalRef: trackRect,
      isMasked: true,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_GooeyJellyIndicatorPainter oldDelegate) {
    return oldDelegate.geometry != geometry ||
        oldDelegate.trackRect != trackRect ||
        oldDelegate.isDark != isDark ||
        oldDelegate.finish != finish;
  }
}
