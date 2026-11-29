import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import '../widgets/odo_empty_state.dart';
import '../widgets/odo_illustration_header.dart';
import '../widgets/odo_svg_icon.dart';
import '../widgets/route_canvas.dart';
import '../widgets/trip_route_thumbnail.dart';
import 'sheets/full_map_sheet.dart';
import 'sheets/trip_detail_sheet.dart';

enum _HistoryFilter {
  all,
  sevenDays,
  thirtyDays,
  customRange,
}

class HistoryTab extends StatefulWidget {
  const HistoryTab({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  _HistoryFilter _filter = _HistoryFilter.all;
  DateTimeRange? _customRange;
  bool _searchOpen = false;
  bool _mapVisible = true;
  final TextEditingController _searchCtrl = TextEditingController();

  /// Jika null, peta menampilkan "Semua Rute" pada filter aktif.
  /// Jika berisi ID perjalanan, peta memfokuskan pada rute perjalanan tersebut.
  String? _selectedTripId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<TripRecord> _filteredTrips(List<TripRecord> source) {
    final DateTime now = DateTime.now();
    final String query = _searchCtrl.text.trim().toLowerCase();

    return source.where((TripRecord trip) {
      final DateTime start = trip.startTime;
      switch (_filter) {
        case _HistoryFilter.all:
          break;
        case _HistoryFilter.sevenDays:
          if (now.difference(start).inDays > 7) return false;
          break;
        case _HistoryFilter.thirtyDays:
          if (now.difference(start).inDays > 30) return false;
          break;
        case _HistoryFilter.customRange:
          if (_customRange != null) {
            final DateTime from = DateTime(
              _customRange!.start.year,
              _customRange!.start.month,
              _customRange!.start.day,
            );
            final DateTime until = DateTime(
              _customRange!.end.year,
              _customRange!.end.month,
              _customRange!.end.day,
              23,
              59,
              59,
            );
            if (start.isBefore(from) || start.isAfter(until)) return false;
          }
          break;
      }

      if (query.isNotEmpty) {
        final String dateStr =
            OdoFormatters.formatTripDate(start).toLowerCase();
        final String kmStr =
            OdoFormatters.formatDecimal(trip.distanceKm, decimals: 2);
        final bool match = dateStr.contains(query) ||
            trip.title.toLowerCase().contains(query) ||
            trip.note.toLowerCase().contains(query) ||
            kmStr.contains(query);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _pickCustomDateRange() async {
    final DateTime now = DateTime.now();
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: _customRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 14)),
            end: now,
          ),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _filter = _HistoryFilter.customRange;
        _selectedTripId = null;
      });
    }
  }

  Future<void> _exportSelectedGpx(TripRecord? selected) async {
    if (selected == null) return;
    final String stamp =
        OdoFormatters.formatBackupTimestamp(selected.startTime);
    final SafSaveOutcome res = await widget.state.saveDocumentViaSaf(
      fileName: 'moto-odo-route-$stamp.gpx',
      mimeType: 'application/gpx+xml',
      content: widget.state.buildTripGpx(selected),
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

  Future<void> _openAddManualTripDialog() async {
    final TextEditingController kmCtrl = TextEditingController(text: '12,5');
    final TextEditingController minsCtrl = TextEditingController(text: '25');
    final TextEditingController titleCtrl = TextEditingController();

    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Catat Perjalanan Manual'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama rute (opsional)',
                  hintText: 'Mis. Perjalanan Kantor',
                ),
              ),
              const SizedBox(height: AppSpacing.s12),
              TextField(
                controller: kmCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Jarak tempuh (km)',
                ),
              ),
              const SizedBox(height: AppSpacing.s12),
              TextField(
                controller: minsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Durasi berkendara (menit)',
                ),
              ),
            ],
          ),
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
      final double? km = OdoFormatters.parseFlexibleDouble(kmCtrl.text);
      final int? mins = int.tryParse(minsCtrl.text.trim());
      if (km != null && km > 0 && mins != null && mins > 0) {
        final DateTime end = DateTime.now();
        final Duration dur = Duration(minutes: mins);
        await widget.state.addManualTrip(
          startTime: end.subtract(dur),
          duration: dur,
          distanceKm: km,
          title: titleCtrl.text,
        );
      }
    }
  }

  Future<void> _confirmDeleteTrip(TripRecord trip) async {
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
      if (_selectedTripId == trip.id) {
        setState(() => _selectedTripId = null);
      }
      await widget.state.deleteTrip(trip.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perjalanan dihapus.')),
        );
      }
    }
  }

  String _formatCoordPair(List<double> pt) {
    if (pt.length < 2) return '—';
    return '${pt[1].toStringAsFixed(5)}, ${pt[0].toStringAsFixed(5)}';
  }

  String _formatShortDuration(Duration duration) {
    final int totalMins = duration.inMinutes;
    if (totalMins <= 0) {
      final int secs = duration.inSeconds;
      return secs > 0 ? '$secs dtk' : '—';
    }
    if (totalMins >= 60) {
      final int h = totalMins ~/ 60;
      final int m = totalMins % 60;
      return m > 0 ? '$h j $m m' : '$h j';
    }
    return '$totalMins m';
  }

  @override
  Widget build(BuildContext context) {
    final bool miles = widget.state.settings.useMiles;
    final List<TripRecord> allTrips = widget.state.trips;
    final List<TripRecord> visibleTrips = _filteredTrips(allTrips);
    final double totalHistoryMeters = allTrips.fold<double>(
      0.0,
      (double sum, TripRecord t) => sum + t.distanceMeters,
    );

    TripRecord? focusedTrip;
    if (_selectedTripId != null) {
      for (final TripRecord t in visibleTrips) {
        if (t.id == _selectedTripId) {
          focusedTrip = t;
          break;
        }
      }
    }

    final TripRecord? gpxTargetTrip =
        focusedTrip ?? (visibleTrips.isNotEmpty ? visibleTrips.first : null);

    // Kumpulan seluruh rute pada filter aktif (setiap trip adalah polyline TERPISAH)
    final List<MapRouteEntry> routeEntries = <MapRouteEntry>[];
    int totalGpsPointsInFilter = 0;
    int tripsWithGpsCount = 0;

    for (final TripRecord trip in visibleTrips) {
      if (trip.route.isNotEmpty) {
        tripsWithGpsCount++;
        totalGpsPointsInFilter += trip.route.length;
        routeEntries.add(
          MapRouteEntry(
            id: trip.id,
            points: RouteGeometrySimplifier.simplifyRoute(
              trip.route,
              tolerance: 0.00015,
              cacheKey: trip.id,
            ),
            selected: focusedTrip == null || focusedTrip.id == trip.id,
            distanceMeters: trip.distanceMeters,
            title: trip.title,
          ),
        );
      }
    }

    final String totalOdoText = OdoFormatters.formatDistanceKm(
      widget.state.totalKm,
      miles: miles,
      decimals: 1,
    );

    return OdoScrollPage(
      header: OdoIllustrationHeader(
        illustrationAsset: AssetRegistry.illustrationHistory,
        contentHeight: AppLayout.subHeaderHeight,
        title: 'Riwayat',
        subtitle:
            '${allTrips.length} perjalanan • ${OdoFormatters.formatDistance(totalHistoryMeters, miles: miles, decimals: 1)}',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            OdoIconButton(
              iconAsset:
                  _searchOpen ? AssetRegistry.genClose : AssetRegistry.genSearch,
              tooltip: _searchOpen ? 'Tutup pencarian' : 'Cari perjalanan',
              onPressed: () {
                setState(() {
                  _searchOpen = !_searchOpen;
                  if (!_searchOpen) _searchCtrl.clear();
                });
              },
            ),
            const SizedBox(width: 6.0),
            OdoIconButton(
              iconAsset: AssetRegistry.mapCanvas,
              tooltip: _mapVisible ? 'Tutup Peta' : 'Buka Peta',
              iconColor: _mapVisible ? AppColors.active : AppColors.secondary,
              onPressed: () => setState(() => _mapVisible = !_mapVisible),
            ),
            if (gpxTargetTrip != null) ...<Widget>[
              const SizedBox(width: 6.0),
              OdoIconButton(
                iconAsset: AssetRegistry.mapGpx,
                tooltip: 'Ekspor GPX perjalanan',
                iconColor: AppColors.info,
                onPressed: () => _exportSelectedGpx(gpxTargetTrip),
              ),
            ],
            const SizedBox(width: 6.0),
            OdoIconButton(
              iconAsset: AssetRegistry.genAdd,
              tooltip: 'Tambah perjalanan manual',
              iconColor: AppColors.active,
              onPressed: _openAddManualTripDialog,
            ),
          ],
        ),
      ),
      children: <Widget>[
        if (_searchOpen) ...<Widget>[
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Cari tanggal, nama rute, atau catatan…',
              prefixIcon: const Padding(
                padding: EdgeInsets.all(12.0),
                child: OdoSvgIcon(
                  AssetRegistry.genSearch,
                  size: 18.0,
                  color: AppColors.muted,
                ),
              ),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () => setState(() => _searchCtrl.clear()),
                      icon: const OdoSvgIcon(
                        AssetRegistry.genClose,
                        size: 16.0,
                        color: AppColors.secondary,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: AppSpacing.s12),
        ],

        // Baris Filter Tanggal ("Semua" adalah default)
        Row(
          children: <Widget>[
            Expanded(
              child: Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: <Widget>[
                  _FilterPill(
                    label: 'Semua',
                    selected: _filter == _HistoryFilter.all,
                    onTap: () => setState(() {
                      _filter = _HistoryFilter.all;
                      _selectedTripId = null;
                    }),
                  ),
                  _FilterPill(
                    label: '7 Hari',
                    selected: _filter == _HistoryFilter.sevenDays,
                    onTap: () => setState(() {
                      _filter = _HistoryFilter.sevenDays;
                      _selectedTripId = null;
                    }),
                  ),
                  _FilterPill(
                    label: '30 Hari',
                    selected: _filter == _HistoryFilter.thirtyDays,
                    onTap: () => setState(() {
                      _filter = _HistoryFilter.thirtyDays;
                      _selectedTripId = null;
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.s8),
            Tooltip(
              message: 'Pilih rentang tanggal',
              child: Material(
                color: _filter == _HistoryFilter.customRange
                    ? AppColors.primary
                    : AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: AppRadius.smallBorder,
                  side: const BorderSide(color: AppColors.subtleBorder),
                ),
                child: InkWell(
                  onTap: _pickCustomDateRange,
                  borderRadius: AppRadius.smallBorder,
                  child: const SizedBox(
                    width: 44.0,
                    height: 38.0,
                    child: Center(
                      child: OdoSvgIcon(
                        AssetRegistry.statCalendar,
                        size: 18.0,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s12),

        // Banner ringkas perlindungan Total Odometer permanen
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: 9.0,
          ),
          decoration: AppDecorations.surfaceTile(
            borderRadius: AppRadius.tileBorder,
          ),
          child: Row(
            children: <Widget>[
              const OdoSvgIcon(
                AssetRegistry.genInfo,
                size: 16.0,
                color: AppColors.secondary,
              ),
              const SizedBox(width: AppSpacing.s8),
              Expanded(
                child: Text(
                  'Total odometer $totalOdoText tersimpan terpisah dan tidak berkurang saat riwayat dihapus.',
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s12),

        if (visibleTrips.isEmpty)
          Container(
            decoration: AppDecorations.glassPanel(),
            child: OdoEmptyState(
              stateKey: 'no_trips',
              onAction: () {
                widget.state.selectTab(0);
                widget.state.startTracking();
              },
            ),
          )
        else ...<Widget>[
          // Peta Semua Perjalanan (atau Rute Trip Terpilih)
          if (_mapVisible) ...<Widget>[
            if (focusedTrip != null && focusedTrip.route.isEmpty)
              Container(
                height: 156.0,
                padding: const EdgeInsets.all(AppSpacing.s16),
                decoration: AppDecorations.surfaceTile(
                  fillColor: Map2DColors.navyBackground,
                  borderRadius: AppRadius.panelBorder,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const OdoSvgIcon(
                      AssetRegistry.trackGpsOff,
                      size: 24.0,
                      color: AppColors.muted,
                    ),
                    const SizedBox(height: 6.0),
                    Text(
                      'Rute tidak tersedia',
                      style: AppTypography.titleMedium.copyWith(
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      'Perjalanan ini tidak memiliki titik koordinat GPS.',
                      style: AppTypography.labelSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8.0),
                    InkWell(
                      onTap: () => setState(() => _selectedTripId = null),
                      borderRadius: AppRadius.pillBorder,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12.0,
                          vertical: 5.0,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Text(
                          'Kembali ke Semua Rute',
                          style: AppTypography.labelSmall.copyWith(
                            color: AppColors.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              RouteCanvas(
                points: focusedTrip != null
                    ? focusedTrip.route
                    : const <List<double>>[],
                multiRoutes: focusedTrip == null ? routeEntries : null,
                selectedRouteId: focusedTrip?.id,
                onShowAllRoutes: () => setState(() => _selectedTripId = null),
                height: 214.0,
                interactive: true,
                fitPaddingPx: focusedTrip != null ? 40.0 : 36.0,
                fitPaddingFraction: focusedTrip != null ? 0.18 : 0.20,
                emptyTitle: 'Rute tidak tersedia',
                emptySubtitle:
                    'Belum ada koordinat GPS pada filter perjalanan ini.',
                distanceBadgeText: focusedTrip != null
                    ? OdoFormatters.formatDistance(
                        focusedTrip.distanceMeters,
                        miles: miles,
                        decimals: 2,
                      )
                    : null,
                fallbackCenterLon: widget.state.lastLon,
                fallbackCenterLat: widget.state.lastLat,
                onExpandFullMap: () => showFullMapSheet(
                  context,
                  state: widget.state,
                  customRoute: focusedTrip?.route,
                  multiRoutes: focusedTrip == null ? routeEntries : null,
                  title: focusedTrip != null
                      ? (focusedTrip.title.isNotEmpty
                          ? focusedTrip.title
                          : OdoFormatters.formatTripDate(
                              focusedTrip.startTime,
                            ))
                      : 'Semua Rute Perjalanan',
                  subtitle: focusedTrip != null
                      ? OdoFormatters.formatDistance(
                          focusedTrip.distanceMeters,
                          miles: miles,
                          decimals: 2,
                        )
                      : '${visibleTrips.length} perjalanan • $totalGpsPointsInFilter titik GPS',
                ),
              ),
            const SizedBox(height: AppSpacing.s8),

            // Ringkasan Koordinat Awal/Akhir (Trip Terpilih) atau Ringkasan Gabungan (Semua Rute)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: 8.0,
              ),
              decoration: AppDecorations.surfaceTile(
                borderRadius: AppRadius.tileBorder,
              ),
              child: focusedTrip == null
                  ? Row(
                      children: <Widget>[
                        const OdoSvgIcon(
                          AssetRegistry.mapLayers,
                          size: 15.0,
                          color: AppColors.active,
                        ),
                        const SizedBox(width: 8.0),
                        Expanded(
                          child: Text(
                            'Semua Rute: ${visibleTrips.length} perjalanan ($tripsWithGpsCount rute • $totalGpsPointsInFilter titik GPS)',
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() => _mapVisible = false),
                          borderRadius: AppRadius.smallBorder,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.0,
                              vertical: 2.0,
                            ),
                            child: Text(
                              'Tutup Peta',
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.active,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                focusedTrip.route.isNotEmpty
                                    ? 'Awal: ${_formatCoordPair(focusedTrip.route.first)}  •  Akhir: ${_formatCoordPair(focusedTrip.route.last)} (${focusedTrip.route.length} titik GPS)'
                                    : 'Rute tidak tersedia (0 titik GPS)',
                                style: AppTypography.labelSmall.copyWith(
                                  color: AppColors.secondary,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8.0),
                            InkWell(
                              onTap: () =>
                                  setState(() => _selectedTripId = null),
                              borderRadius: AppRadius.pillBorder,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9.0,
                                  vertical: 4.0,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surface2,
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: AppColors.subtleBorder,
                                  ),
                                ),
                                child: Text(
                                  'Semua Rute',
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.active,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.s16),
          ] else ...<Widget>[
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _mapVisible = true),
                icon: const OdoSvgIcon(
                  AssetRegistry.mapCanvas,
                  size: 16.0,
                  color: AppColors.active,
                ),
                label: Text(
                  'Buka Peta (${visibleTrips.length} perjalanan • $totalGpsPointsInFilter titik GPS)',
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.text,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
          ],

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              const Text('Terbaru', style: AppTypography.titleMedium),
              Flexible(
                child: Text(
                  'Ketuk untuk pilih peta • Tahan/Ikon untuk detail',
                  style: AppTypography.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s8),

          // Daftar Kartu Riwayat dengan ListView.separated (lazy builder)
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: visibleTrips.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(height: AppSpacing.s8),
            itemBuilder: (BuildContext context, int i) {
              final TripRecord trip = visibleTrips[i];
              final bool isSelected = trip.id == _selectedTripId;
              final bool hasCoords = trip.route.isNotEmpty;

              final String durationStr = _formatShortDuration(trip.duration);
              final String avgStr = trip.avgSpeedKmh > 0
                  ? OdoFormatters.formatSpeed(trip.avgSpeedKmh, miles: miles)
                  : '—';
              final String topStr = trip.topSpeedKmh > 0
                  ? OdoFormatters.formatSpeed(trip.topSpeedKmh, miles: miles)
                  : '—';

              return Container(
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.alpha(AppColors.primary, 0.22)
                      : AppColors.glassSurface,
                  borderRadius: AppRadius.panelBorder,
                  border: Border.all(
                    color: isSelected
                        ? AppColors.alpha(AppColors.active, 0.55)
                        : AppColors.subtleBorder,
                    width: isSelected ? 1.3 : 1.0,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: AppRadius.panelBorder,
                  child: InkWell(
                    borderRadius: AppRadius.panelBorder,
                    onTap: () {
                      setState(() {
                        if (_selectedTripId == trip.id) {
                          _selectedTripId = null;
                        } else {
                          _selectedTripId = trip.id;
                          _mapVisible = true;
                        }
                      });
                    },
                    onLongPress: () =>
                        showTripDetailSheet(context, widget.state, trip),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: <Widget>[
                              // Thumbnail Rute Asli 60x60 di kiri (CustomPainter + RepaintBoundary)
                              TripRouteThumbnail(
                                route: trip.route,
                                size: 60.0,
                                selected: isSelected,
                                cacheKey: 'thumb_${trip.id}',
                              ),
                              const SizedBox(width: AppSpacing.s12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      trip.title.isNotEmpty
                                          ? trip.title
                                          : OdoFormatters.formatTripDate(
                                              trip.startTime,
                                            ),
                                      style: AppTypography.titleMedium.copyWith(
                                        fontSize: 15.5,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2.0),
                                    Text(
                                      OdoFormatters.formatTimeRange(
                                        trip.startTime,
                                        trip.endTime,
                                      ),
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                    if (!hasCoords) ...<Widget>[
                                      const SizedBox(height: 3.0),
                                      Text(
                                        'Rute tidak tersedia',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          fontSize: 10.5,
                                          color: AppColors.warning,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.s8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: <Widget>[
                                  Text(
                                    OdoFormatters.formatDistance(
                                      trip.distanceMeters,
                                      miles: miles,
                                      decimals: 2,
                                    ),
                                    style: AppTypography.numericMedium.copyWith(
                                      fontSize: 16.0,
                                      color: AppColors.active,
                                    ),
                                  ),
                                  const SizedBox(height: 2.0),
                                  InkWell(
                                    onTap: () => _confirmDeleteTrip(trip),
                                    borderRadius: AppRadius.smallBorder,
                                    child: const Padding(
                                      padding: EdgeInsets.all(4.0),
                                      child: OdoSvgIcon(
                                        AssetRegistry.genDelete,
                                        size: 14.0,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.s8),
                          const Divider(height: 1.0),
                          const SizedBox(height: AppSpacing.s8),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.secondary,
                                      fontSize: 10.8,
                                    ),
                                    children: <InlineSpan>[
                                      const TextSpan(text: 'Durasi '),
                                      TextSpan(
                                        text: durationStr,
                                        style: const TextStyle(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const TextSpan(text: ' • Rata-rata '),
                                      TextSpan(
                                        text: avgStr,
                                        style: const TextStyle(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const TextSpan(text: ' • Maks '),
                                      TextSpan(
                                        text: topStr,
                                        style: const TextStyle(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6.0),
                              InkWell(
                                onTap: () => showTripDetailSheet(
                                  context,
                                  widget.state,
                                  trip,
                                ),
                                borderRadius: AppRadius.smallBorder,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6.0,
                                    vertical: 3.0,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Text(
                                        'Detail',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          color: AppColors.active,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 2.0),
                                      const OdoSvgIcon(
                                        AssetRegistry.genChevron,
                                        size: 13.0,
                                        color: AppColors.active,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.pillBorder,
        side: BorderSide(
          color: selected
              ? AppColors.alpha(AppColors.active, 0.4)
              : AppColors.subtleBorder,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: 9.0,
          ),
          child: Text(
            label,
            style: AppTypography.labelMedium.copyWith(
              color: selected ? AppColors.text : AppColors.secondary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
