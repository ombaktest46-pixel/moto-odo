import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../../core/asset_registry.dart';
import '../../theme/app_theme.dart';

class SplashPulseLottie extends StatelessWidget {
  const SplashPulseLottie({
    super.key,
    this.reduceMotion = false,
    this.size = 156.0,
  });

  final bool reduceMotion;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bool effectiveReduce = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );
    if (effectiveReduce) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Container(
            width: size * 0.68,
            height: size * 0.68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.alpha(AppColors.active, 0.25),
                width: 1.5,
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Lottie.asset(
        AssetRegistry.lottieSplashPulse,
        width: size,
        height: size,
        fit: BoxFit.contain,
        repeat: true,
        animate: true,
      ),
    );
  }
}

class CockpitRadarLottie extends StatelessWidget {
  const CockpitRadarLottie({
    super.key,
    required this.active,
    this.reduceMotion = false,
    this.size = 32.0,
  });

  final bool active;
  final bool reduceMotion;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bool effectiveReduce = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );
    if (!active || effectiveReduce) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Container(
            width: size * 0.34,
            height: size * 0.34,
            decoration: BoxDecoration(
              color: active ? AppColors.active : AppColors.muted,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Lottie.asset(
        AssetRegistry.lottieCockpitRadar,
        width: size,
        height: size,
        fit: BoxFit.contain,
        repeat: true,
        animate: true,
      ),
    );
  }
}
