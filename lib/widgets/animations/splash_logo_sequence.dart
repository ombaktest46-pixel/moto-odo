import 'dart:async';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class SplashLogoSequence extends StatefulWidget {
  const SplashLogoSequence({
    super.key,
    required this.reduceMotion,
    required this.logo,
    required this.wordmark,
  });

  final bool reduceMotion;
  final Widget logo;
  final Widget wordmark;

  @override
  State<SplashLogoSequence> createState() => _SplashLogoSequenceState();
}

class _SplashLogoSequenceState extends State<SplashLogoSequence>
    with TickerProviderStateMixin {
  late final AnimationController _logoController;
  late final AnimationController _textController;
  late final Animation<double> _logoCurved;
  late final Animation<double> _textCurved;
  Timer? _delayTimer;
  bool _started = false;
  bool _effectiveReduce = false;

  @override
  void initState() {
    super.initState();
    _logoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      value: widget.reduceMotion ? 1.0 : 0.0,
    );
    _textController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: widget.reduceMotion ? 1.0 : 0.0,
    );
    _logoCurved = CurvedAnimation(
      parent: _logoController,
      curve: Curves.fastOutSlowIn,
    );
    _textCurved = CurvedAnimation(
      parent: _textController,
      curve: Curves.fastOutSlowIn,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant SplashLogoSequence oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    _effectiveReduce = AppMotion.shouldReduce(
      context,
      userPreference: widget.reduceMotion,
    );
    if (_effectiveReduce) {
      _delayTimer?.cancel();
      _logoController.stop();
      _textController.stop();
      _logoController.value = 1.0;
      _textController.value = 1.0;
      _started = true;
    } else if (!_started) {
      _started = true;
      _logoController.forward().then((_) {
        if (!mounted || _effectiveReduce) return;
        _delayTimer = Timer(const Duration(milliseconds: 80), () {
          if (mounted && !_effectiveReduce) {
            _textController.forward();
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _logoController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_effectiveReduce) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          widget.logo,
          const SizedBox(height: 16.0),
          widget.wordmark,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AnimatedBuilder(
          animation: _logoCurved,
          builder: (BuildContext context, Widget? child) {
            final double v = _logoCurved.value.clamp(0.0, 1.0);
            return Opacity(
              opacity: v,
              child: Transform.scale(
                scale: 0.92 + 0.08 * v,
                child: child,
              ),
            );
          },
          child: widget.logo,
        ),
        const SizedBox(height: 16.0),
        AnimatedBuilder(
          animation: _textCurved,
          builder: (BuildContext context, Widget? child) {
            final double v = _textCurved.value.clamp(0.0, 1.0);
            return Opacity(
              opacity: v,
              child: Transform.translate(
                offset: Offset(0.0, (1.0 - v) * 12.0),
                child: child,
              ),
            );
          },
          child: widget.wordmark,
        ),
      ],
    );
  }
}
