import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/app_state.dart';
import '../../core/asset_registry.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/odo_svg_icon.dart';

Future<void> showAppearanceSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => AppearanceSheet(state: state),
  );
}

Future<void> showTrackingSettingsSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => TrackingSettingsSheet(state: state),
  );
}

Future<void> showBackupSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => BackupSheet(state: state),
  );
}

Future<void> showAboutSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => AboutSheet(state: state),
  );
}

class AppearanceSheet extends StatelessWidget {
  const AppearanceSheet({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final AppSettingsData s = state.settings;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.88,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          builder: (BuildContext context, ScrollController scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(
                AppLayout.gutter,
                AppSpacing.s16,
                AppLayout.gutter,
                AppSpacing.s24,
              ),
              children: <Widget>[
                _SheetHeader(
                  title: 'Tampilan',
                  subtitle: 'Tema gelap, ikon adaptif, dan katalog aset v2.2',
                  onClose: () => Navigator.pop(context),
                ),
                const SizedBox(height: AppSpacing.s16),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.s12),
                  decoration: AppDecorations.surfaceTile(
                    borderRadius: AppRadius.panelBorder,
                  ),
                  child: Column(
                    children: <Widget>[
                      SwitchListTile(
                        secondary: const OdoSvgIcon(
                          AssetRegistry.genSun,
                          color: AppColors.accent,
                        ),
                        title: const Text('Kontras Siang Hari'),
                        subtitle: const Text(
                          'Pertegas garis tepi kartu untuk visibilitas bawah terik matahari',
                        ),
                        value: s.highContrast,
                        onChanged: (bool v) => state.updateSettings(
                          s.copyWith(highContrast: v),
                        ),
                      ),
                      const Divider(),
                      SwitchListTile(
                        secondary: const OdoSvgIcon(
                          AssetRegistry.genMoon,
                          color: AppColors.active,
                        ),
                        title: const Text('Kurangi Animasi'),
                        subtitle: const Text(
                          'Matikan transisi berulang dan animasi radar/pulse',
                        ),
                        value: s.reduceMotion,
                        onChanged: (bool v) => state.updateSettings(
                          s.copyWith(reduceMotion: v),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                const Text(
                  'Ikon Aplikasi & Adaptive Layer',
                  style: AppTypography.titleMedium,
                ),
                const SizedBox(height: AppSpacing.s8),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.s16),
                  decoration: AppDecorations.surfaceTile(
                    borderRadius: AppRadius.panelBorder,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: <Widget>[
                      _BrandPreviewTile(
                        label: 'App Icon',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14.0),
                          child: SvgPicture.asset(
                            AssetRegistry.brandAppIcon,
                            width: 56.0,
                            height: 56.0,
                          ),
                        ),
                      ),
                      _BrandPreviewTile(
                        label: 'Adaptive',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14.0),
                          child: SizedBox(
                            width: 56.0,
                            height: 56.0,
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                SvgPicture.asset(
                                  AssetRegistry.brandAdaptiveBackground,
                                  fit: BoxFit.cover,
                                ),
                                SvgPicture.asset(
                                  AssetRegistry.brandAdaptiveForeground,
                                  fit: BoxFit.contain,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      _BrandPreviewTile(
                        label: 'Monokrom',
                        child: Container(
                          width: 56.0,
                          height: 56.0,
                          padding: const EdgeInsets.all(8.0),
                          decoration: BoxDecoration(
                            color: AppColors.surface2,
                            borderRadius: BorderRadius.circular(14.0),
                          ),
                          child: SvgPicture.asset(
                            AssetRegistry.brandLogoMonochrome,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                const Text(
                  'Palet Warna Resmi (Design Tokens)',
                  style: AppTypography.titleMedium,
                ),
                const SizedBox(height: AppSpacing.s8),
                FutureBuilder<Map<String, Color>>(
                  future: AssetRegistry.loadColorPalette(),
                  builder: (
                    BuildContext context,
                    AsyncSnapshot<Map<String, Color>> snap,
                  ) {
                    final Map<String, Color> palette =
                        snap.data ?? const <String, Color>{};
                    return Wrap(
                      spacing: 8.0,
                      runSpacing: 8.0,
                      children: palette.entries.map((MapEntry<String, Color> e) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10.0,
                            vertical: 6.0,
                          ),
                          decoration: AppDecorations.surfaceTile(
                            borderRadius: AppRadius.smallBorder,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 14.0,
                                height: 14.0,
                                decoration: BoxDecoration(
                                  color: e.value,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.subtleBorder,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6.0),
                              Text(e.key, style: AppTypography.labelSmall),
                            ],
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.s16),
                const Text(
                  'Pratinjau Ilustrasi & Kontrak Token',
                  style: AppTypography.titleMedium,
                ),
                const SizedBox(height: AppSpacing.s8),
                SizedBox(
                  height: 76.0,
                  child: Row(
                    children: AssetRegistry.allIllustrations
                        .map((String imgPath) {
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3.0),
                          child: ClipRRect(
                            borderRadius: AppRadius.smallBorder,
                            child: Image.asset(
                              imgPath,
                              height: 76.0,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: AppSpacing.s8),
                FutureBuilder<Map<String, dynamic>>(
                  future: AssetRegistry.loadDesignTokens(),
                  builder: (
                    BuildContext context,
                    AsyncSnapshot<Map<String, dynamic>> tokenSnap,
                  ) {
                    final String ver =
                        tokenSnap.data?['version']?.toString() ?? '2.1';
                    final num touch =
                        tokenSnap.data?['minTouchDp'] as num? ?? 48;
                    return Text(
                      'Token v$ver • Target sentuh minimum ${touch.toInt()}dp • Tanpa blur runtime',
                      style: AppTypography.labelSmall,
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.s16),
                const Text(
                  'Galeri 63 Ikon Vektor Sistem',
                  style: AppTypography.titleMedium,
                ),
                const SizedBox(height: AppSpacing.s8),
                FutureBuilder<List<IconCatalogEntry>>(
                  future: AssetRegistry.loadIconCatalog(),
                  builder: (
                    BuildContext context,
                    AsyncSnapshot<List<IconCatalogEntry>> snap,
                  ) {
                    final List<IconCatalogEntry> icons =
                        snap.data ?? const <IconCatalogEntry>[];
                    if (icons.isEmpty) {
                      return const SizedBox(height: 48.0);
                    }
                    return Container(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      decoration: AppDecorations.surfaceTile(
                        borderRadius: AppRadius.panelBorder,
                      ),
                      child: Wrap(
                        spacing: 10.0,
                        runSpacing: 10.0,
                        children: icons.map((IconCatalogEntry entry) {
                          return Tooltip(
                            message: '${entry.category}/${entry.name}',
                            child: Container(
                              width: 38.0,
                              height: 38.0,
                              decoration: BoxDecoration(
                                color: AppColors.surface2,
                                borderRadius: AppRadius.smallBorder,
                              ),
                              child: Center(
                                child: OdoSvgIcon(
                                  entry.assetPath,
                                  size: 20.0,
                                  color: entry.defaultColor,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _BrandPreviewTile extends StatelessWidget {
  const _BrandPreviewTile({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        child,
        const SizedBox(height: 6.0),
        Text(label, style: AppTypography.labelSmall),
      ],
    );
  }
}

class TrackingSettingsSheet extends StatelessWidget {
  const TrackingSettingsSheet({super.key, required this.state});

  final AppState state;

  Future<void> _calibrateDialog(BuildContext context) async {
    final TextEditingController ctrl = TextEditingController(
      text: OdoFormatters.formatDecimal(state.totalKm, decimals: 1),
    );
    final double? newKm = await showDialog<double>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Kalibrasi Odometer (km)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Total jarak pada panel motor (km)',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              final double? parsed =
                  OdoFormatters.parseFlexibleDouble(ctrl.text);
              if (parsed != null && parsed >= 0) {
                Navigator.pop(ctx, parsed);
              }
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (newKm != null) {
      await state.calibrateOdometerKm(newKm);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Odometer dikalibrasi ke ${OdoFormatters.formatDistanceKm(newKm)}.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final AppSettingsData s = state.settings;
        final String unit = s.useMiles ? 'mph' : 'km/j';
        final double factor = s.useMiles ? 0.621371 : 1.0;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppLayout.gutter,
            AppSpacing.s16,
            AppLayout.gutter,
            MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _SheetHeader(
                  title: 'Pelacakan & GPS',
                  subtitle: 'Auto tracking, satuan jarak, dan kalibrasi',
                  onClose: () => Navigator.pop(context),
                ),
                const SizedBox(height: AppSpacing.s16),
                Container(
                  decoration: AppDecorations.surfaceTile(
                    borderRadius: AppRadius.panelBorder,
                  ),
                  child: Column(
                    children: <Widget>[
                      SwitchListTile(
                        secondary: const OdoSvgIcon(
                          AssetRegistry.trackGps,
                          color: AppColors.active,
                        ),
                        title: const Text('Auto Tracking'),
                        subtitle: const Text(
                          'Mulai perekaman latar belakang otomatis saat izin GPS aktif',
                        ),
                        value: s.autoTracking,
                        onChanged: (bool v) => state.toggleAutoTracking(v),
                      ),
                      const Divider(),
                      SwitchListTile(
                        secondary: const OdoSvgIcon(
                          AssetRegistry.genSun,
                          color: AppColors.secondary,
                        ),
                        title: const Text('Layar Tetap Menyala'),
                        subtitle: const Text(
                          'Cegah layar meredup saat mode berkendara aktif',
                        ),
                        value: s.keepScreenOn,
                        onChanged: (bool v) => state.updateSettings(
                          s.copyWith(keepScreenOn: v),
                        ),
                      ),
                      const Divider(),
                      SwitchListTile(
                        secondary: const OdoSvgIcon(
                          AssetRegistry.statSpeed,
                          color: AppColors.info,
                        ),
                        title: const Text('Satuan Imperial (Mil / mph)'),
                        subtitle: Text(
                          s.useMiles
                              ? 'Menampilkan mil dan mph'
                              : 'Menampilkan kilometer (km) dan km/j',
                        ),
                        value: s.useMiles,
                        onChanged: (bool v) =>
                            state.updateSettings(s.copyWith(useMiles: v)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s12),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.s16),
                  decoration: AppDecorations.surfaceTile(
                    borderRadius: AppRadius.panelBorder,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Peringatan Kecepatan: ${(s.speedAlertKmh * factor).round()} $unit',
                        style: AppTypography.titleMedium,
                      ),
                      Slider(
                        value: s.speedAlertKmh.clamp(30.0, 200.0),
                        min: 30.0,
                        max: 200.0,
                        divisions: 34,
                        onChanged: (double v) => state.updateSettings(
                          s.copyWith(speedAlertKmh: v),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s12),
                OutlinedButton.icon(
                  onPressed: () => _calibrateDialog(context),
                  icon: const OdoSvgIcon(
                    AssetRegistry.trackOdometer,
                    size: 20.0,
                    color: AppColors.active,
                  ),
                  label: Text(
                    'Kalibrasi Odometer (${OdoFormatters.formatDistanceKm(state.totalKm, miles: s.useMiles)})',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class BackupSheet extends StatefulWidget {
  const BackupSheet({super.key, required this.state});

  final AppState state;

  @override
  State<BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<BackupSheet> {
  bool _working = false;

  void _showNotification({required String message, bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.danger : AppColors.primary,
        content: Row(
          children: <Widget>[
            OdoSvgIcon(
              isError ? AssetRegistry.genClose : AssetRegistry.genCheck,
              size: 18.0,
              color: AppColors.text,
            ),
            const SizedBox(width: AppSpacing.s8),
            Expanded(
              child: Text(
                message,
                style: AppTypography.bodyMedium.copyWith(color: AppColors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleExportBackupJson() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final SafSaveOutcome outcome =
          await widget.state.exportBackupJsonViaSaf();
      if (outcome.saved) {
        _showNotification(
          message:
              'Cadangan JSON berhasil disimpan (${outcome.fileName ?? 'tersimpan'}).',
        );
      } else if (!outcome.cancelled) {
        _showNotification(
          message: outcome.errorMessage ?? 'Gagal mengekspor cadangan JSON.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _handleRestoreFromJson() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final SafPickOutcome picked = await widget.state.pickBackupJsonViaSaf();
      if (!picked.picked) {
        if (!picked.cancelled && picked.errorMessage != null) {
          _showNotification(message: picked.errorMessage!, isError: true);
        }
        return;
      }

      final BackupValidationResult validation =
          AppState.validateBackupJson(picked.content ?? '');
      if (!validation.isValid || validation.payload == null) {
        _showNotification(
          message:
              'Restore dibatalkan: ${validation.errorMessage ?? 'File JSON rusak.'}',
          isError: true,
        );
        return;
      }

      final ValidatedBackupPayload payload = validation.payload!;
      if (!mounted) return;
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('Konfirmasi Restore Data'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'File "${picked.fileName ?? 'backup.json'}" valid. Seluruh data lokal saat ini akan ditimpa dengan rincian berikut:',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: AppSpacing.s12),
              _RestoreSummaryRow(
                label: 'Total Odometer',
                value: OdoFormatters.formatDistance(
                  payload.totalOdometerMeters,
                ),
              ),
              _RestoreSummaryRow(
                label: 'Riwayat Perjalanan',
                value: '${payload.trips.length} perjalanan',
              ),
              _RestoreSummaryRow(
                label: 'Item Perawatan',
                value: '${payload.maintenance.length} komponen',
              ),
              _RestoreSummaryRow(
                label: 'Catatan BBM',
                value: '${payload.fuelLogs.length} catatan',
              ),
              _RestoreSummaryRow(
                label: 'Waktu Cadangan',
                value: payload.exportedAtIso,
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Timpa & Pulihkan'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      final bool ok = await widget.state.applyValidatedBackup(payload);
      if (ok) {
        _showNotification(
          message:
              'Data berhasil dipulihkan (${payload.trips.length} perjalanan dimuat ulang).',
        );
      } else {
        _showNotification(
          message: 'Gagal menerapkan data cadangan.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _handleExportCsv() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final String stamp = OdoFormatters.formatBackupTimestamp(DateTime.now());
      final SafSaveOutcome res = await widget.state.saveDocumentViaSaf(
        fileName: 'moto-odo-trips-$stamp.csv',
        mimeType: 'text/csv',
        content: widget.state.buildTripsCsv(),
      );
      if (res.saved) {
        _showNotification(
          message: 'Laporan CSV berhasil disimpan (${res.fileName}).',
        );
      } else if (!res.cancelled && res.errorMessage != null) {
        _showNotification(message: res.errorMessage!, isError: true);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _handleResetAll() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Reset Seluruh Data?'),
        content: const Text(
          'Semua riwayat perjalanan, pembacaan odometer, catatan BBM, dan pengingat servis akan dikosongkan. Pastikan Anda sudah mengekspor cadangan JSON.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset Permanen'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.state.resetAllData();
      _showNotification(message: 'Seluruh data aplikasi telah direset.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (BuildContext context, Widget? _) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppLayout.gutter,
            AppSpacing.s16,
            AppLayout.gutter,
            MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _SheetHeader(
                  title: 'Data & Backup',
                  subtitle:
                      'Cadangkan atau pulihkan data secara offline (Android SAF)',
                  onClose: () => Navigator.pop(context),
                ),
                const SizedBox(height: AppSpacing.s16),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.s16),
                  decoration: AppDecorations.glassPanel(),
                  child: Row(
                    children: <Widget>[
                      const OdoSvgIcon(
                        AssetRegistry.genBackup,
                        size: 24.0,
                        color: AppColors.active,
                      ),
                      const SizedBox(width: AppSpacing.s12),
                      Expanded(
                        child: Text(
                          '${OdoFormatters.formatDistanceKm(widget.state.totalKm)} • '
                          '${widget.state.trips.length} perjalanan • '
                          '${widget.state.fuelLogs.length} log BBM',
                          style: AppTypography.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                ElevatedButton.icon(
                  onPressed: _working ? null : _handleExportBackupJson,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genDownload,
                    size: 20.0,
                    color: AppColors.text,
                  ),
                  label: const Text('Export Backup (JSON)'),
                ),
                const SizedBox(height: AppSpacing.s8),
                OutlinedButton.icon(
                  onPressed: _working ? null : _handleRestoreFromJson,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genUpload,
                    size: 20.0,
                    color: AppColors.active,
                  ),
                  label: const Text('Restore dari JSON'),
                ),
                const SizedBox(height: AppSpacing.s8),
                OutlinedButton.icon(
                  onPressed: _working ? null : _handleExportCsv,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genExport,
                    size: 20.0,
                    color: AppColors.info,
                  ),
                  label: const Text('Ekspor Ringkasan Perjalanan (CSV)'),
                ),
                const SizedBox(height: AppSpacing.s16),
                const Divider(),
                const SizedBox(height: AppSpacing.s12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: BorderSide(
                      color: AppColors.alpha(AppColors.danger, 0.45),
                    ),
                  ),
                  onPressed: _working ? null : _handleResetAll,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genDelete,
                    size: 20.0,
                    color: AppColors.danger,
                  ),
                  label: const Text('Reset Seluruh Data Aplikasi'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RestoreSummaryRow extends StatelessWidget {
  const _RestoreSummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: AppTypography.labelMedium),
          Flexible(
            child: Text(
              value,
              style: AppTypography.labelMedium.copyWith(color: AppColors.text),
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class AboutSheet extends StatelessWidget {
  const AboutSheet({super.key, required this.state});

  final AppState state;

  Future<void> _openFontLicense(
    BuildContext context, {
    required bool manrope,
  }) async {
    final String licenseText =
        await AssetRegistry.loadFontLicense(manrope: manrope);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(manrope ? 'Lisensi SIL OFL — Manrope' : 'Lisensi SIL OFL — Inter'),
        content: SizedBox(
          width: double.maxFinite,
          height: 320.0,
          child: SingleChildScrollView(
            child: Text(
              licenseText,
              style: AppTypography.labelSmall.copyWith(
                color: AppColors.secondary,
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppLayout.gutter,
        AppSpacing.s16,
        AppLayout.gutter,
        AppSpacing.s24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SheetHeader(
              title: 'Tentang',
              subtitle: 'Informasi aplikasi, paket aset, dan lisensi font',
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: AppSpacing.s16),
            Container(
              padding: const EdgeInsets.all(AppSpacing.s20),
              decoration: AppDecorations.glassPanel(),
              child: Column(
                children: <Widget>[
                  SvgPicture.asset(
                    AssetRegistry.brandWordmarkHorizontal,
                    height: 56.0,
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  const Text(
                    'Versi Aplikasi 2.2.0 • Offline-First Telemetry',
                    style: AppTypography.labelMedium,
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  FutureBuilder<Map<String, dynamic>>(
                    future: AssetRegistry.loadManifest(),
                    builder: (
                      BuildContext context,
                      AsyncSnapshot<Map<String, dynamic>> snap,
                    ) {
                      final int trackedFiles =
                          (snap.data?['files'] as List<dynamic>?)?.length ?? 0;
                      return Text(
                        'Paket Aset v2.2 • 63 Ikon SVG • $trackedFiles entri terverifikasi SHA-256',
                        style: AppTypography.labelSmall,
                        textAlign: TextAlign.center,
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
            Container(
              padding: const EdgeInsets.all(AppSpacing.s16),
              decoration: AppDecorations.surfaceTile(
                borderRadius: AppRadius.panelBorder,
              ),
              child: const Text(
                'Seluruh koordinat GPS, odometer, catatan servis, dan riwayat BBM disimpan murni secara lokal di perangkat Anda tanpa server eksternal.',
                style: AppTypography.bodyMedium,
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _openFontLicense(context, manrope: false),
                    child: const Text('Lisensi Font Inter'),
                  ),
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _openFontLicense(context, manrope: true),
                    child: const Text('Lisensi Font Manrope'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.title,
    required this.subtitle,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        OdoIconButton(
          iconAsset: AssetRegistry.navBack,
          tooltip: 'Kembali',
          onPressed: onClose,
        ),
        const SizedBox(width: AppSpacing.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: AppTypography.titleLarge),
              Text(subtitle, style: AppTypography.labelMedium),
            ],
          ),
        ),
      ],
    );
  }
}
