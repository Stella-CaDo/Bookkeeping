import 'dart:math' as math;

import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:material_ui/material_ui.dart';

/// Hardware silkscreen wordmark rendered at the top-left of the Machine stage:
/// tracked geometric `CAPSULE` + subtle accent hardware LED pip + refined `账本`.
class CapsuleBrandWordmark extends StatelessWidget {
  const CapsuleBrandWordmark({
    super.key,
    required this.manifest,
    this.compact = false,
  });

  final ThemeManifest manifest;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = manifest.palette;
    final bool isDark = manifest.isDark;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: compact ? 6.0 : 6.8,
          height: compact ? 6.0 : 6.8,
          margin: EdgeInsets.only(right: compact ? 6.0 : 7.0),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-0.3, -0.35),
              colors: <Color>[
                Color.lerp(palette.accentBlue, Colors.white, 0.55)!,
                palette.accentBlue,
              ],
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: palette.accentBlue.withValues(
                  alpha: isDark ? 0.65 : 0.42,
                ),
                blurRadius: 6,
              ),
            ],
          ),
        ),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: 'CAPSULE ',
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    fontSize: compact ? 15.2 : 17.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: compact ? 0.75 : 1.1,
                    height: 1.0,
                    color: palette.textPrimary,
                  ),
                ),
                TextSpan(
                  text: '账本',
                  style: TextStyle(
                    fontSize: compact ? 13.5 : 14.8,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    height: 1.05,
                    color: palette.textSecondary.withValues(
                      alpha: isDark ? 0.92 : 0.88,
                    ),
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Bespoke navigation icon identifiers matching the 4 primary tabs.
enum CapsuleNavIconKind {
  machine,
  ledger,
  stats,
  settings,
}

/// Custom rounded hardware-aesthetic vector navigation icon with smooth
/// coverage-driven duotone fill for [GooeyBottomNavBar].
class CapsuleNavIcon extends StatelessWidget {
  const CapsuleNavIcon({
    super.key,
    required this.kind,
    required this.color,
    required this.size,
    required this.coverage,
  });

  final CapsuleNavIconKind kind;
  final Color color;
  final double size;
  final double coverage;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CapsuleNavIconPainter(
          kind: kind,
          color: color,
          coverage: coverage.clamp(0.0, 1.0),
        ),
      ),
    );
  }
}

class _CapsuleNavIconPainter extends CustomPainter {
  const _CapsuleNavIconPainter({
    required this.kind,
    required this.color,
    required this.coverage,
  });

  final CapsuleNavIconKind kind;
  final Color color;
  final double coverage;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double sw = (w * 0.088).clamp(1.45, 2.0);
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final Paint softFill = Paint()
      ..color = color.withValues(alpha: 0.22 * coverage)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final Paint solidFill = Paint()
      ..color = color.withValues(alpha: 0.35 + 0.65 * coverage)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (kind) {
      case CapsuleNavIconKind.machine:
        // Iconic 3-tube mini capsule dispenser silhouette
        final RRect frame = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.13, h * 0.12, w * 0.74, h * 0.76),
          Radius.circular(w * 0.18),
        );
        if (coverage > 0.05) {
          canvas.drawRRect(frame, softFill);
        }
        canvas.drawRRect(frame, stroke);
        // Bottom knob deck horizontal divider
        final double deckY = h * 0.66;
        canvas.drawLine(
          Offset(w * 0.14, deckY),
          Offset(w * 0.86, deckY),
          stroke..strokeWidth = sw * 0.85,
        );
        // Two inner tube separators
        canvas.drawLine(
          Offset(w * 0.38, h * 0.14),
          Offset(w * 0.38, deckY),
          stroke..strokeWidth = sw * 0.72,
        );
        canvas.drawLine(
          Offset(w * 0.62, h * 0.14),
          Offset(w * 0.62, deckY),
          stroke..strokeWidth = sw * 0.72,
        );
        // Mini capsules stacked at varied heights in the 3 tubes
        final List<(double x, double topY)> cols = <(double, double)>[
          (w * 0.255, h * 0.42),
          (w * 0.50, h * 0.28),
          (w * 0.745, h * 0.48),
        ];
        for (final (double cx, double topY) in cols) {
          final RRect bar = RRect.fromRectAndRadius(
            Rect.fromLTRB(cx - w * 0.065, topY, cx + w * 0.065, deckY - h * 0.07),
            Radius.circular(w * 0.065),
          );
          canvas.drawRRect(bar, solidFill);
        }
        // Three mini rotary knob dots on the lower deck
        for (final double cx in <double>[w * 0.26, w * 0.50, w * 0.74]) {
          canvas.drawCircle(Offset(cx, h * 0.77), w * 0.048, solidFill);
        }
        break;

      case CapsuleNavIconKind.ledger:
        // Rounded thermal receipt with capsule marker & clean item lines
        final Path body = Path()
          ..moveTo(w * 0.20, h * 0.20)
          ..quadraticBezierTo(w * 0.20, h * 0.12, w * 0.28, h * 0.12)
          ..lineTo(w * 0.72, h * 0.12)
          ..quadraticBezierTo(w * 0.80, h * 0.12, w * 0.80, h * 0.20)
          ..lineTo(w * 0.80, h * 0.85)
          ..lineTo(w * 0.68, h * 0.78)
          ..lineTo(w * 0.56, h * 0.86)
          ..lineTo(w * 0.44, h * 0.78)
          ..lineTo(w * 0.32, h * 0.86)
          ..lineTo(w * 0.20, h * 0.78)
          ..close();
        if (coverage > 0.05) {
          canvas.drawPath(body, softFill);
        }
        canvas.drawPath(body, stroke);
        // Receipt horizontal entries
        canvas.drawLine(
          Offset(w * 0.34, h * 0.34),
          Offset(w * 0.66, h * 0.34),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.34, h * 0.50),
          Offset(w * 0.62, h * 0.50),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.34, h * 0.65),
          Offset(w * 0.52, h * 0.65),
          stroke,
        );
        break;

      case CapsuleNavIconKind.stats:
        // Segmented donut gauge matching the 3D capsule donut chart
        final Offset c = Offset(w * 0.50, h * 0.50);
        final double outerR = w * 0.36;
        final double innerR = w * 0.15;
        if (coverage > 0.05) {
          canvas.drawArc(
            Rect.fromCircle(center: c, radius: outerR),
            -math.pi * 0.5,
            math.pi * 0.62,
            true,
            Paint()
              ..color = color.withValues(alpha: 0.36 * coverage)
              ..style = PaintingStyle.fill,
          );
          canvas.drawCircle(
            c,
            outerR,
            Paint()
              ..color = color.withValues(alpha: 0.14 * coverage)
              ..style = PaintingStyle.fill,
          );
        }
        canvas.drawCircle(c, outerR, stroke);
        canvas.drawCircle(c, innerR, stroke..strokeWidth = sw * 0.85);
        // Clean radial dividers on the ring
        for (final double rad in <double>[
          -math.pi * 0.5,
          math.pi * 0.12,
          math.pi * 0.85,
        ]) {
          canvas.drawLine(
            Offset(c.dx + math.cos(rad) * innerR, c.dy + math.sin(rad) * innerR),
            Offset(c.dx + math.cos(rad) * outerR, c.dy + math.sin(rad) * outerR),
            stroke..strokeWidth = sw * 0.85,
          );
        }
        break;

      case CapsuleNavIconKind.settings:
        // Precision rotary hardware dial with knurled crown ticks & pointer
        final Offset c = Offset(w * 0.50, h * 0.50);
        final double dialR = w * 0.27;
        final double tickInner = w * 0.34;
        final double tickOuter = w * 0.42;
        if (coverage > 0.05) {
          canvas.drawCircle(c, dialR, softFill);
        }
        canvas.drawCircle(c, dialR, stroke);
        // Index pointer line at ~1:30
        const double ptrAngle = -math.pi * 0.28;
        canvas.drawLine(
          c,
          Offset(
            c.dx + math.cos(ptrAngle) * (dialR - sw * 0.6),
            c.dy + math.sin(ptrAngle) * (dialR - sw * 0.6),
          ),
          stroke,
        );
        canvas.drawCircle(c, w * 0.052, solidFill);
        // 6 machined perimeter ticks matching our 6-detent rotary knobs
        for (int i = 0; i < 6; i++) {
          final double a = -math.pi * 0.5 + i * (math.pi / 3.0);
          canvas.drawLine(
            Offset(c.dx + math.cos(a) * tickInner, c.dy + math.sin(a) * tickInner),
            Offset(c.dx + math.cos(a) * tickOuter, c.dy + math.sin(a) * tickOuter),
            stroke..strokeWidth = sw * 0.92,
          );
        }
        break;
    }
  }

  @override
  bool shouldRepaint(_CapsuleNavIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      (oldDelegate.coverage - coverage).abs() > 0.01;
}

/// Chunky, friendly, custom-crafted vector category glyphs rendered inside
/// [CategoryBadge], replacing generic thin Material system icons.
class CategoryGlyphIcon extends StatelessWidget {
  const CategoryGlyphIcon({
    super.key,
    required this.iconKey,
    required this.size,
    required this.color,
    this.shadowColor,
  });

  final String iconKey;
  final double size;
  final Color color;
  final Color? shadowColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CategoryGlyphPainter(
          iconKey: iconKey,
          color: color,
          shadowColor: shadowColor,
        ),
      ),
    );
  }
}

class _CategoryGlyphPainter extends CustomPainter {
  const _CategoryGlyphPainter({
    required this.iconKey,
    required this.color,
    this.shadowColor,
  });

  final String iconKey;
  final Color color;
  final Color? shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (shadowColor != null) {
      canvas.save();
      canvas.translate(0, size.height * 0.045);
      _drawGlyph(canvas, size, shadowColor!);
      canvas.restore();
    }
    _drawGlyph(canvas, size, color);
  }

  void _drawGlyph(Canvas canvas, Size size, Color ink) {
    final double w = size.width;
    final double h = size.height;
    final Paint fill = Paint()
      ..color = ink
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final Paint stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.105).clamp(1.2, 2.3)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    switch (iconKey) {
      case 'food':
        // Cozy rice bowl + pair of chopsticks
        final Path bowl = Path()
          ..moveTo(w * 0.14, h * 0.48)
          ..lineTo(w * 0.86, h * 0.48)
          ..cubicTo(w * 0.86, h * 0.78, w * 0.68, h * 0.86, w * 0.50, h * 0.86)
          ..cubicTo(w * 0.32, h * 0.86, w * 0.14, h * 0.78, w * 0.14, h * 0.48)
          ..close();
        canvas.drawPath(bowl, fill);
        // Bowl base foot
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.34, h * 0.83, w * 0.32, h * 0.08),
            Radius.circular(w * 0.04),
          ),
          fill,
        );
        // Chopsticks resting across top-right
        canvas.drawLine(
          Offset(w * 0.36, h * 0.39),
          Offset(w * 0.84, h * 0.16),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.48, h * 0.41),
          Offset(w * 0.88, h * 0.28),
          stroke,
        );
        break;

      case 'fruit':
        // Plump cute apple with stem & tilted leaf
        final Path apple = Path()
          ..moveTo(w * 0.50, h * 0.36)
          ..cubicTo(w * 0.34, h * 0.26, w * 0.16, h * 0.38, w * 0.19, h * 0.60)
          ..cubicTo(w * 0.22, h * 0.80, w * 0.36, h * 0.90, w * 0.50, h * 0.84)
          ..cubicTo(w * 0.64, h * 0.90, w * 0.78, h * 0.80, w * 0.81, h * 0.60)
          ..cubicTo(w * 0.84, h * 0.38, w * 0.66, h * 0.26, w * 0.50, h * 0.36)
          ..close();
        canvas.drawPath(apple, fill);
        // Stem
        canvas.drawLine(
          Offset(w * 0.50, h * 0.34),
          Offset(w * 0.53, h * 0.16),
          stroke..strokeWidth = (w * 0.095).clamp(1.1, 2.0),
        );
        // Cute tilted leaf
        final Path leaf = Path()
          ..moveTo(w * 0.54, h * 0.22)
          ..quadraticBezierTo(w * 0.72, h * 0.10, w * 0.78, h * 0.24)
          ..quadraticBezierTo(w * 0.64, h * 0.32, w * 0.54, h * 0.22)
          ..close();
        canvas.drawPath(leaf, fill);
        break;

      case 'clothes':
        // Cozy rounded tee/sweatshirt silhouette
        final Path shirt = Path()
          ..moveTo(w * 0.36, h * 0.18)
          ..quadraticBezierTo(w * 0.50, h * 0.29, w * 0.64, h * 0.18)
          ..lineTo(w * 0.88, h * 0.32)
          ..lineTo(w * 0.78, h * 0.52)
          ..lineTo(w * 0.69, h * 0.46)
          ..lineTo(w * 0.69, h * 0.84)
          ..quadraticBezierTo(w * 0.69, h * 0.88, w * 0.64, h * 0.88)
          ..lineTo(w * 0.36, h * 0.88)
          ..quadraticBezierTo(w * 0.31, h * 0.88, w * 0.31, h * 0.84)
          ..lineTo(w * 0.31, h * 0.46)
          ..lineTo(w * 0.22, h * 0.52)
          ..lineTo(w * 0.12, h * 0.32)
          ..close();
        canvas.drawPath(shirt, fill);
        break;

      case 'daily':
        // Rounded shopping tote bag with curved handle
        final RRect bag = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.19, h * 0.34, w * 0.62, h * 0.54),
          Radius.circular(w * 0.12),
        );
        canvas.drawRRect(bag, fill);
        final Path handle = Path()
          ..moveTo(w * 0.35, h * 0.36)
          ..cubicTo(w * 0.35, h * 0.12, w * 0.65, h * 0.12, w * 0.65, h * 0.36);
        canvas.drawPath(handle, stroke);
        break;

      case 'snack':
        // Cute boba milk-tea cup with dome lid & angled straw
        final Path cup = Path()
          ..moveTo(w * 0.26, h * 0.36)
          ..lineTo(w * 0.74, h * 0.36)
          ..lineTo(w * 0.67, h * 0.84)
          ..quadraticBezierTo(w * 0.66, h * 0.88, w * 0.61, h * 0.88)
          ..lineTo(w * 0.39, h * 0.88)
          ..quadraticBezierTo(w * 0.34, h * 0.88, w * 0.33, h * 0.84)
          ..close();
        canvas.drawPath(cup, fill);
        // Lid rim
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.21, h * 0.28, w * 0.58, h * 0.10),
            Radius.circular(w * 0.05),
          ),
          fill,
        );
        // Angled boba straw
        canvas.drawLine(
          Offset(w * 0.52, h * 0.30),
          Offset(w * 0.64, h * 0.11),
          stroke..strokeWidth = (w * 0.115).clamp(1.4, 2.5),
        );
        break;

      case 'transport':
        // Sleek rounded metro train front
        final RRect train = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.22, h * 0.16, w * 0.56, h * 0.60),
          Radius.circular(w * 0.15),
        );
        canvas.drawRRect(train, stroke);
        canvas.drawLine(
          Offset(w * 0.24, h * 0.48),
          Offset(w * 0.76, h * 0.48),
          stroke,
        );
        canvas.drawCircle(Offset(w * 0.36, h * 0.62), w * 0.055, fill);
        canvas.drawCircle(Offset(w * 0.64, h * 0.62), w * 0.055, fill);
        canvas.drawLine(
          Offset(w * 0.34, h * 0.78),
          Offset(w * 0.24, h * 0.90),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.66, h * 0.78),
          Offset(w * 0.76, h * 0.90),
          stroke,
        );
        break;

      case 'home':
        // Cozy rounded house silhouette
        final Path house = Path()
          ..moveTo(w * 0.50, h * 0.16)
          ..lineTo(w * 0.86, h * 0.48)
          ..lineTo(w * 0.76, h * 0.48)
          ..lineTo(w * 0.76, h * 0.84)
          ..quadraticBezierTo(w * 0.76, h * 0.88, w * 0.71, h * 0.88)
          ..lineTo(w * 0.29, h * 0.88)
          ..quadraticBezierTo(w * 0.24, h * 0.88, w * 0.24, h * 0.84)
          ..lineTo(w * 0.24, h * 0.48)
          ..lineTo(w * 0.14, h * 0.48)
          ..close();
        canvas.drawPath(house, fill);
        break;

      case 'medical':
        // Chunky rounded first-aid cross
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.50, h * 0.50),
              width: w * 0.28,
              height: h * 0.72,
            ),
            Radius.circular(w * 0.10),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.50, h * 0.50),
              width: w * 0.72,
              height: h * 0.28,
            ),
            Radius.circular(w * 0.10),
          ),
          fill,
        );
        break;

      case 'play':
        // Rounded gamepad controller
        final RRect pad = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.14, h * 0.28, w * 0.72, h * 0.46),
          Radius.circular(h * 0.23),
        );
        canvas.drawRRect(pad, stroke);
        canvas.drawLine(
          Offset(w * 0.30, h * 0.51),
          Offset(w * 0.44, h * 0.51),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.37, h * 0.44),
          Offset(w * 0.37, h * 0.58),
          stroke,
        );
        canvas.drawCircle(Offset(w * 0.62, h * 0.46), w * 0.05, fill);
        canvas.drawCircle(Offset(w * 0.70, h * 0.55), w * 0.05, fill);
        break;

      case 'study':
        // Clean open book
        final Path leftPage = Path()
          ..moveTo(w * 0.50, h * 0.28)
          ..quadraticBezierTo(w * 0.34, h * 0.20, w * 0.15, h * 0.24)
          ..lineTo(w * 0.15, h * 0.76)
          ..quadraticBezierTo(w * 0.34, h * 0.72, w * 0.50, h * 0.80);
        final Path rightPage = Path()
          ..moveTo(w * 0.50, h * 0.28)
          ..quadraticBezierTo(w * 0.66, h * 0.20, w * 0.85, h * 0.24)
          ..lineTo(w * 0.85, h * 0.76)
          ..quadraticBezierTo(w * 0.66, h * 0.72, w * 0.50, h * 0.80);
        canvas.drawPath(leftPage, stroke);
        canvas.drawPath(rightPage, stroke);
        canvas.drawLine(
          Offset(w * 0.50, h * 0.28),
          Offset(w * 0.50, h * 0.80),
          stroke,
        );
        break;

      case 'gift':
        // Cute wrapped gift box with bow
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.20, h * 0.38, w * 0.60, h * 0.48),
            Radius.circular(w * 0.09),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.38),
          Offset(w * 0.50, h * 0.86),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.20, h * 0.56),
          Offset(w * 0.80, h * 0.56),
          stroke,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * 0.39, h * 0.27),
            width: w * 0.22,
            height: h * 0.16,
          ),
          stroke,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * 0.61, h * 0.27),
            width: w * 0.22,
            height: h * 0.16,
          ),
          stroke,
        );
        break;

      case 'other':
      default:
        // Friendly 4-point sparkle star + tiny accent star
        final Path star = Path()
          ..moveTo(w * 0.46, h * 0.14)
          ..quadraticBezierTo(w * 0.48, h * 0.46, w * 0.80, h * 0.50)
          ..quadraticBezierTo(w * 0.48, h * 0.54, w * 0.46, h * 0.86)
          ..quadraticBezierTo(w * 0.44, h * 0.54, w * 0.12, h * 0.50)
          ..quadraticBezierTo(w * 0.44, h * 0.46, w * 0.46, h * 0.14)
          ..close();
        canvas.drawPath(star, fill);
        canvas.drawCircle(Offset(w * 0.78, h * 0.24), w * 0.085, fill);
        break;
    }
  }

  @override
  bool shouldRepaint(_CategoryGlyphPainter oldDelegate) =>
      oldDelegate.iconKey != iconKey ||
      oldDelegate.color != color ||
      oldDelegate.shadowColor != shadowColor;
}
