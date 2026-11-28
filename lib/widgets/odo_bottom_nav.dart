import 'package:flutter/material.dart';
import '../core/asset_registry.dart';
import '../theme/app_theme.dart';
import 'odo_svg_icon.dart';

class OdoBottomNav extends StatelessWidget {
  const OdoBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.reduceMotion = false,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool reduceMotion;

  static const List<_NavItem> _items = <_NavItem>[
    _NavItem(asset: AssetRegistry.navHome, label: 'Dashboard'),
    _NavItem(asset: AssetRegistry.navHistory, label: 'Riwayat'),
    _NavItem(asset: AssetRegistry.navStatistics, label: 'Statistik'),
    _NavItem(asset: AssetRegistry.navSettings, label: 'Pengaturan'),
  ];

  @override
  Widget build(BuildContext context) {
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    final bool effectiveReduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: reduceMotion,
    );

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.subtleBorder, width: 1.0),
        ),
      ),
      padding: EdgeInsets.only(
        left: AppSpacing.s12,
        right: AppSpacing.s12,
        bottom: bottomInset,
      ),
      child: SizedBox(
        height: AppLayout.bottomNavHeight,
        child: Row(
          children: List<Widget>.generate(_items.length, (int index) {
            final _NavItem item = _items[index];
            final bool selected = index == currentIndex;
            return Expanded(
              child: Semantics(
                selected: selected,
                button: true,
                label: item.label,
                child: Tooltip(
                  message: item.label,
                  child: InkWell(
                    onTap: () => onTap(index),
                    borderRadius: AppRadius.pillBorder,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.minTouchTarget,
                        minWidth: AppSpacing.minTouchTarget,
                      ),
                      child: Center(
                        child: AnimatedContainer(
                          duration: effectiveReduceMotion
                              ? Duration.zero
                              : AppMotion.press,
                          curve: Curves.fastOutSlowIn,
                          width: selected ? 60.0 : 48.0,
                          height: 40.0,
                          decoration: BoxDecoration(
                            color: selected
                                ? AppColors.primary
                                : Colors.transparent,
                            borderRadius: AppRadius.pillBorder,
                          ),
                          child: Center(
                            child: OdoSvgIcon(
                              item.asset,
                              size: AppSpacing.iconSize,
                              color: selected
                                  ? AppColors.active
                                  : AppColors.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem({required this.asset, required this.label});

  final String asset;
  final String label;
}
