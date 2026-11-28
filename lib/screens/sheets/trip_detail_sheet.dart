import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/app_state.dart';
import '../../core/asset_registry.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/odo_svg_icon.dart';
import '../../widgets/route_canvas.dart';
import 'full_map_sheet.dart';

Future<void> showTripDetailSheet(
  BuildContext context,
  AppState state,
  TripRecord trip,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    builder: (BuildContext ctx) => TripDetailSheet(
      state: state,
      initialTrip: trip,
    ),
  );
}

class TripDetailSheet extends StatefulWidget {
  const TripDetailSheet({
    super.key,
    required this.state,
    required this.initialTrip,
  });

  final AppState state;
  final TripRecord initialTrip;

  @override
  State<TripDetailSheet> createState() => _TripDetailSheetState();
}

class _TripDetailSheetState extends State<TripDetailSheet> {
  late TripRecord _trip;
  bool _expandedMap = false;
  double? _replayProgress;

  @override
  void initState() {
    super.initState();
    _trip = widget.initialTrip;
  }

  Future<void> _editTrip() async {
    final TextEditingController titleCtrl =
        TextEditingController(text: _trip.title);
    final TextEditingController noteCtrl =
        TextEditingController(text: _trip.note);

    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Ubah Catatan Perjalanan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Nama perjalanan',
                hintText: 'Mis. Komuter Pagi / Touring Lembang',
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
            TextField(
              controller: noteCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Catatan',
                hintText: 'Kondisi jalan, cuaca, atau konsumsi BBM',
              ),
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
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    if (save == true) {
      final TripRecord updated = _trip.copyWith(
        title: titleCtrl.text.trim(),
        note: noteCtrl.text.trim(),
      );
      await widget.state.updateTrip(updated);
      if (mounted) {
        setState(() => _trip = updated);
      }
    }
  }

  Future<void> _exportGpx() async {
    final String stamp = OdoFormatters.formatBackupTimestamp(_trip.startTime);
    final String gpx = widget.state.buildTripGpx(_trip);
    final SafSaveOutcome res = await widget.state.saveDocumentViaSaf(
      fileName: 'moto-odo-route-$stamp.gpx',
      mimeType: 'application/gpx+xml',
      content: gpx,
    );
    if (!mounted) return;
    if (res.saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Rute GPX disimpan: ${res.fileName ?? 'berhasil'}'),
        ),
      );
    } else if (!res.cancelled && res.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.errorMessage!)),
      );
    }
  }

  Future<void> _shareTrip() async {
    final bool miles = widget.state.settings.useMiles;
    final String summary =
        'MOTO ODO • ${_trip.title.isEmpty ? OdoFormatters.formatTripDate(_trip.startTime) : _trip.title}\n'
        'Jarak: ${OdoFormatters.formatDistance(_trip.distanceMeters, miles: miles, decimals: 2)}\n'
        'Durasi: ${OdoFormatters.formatDurationClock(_trip.duration)}\n'
        'Rata-rata: ${OdoFormatters.formatSpeed(_trip.avgSpeedKmh, miles: miles)} • '
        'Maks: ${OdoFormatters.formatSpeed(_trip.topSpeedKmh, miles: miles)}';
    await widget.state.shareText(
      title: 'Ringkasan Perjalanan MOTO ODO',
      text: summary,
    );
  }

  Future<void> _deleteTrip() async {
    final String odoPreserveStr = OdoFormatters.formatDistanceKm(
      widget.state.totalKm,
      miles: widget.state.settings.useMiles,
      decimals: 1,
    );
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Hapus Perjalanan?'),
        content: Text(
          'Riwayat perjalanan ini beserta rekaman rutenya akan dihapus permanen. '
          'Total odometer ($odoPreserveStr) tetap tersimpan terpisah dan tidak berkurang.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.state.deleteTrip(_trip.id);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perjalanan dihapus.')),
        );
      }
    }
  }

  String _formatCoord(List<double> pt) {
    if (pt.length < 2) return '—';
    return '${pt[1].toStringAsFixed(5)}, ${pt[0].toStringAsFixed(5)}';
  }

  @override
  Widget build(BuildContext context) {
    final bool miles = widget.state.settings.useMiles;
    final bool hasRoute = _trip.route.isNotEmpty;
    final String resolvedTitle = _trip.title.isEmpty
        ? OdoFormatters.formatTripDate(_trip.startTime)
        : _trip.title;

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
            Row(
              children: <Widget>[
                OdoIconButton(
                  iconAsset: AssetRegistry.navBack,
                  tooltip: 'Kembali',
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        resolvedTitle,
                        style: AppTypography.titleLarge.copyWith(fontSize: 18.0),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${OdoFormatters.formatTripDate(_trip.startTime)} • ${OdoFormatters.formatTimeRange(_trip.startTime, _trip.endTime)}',
                        style: AppTypography.labelMedium,
                      ),
                    ],
                  ),
                ),
                OdoIconButton(
                  iconAsset: AssetRegistry.mapCanvas,
                  tooltip: _expandedMap
                      ? 'Ukuran peta ringkas'
                      : 'Perluas kanvas peta',
                  iconColor:
                      _expandedMap ? AppColors.active : AppColors.secondary,
                  onPressed: () =>
                      setState(() => _expandedMap = !_expandedMap),
                ),
                const SizedBox(width: AppSpacing.s8),
                SvgPicture.asset(
                  AssetRegistry.brandLogoMonochrome,
                  width: 28.0,
                  height: 28.0,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s16),
            RouteCanvas(
              points: _trip.route,
              height: _expandedMap ? 284.0 : 196.0,
              interactive: true,
              emptyTitle: 'Rute tidak tersedia',
              emptySubtitle:
                  'Perjalanan ini dicatat tanpa titik koordinat GPS.',
              distanceBadgeText: hasRoute
                  ? OdoFormatters.formatDistance(
                      _trip.distanceMeters,
                      miles: miles,
                      decimals: 2,
                    )
                  : null,
              activeProgressFraction: _replayProgress,
              onExpandFullMap: hasRoute
                  ? () => showFullMapSheet(
                        context,
                        state: widget.state,
                        customRoute: _trip.route,
                        title: resolvedTitle,
                        subtitle:
                            '${OdoFormatters.formatDistance(_trip.distanceMeters, miles: miles, decimals: 2)} • ${OdoFormatters.formatDurationClock(_trip.duration)}',
                      )
                  : null,
            ),
            if (hasRoute) ...<Widget>[
              const SizedBox(height: AppSpacing.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: 6.0,
                ),
                decoration: AppDecorations.surfaceTile(
                  borderRadius: AppRadius.tileBorder,
                ),
                child: Text(
                  'Awal: ${_formatCoord(_trip.route.first)}  •  Akhir: ${_formatCoord(_trip.route.last)} (${_trip.route.length} titik GPS)',
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
            if (_trip.route.length >= 2) ...<Widget>[
              const SizedBox(height: AppSpacing.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: 6.0,
                ),
                decoration: AppDecorations.surfaceTile(
                  borderRadius: AppRadius.tileBorder,
                ),
                child: Row(
                  children: <Widget>[
                    const OdoSvgIcon(
                      AssetRegistry.trackPin,
                      size: 16.0,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 6.0),
                    Text(
                      'Replay Rute',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.0,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 7.0,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14.0,
                          ),
                        ),
                        child: Slider(
                          value: (_replayProgress ?? 1.0).clamp(0.0, 1.0),
                          onChanged: (double v) {
                            setState(() => _replayProgress = v);
                          },
                        ),
                      ),
                    ),
                    Text(
                      OdoFormatters.formatDistance(
                        _trip.distanceMeters * (_replayProgress ?? 1.0),
                        miles: miles,
                        decimals: 1,
                      ),
                      style: AppTypography.numericSmall.copyWith(
                        fontSize: 12.0,
                        color: AppColors.text,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.s12),
            Container(
              padding: const EdgeInsets.all(AppSpacing.s16),
              decoration: AppDecorations.surfaceTile(
                fillColor: AppColors.surface2,
                borderRadius: AppRadius.panelBorder,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _DetailMetric(
                      label: 'Jarak',
                      value: OdoFormatters.formatDistance(
                        _trip.distanceMeters,
                        miles: miles,
                        decimals: 2,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _DetailMetric(
                      label: 'Durasi',
                      value: OdoFormatters.formatDurationClock(_trip.duration),
                    ),
                  ),
                  Expanded(
                    child: _DetailMetric(
                      label: 'Rata-rata',
                      value: OdoFormatters.formatSpeed(
                        _trip.avgSpeedKmh,
                        miles: miles,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _DetailMetric(
                      label: 'Maksimum',
                      value: OdoFormatters.formatSpeed(
                        _trip.topSpeedKmh,
                        miles: miles,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_trip.note.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.s12),
              Container(
                padding: const EdgeInsets.all(AppSpacing.s12),
                decoration: AppDecorations.surfaceTile(),
                child: Text(
                  _trip.note,
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.s16),
            Wrap(
              spacing: AppSpacing.s8,
              runSpacing: AppSpacing.s8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: _editTrip,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genEdit,
                    size: 18.0,
                    color: AppColors.text,
                  ),
                  label: const Text('Ubah'),
                ),
                OutlinedButton.icon(
                  onPressed: _exportGpx,
                  icon: const OdoSvgIcon(
                    AssetRegistry.mapGpx,
                    size: 18.0,
                    color: AppColors.info,
                  ),
                  label: const Text('Ekspor GPX'),
                ),
                OutlinedButton.icon(
                  onPressed: _shareTrip,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genShare,
                    size: 18.0,
                    color: AppColors.active,
                  ),
                  label: const Text('Bagikan'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: BorderSide(
                      color: AppColors.alpha(AppColors.danger, 0.5),
                    ),
                  ),
                  onPressed: _deleteTrip,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genDelete,
                    size: 18.0,
                    color: AppColors.danger,
                  ),
                  label: const Text('Hapus'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailMetric extends StatelessWidget {
  const _DetailMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: AppTypography.labelSmall),
        const SizedBox(height: 4.0),
        Text(
          value,
          style: AppTypography.numericMedium.copyWith(fontSize: 15.0),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
