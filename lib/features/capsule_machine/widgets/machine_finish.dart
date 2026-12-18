import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

const _white = Color(0xffffffff);
const _steelLight = <Color>[
  Color(0xff54565d),
  Color(0xffe2e2e7),
  Color(0xff96979c),
  _white,
  Color(0xff7e8087),
  Color(0xff45464d),
  Color(0xffcacbd2),
  _white,
  Color(0xff55565c),
];
const _steelDark = <Color>[
  Color(0xff191c22),
  Color(0xff676e7d),
  Color(0xff343944),
  Color(0xff8e96a8),
  Color(0xff2a2f39),
  Color(0xff14171d),
  Color(0xff585f6e),
  Color(0xff8891a3),
  Color(0xff1d2028),
];
const _prismLight = <Color>[
  Color(0xff7382c6),
  Color(0xffb7edff),
  _white,
  Color(0xfffcd1fb),
  Color(0xff8087ca),
  _white,
  Color(0xffffeba9),
  Color(0xffb1d5ff),
  Color(0xff837ec0),
];
const _prismDark = <Color>[
  Color(0xff374388),
  Color(0xff68d8ff),
  Color(0xffb9e8ff),
  Color(0xffe68de0),
  Color(0xff4b56a6),
  Color(0xffa6b4ff),
  Color(0xff9b7eff),
  Color(0xff6bc6ff),
  Color(0xff3f478e),
];

List<Color> _edgeColors(bool crystal, bool dark) {
  if (crystal) {
    return dark ? _prismDark : _prismLight;
  }
  return dark ? _steelDark : _steelLight;
}

Paint _fill(int c) => Paint()..color = Color(c);
Paint _stroke(int c, double width) => _fill(c)
  ..strokeWidth = width
  ..style = PaintingStyle.stroke;

Paint _ramp(
  Rect r,
  List<Color> colors, {
  bool vertical = false,
  List<double>? stops,
}) =>
    Paint()
      ..shader = LinearGradient(
        colors: colors,
        stops: stops,
        begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
        end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      ).createShader(r);

RRect _round(Rect r, double n) =>
    RRect.fromRectAndRadius(r, Radius.circular(n));

Paint _edge(Rect r, bool crystal, double width, {bool dark = false}) => Paint()
  ..shader = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: _edgeColors(crystal, dark),
    tileMode: TileMode.mirror,
  ).createShader(Rect.fromLTWH(r.left, r.top, 80, 64))
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

void paintMachineBack(
  Canvas c,
  Size size,
  bool crystal, {
  bool dark = false,
}) {
  final r = Rect.fromLTRB(1, 10, size.width - 1, size.height);
  final shell = _round(r, 6);
  c.drawRRect(
    shell,
    _ramp(
      r,
      crystal
          ? (dark
              ? const [
                  Color(0xaa1d254d),
                  Color(0x44576ed8),
                  Color(0x77161c3d),
                  Color(0xbb273166),
                ]
              : const [
                  Color(0xaaa6b3ef),
                  Color(0x33ffffff),
                  Color(0x667b8bdd),
                  Color(0xbbd0d6ff),
                ])
          : (dark
              ? const [
                  Color(0xff13161c),
                  Color(0xff2a2f39),
                  Color(0xff383e4a),
                  Color(0xff1f232b),
                  Color(0xff333844),
                ]
              : const [
                  Color(0xff484950),
                  Color(0xff959699),
                  Color(0xffc7c8cc),
                  Color(0xff818187),
                  Color(0xffd2d3d7),
                ]),
      vertical: true,
    ),
  );
  c.drawRRect(shell, _edge(r, crystal, 2, dark: dark));
  c.drawRRect(
    shell.deflate(1.4),
    _stroke(dark ? (crystal ? 0x668ee4ff : 0x55a8b2c4) : 0xeeffffff, .75),
  );
}

void paintTubeFinish(
  Canvas c,
  Rect t,
  bool crystal, {
  required bool front,
  bool dark = false,
}) {
  final r = Rect.fromLTRB(t.left, 11, t.right, t.bottom - 1);
  final shell = _round(r, 4);
  final cap = Rect.fromLTRB(t.left + 1, 1, t.right - 1, 14);
  if (!front) {
    c.drawRRect(
      shell,
      _ramp(
        r,
        crystal
            ? (dark
                ? const [
                    Color(0xcc1a224a),
                    Color(0x4484d8ff),
                    Color(0x88131938),
                    Color(0x661a2452),
                    Color(0x3898c8ff),
                    Color(0x77171f45),
                    Color(0x557ebeff),
                    Color(0xbb1d244c),
                  ]
                : const [
                    Color(0xcc8088cc),
                    Color(0x88ffffff),
                    Color(0x665768bb),
                    Color(0x33708bd2),
                    Color(0x77ffffff),
                    Color(0x55808aea),
                    Color(0x99ffffff),
                    Color(0xaa7979bc),
                  ])
            : (dark
                ? const [
                    Color(0xff101217),
                    Color(0x448f98a8),
                    Color(0xcc181b22),
                    Color(0xcc2c313c),
                    Color(0xaa444b5a),
                    Color(0xcc1d2028),
                    Color(0xaa3c4250),
                    Color(0xee12141a),
                  ]
                : const [
                    Color(0xff383943),
                    Color(0x88ffffff),
                    Color(0x99414248),
                    Color(0x99a3a5ae),
                    Color(0x99e1e1e5),
                    Color(0x99626269),
                    Color(0xbbcccccf),
                    Color(0xaa404049),
                  ]),
      ),
    );
    c.drawRRect(
      shell,
      _ramp(
        r,
        dark
            ? const [
                Color(0x88020510),
                Color(0x00000000),
                Color(0x00000000),
                Color(0x66020510),
              ]
            : const [
                Color(0x66061134),
                Color(0x00ffffff),
                Color(0x00ffffff),
                Color(0x44091537),
              ],
        vertical: true,
        stops: const [0, .12, .93, 1],
      ),
    );
    c.drawRRect(_round(cap, 3), _ramp(cap, _edgeColors(crystal, dark)));
    c.drawRRect(
      _round(cap, 3),
      _ramp(
        cap,
        dark
            ? const [Color(0x55b8d0ff), Color(0x18ffffff), Color(0x6604060e)]
            : const [Color(0x99ffffff), Color(0x22ffffff), Color(0x440a1030)],
        vertical: true,
      ),
    );
    if (!crystal) {
      final lines = Path();
      for (double x = cap.left + 1; x < cap.right - 5; x += 1.55) {
        lines
          ..moveTo(x, 2)
          ..lineTo(x + 4, 10)
          ..moveTo(x, 10)
          ..lineTo(x + 4, 2);
      }
      c.drawPath(lines, _stroke(dark ? 0xbb090b10 : 0x99323540, .42));
    }
    c.drawRRect(
      _round(cap, 3),
      _stroke(dark ? (crystal ? 0x88a8dcff : 0x77b0b8c8) : 0xdfffffff, .7),
    );
    final ticks = Path();
    for (int i = 0; i <= 20; i++) {
      final y = r.top + r.height * (.12 + i * .037);
      final w = i % 5 == 0 ? 6.2 : 3.1;
      ticks
        ..moveTo(r.center.dx - w, y)
        ..lineTo(r.center.dx + w, y);
    }
    c.drawPath(
      ticks.shift(const Offset(0, .45)),
      _stroke(dark ? 0x88000000 : 0x553a4175, .65),
    );
    c.drawPath(
      ticks,
      _stroke(dark ? (crystal ? 0x88b4dcff : 0x88cfd6e4) : 0xdeffffff, .8),
    );
    return;
  }

  c.drawRRect(
    shell,
    _ramp(
      r,
      dark
          ? <Color>[
              const Color(0x88040814),
              crystal ? const Color(0x789ce8ff) : const Color(0x66dce4f2),
              const Color(0x14263254),
              crystal ? const Color(0x40b8c8ff) : const Color(0x36c8d2e2),
              const Color(0x00ffffff),
              const Color(0x00ffffff),
              const Color(0x1eb8d0ff),
              const Color(0x00ffffff),
              crystal ? const Color(0x52c2b6ff) : const Color(0x46cfd8e8),
              const Color(0x55080d22),
              crystal ? const Color(0x66a2e6ff) : const Color(0x58ccd4e4),
            ]
          : const [
              Color(0x99071135),
              Color(0xeeffffff),
              Color(0x115e6784),
              Color(0x80ffffff),
              Color(0x00ffffff),
              Color(0x00ffffff),
              Color(0x36ffffff),
              Color(0x00ffffff),
              Color(0x99ffffff),
              Color(0x66253063),
              Color(0xddffffff),
            ],
      stops: const [
        0,
        .03,
        .065,
        .1,
        .16,
        .64,
        .76,
        .84,
        .93,
        .97,
        1,
      ],
    ),
  );
  c.drawRRect(
    shell,
    _stroke(dark ? (crystal ? 0x6692d0ff : 0x55a8b2c4) : 0xcfffffff, .75),
  );
  for (final y in [r.top + 2, r.bottom - 2]) {
    final lip = Rect.fromLTWH(r.left, y - 2, r.width, 4);
    c.drawOval(lip, _edge(lip, crystal, 1.6, dark: dark));
    c.drawOval(
      lip,
      _stroke(dark ? (crystal ? 0x77b0e8ff : 0x66c4ccdc) : 0xccffffff, .65),
    );
  }
}

class MachinePlate extends CustomPainter {
  const MachinePlate(this.crystal, {this.dark = false});

  final bool crystal;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(1);
    final panel = _round(r, 7);
    canvas.drawRRect(
      panel,
      _ramp(
        r,
        crystal
            ? (dark
                ? const [
                    Color(0xd821284e),
                    Color(0xc8171c3a),
                    Color(0xd01e254a),
                    Color(0xd8151a36),
                    Color(0xe0252d58),
                  ]
                : const [
                    Color(0xaaffffff),
                    Color(0x668697e2),
                    Color(0x44ffffff),
                    Color(0x99aaaaf2),
                    Color(0xaaffffff),
                  ])
            : (dark
                ? const [
                    Color(0xff232730),
                    Color(0xff323744),
                    Color(0xff252933),
                    Color(0xff2f3440),
                    Color(0xff1e222a),
                  ]
                : const [
                    Color(0xff94959a),
                    Color(0xffdedee1),
                    Color(0xffb4b5bc),
                    Color(0xffdedee0),
                    Color(0xffa1a2aa),
                  ]),
        vertical: true,
      ),
    );
    if (!crystal) {
      final rnd = math.Random(7);
      final grain = Path();
      for (int i = 0; i < 900; i++) {
        final x = rnd.nextDouble() * (r.width - 48) + 4;
        final y = rnd.nextDouble() * (r.height - 8) + 4;
        grain
          ..moveTo(x, y)
          ..lineTo(x + 40, y);
      }
      canvas.drawPath(
        grain,
        _stroke(dark ? 0x16dce4f5 : 0x22ffffff, .35),
      );
      for (final x in [7.0, r.right - 6]) {
        for (final y in [7.0, r.bottom - 6]) {
          final p = Offset(x, y);
          canvas.drawCircle(
            p,
            4,
            _ramp(
              Rect.fromCircle(center: p, radius: 4),
              dark ? _steelDark : _steelLight,
            ),
          );
          canvas.drawCircle(
            p,
            4,
            _stroke(dark ? 0x889ea7b8 : 0xeeffffff, .6),
          );
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(.7);
          for (int i = 0; i < 2; i++) {
            canvas.drawLine(
              const Offset(-2.4, 0),
              const Offset(2.4, 0),
              _stroke(dark ? 0xff090b10 : 0xee13131c, 1.35),
            );
            canvas.rotate(math.pi / 2);
          }
          canvas.restore();
        }
      }
    }
    canvas.drawRRect(panel, _edge(r, crystal, 2.6, dark: dark));
    canvas.drawRRect(
      panel.deflate(1.6),
      _stroke(dark ? (crystal ? 0x669ce0ff : 0x44b8c2d4) : 0xdfffffff, .9),
    );
    canvas.drawRRect(
      panel.inflate(1),
      _stroke(dark ? (crystal ? 0x448e9cff : 0x337b8496) : 0xcfffffff, .7),
    );
  }

  @override
  bool shouldRepaint(MachinePlate oldDelegate) =>
      oldDelegate.crystal != crystal || oldDelegate.dark != dark;
}

class PrecisionDial extends CustomPainter {
  const PrecisionDial(
    this.crystal,
    this.angle,
    this.lit, {
    this.dark = false,
  });

  final bool crystal;
  final double angle;
  final bool lit;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.width * .5;
    final r = d * (crystal ? 0.88 : .78);
    final face = Rect.fromCircle(center: Offset.zero, radius: r);
    canvas.save();
    canvas.translate(d, d);
    canvas.drawCircle(
      const Offset(0, 2),
      r + 1,
      _fill(
        dark
            ? (crystal ? 0x9906091a : 0xcc020306)
            : (crystal ? 0x778689ce : 0x9903070e),
      )..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    if (!crystal) {
      canvas.save();
      for (int i = 0; i < 80; i++) {
        canvas.drawLine(
          Offset(0, -r - 1),
          Offset(0, i % 5 == 0 ? -d : -d + 1.7),
          _stroke(dark ? 0xbb9da6b8 : 0xff202126, .6),
        );
        canvas.rotate(math.pi / 40);
      }
      canvas.restore();
      canvas.drawLine(
        Offset(0, -d - 1),
        Offset(0, -r),
        _stroke(dark ? 0xffff6c2e : 0xffff4a00, 1.7),
      );
    }
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..shader = SweepGradient(colors: _edgeColors(crystal, dark))
            .createShader(face),
    );
    if (crystal) {
      canvas.drawCircle(
        Offset.zero,
        r - 2.4,
        _ramp(
          face,
          dark
              ? const [
                  Color(0xff273268),
                  Color(0xff3c4c91),
                  Color(0xff1e2652),
                ]
              : const [
                  Color(0xffafb9ef),
                  Color(0xfff6f8ff),
                  Color(0xffa7ace4),
                ],
          vertical: true,
        ),
      );
    } else {
      for (double i = 2; i < r - 1; i += .9) {
        canvas.drawCircle(
          Offset.zero,
          i,
          _stroke(dark ? 0x24dce4f5 : 0x33ffffff, .27),
        );
      }
    }
    canvas.drawCircle(
      Offset.zero,
      r,
      _stroke(dark ? (crystal ? 0xaa9ce8ff : 0x88b4bece) : 0xffffffff, .85),
    );
    canvas.drawCircle(
      Offset.zero,
      r - 2,
      _stroke(dark ? (crystal ? 0x66c2b4ff : 0x558a94a6) : 0x99ffffff, .65),
    );
    canvas.rotate(angle + (crystal ? 0.76 : .52));
    if (crystal) {
      final grip =
          Rect.fromCenter(center: Offset.zero, width: r * .63, height: r * 1.6);
      canvas.drawRRect(
        _round(grip, 3),
        _ramp(
          grip,
          dark
              ? const [
                  Color(0xcc84d8ff),
                  Color(0xaa303c7a),
                  Color(0xaa4a5aa8),
                  Color(0xccbaa8ff),
                ]
              : const [_white, Color(0xffa8afe6), Color(0xffd7dfff), _white],
        ),
      );
      canvas.drawRRect(
        _round(grip, 3),
        _stroke(dark ? 0xbbe0f4ff : 0xeeffffff, .8),
      );
    } else {
      canvas.drawLine(
        Offset.zero,
        Offset(0, -r + 1),
        _stroke(dark ? 0xffff6e32 : 0xff101015, 1.55)
          ..strokeCap = StrokeCap.round,
      );
    }
    if (lit) {
      canvas.drawCircle(
        Offset.zero,
        r,
        _stroke(
          crystal
              ? (dark ? 0xff7b8cff : 0xff5656ff)
              : (dark ? 0xffff6a2e : 0xffff5200),
          1.5,
        ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PrecisionDial oldDelegate) =>
      angle != oldDelegate.angle ||
      lit != oldDelegate.lit ||
      crystal != oldDelegate.crystal ||
      dark != oldDelegate.dark;
}

void paintPolishedPill(
  Canvas canvas,
  RRect shape,
  Color base,
  Color deep,
  double opacity,
  double keyX,
  double keyY,
) {
  final r = shape.outerRect;
  final h = r.height;
  final light = Alignment(keyX * .63, keyY);
  final white = _white.withValues(alpha: opacity);
  final rim = Color.lerp(base, _white, .44)!.withValues(alpha: .72 * opacity);
  canvas.drawRRect(
    shape,
    Paint()
      ..shader = LinearGradient(
        begin: light,
        end: -light,
        colors: [
          rim,
          base.withValues(alpha: .72 * opacity),
          deep.withValues(alpha: .62 * opacity),
          base.withValues(alpha: .82 * opacity),
          rim,
        ],
        stops: const [
          0,
          .27,
          .56,
          .77,
          1,
        ],
      ).createShader(r),
  );
  canvas.drawRRect(
    shape.deflate(.4),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..shader = LinearGradient(
        begin: light,
        end: -light,
        colors: [white, deep.withValues(alpha: .48 * opacity), rim],
      ).createShader(r),
  );
  final seam = Path()
    ..moveTo(0, r.top + .5)
    ..quadraticBezierTo(h * .14, 0, 0, r.bottom - .5);
  canvas.drawPath(
    seam,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65
      ..color = white.withValues(alpha: .73 * opacity),
  );
  canvas.drawPath(
    seam.shift(const Offset(-.65, 0)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .5
      ..color = deep.withValues(alpha: .58 * opacity),
  );
  final y = keyY > 0 ? h * .32 : -h * .32;
  final side = keyX.sign;
  final spec = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeWidth = h * .089
    ..color = white;
  canvas.drawLine(Offset(side * h * .35, y), Offset(side * h * .11, y), spec);
  canvas.drawCircle(Offset(-side * h * .32, y), h * .061, spec);
  canvas.drawLine(
    Offset(-side * h * .36, -y),
    Offset(-side * h * .13, -y),
    spec..strokeWidth = h * .054,
  );
}

void paintDish(
  Canvas canvas,
  Path shell,
  RRect front,
  bool crystal, {
  required bool foreground,
  bool dark = false,
}) {
  final r = shell.getBounds();
  if (!foreground) {
    canvas.drawPath(
      shell.shift(const Offset(0, 3)),
      _fill(
        dark
            ? (crystal ? 0x8804081c : 0xbb040508)
            : (crystal ? 0x44697bcc : 0x77161b27),
      )..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      shell,
      _ramp(
        r,
        crystal
            ? (dark
                ? const [
                    Color(0xc81c244d),
                    Color(0xbb273164),
                    Color(0xcc1a2146),
                    Color(0xdc2a356d),
                  ]
                : const [
                    Color(0xc399a9f4),
                    Color(0xaad5ddff),
                    Color(0xccb6bcff),
                    Color(0xeef5f8ff),
                  ])
            : (dark
                ? const [
                    Color(0xff171a20),
                    Color(0xff272b35),
                    Color(0xff313643),
                    Color(0xff1c1f27),
                  ]
                : const [
                    Color(0xff797a83),
                    Color(0xffb1b2b8),
                    Color(0xffced0d6),
                    Color(0xff92929a),
                  ]),
        vertical: true,
      ),
    );
    canvas.drawPath(shell, _edge(r, crystal, 2.6, dark: dark));
    canvas.drawPath(
      shell,
      _stroke(dark ? (crystal ? 0x889ce4ff : 0x66b8c2d4) : 0xfaffffff, .85),
    );
    canvas.drawRRect(
      _round(r.deflate(10), 7),
      _stroke(dark ? 0x33a8b8d8 : 0x66ffffff, .8),
    );
    return;
  }
  final face = front.outerRect;
  canvas.drawRRect(
    front,
    _ramp(
      face,
      dark
          ? <Color>[
              crystal ? const Color(0x489ae8ff) : const Color(0x3ed0d8e8),
              const Color(0x12ffffff),
              const Color(0x18040818),
              const Color(0x20a8c0ff),
              crystal ? const Color(0x52a6dcff) : const Color(0x44bcc4d4),
              const Color(0x660b0f1e),
            ]
          : const [
              Color(0x99ffffff),
              Color(0x22ffffff),
              Color(0x08162454),
              Color(0x33ffffff),
              Color(0xbbffffff),
              Color(0x77404257),
            ],
      vertical: true,
      stops: const [0, .1, .58, .85, .91, 1],
    ),
  );
  canvas.drawRRect(front, _edge(face, crystal, 2.8, dark: dark));
  canvas.drawRRect(
    front,
    _stroke(dark ? (crystal ? 0x88a4e8ff : 0x66c2cad8) : 0xfaffffff, .8),
  );
  canvas.drawRRect(
    front.deflate(1.8),
    _stroke(dark ? (crystal ? 0x55b0c0ff : 0x4498a2b4) : 0xaaffffff, .72),
  );
  canvas.drawRRect(
    front,
    _ramp(
      face,
      dark
          ? const [
              Color(0x385868b8),
              Color(0x66a8e4ff),
              Color(0x00ffffff),
              Color(0x00ffffff),
              Color(0x55a8c8ff),
              Color(0x38485272),
            ]
          : const [
              Color(0x44939adb),
              Color(0xccffffff),
              Color(0x00ffffff),
              Color(0x00ffffff),
              Color(0x99ffffff),
              Color(0x44888aaa),
            ],
      stops: const [
        0,
        .014,
        .04,
        .96,
        .985,
        1,
      ],
    ),
  );
}
