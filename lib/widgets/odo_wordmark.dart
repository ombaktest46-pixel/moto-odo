import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/asset_registry.dart';
import '../theme/app_theme.dart';

class OdoWordmark extends StatelessWidget {
  const OdoWordmark({
    super.key,
    this.logoSize = 64.0,
    this.horizontal = false,
    this.monochrome = false,
    this.fontSize = 24.0,
  });

  final double logoSize;
  final bool horizontal;
  final bool monochrome;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final Widget symbol = SvgPicture.asset(
      monochrome ? AssetRegistry.brandLogoMonochrome : AssetRegistry.brandLogo,
      width: logoSize,
      height: logoSize,
    );
    final Widget textLockup = Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: 'MOTO ',
            style: AppTypography.wordmarkMoto.copyWith(fontSize: fontSize),
          ),
          TextSpan(
            text: 'ODO',
            style: AppTypography.wordmarkOdo.copyWith(
              fontSize: fontSize,
              color: monochrome ? AppColors.text : AppColors.active,
            ),
          ),
        ],
      ),
    );

    if (horizontal) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          symbol,
          const SizedBox(width: AppSpacing.s12),
          textLockup,
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        symbol,
        const SizedBox(height: AppSpacing.s8),
        textLockup,
      ],
    );
  }
}
