import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/asset_registry.dart';
import '../../core/dark_map_engine.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/gta_maplibre_view.dart';
import '../../widgets/odo_svg_icon.dart';

Future<void> showFullMapSheet(
  BuildContext context, {
  required AppState state,
  List<List<double>>? customRoute,
  List<MapRouteEntry>? multiRoutes,
  String? title,
  String? subtitle,
  DarkMapMode initialMode = DarkMapMode.minimalistDark,
  bool followLive = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => FullMapSheet(
      state: state,
      customRoute: customRoute,
      multiRoutes: multiRoutes,
      title: title,
      subtitle: subtitle,
      initialMode: initialMode,
      followLive: followLive,
    ),
  );
}

class FullMapSheet extends StatelessWidget {
  const FullMapSheet({
    super.key,
    required this.state,
    this.customRoute,
    this.multiRoutes,
    this.title,
    this.subtitle,
    this.initialMode = DarkMapMode.minimalistDark,
    this.followLive = false,
  });

  final AppState state;
  final List<List<double>>? customRoute;
  final List<MapRouteEntry>? multiRoutes;
  final String? title;
  final String? subtitle;
  final DarkMapMode initialMode;
  final bool followLive;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final bool miles = state.settings.useMiles;
        final List<List<double>> route = customRoute ??
            (state.isRunning && state.activeRoute.isNotEmpty
                ? state.activeRoute
                : state.latestSparklineRoute);

        final double displaySpeed =
            miles ? state.speedKmh * 0.621371 : state.speedKmh;
        final bool isLiveNavigation =
            followLive && (multiRoutes == null || multiRoutes!.isEmpty);
        final String navDistanceBadge = OdoFormatters.formatDistance(
          state.isRunning && state.activeDistanceMeters > 0.0
              ? state.activeDistanceMeters
              : state.totalMeters,
          miles: miles,
          decimals: 2,
        );

        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.94,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppLayout.gutter,
                  AppSpacing.s12,
                  AppLayout.gutter,
                  AppSpacing.s8,
                ),
                child: Row(
                  children: <Widget>[
                    OdoIconButton(
                      iconAsset: AssetRegistry.navBack,
                      tooltip: 'Tutup peta layar penuh',
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title ?? 'Peta Gelap Minimalis',
                            style: AppTypography.titleLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            subtitle ??
                                (state.isRunning
                                    ? 'Pelacakan GPS langsung • ${route.length} titik koordinat'
                                    : '${route.length} titik rute terekam'),
                            style: AppTypography.labelMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (state.isRunning)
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
                            Text(
                              OdoFormatters.formatDecimal(
                                displaySpeed,
                                decimals: 0,
                              ),
                              style: AppTypography.numericMedium.copyWith(
                                color: AppColors.active,
                              ),
                            ),
                            const SizedBox(width: 4.0),
                            Text(
                              miles ? 'mph' : 'km/j',
                              style: AppTypography.labelSmall,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppLayout.gutter,
                    0.0,
                    AppLayout.gutter,
                    AppSpacing.s16,
                  ),
                  child: LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                      if (isLiveNavigation) {
                        return GtaMapLibre3DNavigationMap(
                          routePoints: route,
                          distanceBadgeText: navDistanceBadge,
                          speedKmh: state.speedKmh,
                          gpsHeadingDeg: state.headingDeg,
                          liveLon: state.lastLon,
                          liveLat: state.lastLat,
                          isGpsRunning: state.isRunning,
                          height: constraints.maxHeight,
                        );
                      }
                      return GtaMapLibreHistoryMap(
                        points: route,
                        multiRoutes: multiRoutes,
                        height: constraints.maxHeight,
                        initialDarkMode: initialMode,
                        fallbackCenterLon: state.lastLon,
                        fallbackCenterLat: state.lastLat,
                        borderRadius: AppRadius.panelBorder,
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
