import 'package:flutter/material.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';

class OdometerRollAnim extends StatelessWidget {
  const OdometerRollAnim({
    super.key,
    required this.targetKm,
    required this.reduceMotion,
    this.miles = false,
    this.decimals = 1,
    this.style = AppTypography.displayMedium,
    this.unitStyle,
  });

  final double targetKm;
  final bool reduceMotion;
  final bool miles;
  final int decimals;
  final TextStyle style;
  final TextStyle? unitStyle;

  @override
  Widget build(BuildContext context) {
    final bool effectiveReduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );
    final double displayTarget = miles ? targetKm * 0.621371 : targetKm;
    final String unitLabel = miles ? 'mi' : 'km';
    final TextStyle resolvedUnitStyle = unitStyle ??
        AppTypography.titleMedium.copyWith(
          color: AppColors.secondary,
          fontWeight: FontWeight.w500,
        );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: displayTarget),
      duration: effectiveReduceMotion ? Duration.zero : AppMotion.odometer,
      curve: Curves.fastOutSlowIn,
      builder: (BuildContext context, double value, Widget? _) {
        final String formatted = OdoFormatters.formatDecimal(
          value,
          decimals: decimals,
        );
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(text: formatted, style: style),
                TextSpan(text: ' $unitLabel', style: resolvedUnitStyle),
              ],
            ),
            maxLines: 1,
          ),
        );
      },
    );
  }
}
