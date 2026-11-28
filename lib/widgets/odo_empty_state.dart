import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/asset_registry.dart';
import '../theme/app_theme.dart';

class OdoEmptyState extends StatelessWidget {
  const OdoEmptyState({
    super.key,
    required this.stateKey,
    this.onAction,
    this.compact = false,
    this.overrideTitle,
    this.overrideBody,
  });

  final String stateKey;
  final VoidCallback? onAction;
  final bool compact;
  final String? overrideTitle;
  final String? overrideBody;

  static const Map<String, EmptyStateCopy> _fallbackCopy =
      <String, EmptyStateCopy>{
    'no_trips': EmptyStateCopy(
      key: 'no_trips',
      title: 'Belum ada perjalanan',
      body: 'Mulai pelacakan untuk mencatat rute pertama.',
      action: 'Mulai perjalanan',
    ),
    'no_statistics': EmptyStateCopy(
      key: 'no_statistics',
      title: 'Statistik belum tersedia',
      body: 'Ringkasan muncul setelah perjalanan tersimpan.',
    ),
    'gps_unavailable': EmptyStateCopy(
      key: 'gps_unavailable',
      title: 'Lokasi belum tersedia',
      body: 'Periksa izin lokasi dan pengaturan GPS.',
      action: 'Periksa izin',
    ),
    'no_fuel_logs': EmptyStateCopy(
      key: 'no_fuel_logs',
      title: 'Belum ada catatan BBM',
      body: 'Catat pengisian bensin untuk memantau konsumsi km/L.',
      action: 'Tambah isi BBM',
    ),
    'no_maintenance': EmptyStateCopy(
      key: 'no_maintenance',
      title: 'Jadwal servis kosong',
      body: 'Tambahkan pengingat ganti oli, CVT, atau kampas rem.',
      action: 'Tambah servis',
    ),
    'offline_map': EmptyStateCopy(
      key: 'offline_map',
      title: 'Peta sedang offline',
      body: 'Pelacakan GPS tetap aktif, namun tampilan peta butuh koneksi.',
      action: 'Coba lagi',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final String svgPath =
        AssetRegistry.emptyStateSvgByKey[stateKey] ?? AssetRegistry.emptyNoTrips;

    return FutureBuilder<Map<String, EmptyStateCopy>>(
      future: AssetRegistry.loadEmptyStateCopy(),
      builder: (
        BuildContext context,
        AsyncSnapshot<Map<String, EmptyStateCopy>> snapshot,
      ) {
        final EmptyStateCopy copy = snapshot.data?[stateKey] ??
            _fallbackCopy[stateKey] ??
            _fallbackCopy['no_trips']!;
        final String title = overrideTitle ?? copy.title;
        final String body = overrideBody ?? copy.body;

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: compact ? AppSpacing.s12 : AppSpacing.s20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SvgPicture.asset(
                svgPath,
                width: compact ? 64.0 : 88.0,
                height: compact ? 64.0 : 88.0,
              ),
              SizedBox(height: compact ? AppSpacing.s8 : AppSpacing.s12),
              Text(
                title,
                style: compact
                    ? AppTypography.titleMedium
                    : AppTypography.titleLarge.copyWith(fontSize: 18.0),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.s4),
              Text(
                body,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.secondary,
                ),
                textAlign: TextAlign.center,
              ),
              if (onAction != null && copy.action != null) ...<Widget>[
                const SizedBox(height: AppSpacing.s16),
                ElevatedButton(
                  onPressed: onAction,
                  child: Text(copy.action!),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
