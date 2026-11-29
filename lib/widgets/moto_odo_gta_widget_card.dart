import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import 'gta_maplibre_view.dart';
import 'odo_svg_icon.dart';
import 'odo_wordmark.dart';

/// Kartu Widget 4×2 (rasio target 2:1) reusable di bagian paling bawah Dashboard.
/// - KIRI (50% = area 2×2):
///   1. Header Brand: Ikon gunung kecil + teks MOTO ODO.
///   2. Angka Odometer Utama (mis. 514,9 km) + sub-teks Trip A • 262,9 km (atau jarak trip aktif saat tracking ON).
///   3. 3 Ikon Status Perawatan (1 Baris): Oli | Rem | Servis.
///   4. Toggle Auto Tracking (sinkron 100% dengan pengaturan Auto Tracking di Dashboard atas & Home Screen Widget).
///   5. Tombol Interaktif GPS ON / OFF (sinkron 100% dengan Dashboard & Home Screen Widget):
///      - Saat GPS/lokasi aktif (ON): Warna tombol & indikator MERAH (#DC2626 / #EF4444), teks "GPS ON • Merekam".
///      - Saat OFF: Background gelap #232834, border tipis, titik abu-abu, teks "GPS OFF".
///   6. Tombol "+ Pasang Widget" (hanya muncul di kartu preview Dashboard bawah untuk memicu requestPinWidget).
/// - KANAN (50% = area 2×2): Peta Always-On 3D MapLibre GL GTA VI (tilt: 60°):
///   - Satu-satunya instance MapLibreMap di Dashboard (mini-map atas memakai CustomPainter ringan agar 60 FPS).
///   - Skala zoom mengikuti rute bermakna terbaru (>= 100m, tidak pernah nyangkut zoom 0,01 km / terpotong).
///   - Berputar real-time mengikuti HybridHeadingController (Kompas saat diam / < 5 km/h, GPS Course saat >= 5 km/h).
class MotoOdoGtaWidgetCard extends StatelessWidget {
  const MotoOdoGtaWidgetCard({
    super.key,
    required this.state,
    this.onTapLeft,
    this.onTapRight,
  });

  final AppState state;
  final VoidCallback? onTapLeft;
  final VoidCallback? onTapRight;

  /// Warna merah tegas untuk tombol & indikator saat GPS/lokasi aktif (ON)
  static const Color gpsActiveRedFill = Color(0xFFDC2626);
  static const Color gpsActiveRedBorder = Color(0xFFEF4444);

  /// Warna status perawatan sesuai aturan rasio sisa km:
  /// remainingKm = intervalKm - (totalKm - lastServiceKm)
  /// remainingRatio = remainingKm / intervalKm
  /// - Hijau: > 30%
  /// - Amber: 10% – 30% (termasuk batasnya)
  /// - Merah: < 10% atau lewat interval
  /// - Netral: nonaktif atau interval tidak valid
  static Color maintenanceStatusColor(
    MaintenanceItem item,
    double currentOdometerKm,
  ) {
    if (!item.enabled || !item.intervalKm.isFinite || item.intervalKm <= 0.0) {
      return AppColors.muted;
    }
    final double usedKm = math.max(0.0, currentOdometerKm - item.lastServiceKm);
    final double remainingKm = item.intervalKm - usedKm;
    final double remainingRatio = remainingKm / item.intervalKm;
    if (remainingRatio < 0.10) {
      return AppColors.danger;
    }
    if (remainingRatio <= 0.30) {
      return AppColors.warning;
    }
    return AppColors.active;
  }

  /// Memilih rute bermakna yang akan ditampilkan pada peta Widget 4x2:
  /// - Saat GPS sedang aktif dan sudah melaju (>= 50 m): gunakan rute aktif live.
  /// - Jika tidak, pilih trip terbaru dengan jarak bermakna (>= 100 m / 0,10 km) agar tidak pernah
  ///   nyangkut pada trip uji coba mikro 0,01 km!
  /// - Fallback ke trip terpanjang yang memiliki >= 2 titik GPS.
  static ({List<List<double>> route, double distanceMeters}) selectDisplayRoute(
    AppState state,
  ) {
    if (state.isRunning &&
        state.activeRoute.length >= 2 &&
        state.activeDistanceMeters >= 50.0) {
      return (
        route: state.activeRoute,
        distanceMeters: state.activeDistanceMeters,
      );
    }

    TripRecord? longestWithRoute;
    for (final TripRecord trip in state.trips) {
      if (trip.route.length >= 2) {
        if (trip.distanceMeters >= 100.0) {
          return (route: trip.route, distanceMeters: trip.distanceMeters);
        }
        if (longestWithRoute == null ||
            trip.distanceMeters > longestWithRoute.distanceMeters) {
          longestWithRoute = trip;
        }
      }
    }

    if (longestWithRoute != null) {
      return (
        route: longestWithRoute.route,
        distanceMeters: longestWithRoute.distanceMeters,
      );
    }

    if (state.isRunning && state.activeRoute.length >= 2) {
      return (
        route: state.activeRoute,
        distanceMeters: state.activeDistanceMeters,
      );
    }

    return (
      route: const <List<double>>[],
      distanceMeters: state.totalMeters,
    );
  }

  Future<void> _handleToggleAutoTracking() async {
    await state.toggleAutoTracking(!state.settings.autoTracking);
  }

  Future<void> _handleToggleGps() async {
    await state.toggleGpsTracking();
  }

  Future<void> _handlePinWidget(BuildContext context) async {
    final bool pinned = await state.requestPinHomeWidget();
    if (!context.mounted) return;
    if (!pinned) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tekan & tahan layar utama HP → pilih Widget → cari MOTO ODO (4×2)',
          ),
          duration: Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) => _buildCard(context),
    );
  }

  Widget _buildCard(BuildContext context) {
    final bool miles = state.settings.useMiles;
    final String unit = miles ? 'mi' : 'km';
    final double displayOdo =
        miles ? state.totalKm * 0.621371 : state.totalKm;
    final String odoValueStr = OdoFormatters.formatDecimal(
      displayOdo,
      decimals: displayOdo >= 100000.0 ? 0 : 1,
    );

    final bool autoTrackingOn = state.settings.autoTracking;
    final bool gpsOn = state.isRunning;

    final double subDistanceMeters =
        (state.isRunning && state.activeDistanceMeters > 0.0)
            ? state.activeDistanceMeters
            : state.tripAMeters;
    final String tripAStr = OdoFormatters.formatDistance(
      subDistanceMeters,
      miles: miles,
      decimals: 1,
    );

    final List<MaintenanceItem> threeItems = state.widgetSummaryMaintenanceTiles;

    final ({List<List<double>> route, double distanceMeters}) selectedRoute =
        selectDisplayRoute(state);

    final String distanceBadge = selectedRoute.distanceMeters > 0.0
        ? OdoFormatters.formatDistance(
            selectedRoute.distanceMeters,
            miles: miles,
            decimals: selectedRoute.distanceMeters >= 100000.0 ? 1 : 2,
          )
        : '';

    final bool customBikeName =
        state.settings.bikeName.trim().isNotEmpty &&
            state.settings.bikeName.trim().toLowerCase() != 'motor utama';

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        final double textScale =
            MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
        final double targetHeight = math.max(
          240.0,
          (width * 0.68) * math.max(1.0, textScale * 0.94),
        );

        return Container(
          constraints: BoxConstraints(minHeight: targetHeight),
          decoration: AppDecorations.glassPanel(
            borderRadius: AppRadius.panelBorder,
          ),
          padding: const EdgeInsets.all(AppSpacing.s12),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // SISI KIRI (50% = Area 2×2):
                // Brand + Odometer + Trip A + 3 Ikon + Auto Tracking Toggle + GPS ON/OFF (Merah saat ON) + Pasang Widget
                Expanded(
                  flex: 1,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: 4.0,
                      top: 2.0,
                      right: 10.0,
                      bottom: 2.0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        InkWell(
                          onTap: onTapLeft,
                          borderRadius: AppRadius.smallBorder,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              if (customBikeName)
                                Row(
                                  children: <Widget>[
                                    const OdoSvgIcon(
                                      AssetRegistry.brandLogo,
                                      size: 16.0,
                                    ),
                                    const SizedBox(width: 6.0),
                                    Expanded(
                                      child: Text(
                                        state.settings.bikeName.toUpperCase(),
                                        style:
                                            AppTypography.labelMedium.copyWith(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.9,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                )
                              else
                                const OdoWordmark(
                                  logoSize: 16.0,
                                  horizontal: true,
                                  fontSize: 11.5,
                                ),
                              const SizedBox(height: 3.0),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text.rich(
                                  TextSpan(
                                    children: <InlineSpan>[
                                      TextSpan(
                                        text: odoValueStr,
                                        style: AppTypography.displayMedium
                                            .copyWith(
                                          fontSize: 26.0,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      TextSpan(
                                        text: ' $unit',
                                        style: AppTypography.titleMedium
                                            .copyWith(
                                          color: AppColors.secondary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                ),
                              ),
                              Text(
                                'Trip A  •  $tripAStr',
                                style: AppTypography.labelMedium.copyWith(
                                  color: AppColors.secondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 5.0),

                        // 3 Ikon Status Perawatan (1 Baris): Oli | Rem | Servis
                        GestureDetector(
                          onTap: onTapLeft,
                          child: Row(
                            children: List<Widget>.generate(
                              threeItems.length,
                              (int idx) {
                                final MaintenanceItem item = threeItems[idx];
                                final Color iconColor = maintenanceStatusColor(
                                  item,
                                  state.totalKm,
                                );
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      left: idx == 0 ? 0.0 : 5.0,
                                    ),
                                    child: Tooltip(
                                      message:
                                          '${item.name}: ${item.statusText(state.totalKm, miles: miles)}',
                                      child: Container(
                                        height: 29.0,
                                        decoration: BoxDecoration(
                                          color: AppColors.surface2,
                                          borderRadius:
                                              BorderRadius.circular(9.0),
                                          border: Border.all(
                                            color: AppColors.alpha(
                                              iconColor,
                                              0.34,
                                            ),
                                          ),
                                        ),
                                        child: Center(
                                          child: OdoSvgIcon(
                                            item.iconAsset,
                                            size: 16.0,
                                            color: iconColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 5.0),

                        // Toggle Auto Tracking (sinkron dengan pengaturan Auto Tracking aplikasi & Home Screen Widget)
                        SizedBox(
                          width: double.infinity,
                          height: 27.0,
                          child: Material(
                            key: const ValueKey<String>(
                              'widget_4x2_auto_tracking_btn',
                            ),
                            color: autoTrackingOn
                                ? const Color(0xFF19332D)
                                : const Color(0xFF1A2029),
                            borderRadius: AppRadius.pillBorder,
                            child: InkWell(
                              onTap: _handleToggleAutoTracking,
                              borderRadius: AppRadius.pillBorder,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9.0,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: autoTrackingOn
                                        ? AppColors.alpha(
                                            AppColors.active,
                                            0.45,
                                          )
                                        : const Color(0x26F1F5F4),
                                    width: 1.0,
                                  ),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Container(
                                      width: 6.5,
                                      height: 6.5,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: autoTrackingOn
                                            ? AppColors.active
                                            : AppColors.muted,
                                      ),
                                    ),
                                    const SizedBox(width: 6.0),
                                    Expanded(
                                      child: Text(
                                        'Auto Tracking',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 10.0,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      autoTrackingOn ? 'ON' : 'OFF',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: autoTrackingOn
                                            ? AppColors.active
                                            : AppColors.muted,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 9.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5.0),

                        // Tombol Toggle Kapsul GPS ON / OFF — MERAH (#DC2626 / #EF4444) saat GPS/lokasi aktif!
                        SizedBox(
                          width: double.infinity,
                          height: 29.0,
                          child: Material(
                            key: const ValueKey<String>(
                              'widget_4x2_gps_toggle_btn',
                            ),
                            color: gpsOn
                                ? gpsActiveRedFill
                                : const Color(0xFF232834),
                            borderRadius: AppRadius.pillBorder,
                            child: InkWell(
                              onTap: _handleToggleGps,
                              borderRadius: AppRadius.pillBorder,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10.0,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: gpsOn
                                        ? gpsActiveRedBorder
                                        : const Color(0x2EF1F5F4),
                                    width: 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Container(
                                      width: 7.5,
                                      height: 7.5,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: gpsOn
                                            ? Colors.white
                                            : AppColors.muted,
                                        border: gpsOn
                                            ? Border.all(
                                                color: const Color(0xFFFCA5A5),
                                                width: 1.2,
                                              )
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(width: 6.0),
                                    Flexible(
                                      child: Text(
                                        gpsOn
                                            ? (state.isPaused
                                                ? 'GPS ON • Jeda'
                                                : 'GPS ON • Merekam')
                                            : 'GPS OFF',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          color: gpsOn
                                              ? Colors.white
                                              : AppColors.secondary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 10.2,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5.0),

                        // Tombol "+ Pasang Widget" (hanya muncul di kartu preview Dashboard bawah)
                        SizedBox(
                          width: double.infinity,
                          height: 28.0,
                          child: Material(
                            color: AppColors.primary,
                            borderRadius: AppRadius.pillBorder,
                            child: InkWell(
                              onTap: () => _handlePinWidget(context),
                              borderRadius: AppRadius.pillBorder,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10.0,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: AppColors.alpha(
                                      AppColors.active,
                                      0.55,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    const Icon(
                                      Icons.add_to_home_screen_rounded,
                                      size: 13.5,
                                      color: AppColors.text,
                                    ),
                                    const SizedBox(width: 5.0),
                                    Flexible(
                                      child: Text(
                                        'Pasang Widget',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 10.2,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // SISI KANAN (50% = Area 2×2): Peta MapLibre GL 3D GTA VI Always-On (Tilt 60°, Skala Rute Akurat, Kompas Real-Time)
                Expanded(
                  flex: 1,
                  child: GtaMapLibre3DNavigationMap(
                    routePoints: selectedRoute.route,
                    distanceBadgeText: distanceBadge,
                    speedKmh: state.speedKmh,
                    gpsHeadingDeg: state.headingDeg,
                    liveLon: state.lastLon,
                    liveLat: state.lastLat,
                    isGpsRunning: state.isRunning,
                    height: targetHeight - 24.0,
                    onTap: onTapRight,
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
