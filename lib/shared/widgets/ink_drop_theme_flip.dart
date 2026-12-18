import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Pure-math geometry state computed per frame for the Ink Drop Circular Theme
/// Flip effect, preserving all timing, easing, metaball oval, organic puddle,
/// and crown droplet parameters from the Stringers reference implementation.
class InkDropGeometry {
  /// Flat list of `[cx, cy, rx, ry, ...]` ovals forming the metaball ink drop,
  /// neck, trailing thread, and crown droplets.
  final List<double> ovals = <double>[];

  /// Closed 140-vertex wobbling puddle path when `pool == true`.
  Path? poolPath;

  /// Whether [poolPath] is active this frame.
  bool hasPool = false;

  /// Whether the ink has fully covered the viewport (`e >= pourDuration`).
  bool isFull = false;

  /// Tight bounding box of all active ink primitives for fast `saveLayer` culling.
  double minX = 1e9;
  double minY = 1e9;
  double maxX = -1e9;
  double maxY = -1e9;

  /// Whether any ink primitive should be painted this frame.
  bool get hasInk => hasPool || ovals.isNotEmpty;

  /// Adds an axis-aligned oval `(cx, cy, r*sx, r*sy)` and expands bounds.
  void addOval(double cx, double cy, double r, double sx, double sy) {
    if (r <= 0.3) {
      return;
    }
    final double rx = r * sx;
    final double ry = r * sy;
    ovals
      ..add(cx)
      ..add(cy)
      ..add(rx)
      ..add(ry);
    if (cx - rx < minX) minX = cx - rx;
    if (cy - ry < minY) minY = cy - ry;
    if (cx + rx > maxX) maxX = cx + rx;
    if (cy + ry > maxY) maxY = cy + ry;
  }
}

/// Exact timing, easing, and metaball geometry kernel ported 1:1 from
/// `ink-drop-circular-theme-flip.tsx`.
abstract final class InkDropMotionSpec {
  /// Full flip period from the reference loop (`2.75s`).
  static const double halfLoopSec = 2.75;

  /// Timeline offset at which ink begins welling up inside the toggle button.
  static const double swellStartSec = 0.22;

  /// Pinch-off instant when the hanging drop detaches (`0.90s`).
  static const double pinchSec = 0.90;

  /// Impact instant when the falling drop splats on the screen (`1.26s`).
  static const double impactSec = 1.26;

  /// Duration for the wobbling ink puddle to cover the full screen (`1.02s`).
  static const double pourDurationSec = 1.02;

  /// Duration for the center-out radial theme material reveal (`0.88s`).
  static const double centerRadialDurationSec = 0.88;

  /// Active tap-triggered transition duration (`(1.26 + 1.02) - 0.22 = 2.06s`).
  static const double activeTransitionSec =
      (impactSec + pourDurationSec) - swellStartSec;

  /// Distance in logical pixels the bulging drop hangs below the toggle before pinch.
  static const double hangDistancePx = 40.0;

  /// Ambient breathing beat period (`1.375s`, divides the 5.5s loop seamlessly).
  static const double beatPeriodSec = 1.375;

  /// Continuous sun rotation speed (`135 / 5.5` degrees per second).
  static const double sunDegPerSec = 135.0 / 5.5;

  /// Metaball Gaussian blur radius (`5.0`).
  static const double metaballBlurSigma = 5.0;

  /// Metaball alpha-threshold ramp slope (`20.0`).
  static const double metaballSlope = 20.0;

  /// Flutter `ColorFilter.matrix` 5th-column alpha offset (`(0.5 - 20/2) * 255`).
  static const double metaballAlphaOffset255 =
      (0.5 - metaballSlope / 2.0) * 255.0;

  /// Soft contact shadow outer blur radius (`9.0`).
  static const double shadowBlurSigma = 9.0;

  /// Soft contact shadow vertical offset (`+5.0px`).
  static const double shadowOffsetY = 5.0;

  /// Soft contact shadow opacity (`0.30`).
  static const double shadowOpacity = 0.30;

  /// Clamps [x] into `0.0..1.0`.
  static double clamp01(double x) => x.clamp(0.0, 1.0);

  /// Hermite smoothstep (`3p^2 - 2p^3`).
  static double smooth(double x) {
    final double p = clamp01(x);
    return p * p * (3.0 - 2.0 * p);
  }

  /// Deterministic hash matching the reference shader worklet.
  static double hash(int i, double seed) {
    final double v = math.sin(i * 127.1 + seed * 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  /// Computes the expanding, wobbling 4-harmonic pool and 11 crown + satellite
  /// droplets at elapsed seconds [e] since impact.
  static void computePool({
    required InkDropGeometry geo,
    required double cx,
    required double cy,
    required double e,
    required double width,
    required double height,
    required double seed,
  }) {
    if (e < 0.0) {
      return;
    }
    if (e >= pourDurationSec) {
      geo.isFull = true;
      return;
    }

    final double dx = math.max(cx, width - cx);
    final double dy = math.max(cy, height - cy);
    final double rMax = math.sqrt(dx * dx + dy * dy) * 1.12 + 20.0;
    final double p = e / pourDurationSec;

    // Quick splat, then a heavy pour that eases in and out.
    final double splat = 44.0 * (1.0 - math.exp(-e * 20.0));
    final double grow = (math.pow(p, 1.7).toDouble() * (1.0 - 0.35 * p)) / 0.65;
    final double radius =
        splat + rMax * math.min(1.0, grow * (0.55 + 0.45 * smooth(p * 1.2)));
    final double amp = 0.15 * math.exp(-e * 3.4) + 0.016 * (1.0 - p);

    final Path path = Path();
    const int n = 140;
    for (int i = 0; i < n; i++) {
      final double th = (i / n) * 2.0 * math.pi;
      double w = 0.0;
      w += math.sin(th * 3.0 + seed * 6.1 + e * 1.3) * 0.5;
      w += math.sin(th * 5.0 - seed * 3.7 - e * 2.1) * 0.34;
      w += math.sin(th * 8.0 + seed * 9.3 + e * 3.0) * 0.22;
      w += math.sin(th * 13.0 - seed * 1.9 - e * 4.2) * 0.12;
      // Fingers: sharpen positive lobes.
      final double pos = math.max(0.0, w);
      final double r = radius * (1.0 + amp * (w + pos * pos * 0.9));
      final double x = cx + math.cos(th) * r;
      final double y = cy + math.sin(th) * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    geo.poolPath = path;
    geo.hasPool = true;
    final double ext = radius * (1.0 + amp * 2.5);
    if (cx - ext < geo.minX) geo.minX = cx - ext;
    if (cy - ext < geo.minY) geo.minY = cy - ext;
    if (cx + ext > geo.maxX) geo.maxX = cx + ext;
    if (cy + ext > geo.maxY) geo.maxY = cy + ext;

    // Crown droplets + satellites (`e < 0.5s`).
    if (e < 0.5) {
      const int count = 11;
      for (int i = 0; i < count; i++) {
        final double a =
            ((i + hash(i, seed) * 0.7) / count) * 2.0 * math.pi + seed;
        final double reach = 70.0 + hash(i + 20, seed) * 90.0;
        final double d = 10.0 + reach * (1.0 - math.exp(-e * 9.0)) + e * 60.0;
        final double rr =
            (4.5 + hash(i + 40, seed) * 5.5) * (1.0 - smooth(e / 0.5) * 0.5);
        geo.addOval(
          cx + math.cos(a) * d,
          cy + math.sin(a) * d * 0.92 + e * e * 160.0,
          rr,
          1.0,
          1.0,
        );
        final double d2 = d * 0.62;
        geo.addOval(
          cx + math.cos(a + 0.16) * d2,
          cy + math.sin(a + 0.16) * d2,
          rr * 0.62,
          1.0,
          1.0,
        );
      }
    }
  }

  /// Evaluates the full scripted drop timeline at [u] seconds:
  /// 1. Swells inside the toggle `(tx, ty)`,
  /// 2. Bulges and forms a 5-step metaball neck down by [hangDistancePx],
  /// 3. Pinches off at [pinchSec] with trailing thread & toggle recoil,
  /// 4. Impacts at `(tx, iy)` at [impactSec] and pours across `[width, height]`.
  static InkDropGeometry computeScriptedDrop({
    required double u,
    required double tx,
    required double ty,
    required double width,
    required double height,
    required double seed,
  }) {
    final InkDropGeometry geo = InkDropGeometry();
    final double e = u - impactSec;
    if (e >= pourDurationSec) {
      geo.isFull = true;
      return geo;
    }

    final double ix = tx;
    final double iy = (ty + height * 0.27).clamp(ty + 64.0, height - 80.0);

    // 1. Ink wells up inside the toggle.
    final double f = smooth((u - swellStartSec) / 0.30);
    if (f > 0.0) {
      final double breathe =
          1.0 + 0.05 * math.sin(u * 9.0) * (1.0 - smooth((u - 0.90) / 0.30));
      geo.addOval(tx, ty, 24.5 * f * breathe, 1.0, 1.0);
    }

    // 2. Bulge hanging under the toggle.
    final double b = smooth((u - 0.46) / 0.42);
    final double q = clamp01((u - pinchSec) / (impactSec - pinchSec));
    if (b > 0.0 && u < pinchSec) {
      final double y = ty + 6.0 + b * hangDistancePx;
      geo.addOval(tx, y, 7.0 + 5.5 * b, 1.0 - 0.06 * b, 1.0 + 0.12 * b);
      // 5-step metaball neck.
      const int steps = 5;
      for (int i = 1; i < steps; i++) {
        final double k = i / steps;
        final double ny = ty + 14.0 + (y - ty - 14.0) * k;
        final double nr =
            (10.5 - 5.0 * math.sin(k * math.pi) * b) * (1.0 - 0.25 * b * k);
        geo.addOval(tx, ny, nr, 1.0, 1.0);
      }
    }

    // 3. Pinch-off and fall.
    if (u >= pinchSec && e < 0.0) {
      final double yStart = ty + 6.0 + hangDistancePx;
      final double fall = q * q * (0.75 + 0.25 * q);
      final double y = yStart + (iy - yStart) * fall;
      final double stretch = 1.0 + 0.75 * q;
      geo.addOval(tx, y, 12.5, 1.0 - 0.16 * q, stretch);

      // Tail thread droplets.
      for (int i = 1; i <= 4; i++) {
        final double tyy = y - 12.5 * stretch - i * (3.0 + 10.0 * q);
        if (tyy > ty + 20.0) {
          geo.addOval(
            tx,
            tyy,
            math.max(0.0, 8.5 - i * 1.5) * (1.0 - 0.3 * q),
            1.0,
            1.0,
          );
        }
      }

      // Neck snapping back into the toggle.
      final double back = 1.0 - smooth(q * 3.2);
      if (back > 0.0) {
        geo.addOval(tx, ty + 14.0 + 20.0 * back, 9.5 * back + 2.0, 1.0, 1.0);
        geo.addOval(tx, ty + 14.0 + 9.0 * back, 10.5 * back + 2.0, 1.0, 1.0);
      }

      // Toggle recoil.
      geo.addOval(
        tx,
        ty,
        24.5 + 2.5 * math.sin(q * math.pi * 2.2) * (1.0 - q),
        1.0,
        1.0,
      );
    }

    // 4. Impact splat & organic puddle pour.
    computePool(
      geo: geo,
      cx: ix,
      cy: iy,
      e: e,
      width: width,
      height: height,
      seed: seed,
    );

    return geo;
  }

  /// Evaluates a center-out organic radial theme reveal expanding from the
  /// exact viewport center `(width / 2, height / 2)` outward over
  /// [centerRadialDurationSec] seconds.
  static InkDropGeometry computeCenterRipple({
    required double elapsedSec,
    required double width,
    required double height,
    required double seed,
  }) {
    final InkDropGeometry geo = InkDropGeometry();
    if (elapsedSec >= centerRadialDurationSec) {
      geo.isFull = true;
      return geo;
    }
    final double scaledE =
        (elapsedSec / centerRadialDurationSec) * pourDurationSec;
    computePool(
      geo: geo,
      cx: width * 0.5,
      cy: height * 0.5,
      e: scaledE,
      width: width,
      height: height,
      seed: seed,
    );
    return geo;
  }
}

enum _ThemeTransitionMode {
  inkDrop,
  centerRadial,
}

/// Full-viewport host that captures the outgoing themed screen via
/// [RepaintBoundary], switches to the incoming live theme underneath, and
/// punches out the metaball ink-drop mask (`BlendMode.dstOut` + contact shadow)
/// at 60fps.
class InkDropThemeFlipHost extends StatefulWidget {
  /// Creates an [InkDropThemeFlipHost].
  const InkDropThemeFlipHost({
    required this.child,
    super.key,
  });

  /// Root app shell wrapped by this ink-drop transition overlay.
  final Widget child;

  @override
  State<InkDropThemeFlipHost> createState() => InkDropThemeFlipHostState();
}

/// Public state controller for [InkDropThemeFlipHost].
class InkDropThemeFlipHostState extends State<InkDropThemeFlipHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _hostKey = GlobalKey();
  final GlobalKey _boundaryKey = GlobalKey();

  late final Ticker _ticker;
  final ValueNotifier<double> _uNotifier =
      ValueNotifier<double>(InkDropMotionSpec.swellStartSec);
  ui.Image? _outgoingImage;
  Color _outgoingFallbackColor = const Color(0xFFF7F7F9);
  bool _isAnimating = false;
  bool _fromDark = false;
  _ThemeTransitionMode _mode = _ThemeTransitionMode.inkDrop;
  Offset _originLocal = const Offset(344.0, 32.0);
  double _seed = 0.7;
  int _flipCount = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _uNotifier.dispose();
    _outgoingImage?.dispose();
    _outgoingImage = null;
    super.dispose();
  }

  /// Whether an ink-drop theme flip animation is currently playing.
  bool get isAnimating => _isAnimating;

  /// Captures the current screen, invokes [onSwitchTheme] to flip the real
  /// theme underneath, and plays the scripted Ink Drop Circular Theme Flip from
  /// [globalOrigin] (the center of the tapped top-right theme toggle button).
  Future<void> triggerInkDropFlip({
    required Offset globalOrigin,
    required bool fromDark,
    required Color outgoingBackgroundColor,
    required Future<void> Function() onSwitchTheme,
  }) async {
    if (!mounted) {
      return;
    }

    // Resolve button center in host-local coordinates.
    Offset localOrigin = const Offset(344.0, 32.0);
    final RenderObject? hostObj = _hostKey.currentContext?.findRenderObject();
    if (hostObj is RenderBox && hostObj.hasSize) {
      localOrigin = hostObj.globalToLocal(globalOrigin);
    }

    // Capture a GPU raster snapshot of the outgoing screen on real devices/web.
    // (In headless `flutter_test` environments, `WidgetsBinding.instance` is a
    // `TestWidgetsFlutterBinding` where `toImage` is not pumped synchronously,
    // so we gracefully fall back to the solid outgoing backdrop.)
    ui.Image? captured;
    final bool canCaptureRealFrame =
        WidgetsBinding.instance is WidgetsFlutterBinding;
    if (canCaptureRealFrame) {
      try {
        final RenderObject? boundaryObj =
            _boundaryKey.currentContext?.findRenderObject();
        if (boundaryObj is RenderRepaintBoundary && boundaryObj.hasSize) {
          final double dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
          captured = await boundaryObj.toImage(
            pixelRatio: math.min(dpr, 2.0),
          );
        }
      } catch (_) {
        captured = null;
      }
    }

    if (!mounted) {
      captured?.dispose();
      return;
    }

    _outgoingImage?.dispose();
    _outgoingImage = captured;
    _outgoingFallbackColor = outgoingBackgroundColor;
    _fromDark = fromDark;
    _mode = _ThemeTransitionMode.inkDrop;
    _originLocal = localOrigin;
    _uNotifier.value = InkDropMotionSpec.swellStartSec;
    _seed = (_flipCount % 2) * 2.3 + 0.7;
    _flipCount++;
    _isAnimating = true;

    // Flip the real underlying theme immediately while the captured outgoing
    // image covers the viewport, then let the ink drop punch through live!
    unawaited(onSwitchTheme());

    if (_ticker.isActive) {
      _ticker.stop();
    }
    _ticker.start();
    setState(() {});
  }

  /// Captures the current screen, invokes [onSwitchTheme] to switch the active
  /// material finish underneath, and expands an organic radial reveal from the
  /// exact center of the screen outward until the entire theme is rendered.
  Future<void> triggerCenterRippleSwitch({
    required bool fromDark,
    required Color outgoingBackgroundColor,
    required Future<void> Function() onSwitchTheme,
  }) async {
    if (!mounted) {
      return;
    }

    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      unawaited(onSwitchTheme());
      return;
    }

    ui.Image? captured;
    final bool canCaptureRealFrame =
        WidgetsBinding.instance is WidgetsFlutterBinding;
    if (canCaptureRealFrame) {
      try {
        final RenderObject? boundaryObj =
            _boundaryKey.currentContext?.findRenderObject();
        if (boundaryObj is RenderRepaintBoundary && boundaryObj.hasSize) {
          final double dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
          captured = await boundaryObj.toImage(
            pixelRatio: math.min(dpr, 2.0),
          );
        }
      } catch (_) {
        captured = null;
      }
    }

    if (!mounted) {
      captured?.dispose();
      return;
    }

    _outgoingImage?.dispose();
    _outgoingImage = captured;
    _outgoingFallbackColor = outgoingBackgroundColor;
    _fromDark = fromDark;
    _mode = _ThemeTransitionMode.centerRadial;
    _uNotifier.value = 0.0;
    _seed = (_flipCount % 3) * 1.9 + 1.1;
    _flipCount++;
    _isAnimating = true;

    unawaited(onSwitchTheme());

    if (_ticker.isActive) {
      _ticker.stop();
    }
    _ticker.start();
    setState(() {});
  }

  void _onTick(Duration elapsed) {
    final double sec = elapsed.inMicroseconds / 1000000.0;
    if (_mode == _ThemeTransitionMode.centerRadial) {
      if (sec >= InkDropMotionSpec.centerRadialDurationSec) {
        _finishAnimation();
        return;
      }
      _uNotifier.value = sec;
      return;
    }
    if (sec >= InkDropMotionSpec.activeTransitionSec) {
      _finishAnimation();
      return;
    }
    _uNotifier.value = InkDropMotionSpec.swellStartSec + sec;
  }

  void _finishAnimation() {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _outgoingImage?.dispose();
    _outgoingImage = null;
    _isAnimating = false;
    _uNotifier.value = InkDropMotionSpec.swellStartSec;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: _hostKey,
      fit: StackFit.expand,
      children: <Widget>[
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (_isAnimating)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey<String>('ink_drop_theme_overlay'),
                  painter: _InkDropOverlayPainter(
                    outgoingImage: _outgoingImage,
                    outgoingFallbackColor: _outgoingFallbackColor,
                    fromDark: _fromDark,
                    mode: _mode,
                    origin: _originLocal,
                    uListenable: _uNotifier,
                    seed: _seed,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _InkDropOverlayPainter extends CustomPainter {
  _InkDropOverlayPainter({
    required this.outgoingImage,
    required this.outgoingFallbackColor,
    required this.fromDark,
    required this.mode,
    required this.origin,
    required this.uListenable,
    required this.seed,
  }) : super(repaint: uListenable);

  final ui.Image? outgoingImage;
  final Color outgoingFallbackColor;
  final bool fromDark;
  final _ThemeTransitionMode mode;
  final Offset origin;
  final ValueListenable<double> uListenable;
  final double seed;

  static final ui.ImageFilter _metaballBlur = ui.ImageFilter.blur(
    sigmaX: InkDropMotionSpec.metaballBlurSigma,
    sigmaY: InkDropMotionSpec.metaballBlurSigma,
    tileMode: TileMode.decal,
  );

  static final ui.ImageFilter _maskFilter = ui.ImageFilter.compose(
    outer: const ui.ColorFilter.matrix(<double>[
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
      InkDropMotionSpec.metaballSlope,
      InkDropMotionSpec.metaballAlphaOffset255,
    ]),
    inner: _metaballBlur,
  );

  static final ui.ImageFilter _shadowFilter = ui.ImageFilter.compose(
    outer: ui.ImageFilter.blur(
      sigmaX: InkDropMotionSpec.shadowBlurSigma,
      sigmaY: InkDropMotionSpec.shadowBlurSigma,
      tileMode: TileMode.decal,
    ),
    inner: ui.ImageFilter.compose(
      outer: const ui.ColorFilter.matrix(<double>[
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        InkDropMotionSpec.metaballSlope,
        InkDropMotionSpec.metaballAlphaOffset255,
      ]),
      inner: _metaballBlur,
    ),
  );

  static final Paint _whitePaint = Paint()
    ..color = Colors.white
    ..isAntiAlias = true;

  static final Paint _maskLayerPaint = Paint()..imageFilter = _maskFilter;

  static final Paint _shadowLayerPaint = Paint()
    ..imageFilter = _shadowFilter
    ..color = const Color.fromRGBO(0, 0, 0, InkDropMotionSpec.shadowOpacity);

  static final Paint _dstOutPaint = Paint()..blendMode = BlendMode.dstOut;

  static final Paint _imagePaint = Paint()
    ..filterQuality = FilterQuality.medium;

  void _drawInkPrimitives(Canvas canvas, InkDropGeometry geo) {
    if (geo.hasPool && geo.poolPath != null) {
      canvas.drawPath(geo.poolPath!, _whitePaint);
    }
    final List<double> ov = geo.ovals;
    for (int i = 0; i < ov.length; i += 4) {
      final double cx = ov[i];
      final double cy = ov[i + 1];
      final double rx = ov[i + 2];
      final double ry = ov[i + 3];
      canvas.drawOval(
        Rect.fromLTRB(cx - rx, cy - ry, cx + rx, cy + ry),
        _whitePaint,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final InkDropGeometry geo = mode == _ThemeTransitionMode.centerRadial
        ? InkDropMotionSpec.computeCenterRipple(
            elapsedSec: uListenable.value,
            width: size.width,
            height: size.height,
            seed: seed,
          )
        : InkDropMotionSpec.computeScriptedDrop(
            u: uListenable.value,
            tx: origin.dx,
            ty: origin.dy,
            width: size.width,
            height: size.height,
            seed: seed,
          );

    if (geo.isFull) {
      return;
    }

    final Rect fullRect = Offset.zero & size;

    // Isolated layer holding the outgoing screen + contact shadow, from which
    // we punch out the sharp metaball ink silhouette via BlendMode.dstOut to
    // reveal the live incoming themed UI directly underneath.
    canvas.saveLayer(fullRect, Paint());

    final ui.Image? img = outgoingImage;
    if (img != null) {
      final Rect src = Rect.fromLTWH(
        0.0,
        0.0,
        img.width.toDouble(),
        img.height.toDouble(),
      );
      canvas.drawImageRect(img, src, fullRect, _imagePaint);
    } else {
      canvas.drawRect(fullRect, Paint()..color = outgoingFallbackColor);
    }

    if (geo.hasInk) {
      final double x0 = math.max(0.0, geo.minX - 16.0);
      final double y0 = math.max(0.0, geo.minY - 16.0);
      final double x1 = math.min(size.width, geo.maxX + 16.0);
      final double y1 = math.min(size.height, geo.maxY + 16.0);

      if (x1 > x0 && y1 > y0) {
        // Soft contact shadow when dark ink pours across the light screen.
        if (!fromDark) {
          final double sx0 = math.max(0.0, x0 - 24.0);
          final double sy0 = math.max(0.0, y0 - 24.0);
          final double sx1 = math.min(size.width, x1 + 24.0);
          final double sy1 = math.min(size.height, y1 + 34.0);
          canvas.saveLayer(
            Rect.fromLTRB(sx0, sy0, sx1, sy1),
            _shadowLayerPaint,
          );
          canvas.translate(0.0, InkDropMotionSpec.shadowOffsetY);
          _drawInkPrimitives(canvas, geo);
          canvas.restore();
        }

        // Punch out the metaball ink mask to reveal the live incoming theme.
        final Rect maskBounds = Rect.fromLTRB(x0, y0, x1, y1);
        canvas.saveLayer(maskBounds, _dstOutPaint);
        canvas.saveLayer(maskBounds, _maskLayerPaint);
        _drawInkPrimitives(canvas, geo);
        canvas.restore();
        canvas.restore();
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_InkDropOverlayPainter oldDelegate) {
    return oldDelegate.uListenable != uListenable ||
        oldDelegate.fromDark != fromDark ||
        oldDelegate.mode != mode ||
        oldDelegate.origin != origin ||
        oldDelegate.seed != seed ||
        oldDelegate.outgoingImage != outgoingImage;
  }
}

/// Top-right circular theme toggle button rendering the reference's hand-drawn
/// crescent moon (gently rocking on the `1.375s` beat in dark mode) and 8-ray
/// rotating sun (`135 / 5.5` deg/sec in light mode).
class InkThemeToggleButton extends StatefulWidget {
  /// Creates an [InkThemeToggleButton].
  const InkThemeToggleButton({
    required this.manifest,
    required this.onToggleFromOrigin,
    super.key,
    this.size = 32.0,
  });

  /// Active theme pack manifest.
  final ThemeManifest manifest;

  /// Invoked with the button's global center [Offset] so [InkDropThemeFlipHost]
  /// spawns the ink drop directly out of this button.
  final ValueChanged<Offset> onToggleFromOrigin;

  /// Outer square button size in logical pixels (`30.0..34.0`).
  final double size;

  @override
  State<InkThemeToggleButton> createState() => _InkThemeToggleButtonState();
}

class _InkThemeToggleButtonState extends State<InkThemeToggleButton>
    with SingleTickerProviderStateMixin {
  final GlobalKey _buttonKey = GlobalKey();
  late final AnimationController _ambientController;

  @override
  void initState() {
    super.initState();
    // 5.5s seamless loop matching `BEAT_PERIOD = 1.375s` (4 beats) and
    // `SUN_DEG_PER_SEC = 135 / 5.5` (3 exact 45-degree ray steps per loop).
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5500),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      if (_ambientController.isAnimating) {
        _ambientController.stop();
      }
      _ambientController.value = 0.0;
    } else if (!_ambientController.isAnimating) {
      unawaited(_ambientController.repeat());
    }
  }

  @override
  void dispose() {
    _ambientController.dispose();
    super.dispose();
  }

  void _handleTap() {
    Offset globalCenter = Offset.zero;
    final RenderObject? box = _buttonKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      globalCenter = box.localToGlobal(box.size.center(Offset.zero));
    }
    widget.onToggleFromOrigin(globalCenter);
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = widget.manifest.isDark;
    final ThemePalette palette = widget.manifest.palette;

    return Semantics(
      button: true,
      label: isDark ? '切换为浅色主题' : '切换为暗黑主题',
      child: Tooltip(
        message: isDark ? '切到浅色' : '切到暗黑',
        child: GestureDetector(
          key: _buttonKey,
          behavior: HitTestBehavior.opaque,
          onTap: _handleTap,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: palette.isSpecial
                  ? palette.surfaceElevated
                  : (isDark
                      ? const Color(0xFF1D2029)
                      : const Color(0xFFEAEBEF)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: palette.housingMetallic.withValues(
                  alpha: isDark ? 0.42 : 0.65,
                ),
                width: 0.75,
              ),
            ),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: _SunMoonGlyphPainter(
                  isDark: isDark,
                  inkColor: palette.textPrimary,
                  progress: _ambientController,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SunMoonGlyphPainter extends CustomPainter {
  _SunMoonGlyphPainter({
    required this.isDark,
    required this.inkColor,
    required this.progress,
  }) : super(repaint: progress);

  final bool isDark;
  final Color inkColor;
  final Animation<double> progress;

  static final Path _moonPath = Path.combine(
    PathOperation.difference,
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(-0.8, 0.8), radius: 8.3)),
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(3.9, -3.7), radius: 7.3)),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final double tSec = progress.value * 5.5;
    final double scale = (size.shortestSide / 32.0) * 0.84;
    final Paint fill = Paint()
      ..color = inkColor
      ..isAntiAlias = true;
    final Paint ray = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.5);
    canvas.scale(scale, scale);

    if (isDark) {
      final double beat =
          math.sin((tSec / InkDropMotionSpec.beatPeriodSec) * 2.0 * math.pi);
      final double deg = -8.0 + 5.0 * beat;
      canvas.rotate(deg * math.pi / 180.0);
      canvas.drawPath(_moonPath, fill);
    } else {
      final double deg = (tSec * InkDropMotionSpec.sunDegPerSec) % 360.0;
      canvas.rotate(deg * math.pi / 180.0);
      canvas.drawCircle(Offset.zero, 4.1, fill);
      for (int i = 0; i < 8; i++) {
        canvas.drawLine(const Offset(7.0, 0.0), const Offset(8.9, 0.0), ray);
        canvas.rotate(math.pi / 4.0);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_SunMoonGlyphPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.inkColor != inkColor ||
        oldDelegate.progress != progress;
  }
}
