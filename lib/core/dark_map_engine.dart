import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Mode Peta 2D MOTO ODO
enum DarkMapMode {
  /// Night (default): Latar navy/slate matte (#101622), jalan abu-abu redup, garis rute pink bercahaya
  minimalistDark,

  /// Day: Latar abu-abu hangat, jalan terbaca jelas, garis rute pink tetap kontras
  dayWarm,

  /// Rute Offline: Koordinat rute asli di latar navy dengan grid halus tanpa tile internet
  offlineTachGrid,

  /// Heatmap Kecepatan: Peta jalan + rute dengan gradasi warna berdasarkan kecepatan/segmen
  speedHeatmap,

  /// AMOLED Pekat: Kanvas hitam pekat #000000 hemat daya + grid tipis + rute pink
  amoledPitchBlack,
}

extension DarkMapModeX on DarkMapMode {
  String get label {
    switch (this) {
      case DarkMapMode.minimalistDark:
        return 'Night';
      case DarkMapMode.dayWarm:
        return 'Day';
      case DarkMapMode.offlineTachGrid:
        return 'Rute Offline';
      case DarkMapMode.speedHeatmap:
        return 'Heatmap Kecepatan';
      case DarkMapMode.amoledPitchBlack:
        return 'AMOLED Pekat';
    }
  }

  String get shortLabel {
    switch (this) {
      case DarkMapMode.minimalistDark:
        return 'Night';
      case DarkMapMode.dayWarm:
        return 'Day';
      case DarkMapMode.offlineTachGrid:
        return 'Rute Offline';
      case DarkMapMode.speedHeatmap:
        return 'Heatmap';
      case DarkMapMode.amoledPitchBlack:
        return 'AMOLED';
    }
  }
}

/// Palet Warna Rute Pink & Peta Navy 2D sesuai desain referensi MOTO ODO
class Map2DColors {
  Map2DColors._();

  static const Color navyBackground = Color(0xFF101622);
  static const Color navySurface = Color(0xFF161E2E);
  static const Color navyGridLine = Color(0xFF1E293D);
  static const Color dayBackground = Color(0xFFE7E4DE);
  static const Color dayGridLine = Color(0xFFD2CEC6);

  /// Gaya garis rute Pink Neon 3-lapis
  static const Color routeOuterGlow = Color(0x55FF1E90);
  static const Color routeMiddle = Color(0xAAFF3FA4);
  static const Color routeCore = Color(0xFFFF75C3);
  static const Color endMarkerPink = Color(0xFFFF4FA8);
  static const Color startMarkerFill = Color(0xFF0A0E14);
}

/// Representasi satu polyline perjalanan terpisah (agar antar-trip tidak pernah tersambung palsu)
@immutable
class MapRouteEntry {
  const MapRouteEntry({
    required this.id,
    required this.points,
    this.selected = false,
    this.distanceMeters = 0.0,
    this.title = '',
  });

  final String id;
  final List<List<double>> points;
  final bool selected;
  final double distanceMeters;
  final String title;

  bool get hasValidCoordinates => points.isNotEmpty;
}

/// Koordinat Slippy Tile (Web Mercator EPSG:3857)
@immutable
class SlippyTileKey {
  const SlippyTileKey(this.z, this.x, this.y);

  final int z;
  final int x;
  final int y;

  String get cacheId => '$z/$x/$y';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SlippyTileKey &&
          other.z == z &&
          other.x == x &&
          other.y == y);

  @override
  int get hashCode => Object.hash(z, x, y);

  @override
  String toString() => 'Tile($z/$x/$y)';
}

/// Hasil fallback ke parent tile (mipmap) saat tile zoom saat ini belum selesai diunduh.
class ParentTileMipmap {
  const ParentTileMipmap({
    required this.image,
    required this.srcRect,
  });

  final ui.Image image;
  final Rect srcRect;
}

/// Kamera Viewport Web Mercator untuk transformasi koordinat lon/lat <-> layar
@immutable
class DarkMapViewport {
  const DarkMapViewport({
    required this.centerLon,
    required this.centerLat,
    required this.zoom,
  });

  final double centerLon;
  final double centerLat;
  final double zoom;

  static const double tileSize = 256.0;
  static const double minZoom = 3.0;
  static const double maxZoom = 18.5;

  /// Default pusat peta (Jakarta/Indonesia) bila belum ada sinyal GPS
  static const DarkMapViewport fallbackIndonesia = DarkMapViewport(
    centerLon: 106.827153,
    centerLat: -6.175392,
    zoom: 14.5,
  );

  int get integerZoom => zoom.floor().clamp(3, 18);

  double get worldSizePixels => tileSize * math.pow(2.0, zoom);

  /// Proyeksi Longitude (-180..180) ke Normalized Web Mercator X (0..1)
  static double lonToNormX(double lon) {
    return ((lon + 180.0) / 360.0).clamp(0.0, 1.0);
  }

  /// Proyeksi Latitude (-85.0511..85.0511) ke Normalized Web Mercator Y (0..1)
  static double latToNormY(double lat) {
    final double clamped = lat.clamp(-85.05112878, 85.05112878);
    final double rad = clamped * math.pi / 180.0;
    final double sinLat = math.sin(rad);
    final double y =
        0.5 - math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi);
    return y.clamp(0.0, 1.0);
  }

  /// Invers Normalized Web Mercator X (0..1) ke Longitude
  static double normXToLon(double normX) {
    return (normX.clamp(0.0, 1.0) * 360.0) - 180.0;
  }

  /// Invers Normalized Web Mercator Y (0..1) ke Latitude
  static double normYToLat(double normY) {
    final double n = math.pi - 2.0 * math.pi * normY.clamp(0.0, 1.0);
    return (180.0 / math.pi) *
        math.atan(0.5 * (math.exp(n) - math.exp(-n)));
  }

  /// Konversi titik (lon, lat) menjadi koordinat piksel di kanvas berukuran [canvasSize]
  Offset projectToScreen(double lon, double lat, Size canvasSize) {
    final double world = worldSizePixels;
    final double cx = lonToNormX(centerLon) * world;
    final double cy = latToNormY(centerLat) * world;
    final double px = lonToNormX(lon) * world;
    final double py = latToNormY(lat) * world;
    return Offset(
      canvasSize.width / 2.0 + (px - cx),
      canvasSize.height / 2.0 + (py - cy),
    );
  }

  /// Geser kamera berdasarkan delta piksel layar
  DarkMapViewport panByPixels(Offset pixelDelta) {
    final double world = worldSizePixels;
    final double nextNormX =
        (lonToNormX(centerLon) - pixelDelta.dx / world).clamp(0.0001, 0.9999);
    final double nextNormY =
        (latToNormY(centerLat) - pixelDelta.dy / world).clamp(0.0001, 0.9999);
    return DarkMapViewport(
      centerLon: normXToLon(nextNormX),
      centerLat: normYToLat(nextNormY),
      zoom: zoom,
    );
  }

  DarkMapViewport copyWith({
    double? centerLon,
    double? centerLat,
    double? zoom,
  }) {
    return DarkMapViewport(
      centerLon: centerLon ?? this.centerLon,
      centerLat: centerLat ?? this.centerLat,
      zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
    );
  }

  /// Hitung kamera yang memuat satu rute secara proporsional di dalam [canvasSize]
  static DarkMapViewport fitRoute({
    required List<List<double>> points,
    required Size canvasSize,
    double padding = 28.0,
    double? fallbackLon,
    double? fallbackLat,
    double defaultSinglePointZoom = 15.5,
  }) {
    return fitMultiRoutes(
      routes: <List<List<double>>>[points],
      canvasSize: canvasSize,
      padding: padding,
      fallbackLon: fallbackLon,
      fallbackLat: fallbackLat,
      defaultSinglePointZoom: defaultSinglePointZoom,
    );
  }

  /// Hitung kamera yang memuat banyak rute (Semua Rute) di dalam [canvasSize]
  static DarkMapViewport fitMultiRoutes({
    required Iterable<List<List<double>>> routes,
    required Size canvasSize,
    double padding = 28.0,
    double? fallbackLon,
    double? fallbackLat,
    double defaultSinglePointZoom = 15.5,
  }) {
    final List<List<double>> allValid = <List<double>>[];
    for (final List<List<double>> route in routes) {
      for (final List<double> pt in route) {
        if (pt.length >= 2 &&
            pt[0].isFinite &&
            pt[1].isFinite &&
            pt[0] >= -180.0 &&
            pt[0] <= 180.0 &&
            pt[1] >= -90.0 &&
            pt[1] <= 90.0) {
          allValid.add(pt);
        }
      }
    }

    if (allValid.isEmpty) {
      if (fallbackLon != null &&
          fallbackLat != null &&
          fallbackLon.isFinite &&
          fallbackLat.isFinite) {
        return DarkMapViewport(
          centerLon: fallbackLon,
          centerLat: fallbackLat,
          zoom: defaultSinglePointZoom,
        );
      }
      return fallbackIndonesia;
    }

    if (allValid.length == 1) {
      return DarkMapViewport(
        centerLon: allValid.first[0],
        centerLat: allValid.first[1],
        zoom: defaultSinglePointZoom,
      );
    }

    double minNormX = 1.0;
    double maxNormX = 0.0;
    double minNormY = 1.0;
    double maxNormY = 0.0;

    for (final List<double> pt in allValid) {
      final double nx = lonToNormX(pt[0]);
      final double ny = latToNormY(pt[1]);
      if (nx < minNormX) minNormX = nx;
      if (nx > maxNormX) maxNormX = nx;
      if (ny < minNormY) minNormY = ny;
      if (ny > maxNormY) maxNormY = ny;
    }

    final double centerLon = normXToLon((minNormX + maxNormX) / 2.0);
    final double centerLat = normYToLat((minNormY + maxNormY) / 2.0);

    // Jika semua titik identik (jarak 0), gunakan zoom titik tunggal
    if ((maxNormX - minNormX).abs() < 1e-7 &&
        (maxNormY - minNormY).abs() < 1e-7) {
      return DarkMapViewport(
        centerLon: centerLon,
        centerLat: centerLat,
        zoom: defaultSinglePointZoom,
      );
    }

    final double availW = math.max(32.0, canvasSize.width - padding * 2.0);
    final double availH = math.max(32.0, canvasSize.height - padding * 2.0);
    final double spanX = math.max(maxNormX - minNormX, 1e-6);
    final double spanY = math.max(maxNormY - minNormY, 1e-6);

    final double requiredWorldW = availW / spanX;
    final double requiredWorldH = availH / spanY;
    final double targetWorld = math.min(requiredWorldW, requiredWorldH);
    final double computedZoom =
        (math.log(targetWorld / tileSize) / math.ln2).clamp(9.5, 17.2);

    return DarkMapViewport(
      centerLon: centerLon,
      centerLat: centerLat,
      zoom: computedZoom,
    );
  }
}

/// Algoritma Simplifikasi Geometri Multi-LOD (Ramer-Douglas-Peucker Iteratif)
/// Hanya menyederhanakan salinan titik untuk rendering tanpa pernah mengubah data koordinat asli.
class RouteGeometrySimplifier {
  RouteGeometrySimplifier._();

  static final LinkedHashMap<String, List<List<double>>> _decimatedRouteCache =
      LinkedHashMap<String, List<List<double>>>();

  /// Anggaran titik adaptif untuk kumpulan rute besar (mis. 70+ perjalanan sekaligus)
  /// Selalu menjaga titik awal dan titik akhir asli setiap perjalanan.
  static List<List<double>> decimateRouteForBudget(
    List<List<double>> rawRoute, {
    required int maxPointsPerRoute,
    String? cacheKey,
  }) {
    if (rawRoute.length <= maxPointsPerRoute || maxPointsPerRoute < 2) {
      return rawRoute;
    }
    final String? key = cacheKey != null
        ? '$cacheKey:${rawRoute.length}:$maxPointsPerRoute'
        : null;
    if (key != null) {
      final List<List<double>>? hit = _decimatedRouteCache[key];
      if (hit != null) return hit;
    }

    final List<List<double>> sampled = <List<double>>[];
    final double step =
        (rawRoute.length - 1).toDouble() / (maxPointsPerRoute - 1).toDouble();
    for (int i = 0; i < maxPointsPerRoute - 1; i++) {
      final int idx = (i * step).round().clamp(0, rawRoute.length - 1);
      sampled.add(rawRoute[idx]);
    }
    sampled.add(rawRoute.last);

    if (key != null) {
      _decimatedRouteCache[key] = sampled;
      while (_decimatedRouteCache.length > 240) {
        _decimatedRouteCache.remove(_decimatedRouteCache.keys.first);
      }
    }
    return sampled;
  }

  /// Hitung sudut arah segmen awal perjalanan (radian, 0 = Timur, -pi/2 = Utara)
  /// Mencari titik berikutnya yang memiliki jarak bermakna agar arah panah awal akurat.
  static double computeStartSegmentAngleRad(List<Offset> screenPoints) {
    if (screenPoints.isEmpty) return -math.pi / 4.0;
    final Offset start = screenPoints.first;
    for (int i = 1; i < screenPoints.length; i++) {
      final double dx = screenPoints[i].dx - start.dx;
      final double dy = screenPoints[i].dy - start.dy;
      if (dx * dx + dy * dy >= 9.0) {
        return math.atan2(dy, dx);
      }
    }
    if (screenPoints.length >= 2) {
      final double dx = screenPoints.last.dx - start.dx;
      final double dy = screenPoints.last.dy - start.dy;
      if (dx.abs() > 1e-3 || dy.abs() > 1e-3) {
        return math.atan2(dy, dx);
      }
    }
    return -math.pi / 4.0;
  }

  /// Simplifikasi titik layar dengan toleransi piksel [epsilonPx]
  static List<Offset> simplifyScreenPoints(
    List<Offset> points, {
    double epsilonPx = 1.25,
  }) {
    if (points.length <= 3 || epsilonPx <= 0.0) return points;

    final int n = points.length;
    final Uint8List keep = Uint8List(n);
    keep[0] = 1;
    keep[n - 1] = 1;

    final double epsSq = epsilonPx * epsilonPx;
    final List<int> stack = <int>[0, n - 1];

    while (stack.isNotEmpty) {
      final int end = stack.removeLast();
      final int start = stack.removeLast();
      if (end - start <= 1) continue;

      double maxDistSq = 0.0;
      int index = start;
      final Offset a = points[start];
      final Offset b = points[end];

      for (int i = start + 1; i < end; i++) {
        final double dSq = _perpendicularDistanceSq(points[i], a, b);
        if (dSq > maxDistSq) {
          index = i;
          maxDistSq = dSq;
        }
      }

      if (maxDistSq > epsSq) {
        keep[index] = 1;
        stack.add(start);
        stack.add(index);
        stack.add(index);
        stack.add(end);
      }
    }

    final List<Offset> out = <Offset>[];
    for (int i = 0; i < n; i++) {
      if (keep[i] == 1) {
        out.add(points[i]);
      }
    }
    return out;
  }

  static double _perpendicularDistanceSq(Offset pt, Offset a, Offset b) {
    final double dx = b.dx - a.dx;
    final double dy = b.dy - a.dy;
    final double lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-9) {
      final double ex = pt.dx - a.dx;
      final double ey = pt.dy - a.dy;
      return ex * ex + ey * ey;
    }
    final double t =
        (((pt.dx - a.dx) * dx + (pt.dy - a.dy) * dy) / lenSq).clamp(0.0, 1.0);
    final double projX = a.dx + t * dx;
    final double projY = a.dy + t * dy;
    final double rx = pt.dx - projX;
    final double ry = pt.dy - projY;
    return rx * rx + ry * ry;
  }

  /// Menghitung estimasi jarak kumulatif (meter) dan profil kecepatan relatif (0..1)
  /// untuk mode Heatmap Kecepatan.
  static List<double> computeNormalizedSpeedProfile(List<List<double>> route) {
    if (route.length < 2) return const <double>[];
    final List<double> segMeters = List<double>.filled(route.length - 1, 0.0);
    double maxSeg = 0.01;
    double minSeg = double.infinity;

    for (int i = 0; i < route.length - 1; i++) {
      final double d = haversineMeters(
        route[i][1],
        route[i][0],
        route[i + 1][1],
        route[i + 1][0],
      );
      segMeters[i] = d;
      if (d > maxSeg) maxSeg = d;
      if (d < minSeg) minSeg = d;
    }

    final double span = math.max(0.5, maxSeg - minSeg);
    final List<double> normalized = List<double>.filled(segMeters.length, 0.5);
    for (int i = 0; i < segMeters.length; i++) {
      double sum = segMeters[i];
      int count = 1;
      if (i > 0) {
        sum += segMeters[i - 1];
        count++;
      }
      if (i + 1 < segMeters.length) {
        sum += segMeters[i + 1];
        count++;
      }
      final double avg = sum / count;
      normalized[i] = ((avg - minSeg) / span).clamp(0.0, 1.0);
    }
    return normalized;
  }

  /// Haversine distance antara 2 titik koordinat dalam meter
  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double r = 6371000.0;
    final double dLat = (lat2 - lat1) * math.pi / 180.0;
    final double dLon = (lon2 - lon1) * math.pi / 180.0;
    final double a = math.sin(dLat / 2.0) * math.sin(dLat / 2.0) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLon / 2.0) *
            math.sin(dLon / 2.0);
    final double c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
    return r * c;
  }
}

/// Helper Gambar Marker Standar Peta 2D MOTO ODO:
/// - Awal Perjalanan = PANAH putih dalam lingkaran hitam
/// - Akhir Perjalanan = TITIK PINK dengan outline gelap
class Map2DMarkers {
  Map2DMarkers._();

  /// Gambar Marker AWAL PERJALANAN: Panah navigasi putih di dalam lingkaran hitam ber-border putih
  static void drawStartArrowMarker(
    Canvas canvas,
    Offset center, {
    required double angleRad,
    double radius = 8.5,
  }) {
    // Bayangan halus di bawah lingkaran
    canvas.drawCircle(
      center,
      radius + 1.8,
      Paint()..color = const Color(0x66000000),
    );

    // Lingkaran hitam pekat
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Map2DColors.startMarkerFill
        ..style = PaintingStyle.fill,
    );

    // Ring outline putih tajam
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFFF1F5F4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (radius * 0.21).clamp(1.3, 2.0),
    );

    // Ikon panah putih menunjuk ke arah segmen awal perjalanan
    canvas.save();
    canvas.translate(center.dx, center.dy);
    // angleRad = 0 mengarah ke kanan (+X); rotasi +pi/2 agar ujung atas panah (0, -r) mengarah ke angleRad
    canvas.rotate(angleRad + math.pi / 2.0);
    final double s = radius * 0.56;
    final Path arrow = Path()
      ..moveTo(0.0, -s * 1.05)
      ..lineTo(s * 0.86, s * 0.88)
      ..lineTo(0.0, s * 0.36)
      ..lineTo(-s * 0.86, s * 0.88)
      ..close();
    canvas.drawPath(
      arrow,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill,
    );
    canvas.restore();
  }

  /// Gambar Marker AKHIR PERJALANAN: Titik Pink dengan glow lembut & outline gelap
  static void drawEndPinkMarker(
    Canvas canvas,
    Offset center, {
    double radius = 5.4,
    bool emphasized = true,
  }) {
    if (emphasized) {
      canvas.drawCircle(
        center,
        radius * 2.1,
        Paint()..color = Map2DColors.routeOuterGlow,
      );
    }
    // Outline gelap
    canvas.drawCircle(
      center,
      radius + 1.5,
      Paint()
        ..color = Map2DColors.startMarkerFill
        ..style = PaintingStyle.fill,
    );
    // Inti titik pink
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Map2DColors.endMarkerPink
        ..style = PaintingStyle.fill,
    );
    // Highlight tengah pink muda
    canvas.drawCircle(
      center,
      radius * 0.42,
      Paint()
        ..color = const Color(0xFFFFB5DF)
        ..style = PaintingStyle.fill,
    );
  }

  /// Gambar polyline rute 3-lapis Pink Neon (#55FF1E90 outer glow, #AAFF3FA4 middle, #FFFF75C3 core)
  static void drawPinkRoutePolyline(
    Canvas canvas,
    List<Offset> pts, {
    double coreWidth = 2.8,
    bool selected = true,
    bool miniMap = false,
  }) {
    if (pts.length < 2) return;
    final Path path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final double alphaMul = selected ? 1.0 : 0.68;
    final double effectiveCore = selected ? coreWidth : coreWidth * 0.85;

    // 1. Outer Glow (#55FF1E90)
    final Paint outerGlow = Paint()
      ..color = Map2DColors.routeOuterGlow.withAlpha(
        (0x55 * alphaMul).round().clamp(16, 120),
      )
      ..strokeWidth = effectiveCore * (miniMap ? 2.6 : 3.2)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        miniMap ? 2.4 : (selected ? 3.8 : 2.2),
      );
    canvas.drawPath(path, outerGlow);

    // 2. Middle Pink (#AAFF3FA4)
    final Paint middlePaint = Paint()
      ..color = Map2DColors.routeMiddle.withAlpha(
        (0xAA * alphaMul).round().clamp(40, 210),
      )
      ..strokeWidth = effectiveCore * 1.55
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, middlePaint);

    // 3. Core Bright Pink (#FFFF75C3)
    final Paint corePaint = Paint()
      ..color = Map2DColors.routeCore.withAlpha(
        (0xFF * (selected ? 1.0 : 0.82)).round().clamp(90, 255),
      )
      ..strokeWidth = effectiveCore
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, corePaint);
  }
}

/// GPU-Accelerated Dark Map Tile Engine (Zero API Key)
/// - Tier 1: In-Memory GPU Texture LRU Cache (`ui.Image`)
/// - Tier 2: Persistent Disk Cache di `Directory.systemTemp / odo_dark_tiles`
/// - Parent-Tile Mipmap Fallback (zero blank flashes saat zoom/pan)
/// - OpenStreetMap Standard Tiles (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`)
///   + GPU Dark-Mode ColorFilter.matrix (Navy/Slate Matte & Warm Day)
class DarkMapTileProvider extends ChangeNotifier {
  DarkMapTileProvider._();

  static final DarkMapTileProvider instance = DarkMapTileProvider._();

  static const int _maxMemoryTiles = 96;
  static const int _maxConcurrentDownloads = 2;

  /// Package name / User-Agent resmi aplikasi MOTO ODO sesuai kebijakan OSM Tile Usage Policy
  static const String userAgentPackageName = 'com.motoodo.app';
  static const String osmTileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String osmAttributionText = '© OpenStreetMap contributors';

  /// Matriks warna GPU Night Mode (Navy/Slate Matte #101622 + Soft Grey Roads)
  /// Mengubah ubin terang OpenStreetMap menjadi peta navy/slate gelap minimalis
  /// dengan jalan abu-abu lembut yang kontras terhadap garis perjalanan pink.
  static const ColorFilter obsidianTileColorFilter = ColorFilter.matrix(<double>[
    -0.2000, -0.6800, -0.0700, 0.0, 212.0, // R (deep navy base)
    -0.2150, -0.7100, -0.0750, 0.0, 224.0, // G (slate midtone)
    -0.2350, -0.7500, -0.0850, 0.0, 244.0, // B (cool navy/slate tint)
     0.0000,  0.0000,  0.0000, 1.0,   0.0, // A
  ]);

  /// Matriks warna GPU Day Mode (Warm Grey Matte agar rute pink tetap sangat jelas)
  static const ColorFilter dayWarmTileColorFilter = ColorFilter.matrix(<double>[
    0.6400, 0.2400, 0.0600, 0.0, 14.0,
    0.2000, 0.6800, 0.0600, 0.0, 12.0,
    0.1600, 0.2400, 0.5200, 0.0, 10.0,
    0.0000, 0.0000, 0.0000, 1.0,  0.0,
  ]);

  final LinkedHashMap<SlippyTileKey, ui.Image> _memoryCache =
      LinkedHashMap<SlippyTileKey, ui.Image>();
  final Set<SlippyTileKey> _inFlight = <SlippyTileKey>{};
  final Queue<SlippyTileKey> _downloadQueue = Queue<SlippyTileKey>();

  int _activeWorkers = 0;
  HttpClient? _httpClient;
  Directory? _diskCacheDir;
  bool _networkDisabledForTests = false;

  /// Matikan unduhan jaringan saat berjalan di dalam lingkungan `flutter test`
  bool get _isRunningInFlutterTest {
    if (_networkDisabledForTests) return true;
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return true;
    }
  }

  @visibleForTesting
  void setNetworkDisabledForTests(bool disabled) {
    _networkDisabledForTests = disabled;
  }

  int get cachedTileCount => _memoryCache.length;

  /// Ambil tile dari GPU memory cache; jika belum ada, jadwalkan pemuatan asinkron.
  ui.Image? getOrQueueTile(SlippyTileKey key) {
    final ui.Image? hit = _memoryCache.remove(key);
    if (hit != null) {
      _memoryCache[key] = hit;
      return hit;
    }
    _enqueue(key);
    return null;
  }

  /// Cari parent tile (z-1, z-2, z-3) di memori untuk digambar sebagai mipmap UV
  /// sembari menunggu tile beresolusi penuh selesai dimuat.
  ParentTileMipmap? findParentMipmap(SlippyTileKey key) {
    for (int step = 1; step <= 3; step++) {
      final int parentZ = key.z - step;
      if (parentZ < 3) break;
      final int divisor = 1 << step;
      final int parentX = key.x ~/ divisor;
      final int parentY = key.y ~/ divisor;
      final SlippyTileKey parentKey = SlippyTileKey(parentZ, parentX, parentY);
      final ui.Image? parentImg = _memoryCache[parentKey];
      if (parentImg != null) {
        final int subX = key.x % divisor;
        final int subY = key.y % divisor;
        final double subSize = DarkMapViewport.tileSize / divisor;
        return ParentTileMipmap(
          image: parentImg,
          srcRect: Rect.fromLTWH(
            subX * subSize,
            subY * subSize,
            subSize,
            subSize,
          ),
        );
      }
    }
    return null;
  }

  void _enqueue(SlippyTileKey key) {
    if (_isRunningInFlutterTest) return;
    if (_inFlight.contains(key) || _downloadQueue.contains(key)) return;
    while (_downloadQueue.length >= 24) {
      _downloadQueue.removeFirst();
    }
    _downloadQueue.addLast(key);
    _pumpQueue();
  }

  void _pumpQueue() {
    while (_activeWorkers < _maxConcurrentDownloads &&
        _downloadQueue.isNotEmpty) {
      final SlippyTileKey nextKey = _downloadQueue.removeLast();
      if (_memoryCache.containsKey(nextKey) || _inFlight.contains(nextKey)) {
        continue;
      }
      _activeWorkers++;
      _inFlight.add(nextKey);
      unawaited(_fetchTileWorker(nextKey));
    }
  }

  Future<Directory?> _resolveDiskCacheDir() async {
    if (_diskCacheDir != null) return _diskCacheDir;
    try {
      final Directory dir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}odo_dark_tiles',
      );
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      _diskCacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> _fetchTileWorker(SlippyTileKey key) async {
    try {
      Uint8List? bytes;
      final Directory? cacheDir = await _resolveDiskCacheDir();
      File? diskFile;

      if (cacheDir != null) {
        diskFile = File(
          '${cacheDir.path}${Platform.pathSeparator}osm_dark_${key.z}_${key.x}_${key.y}.png',
        );
        if (diskFile.existsSync()) {
          final DateTime modified = diskFile.lastModifiedSync();
          if (DateTime.now().difference(modified).inDays < 21) {
            bytes = await diskFile.readAsBytes();
          }
        }
      }

      bytes ??= await _downloadFromOpenStreetMap(key);
      if (bytes == null || bytes.isEmpty) return;

      if (diskFile != null && !diskFile.existsSync()) {
        try {
          await diskFile.writeAsBytes(bytes, flush: false);
        } catch (_) {}
      }

      final ui.Codec codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 256,
        targetHeight: 256,
      );
      final ui.FrameInfo frameInfo = await codec.getNextFrame();
      _putInMemoryCache(key, frameInfo.image);
      notifyListeners();
    } catch (_) {
      // Abaikan kegagalan jaringan; kanvas tetap menampilkan latar navy + grid halus + rute pink
    } finally {
      _inFlight.remove(key);
      _activeWorkers = math.max(0, _activeWorkers - 1);
      _pumpQueue();
    }
  }

  Future<Uint8List?> _downloadFromOpenStreetMap(SlippyTileKey key) async {
    if (_isRunningInFlutterTest) return null;
    try {
      _httpClient ??= HttpClient()
        ..connectionTimeout = const Duration(seconds: 5)
        ..idleTimeout = const Duration(seconds: 10)
        ..userAgent =
            'MOTO-ODO/2.2 ($userAgentPackageName; Android Motorcycle Telemetry)';

      final Uri uri = Uri.parse(
        'https://tile.openstreetmap.org/${key.z}/${key.x}/${key.y}.png',
      );

      final HttpClientRequest request = await _httpClient!.getUrl(uri);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'MOTO-ODO/2.2 ($userAgentPackageName; Android Motorcycle Telemetry)',
      );
      final HttpClientResponse response =
          await request.close().timeout(const Duration(seconds: 6));
      if (response.statusCode != HttpStatus.ok) {
        return null;
      }
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    }
  }

  void _putInMemoryCache(SlippyTileKey key, ui.Image image) {
    final ui.Image? existing = _memoryCache.remove(key);
    existing?.dispose();
    _memoryCache[key] = image;
    while (_memoryCache.length > _maxMemoryTiles) {
      final SlippyTileKey oldest = _memoryCache.keys.first;
      final ui.Image? evicted = _memoryCache.remove(oldest);
      evicted?.dispose();
    }
  }
}
