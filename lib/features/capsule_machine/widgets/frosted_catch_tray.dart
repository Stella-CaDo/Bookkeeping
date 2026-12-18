import 'dart:math' as math;

import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/capsule_rack_painter.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/machine_finish.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:material_ui/material_ui.dart';

/// Bottom transparent frosted PMMA acrylic catch tray rendering live
/// [RenderedTrayCapsule] bodies inside a three-layer sandwich:
/// - L1: Two-layer studio grounding shadow + deeply recessed rear acrylic cavity
/// - L2: Live rolling/resting jelly pill capsules inside the clipped dish trough
/// - L3: Translucent frosted front acrylic wall (lower ~58%) with beveled top
///   lip, diagonal optical reflection, and double-refracted bottom glass bar
///   strictly IN FRONT of the capsules.
///
/// Supports tap-to-undo hit testing via [onTapTray] and a 3D `Matrix4.rotateX`
/// tip-and-dump clear animation driven by [trayFlipProgress] (`0.0..1.0`).
class FrostedCatchTray extends StatefulWidget {
  /// Creates a [FrostedCatchTray].
  const FrostedCatchTray({
    required this.manifest,
    required this.trayCapsules,
    super.key,
    this.trayFlipProgress = 0.0,
    this.trayRecoilProgress = 0.0,
    this.tiltX = 0.0,
    this.height,
    this.physicsTrayWidth,
    this.onTapTray,
    this.onTraySizeChanged,
  });

  /// Active theme pack manifest governing palette, brightness, and tray height.
  final ThemeManifest manifest;

  /// Active rigid-body capsules currently inside the catch tray.
  final List<RenderedTrayCapsule> trayCapsules;

  /// Normalized 3D flip-and-dump animation progress in `0.0..1.0` (`0.0` at rest).
  final double trayFlipProgress;

  /// Normalized damped vertical landing-recoil progress in `0.0..1.0`
  /// (`0.0` at rest; triggers briefly when dropped capsules impact the tray).
  final double trayRecoilProgress;

  /// Current horizontal device/slider tilt in `-1.0..+1.0` for subtle light shift.
  final double tiltX;

  /// Optional explicit tray height; defaults to `manifest.layout.trayHeight` (`76`).
  final double? height;

  /// Optional logical physics tray width used if the simulation width differs
  /// from the rendered widget width. When `null`, coordinates map 1:1.
  final double? physicsTrayWidth;

  /// Invoked with the tray-local tap [Offset] so the controller can hit-test
  /// and trigger tap-to-undo flight back to the originating tube.
  final ValueChanged<Offset>? onTapTray;

  /// Optional callback invoked whenever the rendered tray [Size] changes,
  /// allowing the host to sync `CapsulePhysicsWorld`'s tray wall dimensions.
  final ValueChanged<Size>? onTraySizeChanged;

  @override
  State<FrostedCatchTray> createState() => _FrostedCatchTrayState();
}

class _FrostedCatchTrayState extends State<FrostedCatchTray> {
  Size? _lastReportedSize;

  void _reportSizeIfChanged(Size size) {
    if (widget.onTraySizeChanged == null) {
      return;
    }
    if (_lastReportedSize != null &&
        (_lastReportedSize!.width - size.width).abs() < 0.5 &&
        (_lastReportedSize!.height - size.height).abs() < 0.5) {
      return;
    }
    _lastReportedSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onTraySizeChanged?.call(size);
      }
    });
  }

  Matrix4 _buildFlipMatrix(double progress) {
    final double p = progress.clamp(0.0, 1.0);
    if (p <= 0.0001 || p >= 0.9999) {
      return Matrix4.identity();
    }

    // Phase 1 (0.0 -> 0.52): swift forward tilt to ~78° to dump capsules.
    // Phase 2 (0.52 -> 1.0): damped mechanical return to horizontal rest.
    final double angleRad;
    if (p < 0.52) {
      final double t = Curves.easeInOutCubic.transform(p / 0.52);
      angleRad = t * 1.36;
    } else {
      final double t =
          Curves.easeOutBack.transform(((p - 0.52) / 0.48).clamp(0.0, 1.0));
      angleRad = (1.0 - t) * 1.36;
    }

    return Matrix4.identity()
      ..setEntry(3, 2, 0.0026)
      ..rotateX(angleRad);
  }

  double _computeRecoilOffsetY(double progress) {
    final double p = progress.clamp(0.0, 1.0);
    if (p <= 0.001 || p >= 0.999) {
      return 0.0;
    }
    // Gentle downward impact dip (~+2.2px) followed by a subtle damped rebound
    // overshoot (~-0.3px) settling cleanly back to 0.0 over ~200ms.
    final double envelope = math.exp(-3.4 * p) * (1.0 - p);
    final double oscillation = math.sin(p * 2.0 * math.pi);
    return envelope * oscillation * 5.2;
  }

  @override
  Widget build(BuildContext context) {
    final double resolvedHeight =
        widget.height ?? widget.manifest.layout.trayHeight;
    final double flipProgress = widget.trayFlipProgress.clamp(0.0, 1.0);
    final bool isFlipping = flipProgress > 0.0001 && flipProgress < 0.9999;
    final double recoilOffsetY =
        isFlipping ? 0.0 : _computeRecoilOffsetY(widget.trayRecoilProgress);

    final int undoableCount = widget.trayCapsules
        .where(
          (RenderedTrayCapsule c) =>
              !c.isEscrowDrop && !c.isTransientDirectCommit,
        )
        .length;

    return Semantics(
      button: widget.onTapTray != null && undoableCount > 0,
      label: undoableCount > 0
          ? '透明接盘，内有 $undoableCount 颗待记胶囊，点击胶囊可飞回撤销'
          : '透明接盘，当前为空',
      child: SizedBox(
        height: resolvedHeight,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Size traySize = Size(
              constraints.maxWidth.isFinite ? constraints.maxWidth : 366.0,
              resolvedHeight,
            );
            _reportSizeIfChanged(traySize);

            final Widget traySurface = GestureDetector(
              key: const ValueKey<String>('frosted_catch_tray'),
              behavior: HitTestBehavior.opaque,
              onTapUp: widget.onTapTray != null
                  ? (TapUpDetails details) =>
                      widget.onTapTray!(details.localPosition)
                  : null,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: traySize,
                  painter: _FrostedCatchTrayPainter(
                    manifest: widget.manifest,
                    trayCapsules: widget.trayCapsules,
                    trayFlipProgress: flipProgress,
                    tiltX: widget.tiltX,
                    physicsTrayWidth: widget.physicsTrayWidth,
                  ),
                ),
              ),
            );

            if (isFlipping) {
              return Transform(
                alignment: Alignment.center,
                transform: _buildFlipMatrix(flipProgress),
                child: traySurface,
              );
            }

            if (recoilOffsetY.abs() > 0.02) {
              return Transform.translate(
                offset: Offset(0.0, recoilOffsetY),
                child: traySurface,
              );
            }

            return traySurface;
          },
        ),
      ),
    );
  }
}

class _FrostedCatchTrayPainter extends CustomPainter {
  const _FrostedCatchTrayPainter({
    required this.manifest,
    required this.trayCapsules,
    required this.trayFlipProgress,
    required this.tiltX,
    this.physicsTrayWidth,
  });

  final ThemeManifest manifest;
  final List<RenderedTrayCapsule> trayCapsules;
  final double trayFlipProgress;
  final double tiltX;
  final double? physicsTrayWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final bool isDark = manifest.isDark;
    final ThemePalette palette = manifest.palette;

    // Geometry: slightly tapered perspective open mouth + lower ~58% frosted
    // front acrylic wall + reserved bottom shadow grounding allowance.
    const double topInsetX = 11.0;
    const double topY = 1.5;
    final double floorBottom = size.height - 5.5;
    final double traySpan = floorBottom - topY;
    final double frontWallTopY = floorBottom - traySpan * 0.58;
    final double frontCornerY = frontWallTopY + 5.0;

    final Path outerTrayPath = _buildTrayShellPath(
      width: size.width,
      height: floorBottom,
      topInsetX: topInsetX,
      topY: topY,
      frontRimY: frontCornerY,
    );

    final RRect frontWallRRect = RRect.fromRectAndCorners(
      Rect.fromLTRB(
        1.0,
        frontWallTopY,
        size.width - 1.0,
        floorBottom,
      ),
      topLeft: const Radius.circular(9),
      topRight: const Radius.circular(9),
      bottomLeft: const Radius.circular(15),
      bottomRight: const Radius.circular(15),
    );

    // =========================================================================
    // L1: Two-layer grounding floor shadow & deeply recessed rear dish cavity
    // =========================================================================

    if (palette.isSpecial) {
      paintDish(
        canvas,
        outerTrayPath,
        frontWallRRect,
        palette.isCrystal,
        foreground: false,
        dark: isDark,
      );
      canvas.save();
      canvas.clipPath(outerTrayPath);
    } else {
      // Layer 1A: Broad warm studio ambient drop shadow beneath the crystal dish.
      final Paint ambientShadow = Paint()
        ..color = (isDark ? Colors.black : const Color(0xFF7B573A))
            .withValues(alpha: isDark ? 0.58 : 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            10.0,
            floorBottom - 6.0,
            size.width - 10.0,
            floorBottom + 7.5,
          ),
          const Radius.circular(13),
        ),
        ambientShadow,
      );

      // Layer 1B: Crisp tight contact shadow directly under the crystal acrylic base.
      final Paint contactShadow = Paint()
        ..color = (isDark ? Colors.black : const Color(0xFF6B4C32))
            .withValues(alpha: isDark ? 0.82 : 0.24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            7.0,
            floorBottom - 2.4,
            size.width - 7.0,
            floorBottom + 2.4,
          ),
          const Radius.circular(9),
        ),
        contactShadow,
      );

      // Crystal-clear open acrylic cavity (transparent warm glass matching Image 1,
      // letting the warm cream / dark surface show right through the dish floor).
      final Paint backWallFill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.30, 0.68, 0.88, 1.0],
          colors: isDark
              ? <Color>[
                  const Color(0xFF342E35).withValues(alpha: 0.36),
                  const Color(0xFF1D1A1F).withValues(alpha: 0.52),
                  const Color(0xFF121014).withValues(alpha: 0.68),
                  const Color(0xFF1B171D).withValues(alpha: 0.64),
                  const Color(0xFF39323A).withValues(alpha: 0.44),
                ]
              : <Color>[
                  Colors.white.withValues(alpha: 0.36),
                  const Color(0xFFFAF1E6).withValues(alpha: 0.24),
                  const Color(0xFFEDE0D0).withValues(alpha: 0.36),
                  const Color(0xFFE4D3BF).withValues(alpha: 0.42),
                  const Color(0xFFFDF8F2).withValues(alpha: 0.48),
                ],
        ).createShader(Rect.fromLTRB(0, topY, size.width, floorBottom));
      canvas.drawPath(outerTrayPath, backWallFill);

      // Inner subtle glass floor shading & crisp perspective corner lines.
      canvas.save();
      canvas.clipPath(outerTrayPath);

      final double innerFloorY = topY + traySpan * 0.54;
      final Rect troughShadowRect = Rect.fromLTRB(
        6.0,
        innerFloorY - 4.0,
        size.width - 6.0,
        floorBottom - 5.0,
      );
      final Paint troughShadowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.38, 0.78, 1.0],
          colors: isDark
              ? <Color>[
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.42),
                  Colors.black.withValues(alpha: 0.26),
                  Colors.transparent,
                ]
              : <Color>[
                  Colors.transparent,
                  const Color(0xFF8C6B4E).withValues(alpha: 0.11),
                  const Color(0xFF8C6B4E).withValues(alpha: 0.06),
                  Colors.transparent,
                ],
        ).createShader(troughShadowRect);
      canvas.drawRect(troughShadowRect, troughShadowPaint);

      // Crisp crystal glass interior floor crease & diagonal side corner edges.
      final Paint backFloorLine = Paint()
        ..strokeWidth = 0.85
        ..color = isDark
            ? const Color(0xFFF3E2D2).withValues(alpha: 0.20)
            : const Color(0xFFB59E88).withValues(alpha: 0.44);
      canvas.drawLine(
        Offset(topInsetX + 6.0, innerFloorY),
        Offset(size.width - topInsetX - 6.0, innerFloorY),
        backFloorLine,
      );
      canvas.drawLine(
        const Offset(topInsetX + 2.5, topY + 5.5),
        Offset(8.0, floorBottom - 10.0),
        backFloorLine,
      );
      canvas.drawLine(
        Offset(size.width - topInsetX - 2.5, topY + 5.5),
        Offset(size.width - 8.0, floorBottom - 10.0),
        backFloorLine,
      );

      // =========================================================================
    }
    // L2: Live Forge2D rolling/resting jelly pill capsules inside tray cavity
    // =========================================================================
    final double scaleX = (physicsTrayWidth != null && physicsTrayWidth! > 0.0)
        ? size.width / physicsTrayWidth!
        : 1.0;
    final double logicalTrayHeight = manifest.layout.trayHeight;
    final double scaleY =
        logicalTrayHeight > 0.0 ? floorBottom / logicalTrayHeight : 1.0;
    final double scaleDim = math.min(scaleX, scaleY);

    for (final RenderedTrayCapsule capsule in trayCapsules) {
      final double cx = capsule.x * scaleX;
      final double cy = capsule.y * scaleY;
      final double w = capsule.width * scaleDim;
      final double h = capsule.height * scaleDim;
      final Color capsuleColor = palette.capsuleColorFor(capsule.colorKey);

      paintJellyCapsule(
        polished: palette.isSpecial,
        canvas: canvas,
        center: Offset(cx, cy),
        width: w,
        height: h,
        angle: capsule.angle,
        baseColor: capsuleColor,
        opacity: capsule.opacity,
        isDark: isDark,
        shape: CapsuleShapeKind.pill,
        squash: capsule.squash,
        squashAxisAngle: capsule.squashAxisAngle,
      );
    }

    canvas.restore();

    // =========================================================================
    if (palette.isSpecial) {
      paintDish(
        canvas,
        outerTrayPath,
        frontWallRRect,
        palette.isCrystal,
        foreground: true,
        dark: isDark,
      );
      return;
    }
    // L3: Translucent frosted front acrylic wall (~58% height), beveled front
    //     top lip, curved diagonal reflection & thick double-refracted base
    //     (strictly painted IN FRONT of L2 capsules for true occlusion depth!)
    // =========================================================================
    canvas.save();
    canvas.clipRRect(frontWallRRect);

    // 3A. Ultra-clear crystal front acrylic wall sheen (never opaque milky grey!).
    final double sheenBias = (tiltX * 0.28).clamp(-0.28, 0.28);
    final Paint frontFrostedHaze = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.22, 0.76, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFFF5E6D6).withValues(alpha: 0.14),
                const Color(0xFFE0CFC0).withValues(alpha: 0.06),
                const Color(0xFF8C7A6C).withValues(alpha: 0.10),
                const Color(0xFFF5E6D6).withValues(alpha: 0.22),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.26),
                Colors.white.withValues(alpha: 0.08),
                const Color(0xFFF5E9DC).withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.36),
              ],
      ).createShader(frontWallRRect.outerRect);
    canvas.drawRRect(frontWallRRect, frontFrostedHaze);

    // 3B. Curved diagonal optical specular reflection sweeping OVER capsules.
    final double diagCenterX = size.width * (0.34 + sheenBias * 0.55);
    final Path diagonalGlint = Path()
      ..moveTo(diagCenterX - 36.0, frontWallTopY - 2.0)
      ..lineTo(diagCenterX + 18.0, frontWallTopY - 2.0)
      ..quadraticBezierTo(
        diagCenterX - 2.0,
        (frontWallTopY + floorBottom) * 0.52,
        diagCenterX - 20.0,
        floorBottom + 2.0,
      )
      ..lineTo(diagCenterX - 66.0, floorBottom + 2.0)
      ..quadraticBezierTo(
        diagCenterX - 46.0,
        (frontWallTopY + floorBottom) * 0.50,
        diagCenterX - 36.0,
        frontWallTopY - 2.0,
      )
      ..close();
    final Paint diagPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? <Color>[
                const Color(0xFFEBF5FF).withValues(alpha: 0.18),
                const Color(0xFFDCEBFF).withValues(alpha: 0.08),
                Colors.transparent,
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.48),
                Colors.white.withValues(alpha: 0.18),
                Colors.transparent,
              ],
      ).createShader(frontWallRRect.outerRect);
    canvas.drawPath(diagonalGlint, diagPaint);

    // Secondary crisp slender diagonal optical sheen near right side.
    final double secondaryX = size.width * (0.74 + sheenBias * 0.35);
    final Path secondaryGlint = Path()
      ..moveTo(secondaryX - 10.0, frontWallTopY - 2.0)
      ..lineTo(secondaryX + 12.0, frontWallTopY - 2.0)
      ..lineTo(secondaryX - 8.0, floorBottom + 2.0)
      ..lineTo(secondaryX - 28.0, floorBottom + 2.0)
      ..close();
    final Paint secondaryPaint = Paint()
      ..color = (isDark ? const Color(0xFFDCEBFF) : Colors.white)
          .withValues(alpha: isDark ? 0.09 : 0.24);
    canvas.drawPath(secondaryGlint, secondaryPaint);

    // Extra dynamic specular sweep across the acrylic face during 3D commit flip.
    if (trayFlipProgress > 0.01 && trayFlipProgress < 0.99) {
      final double flash = math.sin(trayFlipProgress * math.pi);
      final Paint flipSheen = Paint()
        ..color = (isDark ? const Color(0xFFDCEBFF) : Colors.white)
            .withValues(alpha: (isDark ? 0.20 : 0.42) * flash);
      canvas.drawRRect(frontWallRRect, flipSheen);
    }

    // 3C. Left & right thick optical crystal front vertical wall refraction bands.
    const double sideWallW = 7.5;
    final Rect leftFrontWall = Rect.fromLTRB(
      1.0,
      frontWallTopY,
      1.0 + sideWallW,
      floorBottom,
    );
    final Paint leftWallPaint = Paint()
      ..shader = LinearGradient(
        stops: const <double>[0.0, 0.38, 0.72, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFFD8C5B4).withValues(alpha: 0.26),
                const Color(0xFFF5E6D6).withValues(alpha: 0.34),
                const Color(0xFF1A161B).withValues(alpha: 0.20),
                Colors.transparent,
              ]
            : <Color>[
                const Color(0xFFC2AE98).withValues(alpha: 0.30),
                Colors.white.withValues(alpha: 0.92),
                const Color(0xFFCBB6A0).withValues(alpha: 0.16),
                Colors.transparent,
              ],
      ).createShader(leftFrontWall);
    canvas.drawRect(leftFrontWall, leftWallPaint);

    final Rect rightFrontWall = Rect.fromLTRB(
      size.width - 1.0 - sideWallW,
      frontWallTopY,
      size.width - 1.0,
      floorBottom,
    );
    final Paint rightWallPaint = Paint()
      ..shader = LinearGradient(
        stops: const <double>[0.0, 0.28, 0.62, 1.0],
        colors: isDark
            ? <Color>[
                Colors.transparent,
                const Color(0xFF141115).withValues(alpha: 0.22),
                const Color(0xFFF5E6D6).withValues(alpha: 0.28),
                const Color(0xFFC2B09E).withValues(alpha: 0.22),
              ]
            : <Color>[
                Colors.transparent,
                const Color(0xFFCBB6A0).withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.86),
                const Color(0xFFB39C86).withValues(alpha: 0.34),
              ],
      ).createShader(rightFrontWall);
    canvas.drawRect(rightFrontWall, rightWallPaint);

    // 3D. Thick double-refracted bottom crystal PMMA glass edge bar (Image 1).
    final RRect thickBottomBar = RRect.fromRectAndCorners(
      Rect.fromLTRB(
        3.0,
        floorBottom - 8.2,
        size.width - 3.0,
        floorBottom - 0.6,
      ),
      bottomLeft: const Radius.circular(13),
      bottomRight: const Radius.circular(13),
    );
    final Paint bottomBarPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.26, 0.56, 0.82, 1.0],
        colors: isDark
            ? <Color>[
                const Color(0xFFF5E6D6).withValues(alpha: 0.24),
                const Color(0xFF141116).withValues(alpha: 0.56),
                const Color(0xFF241F26).withValues(alpha: 0.42),
                const Color(0xFFF5E6D6).withValues(alpha: 0.40),
                const Color(0xFF8C7A6C).withValues(alpha: 0.28),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.86),
                const Color(0xFFC7B29B).withValues(alpha: 0.42),
                const Color(0xFFDFCEBC).withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.96),
                const Color(0xFFB09880).withValues(alpha: 0.48),
              ],
      ).createShader(thickBottomBar.outerRect);
    canvas.drawRRect(thickBottomBar, bottomBarPaint);

    // 3E. Crisp thick beveled front top lip line passing IN FRONT of capsules!
    final Paint lipUndershadow = Paint()
      ..strokeWidth = 1.4
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.42)
          : const Color(0xFF8C7158).withValues(alpha: 0.22);
    canvas.drawLine(
      Offset(9.0, frontWallTopY + 2.8),
      Offset(size.width - 9.0, frontWallTopY + 2.8),
      lipUndershadow,
    );

    final Rect lipThicknessBand = Rect.fromLTWH(
      6.0,
      frontWallTopY + 0.6,
      size.width - 12.0,
      2.2,
    );
    final Paint lipBandPaint = Paint()
      ..shader = LinearGradient(
        colors: isDark
            ? <Color>[
                const Color(0xFFB5A190).withValues(alpha: 0.16),
                const Color(0xFFF5E6D6).withValues(alpha: 0.32),
                const Color(0xFFB5A190).withValues(alpha: 0.16),
              ]
            : <Color>[
                const Color(0xFFE7D8C7).withValues(alpha: 0.48),
                Colors.white.withValues(alpha: 0.88),
                const Color(0xFFE7D8C7).withValues(alpha: 0.48),
              ],
      ).createShader(lipThicknessBand);
    canvas.drawRect(lipThicknessBand, lipBandPaint);

    final Paint frontLipSpecular = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: isDark
            ? <Color>[
                const Color(0xFFF5E6D6).withValues(alpha: 0.20),
                const Color(0xFFFFF6EC).withValues(alpha: 0.60),
                const Color(0xFFF5E6D6).withValues(alpha: 0.22),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.60),
                Colors.white.withValues(alpha: 0.99),
                Colors.white.withValues(alpha: 0.64),
              ],
      ).createShader(
        Rect.fromLTWH(6.0, frontWallTopY, size.width - 12.0, 2.0),
      );
    canvas.drawLine(
      Offset(10.0, frontWallTopY + 0.8),
      Offset(size.width - 10.0, frontWallTopY + 0.8),
      frontLipSpecular,
    );

    canvas.restore();

    // 3F. Soft optical outer silhouette contour (crisp crystal glass rim).
    final Paint outerRimStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? <Color>[
                const Color(0xFFF5E6D6).withValues(alpha: 0.32),
                const Color(0xFFB5A190).withValues(alpha: 0.24),
                const Color(0xFFD8C5B4).withValues(alpha: 0.38),
              ]
            : <Color>[
                Colors.white.withValues(alpha: 0.90),
                const Color(0xFFC2AC96).withValues(alpha: 0.56),
                const Color(0xFFB39B84).withValues(alpha: 0.66),
              ],
      ).createShader(Rect.fromLTRB(0, topY, size.width, floorBottom));
    canvas.drawPath(outerTrayPath, outerRimStroke);

    final Paint topBackLipHighlight = Paint()
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = (isDark ? const Color(0xFFF5E6D6) : Colors.white)
          .withValues(alpha: isDark ? 0.34 : 0.92);
    canvas.drawLine(
      const Offset(topInsetX + 12.0, topY + 0.7),
      Offset(size.width - topInsetX - 12.0, topY + 0.7),
      topBackLipHighlight,
    );
  }

  static Path _buildTrayShellPath({
    required double width,
    required double height,
    required double topInsetX,
    required double topY,
    required double frontRimY,
  }) {
    const double topRadius = 11.0;
    const double bottomRadius = 15.0;

    return Path()
      ..moveTo(topInsetX + topRadius, topY)
      ..lineTo(width - topInsetX - topRadius, topY)
      ..quadraticBezierTo(
        width - topInsetX,
        topY,
        width - topInsetX + 2.5,
        topY + topRadius,
      )
      ..lineTo(width - 1.0, frontRimY)
      ..lineTo(width - 1.0, height - bottomRadius)
      ..quadraticBezierTo(
        width - 1.0,
        height,
        width - 1.0 - bottomRadius,
        height,
      )
      ..lineTo(1.0 + bottomRadius, height)
      ..quadraticBezierTo(1.0, height, 1.0, height - bottomRadius)
      ..lineTo(1.0, frontRimY)
      ..lineTo(topInsetX - 2.5, topY + topRadius)
      ..quadraticBezierTo(topInsetX, topY, topInsetX + topRadius, topY)
      ..close();
  }

  @override
  bool shouldRepaint(_FrostedCatchTrayPainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.trayCapsules != trayCapsules ||
        oldDelegate.trayFlipProgress != trayFlipProgress ||
        oldDelegate.tiltX != tiltX ||
        oldDelegate.physicsTrayWidth != physicsTrayWidth;
  }
}

/// Top-level non-interactive overlay layer painting [FlyingUndoCapsule] bodies
/// soaring along their quadratic Bezier arcs from the catch tray back into the
/// top mouth of their originating acrylic tubes.
///
/// Mount via `Positioned.fill(child: FlyingUndoCapsuleLayer(...))` inside the
/// root machine stage `Stack` above the rack, knob bar, and tray so flying
/// capsules pass cleanly across every machine segment.
class FlyingUndoCapsuleLayer extends StatelessWidget {
  /// Creates a [FlyingUndoCapsuleLayer].
  const FlyingUndoCapsuleLayer({
    required this.manifest,
    required this.flyingCapsules,
    super.key,
    this.capsuleWidth = 34.0,
    this.capsuleHeight = 20.0,
  });

  /// Active theme pack manifest for jelly capsule palette resolution.
  final ThemeManifest manifest;

  /// Active undo capsules currently in flight across the machine stage.
  final List<FlyingUndoCapsule> flyingCapsules;

  /// Base logical width of each flying jelly pill capsule.
  final double capsuleWidth;

  /// Base logical height of each flying jelly pill capsule.
  final double capsuleHeight;

  @override
  Widget build(BuildContext context) {
    if (flyingCapsules.isEmpty) {
      return const IgnorePointer(child: SizedBox.expand());
    }

    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: FlyingUndoCapsulePainter(
            manifest: manifest,
            flyingCapsules: flyingCapsules,
            capsuleWidth: capsuleWidth,
            capsuleHeight: capsuleHeight,
          ),
        ),
      ),
    );
  }
}

/// [CustomPainter] for [FlyingUndoCapsuleLayer] (also usable standalone).
class FlyingUndoCapsulePainter extends CustomPainter {
  /// Creates a [FlyingUndoCapsulePainter].
  const FlyingUndoCapsulePainter({
    required this.manifest,
    required this.flyingCapsules,
    this.capsuleWidth = 34.0,
    this.capsuleHeight = 20.0,
  });

  /// Active theme pack manifest.
  final ThemeManifest manifest;

  /// Active undo capsules currently in flight.
  final List<FlyingUndoCapsule> flyingCapsules;

  /// Base pill width in logical pixels.
  final double capsuleWidth;

  /// Base pill height in logical pixels.
  final double capsuleHeight;

  static Offset _sampleBezier(FlyingUndoCapsule capsule, double t) {
    final double clamped = t.clamp(0.0, 1.0);
    final double inv = 1.0 - clamped;
    return Offset(
      inv * inv * capsule.startOffset.dx +
          2.0 * inv * clamped * capsule.controlOffset.dx +
          clamped * clamped * capsule.endOffset.dx,
      inv * inv * capsule.startOffset.dy +
          2.0 * inv * clamped * capsule.controlOffset.dy +
          clamped * clamped * capsule.endOffset.dy,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (flyingCapsules.isEmpty) {
      return;
    }

    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    for (final FlyingUndoCapsule capsule in flyingCapsules) {
      final double t = capsule.progress.clamp(0.0, 1.0);
      final Color baseColor = palette.capsuleColorFor(capsule.colorKey);

      // Smooth fade-out only during the final 10% as the capsule enters the tube cap.
      final double opacity =
          t > 0.90 ? ((1.0 - t) / 0.10).clamp(0.0, 1.0) : 1.0;
      if (opacity <= 0.01) {
        continue;
      }

      // Subtle perspective pop-out near arc apex (t = 0.5) and gentle tuck at entry.
      final double arcLift = math.sin(t * math.pi);
      final double scale = 0.94 + arcLift * 0.22 - t * 0.08;

      // Delicate translucent jelly wake trail behind the soaring capsule.
      for (int step = 3; step >= 1; step--) {
        final double trailT = t - step * 0.045;
        if (trailT <= 0.0) {
          continue;
        }
        final Offset trailPos = _sampleBezier(capsule, trailT);
        final double trailRadius = (capsuleHeight * 0.30) * (1.0 - step * 0.22);
        final Paint trailPaint = Paint()
          ..color = baseColor.withValues(
            alpha: (isDark ? 0.24 : 0.20) * (1.0 - step * 0.26) * opacity,
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6);
        canvas.drawCircle(trailPos, trailRadius, trailPaint);
      }

      final Offset currentPos = capsule.currentOffset;
      paintJellyCapsule(
        polished: palette.isSpecial,
        canvas: canvas,
        center: currentPos,
        width: capsuleWidth * scale,
        height: capsuleHeight * scale,
        angle: capsule.rotation,
        baseColor: baseColor,
        opacity: opacity,
        isDark: isDark,
        shape: CapsuleShapeKind.pill,
      );
    }
  }

  @override
  bool shouldRepaint(FlyingUndoCapsulePainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.flyingCapsules != flyingCapsules ||
        oldDelegate.capsuleWidth != capsuleWidth ||
        oldDelegate.capsuleHeight != capsuleHeight;
  }
}
