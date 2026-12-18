import 'package:material_ui/material_ui.dart';

/// Crisp horizontal dashed divider styled after thermal receipt tear lines,
/// shared by the Ledger receipt cards and Settings form sections.
class DashedReceiptDivider extends StatelessWidget {
  /// Creates a [DashedReceiptDivider].
  const DashedReceiptDivider({
    required this.color,
    super.key,
    this.leftIndent = 0.0,
    this.rightIndent = 0.0,
    this.dashWidth = 4.5,
    this.dashGap = 3.5,
    this.strokeWidth = 0.9,
  });

  /// Stroke color of the dashes.
  final Color color;

  /// Optional leading horizontal inset.
  final double leftIndent;

  /// Optional trailing horizontal inset.
  final double rightIndent;

  /// Length of each dash segment in logical pixels.
  final double dashWidth;

  /// Space between consecutive dash segments in logical pixels.
  final double dashGap;

  /// Line thickness in logical pixels.
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final Widget line = SizedBox(
      height: 1.0,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedLinePainter(
          color: color,
          dashWidth: dashWidth,
          dashGap: dashGap,
          strokeWidth: strokeWidth,
        ),
      ),
    );
    if (leftIndent == 0.0 && rightIndent == 0.0) {
      return line;
    }
    return Padding(
      padding: EdgeInsets.only(left: leftIndent, right: rightIndent),
      child: line,
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({
    required this.color,
    required this.dashWidth,
    required this.dashGap,
    required this.strokeWidth,
  });

  final Color color;
  final double dashWidth;
  final double dashGap;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0.0) {
      return;
    }
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final double y = size.height / 2.0;
    double x = 0.0;
    final double stride = dashWidth + dashGap;
    while (x < size.width) {
      final double endX = (x + dashWidth).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, y), Offset(endX, y), paint);
      x += stride;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.dashWidth != dashWidth ||
        oldDelegate.dashGap != dashGap ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
