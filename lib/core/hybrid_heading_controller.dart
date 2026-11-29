import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';

/// Controller Hybrid Bearing (Kompas + GPS Course) untuk rotasi peta 3D GTA VI secara real-time:
/// - Saat diam atau kecepatan < 5 km/h (hadap kanan, kiri, atau berbalik ke belakang):
///   Menggunakan sensor kompas (FlutterCompass.events) yang dihaluskan dengan low-pass shortest-angle
///   interpolation (faktor 0.25) agar putaran peta mulus tanpa bergetar (jitter).
/// - Saat berkendara (kecepatan >= 5 km/h):
///   Menggunakan position.heading dari GPS agar arah jalan raya selalu lurus ke atas layar.
class HybridHeadingController extends ChangeNotifier {
  HybridHeadingController({
    double initialBearingDeg = 0.0,
    this.smoothingFactor = 0.25,
    this.gpsSpeedThresholdKmh = 5.0,
    this.cameraUpdateThresholdDeg = 2.0,
    Stream<CompassEvent>? compassStreamOverride,
    bool autoStart = true,
  }) : _smoothBearing = normalizeAngle(initialBearingDeg),
       _fallbackBearing = normalizeAngle(initialBearingDeg),
       _compassStreamOverride = compassStreamOverride {
    if (autoStart) {
      start();
    }
  }

  final double smoothingFactor;
  final double gpsSpeedThresholdKmh;
  final double cameraUpdateThresholdDeg;
  final Stream<CompassEvent>? _compassStreamOverride;

  StreamSubscription<CompassEvent>? _compassSub;
  double _smoothBearing;
  double _fallbackBearing;
  double _lastNotifiedBearing = -999.0;
  double? _rawCompassDeg;
  double? _gpsHeadingDeg;
  double _speedKmh = 0.0;
  bool _hasReceivedHeading = false;
  bool _disposed = false;

  /// Bearing halus saat ini dalam derajat [0..360)
  double get smoothBearing => _smoothBearing;

  /// Nilai mentah terakhir dari sensor kompas (jika tersedia)
  double? get rawCompassDeg => _rawCompassDeg;

  /// Nilai heading GPS terakhir
  double? get gpsHeadingDeg => _gpsHeadingDeg;

  /// Kecepatan kendaraan saat ini (km/h)
  double get speedKmh => _speedKmh;

  /// Apakah saat ini sedang menggunakan heading GPS (>= 5 km/h) atau sensor kompas (< 5 km/h)
  bool get isUsingGpsCourse =>
      _speedKmh >= gpsSpeedThresholdKmh &&
      _gpsHeadingDeg != null &&
      _gpsHeadingDeg!.isFinite;

  /// Normalisasi sudut ke rentang [0, 360)
  static double normalizeAngle(double deg) {
    if (!deg.isFinite) return 0.0;
    final double mod = deg % 360.0;
    return mod < 0.0 ? mod + 360.0 : mod;
  }

  /// Selisih sudut terpendek bertanda dalam rentang [-180, 180]
  static double shortestAngleDelta(double fromDeg, double toDeg) {
    final double from = normalizeAngle(fromDeg);
    final double to = normalizeAngle(toDeg);
    double diff = ((to - from + 540.0) % 360.0) - 180.0;
    if (diff < -180.0) diff += 360.0;
    return diff;
  }

  /// Low-pass shortest-angle interpolation (menangani wrap-around 355° <-> 5° secara mulus tanpa berputar 350°)
  static double shortestAngleLerp(
    double currentDeg,
    double targetDeg, {
    double factor = 0.25,
  }) {
    final double t = factor.clamp(0.0, 1.0);
    final double delta = shortestAngleDelta(currentDeg, targetDeg);
    return normalizeAngle(currentDeg + delta * t);
  }

  /// Menghitung azimuth / bearing geografis (0° = Utara, 90° = Timur, 180° = Selatan, 270° = Barat)
  /// dari pasangan koordinat [lon, lat] awal ke akhir.
  static double computeSegmentBearingDeg(
    List<double> fromLonLat,
    List<double> toLonLat,
  ) {
    if (fromLonLat.length < 2 || toLonLat.length < 2) return 0.0;
    final double lon1 = fromLonLat[0] * math.pi / 180.0;
    final double lat1 = fromLonLat[1] * math.pi / 180.0;
    final double lon2 = toLonLat[0] * math.pi / 180.0;
    final double lat2 = toLonLat[1] * math.pi / 180.0;
    final double dLon = lon2 - lon1;
    final double y = math.sin(dLon) * math.cos(lat2);
    final double x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    if (x.abs() < 1e-12 && y.abs() < 1e-12) return 0.0;
    return normalizeAngle(math.atan2(y, x) * 180.0 / math.pi);
  }

  /// Menghitung bearing dari segmen akhir rute yang memiliki panjang memadai (> ~3 meter)
  static double computeRouteTailBearingDeg(List<List<double>> route) {
    if (route.length < 2) return 0.0;
    final List<double> endPt = route.last;
    for (int i = route.length - 2; i >= 0; i--) {
      final List<double> prev = route[i];
      final double dLon = endPt[0] - prev[0];
      final double dLat = endPt[1] - prev[1];
      if (dLon * dLon + dLat * dLat >= 9e-10) {
        return computeSegmentBearingDeg(prev, endPt);
      }
    }
    return computeSegmentBearingDeg(route[route.length - 2], endPt);
  }

  /// Cek apakah kamera perlu di-update (perubahan sudut > 2°)
  bool shouldUpdateCamera(double lastCameraBearingDeg) {
    return shortestAngleDelta(lastCameraBearingDeg, _smoothBearing).abs() >
        cameraUpdateThresholdDeg;
  }

  void start() {
    if (_disposed || _compassSub != null) return;
    try {
      final Stream<CompassEvent>? stream =
          _compassStreamOverride ?? FlutterCompass.events;
      if (stream == null) return;
      _compassSub = stream.listen(
        (CompassEvent event) {
          final double? h = event.heading;
          if (h != null && h.isFinite) {
            onCompassReading(h);
          }
        },
        onError: (_) {
          // Abaikan error sensor pada emulator / perangkat tanpa magnetometer
        },
      );
    } on MissingPluginException {
      // Aman saat berjalan di lingkungan widget test / platform non-sensor
    } on PlatformException {
      // Aman jika sensor tidak tersedia
    } catch (_) {
      // Fallback aman
    }
  }

  /// Terima pembacaan kompas baru (0..360°)
  void onCompassReading(double headingDeg) {
    if (_disposed || !headingDeg.isFinite) return;
    _rawCompassDeg = normalizeAngle(headingDeg);
    if (!isUsingGpsCourse) {
      _applyTargetBearing(_rawCompassDeg!);
    }
  }

  /// Perbarui kecepatan kendaraan (km/h), GPS heading (course), dan fallback bearing segmen akhir trip
  void updateTelemetry({
    required double speedKmh,
    double? gpsHeadingDeg,
    double? fallbackBearingDeg,
  }) {
    if (_disposed) return;
    _speedKmh = speedKmh.isFinite ? math.max(0.0, speedKmh) : 0.0;
    if (gpsHeadingDeg != null && gpsHeadingDeg.isFinite) {
      _gpsHeadingDeg = normalizeAngle(gpsHeadingDeg);
    }
    if (fallbackBearingDeg != null && fallbackBearingDeg.isFinite) {
      _fallbackBearing = normalizeAngle(fallbackBearingDeg);
    }

    if (isUsingGpsCourse) {
      _applyTargetBearing(_gpsHeadingDeg!);
    } else if (_rawCompassDeg != null) {
      _applyTargetBearing(_rawCompassDeg!);
    } else if (!_hasReceivedHeading) {
      _smoothBearing = _fallbackBearing;
      _hasReceivedHeading = true;
      _maybeNotify();
    }
  }

  void _applyTargetBearing(double targetDeg) {
    if (!_hasReceivedHeading) {
      _smoothBearing = normalizeAngle(targetDeg);
      _hasReceivedHeading = true;
    } else {
      _smoothBearing = shortestAngleLerp(
        _smoothBearing,
        targetDeg,
        factor: smoothingFactor,
      );
    }
    _maybeNotify();
  }

  void _maybeNotify() {
    if (_disposed) return;
    if (_lastNotifiedBearing < 0.0 ||
        shortestAngleDelta(_lastNotifiedBearing, _smoothBearing).abs() >= 0.4) {
      _lastNotifiedBearing = _smoothBearing;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _compassSub?.cancel();
    _compassSub = null;
    super.dispose();
  }
}
