import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import 'odo_svg_icon.dart';
import 'odo_wordmark.dart';
import 'route_canvas.dart';

/// Kartu Widget 4×2 (rasio target 2:1) reusable di bagian paling bawah Dashboard.
/// - KIRI (50% = area 2×2): Nama motor / MOTO ODO, Total Odometer besar + km, Trip A satu baris,
///   tepat TIGA ikon perawatan sejajar (Oli | Rem | Servis), dan tombol "+ Pasang Widget" ke Home Screen.
/// - KANAN (50% = area 2×2): Mini-map Vector HD Gaya GTA VI yang auto-zoom (fit bounds + padding 15%)
///   membungkus SEMUA riwayat perjalanan (allTrips) dengan garis rute neon pink, titik-titik riwayat,
///   badge jarak total di pojok kiri atas, dan kompas N bulat hitam-putih di pojok kanan atas.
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
    final bool miles = state.settings.useMiles;
    final String unit = miles ? 'mi' : 'km';
    final double displayOdo =
        miles ? state.totalKm * 0.621371 : state.totalKm;
    final String odoValueStr = OdoFormatters.formatDecimal(
      displayOdo,
      decimals: displayOdo >= 100000.0 ? 0 : 1,
    );
    final String tripAStr = OdoFormatters.formatDistance(
      state.tripAMeters,
      miles: miles,
      decimals: 1,
    );

    final List<MaintenanceItem> threeItems = state.widgetSummaryMaintenanceTiles;

    // Kumpulkan SEMUA rute dari seluruh riwayat perjalanan (allTrips) + rute aktif jika sedang berjalan
    final List<MapRouteEntry> allRouteEntries = <MapRouteEntry>[];
    double totalTripsDistanceMeters = 0.0;

    for (final TripRecord trip in state.trips) {
      totalTripsDistanceMeters += trip.distanceMeters;
      if (trip.route.isNotEmpty) {
        allRouteEntries.add(
          MapRouteEntry(
            id: trip.id,
            points: trip.route,
            selected: true,
            distanceMeters: trip.distanceMeters,
            title: trip.title,
          ),
        );
      }
    }

    if (state.isRunning && state.activeRoute.isNotEmpty) {
      totalTripsDistanceMeters += state.activeDistanceMeters;
      allRouteEntries.add(
        MapRouteEntry(
          id: 'active_live_route',
          points: state.activeRoute,
          selected: true,
          distanceMeters: state.activeDistanceMeters,
        ),
      );
    }

    final bool hasAnyRoutes = allRouteEntries.isNotEmpty;
    final double badgeMeters = totalTripsDistanceMeters > 0.0
        ? totalTripsDistanceMeters
        : state.totalMeters;

    final String? distanceBadge = hasAnyRoutes
        ? OdoFormatters.formatDistance(
            badgeMeters,
            miles: miles,
            decimals: badgeMeters >= 100000.0 ? 1 : 2,
          )
        : null;

    final bool customBikeName =
        state.settings.bikeName.trim().isNotEmpty &&
            state.settings.bikeName.trim().toLowerCase() != 'motor utama';

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        final double textScale =
            MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
        // Rasio target 2:1 + ruang untuk tombol pill "Pasang Widget"
        final double targetHeight = math.max(
          184.0,
          (width * 0.54) * math.max(1.0, textScale * 0.92),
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
                // SISI KIRI (50% = Area 2×2): Brand + Odometer + Trip A + 3 Ikon (Oli, Rem, Servis) + Tombol Pasang Widget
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
                              const SizedBox(height: 4.0),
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
                                          fontSize: 28.0,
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
                        const SizedBox(height: 6.0),

                        // Tepat TIGA ikon sejajar: Oli | Rem | Servis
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
                                        height: 34.0,
                                        decoration: BoxDecoration(
                                          color: AppColors.surface2,
                                          borderRadius:
                                              BorderRadius.circular(10.0),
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
                                            size: 18.0,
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
                        const SizedBox(height: 6.0),

                        // Tombol Pill Kontras Hijau/Teal "+ Pasang Widget" ke Home Screen
                        SizedBox(
                          width: double.infinity,
                          height: 32.0,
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
                                      size: 14.5,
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
                                          fontSize: 11.0,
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

                // SISI KANAN (50% = Area 2×2): Mini-Map Vector HD GTA VI Close-Up Zoom (+1.75 level)
                // Menampilkan jaringan garis rute neon pink & titik-titik riwayat secara besar, tegas, dan detail
                Expanded(
                  flex: 1,
                  child: RouteCanvas(
                    points: const <List<double>>[],
                    multiRoutes: allRouteEntries,
                    height: targetHeight - 24.0,
                    interactive: false,
                    showPreviewWhenEmpty: true,
                    fitPaddingPx: 14.0,
                    zoomOffset: 1.75,
                    focusLatestOnCloseUp: true,
                    cameraTiltDeg: 40.0,
                    distanceBadgeText: distanceBadge,
                    distanceBadgeTopLeft: true,
                    fallbackCenterLon: state.lastLon,
                    fallbackCenterLat: state.lastLat,
                    borderRadius: AppRadius.tileBorder,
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
