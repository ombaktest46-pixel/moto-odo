import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../theme/app_theme.dart';
import '../widgets/odo_illustration_header.dart';
import '../widgets/odo_svg_icon.dart';
import 'sheets/fuel_sheet.dart';
import 'sheets/maintenance_sheet.dart';
import 'sheets/settings_sheets.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final List<_SettingsRowConfig> rows = <_SettingsRowConfig>[
      _SettingsRowConfig(
        iconAsset: AssetRegistry.genMoon,
        title: 'Tampilan',
        subtitle: 'Tema, ikon, dan ilustrasi',
        onTap: () => showAppearanceSheet(context, state),
      ),
      _SettingsRowConfig(
        iconAsset: AssetRegistry.trackGps,
        title: 'Pelacakan & GPS',
        subtitle: 'Auto tracking dan akurasi',
        onTap: () => showTrackingSettingsSheet(context, state),
      ),
      _SettingsRowConfig(
        iconAsset: AssetRegistry.maintService,
        title: 'Perawatan',
        subtitle: 'Interval servis dan pengingat',
        onTap: () => showMaintenanceSheet(context, state),
      ),
      _SettingsRowConfig(
        iconAsset: AssetRegistry.fuelPump,
        title: 'Bensin & Konsumsi',
        subtitle: 'Harga, efisiensi, dan estimasi',
        onTap: () => showFuelSheet(context, state),
      ),
      _SettingsRowConfig(
        iconAsset: AssetRegistry.genBackup,
        title: 'Data & Backup',
        subtitle: 'Ekspor, impor, dan reset',
        onTap: () => showBackupSheet(context, state),
      ),
      _SettingsRowConfig(
        iconAsset: AssetRegistry.genInfo,
        title: 'Tentang',
        subtitle: 'Versi aplikasi dan kredit',
        onTap: () => showAboutSheet(context, state),
      ),
    ];

    return OdoScrollPage(
      header: const OdoIllustrationHeader(
        illustrationAsset: AssetRegistry.illustrationSettings,
        contentHeight: AppLayout.subHeaderHeight,
        title: 'Pengaturan',
        subtitle: 'Kelola aplikasi',
      ),
      children: <Widget>[
        Container(
          decoration: AppDecorations.glassPanel(),
          child: Column(
            children: List<Widget>.generate(rows.length, (int i) {
              final _SettingsRowConfig row = rows[i];
              final BorderRadius radius = i == 0
                  ? const BorderRadius.vertical(
                      top: Radius.circular(AppRadius.panel),
                    )
                  : (i == rows.length - 1
                      ? const BorderRadius.vertical(
                          bottom: Radius.circular(AppRadius.panel),
                        )
                      : BorderRadius.zero);

              return Column(
                children: <Widget>[
                  if (i > 0) const Divider(indent: 56.0),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: row.onTap,
                      borderRadius: radius,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppLayout.settingsRowMinHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s16,
                            vertical: AppSpacing.s12,
                          ),
                          child: Row(
                            children: <Widget>[
                              OdoSvgIcon(
                                row.iconAsset,
                                size: AppSpacing.iconSize,
                                color: AppColors.text,
                              ),
                              const SizedBox(width: AppSpacing.s16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      row.title,
                                      style: AppTypography.titleMedium,
                                    ),
                                    const SizedBox(height: 2.0),
                                    Text(
                                      row.subtitle,
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.s8),
                              const OdoSvgIcon(
                                AssetRegistry.genChevron,
                                size: 18.0,
                                color: AppColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _SettingsRowConfig {
  const _SettingsRowConfig({
    required this.iconAsset,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String iconAsset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}
