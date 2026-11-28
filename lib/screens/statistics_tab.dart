import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import '../widgets/animations/fuel_level_anim.dart';
import '../widgets/odo_empty_state.dart';
import '../widgets/odo_illustration_header.dart';
import '../widgets/odo_svg_icon.dart';
import 'sheets/fuel_sheet.dart';

enum _StatsPeriod {
  week,
  month,
  year,
}

class StatisticsTab extends StatefulWidget {
  const StatisticsTab({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  State<StatisticsTab> createState() => _StatisticsTabState();
}

class _StatisticsTabState extends State<StatisticsTab> {
  _StatsPeriod _period = _StatsPeriod.week;

  List<TripRecord> _tripsInPeriod(List<TripRecord> all) {
    final DateTime now = DateTime.now();
    final int maxDays = switch (_period) {
      _StatsPeriod.week => 7,
      _StatsPeriod.month => 30,
      _StatsPeriod.year => 365,
    };
    return all
        .where((TripRecord t) => now.difference(t.startTime).inDays < maxDays)
        .toList();
  }

  List<double> _seriesBuckets(List<TripRecord> all) {
    final DateTime now = DateTime.now().toLocal();
    final DateTime today = DateTime(now.year, now.month, now.day);

    switch (_period) {
      case _StatsPeriod.week:
        final List<double> buckets = List<double>.filled(7, 0.0);
        for (final TripRecord t in all) {
          final DateTime d = t.startTime.toLocal();
          final int diff =
              today.difference(DateTime(d.year, d.month, d.day)).inDays;
          if (diff >= 0 && diff < 7) {
            buckets[6 - diff] += t.distanceKm;
          }
        }
        return buckets;
      case _StatsPeriod.month:
        final List<double> buckets = List<double>.filled(10, 0.0);
        for (final TripRecord t in all) {
          final DateTime d = t.startTime.toLocal();
          final int diff =
              today.difference(DateTime(d.year, d.month, d.day)).inDays;
          if (diff >= 0 && diff < 30) {
            final int slot = 9 - (diff ~/ 3);
            buckets[slot.clamp(0, 9)] += t.distanceKm;
          }
        }
        return buckets;
      case _StatsPeriod.year:
        final List<double> buckets = List<double>.filled(12, 0.0);
        for (final TripRecord t in all) {
          final DateTime d = t.startTime.toLocal();
          final int monthDiff =
              (now.year - d.year) * 12 + (now.month - d.month);
          if (monthDiff >= 0 && monthDiff < 12) {
            buckets[11 - monthDiff] += t.distanceKm;
          }
        }
        return buckets;
    }
  }

  Future<void> _shareStats(
    double totalMeters,
    Duration totalDuration,
    double avgSpeedKmh,
    double maxSpeedKmh,
  ) async {
    final bool miles = widget.state.settings.useMiles;
    final String periodLabel = switch (_period) {
      _StatsPeriod.week => 'Mingguan',
      _StatsPeriod.month => 'Bulanan',
      _StatsPeriod.year => 'Tahunan',
    };
    final String summary =
        'Statistik $periodLabel MOTO ODO\n'
        'Total Jarak: ${OdoFormatters.formatDistance(totalMeters, miles: miles)}\n'
        'Durasi: ${OdoFormatters.formatDurationClock(totalDuration)}\n'
        'Rata-rata: ${OdoFormatters.formatSpeed(avgSpeedKmh, miles: miles)}\n'
        'Maksimum: ${OdoFormatters.formatSpeed(maxSpeedKmh, miles: miles)}';
    await widget.state.shareText(
      title: 'Statistik Perjalanan MOTO ODO',
      text: summary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool miles = widget.state.settings.useMiles;
    final bool reduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: widget.state.settings.reduceMotion,
    );
    final bool stackCompact = AppLayout.useVerticalStack(context);
    final List<TripRecord> periodTrips = _tripsInPeriod(widget.state.trips);
    final List<double> chartSeries = _seriesBuckets(widget.state.trips);

    double totalMeters = 0.0;
    int totalDurationMs = 0;
    double topSpeedKmh = 0.0;
    for (final TripRecord t in periodTrips) {
      totalMeters += t.distanceMeters;
      totalDurationMs += math.max(0, t.endMs - t.startMs);
      if (t.topSpeedKmh > topSpeedKmh) {
        topSpeedKmh = t.topSpeedKmh;
      }
    }
    final Duration totalDuration = Duration(milliseconds: totalDurationMs);
    final double avgSpeedKmh = totalDurationMs > 0
        ? (totalMeters / (totalDurationMs / 1000.0)) * 3.6
        : 0.0;

    return OdoScrollPage(
      header: OdoIllustrationHeader(
        illustrationAsset: AssetRegistry.illustrationStatistics,
        contentHeight: AppLayout.subHeaderHeight,
        title: 'Statistik',
        subtitle: 'Ringkasan performa perjalanan',
        trailing: periodTrips.isEmpty
            ? null
            : OdoIconButton(
                iconAsset: AssetRegistry.genShare,
                tooltip: 'Bagikan ringkasan statistik',
                iconColor: AppColors.active,
                onPressed: () => _shareStats(
                  totalMeters,
                  totalDuration,
                  avgSpeedKmh,
                  topSpeedKmh,
                ),
              ),
      ),
      children: <Widget>[
        _PeriodSegmentedControl(
          selected: _period,
          onChanged: (_StatsPeriod next) => setState(() => _period = next),
        ),
        const SizedBox(height: AppSpacing.s12),
        if (widget.state.trips.isEmpty)
          Container(
            decoration: AppDecorations.glassPanel(),
            child: const OdoEmptyState(stateKey: 'no_statistics'),
          )
        else ...<Widget>[
          Container(
            constraints: const BoxConstraints(minHeight: 88.0),
            padding: const EdgeInsets.all(AppSpacing.s16),
            decoration: AppDecorations.glassPanel(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const OdoSvgIcon(
                            AssetRegistry.statDistance,
                            size: 16.0,
                            color: AppColors.secondary,
                          ),
                          const SizedBox(width: 6.0),
                          Text(
                            'Total Jarak',
                            style: AppTypography.labelMedium.copyWith(
                              color: AppColors.secondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6.0),
                      Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            TextSpan(
                              text: OdoFormatters.formatDistance(
                                totalMeters,
                                miles: miles,
                                decimals: 1,
                                includeUnit: false,
                              ),
                              style: AppTypography.displayMedium.copyWith(
                                fontSize: 32.0,
                              ),
                            ),
                            TextSpan(
                              text: ' ${miles ? 'mi' : 'km'}',
                              style: AppTypography.titleMedium.copyWith(
                                color: AppColors.secondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.s12),
                const _SteppedBarsAccent(),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s8),
          if (stackCompact)
            Column(
              children: <Widget>[
                _CompactStatCard(
                  iconAsset: AssetRegistry.statClock,
                  label: 'Durasi',
                  value: OdoFormatters.formatDurationClock(totalDuration),
                ),
                const SizedBox(height: AppSpacing.s8),
                _CompactStatCard(
                  iconAsset: AssetRegistry.statSpeed,
                  label: 'Rata-rata',
                  value: OdoFormatters.formatSpeed(avgSpeedKmh, miles: miles),
                ),
                const SizedBox(height: AppSpacing.s8),
                _CompactStatCard(
                  iconAsset: AssetRegistry.statPie,
                  label: 'Maksimum',
                  value: OdoFormatters.formatSpeed(topSpeedKmh, miles: miles),
                ),
              ],
            )
          else
            Row(
              children: <Widget>[
                Expanded(
                  child: _CompactStatCard(
                    iconAsset: AssetRegistry.statClock,
                    label: 'Durasi',
                    value: OdoFormatters.formatDurationClock(totalDuration),
                  ),
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: _CompactStatCard(
                    iconAsset: AssetRegistry.statSpeed,
                    label: 'Rata-rata',
                    value: OdoFormatters.formatSpeed(avgSpeedKmh, miles: miles),
                  ),
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: _CompactStatCard(
                    iconAsset: AssetRegistry.statPie,
                    label: 'Maksimum',
                    value: OdoFormatters.formatSpeed(topSpeedKmh, miles: miles),
                  ),
                ),
              ],
            ),
          const SizedBox(height: AppSpacing.s12),
          Container(
            height: AppLayout.chartCardHeight + 24.0,
            padding: const EdgeInsets.all(AppSpacing.s16),
            decoration: AppDecorations.glassPanel(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Tren Jarak Berkendara',
                      style: AppTypography.labelMedium.copyWith(
                        color: AppColors.secondary,
                      ),
                    ),
                    const OdoSvgIcon(
                      AssetRegistry.statTrend,
                      size: 16.0,
                      color: AppColors.active,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s8),
                Expanded(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _SmoothAreaChartPainter(values: chartSeries),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s12),
          InkWell(
            onTap: () => showFuelSheet(context, widget.state),
            borderRadius: AppRadius.panelBorder,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.s16),
              decoration: AppDecorations.surfaceTile(
                borderRadius: AppRadius.panelBorder,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const OdoSvgIcon(
                        AssetRegistry.fuelEfficiency,
                        size: 18.0,
                        color: AppColors.active,
                      ),
                      const SizedBox(width: AppSpacing.s8),
                      Expanded(
                        child: Text(
                          'Efisiensi Bahan Bakar • ${OdoFormatters.formatDecimal(widget.state.averageEfficiencyKmPerL, decimals: 1)} km/L',
                          style: AppTypography.titleMedium,
                        ),
                      ),
                      const OdoSvgIcon(
                        AssetRegistry.genChevron,
                        size: 18.0,
                        color: AppColors.muted,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  FuelLevelAnim(
                    levelFraction: widget.state.estimatedFuelLevelFraction,
                    reduceMotion: reduceMotion,
                    height: 8.0,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PeriodSegmentedControl extends StatelessWidget {
  const _PeriodSegmentedControl({
    required this.selected,
    required this.onChanged,
  });

  final _StatsPeriod selected;
  final ValueChanged<_StatsPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    const List<(_StatsPeriod, String)> items = <(_StatsPeriod, String)>[
      (_StatsPeriod.week, 'Minggu'),
      (_StatsPeriod.month, 'Bulan'),
      (_StatsPeriod.year, 'Tahun'),
    ];

    return Container(
      padding: const EdgeInsets.all(4.0),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: AppColors.subtleBorder),
      ),
      child: Row(
        children: items.map(((_StatsPeriod, String) entry) {
          final bool active = entry.$1 == selected;
          return Expanded(
            child: InkWell(
              onTap: () => onChanged(entry.$1),
              borderRadius: AppRadius.pillBorder,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9.0),
                decoration: BoxDecoration(
                  color: active ? AppColors.primary : Colors.transparent,
                  borderRadius: AppRadius.pillBorder,
                ),
                child: Center(
                  child: Text(
                    entry.$2,
                    style: AppTypography.labelMedium.copyWith(
                      color: active ? AppColors.text : AppColors.secondary,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _SteppedBarsAccent extends StatelessWidget {
  const _SteppedBarsAccent();

  @override
  Widget build(BuildContext context) {
    const List<double> heights = <double>[12.0, 18.0, 26.0, 36.0];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: List<Widget>.generate(heights.length, (int i) {
        return Container(
          width: 7.0,
          height: heights[i],
          margin: EdgeInsets.only(left: i == 0 ? 0.0 : 5.0),
          decoration: BoxDecoration(
            color: i == heights.length - 1 ? AppColors.active : AppColors.primary,
            borderRadius: BorderRadius.circular(3.0),
          ),
        );
      }),
    );
  }
}

class _CompactStatCard extends StatelessWidget {
  const _CompactStatCard({
    required this.iconAsset,
    required this.label,
    required this.value,
  });

  final String iconAsset;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: AppDecorations.glassPanel(
        borderRadius: AppRadius.tileBorder,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              OdoSvgIcon(iconAsset, size: 14.0, color: AppColors.secondary),
              const SizedBox(width: 4.0),
              Flexible(
                child: Text(
                  label,
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.secondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6.0),
          Text(
            value,
            style: AppTypography.numericMedium.copyWith(fontSize: 15.0),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _SmoothAreaChartPainter extends CustomPainter {
  const _SmoothAreaChartPainter({required this.values});

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    final Paint gridPaint = Paint()
      ..color = AppColors.subtleBorder
      ..strokeWidth = 1.0;
    for (int r = 1; r <= 3; r++) {
      final double y = (size.height / 4.0) * r;
      canvas.drawLine(Offset(0.0, y), Offset(size.width, y), gridPaint);
    }

    final double maxVal = values.fold<double>(0.0, math.max);
    final double safeMax = maxVal <= 0 ? 1.0 : maxVal * 1.15;
    final double topPad = 8.0;
    final double bottomY = size.height - 4.0;
    final double usableH = math.max(12.0, bottomY - topPad);

    final List<Offset> pts = <Offset>[];
    if (values.length == 1) {
      final double y = bottomY - (values.first / safeMax) * usableH;
      pts.add(Offset(0.0, y));
      pts.add(Offset(size.width, y));
    } else {
      for (int i = 0; i < values.length; i++) {
        final double x = (size.width / (values.length - 1)) * i;
        final double y = bottomY - (values[i] / safeMax) * usableH;
        pts.add(Offset(x, y));
      }
    }

    final Path linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 0; i < pts.length - 1; i++) {
      final Offset p0 = pts[i];
      final Offset p1 = pts[i + 1];
      final double midX = (p0.dx + p1.dx) / 2.0;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final Path fillPath = Path.from(linePath)
      ..lineTo(pts.last.dx, bottomY)
      ..lineTo(pts.first.dx, bottomY)
      ..close();

    final Paint areaPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(0x5949CDA5),
          Color(0x000F1A1A),
        ],
      ).createShader(Offset.zero & size);

    canvas.drawPath(fillPath, areaPaint);

    final Paint strokePaint = Paint()
      ..color = AppColors.active
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(linePath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _SmoothAreaChartPainter oldDelegate) {
    return oldDelegate.values != values;
  }
}
