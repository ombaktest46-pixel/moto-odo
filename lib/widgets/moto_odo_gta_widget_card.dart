import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import 'odo_svg_icon.dart';
import 'odo_wordmark.dart';
import 'route_canvas.dart';

/// Kartu Widget 4×2 (rasio target 2:1) reusable di bagian paling bawah Dashboard.
/// - KIRI (50% = area 2×2): Nama motor / MOTO ODO, Total Odometer besar + km, Trip A satu baris,
///   dan tepat TIGA ikon perawatan sejajar: Oli | Rem | Servis.
/// - KANAN (50% = area 2×2): Mini-map 2D navy, rute pink, panah awal, titik pink akhir,
///   kompas N, dan badge jarak.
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
    final TripRecord? latestValidTrip = state.latestTripWithValidRoute;
    final List<List<double>> routePoints = state.isRunning &&
            state.activeRoute.isNotEmpty
        ? state.activeRoute
        : (latestValidTrip?.route ?? const <List<double>>[]);
    final double? routeDistanceMeters = state.isRunning &&
            state.activeRoute.isNotEmpty
        ? state.activeDistanceMeters
        : latestValidTrip?.distanceMeters;

    final String? distanceBadge = (routePoints.isNotEmpty &&
            routeDistanceMeters != null)
        ? OdoFormatters.formatDistance(
            routeDistanceMeters,
            miles: miles,
            decimals: 2,
          )
        : null;

    final String? statusBadge = state.isLatestRouteFromOlderTrip
        ? 'Rute terakhir tersedia'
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
        // Rasio target 2:1, tinggi dapat menyesuaikan bila pembesaran teks aktif
        final double targetHeight = math.max(
          156.0,
          (width * 0.50) * math.max(1.0, textScale * 0.92),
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
                // SISI KIRI (50% = Area 2×2): Nama Motor / MOTO ODO + Odometer + Trip A + 3 Ikon (Oli, Rem, Servis)
                Expanded(
                  flex: 1,
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: AppRadius.tileBorder,
                    child: InkWell(
                      onTap: onTapLeft,
                      borderRadius: AppRadius.tileBorder,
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
                                      style: AppTypography.labelMedium.copyWith(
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
                                        fontSize: 30.0,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    TextSpan(
                                      text: ' $unit',
                                      style:
                                          AppTypography.titleMedium.copyWith(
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
                            const SizedBox(height: 8.0),
                            // Tepat TIGA ikon sejajar: Oli | Rem | Servis
                            Row(
                              children: List<Widget>.generate(
                                threeItems.length,
                                (int idx) {
                                  final MaintenanceItem item = threeItems[idx];
                                  final Color iconColor =
                                      maintenanceStatusColor(
                                    item,
                                    state.totalKm,
                                  );
                                  return Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        left: idx == 0 ? 0.0 : 6.0,
                                      ),
                                      child: Tooltip(
                                        message:
                                            '${item.name}: ${item.statusText(state.totalKm, miles: miles)}',
                                        child: Container(
                                          height: 38.0,
                                          decoration: BoxDecoration(
                                            color: AppColors.surface2,
                                            borderRadius:
                                                BorderRadius.circular(11.0),
                                            border: Border.all(
                                              color: AppColors.alpha(
                                                iconColor,
                                                0.32,
                                              ),
                                            ),
                                          ),
                                          child: Center(
                                            child: OdoSvgIcon(
                                              item.iconAsset,
                                              size: 20.0,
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
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // SISI KANAN (50% = Area 2×2): Mini-Map 2D Navy + Rute Pink + Panah Awal + Titik Pink Akhir + Kompas N + Badge Jarak
                Expanded(
                  flex: 1,
                  child: RouteCanvas(
                    points: routePoints,
                    height: targetHeight - 24.0,
                    interactive: false,
                    showPreviewWhenEmpty: true,
                    distanceBadgeText: distanceBadge,
                    statusBadgeText: statusBadge,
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
