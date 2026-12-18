import 'dart:math' as math;

import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/shared/widgets/capsule_custom_icons.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:material_ui/material_ui.dart';

/// Ordered list of semantic icon keys available in category icon pickers.
const List<String> kSelectableCategoryIconKeys = <String>[
  'food',
  'fruit',
  'clothes',
  'daily',
  'snack',
  'other',
  'transport',
  'home',
  'medical',
  'play',
  'study',
  'gift',
];

/// Resolves a semantic category [iconKey] to a crisp rounded Material [IconData].
IconData iconForCategoryKey(String iconKey) {
  return switch (iconKey) {
    'food' => Icons.restaurant_rounded,
    'fruit' => Icons.eco_rounded,
    'clothes' => Icons.checkroom_rounded,
    'daily' => Icons.shopping_bag_rounded,
    'snack' => Icons.local_cafe_rounded,
    'other' => Icons.widgets_rounded,
    'transport' => Icons.directions_subway_rounded,
    'home' => Icons.home_rounded,
    'medical' => Icons.medical_services_rounded,
    'play' => Icons.sports_esports_rounded,
    'study' => Icons.menu_book_rounded,
    'gift' => Icons.card_giftcard_rounded,
    _ => Icons.category_rounded,
  };
}

/// Translucent jelly-industrial category icon badge tinted by [colorKey].
///
/// Renders a luminous poured-resin translucent jelly squircle or circular badge
/// harmonizing with the home stage's soft gummy capsules: subsurface radial
/// depth gradient, center-bottom caustic glow, delicate frosted resin perimeter
/// rim, curved top-left softbox specular highlight arc, colored caustic drop
/// shadow, and a high-contrast centered category glyph calibrated for both
/// Creamy Ceramic Light and Graphite Precision Dark [ThemeManifest] packs.
class CategoryBadge extends StatelessWidget {
  /// Creates a [CategoryBadge] from explicit [colorKey] and [iconKey].
  const CategoryBadge({
    required this.manifest,
    required this.colorKey,
    required this.iconKey,
    super.key,
    this.size = 34.0,
    this.isCircular = false,
    this.highlighted = false,
  });

  /// Convenience constructor binding directly to a [BudgetCategory].
  CategoryBadge.fromCategory({
    required this.manifest,
    required BudgetCategory category,
    super.key,
    this.size = 34.0,
    this.isCircular = false,
    this.highlighted = false,
  })  : colorKey = category.colorKey,
        iconKey = category.iconKey;

  /// Active theme pack manifest governing palette colors and brightness.
  final ThemeManifest manifest;

  /// Semantic capsule color token used to tint the translucent jelly shell.
  final CapsuleColorKey colorKey;

  /// Semantic category icon key resolved via [iconForCategoryKey].
  final String iconKey;

  /// Outer badge width and height in logical pixels (defaults to `34.0`).
  final double size;

  /// Whether to render as a full circle (`true`) instead of a soft squircle (`false`).
  final bool isCircular;

  /// Whether to emphasize the badge border and ambient tint (e.g. selected state).
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final bool isDark = manifest.isDark;
    final Color tint = manifest.palette.capsuleColorFor(colorKey);
    final _JellyBadgePalette jelly = _JellyBadgePalette.from(
      baseColor: tint,
      isDark: isDark,
    );
    final double cornerRadius = isCircular ? size / 2.0 : size * 0.31;
    final BorderRadius borderRadius = BorderRadius.circular(cornerRadius);

    final double causticBlur = (highlighted ? size * 0.30 : size * 0.21)
        .clamp(4.5, 13.0);
    final double causticOffsetY = (size * 0.08).clamp(1.8, 3.8);
    final double aoBlur = (size * 0.09).clamp(1.8, 3.8);

    final Color iconColor = isDark
        ? Color.lerp(const Color(0xFFFFFEFA), jelly.coreGlowTint, 0.20)!
        : Color.lerp(jelly.deepInkTint, const Color(0xFF151922), 0.34)!;

    final Color glyphShadowColor = isDark
        ? Color.lerp(jelly.deepTint, Colors.black, 0.56)!
            .withValues(alpha: 0.65)
        : (manifest.isCrystal
            ? Colors.white.withValues(alpha: 0.62)
            : const Color(0xFFFFFDF9).withValues(alpha: 0.44));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: <BoxShadow>[
          // Soft colored caustic transmission glow cast beneath the jelly.
          BoxShadow(
            color: jelly.causticShadowTint.withValues(
              alpha: highlighted
                  ? (isDark ? 0.38 : 0.36)
                  : (isDark ? 0.24 : 0.24),
            ),
            blurRadius: causticBlur,
            offset: Offset(0, causticOffsetY),
          ),
          // Tight ambient-occlusion contact shadow directly under the rim.
          BoxShadow(
            color: Color.lerp(
              jelly.deepTint,
              Colors.black,
              isDark ? 0.74 : 0.50,
            )!
                .withValues(alpha: isDark ? 0.42 : 0.14),
            blurRadius: aoBlur,
            offset: const Offset(0, 1.15),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _TranslucentJellyBadgePainter(
          palette: jelly,
          isDark: isDark,
          isCircular: isCircular,
          highlighted: highlighted,
        ),
        child: Center(
          child: CategoryGlyphIcon(
            iconKey: iconKey,
            size: size * 0.56,
            color: iconColor,
            shadowColor: glyphShadowColor,
          ),
        ),
      ),
    );
  }
}

class _JellyBadgePalette {
  const _JellyBadgePalette({
    required this.baseColor,
    required this.deepTint,
    required this.deepInkTint,
    required this.lightTint,
    required this.coreGlowTint,
    required this.velvetEdgeTint,
    required this.causticShadowTint,
  });

  factory _JellyBadgePalette.from({
    required Color baseColor,
    required bool isDark,
  }) {
    final HSLColor baseHsl = HSLColor.fromColor(baseColor);
    final Color deepTint = baseHsl
        .withSaturation((baseHsl.saturation + 0.14).clamp(0.0, 1.0))
        .withLightness(
          (baseHsl.lightness - (isDark ? 0.22 : 0.20)).clamp(0.08, 0.90),
        )
        .toColor();
    final Color deepInkTint = baseHsl
        .withSaturation((baseHsl.saturation + 0.16).clamp(0.35, 0.78))
        .withLightness(0.18)
        .toColor();
    final Color lightTint = Color.lerp(
      baseColor,
      const Color(0xFFFFFDF9),
      isDark ? 0.28 : 0.44,
    )!;
    final Color coreGlowTint = Color.lerp(
      baseHsl
          .withSaturation((baseHsl.saturation + 0.08).clamp(0.0, 1.0))
          .withLightness((baseHsl.lightness + 0.18).clamp(0.0, 0.96))
          .toColor(),
      const Color(0xFFFFFCF2),
      isDark ? 0.46 : 0.62,
    )!;
    final Color velvetEdgeTint = Color.lerp(
      baseColor,
      Colors.white,
      isDark ? 0.36 : 0.58,
    )!;
    final Color causticShadowTint = Color.lerp(
      baseColor,
      deepTint,
      isDark ? 0.30 : 0.22,
    )!;

    return _JellyBadgePalette(
      baseColor: baseColor,
      deepTint: deepTint,
      deepInkTint: deepInkTint,
      lightTint: lightTint,
      coreGlowTint: coreGlowTint,
      velvetEdgeTint: velvetEdgeTint,
      causticShadowTint: causticShadowTint,
    );
  }

  final Color baseColor;
  final Color deepTint;
  final Color deepInkTint;
  final Color lightTint;
  final Color coreGlowTint;
  final Color velvetEdgeTint;
  final Color causticShadowTint;
}

class _TranslucentJellyBadgePainter extends CustomPainter {
  const _TranslucentJellyBadgePainter({
    required this.palette,
    required this.isDark,
    required this.isCircular,
    required this.highlighted,
  });

  final _JellyBadgePalette palette;
  final bool isDark;
  final bool isCircular;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final double minSide = math.min(size.width, size.height);
    final Rect bounds = Offset.zero & size;
    final double cornerRadius = isCircular ? minSide / 2.0 : minSide * 0.31;
    final RRect outerRRect = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(cornerRadius),
    );

    canvas.save();
    canvas.clipRRect(outerRRect);

    // 1. Translucent gummy volume base with radial subsurface depth gradient.
    final Paint bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.24, -0.28),
        radius: 1.15,
        stops: const <double>[0.0, 0.46, 0.80, 0.95, 1.0],
        colors: <Color>[
          palette.lightTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.62 : 0.68)
                : (isDark ? 0.46 : 0.54),
          ),
          palette.baseColor.withValues(
            alpha: highlighted
                ? (isDark ? 0.68 : 0.74)
                : (isDark ? 0.52 : 0.62),
          ),
          palette.deepTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.80 : 0.80)
                : (isDark ? 0.64 : 0.68),
          ),
          Color.lerp(palette.deepTint, palette.baseColor, 0.28)!.withValues(
            alpha: highlighted
                ? (isDark ? 0.72 : 0.70)
                : (isDark ? 0.56 : 0.58),
          ),
          palette.velvetEdgeTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.56 : 0.62)
                : (isDark ? 0.40 : 0.46),
          ),
        ],
      ).createShader(bounds);
    canvas.drawRRect(outerRRect, bodyPaint);

    // 2. Soft diagonal subsurface transmission wash for poured-resin depth.
    final Paint depthWashPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.55, 1.0],
        colors: <Color>[
          palette.lightTint.withValues(alpha: isDark ? 0.14 : 0.22),
          Colors.transparent,
          palette.deepTint.withValues(alpha: isDark ? 0.26 : 0.20),
        ],
      ).createShader(bounds);
    canvas.drawRRect(outerRRect, depthWashPaint);

    // 3. Center-bottom luminous subsurface caustic glow (opposite top-left key).
    final Paint sssCausticPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.14, 0.38),
        radius: 0.78,
        stops: const <double>[0.0, 0.48, 1.0],
        colors: <Color>[
          palette.coreGlowTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.68 : 0.78)
                : (isDark ? 0.54 : 0.66),
          ),
          palette.lightTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.28 : 0.34)
                : (isDark ? 0.20 : 0.26),
          ),
          Colors.transparent,
        ],
      ).createShader(bounds);
    canvas.drawRRect(outerRRect, sssCausticPaint);

    // 4. Subtle inner resin meniscus depth along lower-right wall.
    final double meniscusInset = (minSide * 0.048).clamp(1.0, 2.4);
    final Paint innerMeniscusPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (minSide * 0.075).clamp(1.4, 3.0)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        (minSide * 0.042).clamp(0.8, 1.7),
      )
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.48, 1.0],
        colors: <Color>[
          Colors.transparent,
          Colors.transparent,
          palette.deepTint.withValues(alpha: isDark ? 0.48 : 0.32),
        ],
      ).createShader(bounds);
    canvas.drawRRect(outerRRect.deflate(meniscusInset), innerMeniscusPaint);

    // 5. Curved top-left softbox specular highlight arc.
    _paintTopLeftSpecularArc(canvas, size, minSide, cornerRadius);

    // 6. Opposite-side luminous bottom-right caustic bounce accent.
    canvas.save();
    canvas.translate(size.width * 0.63, size.height * 0.81);
    canvas.rotate(-0.42);
    final Paint bouncePaint = Paint()
      ..color = palette.coreGlowTint.withValues(
        alpha: highlighted ? (isDark ? 0.48 : 0.56) : (isDark ? 0.36 : 0.44),
      )
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        (minSide * 0.055).clamp(1.0, 2.2),
      );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: minSide * 0.44,
        height: minSide * 0.14,
      ),
      bouncePaint,
    );
    canvas.restore();

    canvas.restore();

    // 7. Delicate frosted resin perimeter rim with directional catch-light.
    final double rimWidth = highlighted ? 1.35 : 1.0;
    final RRect rimRRect = outerRRect.deflate(rimWidth * 0.5);
    final Paint rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = rimWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const <double>[0.0, 0.38, 0.76, 1.0],
        colors: <Color>[
          palette.velvetEdgeTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.88 : 0.94)
                : (isDark ? 0.64 : 0.84),
          ),
          palette.lightTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.48 : 0.56)
                : (isDark ? 0.30 : 0.40),
          ),
          palette.deepTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.66 : 0.58)
                : (isDark ? 0.46 : 0.40),
          ),
          palette.coreGlowTint.withValues(
            alpha: highlighted
                ? (isDark ? 0.58 : 0.66)
                : (isDark ? 0.38 : 0.48),
          ),
        ],
      ).createShader(bounds);
    canvas.drawRRect(rimRRect, rimPaint);
  }

  void _paintTopLeftSpecularArc(
    Canvas canvas,
    Size size,
    double minSide,
    double cornerRadius,
  ) {
    if (isCircular) {
      final double radius = minSide / 2.0;

      // Soft diffused gummy sheen crescent along the top-left dome.
      canvas.save();
      canvas.translate(size.width / 2.0, size.height / 2.0);
      canvas.rotate(-0.62);
      final Paint softboxOval = Paint()
        ..color = const Color(0xFFFFFEFA).withValues(
          alpha: isDark ? 0.44 : 0.64,
        )
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          (minSide * 0.052).clamp(1.0, 2.0),
        );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, -radius * 0.52),
          width: radius * 0.88,
          height: radius * 0.30,
        ),
        softboxOval,
      );
      canvas.restore();

      // Delicate curved specular arc hugging the upper-left curve.
      final double arcInset = (minSide * 0.11).clamp(2.2, 4.4);
      final Rect arcRect = Rect.fromCircle(
        center: Offset(size.width / 2.0, size.height / 2.0),
        radius: math.max(1.0, radius - arcInset),
      );
      final Paint arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (minSide * 0.048).clamp(0.95, 1.85)
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.topRight,
          stops: const <double>[0.0, 0.36, 1.0],
          colors: <Color>[
            const Color(0xFFFFFEFA).withValues(alpha: isDark ? 0.24 : 0.38),
            const Color(0xFFFFFFFF).withValues(alpha: isDark ? 0.58 : 0.84),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(arcRect);
      canvas.drawArc(
        arcRect,
        -math.pi * 0.88,
        math.pi * 0.44,
        false,
        arcPaint,
      );
      return;
    }

    // Squircle curved top-left softbox specular arc hugging the shoulder.
    final double inset = (minSide * 0.105).clamp(2.1, 4.5);
    final double leftStartY =
        math.min(size.height * 0.46, cornerRadius * 1.18 + inset * 0.4);
    final double topEndX = size.width * 0.64;

    final Path arcPath = Path()
      ..moveTo(inset, leftStartY)
      ..quadraticBezierTo(
        inset,
        inset,
        math.min(size.width * 0.44, cornerRadius * 1.08 + inset * 0.35),
        inset,
      )
      ..quadraticBezierTo(
        size.width * 0.52,
        inset,
        topEndX,
        inset + minSide * 0.015,
      );

    final Rect arcBounds = Rect.fromLTWH(
      0,
      0,
      size.width * 0.72,
      size.height * 0.52,
    );

    // 5A. Diffused studio softbox bloom along the curved shoulder.
    final Paint softboxBloom = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (minSide * 0.11).clamp(2.0, 4.2)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        (minSide * 0.056).clamp(1.0, 2.2),
      )
      ..shader = LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        stops: const <double>[0.0, 0.34, 0.72, 1.0],
        colors: <Color>[
          Colors.white.withValues(alpha: 0.0),
          const Color(0xFFFFFEFA).withValues(alpha: isDark ? 0.46 : 0.72),
          const Color(0xFFFFFEFA).withValues(alpha: isDark ? 0.24 : 0.40),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(arcBounds);
    canvas.drawPath(arcPath, softboxBloom);

    // 5B. Crisp fine specular filament tracing the top-left resin curvature.
    final Paint crispFilament = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (minSide * 0.044).clamp(0.95, 1.75)
      ..shader = LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        stops: const <double>[0.0, 0.32, 0.76, 1.0],
        colors: <Color>[
          Colors.white.withValues(alpha: isDark ? 0.06 : 0.12),
          const Color(0xFFFFFFFF).withValues(alpha: isDark ? 0.62 : 0.88),
          const Color(0xFFFFFEFA).withValues(alpha: isDark ? 0.28 : 0.44),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(arcBounds);
    canvas.drawPath(arcPath, crispFilament);
  }

  @override
  bool shouldRepaint(_TranslucentJellyBadgePainter oldDelegate) {
    return oldDelegate.palette.baseColor != palette.baseColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isCircular != isCircular ||
        oldDelegate.highlighted != highlighted;
  }
}
