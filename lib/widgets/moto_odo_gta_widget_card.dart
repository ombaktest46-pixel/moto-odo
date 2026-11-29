import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../core/formatters.dart';
import '../theme/app_theme.dart';
import 'odo_svg_icon.dart';
import 'odo_wordmark.dart';

/// Kartu Widget 4×2 (rasio target 2:1) reusable di bagian paling bawah Dashboard.
/// - KIRI (50% = area 2×2):
///   1. Header Brand: Ikon gunung kecil + teks MOTO ODO.
///   2. Angka Odometer Utama (mis. 514,9 km) + sub-teks Trip A • 262,9 km (atau jarak trip aktif saat tracking ON).
///   3. 3 Ikon Status Perawatan (1 Baris): Oli | Rem | Servis.
///   4. Tombol Toggle Kapsul GPS ON / OFF (sinkron 100% dengan switch Auto Tracking di Dashboard atas & Home Screen Widget):
///      - Saat OFF: Background gelap #232834, border tipis, titik abu-abu, teks "GPS OFF".
///      - Saat ON: Background menyala #1E3A2F / aksen neon #FF2A9D, titik indikator menyala, teks "GPS ON • Merekam".
///   5. Tombol "+ Pasang Widget" (hanya muncul di kartu preview Dashboard bawah untuk memicu requestPinWidget).
/// - KANAN (50% = area 2×2): Peta Always-On 3D GTA VI Road View (Tilt 60°, Zoom Z16.5):
///   - Baik saat GPS ON (live mengikuti arah motor) maupun saat OFF (standby menggunakan koordinat & bearing akhir trip terakhir),
///     selalu menampilkan peta jalan 3D miring ala GTA VI lengkap dengan ekstrusi gedung 3D (#222736 opacity 0.85),
///     badan jalan lebar (#2E3446 casing #3E465C), garis rute neon pink (#FF2A9D glow + #FF66B8 core),
///     marker panah motor (▲) di bawah-tengah, titik pink tujuan (●) di ujung atas, teks jarak di kiri atas, dan kompas N.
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

  Future<void> _handleToggleGps() async {
    final bool currentlyOn = state.isRunning || state.settings.autoTracking;
    await state.toggleAutoTracking(!currentlyOn);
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

    final bool gpsActive = state.isRunning || state.settings.autoTracking;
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

    // Pilih rute perjalanan terakhir (atau rute aktif jika sedang berjalan) untuk Always-On 3D GTA VI Road View
    List<List<double>> activeNavRoute = const <List<double>>[];
    String navRouteId = 'preview';
    double navDistanceMeters = 0.0;

    if (state.isRunning && state.activeRoute.length >= 2) {
      activeNavRoute = state.activeRoute;
      navRouteId = 'active_${state.activeRoute.length}';
      navDistanceMeters = state.activeDistanceMeters;
    } else {
      for (final TripRecord trip in state.trips) {
        if (trip.route.length >= 2) {
          activeNavRoute = trip.route;
          navRouteId = trip.id;
          navDistanceMeters = trip.distanceMeters;
          break;
        }
      }
    }

    if (navDistanceMeters <= 0.0) {
      if (state.trips.isNotEmpty && state.trips.first.distanceMeters > 0.0) {
        navDistanceMeters = state.trips.first.distanceMeters;
      } else {
        navDistanceMeters = state.totalMeters > 0.0 ? state.totalMeters : 4540.0;
      }
    }

    final List<List<double>> simplifiedNavRoute = activeNavRoute.length >= 2
        ? RouteGeometrySimplifier.simplifyRoute(
            activeNavRoute,
            tolerance: 0.00015,
            cacheKey: 'gta_nav_$navRouteId',
          )
        : const <List<double>>[];

    // Hitung bearing kamera (mengikuti arah hadap/heading perjalanan saat GPS ON,
    // atau arah segmen akhir trip terakhir saat GPS OFF)
    double cameraBearingDeg = 0.0;
    if (state.isRunning && state.headingDeg.isFinite && state.headingDeg != 0.0) {
      cameraBearingDeg = state.headingDeg;
    } else if (simplifiedNavRoute.length >= 2) {
      final List<double> pA = simplifiedNavRoute[simplifiedNavRoute.length - 2];
      final List<double> pB = simplifiedNavRoute.last;
      final double dLon = pB[0] - pA[0];
      final double dLat = pB[1] - pA[1];
      if (dLon.abs() > 1e-7 || dLat.abs() > 1e-7) {
        cameraBearingDeg = (math.atan2(dLon, dLat) * 180.0 / math.pi) % 360.0;
      }
    }

    final String distanceBadge = OdoFormatters.formatDistance(
      navDistanceMeters,
      miles: miles,
      decimals: navDistanceMeters >= 100000.0 ? 1 : 2,
    );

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
          212.0,
          (width * 0.60) * math.max(1.0, textScale * 0.94),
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
                // SISI KIRI (50% = Area 2×2): Header Brand + Odometer + Trip A + 3 Ikon + Tombol GPS ON/OFF + Pasang Widget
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
                                          fontSize: 27.0,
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
                                        height: 31.0,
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
                                            size: 17.0,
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

                        // Tombol Toggle Kapsul GPS ON / OFF (tepat di bawah 3 ikon perawatan, sinkron 100%)
                        SizedBox(
                          width: double.infinity,
                          height: 29.0,
                          child: Material(
                            color: gpsActive
                                ? const Color(0xFF1E3A2F)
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
                                    color: gpsActive
                                        ? const Color(0x8CFF2A9D)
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
                                        color: gpsActive
                                            ? const Color(0xFFFF4DB2)
                                            : AppColors.muted,
                                      ),
                                    ),
                                    const SizedBox(width: 6.0),
                                    Flexible(
                                      child: Text(
                                        gpsActive
                                            ? 'GPS ON • Merekam'
                                            : 'GPS OFF',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          color: gpsActive
                                              ? AppColors.text
                                              : AppColors.secondary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 10.5,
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
                          height: 29.0,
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
                                          fontSize: 10.5,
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

                // SISI KANAN (50% = Area 2×2): Peta Always-On 3D GTA VI Road View (Tilt 60°, Zoom Z16.5)
                Expanded(
                  flex: 1,
                  child: GtaAngledNavigationMinimap(
                    routePoints: simplifiedNavRoute,
                    distanceBadgeText: distanceBadge,
                    cameraBearingDeg: cameraBearingDeg,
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

/// Peta Always-On 3D GTA VI Road View (Perspektif Miring Tilt 60°, Zoom Z16.5)
/// - Selalu menampilkan peta jalan 3D miring ala GTA VI baik saat GPS ON maupun saat GPS OFF (standby).
/// - Dilengkapi ekstrusi blok gedung 3D (#222736, opacity 0.85) di kiri-kanan jalan,
///   badan jalan lebar (#2E3446 dengan casing #3E465C), garis rute neon pink (#FF2A9D glow + #FF66B8 core),
///   marker panah motor (▲) menghadap lurus ke atas di bawah-tengah, marker titik pink (●) di ujung atas,
///   teks jarak di kiri atas, dan kompas N bulat hitam-putih.
class GtaAngledNavigationMinimap extends StatelessWidget {
  const GtaAngledNavigationMinimap({
    super.key,
    required this.routePoints,
    required this.distanceBadgeText,
    this.cameraBearingDeg = 0.0,
    this.height = 188.0,
    this.onTap,
  });

  final List<List<double>> routePoints;
  final String distanceBadgeText;
  final double cameraBearingDeg;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: const Color(0xFF181C26),
            borderRadius: AppRadius.tileBorder,
            border: Border.all(
              color: const Color(0x24F1F5F4),
              width: 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Kanvas Perspektif 3D Miring (Tilt 60°, Z16.5: 3D Buildings + Road + Side Streets + Neon Pink Route + Markers)
              IgnorePointer(
                child: CustomPaint(
                  painter: _GtaAngledNavPainter(
                    routePoints: routePoints,
                  ),
                ),
              ),

              // Pojok Kiri Atas: Teks Jarak Trip Aktif / Terakhir (mis. 4,54 km) dengan shadow hitam tipis
              Positioned(
                top: 8.0,
                left: 8.0,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7.0,
                      vertical: 3.0,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xD9111318),
                      borderRadius: BorderRadius.circular(8.0),
                      border: Border.all(
                        color: const Color(0x2EF1F5F4),
                        width: 0.8,
                      ),
                    ),
                    child: Text(
                      distanceBadgeText,
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 10.5,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
              ),

              // Pojok Kanan Atas: Lingkaran hitam kecil dengan huruf N putih
              Positioned(
                top: 8.0,
                right: 8.0,
                child: IgnorePointer(
                  child: Container(
                    width: 22.0,
                    height: 22.0,
                    decoration: BoxDecoration(
                      color: const Color(0xFF111318),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0x52F1F5F4),
                        width: 1.1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'N',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10.0,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GtaAngledNavPainter extends CustomPainter {
  const _GtaAngledNavPainter({
    required this.routePoints,
  });

  final List<List<double>> routePoints;

  // Palet Warna Persis gta_night.json (BAGIAN 1 & BAGIAN 2)
  static const Color _bgDark = Color(0xFF181C26);
  static const Color _parkGreen = Color(0xFF1B2626);
  static const Color _waterDark = Color(0xFF121824);
  static const Color _bldgWall3D = Color(0xD9222736); // #222736 opacity 0.85
  static const Color _bldgRoof3D = Color(0xE6293042);
  static const Color _bldgEdge3D = Color(0x553E465C);
  static const Color _roadBody = Color(0xFF2E3446);
  static const Color _roadEdge = Color(0xFF3E465C);
  static const Color _pinkOuterGlow = Color(0x59FF2A9D); // #FF2A9D opacity 35%, width 10.0
  static const Color _pinkCoreNeon = Color(0xFFFF66B8);  // #FF66B8 solid core, width 4.5
  static const Color _pinkEndDot = Color(0xFFFF4DB2);
  static const Color _markerBlack = Color(0xFF111318);

  /// Proyeksi perspektif 3D miring ke depan (Camera Tilt 60°, Zoom Z16.5):
  /// - u in [-1..1]: posisi lateral jalan (kiri ke kanan)
  /// - v in [0..1]: jarak ke depan dari posisi motor di bawah (v=0) menuju titik tujuan di atas (v=1)
  Offset _projectPerspective(double u, double v, Size size) {
    final double depthScale = 1.0 - 0.46 * v; // Efek perspektif tilt 60°
    final double screenY =
        size.height * (0.82 - 0.65 * math.pow(v.clamp(0.0, 1.15), 0.85));
    final double screenX =
        size.width * 0.50 + (u * size.width * 0.42 * depthScale);
    return Offset(screenX, screenY);
  }

  /// Menghasilkan titik-titik jalur navigasi ternormalisasi (u, v) dari koordinat GPS asli
  /// yang dirotasi mengikuti arah laju motor (heading-up).
  List<Offset> _buildNormalizedNavCurve() {
    if (routePoints.length >= 2) {
      final int count = math.min(routePoints.length, 28);
      final int startIdx = math.max(0, routePoints.length - count);
      final List<List<double>> slice = routePoints.sublist(startIdx);

      final double startLon = slice.first[0];
      final double startLat = slice.first[1];
      final double endLon = slice.last[0];
      final double endLat = slice.last[1];

      final double dLon = endLon - startLon;
      final double dLat = endLat - startLat;
      final double chordLen = math.sqrt(dLon * dLon + dLat * dLat);

      if (chordLen > 1e-6) {
        final double dirX = dLon / chordLen;
        final double dirY = dLat / chordLen;

        final List<Offset> rawUv = <Offset>[];
        double maxAbsU = 0.08;
        for (int i = 0; i < slice.length; i++) {
          final double relX = slice[i][0] - startLon;
          final double relY = slice[i][1] - startLat;
          final double forward = (relX * dirX + relY * dirY) / chordLen;
          final double lateral = (relX * (-dirY) + relY * dirX) / chordLen;
          final double progress = i / math.max(1, slice.length - 1);
          final double v = (forward * 0.65 + progress * 0.35).clamp(0.0, 1.0);
          if (lateral.abs() > maxAbsU) {
            maxAbsU = lateral.abs();
          }
          rawUv.add(Offset(lateral, v));
        }

        final List<Offset> normalized = <Offset>[];
        for (int i = 0; i < rawUv.length; i++) {
          final double t = i / math.max(1, rawUv.length - 1);
          double u = (rawUv[i].dx / (maxAbsU * 1.35)).clamp(-0.62, 0.62);
          u = u * 0.72 + (0.24 * math.sin(t * math.pi * 1.15) + 0.16 * t);
          normalized.add(Offset(u.clamp(-0.65, 0.65), t));
        }
        return normalized;
      }
    }

    // Fallback kurva jalan raya 3D GTA VI saat belum ada titik GPS
    const int steps = 20;
    final List<Offset> fallback = <Offset>[];
    for (int i = 0; i <= steps; i++) {
      final double v = i / steps;
      final double u =
          0.26 * math.sin(v * math.pi * 0.95) + 0.14 * (v * v);
      fallback.add(Offset(u, v));
    }
    return fallback;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // 1. Background / Lahan (#181C26)
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _bgDark,
    );

    // 2. Area Taman (#1B2626) & Air (#121824) di kejauhan
    final Path parkArea = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * 0.36, 0)
      ..lineTo(size.width * 0.24, size.height * 0.30)
      ..lineTo(0, size.height * 0.34)
      ..close();
    canvas.drawPath(
      parkArea,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _parkGreen,
    );

    final Path waterArea = Path()
      ..moveTo(size.width * 0.76, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height * 0.24)
      ..lineTo(size.width * 0.68, size.height * 0.16)
      ..close();
    canvas.drawPath(
      waterArea,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _waterDark,
    );

    final List<Offset> uvCurve = _buildNormalizedNavCurve();

    // 3. Gambar simpang / jalan cabang perspektif (Side Streets) dengan #2E3446 & casing #3E465C
    _drawSideStreets(canvas, size, uvCurve);

    // 4. Gambar Badan Jalan Utama Perspektif 3D (#2E3446 dengan casing #3E465C)
    _drawPerspectiveMainRoad(canvas, size, uvCurve);

    // 5. Gambar Blok Gedung 3D (fill-extrusion #222736, opacity 0.85) di kiri-kanan jalan
    _drawExtruded3DBuildings(canvas, size, uvCurve);

    // 6. Proyeksi titik-titik Garis Rute GPS Neon Pink di tengah badan jalan
    final List<Offset> screenPts = uvCurve
        .map((Offset uv) => _projectPerspective(uv.dx, uv.dy, size))
        .toList(growable: false);

    if (screenPts.length >= 2) {
      final Path routePath = _buildSmoothPath(screenPts);

      // Layer glow bawah: lineColor "#FF2A9D", lineOpacity 0.35, lineWidth 10.0
      canvas.drawPath(
        routePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _pinkOuterGlow,
      );

      // Layer inti atas: lineColor "#FF66B8", lineWidth 4.5, lineCap round, lineJoin round
      canvas.drawPath(
        routePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _pinkCoreNeon,
      );

      // 7. Di ujung atas jalur rute: Lingkaran pink solid (#FF4DB2) berbingkai hitam tipis (#111318)
      final Offset destPt = screenPts.last;
      canvas.drawCircle(
        destPt,
        8.5,
        Paint()
          ..style = PaintingStyle.fill
          ..color = _pinkOuterGlow,
      );
      canvas.drawCircle(
        destPt,
        5.8,
        Paint()
          ..style = PaintingStyle.fill
          ..color = _markerBlack,
      );
      canvas.drawCircle(
        destPt,
        4.4,
        Paint()
          ..style = PaintingStyle.fill
          ..color = _pinkEndDot,
      );

      // 8. Di bagian bawah-tengah kotak peta: Lingkaran hitam (#111318) berisi panah putih (▲) menghadap lurus ke atas
      final Offset bikePt = screenPts.first;
      _drawMotorcycleArrowMarker(canvas, bikePt, -math.pi / 2.0);
    }
  }

  /// Merender blok-blok bangunan 3D (fill-extrusion #222736, opacity 0.85) di kiri & kanan jalan raya
  void _drawExtruded3DBuildings(
    Canvas canvas,
    Size size,
    List<Offset> uvCurve,
  ) {
    final Paint wallPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = _bldgWall3D;
    final Paint roofPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = _bldgRoof3D;
    final Paint edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = _bldgEdge3D;

    // Spesifikasi footprint gedung di kiri & kanan koridor jalan (uMin, uMax, vMin, vMax, heightPx)
    const List<(double, double, double, double, double)> buildingSpecs =
        <(double, double, double, double, double)>[
      (-1.05, -0.46, 0.04, 0.26, 9.5),
      (-1.10, -0.48, 0.44, 0.66, 8.0),
      (0.46, 1.08, 0.08, 0.30, 10.5),
      (0.48, 1.12, 0.46, 0.70, 8.5),
      (-1.05, -0.44, 0.78, 0.96, 6.5),
    ];

    for (final (double u0, double u1, double v0, double v1, double hPx)
        in buildingSpecs) {
      final int idx0 =
          ((v0 * (uvCurve.length - 1)).round()).clamp(0, uvCurve.length - 1);
      final int idx1 =
          ((v1 * (uvCurve.length - 1)).round()).clamp(0, uvCurve.length - 1);
      final double roadU0 = uvCurve[idx0].dx;
      final double roadU1 = uvCurve[idx1].dx;

      final List<Offset> basePts = <Offset>[
        _projectPerspective(roadU0 + u0, v0, size),
        _projectPerspective(roadU0 + u1, v0, size),
        _projectPerspective(roadU1 + u1, v1, size),
        _projectPerspective(roadU1 + u0, v1, size),
      ];

      final List<Offset> roofPts = basePts
          .map((Offset p) => p.translate(0.0, -hPx))
          .toList(growable: false);

      // Dinding samping 3D (extrusion walls)
      final Path wallPath = Path()
        ..moveTo(basePts[0].dx, basePts[0].dy)
        ..lineTo(basePts[1].dx, basePts[1].dy)
        ..lineTo(basePts[2].dx, basePts[2].dy)
        ..lineTo(roofPts[2].dx, roofPts[2].dy)
        ..lineTo(roofPts[1].dx, roofPts[1].dy)
        ..lineTo(roofPts[0].dx, roofPts[0].dy)
        ..close();
      canvas.drawPath(wallPath, wallPaint);

      // Atap gedung 3D
      final Path roofPath = Path()
        ..moveTo(roofPts[0].dx, roofPts[0].dy)
        ..lineTo(roofPts[1].dx, roofPts[1].dy)
        ..lineTo(roofPts[2].dx, roofPts[2].dy)
        ..lineTo(roofPts[3].dx, roofPts[3].dy)
        ..close();
      canvas.drawPath(roofPath, roofPaint);
      canvas.drawPath(roofPath, edgePaint);
    }
  }

  void _drawSideStreets(Canvas canvas, Size size, List<Offset> uvCurve) {
    final Offset mid1 = uvCurve[(uvCurve.length * 0.35).floor()];
    final Offset mid2 = uvCurve[(uvCurve.length * 0.72).floor()];

    final List<List<Offset>> branches = <List<Offset>>[
      <Offset>[
        _projectPerspective(
          mid1.dx - 1.35,
          (mid1.dy - 0.08).clamp(0.0, 1.0),
          size,
        ),
        _projectPerspective(mid1.dx, mid1.dy, size),
        _projectPerspective(
          mid1.dx + 1.35,
          (mid1.dy + 0.08).clamp(0.0, 1.0),
          size,
        ),
      ],
      <Offset>[
        _projectPerspective(
          mid2.dx - 1.40,
          (mid2.dy + 0.05).clamp(0.0, 1.0),
          size,
        ),
        _projectPerspective(mid2.dx, mid2.dy, size),
        _projectPerspective(
          mid2.dx + 1.30,
          (mid2.dy - 0.06).clamp(0.0, 1.0),
          size,
        ),
      ],
    ];

    final Paint edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _roadEdge;

    final Paint bodyPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _roadBody;

    for (final List<Offset> branch in branches) {
      final Path p = _buildSmoothPath(branch);
      canvas.drawPath(p, edgePaint);
      canvas.drawPath(p, bodyPaint);
    }
  }

  void _drawPerspectiveMainRoad(Canvas canvas, Size size, List<Offset> uvCurve) {
    if (uvCurve.length < 2) return;

    final List<Offset> extendedUv = <Offset>[
      Offset(
        uvCurve.first.dx - (uvCurve[1].dx - uvCurve.first.dx) * 1.8,
        -0.22,
      ),
      ...uvCurve,
      Offset(
        uvCurve.last.dx +
            (uvCurve.last.dx - uvCurve[uvCurve.length - 2].dx) * 1.6,
        1.14,
      ),
    ];

    final List<Offset> leftEdge = <Offset>[];
    final List<Offset> rightEdge = <Offset>[];

    for (int i = 0; i < extendedUv.length; i++) {
      final Offset uv = extendedUv[i];
      const double roadHalfWidthU = 0.27;
      leftEdge.add(_projectPerspective(uv.dx - roadHalfWidthU, uv.dy, size));
      rightEdge.add(_projectPerspective(uv.dx + roadHalfWidthU, uv.dy, size));
    }

    final Path roadPolygon = Path()
      ..moveTo(leftEdge.first.dx, leftEdge.first.dy);
    for (int i = 1; i < leftEdge.length; i++) {
      roadPolygon.lineTo(leftEdge[i].dx, leftEdge[i].dy);
    }
    for (int i = rightEdge.length - 1; i >= 0; i--) {
      roadPolygon.lineTo(rightEdge[i].dx, rightEdge[i].dy);
    }
    roadPolygon.close();

    // Isi badan jalan utama (#2E3446)
    canvas.drawPath(
      roadPolygon,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _roadBody,
    );

    // Garis tepi jalan halus (#3E465C)
    final Paint borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _roadEdge;

    canvas.drawPath(_buildSmoothPath(leftEdge), borderPaint);
    canvas.drawPath(_buildSmoothPath(rightEdge), borderPaint);
  }

  void _drawMotorcycleArrowMarker(
    Canvas canvas,
    Offset center,
    double angleRad,
  ) {
    const double radius = 10.5;

    canvas.drawCircle(
      center.translate(0, 1.5),
      radius + 1.2,
      Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0x66000000),
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _markerBlack,
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xD9F1F5F4),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angleRad + math.pi / 2.0);

    const double s = radius * 0.56;
    final Path arrow = Path()
      ..moveTo(0, -s * 1.06)
      ..lineTo(s * 0.86, s * 0.86)
      ..lineTo(0, s * 0.34)
      ..lineTo(-s * 0.86, s * 0.86)
      ..close();

    canvas.drawPath(
      arrow,
      Paint()
        ..style = PaintingStyle.fill
        ..color = Colors.white,
    );
    canvas.restore();
  }

  Path _buildSmoothPath(List<Offset> pts) {
    final Path path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      path.lineTo(pts.last.dx, pts.last.dy);
      return path;
    }
    for (int i = 0; i < pts.length - 1; i++) {
      final Offset curr = pts[i];
      final Offset next = pts[i + 1];
      final double midX = (curr.dx + next.dx) * 0.5;
      final double midY = (curr.dy + next.dy) * 0.5;
      if (i == 0) {
        path.lineTo(midX, midY);
      } else {
        path.quadraticBezierTo(curr.dx, curr.dy, midX, midY);
      }
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  @override
  bool shouldRepaint(covariant _GtaAngledNavPainter oldDelegate) {
    return !identical(oldDelegate.routePoints, routePoints) &&
        oldDelegate.routePoints.length != routePoints.length;
  }
}
