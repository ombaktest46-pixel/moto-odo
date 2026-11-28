import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class ServiceAlertPulse extends StatefulWidget {
  const ServiceAlertPulse({
    super.key,
    required this.urgent,
    required this.reduceMotion,
    this.size = 8.0,
  });

  final bool urgent;
  final bool reduceMotion;
  final double size;

  @override
  State<ServiceAlertPulse> createState() => _ServiceAlertPulseState();
}

class _ServiceAlertPulseState extends State<ServiceAlertPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _effectiveReduce = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant ServiceAlertPulse oldWidget) {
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
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color baseColor =
        widget.urgent ? AppColors.danger : AppColors.warning;
    if (_effectiveReduce) {
      return _dot(baseColor);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        final double eased = Curves.fastOutSlowIn.transform(_controller.value);
        final double alpha = 0.35 + (1.0 - 0.35) * eased;
        return _dot(AppColors.alpha(baseColor, alpha));
      },
    );
  }

  Widget _dot(Color color) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
    );
  }
}
