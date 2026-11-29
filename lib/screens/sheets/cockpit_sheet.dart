import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/asset_registry.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/animations/odo_lottie_pulse.dart';
import '../../widgets/animations/speed_gauge_anim.dart';
import '../../widgets/gta_maplibre_view.dart';
import '../../widgets/odo_empty_state.dart';
import '../../widgets/odo_svg_icon.dart';
import 'full_map_sheet.dart';

Future<void> showCockpitSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => CockpitSheet(state: state),
  );
}

class CockpitSheet extends StatefulWidget {
  const CockpitSheet({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  State<CockpitSheet> createState() => _CockpitSheetState();
}

class _CockpitSheetState extends State<CockpitSheet> {
  bool _showDarkMapHud = false;

  AppState get state => widget.state;

  String _cardinalDirection(double deg) {
    final double norm = ((deg % 360.0) + 360.0) % 360.0;
    const List<String> dirs = <String>[
      'U',
      'TL',
      'T',
      'TG',
      'S',
      'BD',
      'B',
      'BL',
    ];
    final int index = ((norm + 22.5) ~/ 45.0) % 8;
    return '${norm.round()}° ${dirs[index]}';
  }

  Future<void> _confirmResetTrip(BuildContext context, String tripKey) async {
    final String label = tripKey == 'tripA' ? 'Trip A' : 'Trip B';
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('Reset $label?'),
        content: Text(
          'Jarak pada $label akan dikembalikan ke 0,0 ${state.settings.useMiles ? 'mi' : 'km'}.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await state.resetTripMeter(tripKey);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final bool miles = state.settings.useMiles;
        final bool reduceMotion = AppMotion.shouldReduce(
          context,
          userPreference: state.settings.reduceMotion,
        );
        final double displaySpeed =
            miles ? state.speedKmh * 0.621371 : state.speedKmh;
        final bool overSpeedAlert =
            state.speedKmh >= state.settings.speedAlertKmh;

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.94,
          minChildSize: 0.65,
          maxChildSize: 0.98,
          builder: (BuildContext context, ScrollController scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(AppRadius.panel),
                ),
              ),
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(
                  AppLayout.gutter,
                  AppSpacing.s12,
                  AppLayout.gutter,
                  AppSpacing.s24,
                ),
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      OdoIconButton(
                        iconAsset: AssetRegistry.navBack,
                        tooltip: 'Tutup Live Cockpit',
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: AppSpacing.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Live Cockpit',
                              style: AppTypography.titleLarge,
                            ),
                            Text(
                              state.isRunning
                                  ? (state.isPaused
                                      ? 'Perekaman dijeda sementara'
                                      : (state.accuracyMeters > 0
                                          ? 'GPS Akurat ±${state.accuracyMeters.round()} m'
                                          : 'Mencari kuncian satelit GPS…'))
                                  : 'Siap memulai perjalanan',
                              style: AppTypography.labelMedium,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s12,
                          vertical: AppSpacing.s8,
                        ),
                        decoration: AppDecorations.surfaceTile(
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const OdoSvgIcon(
                              AssetRegistry.mapCompass,
                              size: 16.0,
                              color: AppColors.active,
                            ),
                            const SizedBox(width: 6.0),
                            Text(
                              _cardinalDirection(state.headingDeg),
                              style: AppTypography.numericSmall.copyWith(
                                color: AppColors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _CockpitViewSwitchChip(
                          iconAsset: AssetRegistry.statSpeed,
                          label: 'Takometer',
                          selected: !_showDarkMapHud,
                          onTap: () => setState(() => _showDarkMapHud = false),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s8),
                      Expanded(
                        child: _CockpitViewSwitchChip(
                          iconAsset: AssetRegistry.mapCanvas,
                          label: 'Peta Gelap & HUD',
                          selected: _showDarkMapHud,
                          onTap: () => setState(() => _showDarkMapHud = true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  if (!state.locationPermissionGranted && !state.isRunning)
                    Container(
                      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
                      decoration: AppDecorations.surfaceTile(
                        borderRadius: AppRadius.panelBorder,
                      ),
                      child: OdoEmptyState(
                        stateKey: 'gps_unavailable',
                        compact: true,
                        onAction: () => state.requestLocationPermission(),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.s20),
                    decoration: AppDecorations.glassPanel(),
                    child: Column(
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                if (state.isRunning && !state.isPaused)
                                  CockpitRadarLottie(
                                    active: true,
                                    reduceMotion: reduceMotion,
                                    size: 28.0,
                                  )
                                else
                                  OdoSvgIcon(
                                    state.isRunning
                                        ? AssetRegistry.trackGps
                                        : AssetRegistry.trackGpsOff,
                                    size: 20.0,
                                    color: state.isRunning
                                        ? AppColors.active
                                        : AppColors.muted,
                                  ),
                                const SizedBox(width: AppSpacing.s8),
                                Text(
                                  state.isRunning
                                      ? (state.isPaused
                                          ? 'DIJEDA'
                                          : 'MEREKAM LANGSUNG')
                                      : 'STANDBY',
                                  style: AppTypography.labelMedium.copyWith(
                                    color: state.isRunning
                                        ? AppColors.active
                                        : AppColors.muted,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: <Widget>[
                                const OdoSvgIcon(
                                  AssetRegistry.trackWeather,
                                  size: 18.0,
                                  color: AppColors.secondary,
                                ),
                                const SizedBox(width: 6.0),
                                Text(
                                  OdoFormatters.formatDurationClock(
                                    state.activeDuration,
                                  ),
                                  style: AppTypography.numericSmall.copyWith(
                                    color: AppColors.text,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.s12),
                        if (_showDarkMapHud) ...<Widget>[
                          Stack(
                            children: <Widget>[
                              GtaMapLibre3DNavigationMap(
                                routePoints: state.isRunning
                                    ? state.activeRoute
                                    : state.lastCompletedAutoTrackSession?.route ?? const <List<double>>[],
                                distanceBadgeText: OdoFormatters.formatDistance(
                                  state.isRunning
                                      ? state.activeDistanceMeters
                                      : (state.lastCompletedAutoTrackSession
                                              ?.distanceMeters ??
                                          0.0),
                                  miles: miles,
                                  decimals: 2,
                                ),
                                speedKmh: state.speedKmh,
                                gpsHeadingDeg: state.headingDeg,
                                liveLon: state.lastLon,
                                liveLat: state.lastLat,
                                isGpsRunning: state.isRunning,
                                height: 244.0,
                                onTap: () => showFullMapSheet(
                                  context,
                                  state: state,
                                  title: 'Live Cockpit • Peta 3D',
                                  followLive: true,
                                ),
                              ),
                              Positioned(
                                left: 10.0,
                                bottom: 28.0,
                                child: IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12.0,
                                      vertical: 8.0,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.alpha(
                                        AppColors.background,
                                        0.86,
                                      ),
                                      borderRadius: AppRadius.tileBorder,
                                      border: Border.all(
                                        color: overSpeedAlert
                                            ? AppColors.danger
                                            : AppColors.subtleBorder,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: <Widget>[
                                        Text(
                                          OdoFormatters.formatDecimal(
                                            displaySpeed,
                                            decimals: 0,
                                          ),
                                          style: AppTypography.headlineMedium
                                              .copyWith(
                                            fontSize: 30.0,
                                            height: 1.0,
                                            color: overSpeedAlert
                                                ? AppColors.danger
                                                : AppColors.text,
                                          ),
                                        ),
                                        const SizedBox(width: 4.0),
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 3.0),
                                          child: Text(
                                            miles ? 'mph' : 'km/j',
                                            style: AppTypography.labelSmall
                                                .copyWith(
                                              color: AppColors.secondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ] else
                          SpeedGaugeAnim(
                            speedKmh: state.speedKmh,
                            maxSpeedKmh: 160.0,
                            alertSpeedKmh: state.settings.speedAlertKmh,
                            reduceMotion: reduceMotion,
                            size: 244.0,
                            center: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  OdoFormatters.formatDecimal(
                                    displaySpeed,
                                    decimals: 0,
                                  ),
                                  style: AppTypography.speedometerHero.copyWith(
                                    color: overSpeedAlert
                                        ? AppColors.danger
                                        : AppColors.text,
                                  ),
                                ),
                                Text(
                                  miles ? 'mph' : 'km/j',
                                  style: AppTypography.titleMedium.copyWith(
                                    color: AppColors.secondary,
                                  ),
                                ),
                                if (overSpeedAlert) ...<Widget>[
                                  const SizedBox(height: AppSpacing.s4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.s8,
                                      vertical: 2.0,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.alpha(
                                        AppColors.danger,
                                        0.2,
                                      ),
                                      borderRadius: AppRadius.pillBorder,
                                    ),
                                    child: Text(
                                      'MELEBIHI BATAS',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: AppSpacing.s12),
                        if (!state.isRunning)
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: state.busy
                                  ? null
                                  : () => state.startTracking(),
                              icon: const OdoSvgIcon(
                                AssetRegistry.trackPlay,
                                size: 20.0,
                                color: AppColors.text,
                              ),
                              label: const Text('Mulai Perjalanan'),
                            ),
                          )
                        else
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: state.busy
                                      ? null
                                      : () => state.pauseOrResumeTracking(),
                                  icon: OdoSvgIcon(
                                    state.isPaused
                                        ? AssetRegistry.trackPlay
                                        : AssetRegistry.trackPause,
                                    size: 20.0,
                                    color: AppColors.text,
                                  ),
                                  label: Text(
                                    state.isPaused ? 'Lanjutkan' : 'Jeda',
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.s8),
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.danger,
                                  ),
                                  onPressed: state.busy
                                      ? null
                                      : () => state.stopTracking(),
                                  icon: const OdoSvgIcon(
                                    AssetRegistry.trackStop,
                                    size: 20.0,
                                    color: AppColors.text,
                                  ),
                                  label: const Text('Selesai'),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _TripMeterTile(
                          label: 'Trip A',
                          valueText: OdoFormatters.formatDistance(
                            state.tripAMeters,
                            miles: miles,
                            decimals: 2,
                          ),
                          onReset: () => _confirmResetTrip(context, 'tripA'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s8),
                      Expanded(
                        child: _TripMeterTile(
                          label: 'Trip B',
                          valueText: OdoFormatters.formatDistance(
                            state.tripBMeters,
                            miles: miles,
                            decimals: 2,
                          ),
                          onReset: () => _confirmResetTrip(context, 'tripB'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _CompactTelemetryTile(
                          iconAsset: AssetRegistry.statSpeed,
                          label: 'Rata-rata',
                          value: OdoFormatters.formatSpeed(
                            state.avgSpeedKmh,
                            miles: miles,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s8),
                      Expanded(
                        child: _CompactTelemetryTile(
                          iconAsset: AssetRegistry.statPie,
                          label: 'Maksimum',
                          value: OdoFormatters.formatSpeed(
                            state.topSpeedKmh,
                            miles: miles,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    decoration: AppDecorations.surfaceTile(
                      borderRadius: AppRadius.panelBorder,
                    ),
                    child: Row(
                      children: <Widget>[
                        Transform.rotate(
                          angle: state.leanDeg * math.pi / 180.0,
                          child: Container(
                            width: 52.0,
                            height: 52.0,
                            decoration: BoxDecoration(
                              color: AppColors.surface2,
                              borderRadius: AppRadius.tileBorder,
                              border: Border.all(color: AppColors.subtleBorder),
                            ),
                            child: const Center(
                              child: OdoSvgIcon(
                                AssetRegistry.trackNavigate,
                                size: 26.0,
                                color: AppColors.active,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.s16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Kemiringan & G-Force',
                                style: AppTypography.labelMedium.copyWith(
                                  color: AppColors.secondary,
                                ),
                              ),
                              const SizedBox(height: 2.0),
                              Text(
                                '${OdoFormatters.formatDecimal(state.leanDeg.abs(), decimals: 1)}°  •  ${OdoFormatters.formatDecimal(state.gForce, decimals: 2)} G',
                                style: AppTypography.headlineMedium.copyWith(
                                  fontSize: 22.0,
                                ),
                              ),
                              Text(
                                'Estimasi sensor IMU perangkat (bukan instrumen keselamatan).',
                                style: AppTypography.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _CockpitViewSwitchChip extends StatelessWidget {
  const _CockpitViewSwitchChip({
    required this.iconAsset,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String iconAsset;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      borderRadius: AppRadius.tileBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.tileBorder,
        child: Container(
          constraints: const BoxConstraints(minHeight: 42.0),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: 8.0,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.tileBorder,
            border: Border.all(
              color: selected
                  ? AppColors.alpha(AppColors.active, 0.45)
                  : AppColors.subtleBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              OdoSvgIcon(
                iconAsset,
                size: 16.0,
                color: selected ? AppColors.text : AppColors.secondary,
              ),
              const SizedBox(width: 6.0),
              Flexible(
                child: Text(
                  label,
                  style: AppTypography.labelMedium.copyWith(
                    color: selected ? AppColors.text : AppColors.secondary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripMeterTile extends StatelessWidget {
  const _TripMeterTile({
    required this.label,
    required this.valueText,
    required this.onReset,
  });

  final String label;
  final String valueText;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s12,
      ),
      decoration: AppDecorations.surfaceTile(),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: AppTypography.labelMedium),
                const SizedBox(height: 2.0),
                Text(
                  valueText,
                  style: AppTypography.numericMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Tooltip(
            message: 'Reset $label',
            child: InkWell(
              onTap: onReset,
              borderRadius: AppRadius.smallBorder,
              child: const SizedBox(
                width: 36.0,
                height: 36.0,
                child: Center(
                  child: OdoSvgIcon(
                    AssetRegistry.genDelete,
                    size: 18.0,
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactTelemetryTile extends StatelessWidget {
  const _CompactTelemetryTile({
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
      decoration: AppDecorations.surfaceTile(),
      child: Row(
        children: <Widget>[
          OdoSvgIcon(iconAsset, size: 20.0, color: AppColors.active),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: AppTypography.labelSmall),
                Text(
                  value,
                  style: AppTypography.numericMedium.copyWith(fontSize: 16.0),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
