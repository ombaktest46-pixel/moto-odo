import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'mvt_vector_tile.dart';

/// Mode Peta Vector HD Gaya GTA VI MOTO ODO
enum DarkMapMode {
  /// Mode GTA Night (Default): Latar #1A1E29 matte dark slate bersih, jalan #32394A casing #252B38, gedung 3D #262C3A
  minimalistDark,

  /// Mode GTA Day: Latar #A9A9A4 matte warm gray, air #7D939E, taman #688469, jalan #D6D6D0, gedung 3D #8C92A0
  dayWarm,

  /// Mode Vektor (Offline Fallback): Canvas CustomPainter murni tanpa internet dengan latar #1A1E29, grid halus, & rute neon pink
  offlineTachGrid,

  /// Heatmap Kecepatan: Peta jalan vector + rute gradasi kecepatan
  speedHeatmap,

  /// AMOLED Pekat: Kanvas hitam pekat #000000 + rute neon pink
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
        return 'Offline';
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
        return 'Offline';
      case DarkMapMode.speedHeatmap:
        return 'Heatmap';
      case DarkMapMode.amoledPitchBlack:
        return 'AMOLED';
    }
  }
}

/// Palet Warna Vector Map HD Gaya GTA VI & Garis Rute Neon Pink
/// Sinkron dengan assets/map_styles/gta_night.json & assets/map_styles/gta_day.json
class Map2DColors {
  Map2DColors._();

  // Mode GTA Night (gta_night.json)
  static const Color navyBackground = Color(0xFF181C26);
  static const Color navyWater = Color(0xFF121824);
  static const Color navyParks = Color(0xFF1B2626);
  static const Color navyRoadCasing = Color(0xFF3E465C);
  static const Color navyRoadFill = Color(0xFF2E3446);
  static const Color navyBuildingExtrusion = Color(0xD9222736); // #222736 opacity 0.85
  static const Color navyBuildingRoof = Color(0xE6282E40);
  static const Color navySurface = Color(0xFF181C26);
  static const Color navyGridLine = Color(0xFF252B38);

  // Mode GTA Day (gta_day.json)
  static const Color dayBackground = Color(0xFFB8BCC4);
  static const Color dayWater = Color(0xFF748CA8);
  static const Color dayParks = Color(0xFF5E7A5E);
  static const Color dayRoadCasing = Color(0xFF9EA3AE);
  static const Color dayRoadFill = Color(0xFFD6D8DE);
  static const Color dayBuildingExtrusion = Color(0xD98B92A4); // #8B92A4 opacity 0.85
  static const Color dayBuildingRoof = Color(0xE6969DB0);
  static const Color dayGridLine = Color(0xFF9EA3AE);

  // Garis Rute Neon Pink Menyala (GTA VI GPS Line)
  static const Color routeOuterGlow = Color(0x59FF2A9D); // #FF2A9D opacity 0.35
  static const Color routeMiddle = Color(0xB8FF2A9D);
  static const Color routeCore = Color(0xFFFF66B8);      // #FF66B8 core line
  static const Color routeHighlight = Color(0xFFFF75C3);
  static const Color multiRoutePulseDot = Color(0xFFFF85C8);
  static const Color endMarkerPink = Color(0xFFFF4DB2);
  static const Color startMarkerFill = Color(0xFF111318);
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

/// Kamera Viewport Web Mercator dengan dukungan Perspektif 2.5D/3D GTA VI (camera tilt)
@immutable
class DarkMapViewport {
  const DarkMapViewport({
    required this.centerLon,
    required this.centerLat,
    required this.zoom,
    this.tiltDeg = 0.0,
  });

  final double centerLon;
  final double centerLat;
  final double zoom;
  final double tiltDeg;

  static const double tileSize = 256.0;
  static const double minZoom = 3.0;
  static const double maxZoom = 18.5;

  /// Default pusat peta (Jakarta/Indonesia) bila belum ada sinyal GPS
  static const DarkMapViewport fallbackIndonesia = DarkMapViewport(
    centerLon: 106.827153,
    centerLat: -6.175392,
    zoom: 14.5,
  );

  /// Zoom integer untuk pemuatan Vector Tile OpenFreeMap (maks z14 sesuai spesifikasi OpenMapTiles)
  int get integerZoom => zoom.floor().clamp(3, 14);

  /// Zoom integer tampilan HUD
  int get displayZoom => zoom.floor().clamp(3, 18);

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
      tiltDeg: tiltDeg,
    );
  }

  DarkMapViewport copyWith({
    double? centerLon,
    double? centerLat,
    double? zoom,
    double? tiltDeg,
  }) {
    return DarkMapViewport(
      centerLon: centerLon ?? this.centerLon,
      centerLat: centerLat ?? this.centerLat,
      zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
      tiltDeg: tiltDeg ?? this.tiltDeg,
    );
  }

  /// Interpolasi halus (animateCamera) antara dua posisi kamera
  static DarkMapViewport lerp(
    DarkMapViewport a,
    DarkMapViewport b,
    double t,
  ) {
    final double clamped = t.clamp(0.0, 1.0);
    return DarkMapViewport(
      centerLon: a.centerLon + (b.centerLon - a.centerLon) * clamped,
      centerLat: a.centerLat + (b.centerLat - a.centerLat) * clamped,
      zoom: a.zoom + (b.zoom - a.zoom) * clamped,
      tiltDeg: a.tiltDeg + (b.tiltDeg - a.tiltDeg) * clamped,
    );
  }

  /// Hitung kamera yang memuat satu rute secara proporsional di dalam [canvasSize]
  static DarkMapViewport fitRoute({
    required List<List<double>> points,
    required Size canvasSize,
    double padding = 28.0,
    double? paddingFraction,
    double? fallbackLon,
    double? fallbackLat,
    double defaultSinglePointZoom = 15.5,
    double tiltDeg = 0.0,
    double zoomOffset = 0.0,
  }) {
    return fitMultiRoutes(
      routes: <List<List<double>>>[points],
      canvasSize: canvasSize,
      padding: padding,
      paddingFraction: paddingFraction,
      fallbackLon: fallbackLon,
      fallbackLat: fallbackLat,
      defaultSinglePointZoom: defaultSinglePointZoom,
      tiltDeg: tiltDeg,
      zoomOffset: zoomOffset,
    );
  }

  /// Hitung kamera yang memuat banyak rute (Semua Rute) di dalam [canvasSize]
  /// - Mendukung [padding] (mis. 36.0 / 40.0 px) atau [paddingFraction] (mis. 0.20 = 20% margin lega)
  /// - Mendukung [zoomOffset] (mis. +1.65 untuk close-up zoom ala minimap GTA VI di Widget 4x2)
  /// - Jika [focusLatestOnCloseUp] true dan [zoomOffset] > 0.5, kamera berfokus ke area terpadat / rute terbaru
  static DarkMapViewport fitMultiRoutes({
    required Iterable<List<List<double>>> routes,
    required Size canvasSize,
    double padding = 28.0,
    double? paddingFraction,
    double? fallbackLon,
    double? fallbackLat,
    double defaultSinglePointZoom = 15.5,
    double tiltDeg = 0.0,
    double zoomOffset = 0.0,
    bool focusLatestOnCloseUp = false,
  }) {
    final List<List<double>> allValid = <List<double>>[];
    List<List<double>>? firstValidRoute;
    for (final List<List<double>> route in routes) {
      final List<List<double>> routeValid = <List<double>>[];
      for (final List<double> pt in route) {
        if (pt.length >= 2 &&
            pt[0].isFinite &&
            pt[1].isFinite &&
            pt[0] >= -180.0 &&
            pt[0] <= 180.0 &&
            pt[1] >= -90.0 &&
            pt[1] <= 90.0) {
          allValid.add(pt);
          routeValid.add(pt);
        }
      }
      if (firstValidRoute == null && routeValid.isNotEmpty) {
        firstValidRoute = routeValid;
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
          zoom: (defaultSinglePointZoom + zoomOffset).clamp(minZoom, maxZoom),
          tiltDeg: tiltDeg,
        );
      }
      return fallbackIndonesia.copyWith(tiltDeg: tiltDeg);
    }

    if (allValid.length == 1) {
      return DarkMapViewport(
        centerLon: allValid.first[0],
        centerLat: allValid.first[1],
        zoom: (defaultSinglePointZoom + zoomOffset).clamp(minZoom, maxZoom),
        tiltDeg: tiltDeg,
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

    double centerNormX = (minNormX + maxNormX) / 2.0;
    double centerNormY = (minNormY + maxNormY) / 2.0;

    // Jika close-up zoom aktif (seperti pada Widget 4x2), geser pusat kamera secara proporsional
    // ke arah rute terbaru / area aktif agar lekukan garis neon pink terlihat besar, jelas, dan padat di tengah
    if (focusLatestOnCloseUp &&
        zoomOffset > 0.4 &&
        firstValidRoute != null &&
        firstValidRoute.isNotEmpty) {
      double rMinX = 1.0;
      double rMaxX = 0.0;
      double rMinY = 1.0;
      double rMaxY = 0.0;
      for (final List<double> pt in firstValidRoute) {
        final double nx = lonToNormX(pt[0]);
        final double ny = latToNormY(pt[1]);
        if (nx < rMinX) rMinX = nx;
        if (nx > rMaxX) rMaxX = nx;
        if (ny < rMinY) rMinY = ny;
        if (ny > rMaxY) rMaxY = ny;
      }
      final double latestCx = (rMinX + rMaxX) / 2.0;
      final double latestCy = (rMinY + rMaxY) / 2.0;
      // Blend 65% pusat rute terbaru + 35% centroid global agar tetap memuat jaringan rute sekitarnya
      centerNormX = centerNormX * 0.35 + latestCx * 0.65;
      centerNormY = centerNormY * 0.35 + latestCy * 0.65;
    }

    final double centerLon = normXToLon(centerNormX);
    final double centerLat = normYToLat(centerNormY);

    if ((maxNormX - minNormX).abs() < 1e-7 &&
        (maxNormY - minNormY).abs() < 1e-7) {
      return DarkMapViewport(
        centerLon: centerLon,
        centerLat: centerLat,
        zoom: (defaultSinglePointZoom + zoomOffset).clamp(minZoom, maxZoom),
        tiltDeg: tiltDeg,
      );
    }

    final double padW = paddingFraction != null
        ? math.max(padding, canvasSize.width * paddingFraction)
        : padding;
    final double padH = paddingFraction != null
        ? math.max(padding, canvasSize.height * paddingFraction)
        : padding;

    final double availW = math.max(24.0, canvasSize.width - padW * 2.0);
    final double availH = math.max(24.0, canvasSize.height - padH * 2.0);
    final double spanX = math.max(maxNormX - minNormX, 1e-6);
    final double spanY = math.max(maxNormY - minNormY, 1e-6);

    final double requiredWorldW = availW / spanX;
    final double requiredWorldH = availH / spanY;
    final double targetWorld = math.min(requiredWorldW, requiredWorldH);
    // Jangan pernah mengunci batas bawah zoom terlalu tinggi (seperti 9.5/10.0) agar semua rute
    // lintas kota selalu masuk 100% utuh tanpa terpotong keluar kotak!
    final double baseFittedZoom =
        (math.log(targetWorld / tileSize) / math.ln2).clamp(3.5, 17.4);
    final double computedZoom =
        (baseFittedZoom + zoomOffset).clamp(3.5, 17.8);

    return DarkMapViewport(
      centerLon: centerLon,
      centerLat: centerLat,
      zoom: computedZoom,
      tiltDeg: tiltDeg,
    );
  }
}

/// Algoritma Simplifikasi Geometri Multi-LOD (Ramer-Douglas-Peucker Iteratif)
class RouteGeometrySimplifier {
  RouteGeometrySimplifier._();

  static final LinkedHashMap<String, List<List<double>>> _simplifiedGeoCache =
      LinkedHashMap<String, List<List<double>>>();
  static final LinkedHashMap<String, List<List<double>>> _decimatedRouteCache =
      LinkedHashMap<String, List<List<double>>>();

  /// Simplifikasi koordinat GPS geografis ultra-halus (Douglas-Peucker, default tolerance = 0.000015 derajat ~1.5m)
  /// Hanya dipakai saat merender puluhan rute sekaligus (mis. 79 rute Semua Rute) agar tikungan tajam
  /// tetap presisi mengikuti aspal jalan tanpa terpotong garis lurus.
  /// Untuk trip tunggal / live tracking, gunakan semua titik GPS asli tanpa simplifikasi.
  static List<List<double>> simplifyRoute(
    List<List<double>> points, {
    double tolerance = 0.000015,
    String? cacheKey,
  }) {
    if (points.length <= 3 || tolerance <= 0.0) return points;

    final List<double> first = points.first;
    final List<double> last = points.last;
    final String tolStr = tolerance.toStringAsFixed(7);
    final String key = cacheKey != null
        ? '${cacheKey}_${points.length}_$tolStr'
        : '${points.length}_${first[0].toStringAsFixed(5)}_${first[1].toStringAsFixed(5)}_${last[0].toStringAsFixed(5)}_${last[1].toStringAsFixed(5)}_$tolStr';

    final List<List<double>>? cached = _simplifiedGeoCache[key];
    if (cached != null) return cached;

    final int n = points.length;
    final Uint8List keep = Uint8List(n);
    keep[0] = 1;
    keep[n - 1] = 1;

    final double tolSq = tolerance * tolerance;
    final List<int> stack = <int>[0, n - 1];

    while (stack.isNotEmpty) {
      final int end = stack.removeLast();
      final int start = stack.removeLast();
      if (end - start <= 1) continue;

      double maxDistSq = 0.0;
      int index = start;
      final double ax = points[start][0];
      final double ay = points[start][1];
      final double bx = points[end][0];
      final double by = points[end][1];

      for (int i = start + 1; i < end; i++) {
        final double dSq = _geoPerpendicularDistSq(
          points[i][0],
          points[i][1],
          ax,
          ay,
          bx,
          by,
        );
        if (dSq > maxDistSq) {
          index = i;
          maxDistSq = dSq;
        }
      }

      if (maxDistSq > tolSq) {
        keep[index] = 1;
        stack.add(start);
        stack.add(index);
        stack.add(index);
        stack.add(end);
      }
    }

    final List<List<double>> out = <List<double>>[];
    for (int i = 0; i < n; i++) {
      if (keep[i] == 1) {
        out.add(points[i]);
      }
    }

    _simplifiedGeoCache[key] = out;
    while (_simplifiedGeoCache.length > 320) {
      _simplifiedGeoCache.remove(_simplifiedGeoCache.keys.first);
    }
    return out;
  }

  static double _geoPerpendicularDistSq(
    double px,
    double py,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final double dx = bx - ax;
    final double dy = by - ay;
    final double lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-14) {
      final double ex = px - ax;
      final double ey = py - ay;
      return ex * ex + ey * ey;
    }
    final double t =
        (((px - ax) * dx + (py - ay) * dy) / lenSq).clamp(0.0, 1.0);
    final double projX = ax + t * dx;
    final double projY = ay + t * dy;
    final double rx = px - projX;
    final double ry = py - projY;
    return rx * rx + ry * ry;
  }

  static List<List<double>> decimateRouteForBudget(
    List<List<double>> rawRoute, {
    required int maxPointsPerRoute,
    bool preserveRawPoints = false,
    String? cacheKey,
  }) {
    if (preserveRawPoints) {
      return rawRoute;
    }
    final List<List<double>> simplified = simplifyRoute(
      rawRoute,
      tolerance: 0.000015,
      cacheKey: cacheKey != null ? 'rdp15_$cacheKey' : null,
    );
    if (simplified.length <= maxPointsPerRoute || maxPointsPerRoute < 2) {
      return simplified;
    }
    final String? key = cacheKey != null
        ? '$cacheKey:${simplified.length}:$maxPointsPerRoute'
        : null;
    if (key != null) {
      final List<List<double>>? hit = _decimatedRouteCache[key];
      if (hit != null) return hit;
    }

    final List<List<double>> sampled = <List<double>>[];
    final double step = (simplified.length - 1).toDouble() /
        (maxPointsPerRoute - 1).toDouble();
    for (int i = 0; i < maxPointsPerRoute - 1; i++) {
      final int idx = (i * step).round().clamp(0, simplified.length - 1);
      sampled.add(simplified[idx]);
    }
    sampled.add(simplified.last);

    if (key != null) {
      _decimatedRouteCache[key] = sampled;
      while (_decimatedRouteCache.length > 240) {
        _decimatedRouteCache.remove(_decimatedRouteCache.keys.first);
      }
    }
    return sampled;
  }

  /// Membangun GeoJSON FeatureCollection RFC 7946 untuk MapLibre GL:
  /// - Setiap perjalanan adalah Feature LineString TERPISAH (tidak pernah menggabungkan ujung trip A ke awal trip B).
  /// - Untuk trip tunggal / live tracking, seluruh titik GPS asli dipertahankan 100% agar tikungan jalan akurat.
  /// - Untuk multi-route (mis. 79 perjalanan sekaligus), hanya memakai Douglas-Peucker ultra-halus tolerance = 0.000015 (~1.5m).
  static Map<String, dynamic> buildGeoJsonFeatureCollection(
    List<MapRouteEntry> entries, {
    bool simplifyMultiRoute = true,
    double multiRouteTolerance = 0.000015,
  }) {
    final bool isMulti = entries.length > 1;
    final List<Map<String, dynamic>> features = <Map<String, dynamic>>[];

    for (final MapRouteEntry entry in entries) {
      if (entry.points.length < 2) continue;
      final List<List<double>> sourcePts =
          (isMulti && simplifyMultiRoute)
              ? simplifyRoute(
                  entry.points,
                  tolerance: multiRouteTolerance,
                  cacheKey: 'gj_${entry.id}',
                )
              : entry.points;

      final List<List<double>> coords = <List<double>>[];
      for (final List<double> pt in sourcePts) {
        if (pt.length >= 2 &&
            pt[0].isFinite &&
            pt[1].isFinite &&
            pt[0] >= -180.0 &&
            pt[0] <= 180.0 &&
            pt[1] >= -90.0 &&
            pt[1] <= 90.0) {
          coords.add(<double>[pt[0], pt[1]]);
        }
      }
      if (coords.length < 2) continue;
      if (sourcePts.length == coords.length && sourcePts.any((p) => p.length >= 4)) {
        for (int i = 1; i < coords.length; i++) {
          final p = sourcePts[i];
          final speed = p.length >= 4 ? p[2] : double.nan;
          final color = !speed.isFinite ? '#FF66B8' : speed < 20 ? '#49CDA5'
              : speed < 40 ? '#EBCB55' : speed < 60 ? '#F59945' : '#EF5350';
          features.add(<String, dynamic>{
            'type': 'Feature',
            'properties': <String, dynamic>{'id': entry.id, 'selected': entry.selected, 'speedColor': color},
            'geometry': <String, dynamic>{'type': 'LineString', 'coordinates': <List<double>>[coords[i - 1], coords[i]]},
          });
        }
        continue;
      }

      features.add(<String, dynamic>{
        'type': 'Feature',
        'id': entry.id,
        'properties': <String, dynamic>{
          'id': entry.id,
          'selected': entry.selected,
          'distanceMeters': entry.distanceMeters,
        },
        'geometry': <String, dynamic>{
          'type': 'LineString',
          'coordinates': coords,
        },
      });
    }

    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': features,
    };
  }

  /// Membangun GeoJSON FeatureCollection untuk titik marker (start / end / multi-route node)
  static Map<String, dynamic> buildGeoJsonEndpointsCollection(
    List<MapRouteEntry> entries, {
    bool includeStart = true,
    bool includeEnd = true,
    bool multiRouteNodes = false,
  }) {
    final List<Map<String, dynamic>> features = <Map<String, dynamic>>[];
    final List<MapRouteEntry> valid =
        entries.where((MapRouteEntry e) => e.points.isNotEmpty).toList();
    if (valid.isEmpty) {
      return <String, dynamic>{
        'type': 'FeatureCollection',
        'features': features,
      };
    }

    bool isValidPt(List<double> pt) =>
        pt.length >= 2 &&
        pt[0].isFinite &&
        pt[1].isFinite &&
        pt[0] >= -180.0 &&
        pt[0] <= 180.0 &&
        pt[1] >= -90.0 &&
        pt[1] <= 90.0;

    if (multiRouteNodes && valid.length > 1) {
      for (final MapRouteEntry entry in valid) {
        final List<double> first = entry.points.first;
        if (isValidPt(first)) {
          features.add(<String, dynamic>{
            'type': 'Feature',
            'properties': <String, dynamic>{'kind': 'node', 'id': entry.id},
            'geometry': <String, dynamic>{
              'type': 'Point',
              'coordinates': <double>[first[0], first[1]],
            },
          });
        }
        if (entry.points.length >= 2) {
          final List<double> last = entry.points.last;
          if (isValidPt(last)) {
            features.add(<String, dynamic>{
              'type': 'Feature',
              'properties': <String, dynamic>{'kind': 'node', 'id': entry.id},
              'geometry': <String, dynamic>{
                'type': 'Point',
                'coordinates': <double>[last[0], last[1]],
              },
            });
          }
        }
      }
    }

    final MapRouteEntry primary = valid.first;
    if (includeStart && isValidPt(primary.points.first)) {
      final List<double> s = primary.points.first;
      features.add(<String, dynamic>{
        'type': 'Feature',
        'properties': <String, dynamic>{'kind': 'start', 'id': primary.id},
        'geometry': <String, dynamic>{
          'type': 'Point',
          'coordinates': <double>[s[0], s[1]],
        },
      });
    }
    if (includeEnd && primary.points.length >= 2 && isValidPt(primary.points.last)) {
      final List<double> e = primary.points.last;
      features.add(<String, dynamic>{
        'type': 'Feature',
        'properties': <String, dynamic>{'kind': 'end', 'id': primary.id},
        'geometry': <String, dynamic>{
          'type': 'Point',
          'coordinates': <double>[e[0], e[1]],
        },
      });
    }

    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': features,
    };
  }

  /// Menghitung bounding box geografis [minLat, maxLat, minLon, maxLon] dari sekumpulan rute
  static ({double minLat, double maxLat, double minLon, double maxLon})?
      computeGeographicBounds(Iterable<List<List<double>>> routes) {
    double minLat = 90.0;
    double maxLat = -90.0;
    double minLon = 180.0;
    double maxLon = -180.0;
    bool found = false;

    for (final List<List<double>> route in routes) {
      for (final List<double> pt in route) {
        if (pt.length < 2) continue;
        final double lon = pt[0];
        final double lat = pt[1];
        if (!lon.isFinite ||
            !lat.isFinite ||
            lon < -180.0 ||
            lon > 180.0 ||
            lat < -90.0 ||
            lat > 90.0) {
          continue;
        }
        if (lat < minLat) minLat = lat;
        if (lat > maxLat) maxLat = lat;
        if (lon < minLon) minLon = lon;
        if (lon > maxLon) maxLon = lon;
        found = true;
      }
    }

    if (!found) return null;
    // Pastikan bounds tidak degenerate (0 area) saat hanya ada 1 titik / rute sangat pendek
    if ((maxLat - minLat).abs() < 0.0005) {
      minLat -= 0.0005;
      maxLat += 0.0005;
    }
    if ((maxLon - minLon).abs() < 0.0005) {
      minLon -= 0.0005;
      maxLon += 0.0005;
    }
    return (
      minLat: minLat,
      maxLat: maxLat,
      minLon: minLon,
      maxLon: maxLon,
    );
  }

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

/// Helper Gambar Marker & Garis Rute Neon Pink Menyala Gaya GTA VI (10x Lebih Ringan, Tanpa MaskFilter.blur!)
/// - Layer 1 (Glow luar): Color(0x4DFF2A9D) (opacity 30%), strokeWidth: 9.0
/// - Layer 2 (Inti neon): Color(0xFFFF4DB2), strokeWidth: 4.0
/// - Multi-Route Endpoint Node: bulatan kecil bersinar lembut (radius 3.0, #FF85C8, stroke putih tipis)
/// - Single Trip Focus Start Marker: Panah putih dalam lingkaran hitam (▲)
/// - Single Trip Focus End Marker: Titik pink ber-outline hitam (●)
class Map2DMarkers {
  Map2DMarkers._();

  /// Gambar Marker AWAL PERJALANAN (Single Trip Focus): Panah putih dalam lingkaran hitam
  static void drawStartArrowMarker(
    Canvas canvas,
    Offset center, {
    required double angleRad,
    double radius = 9.0,
  }) {
    canvas.drawCircle(
      center,
      radius + 2.0,
      Paint()..color = const Color(0x66000000),
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Map2DColors.startMarkerFill
        ..style = PaintingStyle.fill,
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFFF1F5F4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (radius * 0.21).clamp(1.4, 2.1),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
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

  /// Gambar Marker AKHIR PERJALANAN (Single Trip Focus): Titik Pink (#FF4DB2) ber-outline hitam pekat (#111318)
  static void drawEndPinkMarker(
    Canvas canvas,
    Offset center, {
    double radius = 5.8,
    bool emphasized = true,
  }) {
    if (emphasized) {
      canvas.drawCircle(
        center,
        radius * 1.9,
        Paint()..color = const Color(0x4DFF2A9D),
      );
    }
    canvas.drawCircle(
      center,
      radius + 1.8,
      Paint()
        ..color = const Color(0xFF111318)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFFFF4DB2)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius * 0.38,
      Paint()
        ..color = const Color(0xFFFFBCE3)
        ..style = PaintingStyle.fill,
    );
  }

  /// Gambar titik rute kecil bersinar lembut (radius 3.0, #FF85C8, stroke putih tipis)
  /// Digunakan pada mode Semua Rute (79 perjalanan) agar marker tidak menumpuk berantakan!
  static void drawMultiRouteEndpointDot(
    Canvas canvas,
    Offset center, {
    double radius = 3.0,
  }) {
    canvas.drawCircle(
      center,
      radius * 1.8,
      Paint()..color = const Color(0x38FF2A9D),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Map2DColors.multiRoutePulseDot
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xD9FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
  }

  /// Gambar Garis Rute Neon Pink Menyala (GTA VI GPS Line — 2 Tumpukan Stroke Solid Ringan Tanpa MaskFilter.blur!):
  /// - Layer 1 (Glow luar): Color(0x4DFF2A9D) (opacity 30%), strokeWidth: 9.0
  /// - Layer 2 (Inti neon): Color(0xFFFF4DB2), strokeWidth: 4.0
  static void drawPinkRoutePolyline(
    Canvas canvas,
    List<Offset> pts, {
    double coreWidth = 4.0,
    bool selected = true,
    bool miniMap = false,
  }) {
    if (pts.length < 2) return;
    final Path path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final double scale = coreWidth / 4.0;
    final double effectiveCore =
        (selected ? 4.0 : 3.1) * (miniMap ? 0.85 : scale.clamp(0.75, 1.35));
    final double outerWidth =
        (selected ? 9.0 : 6.8) * (miniMap ? 0.85 : scale.clamp(0.75, 1.35));

    // Layer 1 (Glow luar — TANPA MaskFilter.blur agar 10x lebih ringan & 60 FPS):
    // Color(0x4DFF2A9D) (opacity 30%), strokeWidth: 9.0
    final Paint outerGlow = Paint()
      ..color = selected
          ? const Color(0x4DFF2A9D)
          : const Color(0x33FF2A9D)
      ..strokeWidth = outerWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, outerGlow);

    // Layer 2 (Inti neon): Color(0xFFFF4DB2), strokeWidth: 4.0
    final Paint corePaint = Paint()
      ..color = selected
          ? const Color(0xFFFF4DB2)
          : const Color(0xD9FF4DB2)
      ..strokeWidth = effectiveCore
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, corePaint);
  }
}

/// Vector Tile Provider HD Gaya GTA VI (OpenFreeMap MVT Vector Tiles — Zero API Key)
/// - Mengunduh vector tile (.pbf) dari OpenFreeMap (`https://tiles.openfreemap.org/planet/...`)
/// - Mendekode geometri jalan, air, taman, dan blok gedung 3D secara murni tanpa layer teks/label
/// - 100% bebas burik dan tajam di semua level zoom
class DarkMapTileProvider extends ChangeNotifier {
  DarkMapTileProvider._();

  static final DarkMapTileProvider instance = DarkMapTileProvider._();

  static const int _maxMemoryTiles = 96;
  static const int _maxConcurrentDownloads = 3;

  static const String userAgentPackageName = 'com.motoodo.app';
  static const String openFreeMapStyleUrl =
      'https://tiles.openfreemap.org/styles/positron';
  static const String osmTileUrlTemplate =
      'https://tiles.openfreemap.org/styles/positron';
  static const String osmAttributionText = '© OpenFreeMap • © OpenStreetMap';

  /// Disimpan untuk kompatibilitas API
  static const ColorFilter obsidianTileColorFilter = ColorFilter.matrix(<double>[
    -0.2000, -0.6800, -0.0700, 0.0, 212.0,
    -0.2150, -0.7100, -0.0750, 0.0, 224.0,
    -0.2350, -0.7500, -0.0850, 0.0, 244.0,
     0.0000,  0.0000,  0.0000, 1.0,   0.0,
  ]);

  final LinkedHashMap<SlippyTileKey, DecodedVectorTile> _vectorMemoryCache =
      LinkedHashMap<SlippyTileKey, DecodedVectorTile>();
  final Set<SlippyTileKey> _inFlight = <SlippyTileKey>{};
  final Queue<SlippyTileKey> _downloadQueue = Queue<SlippyTileKey>();

  int _activeWorkers = 0;
  HttpClient? _httpClient;
  Directory? _diskCacheDir;
  String? _resolvedVectorTileTemplate;
  bool _resolvingTemplate = false;
  bool _networkDisabledForTests = false;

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

  int get cachedTileCount => _vectorMemoryCache.length;

  /// Ambil decoded vector tile dari memori; jika belum ada, jadwalkan pemuatan dari disk/OpenFreeMap.
  DecodedVectorTile? getOrQueueVectorTile(SlippyTileKey key) {
    final DecodedVectorTile? hit = _vectorMemoryCache.remove(key);
    if (hit != null) {
      _vectorMemoryCache[key] = hit;
      return hit;
    }
    _enqueue(key);
    return null;
  }

  /// Cari parent vector tile (z-1, z-2) bila zoom saat ini sedang dimuat
  ({DecodedVectorTile tile, int zoomDiff, int subX, int subY})?
      findParentVectorTile(SlippyTileKey key) {
    for (int step = 1; step <= 2; step++) {
      final int parentZ = key.z - step;
      if (parentZ < 3) break;
      final int divisor = 1 << step;
      final int parentX = key.x ~/ divisor;
      final int parentY = key.y ~/ divisor;
      final SlippyTileKey parentKey = SlippyTileKey(parentZ, parentX, parentY);
      final DecodedVectorTile? parentTile = _vectorMemoryCache[parentKey];
      if (parentTile != null && !parentTile.isEmpty) {
        return (
          tile: parentTile,
          zoomDiff: step,
          subX: key.x % divisor,
          subY: key.y % divisor,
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
      if (_vectorMemoryCache.containsKey(nextKey) ||
          _inFlight.contains(nextKey)) {
        continue;
      }
      _activeWorkers++;
      _inFlight.add(nextKey);
      unawaited(_fetchVectorTileWorker(nextKey));
    }
  }

  Future<Directory?> _resolveDiskCacheDir() async {
    if (_diskCacheDir != null) return _diskCacheDir;
    try {
      final Directory dir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}odo_gta_vector_tiles',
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

  Future<String> _resolveOpenFreeMapTileTemplate() async {
    if (_resolvedVectorTileTemplate != null) {
      return _resolvedVectorTileTemplate!;
    }
    if (_resolvingTemplate) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (_resolvedVectorTileTemplate != null) {
        return _resolvedVectorTileTemplate!;
      }
    }
    _resolvingTemplate = true;
    try {
      _httpClient ??= HttpClient()
        ..connectionTimeout = const Duration(seconds: 5)
        ..idleTimeout = const Duration(seconds: 10)
        ..userAgent =
            'MOTO-ODO/2.2 ($userAgentPackageName; GTA-VI-VectorEngine)';

      final HttpClientRequest req = await _httpClient!.getUrl(
        Uri.parse('https://tiles.openfreemap.org/planet'),
      );
      final HttpClientResponse res =
          await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode == HttpStatus.ok) {
        final String body = await res.transform(utf8.decoder).join();
        final dynamic decoded = jsonDecode(body);
        if (decoded is Map &&
            decoded['tiles'] is List &&
            (decoded['tiles'] as List).isNotEmpty) {
          final String firstUrl = (decoded['tiles'] as List).first.toString();
          if (firstUrl.contains('{z}') &&
              firstUrl.contains('{x}') &&
              firstUrl.contains('{y}')) {
            _resolvedVectorTileTemplate = firstUrl;
            return firstUrl;
          }
        }
      }
    } catch (_) {
    } finally {
      _resolvingTemplate = false;
    }
    _resolvedVectorTileTemplate =
        'https://tiles.openfreemap.org/planet/{z}/{x}/{y}.pbf';
    return _resolvedVectorTileTemplate!;
  }

  Future<void> _fetchVectorTileWorker(SlippyTileKey key) async {
    try {
      Uint8List? rawPbf;
      final Directory? cacheDir = await _resolveDiskCacheDir();
      File? diskFile;

      if (cacheDir != null) {
        diskFile = File(
          '${cacheDir.path}${Platform.pathSeparator}ofm_mvt_${key.z}_${key.x}_${key.y}.pbf',
        );
        if (diskFile.existsSync()) {
          final DateTime modified = diskFile.lastModifiedSync();
          if (DateTime.now().difference(modified).inDays < 28) {
            rawPbf = await diskFile.readAsBytes();
          }
        }
      }

      rawPbf ??= await _downloadMvtFromOpenFreeMap(key);
      if (rawPbf == null || rawPbf.isEmpty) return;

      if (diskFile != null && !diskFile.existsSync()) {
        try {
          await diskFile.writeAsBytes(rawPbf, flush: false);
        } catch (_) {}
      }

      // Auto-detect gzip header (0x1F 0x8B) pada file .pbf
      Uint8List uncompressed = rawPbf;
      if (rawPbf.length >= 2 && rawPbf[0] == 0x1F && rawPbf[1] == 0x8B) {
        uncompressed = Uint8List.fromList(gzip.decode(rawPbf));
      }

      final DecodedVectorTile decoded = MvtBinaryDecoder.decode(uncompressed);
      _putInMemoryCache(key, decoded);
      notifyListeners();
    } catch (_) {
    } finally {
      _inFlight.remove(key);
      _activeWorkers = math.max(0, _activeWorkers - 1);
      _pumpQueue();
    }
  }

  Future<Uint8List?> _downloadMvtFromOpenFreeMap(SlippyTileKey key) async {
    if (_isRunningInFlutterTest) return null;
    try {
      final String template = await _resolveOpenFreeMapTileTemplate();
      final String url = template
          .replaceAll('{z}', '${key.z}')
          .replaceAll('{x}', '${key.x}')
          .replaceAll('{y}', '${key.y}');

      _httpClient ??= HttpClient()
        ..connectionTimeout = const Duration(seconds: 5)
        ..idleTimeout = const Duration(seconds: 10)
        ..userAgent =
            'MOTO-ODO/2.2 ($userAgentPackageName; GTA-VI-VectorEngine)';

      final HttpClientRequest request = await _httpClient!.getUrl(
        Uri.parse(url),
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

  void _putInMemoryCache(SlippyTileKey key, DecodedVectorTile tile) {
    _vectorMemoryCache.remove(key);
    _vectorMemoryCache[key] = tile;
    while (_vectorMemoryCache.length > _maxMemoryTiles) {
      final SlippyTileKey oldest = _vectorMemoryCache.keys.first;
      _vectorMemoryCache.remove(oldest);
    }
  }
}
