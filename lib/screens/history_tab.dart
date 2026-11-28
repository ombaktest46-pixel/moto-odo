import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import '../widgets/odo_empty_state.dart';
import '../widgets/odo_illustration_header.dart';
import '../widgets/odo_svg_icon.dart';
import '../widgets/route_canvas.dart';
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
  final TextEditingController _searchCtrl = TextEditingController();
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

  @override
  Widget build(BuildContext context) {
    final bool miles = widget.state.settings.useMiles;
    final List<TripRecord> allTrips = widget.state.trips;
    final List<TripRecord> visibleTrips = _filteredTrips(allTrips);
    final double totalHistoryMeters = allTrips.fold<double>(
      0.0,
      (double sum, TripRecord t) => sum + t.distanceMeters,
    );

    TripRecord? selectedTrip;
    if (visibleTrips.isNotEmpty) {
      for (final TripRecord t in visibleTrips) {
        if (t.id == _selectedTripId) {
          selectedTrip = t;
          break;
        }
      }
      selectedTrip ??= visibleTrips.first;
    }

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
            if (selectedTrip != null) ...<Widget>[
              const SizedBox(width: 6.0),
              OdoIconButton(
                iconAsset: AssetRegistry.mapGpx,
                tooltip: 'Ekspor GPX perjalanan terpilih',
                iconColor: AppColors.info,
                onPressed: () => _exportSelectedGpx(selectedTrip),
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
                    onTap: () => setState(() => _filter = _HistoryFilter.all),
                  ),
                  _FilterPill(
                    label: '7 Hari',
                    selected: _filter == _HistoryFilter.sevenDays,
                    onTap: () =>
                        setState(() => _filter = _HistoryFilter.sevenDays),
                  ),
                  _FilterPill(
                    label: '30 Hari',
                    selected: _filter == _HistoryFilter.thirtyDays,
                    onTap: () =>
                        setState(() => _filter = _HistoryFilter.thirtyDays),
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
          RouteCanvas(
            points: selectedTrip!.route,
            height: AppLayout.mapCardHeight,
            interactive: true,
            fallbackCenterLon: widget.state.lastLon,
            fallbackCenterLat: widget.state.lastLat,
            onExpandFullMap: () => showFullMapSheet(
              context,
              state: widget.state,
              customRoute: selectedTrip!.route,
              title: selectedTrip.title.isNotEmpty
                  ? selectedTrip.title
                  : OdoFormatters.formatTripDate(selectedTrip.startTime),
              subtitle: OdoFormatters.formatDistance(
                selectedTrip.distanceMeters,
                miles: miles,
                decimals: 2,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.s16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              const Text('Terbaru', style: AppTypography.titleMedium),
              Text(
                'Ketuk untuk pilih peta • Tahan/Ikon untuk detail',
                style: AppTypography.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s8),
          Container(
            decoration: AppDecorations.glassPanel(),
            child: Column(
              children: List<Widget>.generate(visibleTrips.length, (int i) {
                final TripRecord trip = visibleTrips[i];
                final bool isSelected = trip.id == selectedTrip?.id;

                return Column(
                  children: <Widget>[
                    if (i > 0) const Divider(indent: 52.0),
                    InkWell(
                      onTap: () {
                        if (isSelected) {
                          showTripDetailSheet(context, widget.state, trip);
                        } else {
                          setState(() => _selectedTripId = trip.id);
                        }
                      },
                      onLongPress: () =>
                          showTripDetailSheet(context, widget.state, trip),
                      borderRadius: i == 0
                          ? const BorderRadius.vertical(
                              top: Radius.circular(AppRadius.panel),
                            )
                          : (i == visibleTrips.length - 1
                              ? const BorderRadius.vertical(
                                  bottom: Radius.circular(AppRadius.panel),
                                )
                              : BorderRadius.zero),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppLayout.tripRowMinHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s16,
                            vertical: AppSpacing.s12,
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 32.0,
                                height: 32.0,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.alpha(AppColors.active, 0.18)
                                      : AppColors.surface2,
                                  borderRadius: AppRadius.smallBorder,
                                ),
                                child: Center(
                                  child: OdoSvgIcon(
                                    AssetRegistry.trackRoute,
                                    size: 18.0,
                                    color: isSelected
                                        ? AppColors.active
                                        : AppColors.secondary,
                                  ),
                                ),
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
                                      style: AppTypography.titleMedium,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2.0),
                                    Text(
                                      OdoFormatters.formatTimeRange(
                                        trip.startTime,
                                        trip.endTime,
                                      ),
                                      style: AppTypography.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.s8),
                              Text(
                                OdoFormatters.formatDistance(
                                  trip.distanceMeters,
                                  miles: miles,
                                  decimals: 2,
                                ),
                                style: AppTypography.numericMedium.copyWith(
                                  fontSize: 15.0,
                                  color: isSelected
                                      ? AppColors.active
                                      : AppColors.text,
                                ),
                              ),
                            ],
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
