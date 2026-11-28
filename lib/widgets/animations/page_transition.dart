import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class OdoPageTransition extends StatelessWidget {
  const OdoPageTransition({
    super.key,
    required this.currentIndex,
    required this.reduceMotion,
    required this.child,
  });

  final int currentIndex;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool effectiveReduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );

    return AnimatedSwitcher(
      duration: effectiveReduceMotion ? Duration.zero : AppMotion.page,
      switchInCurve: Curves.fastOutSlowIn,
      switchOutCurve: Curves.fastOutSlowIn,
      transitionBuilder: (Widget widget, Animation<double> animation) {
        return FadeTransition(
          opacity: animation,
          child: widget,
        );
      },
      child: KeyedSubtree(
        key: ValueKey<int>(currentIndex),
        child: child,
      ),
    );
  }
}
