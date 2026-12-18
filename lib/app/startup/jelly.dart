import 'dart:math';
import 'dart:ui';

import 'package:capsule_ledger/domain/models/budget_category.dart';
import 'package:capsule_ledger/features/capsule_machine/physics/capsule_body_data.dart';
import 'package:capsule_ledger/features/capsule_machine/widgets/capsule_rack_painter.dart';
import 'package:capsule_ledger/theme_engine/theme_manifest.dart';

const bites = [.345, .796, 1.258];

double ramp(double x) => x.clamp(0.0, 1.0);
double smooth(double x) => ramp(x) * ramp(x) * (3 - 2 * ramp(x));
double bell(double x) => exp(-x * x);
const white = Color(0xffffffff);
const ink = Color(0xff471b2d);
void paintJelly(Canvas c, Size size, double t, ThemeManifest theme) {
  final palette = theme.palette;
  final dark = theme.isDark;
  final bg = palette.background;
  c.drawColor(bg, BlendMode.srcOver);
  if (t >= 1.7) return;
  c.save();
  c.translate(size.width / 2, size.height / 2);
  c.scale(min(size.width / 390, size.height / 844));
  c.translate(-195, -422);
  void oval(
    double x,
    double y,
    double w,
    double h,
    Color col, [
    double blur = 0,
  ]) {
    final p = Paint()..color = col;
    if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    c.drawOval(Rect.fromCenter(center: Offset(x, y), width: w, height: h), p);
  }

  void stroke(Path path, double w, Color col) {
    c.drawPath(
      path,
      Paint()
        ..color = col
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = w,
    );
  }

  final title = (ParagraphBuilder(
    ParagraphStyle(
      fontFamily: 'HarmonyOSSansSC',
      fontWeight: FontWeight.bold,
      fontSize: 23,
      textAlign: TextAlign.center,
    ),
  )
        ..pushStyle(TextStyle(color: palette.textPrimary, letterSpacing: 4))
        ..addText('余粒'))
      .build()
    ..layout(const ParagraphConstraints(width: 390));
  c.drawParagraph(title, const Offset(2, 558));
  c.translate(195, 464);
  final exit = smooth((t - 1.52) / .19);
  final x = 3 -
      11 * smooth((t - .17) / .29) +
      11 * smooth((t - .75) / .38) -
      3 * smooth((t - 1.22) / .18);
  c.translate(x, 0);
  double scale = 1, squash = 0, open = 0, blink = 0;
  for (final b in bites) {
    final d = t - b;
    scale += .148 * smooth((d + .17) / .22);
    squash += .125 * bell((d - .048) / .046) -
        .08 * bell((d - .136) / .054) +
        .025 * bell((d - .22) / .048);
    open += smooth((d + .095) / .064) * (1 - smooth((d - .012) / .057));
    blink += bell((d - .009) / .019);
  }
  final sx = scale * (1 + squash) * (1 + .66 * exit);
  final sy = scale / (1 + squash) * (1 - .97 * exit);
  oval(
    7,
    1,
    sx * 152,
    20,
    dark ? const Color(0x77000000) : const Color(0x38b96532),
    8,
  );
  oval(0, -2, sx * 124, 11, const Color(0x65bd3a19), 4);
  oval(27, 0, sx * 55, 7, const Color(0x88ffad32), 4);
  c.save();
  c.scale(sx, sy);
  final body = Path()
    ..moveTo(0, -125)
    ..cubicTo(47, -125, 72, -89, 74, -35)
    ..cubicTo(76, -8, 57, 0, 0, 0)
    ..cubicTo(-56, 0, -75, -8, -74, -35)
    ..cubicTo(-72, -90, -45, -125, 0, -125)
    ..close();
  c.drawPath(
    body,
    Paint()
      ..shader =
          Gradient.linear(const Offset(-23, -123), const Offset(26, 1), const [
        Color(0xffffb495),
        Color(0xffff816b),
        Color(0xffff604e),
        Color(0xfff74836),
        Color(0xffff7541),
        Color(0xffffbd65),
      ], [
        0,
        .22,
        .52,
        .74,
        .9,
        1,
      ]),
  );
  c.save();
  c.clipPath(body);
  void glow(double x, double y, double radius, Color col) {
    c.drawPaint(
      Paint()
        ..shader =
            Gradient.radial(Offset(x, y), radius, [col, col.withAlpha(0)]),
    );
  }

  glow(-55, -55, 80, const Color(0x60ff9682));
  glow(49, -53, 46, const Color(0x44db2441));
  glow(54, 6, 44, const Color(0x99ffdc79));
  stroke(body, 7, const Color(0x19ffdc8f));
  final shine = Path()
    ..moveTo(-64, -65)
    ..cubicTo(-59, -99, -18, -135, 38, -106)
    ..cubicTo(-12, -121, -36, -92, -51, -73)
    ..quadraticBezierTo(-56, -66, -64, -65);
  c.drawPath(
    shine,
    Paint()
      ..color = const Color(0x65fff7ed)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.7),
  );
  c.save();
  c.translate(-40, -98);
  c.rotate(-.72);
  oval(0, 0, 30, 9, const Color(0xbcfffbea), 1.1);
  oval(-22, 1, 8, 5, const Color(0xadfff9ed), .8);
  c.restore();
  for (final (a, b, r) in [
    (-48.0, -16.0, 1.4),
    (-40.0, -21.0, 2.6),
    (-33.0, -13.0, 1.8),
    (-43.0, -11.0, 1.0),
    (18.0, -14.0, 1.3),
    (38.0, -22.0, 2.4),
    (50.0, -18.0, 1.8),
    (27.0, -11.0, 1.5),
  ]) {
    final pos = Offset(a, b + 1.6 * sin(6 * t + a));
    c.drawCircle(
      pos,
      r,
      Paint()
        ..color = const Color(0x48ffedb8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9,
    );
    c.drawCircle(
      pos - Offset(.45 * r, .5 * r),
      .32 * r,
      Paint()..color = const Color(0x68fffae2),
    );
  }
  c.restore();
  stroke(body, 1.1, const Color(0x86bd462c));
  final joy = smooth((t - 1.315) / .055);
  for (final side in [-1, 1]) {
    final ex = side * 27.5;
    oval(side * 42.0, -52, 17, 5, const Color(0x60c82740), 1.4);
    if (joy > .1) {
      stroke(
        Path()
          ..moveTo(ex - 8, -57)
          ..cubicTo(
            ex - 7,
            -67 * joy - 57 * (1 - joy),
            ex + 7,
            -67 * joy - 57 * (1 - joy),
            ex + 8,
            -57,
          ),
        3.7,
        ink,
      );
    } else {
      final eye = 1 - .72 * blink;
      oval(ex, -65, 12, 18 * eye, ink);
      oval(ex - 2, -65 - 3.7 * eye, 3.7, 3.7 * eye, white);
      oval(ex + 2, -65 + 4 * eye, 3, 2 * eye, const Color(0x88ca6270));
    }
  }
  if (open < .08) {
    stroke(
      Path()
        ..moveTo(-9, -53)
        ..quadraticBezierTo(0, -45, 9, -53),
      3.1,
      ink,
    );
  } else {
    oval(0, -51, 18 + 14 * open, 4 + 20 * open, ink);
    oval(0, -51 + 7 * open, 12 * open, 4 * open, const Color(0xff8a3444));
  }
  if (t > 1.29) {
    final p = smooth((t - 1.29) / .093);
    final check = Path()
      ..moveTo(-9, -25)
      ..lineTo(-3, -19)
      ..lineTo(9, -32);
    final m = check.computeMetrics().first;
    stroke(m.extractPath(0, m.length * p), 3.3, white);
  }
  c.restore();
  for (int i = 0; i < 3; i++) {
    final d = t - bites[i];
    if (d < -.46 || d > .024) continue;
    final u = ramp((d + .345) / .345);
    final k = smooth((d + .46) / .088) * (1 - smooth((d + .014) / .038));
    final dx = [-61.0, -17.0, 80.0][i] * (1 - smooth(u * 1.12));
    final dy = -211 + (-51 * sy + 211) * u * u;
    paintJellyCapsule(
      canvas: c,
      center: Offset(dx, dy),
      width: 47 * k,
      height: 24 * k,
      angle: [-.86, .62, -.61][i] * (1 - u) + [.12, -.14, .14][i] * u,
      baseColor: palette.capsuleColorFor(
        const [
          CapsuleColorKey.rose,
          CapsuleColorKey.sky,
          CapsuleColorKey.lavender,
        ][i],
      ),
      opacity: 1,
      isDark: dark,
      shape: CapsuleShapeKind.pill,
      polished: true,
      drawContactShadow: false,
    );
  }
  for (final (a, b, r) in [
    (-103.0, -170.0, 6.0),
    (103.0, -151.0, 6.0),
    (-130.0, -87.0, 5.0),
    (132.0, -67.0, 5.0),
    (13.0, -200.0, 3.0),
  ]) {
    final p = ramp((t - 1.285) / .32);
    final s = r * sin(pi * p);
    c.save();
    c.translate(a * (.83 + .23 * p), b + 17 - 29 * p);
    c.rotate(.22);
    c.drawPath(
      Path()
        ..moveTo(0, -s * 1.3)
        ..quadraticBezierTo(.1 * s, -.1 * s, s, 0)
        ..quadraticBezierTo(.1 * s, .1 * s, 0, 1.3 * s)
        ..quadraticBezierTo(-.1 * s, .1 * s, -s, 0)
        ..quadraticBezierTo(-.1 * s, -.1 * s, 0, -1.3 * s),
      Paint()..color = const Color(0xffffad36),
    );
    c.restore();
  }
  c.restore();
  c.drawColor(
    bg.withValues(alpha: smooth((t - 1.633333) / .066667)),
    BlendMode.srcOver,
  );
}
