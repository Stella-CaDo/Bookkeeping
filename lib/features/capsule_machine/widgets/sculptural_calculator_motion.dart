import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Exact spring, timing, and easing kernel ported directly from the
/// Tactile Sculptural Calculator (`tactile-sculptural-calculator.tsx`)
/// reference implementation with zero external dependencies.
abstract final class SculpturalCalcMotion {
  /// Clamps [x] into `0.0..1.0`.
  static double clamp01(double x) => x.clamp(0.0, 1.0);

  /// Hermite smoothstep from [a] to [b] (`t * t * (3 - 2 * t)`).
  static double smooth(double a, double b, double x) {
    final double t = clamp01((x - a) / (b - a));
    return t * t * (3.0 - 2.0 * t);
  }

  /// Under-damped spring step response (`0 -> 1` with organic overshoot).
  ///
  /// Matches reference:
  /// `1 - exp(-z * w * e) * (cos(wd * e) + ((z * w) / wd) * sin(wd * e))`.
  static double spring(double e, double w, double z) {
    if (e <= 0.0) {
      return 0.0;
    }
    final double wd = w * math.sqrt(1.0 - z * z);
    return 1.0 -
        math.exp(-z * w * e) *
            (math.cos(wd * e) + ((z * w) / wd) * math.sin(wd * e));
  }

  /// Key-press bump envelope: crisp 60ms press-in ramp followed by an
  /// under-damped spring rebound (`exp(-d * 8) * cos(d * 15)`).
  static double pressBump(double e) {
    if (e < 0.0) {
      return 0.0;
    }
    if (e < 0.06) {
      return e / 0.06;
    }
    final double d = e - 0.06;
    return math.exp(-d * 8.0) * math.cos(d * 15.0);
  }

  /// Radial glow decay behind a struck key (`e < 0.6s`).
  static double keyGlowAlpha(double e) {
    if (e < 0.0 || e >= 0.6) {
      return 0.0;
    }
    return 0.16 * math.exp(-e * 7.0);
  }

  /// Radial glow radius expansion behind a struck key (`26 + 16 * smooth(0, 0.3, e)`).
  static double keyGlowRadius(double e) => 26.0 + 16.0 * smooth(0.0, 0.3, e);

  /// Drag-to-tilt sculpture spring-back decay (`exp(-5 * e) * cos(11 * e)`).
  static double tiltSpringBack(double e) {
    if (e <= 0.0 || e > 3.0) {
      return 0.0;
    }
    return math.exp(-5.0 * e) * math.cos(11.0 * e);
  }

  // Reference spring & timing constants (seconds / rad/s / damping ratio).
  static const double sharedShiftW = 19.0;
  static const double sharedShiftZ = 0.62;
  static const double enterDigitW = 21.0;
  static const double enterDigitZ = 0.42;
  static const double enterResultW = 17.0;
  static const double enterResultZ = 0.36;
  static const double enterDigitStaggerSec = 0.04;
  static const double enterResultStaggerSec = 0.055;
  static const double leavingDurationSec = 0.24;
  static const double keyPressSettleSec = 1.2;
  static const double displaySettleSec = 1.25;
  static const double extrusionAngleRad = 2.24; // down-left light vector
}

/// Sculptural extruded large-numeral display adapted to all 6 CAPSULE themes.
///
/// Renders extruded 3D numerals rising out of the recessed display slab with
/// the reference under-damped springs (`w=21/17, z=0.42/0.36`, shared-prefix
/// glide `w=19, z=0.62`, leaving sink `0.24s`), plus interactive drag-to-tilt
/// shadow/extrusion parallax that springs back on release (`exp(-5e)*cos(11e)`).
class SculpturalNumeralDisplay extends StatefulWidget {
  /// Creates a [SculpturalNumeralDisplay].
  const SculpturalNumeralDisplay({
    required this.manifest,
    required this.mainReadout,
    required this.isNegative,
    required this.compact,
    required this.isEvaluationResult,
    super.key,
    this.expressionLine,
    this.feedbackMessage,
    this.activeOperator,
    this.categoryAccent,
  });

  /// Active theme pack manifest.
  final ThemeManifest manifest;

  /// Main formatted currency readout (e.g. `'¥ 23.68'`).
  final String mainReadout;

  /// Whether the readout value is negative.
  final bool isNegative;

  /// Compact height density for small screens.
  final bool compact;

  /// Uses the celebratory result spring (`w=17, z=0.36, stagger=55ms`) when `true`.
  final bool isEvaluationResult;

  /// Optional live arithmetic expression above the main readout.
  final String? expressionLine;

  /// Optional transient validation message.
  final String? feedbackMessage;

  /// Optional active arithmetic operator (`'+'` or `'-'`).
  final String? activeOperator;

  /// Accent color for active operator pill & subtle top rim.
  final Color? categoryAccent;

  @override
  State<SculpturalNumeralDisplay> createState() =>
      _SculpturalNumeralDisplayState();
}

class _SculpturalNumeralDisplayState extends State<SculpturalNumeralDisplay>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);

  String _prevReadout = '';
  String _curReadout = '';
  bool _isResultAnim = false;
  double _clockSec = 0.0;
  double _changeSec = -10.0;
  Duration? _lastTickElapsed;

  // Interactive drag-to-tilt sculpture parallax.
  bool _dragging = false;
  double _dragX = 0.0;
  double _dragY = 0.0;
  double _relX = 0.0;
  double _relY = 0.0;
  double _relSec = -100.0;

  @override
  void initState() {
    super.initState();
    _curReadout = widget.mainReadout;
    _prevReadout = widget.mainReadout;
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(SculpturalNumeralDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mainReadout != _curReadout) {
      final bool disableAnimations =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      _prevReadout = disableAnimations ? widget.mainReadout : _curReadout;
      _curReadout = widget.mainReadout;
      _isResultAnim = widget.isEvaluationResult;
      if (disableAnimations) {
        _changeSec = _clockSec - 10.0;
      } else {
        _changeSec = _clockSec;
        _ensureTickerRunning();
      }
      _paintTick.value++;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastTickElapsed = null;
      _ticker.start();
    }
  }

  bool get _hasActiveMotion {
    final double eDisplay = _clockSec - _changeSec;
    final double eTilt = _clockSec - _relSec;
    return _dragging ||
        eDisplay < SculpturalCalcMotion.displaySettleSec ||
        eTilt < 2.2;
  }

  void _onTick(Duration elapsed) {
    final Duration? prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final double dt = prev == null
        ? 1.0 / 60.0
        : ((elapsed - prev).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _clockSec += dt;

    if (!_hasActiveMotion) {
      _ticker.stop();
      _lastTickElapsed = null;
    }
    _paintTick.value++;
  }

  void _handlePanStart(DragStartDetails details) {
    _dragging = true;
    _dragX = 0.0;
    _dragY = 0.0;
    _ensureTickerRunning();
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (!_dragging) {
      return;
    }
    _dragX = (_dragX + details.delta.dx).clamp(-36.0, 36.0);
    _dragY = (_dragY + details.delta.dy).clamp(-26.0, 26.0);
    _paintTick.value++;
  }

  void _handlePanEnd(DragEndDetails details) {
    if (!_dragging) {
      return;
    }
    _dragging = false;
    _relX = _dragX;
    _relY = _dragY;
    _relSec = _clockSec;
    _ensureTickerRunning();
  }

  void _handlePanCancel() {
    if (!_dragging) {
      return;
    }
    _dragging = false;
    _relX = _dragX;
    _relY = _dragY;
    _relSec = _clockSec;
    _ensureTickerRunning();
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = widget.manifest.palette;
    final bool isDark = widget.manifest.isDark;
    final Color accent = widget.categoryAccent ?? palette.accentBlue;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: _handlePanStart,
      onPanUpdate: _handlePanUpdate,
      onPanEnd: _handlePanEnd,
      onPanCancel: _handlePanCancel,
      child: Container(
        padding: const EdgeInsets.all(2.2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? <Color>[
                    Colors.black.withValues(alpha: 0.84),
                    palette.background,
                    palette.surfaceElevated.withValues(alpha: 0.65),
                    palette.housingMetallic.withValues(alpha: 0.45),
                  ]
                : <Color>[
                    Color.lerp(
                      palette.housingMetallic,
                      palette.textPrimary,
                      0.26,
                    )!,
                    palette.housingMetallic,
                    palette.background,
                    palette.surface,
                  ],
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: widget.compact ? 78 : 90,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? <Color>[
                        const Color(0xFF0A0B0F),
                        palette.background,
                        palette.housingPrimary,
                      ]
                    : palette.isSpecial
                        ? <Color>[
                            palette.housingPrimary,
                            palette.surfaceElevated,
                            palette.surface,
                          ]
                        : const <Color>[
                            Color(0xFFE5E6DD),
                            Color(0xFFEDEEE6),
                            Color(0xFFF4F5EE),
                          ],
              ),
              border: Border.all(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.90)
                    : Color.lerp(
                        palette.housingMetallic,
                        palette.textPrimary,
                        0.28,
                      )!
                        .withValues(alpha: 0.72),
              ),
            ),
            child: Stack(
              children: <Widget>[
                // Subtle top-right radial sculptural slab light.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.28, -0.58),
                          radius: 1.15,
                          colors: <Color>[
                            (isDark ? Colors.white : Colors.white)
                                .withValues(alpha: isDark ? 0.065 : 0.42),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Top inner recess cast shadow.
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
                          colors: isDark
                              ? <Color>[
                                  Colors.black.withValues(alpha: 0.78),
                                  Colors.transparent,
                                ]
                              : <Color>[
                                  const Color(0xFF282D24)
                                      .withValues(alpha: 0.14),
                                  Colors.transparent,
                                ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Bottom catch-light hairline.
                Positioned(
                  bottom: 0.5,
                  left: 4,
                  right: 4,
                  height: 1.2,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isDark
                              ? <Color>[
                                  Colors.transparent,
                                  palette.acrylicHighlight
                                      .withValues(alpha: 0.24),
                                  Colors.transparent,
                                ]
                              : <Color>[
                                  Colors.white.withValues(alpha: 0.30),
                                  Colors.white.withValues(alpha: 0.85),
                                  Colors.white.withValues(alpha: 0.30),
                                ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: widget.compact ? 6 : 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        height: 17,
                        child: Row(
                          children: <Widget>[
                            if (widget.feedbackMessage != null)
                              Expanded(
                                child: Text(
                                  widget.feedbackMessage!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.overspendRed,
                                  ),
                                ),
                              )
                            else if (widget.activeOperator != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(
                                    alpha: isDark ? 0.28 : 0.16,
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  widget.activeOperator == '+' ? '加' : '减',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.90)
                                        : accent,
                                  ),
                                ),
                              ),
                            if (widget.feedbackMessage == null)
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    widget.expressionLine ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary.withValues(
                                        alpha: isDark ? 0.88 : 0.80,
                                      ),
                                      fontFeatures: const <FontFeature>[
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Semantics(
                          label: widget.mainReadout,
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _SculpturalNumeralPainter(
                                repaint: _paintTick,
                                manifest: widget.manifest,
                                isNegative: widget.isNegative,
                                compact: widget.compact,
                                readPrev: () => _prevReadout,
                                readCur: () => _curReadout,
                                readElapsed: () =>
                                    math.max(0.0, _clockSec - _changeSec),
                                readIsResult: () => _isResultAnim,
                                readTilt: () {
                                  if (_dragging) {
                                    return Offset(_dragX, _dragY);
                                  }
                                  final double k =
                                      SculpturalCalcMotion.tiltSpringBack(
                                    _clockSec - _relSec,
                                  );
                                  return Offset(_relX * k, _relY * k);
                                },
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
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
    );
  }
}

class _GlyphSlot {
  const _GlyphSlot({
    required this.ch,
    required this.cx,
    required this.width,
    required this.sx,
    required this.sy,
  });

  final String ch;
  final double cx;
  final double width;
  final double sx;
  final double sy;
}

class _SculpturalItem {
  const _SculpturalItem({
    required this.ch,
    required this.cx,
    required this.y,
    required this.sx,
    required this.sy,
    required this.depth,
    required this.bright,
    required this.alpha,
  });

  final String ch;
  final double cx;
  final double y;
  final double sx;
  final double sy;
  final double depth;
  final double bright;
  final double alpha;
}

class _SculpturalNumeralPainter extends CustomPainter {
  _SculpturalNumeralPainter({
    required super.repaint,
    required this.manifest,
    required this.isNegative,
    required this.compact,
    required this.readPrev,
    required this.readCur,
    required this.readElapsed,
    required this.readIsResult,
    required this.readTilt,
  });

  final ThemeManifest manifest;
  final bool isNegative;
  final bool compact;
  final String Function() readPrev;
  final String Function() readCur;
  final double Function() readElapsed;
  final bool Function() readIsResult;
  final Offset Function() readTilt;

  // Lightweight glyph width cache keyed by (char, fontSize) so 60fps frames
  // never re-run Paragraph layout needlessly.
  static final Map<String, double> _glyphAdvanceCache = <String, double>{};

  static double _measureAdvance(String ch, double fontSize) {
    final String key = '$ch|${fontSize.round()}';
    return _glyphAdvanceCache.putIfAbsent(key, () {
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: ch,
          style: TextStyle(
            fontFamily: 'HarmonyOSSansSC',
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            height: 1.0,
            letterSpacing: -0.4,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return tp.width;
    });
  }

  List<_GlyphSlot> _layoutString(
    String text,
    double canvasW,
    double fontSize,
  ) {
    if (text.isEmpty) {
      return const <_GlyphSlot>[];
    }
    final List<double> widths = <double>[];
    double natural = 0.0;
    for (int i = 0; i < text.length; i++) {
      final double w = _measureAdvance(text[i], fontSize);
      widths.add(w);
      natural += w;
    }
    if (natural <= 0.0) {
      return const <_GlyphSlot>[];
    }
    final double maxAllowed = canvasW * 0.96;
    final double f = math.min(1.0, maxAllowed / natural);
    final double sx = f;
    final double sy = math.pow(f, 0.35).toDouble();
    final double totalW = natural * sx;
    // Right-aligned inside the calculator LCD slab.
    double x = canvasW - totalW;
    final List<_GlyphSlot> out = <_GlyphSlot>[];
    for (int i = 0; i < text.length; i++) {
      final double w = widths[i] * sx;
      out.add(
        _GlyphSlot(
          ch: text[i],
          cx: x + w * 0.5,
          width: widths[i],
          sx: sx,
          sy: sy,
        ),
      );
      x += w;
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;
    final String prev = readPrev();
    final String cur = readCur();
    final double e = readElapsed();
    final bool isResult = readIsResult();
    final Offset tilt = readTilt();

    final double fontSize = compact ? 33.0 : 38.0;
    final double baseY = size.height * 0.52;

    // Extrusion vector pointing down-left (`ang = 2.24` rad) + user tilt.
    final double maxExtrude = compact ? 5.2 : 6.4;
    double dvx = math.cos(SculpturalCalcMotion.extrusionAngleRad) * maxExtrude +
        tilt.dx * 0.22;
    double dvy = math.sin(SculpturalCalcMotion.extrusionAngleRad) * maxExtrude +
        tilt.dy * 0.22;
    double dl = math.sqrt(dvx * dvx + dvy * dvy);
    if (dl > maxExtrude * 1.9) {
      final double scale = (maxExtrude * 1.9) / dl;
      dvx *= scale;
      dvy *= scale;
      dl = maxExtrude * 1.9;
    }

    final List<_GlyphSlot> a = _layoutString(prev, size.width, fontSize);
    final List<_GlyphSlot> b = _layoutString(cur, size.width, fontSize);

    int shared = 0;
    if (a.isNotEmpty &&
        b.isNotEmpty &&
        (cur.startsWith(prev) || prev.startsWith(cur))) {
      shared = math.min(a.length, b.length);
    }

    final List<_SculpturalItem> items = <_SculpturalItem>[];

    // Leaving glyphs sink cleanly back into the recessed slab (`e < 0.24s`).
    if (e < SculpturalCalcMotion.leavingDurationSec) {
      final double k = SculpturalCalcMotion.smooth(0.0, 0.20, e);
      final double leavingAlpha =
          1.0 - SculpturalCalcMotion.smooth(0.06, 0.22, e);
      if (leavingAlpha > 0.01) {
        for (int i = shared; i < a.length; i++) {
          final _GlyphSlot slot = a[i];
          items.add(
            _SculpturalItem(
              ch: slot.ch,
              cx: slot.cx,
              y: baseY,
              sx: slot.sx * (1.0 - 0.05 * k),
              sy: slot.sy * (1.0 - 0.16 * k),
              depth: 1.0 - k,
              bright: 1.0 - 0.85 * k,
              alpha: leavingAlpha,
            ),
          );
        }
      }
    }

    // Shared-prefix digits glide smoothly (`w = 19, z = 0.62`); new digits
    // spring out of the slab with squash-stretch (`w = 21/17, z = 0.42/0.36`).
    final double spS = SculpturalCalcMotion.spring(
      e,
      SculpturalCalcMotion.sharedShiftW,
      SculpturalCalcMotion.sharedShiftZ,
    );
    final double re = SculpturalCalcMotion.clamp01(spS);

    for (int i = 0; i < b.length; i++) {
      if (i < shared) {
        final _GlyphSlot from = a[i];
        final _GlyphSlot to = b[i];
        items.add(
          _SculpturalItem(
            ch: to.ch,
            cx: ui.lerpDouble(from.cx, to.cx, spS)!,
            y: baseY,
            sx: ui.lerpDouble(from.sx, to.sx, re)!,
            sy: ui.lerpDouble(from.sy, to.sy, re)!,
            depth: 1.0,
            bright: 1.0,
            alpha: 1.0,
          ),
        );
      } else {
        final double stag = shared > 0
            ? 0.0
            : i *
                (isResult
                    ? SculpturalCalcMotion.enterResultStaggerSec
                    : SculpturalCalcMotion.enterDigitStaggerSec);
        final double le = e - stag - (shared > 0 ? 0.0 : 0.04);
        if (le <= 0.0) {
          continue;
        }
        final double sp = SculpturalCalcMotion.spring(
          le,
          isResult
              ? SculpturalCalcMotion.enterResultW
              : SculpturalCalcMotion.enterDigitW,
          isResult
              ? SculpturalCalcMotion.enterResultZ
              : SculpturalCalcMotion.enterDigitZ,
        );
        final _GlyphSlot slot = b[i];
        items.add(
          _SculpturalItem(
            ch: slot.ch,
            cx: slot.cx,
            y: baseY + (1.0 - sp) * fontSize * 0.06,
            sx: slot.sx * (1.0 + 0.16 * (1.0 - sp)),
            sy: slot.sy * (0.5 + 0.5 * sp),
            depth: math.max(0.0, sp),
            bright: SculpturalCalcMotion.smooth(0.07, 0.30, le),
            alpha: SculpturalCalcMotion.smooth(0.0, 0.07, le),
          ),
        );
      }
    }

    if (items.isEmpty) {
      return;
    }

    // Theme-adapted sculptural colors across all 6 themes.
    final Color baseFace = isNegative ? palette.overspendRed : palette.textPrimary;
    final Color faceTop = isDark
        ? Color.lerp(baseFace, Colors.white, isNegative ? 0.18 : 0.08)!
        : Color.lerp(baseFace, Colors.black, 0.06)!;
    final Color faceBottom = isDark
        ? Color.lerp(baseFace, palette.textSecondary, 0.28)!
        : Color.lerp(baseFace, palette.textSecondary, 0.22)!;
    final Color wallNear = isDark
        ? Color.lerp(palette.surfaceElevated, baseFace, 0.22)!
        : Color.lerp(palette.housingMetallic, baseFace, 0.34)!;
    final Color wallFar = isDark
        ? const Color(0xFF14161B)
        : Color.lerp(palette.housingMetallic, palette.background, 0.25)!;
    final Color castShadowColor = isDark
        ? Colors.black
        : (palette.isCrystal
            ? const Color(0xFF334294)
            : const Color(0xFF2B241D));

    for (final _SculpturalItem it in items) {
      if (it.alpha <= 0.01) {
        continue;
      }

      // Pass 1: Soft directional cast shadow along extrusion vector.
      if (it.depth > 0.05) {
        final double shadowAlpha = (isDark ? 0.34 : 0.14) * it.alpha;
        _paintGlyph(
          canvas,
          ch: it.ch,
          cx: it.cx + dvx * it.depth * 1.45,
          y: it.y + dvy * it.depth * 1.45,
          sx: it.sx,
          sy: it.sy,
          fontSize: fontSize,
          color: castShadowColor.withValues(alpha: shadowAlpha),
        );
      }

      // Pass 2: Layered 3D extruded sculptural walls (4-6 lightweight steps).
      final double len = dl * it.depth;
      final int steps = len > 0.8 ? (len / 1.35).floor().clamp(1, 5) : 0;
      for (int s = steps; s >= 1; s--) {
        final double f = s / steps;
        final Color wallColor = Color.lerp(
          wallNear,
          wallFar,
          math.pow(f, 0.8).toDouble(),
        )!;
        final double wallAlpha =
            (0.45 + 0.55 * it.bright) * it.alpha * (isDark ? 0.92 : 0.72);
        _paintGlyph(
          canvas,
          ch: it.ch,
          cx: it.cx + dvx * it.depth * f,
          y: it.y + dvy * it.depth * f,
          sx: it.sx,
          sy: it.sy,
          fontSize: fontSize,
          color: wallColor.withValues(alpha: wallAlpha.clamp(0.0, 1.0)),
        );
      }

      // Pass 3: Lit top sculptural numeral face.
      final Color faceColor = Color.lerp(faceBottom, faceTop, it.bright)!;
      _paintGlyph(
        canvas,
        ch: it.ch,
        cx: it.cx,
        y: it.y,
        sx: it.sx,
        sy: it.sy,
        fontSize: fontSize,
        color: faceColor.withValues(alpha: it.alpha),
      );
    }
  }

  void _paintGlyph(
    Canvas canvas, {
    required String ch,
    required double cx,
    required double y,
    required double sx,
    required double sy,
    required double fontSize,
    required Color color,
  }) {
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: ch,
        style: TextStyle(
          fontFamily: 'HarmonyOSSansSC',
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1.0,
          letterSpacing: -0.4,
          color: color,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(cx, y);
    canvas.scale(sx, sy);
    tp.paint(canvas, Offset(-tp.width * 0.5, -tp.height * 0.5));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SculpturalNumeralPainter oldDelegate) {
    return oldDelegate.manifest != manifest ||
        oldDelegate.isNegative != isNegative ||
        oldDelegate.compact != compact;
  }
}
