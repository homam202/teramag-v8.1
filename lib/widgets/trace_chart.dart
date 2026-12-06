import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../services/app_state.dart';

/// Live trace of the latest readings (nT) with the zero line and the detection band.
class TraceChart extends StatelessWidget {
  final double height;
  const TraceChart({super.key, this.height = 80});
  @override
  Widget build(BuildContext context) {
    final s = AppState.I;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: TM.navySurface.withOpacity(0.7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ListenableBuilder(
          listenable: Listenable.merge([s.trace, s.thresholdNt]),
          builder: (_, __) => CustomPaint(
            size: Size.infinite,
            painter: _TracePainter(List<double>.from(s.trace.data), s.thresholdNt.value),
          ),
        ),
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  final List<double> v;
  final double thr; // nT
  _TracePainter(this.v, this.thr);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final lo = math.min(v.reduce(math.min), -thr);
    final hi = math.max(v.reduce(math.max), thr);
    final span = (hi - lo).abs() < 1e-9 ? 1.0 : hi - lo;
    double y(double val) => size.height - 6 - (val - lo) / span * (size.height - 12);
    double x(int i) => i / (v.length - 1) * size.width;

    canvas.drawRect(Rect.fromLTRB(0, y(thr), size.width, y(-thr)), Paint()..color = TM.cyan.withOpacity(0.10));
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()
      ..color = TM.grey
      ..strokeWidth = 1);
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final p = Offset(x(i), y(v[i]));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = TM.cyan);
    canvas.drawCircle(Offset(x(v.length - 1), y(v.last)), 4, Paint()..color = TM.gold);
  }

  @override
  bool shouldRepaint(covariant _TracePainter old) => true;
}
