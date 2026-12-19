import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const Color _bg = Color(0xFFFAF8F5);
  static const Color _ink = Color(0xFF1E1B16);
  static const Color _muted = Color(0xFF5A554D);

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: SizedBox(
              width: 300,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: const Size(280, 280),
                    painter: _IslamicFramePainter(color: _ink),
                    child: SizedBox(
                      width: 280,
                      height: 280,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 1.2,
                              color: _ink.withOpacity(0.35),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              'ترسيخ',
                              style: TextStyle(
                                fontFamily: 'ArefRuqaa',
                                fontSize: 58,
                                height: 1.2,
                                color: _ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Container(
                              width: 36,
                              height: 1.2,
                              color: _ink.withOpacity(0.35),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'المصحف المعين على الحفظ',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'ArefRuqaa',
                      fontSize: 15,
                      height: 1.7,
                      color: _muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'برواية قالون عن نافع',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'ArefRuqaa',
                      fontSize: 14,
                      height: 1.7,
                      color: _muted.withOpacity(0.85),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IslamicFramePainter extends CustomPainter {
  const _IslamicFramePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = size.shortestSide / 2 - 10;

    final stroke = Paint()
      ..color = color.withOpacity(0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final soft = Paint()
      ..color = color.withOpacity(0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final fill = Paint()
      ..color = color.withOpacity(0.03)
      ..style = PaintingStyle.fill;

    // نجمة هندسية ثمانية (مربعين متداخلين بزوايا 45°).
    void drawRotatedSquare(double radius, double angle, Paint p) {
      final path = Path();
      for (var i = 0; i < 4; i++) {
        final a = angle + (math.pi / 2) * i;
        final point = Offset(
          center.dx + radius * math.cos(a),
          center.dy + radius * math.sin(a),
        );
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      path.close();
      canvas.drawPath(path, p);
    }

    drawRotatedSquare(outer, -math.pi / 2, fill);
    drawRotatedSquare(outer, -math.pi / 2, stroke);
    drawRotatedSquare(outer, -math.pi / 4, stroke);

    drawRotatedSquare(outer - 16, -math.pi / 2, soft);
    drawRotatedSquare(outer - 16, -math.pi / 4, soft);

    // مركز زخرفي صغير.
    canvas.drawCircle(center, 6, Paint()..color = color.withOpacity(0.18));
    canvas.drawCircle(
      center,
      3,
      Paint()
        ..color = color.withOpacity(0.75)
        ..style = PaintingStyle.fill,
    );

    // زخارف الزوايا الأربع.
    final corner = outer * 0.72;
    for (var i = 0; i < 4; i++) {
      final a = -math.pi / 2 + (math.pi / 2) * i;
      final tip = Offset(
        center.dx + corner * math.cos(a),
        center.dy + corner * math.sin(a),
      );
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.rotate(a + math.pi / 2);
      final diamond = Path()
        ..moveTo(0, -10)
        ..lineTo(6, 0)
        ..lineTo(0, 10)
        ..lineTo(-6, 0)
        ..close();
      canvas.drawPath(diamond, soft);
      canvas.restore();
    }

    // خط زخرفي داخلي علوي/سفلي.
    for (final sign in <double>[-1, 1]) {
      final y = center.dy + sign * (outer * 0.46);
      canvas.drawLine(
        Offset(center.dx - 56, y),
        Offset(center.dx - 18, y),
        soft,
      );
      canvas.drawLine(
        Offset(center.dx + 18, y),
        Offset(center.dx + 56, y),
        soft,
      );
      canvas.drawCircle(Offset(center.dx - 14, y), 1.6, fill..style = PaintingStyle.fill);
      canvas.drawCircle(Offset(center.dx + 14, y), 1.6, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _IslamicFramePainter oldDelegate) =>
      oldDelegate.color != color;
}
