import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import '../widgets/animations/fuel_level_anim.dart';
import '../widgets/animations/odo_lottie_pulse.dart';
import '../widgets/animations/odometer_roll_anim.dart';
import '../widgets/animations/service_alert_pulse.dart';
import '../widgets/animations/tracking_indicator.dart';
import '../widgets/odo_illustration_header.dart';
import '../widgets/moto_odo_gta_widget_card.dart';
import '../widgets/odo_svg_icon.dart';
import '../widgets/odo_wordmark.dart';
import '../widgets/route_canvas.dart';
import 'sheets/cockpit_sheet.dart';
import 'sheets/fuel_sheet.dart';
import 'sheets/maintenance_sheet.dart';

class DashboardTab extends StatelessWidget {
  const DashboardTab({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final bool miles = state.settings.useMiles;
    final bool reduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: state.settings.reduceMotion,
    );
    final bool stackVertically = AppLayout.useVerticalStack(context);
    final String greeting = OdoFormatters.greetingForHour(DateTime.now().hour);
    final List<double> dailyKm = state.dailyDistancesLast7DaysKm();
    final double weekTotalKm = state.last7DaysTotalKm;

    return OdoScrollPage(
      header: OdoIllustrationHeader(
        illustrationAsset: AssetRegistry.illustrationDashboard,
        contentHeight: AppLayout.headerHeight,
        title: greeting,
        subtitle: 'Perjalananmu hari ini',
        badge: const OdoWordmark(
          logoSize: 18.0,
          horizontal: true,
          fontSize: 12.0,
        ),
        trailing: Tooltip(
          message: 'Buka Live Cockpit',
          child: Material(
            color: AppColors.glassSurface,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.pillBorder,
              side: const BorderSide(color: AppColors.subtleBorder),
            ),
            child: InkWell(
              onTap: () => showCockpitSheet(context, state),
              borderRadius: AppRadius.pillBorder,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTouchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s12,
                    vertical: AppSpacing.s8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (state.isRunning && !state.isPaused)
                        CockpitRadarLottie(
                          active: true,
                          reduceMotion: reduceMotion,
                          size: 22.0,
                        )
                      else
                        const OdoSvgIcon(
                          AssetRegistry.trackNavigate,
                          size: 18.0,
                          color: AppColors.active,
                        ),
                      const SizedBox(width: 6.0),
                      Text(
                        state.isRunning ? 'Cockpit Aktif' : 'Cockpit',
                        style: AppTypography.labelMedium.copyWith(
                          color: AppColors.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      children: <Widget>[
        if (state.bannerError != null)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.s8),
            padding: const EdgeInsets.all(AppSpacing.s12),
            decoration: AppDecorations.surfaceTile(
              borderColor: AppColors.alpha(AppColors.warning, 0.45),
            ),
            child: Row(
              children: <Widget>[
                const OdoSvgIcon(
                  AssetRegistry.trackGpsOff,
                  size: 20.0,
                  color: AppColors.warning,
                ),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: Text(
                    state.bannerError!,
                    style: AppTypography.labelMedium.copyWith(
                      color: AppColors.text,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: openAppSettings,
                  child: const Text('Izin'),
                ),
                IconButton(
                  tooltip: 'Tutup pesan',
                  onPressed: state.dismissBannerError,
                  icon: const OdoSvgIcon(
                    AssetRegistry.genClose,
                    size: 18.0,
                    color: AppColors.secondary,
                  ),
                ),
              ],
            ),
          ),
        if (stackVertically) ...<Widget>[
          _OdometerHeroCard(
            state: state,
            reduceMotion: reduceMotion,
            miles: miles,
          ),
          const SizedBox(height: AppLayout.gap),
          _SparklineCard(state: state),
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  flex: 6,
                  child: _OdometerHeroCard(
                    state: state,
                    reduceMotion: reduceMotion,
                    miles: miles,
                  ),
                ),
                const SizedBox(width: AppLayout.gap),
                Expanded(
                  flex: 4,
                  child: _SparklineCard(state: state),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.s12),
        _MaintenanceGridSection(
          state: state,
          reduceMotion: reduceMotion,
        ),
        const SizedBox(height: AppSpacing.s12),
        _SevenDayDistanceCard(
          state: state,
          dailyKm: dailyKm,
          weekTotalKm: weekTotalKm,
          miles: miles,
          reduceMotion: reduceMotion,
        ),
        const SizedBox(height: AppSpacing.s12),
        MotoOdoGtaWidgetCard(
          state: state,
          onTapLeft: () => showMaintenanceSheet(context, state),
          onTapRight: () {
            if (state.isRunning) {
              showCockpitSheet(context, state);
            } else {
              state.selectTab(1);
            }
          },
        ),
      ],
    );
  }
}

class _OdometerHeroCard extends StatelessWidget {
  const _OdometerHeroCard({
    required this.state,
    required this.reduceMotion,
    required this.miles,
  });

  final AppState state;
  final bool reduceMotion;
  final bool miles;

  String _gpsStatusLabel() {
    if (!state.gpsAvailable) return 'GPS tidak tersedia';
    if (state.isRunning) {
      if (state.isPaused) return 'GPS Dijeda';
      if (state.accuracyMeters > 0) return 'GPS Terhubung';
      return 'Mencari Sinyal GPS';
    }
    return 'GPS siap';
  }

  @override
  Widget build(BuildContext context) {
    final bool gpsReady = state.gpsAvailable;
    final bool gpsWarning = state.settings.autoTracking && !gpsReady;

    return Container(
      constraints: const BoxConstraints(minHeight: AppLayout.heroRowMinHeight),
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: AppDecorations.glassPanel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
            children: <Widget>[
              const OdoSvgIcon(
                AssetRegistry.trackOdometer,
                size: 16.0,
                color: AppColors.secondary,
              ),
              const SizedBox(width: 6.0),
              Expanded(
                child: Text(
                  'Odometer',
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.secondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s4),
          OdometerRollAnim(
            targetKm: state.totalKm,
            reduceMotion: reduceMotion,
            miles: miles,
            style: AppTypography.displayMedium.copyWith(fontSize: 32.0),
          ),
          const SizedBox(height: AppSpacing.s8),
          Row(
            children: <Widget>[
              OdoSvgIcon(
                gpsReady ? AssetRegistry.trackGps : AssetRegistry.trackGpsOff,
                size: 16.0,
                color: gpsWarning ? AppColors.danger : gpsReady ? AppColors.active : AppColors.muted,
              ),
              const SizedBox(width: 6.0),
              Expanded(
                child: Text(
                  'Auto Tracking',
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(
                height: 28.0,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Switch(
                    value: state.settings.autoTracking,
                    onChanged: (bool value) => state.toggleAutoTracking(value),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s4),
          InkWell(
            onTap: () {
              if (!state.isRunning) {
                state.startTracking();
              } else {
                showCockpitSheet(context, state);
              }
            },
            borderRadius: AppRadius.smallBorder,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.0),
              child: Row(
                children: <Widget>[
                  TrackingIndicator(
                    active: gpsReady && !state.isPaused,
                    reduceMotion: reduceMotion,
                    size: 8.0,
                  ),
                  const SizedBox(width: AppSpacing.s8),
                  Expanded(
                    child: Text(
                      _gpsStatusLabel(),
                      style: AppTypography.labelSmall.copyWith(
                        color: gpsWarning ? AppColors.danger : AppColors.secondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SparklineCard extends StatelessWidget {
  const _SparklineCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final bool miles = state.settings.useMiles;
    final List<MapRouteEntry> allHistoryEntries = <MapRouteEntry>[];
    double totalMeters = 0.0;

    if (!state.isRunning) {
      for (final TripRecord trip in state.trips) {
        totalMeters += trip.distanceMeters;
        if (trip.route.isNotEmpty) {
          allHistoryEntries.add(
            MapRouteEntry(
              id: trip.id,
              points: RouteGeometrySimplifier.simplifyRoute(
                trip.route,
                tolerance: 0.000015,
                cacheKey: trip.id,
              ),
              selected: true,
              distanceMeters: trip.distanceMeters,
              title: trip.title,
            ),
          );
        }
      }
    }

    final String? distanceBadge = state.isRunning
        ? (state.activeDistanceMeters > 0
            ? OdoFormatters.formatDistance(
                state.activeDistanceMeters,
                miles: miles,
                decimals: 2,
              )
            : null)
        : (allHistoryEntries.isNotEmpty && totalMeters > 0
            ? OdoFormatters.formatDistance(
                totalMeters,
                miles: miles,
                decimals: totalMeters >= 100000.0 ? 1 : 2,
              )
            : null);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppLayout.heroRowMinHeight),
      child: RouteCanvas(
        points: state.isRunning ? state.activeRoute : const <List<double>>[],
        multiRoutes: state.isRunning ? null : allHistoryEntries,
        height: AppLayout.heroRowMinHeight,
        interactive: false,
        showPreviewWhenEmpty: true,
        fitPaddingPx: 16.0,
        cameraTiltDeg: 38.0,
        distanceBadgeText: distanceBadge,
        distanceBadgeTopLeft: true,
        followLatestPoint: state.isRunning,
        headingDeg: state.isRunning ? state.headingDeg : null,
        fallbackCenterLon: state.lastLon,
        fallbackCenterLat: state.lastLat,
        borderRadius: AppRadius.panelBorder,
        onTap: () {
          if (state.isRunning) {
            showCockpitSheet(context, state);
          } else {
            state.selectTab(1);
          }
        },
      ),
    );
  }
}

class _MaintenanceGridSection extends StatelessWidget {
  const _MaintenanceGridSection({
    required this.state,
    required this.reduceMotion,
  });

  final AppState state;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final List<MaintenanceItem> tiles = state.primaryMaintenanceTiles;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: AppDecorations.glassPanel(),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Perawatan Motor',
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.secondary,
                  ),
                ),
              ),
              InkWell(
                onTap: () => showMaintenanceSheet(context, state),
                borderRadius: AppRadius.smallBorder,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6.0,
                    vertical: 4.0,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'Semua (12)',
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.active,
                        ),
                      ),
                      const SizedBox(width: 4.0),
                      const OdoSvgIcon(
                        AssetRegistry.navGrid,
                        size: 16.0,
                        color: AppColors.active,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s8),
          Row(
            children: List<Widget>.generate(tiles.length, (int idx) {
              final MaintenanceItem item = tiles[idx];
              final MaintenanceUrgency urg = item.urgency(state.totalKm);
              final bool showAlert = urg != MaintenanceUrgency.safe;
              final String semanticStatus = urg == MaintenanceUrgency.overdue
                  ? 'lewat jadwal'
                  : (urg == MaintenanceUrgency.dueSoon ? 'mendekati jadwal' : 'aman');

              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: idx == 0 ? 0.0 : 6.0,
                  ),
                  child: Semantics(
                    button: true,
                    label: '${item.name}: $semanticStatus',
                    child: Material(
                      color: AppColors.surface2,
                      borderRadius: AppRadius.tileBorder,
                      child: InkWell(
                        onTap: () => showMaintenanceSheet(
                          context,
                          state,
                          initialSelectedId: item.id,
                        ),
                        borderRadius: AppRadius.tileBorder,
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppLayout.maintenanceTileHeight,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s8,
                            vertical: AppSpacing.s12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: AppRadius.tileBorder,
                            border: Border.all(
                              color: urg == MaintenanceUrgency.overdue
                                  ? AppColors.alpha(AppColors.danger, 0.45)
                                  : AppColors.subtleBorder,
                            ),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    OdoSvgIcon(
                                      item.iconAsset,
                                      size: 26.0,
                                      color: item.accentColor,
                                    ),
                                    const SizedBox(height: 6.0),
                                    Text(
                                      item.shortLabel,
                                      style: AppTypography.labelMedium.copyWith(
                                        color: AppColors.text,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              if (showAlert)
                                Positioned(
                                  top: -2.0,
                                  right: -2.0,
                                  child: ServiceAlertPulse(
                                    urgent: urg == MaintenanceUrgency.overdue,
                                    reduceMotion: reduceMotion,
                                    size: 8.0,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _SevenDayDistanceCard extends StatelessWidget {
  const _SevenDayDistanceCard({
    required this.state,
    required this.dailyKm,
    required this.weekTotalKm,
    required this.miles,
    required this.reduceMotion,
  });

  final AppState state;
  final List<double> dailyKm;
  final double weekTotalKm;
  final bool miles;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final double convertedWeek =
        miles ? weekTotalKm * 0.621371 : weekTotalKm;
    final String unit = miles ? 'mi' : 'km';

    return Container(
      constraints: const BoxConstraints(minHeight: AppLayout.weeklyCardMinHeight),
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: AppDecorations.glassPanel(),
      child: Column(
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          'Jarak 7 Hari',
                          style: AppTypography.labelMedium.copyWith(
                            color: AppColors.secondary,
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        const OdoSvgIcon(
                          AssetRegistry.statTrend,
                          size: 14.0,
                          color: AppColors.active,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6.0),
                    Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(
                            text: OdoFormatters.formatDecimal(
                              convertedWeek,
                              decimals: 1,
                            ),
                            style: AppTypography.headlineMedium,
                          ),
                          TextSpan(
                            text: ' $unit',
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
              Expanded(
                flex: 5,
                child: SizedBox(
                  height: 52.0,
                  child: _SevenBarChart(values: dailyKm),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s12),
          InkWell(
            onTap: () => showFuelSheet(context, state),
            borderRadius: AppRadius.smallBorder,
            child: Padding(
              padding: const EdgeInsets.only(top: 4.0),
              child: Row(
                children: <Widget>[
                  const OdoSvgIcon(
                    AssetRegistry.fuelPump,
                    size: 16.0,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 6.0),
                  Text(
                    'BBM ${OdoFormatters.formatDecimal(state.averageEfficiencyKmPerL, decimals: 1)} km/L',
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s12),
                  Expanded(
                    child: FuelLevelAnim(
                      levelFraction: state.estimatedFuelLevelFraction,
                      reduceMotion: reduceMotion,
                      height: 6.0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SevenBarChart extends StatelessWidget {
  const _SevenBarChart({required this.values});

  final List<double> values;

  @override
  Widget build(BuildContext context) {
    final double maxVal = values.fold<double>(0.0, math.max);
    int peakIndex = values.length - 1;
    if (maxVal > 0) {
      for (int i = 0; i < values.length; i++) {
        if (values[i] >= values[peakIndex]) {
          peakIndex = i;
        }
      }
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List<Widget>.generate(values.length, (int i) {
        final double raw = values[i];
        final double fraction =
            maxVal <= 0 ? 0.16 : (0.16 + 0.84 * (raw / maxVal)).clamp(0.16, 1.0);
        final bool highlight = maxVal > 0 && i == peakIndex;

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: i == 0 ? 0.0 : 5.0),
            child: FractionallySizedBox(
              heightFactor: fraction,
              alignment: Alignment.bottomCenter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: highlight ? AppColors.active : AppColors.primary,
                  borderRadius: BorderRadius.circular(4.0),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
