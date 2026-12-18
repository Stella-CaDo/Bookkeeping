import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui show Picture, PictureRecorder, PointMode;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Deterministic precomputed speckle coordinates for a single [MicroGrainPainter]
/// texture tile, split into bright micro-facets and recessed micro-pores.
class _MicroGrainTileData {
  const _MicroGrainTileData({
    required this.fineLight,
    required this.fineDark,
    required this.mineralLight,
    required this.mineralDark,
  });

  final List<Offset> fineLight;
  final List<Offset> fineDark;
  final List<Offset> mineralLight;
  final List<Offset> mineralDark;
}

/// Creamy matte-ceramic (light) / bead-blasted graphite anodized metal (dark)
/// procedural L0 backdrop.
///
/// Renders a zero-asset, GPU-cached (`RepaintBoundary`) subtle micro-grain
/// texture (~2.5%–3.5% opacity) combined with a gentle top-left studio key
/// highlight, outer ambient vignette, and an optional whisper-quiet ambient
/// studio reflection drift ([ambientSheenPhase]) so the capsule machine chassis
/// feels like a physical tabletop instrument while faithfully preserving
/// [baseColor].
class MicroGrainBackdrop extends StatelessWidget {
  /// Creates a [MicroGrainBackdrop].
  const MicroGrainBackdrop({
    required this.baseColor,
    required this.isDark,
    super.key,
    this.child,
    this.grainOpacity,
    this.vignetteStrength = 1.0,
    this.ambientSheenPhase = 0.0,
    this.ambientSheenListenable,
  });

  /// Primary theme background tone (e.g. `palette.background`).
  final Color baseColor;

  /// Whether dark bead-blasted graphite mode is active (`false` = creamy ceramic).
  final bool isDark;

  /// Optional foreground widget tree layered over the textured chassis.
  final Widget? child;

  /// Optional explicit grain opacity override (`0.0..0.12`).
  ///
  /// Defaults to `0.028` in light mode and `0.032` in dark mode.
  final double? grainOpacity;

  /// Multiplier (`0.0..1.5`) for the subtle studio radial vignette & key glow.
  final double vignetteStrength;

  /// Normalized cyclic phase (`0.0..1.0`) driving an ultra-slow, whisper-quiet
  /// ambient studio reflection drift across the chassis (and a faint calm
  /// instrument perimeter glow in dark mode). Defaults to `0.0` (static).
  final double ambientSheenPhase;

  /// Optional live listenable driving ambient sheen directly in the painter
  /// without rebuilding [MicroGrainBackdrop] or its [child] subtree.
  final ValueListenable<double>? ambientSheenListenable;

  @override
  Widget build(BuildContext context) {
    final double resolvedOpacity =
        (grainOpacity ?? (isDark ? 0.032 : 0.028)).clamp(0.0, 0.12);

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        RepaintBoundary(
          child: CustomPaint(
            painter: MicroGrainPainter(
              baseColor: baseColor,
              isDark: isDark,
              grainOpacity: resolvedOpacity,
              vignetteStrength: vignetteStrength,
              ambientSheenPhase: ambientSheenPhase,
              ambientSheenListenable: ambientSheenListenable,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        if (child != null) child!,
      ],
    );
  }
}

/// Procedural creamy-ceramic / bead-blasted graphite surface [CustomPainter].
///
/// Uses stratified deterministic LCG stipple coordinates cached into a static
/// [ui.Picture] per `(size, baseColor, isDark, grainOpacity, vignetteStrength)`
/// so drifting ambient sheen frames replay the ~7,400 speckles in a single GPU
/// command list without re-iterating the tile grid.
class MicroGrainPainter extends CustomPainter {
  /// Creates a [MicroGrainPainter].
  const MicroGrainPainter({
    required this.baseColor,
    required this.isDark,
    this.grainOpacity = 0.028,
    this.vignetteStrength = 1.0,
    this.ambientSheenPhase = 0.0,
    this.ambientSheenListenable,
  }) : super(repaint: ambientSheenListenable);

  /// Square tile dimension in logical pixels for the repeating micro-grain.
  static const double tileSize = 112.0;

  /// Primary theme background color painted beneath the grain and vignette.
  final Color baseColor;

  /// Whether dark bead-blasted graphite anodized styling is active.
  final bool isDark;

  /// Micro-grain speckle alpha (typically `0.025..0.035`).
  final double grainOpacity;

  /// Multiplier (`0.0..1.5`) controlling studio ambient vignette intensity.
  final double vignetteStrength;

  /// Cyclic phase (`0.0..1.0`) modulating the subtle ambient studio reflection
  /// drift and dark-mode precision instrument perimeter glow.
  final double ambientSheenPhase;

  /// Optional live phase listenable overriding [ambientSheenPhase] at paint time.
  final ValueListenable<double>? ambientSheenListenable;

  static final _MicroGrainTileData _tile = _buildDeterministicTile();
  static const int _maxCachedPictures = 4;
  static final LinkedHashMap<String, ui.Picture> _staticPictureCache =
      LinkedHashMap<String, ui.Picture>();

  /// Total number of deterministic speckle primitives per tile (for tests).
  static int get specklesPerTile =>
      _tile.fineLight.length +
      _tile.fineDark.length +
      _tile.mineralLight.length +
      _tile.mineralDark.length;

  static _MicroGrainTileData _buildDeterministicTile() {
    // Stratified 14x14 grid (196 fine grains) + 6x6 subtle mineral flecks (36)
    // using a deterministic 32-bit LCG so the ceramic finish has zero clumping.
    int seed = 0x5A17C0DE;
    double nextUnit() {
      seed = (seed * 1664525 + 1013904223) & 0x7FFFFFFF;
      return seed / 0x7FFFFFFF;
    }

    final List<Offset> fineLight = <Offset>[];
    final List<Offset> fineDark = <Offset>[];
    const int fineGrid = 14;
    const double fineCell = tileSize / fineGrid;
    for (int gy = 0; gy < fineGrid; gy++) {
      for (int gx = 0; gx < fineGrid; gx++) {
        final double x = (gx + 0.14 + nextUnit() * 0.72) * fineCell;
        final double y = (gy + 0.14 + nextUnit() * 0.72) * fineCell;
        final bool isLight = nextUnit() >= 0.48;
        if (isLight) {
          fineLight.add(Offset(x, y));
        } else {
          fineDark.add(Offset(x, y));
        }
      }
    }

    final List<Offset> mineralLight = <Offset>[];
    final List<Offset> mineralDark = <Offset>[];
    const int mineralGrid = 6;
    const double mineralCell = tileSize / mineralGrid;
    for (int gy = 0; gy < mineralGrid; gy++) {
      for (int gx = 0; gx < mineralGrid; gx++) {
        final double x = (gx + 0.18 + nextUnit() * 0.64) * mineralCell;
        final double y = (gy + 0.18 + nextUnit() * 0.64) * mineralCell;
        if (nextUnit() >= 0.50) {
          mineralLight.add(Offset(x, y));
        } else {
          mineralDark.add(Offset(x, y));
        }
      }
    }

    return _MicroGrainTileData(
      fineLight: List<Offset>.unmodifiable(fineLight),
      fineDark: List<Offset>.unmodifiable(fineDark),
      mineralLight: List<Offset>.unmodifiable(mineralLight),
      mineralDark: List<Offset>.unmodifiable(mineralDark),
    );
  }

  ui.Picture _obtainStaticBasePicture(Size size, double v, double alpha) {
    final String key =
        '${size.width.round()}x${size.height.round()}_${baseColor.toARGB32()}_'
        '${isDark ? 1 : 0}_${(v * 1000).round()}_${(alpha * 10000).round()}';
    final ui.Picture? cached = _staticPictureCache.remove(key);
    if (cached != null) {
      _staticPictureCache[key] = cached;
      return cached;
    }

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas c = Canvas(recorder);
    final Rect bounds = Offset.zero & size;

    // 1. Solid theme chassis base color.
    c.drawRect(bounds, Paint()..color = baseColor);

    // 2. Static peripheral vignette.
    if (v > 0.001) {
      final Paint vignettePaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, -0.06),
          radius: 1.06,
          stops: const <double>[0.44, 0.80, 1.0],
          colors: isDark
              ? <Color>[
                  Colors.transparent,
                  const Color(0xFF060709).withValues(alpha: 0.060 * v),
                  const Color(0xFF060709).withValues(alpha: 0.165 * v),
                ]
              : <Color>[
                  Colors.transparent,
                  const Color(0xFF2E2B25).withValues(alpha: 0.011 * v),
                  const Color(0xFF2E2B25).withValues(alpha: 0.032 * v),
                ],
        ).createShader(bounds);
      c.drawRect(bounds, vignettePaint);
    }

    // 3. Tiled procedural creamy-ceramic / bead-blasted graphite micro-grain.
    if (alpha > 0.0005) {
      final Paint fineLightPaint = Paint()
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.square
        ..color = (isDark ? const Color(0xFFDCE6F5) : const Color(0xFFFFFDF9))
            .withValues(alpha: alpha * (isDark ? 1.08 : 1.18));

      final Paint fineDarkPaint = Paint()
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.square
        ..color = (isDark ? const Color(0xFF050608) : const Color(0xFF2B2823))
            .withValues(alpha: alpha * (isDark ? 1.25 : 0.88));

      final Paint mineralLightPaint = Paint()
        ..strokeWidth = 1.45
        ..strokeCap = StrokeCap.round
        ..color = (isDark ? const Color(0xFFC4D4EB) : const Color(0xFFFFFDF6))
            .withValues(alpha: alpha * 0.56);

      final Paint mineralDarkPaint = Paint()
        ..strokeWidth = 1.45
        ..strokeCap = StrokeCap.round
        ..color = (isDark ? const Color(0xFF06070A) : const Color(0xFF3A362F))
            .withValues(alpha: alpha * 0.50);

      final int cols = (size.width / tileSize).ceil();
      final int rows = (size.height / tileSize).ceil();

      c.save();
      c.clipRect(bounds);
      for (int row = 0; row < rows; row++) {
        final double ty = row * tileSize;
        for (int col = 0; col < cols; col++) {
          final double tx = col * tileSize;
          c.save();
          c.translate(tx, ty);
          c.drawPoints(ui.PointMode.points, _tile.fineLight, fineLightPaint);
          c.drawPoints(ui.PointMode.points, _tile.fineDark, fineDarkPaint);
          c.drawPoints(
            ui.PointMode.points,
            _tile.mineralLight,
            mineralLightPaint,
          );
          c.drawPoints(
            ui.PointMode.points,
            _tile.mineralDark,
            mineralDarkPaint,
          );
          c.restore();
        }
      }
      c.restore();
    }

    final ui.Picture picture = recorder.endRecording();
    _staticPictureCache[key] = picture;
    while (_staticPictureCache.length > _maxCachedPictures) {
      final String oldestKey = _staticPictureCache.keys.first;
      _staticPictureCache.remove(oldestKey)?.dispose();
    }
    return picture;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final Rect bounds = Offset.zero & size;
    final double v = vignetteStrength.clamp(0.0, 1.5);
    final double alpha = grainOpacity.clamp(0.0, 0.12);

    // 1. Replay cached static base + vignette + tiled micro-grain speckles.
    canvas.drawPicture(_obtainStaticBasePicture(size, v, alpha));

    // 2. Lightweight dynamic ambient studio key glow & reflection drift.
    if (v <= 0.001) {
      return;
    }

    final double phase = ambientSheenListenable?.value ?? ambientSheenPhase;
    final double phaseAngle = phase * math.pi * 2.0;
    final double driftSin = math.sin(phaseAngle);
    final double driftCos = math.cos(phaseAngle);

    final Paint keyGlowPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          -0.24 + 0.12 * driftSin,
          -0.48 + 0.08 * driftCos,
        ),
        radius: 1.12,
        colors: isDark
            ? <Color>[
                const Color(0xFFD6E2F5).withValues(alpha: 0.044 * v),
                Colors.transparent,
              ]
            : <Color>[
                const Color(0xFFFFFDF7).withValues(alpha: 0.068 * v),
                Colors.transparent,
              ],
      ).createShader(bounds);
    canvas.drawRect(bounds, keyGlowPaint);

    final double sheenOffset = 0.34 * driftSin;
    final Paint ambientSheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1.15 + sheenOffset, -0.85),
        end: Alignment(0.95 + sheenOffset, 0.85),
        stops: const <double>[0.0, 0.38, 0.50, 0.62, 1.0],
        colors: isDark
            ? <Color>[
                Colors.transparent,
                Colors.transparent,
                const Color(0xFFCFE0FA).withValues(alpha: 0.026 * v),
                Colors.transparent,
                Colors.transparent,
              ]
            : <Color>[
                Colors.transparent,
                Colors.transparent,
                const Color(0xFFFFFDF8).withValues(alpha: 0.034 * v),
                Colors.transparent,
                Colors.transparent,
              ],
      ).createShader(bounds);
    canvas.drawRect(bounds, ambientSheenPaint);

    if (isDark) {
      final double perimeterPulse = 0.85 + 0.15 * (0.5 + 0.5 * driftCos);
      final Paint topPerimeterGlow = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.12, 1.0],
          colors: <Color>[
            const Color(0xFFB8D0F4)
                .withValues(alpha: 0.034 * v * perimeterPulse),
            Colors.transparent,
            Colors.transparent,
          ],
        ).createShader(bounds);
      canvas.drawRect(bounds, topPerimeterGlow);

      final Paint sidePerimeterGlow = Paint()
        ..shader = LinearGradient(
          stops: const <double>[0.0, 0.05, 0.95, 1.0],
          colors: <Color>[
            const Color(0xFFB8D0F4)
                .withValues(alpha: 0.022 * v * perimeterPulse),
            Colors.transparent,
            Colors.transparent,
            const Color(0xFFB8D0F4)
                .withValues(alpha: 0.022 * v * perimeterPulse),
          ],
        ).createShader(bounds);
      canvas.drawRect(bounds, sidePerimeterGlow);
    }
  }

  @override
  bool shouldRepaint(MicroGrainPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.baseColor != baseColor ||
        (oldDelegate.grainOpacity - grainOpacity).abs() > 0.0005 ||
        (oldDelegate.vignetteStrength - vignetteStrength).abs() > 0.0005 ||
        (oldDelegate.ambientSheenPhase - ambientSheenPhase).abs() > 0.0005 ||
        oldDelegate.ambientSheenListenable != ambientSheenListenable;
  }
}
