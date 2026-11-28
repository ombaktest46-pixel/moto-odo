import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class TrackingIndicator extends StatefulWidget {
  const TrackingIndicator({
    super.key,
    required this.active,
    required this.reduceMotion,
    this.size = 8.0,
  });

  final bool active;
  final bool reduceMotion;
  final double size;

  @override
  State<TrackingIndicator> createState() => _TrackingIndicatorState();
}

class _TrackingIndicatorState extends State<TrackingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _effectiveReduce = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant TrackingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    _effectiveReduce = AppMotion.shouldReduce(
      context,
      userPreference: widget.reduceMotion,
    );
    if (widget.active && !_effectiveReduce) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || _effectiveReduce) {
      return _dot(widget.active ? AppColors.active : AppColors.muted);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        final double eased = Curves.fastOutSlowIn.transform(_controller.value);
        final double alpha = 0.45 + (1.0 - 0.45) * eased;
        return _dot(AppColors.alpha(AppColors.active, alpha));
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
