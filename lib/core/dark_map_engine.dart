import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 4 Mode Peta Gelap Minimalis MOTO ODO
enum DarkMapMode {
  /// Peta jalan OpenStreetMap standar yang difilter GPU Dark-Mode Matrix (invert + desaturate + charcoal) + rute neon
  minimalistDark,

  /// Peta jalan gelap + rute dengan gradasi warna berdasarkan kecepatan/segmen
  speedHeatmap,

  /// Kanvas hitam pekat #000000 hemat daya layar AMOLED + grid tipis + rute neon
  amoledPitchBlack,

  /// Kanvas vektor takometer offline murni tanpa unduhan tile jaringan
  offlineTachGrid,
}

extension DarkMapModeX on DarkMapMode {
  String get label {
    switch (this) {
      case DarkMapMode.minimalistDark:
        return 'Gelap Minimalis';
      case DarkMapMode.speedHeatmap:
        return 'Heatmap Kecepatan';
      case DarkMapMode.amoledPitchBlack:
        return 'AMOLED Pekat';
      case DarkMapMode.offlineTachGrid:
        return 'Kanvas Offline';
    }
  }

  String get shortLabel {
    switch (this) {
      case DarkMapMode.minimalistDark:
        return 'Gelap';
      case DarkMapMode.speedHeatmap:
        return 'Heatmap';
      case DarkMapMode.amoledPitchBlack:
        return 'AMOLED';
      case DarkMapMode.offlineTachGrid:
        return 'Offline';
    }
  }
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

  /// Hitung kamera yang memuat seluruh titik rute secara proporsional di dalam [canvasSize]
  static DarkMapViewport fitRoute({
    required List<List<double>> points,
    required Size canvasSize,
    double padding = 28.0,
    double? fallbackLon,
    double? fallbackLat,
    double defaultSinglePointZoom = 15.5,
  }) {
    final List<List<double>> valid = points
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

    if (valid.isEmpty) {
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

    if (valid.length == 1) {
      return DarkMapViewport(
        centerLon: valid.first[0],
        centerLat: valid.first[1],
        zoom: defaultSinglePointZoom,
      );
    }

    double minNormX = 1.0;
    double maxNormX = 0.0;
    double minNormY = 1.0;
    double maxNormY = 0.0;

    for (final List<double> pt in valid) {
      final double nx = lonToNormX(pt[0]);
      final double ny = latToNormY(pt[1]);
      if (nx < minNormX) minNormX = nx;
      if (nx > maxNormX) maxNormX = nx;
      if (ny < minNormY) minNormY = ny;
      if (ny > maxNormY) maxNormY = ny;
    }

    final double centerLon = normXToLon((minNormX + maxNormX) / 2.0);
    final double centerLat = normYToLat((minNormY + maxNormY) / 2.0);

    final double availW = math.max(32.0, canvasSize.width - padding * 2.0);
    final double availH = math.max(32.0, canvasSize.height - padding * 2.0);
    final double spanX = math.max(maxNormX - minNormX, 1e-6);
    final double spanY = math.max(maxNormY - minNormY, 1e-6);

    final double requiredWorldW = availW / spanX;
    final double requiredWorldH = availH / spanY;
    final double targetWorld = math.min(requiredWorldW, requiredWorldH);
    final double computedZoom =
        (math.log(targetWorld / tileSize) / math.ln2).clamp(10.0, 17.2);

    return DarkMapViewport(
      centerLon: centerLon,
      centerLat: centerLat,
      zoom: computedZoom,
    );
  }
}

/// Algoritma Simplifikasi Geometri Multi-LOD (Ramer-Douglas-Peucker Iteratif)
/// Menjaga jumlah verteks yang digambar GPU tetap ringan di berbagai level zoom.
class RouteGeometrySimplifier {
  RouteGeometrySimplifier._();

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

    // Haluskan dengan moving-average window 3 segmen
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

/// GPU-Accelerated Dark Map Tile Engine (Zero API Key)
/// - Tier 1: In-Memory GPU Texture LRU Cache (`ui.Image`)
/// - Tier 2: Persistent Disk Cache di `Directory.systemTemp / odo_dark_tiles`
/// - Parent-Tile Mipmap Fallback (zero blank flashes saat zoom/pan)
/// - OpenStreetMap Standard Tiles (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`)
///   + GPU Dark-Mode ColorFilter.matrix (invert + desaturate + obsidian charcoal tint)
class DarkMapTileProvider extends ChangeNotifier {
  DarkMapTileProvider._();

  static final DarkMapTileProvider instance = DarkMapTileProvider._();

  static const int _maxMemoryTiles = 96;
  static const int _maxConcurrentDownloads = 2;

  /// Package name / User-Agent resmi aplikasi MOTO ODO sesuai kebijakan OSM Tile Usage Policy
  static const String userAgentPackageName = 'com.motoodo.app';
  static const String osmTileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Matriks warna GPU Dark-Mode (Invert + Desaturate + Obsidian Teal/Charcoal LUT)
  /// Mengubah ubin terang OpenStreetMap menjadi peta gelap minimalis (#0B1112 / #0F1A1A)
  /// secara langsung di GPU (Skia/Impeller) tanpa memerlukan penyedia tile ber-API key.
  static const ColorFilter obsidianTileColorFilter = ColorFilter.matrix(<double>[
    -0.2126, -0.7152, -0.0722, 0.0, 215.0, // R (inverted luminance + charcoal cap)
    -0.2250, -0.7400, -0.0850, 0.0, 232.0, // G (subtle obsidian teal tone)
    -0.2400, -0.7700, -0.0950, 0.0, 244.0, // B (deep cool slate contrast)
     0.0000,  0.0000,  0.0000, 1.0,   0.0, // A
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
      // Refresh posisi LRU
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
    // Batasi antrean agar tile yang sudah di-pan jauh tidak menghambat viewport aktif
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
      // Abaikan kegagalan jaringan; kanvas otomatis menampilkan grid takometer gelap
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
