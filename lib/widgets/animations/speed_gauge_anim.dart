import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class SpeedGaugeAnim extends StatelessWidget {
  const SpeedGaugeAnim({
    super.key,
    required this.speedKmh,
    this.maxSpeedKmh = 120.0,
    this.alertSpeedKmh,
    this.reduceMotion = false,
    this.center,
    this.size = 240.0,
  });

  final double speedKmh;
  final double maxSpeedKmh;
  final double? alertSpeedKmh;
  final bool reduceMotion;
  final Widget? center;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bool effectiveReduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );
    final double safeMax = maxSpeedKmh <= 0 ? 120.0 : maxSpeedKmh;
    final double fraction = (speedKmh / safeMax).clamp(0.0, 1.0);
    final bool overAlert = alertSpeedKmh != null && speedKmh >= alertSpeedKmh!;
    final Color activeColor = overAlert
        ? AppColors.danger
        : (fraction > 0.75 ? AppColors.accent : AppColors.active);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: fraction * 240.0),
      duration: effectiveReduceMotion ? Duration.zero : AppMotion.gauge,
      curve: Curves.fastOutSlowIn,
      builder: (BuildContext context, double sweepDeg, Widget? child) {
        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(
                  painter: _SpeedGaugePainter(
                    sweepDegrees: sweepDeg,
                    activeColor: activeColor,
                  ),
                ),
              ),
              if (child != null) child,
            ],
          ),
        );
      },
      child: center,
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  const _SpeedGaugePainter({
    required this.sweepDegrees,
    required this.activeColor,
  });

  final double sweepDegrees;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    const double strokeWidth = 10.0;
    final double radius = math.min(size.width, size.height) / 2.0 - strokeWidth;
    if (radius <= 0) return;

    final Rect rect = Rect.fromCircle(
      center: Offset(size.width / 2.0, size.height / 2.0),
      radius: radius,
    );
    const double startRad = 150.0 * math.pi / 180.0;
    const double fullSweepRad = 240.0 * math.pi / 180.0;
    final double activeSweepRad =
        (sweepDegrees.clamp(0.0, 240.0)) * math.pi / 180.0;

    final Paint trackPaint = Paint()
      ..color = AppColors.surface2
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, startRad, fullSweepRad, false, trackPaint);

    if (activeSweepRad > 0.001) {
      final Paint activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startRad, activeSweepRad, false, activePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter oldDelegate) {
    return oldDelegate.sweepDegrees != sweepDegrees ||
        oldDelegate.activeColor != activeColor;
  }
}
