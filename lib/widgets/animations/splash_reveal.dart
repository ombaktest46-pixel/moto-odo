import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class SplashReveal extends StatefulWidget {
  const SplashReveal({
    super.key,
    required this.reduceMotion,
    required this.child,
  });

  final bool reduceMotion;
  final Widget child;

  @override
  State<SplashReveal> createState() => _SplashRevealState();
}

class _SplashRevealState extends State<SplashReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;
  bool _effectiveReduce = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.splash,
      value: widget.reduceMotion ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.fastOutSlowIn,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant SplashReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    _effectiveReduce = AppMotion.shouldReduce(
      context,
      userPreference: widget.reduceMotion,
    );
    if (_effectiveReduce) {
      _controller.stop();
      _controller.value = 1.0;
    } else if (_controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_effectiveReduce) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _curved,
      builder: (BuildContext context, Widget? child) {
        final double v = _curved.value.clamp(0.0, 1.0);
        final double scale = 0.98 + 0.02 * v;
        return Opacity(
          opacity: v,
          child: Transform.scale(
            scale: scale,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
