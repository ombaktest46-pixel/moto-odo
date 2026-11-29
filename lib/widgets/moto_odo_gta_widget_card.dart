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
/// - KIRI (50% = area 2×2): Nama motor / MOTO ODO, Total Odometer besar + km, Trip A satu baris,
///   tepat TIGA ikon perawatan sejajar (Oli | Rem | Servis), dan tombol "+ Pasang Widget" ke Home Screen.
/// - KANAN (50% = area 2×2): Peta Navigasi Jalan GTA VI (Perspektif Miring / Angled 3D GPS Navigation):
///   - Sudut pandang miring ke depan (tilted/pitched perspective) fokus close-up ke jalan & rute perjalanan
///     aktif/terakhir sehingga badan jalan terlihat lebar dari bawah mengarah ke atas.
///   - Marker Posisi Motor (Panah ▲ putih dalam lingkaran hitam #111318) di bagian bawah-tengah.
///   - Garis Rute GPS Neon Pink (#FF2A9D outer glow + #FF4DB2 core) tanpa MaskFilter.blur berat
///     mengalir ke depan mengikuti lekukan jalan menuju Marker Tujuan (Titik Pink ● #FF4DB2) di bagian atas.
///   - Indikator jarak di pojok kiri atas & kompas N bulat hitam-putih.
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

    // Pilih rute perjalanan terakhir (atau rute aktif jika sedang berjalan) sebagai jalur navigasi aktif GTA VI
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
      double sumTrips = 0.0;
      for (final TripRecord t in state.trips) {
        sumTrips += t.distanceMeters;
      }
      navDistanceMeters = sumTrips > 0.0 ? sumTrips : state.totalMeters;
    }

    final List<List<double>> simplifiedNavRoute = activeNavRoute.length >= 2
        ? RouteGeometrySimplifier.simplifyRoute(
            activeNavRoute,
            tolerance: 0.00015,
            cacheKey: 'gta_nav_$navRouteId',
          )
        : const <List<double>>[];

    final String distanceBadge = OdoFormatters.formatDistance(
      navDistanceMeters > 0.0 ? navDistanceMeters : 4540.0,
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

                // SISI KANAN (50% = Area 2×2): Peta Navigasi Jalan GTA VI (Perspektif Miring / Angled 3D GPS)
                Expanded(
                  flex: 1,
                  child: GtaAngledNavigationMinimap(
                    routePoints: simplifiedNavRoute,
                    distanceBadgeText: distanceBadge,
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

/// Peta Navigasi Jalan GTA VI (Perspektif Miring / Angled 3D GPS Minimap)
/// - Ringan 60 FPS (Static RepaintBoundary + CustomPainter, tanpa MaskFilter.blur berat, tanpa MapController ganda).
/// - Sudut pandang miring ke depan (tilted perspective) sehingga badan jalan terlihat lebar di bagian bawah
///   (posisi motor) dan mengecil/mengarah ke depan menuju titik tujuan di bagian atas.
class GtaAngledNavigationMinimap extends StatelessWidget {
  const GtaAngledNavigationMinimap({
    super.key,
    required this.routePoints,
    required this.distanceBadgeText,
    this.height = 160.0,
    this.onTap,
  });

  final List<List<double>> routePoints;
  final String distanceBadgeText;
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
              // Kanvas Perspektif 3D Miring (Road + Side Streets + Neon Pink Route + Markers)
              IgnorePointer(
                child: CustomPaint(
                  painter: _GtaAngledNavPainter(
                    routePoints: routePoints,
                  ),
                ),
              ),

              // Pojok Kiri Atas: Teks Jarak Tempuh dengan outline gelap halus (mis. 4,54 km)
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

              // Pojok Kanan Atas: Lingkaran kecil hitam dengan huruf N putih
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

  static const Color _bgDark = Color(0xFF181C26);
  static const Color _blockFill = Color(0xFF1E2330);
  static const Color _roadBody = Color(0xFF2E3446);
  static const Color _roadEdge = Color(0xFF3E465C);
  static const Color _pinkOuterGlow = Color(0x4DFF2A9D); // Opacity 30%, width 9.0 (Tanpa Blur!)
  static const Color _pinkCoreNeon = Color(0xFFFF4DB2);  // Solid core, width 4.0
  static const Color _pinkHighlight = Color(0xFFFF75C3);
  static const Color _markerBlack = Color(0xFF111318);

  /// Proyeksi perspektif 3D miring ke depan (GTA VI Tilted Navigation View):
  /// - u in [-1..1]: posisi lateral jalan (kiri ke kanan)
  /// - v in [0..1]: jarak ke depan dari posisi motor di bawah (v=0) menuju titik tujuan di atas (v=1)
  Offset _projectPerspective(double u, double v, Size size) {
    final double depthScale = 1.0 - 0.44 * v; // Mengecil ke arah horizon atas
    final double screenY =
        size.height * (0.82 - 0.65 * math.pow(v.clamp(0.0, 1.15), 0.86));
    final double screenX =
        size.width * 0.50 + (u * size.width * 0.42 * depthScale);
    return Offset(screenX, screenY);
  }

  /// Menghasilkan titik-titik jalur navigasi ternormalisasi (u, v) dari koordinat GPS asli
  /// yang dirotasi mengikuti arah laju motor (heading-up).
  List<Offset> _buildNormalizedNavCurve() {
    if (routePoints.length >= 2) {
      // Ambil segmen rute close-up (maks 28 titik) agar tikungan jalan terlihat jelas & halus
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
        // Rotasi agar vektor start -> end mengarah vertikal ke depan (v dari 0 ke 1)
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
          // Normalisasi simpangan lateral + sedikit kurva perspektif jalan raya GTA VI
          double u = (rawUv[i].dx / (maxAbsU * 1.35)).clamp(-0.62, 0.62);
          u = u * 0.72 + (0.24 * math.sin(t * math.pi * 1.15) + 0.16 * t);
          normalized.add(Offset(u.clamp(-0.65, 0.65), t));
        }
        return normalized;
      }
    }

    // Fallback kurva jalan raya perspektif GTA VI jika belum ada titik GPS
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

    // 1. Latar peta gelap matte (#181C26)
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _bgDark,
    );

    // 2. Blok lahan / bangunan sekitar yang miring mengikuti perspektif jalan
    final Paint blockPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = _blockFill;
    final Path leftBlock = Path()
      ..moveTo(0, size.height * 0.12)
      ..lineTo(size.width * 0.28, size.height * 0.08)
      ..lineTo(size.width * 0.16, size.height * 0.62)
      ..lineTo(0, size.height * 0.68)
      ..close();
    final Path rightBlock = Path()
      ..moveTo(size.width * 0.74, size.height * 0.26)
      ..lineTo(size.width, size.height * 0.22)
      ..lineTo(size.width, size.height * 0.88)
      ..lineTo(size.width * 0.66, size.height * 0.92)
      ..close();
    canvas.drawPath(leftBlock, blockPaint);
    canvas.drawPath(rightBlock, blockPaint);

    final List<Offset> uvCurve = _buildNormalizedNavCurve();

    // 3. Gambar simpang / jalan cabang perspektif (Side Streets) dengan #2E3446 & tepi #3E465C
    _drawSideStreets(canvas, size, uvCurve);

    // 4. Gambar Badan Jalan Utama Perspektif 3D (Lebar di bagian bawah motor, menyempit ke arah atas)
    _drawPerspectiveMainRoad(canvas, size, uvCurve);

    // 5. Proyeksi titik-titik Garis Rute GPS Neon Pink di tengah badan jalan
    final List<Offset> screenPts = uvCurve
        .map((Offset uv) => _projectPerspective(uv.dx, uv.dy, size))
        .toList(growable: false);

    if (screenPts.length >= 2) {
      final Path routePath = _buildSmoothPath(screenPts);

      // Layer 1 (Outer Glow Ringan — TANPA MaskFilter.blur agar 60 FPS):
      // Color(0x4DFF2A9D) (opacity 30%), strokeWidth: 9.0
      canvas.drawPath(
        routePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _pinkOuterGlow,
      );

      // Layer 2 (Core Neon):
      // Color(0xFFFF4DB2), strokeWidth: 4.0
      canvas.drawPath(
        routePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _pinkCoreNeon,
      );

      // Highlight tipis di tengah core neon (#FF75C3)
      canvas.drawPath(
        routePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _pinkHighlight,
      );

      // 6. Marker Tujuan / Ujung Rute (Atas):
      // Lingkaran pink solid (#FF4DB2) dengan border gelap tipis (#111318) di ujung atas garis rute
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
          ..color = _pinkCoreNeon,
      );

      // 7. Marker Posisi Motor (Bawah-Tengah):
      // Lingkaran hitam pekat (#111318) dengan ring tipis dan ikon panah putih (▲) menghadap ke atas/arah jalan
      final Offset bikePt = screenPts.first;
      double headingAngleRad = -math.pi / 2.0; // Default menghadap lurus ke atas
      for (int i = 1; i < screenPts.length; i++) {
        final double dx = screenPts[i].dx - bikePt.dx;
        final double dy = screenPts[i].dy - bikePt.dy;
        if (dx * dx + dy * dy >= 18.0) {
          headingAngleRad = math.atan2(dy, dx);
          break;
        }
      }
      _drawMotorcycleArrowMarker(canvas, bikePt, headingAngleRad);
    }
  }

  void _drawSideStreets(Canvas canvas, Size size, List<Offset> uvCurve) {
    final Offset mid1 = uvCurve[(uvCurve.length * 0.35).floor()];
    final Offset mid2 = uvCurve[(uvCurve.length * 0.72).floor()];

    final List<List<Offset>> branches = <List<Offset>>[
      <Offset>[
        _projectPerspective(mid1.dx - 1.35, (mid1.dy - 0.08).clamp(0.0, 1.0), size),
        _projectPerspective(mid1.dx, mid1.dy, size),
        _projectPerspective(mid1.dx + 1.35, (mid1.dy + 0.08).clamp(0.0, 1.0), size),
      ],
      <Offset>[
        _projectPerspective(mid2.dx - 1.40, (mid2.dy + 0.05).clamp(0.0, 1.0), size),
        _projectPerspective(mid2.dx, mid2.dy, size),
        _projectPerspective(mid2.dx + 1.30, (mid2.dy - 0.06).clamp(0.0, 1.0), size),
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

    // Ekstensi sedikit di bawah motor (v = -0.18) dan di atas tujuan (v = 1.14)
    // agar badan jalan menembus tepi bawah hingga tepi atas frame seperti minimap GPS GTA VI
    final List<Offset> extendedUv = <Offset>[
      Offset(uvCurve.first.dx - (uvCurve[1].dx - uvCurve.first.dx) * 1.8, -0.22),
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
      // Lebar jalan dalam koordinat u: lebar di bawah, sedikit meruncing ke atas
      const double roadHalfWidthU = 0.27;
      leftEdge.add(_projectPerspective(uv.dx - roadHalfWidthU, uv.dy, size));
      rightEdge.add(_projectPerspective(uv.dx + roadHalfWidthU, uv.dy, size));
    }

    final Path roadPolygon = Path()..moveTo(leftEdge.first.dx, leftEdge.first.dy);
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

    // Bayangan tipis di bawah marker motor
    canvas.drawCircle(
      center.translate(0, 1.5),
      radius + 1.2,
      Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0x66000000),
    );

    // Lingkaran hitam pekat (#111318)
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.fill
        ..color = _markerBlack,
    );

    // Ring tipis di sekeliling lingkaran hitam
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xD9F1F5F4),
    );

    // Ikon panah navigasi putih (▲) menghadap ke atas/arah jalan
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
