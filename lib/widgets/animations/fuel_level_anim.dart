import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class FuelLevelAnim extends StatelessWidget {
  const FuelLevelAnim({
    super.key,
    required this.levelFraction,
    required this.reduceMotion,
    this.height = 10.0,
  });

  final double levelFraction;
  final bool reduceMotion;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bool effectiveReduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: levelFraction.clamp(0.0, 1.0)),
      duration: effectiveReduceMotion ? Duration.zero : AppMotion.fuel,
      curve: Curves.fastOutSlowIn,
      builder: (BuildContext context, double value, Widget? _) {
        final Color barColor = value <= 0.20
            ? AppColors.danger
            : (value <= 0.40 ? AppColors.accent : AppColors.active);
        return SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _FuelLevelPainter(
              fraction: value,
              barColor: barColor,
            ),
          ),
        );
      },
    );
  }
}

class _FuelLevelPainter extends CustomPainter {
  const _FuelLevelPainter({
    required this.fraction,
    required this.barColor,
  });

  final double fraction;
  final Color barColor;

  @override
  void paint(Canvas canvas, Size size) {
    const Radius radius = Radius.circular(8.0);
    final RRect bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      radius,
    );
    canvas.drawRRect(bgRect, Paint()..color = AppColors.surface2);
    if (fraction > 0.001) {
      canvas.save();
      canvas.clipRRect(bgRect);
      final double fillWidth = (size.width * fraction).clamp(0.0, size.width);
      final RRect fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(0.0, 0.0, fillWidth, size.height),
        radius,
      );
      canvas.drawRRect(fillRect, Paint()..color = barColor);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FuelLevelPainter oldDelegate) {
    return oldDelegate.fraction != fraction || oldDelegate.barColor != barColor;
  }
}
