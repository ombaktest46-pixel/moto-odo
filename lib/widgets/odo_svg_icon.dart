import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../theme/app_theme.dart';

class OdoSvgIcon extends StatelessWidget {
  const OdoSvgIcon(
    this.assetPath, {
    super.key,
    this.size = AppSpacing.iconSize,
    this.color,
    this.semanticsLabel,
  });

  final String assetPath;
  final double size;
  final Color? color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      assetPath,
      width: size,
      height: size,
      semanticsLabel: semanticsLabel,
      colorFilter: color != null
          ? ColorFilter.mode(color!, BlendMode.srcIn)
          : null,
    );
  }
}

class OdoIconButton extends StatelessWidget {
  const OdoIconButton({
    super.key,
    required this.iconAsset,
    required this.tooltip,
    required this.onPressed,
    this.iconColor = AppColors.text,
    this.backgroundColor,
    this.size = 40.0,
  });

  final String iconAsset;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color iconColor;
  final Color? backgroundColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: backgroundColor ?? AppColors.alpha(AppColors.surface, 0.78),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.smallBorder,
            side: const BorderSide(color: AppColors.subtleBorder),
          ),
          child: InkWell(
            onTap: onPressed,
            borderRadius: AppRadius.smallBorder,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: AppSpacing.minTouchTarget,
                minHeight: AppSpacing.minTouchTarget,
              ),
              child: Center(
                child: SizedBox(
                  width: size,
                  height: size,
                  child: Center(
                    child: OdoSvgIcon(
                      iconAsset,
                      size: 20.0,
                      color: iconColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
