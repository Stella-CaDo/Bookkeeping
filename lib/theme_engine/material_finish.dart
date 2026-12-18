import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:capsule_ledger/theme_engine/theme_manifest.dart';
import 'package:material_ui/material_ui.dart';

/// A static, separately composited housing behind live controls.
///
/// Automatically adapts between Light and Dark finishes based on
/// [palette.isDarkSurface] so preview cards and live widgets always render
/// with their own palette's brightness.
class FinishPanel extends StatelessWidget {
  const FinishPanel({
    super.key,
    required this.palette,
    required this.child,
    this.radius = 16,
    this.screws = false,
  });

  final ThemePalette palette;
  final Widget child;
  final double radius;
  final bool screws;

  @override
  Widget build(BuildContext context) {
    if (!palette.isSpecial) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                isComplex: true,
                painter: _Housing(
                  palette.isSilver,
                  palette.isDarkSurface,
                  radius,
                  screws,
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Full-bleed environmental backdrop behind Silver (brushed aluminum / dark
/// space titanium) and Crystal (iridescent glass / obsidian aurora) pages.
class MaterialBackdrop extends StatelessWidget {
  const MaterialBackdrop({super.key, required this.palette});

  final ThemePalette palette;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _Environment(palette.isSilver, palette.isDarkSurface),
          ),
        ),
      );
}

/// Lightweight, high-contrast bottom-sheet / modal container decoration that
/// carries a subtle brushed-metal or crystal-aurora rim without interfering
/// with form inputs or keypad readability.
BoxDecoration finishModalSheetDecoration(
  ThemePalette palette, {
  required bool isDark,
  BorderRadius? borderRadius,
  bool fullBorder = false,
}) {
  final BorderRadius resolvedRadius =
      borderRadius ?? const BorderRadius.vertical(top: Radius.circular(24));

  if (palette.isSilver) {
    final Color rimColor = isDark
        ? const Color(0xFF6B7282).withValues(alpha: 0.62)
        : Colors.white.withValues(alpha: 0.92);
    return BoxDecoration(
      borderRadius: resolvedRadius,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const <Color>[
                Color(0xFF232730),
                Color(0xFF1A1D24),
                Color(0xFF15171D),
              ]
            : const <Color>[
                Color(0xFFF1F2F5),
                Color(0xFFE4E6EA),
                Color(0xFFDADCE2),
              ],
      ),
      border: fullBorder
          ? Border.all(color: rimColor, width: 1.05)
          : Border(top: BorderSide(color: rimColor, width: 1.15)),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.56 : 0.16),
          blurRadius: 28,
          offset: const Offset(0, -6),
        ),
        if (!isDark)
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.78),
            blurRadius: 2,
            offset: const Offset(0, -1),
          ),
      ],
    );
  }

  if (palette.isCrystal) {
    final Color rimColor = isDark
        ? const Color(0xFF7B8BFF).withValues(alpha: 0.52)
        : const Color(0xFFA8BAFF).withValues(alpha: 0.86);
    return BoxDecoration(
      borderRadius: resolvedRadius,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const <Color>[
                Color(0xFF1C2242),
                Color(0xFF151A34),
                Color(0xFF12152B),
              ]
            : const <Color>[
                Color(0xFFF5F8FF),
                Color(0xFFEAF0FF),
                Color(0xFFE4EAFF),
              ],
      ),
      border: fullBorder
          ? Border.all(color: rimColor, width: 1.1)
          : Border(top: BorderSide(color: rimColor, width: 1.25)),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: (isDark ? const Color(0xFF040614) : const Color(0xFF4252A8))
              .withValues(alpha: isDark ? 0.64 : 0.18),
          blurRadius: 28,
          offset: const Offset(0, -6),
        ),
        BoxShadow(
          color: (isDark ? const Color(0xFF67D4FF) : Colors.white)
              .withValues(alpha: isDark ? 0.14 : 0.85),
          blurRadius: 8,
          offset: const Offset(0, -1),
        ),
      ],
    );
  }

  final Color borderColor =
      palette.housingMetallic.withValues(alpha: isDark ? 0.52 : 0.78);
  return BoxDecoration(
    borderRadius: resolvedRadius,
    color: palette.surface,
    border: fullBorder
        ? Border.all(color: borderColor, width: 0.95)
        : Border(top: BorderSide(color: borderColor, width: 0.95)),
    boxShadow: <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.14),
        blurRadius: 24,
        offset: const Offset(0, -6),
      ),
    ],
  );
}

/// Optional top iridescent / metallic catch-light hairline for bottom sheets.
class FinishSheetTopAccent extends StatelessWidget {
  const FinishSheetTopAccent({
    super.key,
    required this.palette,
    required this.isDark,
  });

  final ThemePalette palette;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    if (!palette.isSpecial) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: Container(
        height: 2.0,
        margin: const EdgeInsets.symmetric(horizontal: 28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          gradient: LinearGradient(
            colors: palette.isSilver
                ? (isDark
                    ? const <Color>[
                        Color(0x008A92A3),
                        Color(0x88CFD5E3),
                        Color(0x66FF743B),
                        Color(0x88CFD5E3),
                        Color(0x008A92A3),
                      ]
                    : const <Color>[
                        Color(0x00FFFFFF),
                        Color(0xDDFFFFFF),
                        Color(0xAA9DA2AC),
                        Color(0xDDFFFFFF),
                        Color(0x00FFFFFF),
                      ])
                : (isDark
                    ? const <Color>[
                        Color(0x005EC8FF),
                        Color(0xAA7BE7FF),
                        Color(0xBB9E8CFF),
                        Color(0xAAFF9CE3),
                        Color(0x005EC8FF),
                      ]
                    : const <Color>[
                        Color(0x00FFFFFF),
                        Color(0xCC9CEEFF),
                        Color(0xEEFFFFFF),
                        Color(0xCCFFB8E8),
                        Color(0x00FFFFFF),
                      ]),
          ),
        ),
      ),
    );
  }
}

class _Environment extends CustomPainter {
  const _Environment(this.metal, this.dark);

  final bool metal;
  final bool dark;

  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    final List<Color> bgColors;
    if (metal) {
      bgColors = dark
          ? const [
              Color(0xFF101216),
              Color(0xFF1F232B),
              Color(0xFF15171C),
              Color(0xFF1D2129),
              Color(0xFF0E1014),
            ]
          : const [
              Color(0xffbabcc3),
              Color(0xfff5f6f9),
              Color(0xffbabec5),
              Color(0xffe6e8ed),
              Color(0xffaeb1b7),
            ];
    } else {
      bgColors = dark
          ? const [
              Color(0xFF0A0D1C),
              Color(0xFF171E3E),
              Color(0xFF10132A),
              Color(0xFF1C1B3E),
              Color(0xFF0B0E1E),
            ]
          : const [
              Color(0xffbbc9fa),
              Color(0xffedf6ff),
              Color(0xffb9bffa),
              Color(0xffeee8ff),
              Color(0xffc7d8ff),
            ];
    }

    c.drawRect(
      r,
      Paint()
        ..shader = ui.Gradient.linear(
          r.topLeft,
          r.bottomRight,
          bgColors,
          const [0, .25, .5, .75, 1],
        ),
    );
    if (metal) return;

    for (final v in [
      const Offset(.78, .03),
      const Offset(.07, .34),
      const Offset(.92, .72),
      const Offset(.14, .94),
    ]) {
      final pt = Offset(v.dx * s.width, v.dy * s.height);
      c.save();
      c.translate(pt.dx, pt.dy);
      c.rotate(-.65);
      c.scale(1, .14);
      c.drawCircle(
        Offset.zero,
        96,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            96,
            dark
                ? const [
                    Color(0x557CEBFF),
                    Color(0x3D8B7CFF),
                    Color(0x28FF8AD8),
                    Color(0x0012162E),
                  ]
                : const [
                    Color(0xeeffffff),
                    Color(0x999ffaff),
                    Color(0x77ffdaee),
                    Color(0x00ffdaee),
                  ],
            const [0, .35, .62, 1],
          ),
      );
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_Environment old) => metal != old.metal || dark != old.dark;
}

List<double> _stops(List<Color> colors) =>
    List<double>.generate(colors.length, (i) => i / (colors.length - 1));

class _Housing extends CustomPainter {
  const _Housing(this.metal, this.dark, this.radius, this.screws);

  final bool metal;
  final bool dark;
  final bool screws;
  final double radius;

  static const _prismLight = [
    Color(0xffffffff),
    Color(0xff8a9ee1),
    Color(0xffd4faff),
    Color(0xffffedc4),
    Color(0xfffbbbe4),
    Color(0xffa6a0fc),
    Color(0xffffffff),
  ];

  static const _prismDark = [
    Color(0xbb8ef2ff),
    Color(0xaa5b6bd6),
    Color(0xbba288ff),
    Color(0xaaff97da),
    Color(0x996bd4ff),
    Color(0xaa7c72e8),
    Color(0xbb9ef4ff),
  ];

  @override
  void paint(Canvas c, Size s) {
    if (s.isEmpty) return;
    final r = Offset.zero & s;
    final rr = RRect.fromRectAndRadius(
      r,
      Radius.circular(metal ? radius * .74 : radius),
    );
    final d = math.min(1.0, s.shortestSide / 45);

    void fill(
      double inset,
      List<Color> colors, {
      bool vertical = false,
      bool diagonal = false,
    }) {
      final shader = ui.Gradient.linear(
        r.topLeft,
        diagonal
            ? r.bottomRight
            : vertical
                ? r.bottomLeft
                : r.topRight,
        colors,
        _stops(colors),
      );
      c.drawRRect(rr.deflate(inset * d), Paint()..shader = shader);
    }

    void edge(double inset, double width, List<Color> colors) {
      c.drawRRect(
        rr.deflate(inset * d),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * d
          ..shader = ui.Gradient.linear(
            r.topLeft,
            r.bottomRight,
            colors,
            _stops(colors),
          ),
      );
    }

    // Grounded contact & ambient shadow
    for (final (offset, blur, opacity) in [(6.0, 5.0, .25), (1.6, 1.2, .32)]) {
      final Color shadowColor = dark
          ? (metal ? const Color(0xFF040508) : const Color(0xFF040718))
          : (metal ? const Color(0xff191e26) : const Color(0xff5360b9));
      final double alpha = dark
          ? (opacity * 1.45).clamp(0.0, 0.72)
          : (metal ? opacity : opacity * .63);
      c.drawRRect(
        rr.shift(Offset(0, offset * d)),
        Paint()
          ..color = shadowColor.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur * d),
      );
    }

    if (metal) {
      if (dark) {
        // Deep Space Titanium brushed metal housing
        fill(
          0,
          const [
            Color(0xFF6B717E),
            Color(0xFF282C35),
            Color(0xFF565B68),
            Color(0xFF1A1D24),
            Color(0xFF646A78),
            Color(0xFF191C22),
          ],
          diagonal: true,
        );
        fill(
          1,
          const [Color(0xFF5C6270), Color(0xFF2B2F39), Color(0xFF171A20)],
          vertical: true,
        );
        fill(2.4, const [
          Color(0xFF20242C),
          Color(0xFF2F3440),
          Color(0xFF242831),
          Color(0xFF2C313C),
          Color(0xFF1B1E25),
        ]);
      } else {
        // Light precision brushed stainless aluminum housing
        fill(
          0,
          const [
            Color(0xffffffff),
            Color(0xff96989e),
            Color(0xffe9eaef),
            Color(0xff6c6f76),
            Color(0xfffdfdfd),
            Color(0xff696c72),
          ],
          diagonal: true,
        );
        fill(
          1,
          const [Color(0xffffffff), Color(0xffbcbec4), Color(0xff73757e)],
          vertical: true,
        );
        fill(2.4, const [
          Color(0xffc2c3c9),
          Color(0xffeeeef0),
          Color(0xffcaced3),
          Color(0xffe7e8eb),
          Color(0xffb4b5bb),
        ]);
      }

      // Horizontal brushed metal grain
      c.save();
      c.clipRRect(rr.deflate(2.4 * d));
      final rng = math.Random(137);
      final p = Paint()..strokeWidth = .35;
      for (double y = 2; y < s.height; y += .63) {
        final x = rng.nextDouble() * s.width;
        p.color = dark
            ? (rng.nextBool()
                ? const Color(0x16DCE4F5)
                : const Color(0x1E000000))
            : (rng.nextBool()
                ? const Color(0x19ffffff)
                : const Color(0x09000000));
        c.drawLine(
          Offset(x - s.width * .55, y),
          Offset(x + s.width * .55, y),
          p,
        );
      }
      c.restore();

      edge(
        2.3,
        .65,
        dark
            ? const [
                Color(0xFF23262E),
                Color(0x99A5AEBE),
                Color(0xFF1B1E25),
                Color(0x88A5AEBE),
              ]
            : const [
                Color(0xff888a91),
                Color(0xffffffff),
                Color(0xff83858a),
                Color(0xffffffff),
              ],
      );

      if (screws && s.width > 95 && s.height > 38) {
        final inner = r.deflate(9 * d);
        for (final pt in [
          inner.topLeft,
          inner.topRight,
          inner.bottomLeft,
          inner.bottomRight,
        ]) {
          c.save();
          c.translate(pt.dx, pt.dy);
          c.scale(d);
          c.rotate(pt.dx * .1);
          c.drawCircle(
            Offset.zero,
            4.45,
            Paint()
              ..shader = ui.Gradient.linear(
                const Offset(0, -4),
                const Offset(0, 4),
                dark
                    ? const [Color(0xFF0A0C0F), Color(0xFF6B7280)]
                    : const [Color(0xff3e4046), Color(0xffffffff)],
              ),
          );
          c.drawCircle(
            Offset.zero,
            3.65,
            Paint()
              ..shader = ui.Gradient.sweep(
                Offset.zero,
                dark
                    ? const [
                        Color(0xFF242832),
                        Color(0xFF7B8394),
                        Color(0xFF2B303C),
                        Color(0xFF7B8394),
                        Color(0xFF242832),
                      ]
                    : const [
                        Color(0xff60616a),
                        Color(0xffffffff),
                        Color(0xff74757e),
                        Color(0xffffffff),
                        Color(0xff60616a),
                      ],
                const [0, .25, .5, .75, 1],
              ),
          );
          for (int i = 0; i < 3; i++) {
            c.rotate(math.pi / 3);
            c.drawLine(
              const Offset(-2, 0),
              const Offset(2, 0),
              Paint()
                ..color =
                    dark ? const Color(0xFF0C0E12) : const Color(0xff33363d)
                ..strokeWidth = 1.35,
            );
          }
          c.restore();
        }
      }
      return;
    }

    // Crystal finish (Light iridescent glass OR Dark obsidian aurora crystal)
    if (dark) {
      fill(
        0,
        const [
          Color(0xAA4E62B8),
          Color(0xAA252D63),
          Color(0xAA6A73D9),
          Color(0xAA2B3166),
          Color(0xAA4756A8),
        ],
        diagonal: true,
      );
      fill(2, const [
        Color(0xCC1E2448),
        Color(0xCC293261),
        Color(0xCC1B2040),
        Color(0xCC2C3466),
        Color(0xCC1A1F3D),
      ]);
      fill(
        4,
        const [
          Color(0xE0171C38),
          Color(0xE021284F),
          Color(0xE0191E3C),
          Color(0xE023234D),
          Color(0xE0151933),
        ],
        diagonal: true,
      );
      fill(
        5,
        const [Color(0x1C9BE4FF), Color(0x06FFFFFF), Color(0x20A59BFF)],
        vertical: true,
      );
      edge(.6, 1.1, const [
        Color(0xCC9AF2FF),
        Color(0x886272DC),
        Color(0xBB96B6FF),
        Color(0x99DE9BFF),
        Color(0xCC9AF2FF),
      ]);
      edge(2, 1.5, _prismDark);
    } else {
      fill(
        0,
        const [
          Color(0xffedf7ff),
          Color(0xffa9b8ff),
          Color(0xfff6feff),
          Color(0xffbfcaff),
          Color(0xffeeeeff),
        ],
        diagonal: true,
      );
      fill(2, const [
        Color(0xffb7bff9),
        Color(0xffe7f2ff),
        Color(0xffbebff5),
        Color(0xfffafbff),
        Color(0xffb7c8f6),
      ]);
      fill(
        4,
        const [
          Color(0xffc5d1fa),
          Color(0xffe4eeff),
          Color(0xffd0d6ff),
          Color(0xffe1ddff),
          Color(0xffc5cbff),
        ],
        diagonal: true,
      );
      fill(
        5,
        const [Color(0x50ffffff), Color(0x10ffffff), Color(0x66ffffff)],
        vertical: true,
      );
      edge(.6, 1.1, const [
        Colors.white,
        Color(0xff9ba7f6),
        Colors.white,
        Color(0xffb8ddff),
        Colors.white,
      ]);
      edge(2, 1.6, _prismLight);
    }

    // Optical dispersion clipped cleanly to the beveled rim using fast evenOdd
    // path fill (avoids expensive Skia Path.combine boolean operations).
    if (s.shortestSide > 32) {
      final rim = Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(rr)
        ..addRRect(rr.deflate(5.5 * d));
      c.save();
      c.clipPath(rim);
      for (final at in [
        Offset(2, s.height * .3),
        Offset(s.width - 2, s.height * .68),
        Offset(s.width * .25, s.height - 2),
        Offset(s.width * .87, 2),
      ]) {
        c.drawCircle(
          at,
          19,
          Paint()
            ..shader = ui.Gradient.radial(
              at,
              19,
              dark
                  ? const [
                      Color(0xBBFFFFFF),
                      Color(0xAA78ECFF),
                      Color(0x88A78BFF),
                      Color(0x88FF8ED8),
                      Color(0x0046489A),
                    ]
                  : const [
                      Color(0xffffffff),
                      Color(0xffbffbff),
                      Color(0xffffedbb),
                      Color(0xffffbbe3),
                      Color(0x009e91f1),
                    ],
              const [0, .25, .36, .48, 1],
            ),
        );
      }
      c.restore();
    }

    edge(
      3.6,
      1.1,
      dark
          ? const [
              Color(0x664958A8),
              Color(0x99A9D6FF),
              Color(0x665B6BC4),
              Color(0x88C8B4FF),
            ]
          : const [
              Color(0xff9aa7e6),
              Colors.white,
              Color(0xffafbdff),
              Colors.white,
            ],
    );
    edge(
      5,
      .8,
      dark
          ? const [Color(0x66C7E8FF), Color(0x14FFFFFF), Color(0x55B8B0FF)]
          : const [Colors.white, Color(0x33ffffff), Colors.white],
    );

    for (final pt in [
      Offset(s.width * .16, 2 * d),
      Offset(s.width * .79, s.height - 2 * d),
    ]) {
      c.save();
      c.translate(pt.dx, pt.dy);
      c.scale(1, .09 * d);
      c.drawCircle(
        Offset.zero,
        28,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            28,
            dark
                ? const [Color(0xBB9CEEFF), Color(0x009CEEFF)]
                : const [Colors.white, Color(0x00ffffff)],
          ),
      );
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_Housing old) =>
      metal != old.metal ||
      dark != old.dark ||
      radius != old.radius ||
      screws != old.screws;
}
