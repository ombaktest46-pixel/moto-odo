import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/asset_registry.dart';
import '../theme/app_theme.dart';
import '../widgets/animations/odo_lottie_pulse.dart';
import '../widgets/animations/splash_logo_sequence.dart';
import '../widgets/animations/splash_reveal.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({
    super.key,
    this.reduceMotionPreference = false,
  });

  final bool reduceMotionPreference;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotionPreference,
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SplashReveal(
        reduceMotion: reduceMotion,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset(
              AssetRegistry.illustrationSplash,
              fit: BoxFit.cover,
              alignment: Alignment.center,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: <double>[0.0, 0.42, 0.78, 1.0],
                  colors: <Color>[
                    Color(0x520B1112),
                    Color(0x0D0B1112),
                    Color(0x400B1112),
                    Color(0xCC0B1112),
                  ],
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  const Spacer(flex: 2),
                  SizedBox(
                    height: 200.0,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        IgnorePointer(
                          child: Opacity(
                            opacity: 0.65,
                            child: SplashPulseLottie(
                              reduceMotion: reduceMotion,
                              size: 184.0,
                            ),
                          ),
                        ),
                        SplashLogoSequence(
                          reduceMotion: reduceMotion,
                          logo: SvgPicture.asset(
                            AssetRegistry.brandLogo,
                            width: 96.0,
                            height: 96.0,
                          ),
                          wordmark: Text(
                            'MOTO ODO',
                            style: AppTypography.wordmarkMoto.copyWith(
                              fontSize: 28.0,
                              letterSpacing: 2.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(flex: 6),
                  Container(
                    width: 88.0,
                    height: 4.0,
                    margin: const EdgeInsets.only(bottom: AppSpacing.s16),
                    decoration: BoxDecoration(
                      color: AppColors.alpha(AppColors.text, 0.85),
                      borderRadius: AppRadius.pillBorder,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
