import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../theme/app_theme.dart';
import 'odo_svg_icon.dart';

/// Thumbnail rute asli 64×64 (CustomPainter + RepaintBoundary) untuk setiap Kartu Riwayat.
/// - Latar navy matte (#101622), grid halus, garis perjalanan pink bercahaya
/// - Panah putih dalam lingkaran hitam pada koordinat awal, titik pink pada akhir
/// - Menangani rute kosong, 1 titik GPS, maupun koordinat identik secara proporsional
class TripRouteThumbnail extends StatelessWidget {
  const TripRouteThumbnail({
    super.key,
    required this.route,
    this.size = 56.0,
    this.selected = false,
    this.cacheKey,
  });

  final List<List<double>> route;
  final double size;
  final bool selected;
  final String? cacheKey;

  @override
  Widget build(BuildContext context) {
    final List<List<double>> validPoints = route
        .where(
          (List<double> pt) =>
              pt.length >= 2 &&
              pt[0].isFinite &&
              pt[1].isFinite &&
              pt[0] >= -180.0 &&
              pt[0] <= 180.0 &&
              pt[1] >= -90.0 &&
              pt[1] <= 90.0,
        )
        .toList(growable: false);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Map2DColors.navyBackground,
        borderRadius: BorderRadius.circular(12.0),
        border: Border.all(
          color: selected
              ? AppColors.alpha(AppColors.active, 0.65)
              : AppColors.subtleBorder,
          width: selected ? 1.4 : 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11.0),
        child: validPoints.isEmpty
            ? Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  CustomPaint(
                    painter: _ThumbnailGridOnlyPainter(),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const OdoSvgIcon(
                          AssetRegistry.trackGpsOff,
                          size: 15.0,
                          color: AppColors.muted,
                        ),
                        const SizedBox(height: 2.0),
                        Text(
                          'No GPS',
                          style: AppTypography.labelSmall.copyWith(
                            fontSize: 8.0,
                            height: 1.0,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : RepaintBoundary(
                child: CustomPaint(
                  painter: _TripRouteThumbnailPainter(
                    points: RouteGeometrySimplifier.decimateRouteForBudget(
                      validPoints,
                      maxPointsPerRoute: 48,
                      cacheKey: cacheKey,
                    ),
                    selected: selected,
                  ),
                ),
              ),
      ),
    );
  }
}

class _ThumbnailGridOnlyPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = AppColors.alpha(Map2DColors.navyGridLine, 0.65)
      ..strokeWidth = 0.8;
    final double step = size.width / 3.0;
    for (int i = 1; i <= 2; i++) {
      final double pos = step * i;
      canvas.drawLine(Offset(pos, 0.0), Offset(pos, size.height), gridPaint);
      canvas.drawLine(Offset(0.0, pos), Offset(size.width, pos), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TripRouteThumbnailPainter extends CustomPainter {
  const _TripRouteThumbnailPainter({
    required this.points,
    required this.selected,
  });

  final List<List<double>> points;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Grid navy halus
    final Paint gridPaint = Paint()
      ..color = AppColors.alpha(Map2DColors.navyGridLine, 0.72)
      ..strokeWidth = 0.8;
    final double step = size.width / 3.0;
    for (int i = 1; i <= 2; i++) {
      final double pos = step * i;
      canvas.drawLine(Offset(pos, 0.0), Offset(pos, size.height), gridPaint);
      canvas.drawLine(Offset(0.0, pos), Offset(size.width, pos), gridPaint);
    }

    if (points.isEmpty) return;

    // 2. Proyeksi Web Mercator dengan rasio aspek geografis utuh
    final List<Offset> mercPoints = <Offset>[];
    double minX = 1.0;
    double maxX = 0.0;
    double minY = 1.0;
    double maxY = 0.0;

    for (final List<double> pt in points) {
      final double nx = DarkMapViewport.lonToNormX(pt[0]);
      final double ny = DarkMapViewport.latToNormY(pt[1]);
      mercPoints.add(Offset(nx, ny));
      if (nx < minX) minX = nx;
      if (nx > maxX) maxX = nx;
      if (ny < minY) minY = ny;
      if (ny > maxY) maxY = ny;
    }

    final double spanX = maxX - minX;
    final double spanY = maxY - minY;
    final Offset centerCanvas = Offset(size.width / 2.0, size.height / 2.0);

    // Tangani 1 titik atau semua koordinat identik
    if (mercPoints.length == 1 || (spanX < 1e-8 && spanY < 1e-8)) {
      Map2DMarkers.drawEndPinkMarker(
        canvas,
        centerCanvas.translate(4.0, -4.0),
        radius: 3.4,
        emphasized: true,
      );
      Map2DMarkers.drawStartArrowMarker(
        canvas,
        centerCanvas.translate(-3.0, 3.0),
        angleRad: -math.pi / 4.0,
        radius: 5.5,
      );
      return;
    }

    const double pad = 9.5;
    final double availW = math.max(12.0, size.width - pad * 2.0);
    final double availH = math.max(12.0, size.height - pad * 2.0);
    final double safeSpanX = math.max(spanX, 1e-7);
    final double safeSpanY = math.max(spanY, 1e-7);
    final double scale = math.min(availW / safeSpanX, availH / safeSpanY);
    final double cx = (minX + maxX) / 2.0;
    final double cy = (minY + maxY) / 2.0;

    final List<Offset> screenPts = mercPoints
        .map(
          (Offset p) => Offset(
            centerCanvas.dx + (p.dx - cx) * scale,
            centerCanvas.dy + (p.dy - cy) * scale,
          ),
        )
        .toList(growable: false);

    // 3. Gambar polyline pink neon 3-lapis
    Map2DMarkers.drawPinkRoutePolyline(
      canvas,
      screenPts,
      coreWidth: selected ? 2.2 : 1.9,
      selected: true,
      miniMap: true,
    );

    // 4. Marker Akhir (Titik Pink) & Awal (Panah Putih dalam Lingkaran Hitam)
    final double angleRad =
        RouteGeometrySimplifier.computeStartSegmentAngleRad(screenPts);
    Map2DMarkers.drawEndPinkMarker(
      canvas,
      screenPts.last,
      radius: 3.4,
      emphasized: true,
    );
    Map2DMarkers.drawStartArrowMarker(
      canvas,
      screenPts.first,
      angleRad: angleRad,
      radius: 5.4,
    );
  }

  @override
  bool shouldRepaint(covariant _TripRouteThumbnailPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.selected != selected;
  }
}
