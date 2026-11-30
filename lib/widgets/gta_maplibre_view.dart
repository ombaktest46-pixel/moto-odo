import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../core/hybrid_heading_controller.dart';
import '../theme/app_theme.dart';
import 'odo_empty_state.dart';
import 'odo_svg_icon.dart';
import 'route_canvas.dart';

/// Jalur file Custom Style JSON lokal MapLibre GL (OpenFreeMap • Zero API Key • Tanpa Label Teks)
class GtaMapStyles {
  GtaMapStyles._();

  static const String night = 'assets/map_styles/gta_night.json';
  static const String day = 'assets/map_styles/gta_day.json';
  static const String routeSourceId = 'route';
  static const String endpointsSourceId = 'route-endpoints';
}

/// Deteksi aman apakah perangkat mendukung native MapLibre GL (Android / iOS di luar harness flutter test).
bool shouldUseNativeMapLibre() {
  if (kIsWeb) return false;
  final bool isMobile = defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  if (!isMobile) return false;
  final String bindingName = WidgetsBinding.instance.runtimeType.toString();
  if (bindingName.contains('Test')) return false;
  return true;
}

/// Peta Always-On 3D MapLibre GL Gaya GTA VI untuk Sisi Kanan Widget 4×2 (Dashboard Bawah)
/// - Menggunakan MapLibreMap native dengan style lokal assets/map_styles/gta_night.json
///   (OpenFreeMap vector tiles, gedung 3D fill-extrusion, jalan bersih tanpa teks/label).
/// - Selalu terkunci pada sudut kamera 3D (tilt: 60.0°, zoom: 17.0) baik saat GPS ON maupun OFF.
/// - Rotasi real-time mengikuti HybridHeadingController:
///   * Diam / kecepatan < 5 km/h: sensor kompas (FlutterCompass.events) dengan shortest-angle lerp (0.25)
///     sehingga berputar mulus saat HP diarahkan ke kanan, kiri, atau berbalik ke belakang.
///   * Berkendara >= 5 km/h: GPS course (position.heading) agar jalan raya selalu lurus ke atas.
/// - Ikon N (Utara) berputar berlawanan arah bearing (Transform.rotate(angle: -smoothBearing * pi / 180)).
/// - Jika user menggeser/memutar peta manual, tombol Re-Center / Follow Mode muncul untuk mengunci kembali.
class GtaMapLibre3DNavigationMap extends StatefulWidget {
  const GtaMapLibre3DNavigationMap({
    super.key,
    required this.routePoints,
    required this.distanceBadgeText,
    required this.speedKmh,
    this.gpsHeadingDeg,
    this.liveLon,
    this.liveLat,
    this.isGpsRunning = false,
    this.height = 188.0,
    this.onTap,
    this.headingControllerOverride,
  });

  /// Titik GPS asli rute aktif atau trip terakhir (tanpa simplifikasi agresif agar presisi mengikuti aspal jalan)
  final List<List<double>> routePoints;
  final String distanceBadgeText;
  final double speedKmh;
  final double? gpsHeadingDeg;
  final double? liveLon;
  final double? liveLat;
  final bool isGpsRunning;
  final double height;
  final VoidCallback? onTap;
  final HybridHeadingController? headingControllerOverride;

  @override
  State<GtaMapLibre3DNavigationMap> createState() =>
      _GtaMapLibre3DNavigationMapState();
}

class _GtaMapLibre3DNavigationMapState
    extends State<GtaMapLibre3DNavigationMap> {
  static const double _navZoom = 17.0;
  static const double _navTilt = 60.0;

  late final HybridHeadingController _headingCtrl;
  late final bool _ownsHeadingCtrl;

  MapLibreMapController? _mapController;
  bool _styleLoaded = false;
  bool _isFollowing = true;
  bool _programmaticMove = false;
  Offset? _pointerDownPos;
  double _lastCameraBearing = -999.0;
  LatLng? _lastCameraTarget;

  @override
  void initState() {
    super.initState();
    _ownsHeadingCtrl = widget.headingControllerOverride == null;
    final double initialFallbackBearing = _resolveFallbackBearing();
    _headingCtrl = widget.headingControllerOverride ??
        HybridHeadingController(
          initialBearingDeg: initialFallbackBearing,
          smoothingFactor: 0.25,
          gpsSpeedThresholdKmh: 5.0,
          cameraUpdateThresholdDeg: 2.0,
          autoStart: shouldUseNativeMapLibre(),
        );
    _headingCtrl.addListener(_onHeadingChanged);
    _syncTelemetryToHeading();
  }

  @override
  void didUpdateWidget(covariant GtaMapLibre3DNavigationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTelemetryToHeading();

    final bool routeChanged = oldWidget.routePoints != widget.routePoints ||
        oldWidget.routePoints.length != widget.routePoints.length;
    if (routeChanged && _styleLoaded) {
      unawaited(_pushRouteGeoJson());
    }

    final bool locChanged = oldWidget.liveLon != widget.liveLon ||
        oldWidget.liveLat != widget.liveLat ||
        routeChanged;
    if (locChanged && _isFollowing && _styleLoaded) {
      _updateLiveCamera(force: true);
    }
  }

  @override
  void dispose() {
    _headingCtrl.removeListener(_onHeadingChanged);
    if (_ownsHeadingCtrl) {
      _headingCtrl.dispose();
    }
    super.dispose();
  }

  double _resolveFallbackBearing() {
    if (widget.gpsHeadingDeg != null &&
        widget.gpsHeadingDeg!.isFinite &&
        widget.gpsHeadingDeg! != 0.0) {
      return HybridHeadingController.normalizeAngle(widget.gpsHeadingDeg!);
    }
    if (widget.routePoints.length >= 2) {
      return HybridHeadingController.computeRouteTailBearingDeg(
        widget.routePoints,
      );
    }
    return 0.0;
  }

  LatLng _resolveTargetLatLng() {
    if (widget.isGpsRunning &&
        widget.liveLon != null &&
        widget.liveLat != null &&
        widget.liveLon!.isFinite &&
        widget.liveLat!.isFinite) {
      return LatLng(widget.liveLat!, widget.liveLon!);
    }
    if (widget.routePoints.length >= 2) {
      final ({double minLat, double maxLat, double minLon, double maxLon})? box =
          RouteGeometrySimplifier.computeGeographicBounds(
        <List<List<double>>>[widget.routePoints],
      );
      if (box != null) {
        return LatLng(
          (box.minLat + box.maxLat) * 0.5,
          (box.minLon + box.maxLon) * 0.5,
        );
      }
    }
    if (widget.routePoints.isNotEmpty && widget.routePoints.last.length >= 2) {
      final List<double> pt = widget.routePoints.last;
      return LatLng(pt[1], pt[0]);
    }
    if (widget.liveLon != null &&
        widget.liveLat != null &&
        widget.liveLon!.isFinite &&
        widget.liveLat!.isFinite) {
      return LatLng(widget.liveLat!, widget.liveLon!);
    }
    return const LatLng(-6.175392, 106.827153);
  }

  /// Menentukan skala zoom 3D yang pas (tilt 60°):
  /// - Saat GPS ON (live): zoom jalan raya dekat Z17.0 mengikuti posisi motor secara real-time.
  /// - Saat GPS OFF (standby): hitung zoom pas berdasarkan rentang geografis rute terakhir
  ///   (dibatasi [11.5 .. 16.5]) agar rute neon pink tampil utuh & proporsional di dalam Widget 4x2
  ///   (tidak nyangkut zoom 0,01 km dan tidak terpotong keluar kotak!).
  double _resolveTargetZoom() {
    if (widget.isGpsRunning) {
      return _navZoom;
    }
    if (widget.routePoints.length >= 2) {
      final ({double minLat, double maxLat, double minLon, double maxLon})? box =
          RouteGeometrySimplifier.computeGeographicBounds(
        <List<List<double>>>[widget.routePoints],
      );
      if (box != null) {
        final double spanX = (DarkMapViewport.lonToNormX(box.maxLon) -
                DarkMapViewport.lonToNormX(box.minLon))
            .abs();
        final double spanY = (DarkMapViewport.latToNormY(box.minLat) -
                DarkMapViewport.latToNormY(box.maxLat))
            .abs();
        final double maxSpan = math.max(spanX, spanY);
        if (maxSpan > 1e-6) {
          // Margin lega dengan kompensasi perspektif tilt 60° di kartu 4x2 (~170x188 px)
          final double worldPx = 108.0 / maxSpan;
          final double fitted = math.log(worldPx / 256.0) / math.ln2;
          return fitted.clamp(11.5, 16.5);
        }
      }
    }
    return 16.2;
  }

  void _syncTelemetryToHeading() {
    _headingCtrl.updateTelemetry(
      speedKmh: widget.isGpsRunning ? widget.speedKmh : 0.0,
      gpsHeadingDeg: widget.gpsHeadingDeg,
      fallbackBearingDeg: _resolveFallbackBearing(),
    );
  }

  void _onHeadingChanged() {
    if (!mounted) return;
    setState(() {});
    if (_isFollowing && _styleLoaded && _mapController != null) {
      if (_lastCameraBearing < -100.0 ||
          _headingCtrl.shouldUpdateCamera(_lastCameraBearing)) {
        _updateLiveCamera();
      }
    }
  }

  void _updateLiveCamera({bool force = false}) {
    final MapLibreMapController? ctrl = _mapController;
    if (ctrl == null || !_styleLoaded || !_isFollowing) return;

    final LatLng target = _resolveTargetLatLng();
    final double zoom = _resolveTargetZoom();
    final double bearing = _headingCtrl.smoothBearing;
    final bool targetMoved = _lastCameraTarget == null ||
        (_lastCameraTarget!.latitude - target.latitude).abs() > 1e-6 ||
        (_lastCameraTarget!.longitude - target.longitude).abs() > 1e-6;
    final bool angleMoved = _lastCameraBearing < -100.0 ||
        _headingCtrl.shouldUpdateCamera(_lastCameraBearing);

    if (!force && !targetMoved && !angleMoved) return;

    _lastCameraTarget = target;
    _lastCameraBearing = bearing;
    _programmaticMove = true;
    unawaited(
      ctrl
          .moveCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: target,
                zoom: zoom,
                tilt: _navTilt,
                bearing: bearing,
              ),
            ),
          )
          .whenComplete(() {
        _programmaticMove = false;
      }),
    );
  }

  Future<void> _pushRouteGeoJson() async {
    final MapLibreMapController? ctrl = _mapController;
    if (ctrl == null || !_styleLoaded) return;

    // Gunakan 100% titik GPS asli untuk rute aktif / trip terakhir (tanpa potong tikungan!)
    final List<MapRouteEntry> entries = widget.routePoints.length >= 2
        ? <MapRouteEntry>[
            MapRouteEntry(
              id: 'active_3d_nav',
              points: widget.routePoints,
              selected: true,
            ),
          ]
        : const <MapRouteEntry>[];

    final Map<String, dynamic> routeFc =
        RouteGeometrySimplifier.buildGeoJsonFeatureCollection(
      entries,
      simplifyMultiRoute: false,
    );
    final Map<String, dynamic> endpointsFc =
        RouteGeometrySimplifier.buildGeoJsonEndpointsCollection(
      entries,
      includeStart: !widget.isGpsRunning,
      includeEnd: true,
      multiRouteNodes: false,
    );

    try {
      await ctrl.setGeoJsonSource(GtaMapStyles.routeSourceId, routeFc);
      await ctrl.setGeoJsonSource(GtaMapStyles.endpointsSourceId, endpointsFc);
    } catch (_) {
      // Aman saat style masih dalam transisi
    }
  }

  void _onStyleLoaded() {
    if (!mounted) return;
    _styleLoaded = true;
    unawaited(_pushRouteGeoJson());
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      _updateLiveCamera(force: true);
    });
  }

  void _handleRecenterFollow() {
    setState(() {
      _isFollowing = true;
    });
    _updateLiveCamera(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final hasPosition = widget.routePoints.isNotEmpty ||
        (widget.liveLon != null && widget.liveLat != null &&
         widget.liveLon!.isFinite && widget.liveLat!.isFinite);
    if (!hasPosition) {
      return Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFF181C26),
          borderRadius: AppRadius.tileBorder,
        ),
        alignment: Alignment.center,
        child: Text(widget.isGpsRunning ? 'Menunggu lokasi GPS' : 'Belum ada rute GPS'),
      );
    }
    final double smoothBearing = _headingCtrl.smoothBearing;
    final LatLng initialTarget = _resolveTargetLatLng();
    final bool useNative = shouldUseNativeMapLibre();

    return RepaintBoundary(
      child: Container(
        height: widget.height,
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
            if (useNative)
              Listener(
                onPointerDown: (PointerDownEvent event) {
                  _pointerDownPos = event.position;
                },
                onPointerMove: (PointerMoveEvent event) {
                  final Offset? start = _pointerDownPos;
                  if (start != null && _isFollowing && !_programmaticMove) {
                    final Offset delta = event.position - start;
                    if (delta.dx.abs() > 26.0 || delta.distance > 42.0) {
                      setState(() => _isFollowing = false);
                    }
                  }
                },
                onPointerUp: (_) => _pointerDownPos = null,
                onPointerCancel: (_) => _pointerDownPos = null,
                child: MapLibreMap(
                  styleString: GtaMapStyles.night,
                  initialCameraPosition: CameraPosition(
                    target: initialTarget,
                    zoom: _resolveTargetZoom(),
                    tilt: _navTilt,
                    bearing: smoothBearing,
                  ),
                  compassEnabled: false,
                  tiltGesturesEnabled: false,
                  scrollGesturesEnabled: true,
                  rotateGesturesEnabled: true,
                  zoomGesturesEnabled: true,
                  dragEnabled: false,
                  trackCameraPosition: true,
                  annotationOrder: const <AnnotationType>[],
                  gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                    Factory<ScaleGestureRecognizer>(ScaleGestureRecognizer.new),
                    Factory<HorizontalDragGestureRecognizer>(
                      HorizontalDragGestureRecognizer.new,
                    ),
                  },
                  onMapCreated: (MapLibreMapController controller) {
                    _mapController = controller;
                  },
                  onStyleLoadedCallback: _onStyleLoaded,
                  onMapClick: (_, __) => widget.onTap?.call(),
                ),
              )
            else
              GestureDetector(
                onTap: widget.onTap,
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) {
                  if (_isFollowing) {
                    setState(() => _isFollowing = false);
                  }
                },
                child: CustomPaint(
                  painter: _GtaFallback3DNavPainter(
                    routePoints: widget.routePoints,
                    bearingDeg: smoothBearing,
                  ),
                ),
              ),

            // Overlay Marker Posisi Motor (Bawah-Tengah): Lingkaran hitam (#111318) berisi panah putih (▲) lurus ke atas
            const Align(
              alignment: Alignment(0.0, 0.50),
              child: IgnorePointer(
                key: ValueKey<String>('navigation_arrow'),
                child: _MotorcycleUpArrowOverlay(),
              ),
            ),

            // Pojok Kiri Atas: Teks jarak trip aktif / terakhir dengan shadow hitam tipis
            if (widget.distanceBadgeText.isNotEmpty)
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
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x88000000),
                        blurRadius: 4.0,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Text(
                    widget.distanceBadgeText,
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

            // Pojok Kanan Atas: Lingkaran hitam kecil huruf N putih yang berputar berlawanan bearing
            Positioned(
              top: 8.0,
              right: 8.0,
              child: GestureDetector(
                onTap: _handleRecenterFollow,
                child: RotatingNorthCompassBadge(
                  bearingDeg: smoothBearing,
                ),
              ),
            ),

            // Tombol Re-Center / Follow Mode (muncul saat user menggeser peta secara manual)
            if (!_isFollowing)
              Positioned(
                bottom: 8.0,
                left: 8.0,
                child: Material(
                  color: const Color(0xE6111318),
                  borderRadius: AppRadius.pillBorder,
                  child: InkWell(
                    onTap: _handleRecenterFollow,
                    borderRadius: AppRadius.pillBorder,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: const Color(0xB3FF4DB2),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.my_location_rounded,
                            size: 12.5,
                            color: Color(0xFFFF66B8),
                          ),
                          const SizedBox(width: 4.0),
                          Text(
                            'Ikuti',
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.text,
                              fontWeight: FontWeight.w700,
                              fontSize: 10.0,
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
    );
  }
}

/// Peta MapLibre GL untuk Layar Riwayat ("Semua Rute Perjalanan" & Single Trip Focus) & Layar Penuh:
/// - Mendukung toggle Night (gta_night.json) | Day (gta_day.json) | Offline (RouteCanvas vektor murni).
/// - Setiap trip dipisah menjadi Feature LineString tersendiri di dalam GeoJSON FeatureCollection.
/// - Memanggil animateCamera(CameraUpdate.newLatLngBounds(..., left: 48, top: 88, right: 48, bottom: 88))
///   di dalam onStyleLoadedCallback (+ delay 150ms agar widget ter-layout) sehingga seluruh 79 rute
///   tampil utuh di tengah layar tanpa terpotong Z15!
class GtaMapLibreHistoryMap extends StatefulWidget {
  const GtaMapLibreHistoryMap({
    super.key,
    required this.points,
    this.multiRoutes,
    this.selectedRouteId,
    this.onShowAllRoutes,
    this.height = 214.0,
    this.distanceBadgeText,
    this.fallbackCenterLon,
    this.fallbackCenterLat,
    this.onExpandFullMap,
    this.borderRadius,
    this.emptyTitle = 'Rute tidak tersedia',
    this.emptySubtitle = 'Koordinat GPS belum tersedia untuk perjalanan ini.',
    this.initialDarkMode = DarkMapMode.minimalistDark,
  });

  final List<List<double>> points;
  final List<MapRouteEntry>? multiRoutes;
  final String? selectedRouteId;
  final VoidCallback? onShowAllRoutes;
  final double height;
  final String? distanceBadgeText;
  final double? fallbackCenterLon;
  final double? fallbackCenterLat;
  final VoidCallback? onExpandFullMap;
  final BorderRadius? borderRadius;
  final String emptyTitle;
  final String emptySubtitle;
  final DarkMapMode initialDarkMode;

  @override
  State<GtaMapLibreHistoryMap> createState() => _GtaMapLibreHistoryMapState();
}

class _GtaMapLibreHistoryMapState extends State<GtaMapLibreHistoryMap> {
  late DarkMapMode _mapMode;
  MapLibreMapController? _controller;
  bool _styleLoaded = false;
  double _cameraBearingDeg = 0.0;
  bool _showTripMarkers = true;

  @override
  void initState() {
    super.initState();
    _mapMode = widget.initialDarkMode;
  }

  @override
  void didUpdateWidget(covariant GtaMapLibreHistoryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool routesChanged = oldWidget.points != widget.points ||
        oldWidget.multiRoutes != widget.multiRoutes ||
        oldWidget.selectedRouteId != widget.selectedRouteId;
    if (routesChanged && _styleLoaded) {
      unawaited(_syncGeoJsonAndFitBounds(animate: true));
    }
  }

  List<MapRouteEntry> _resolvedEntries() {
    if (widget.multiRoutes != null && widget.multiRoutes!.isNotEmpty) {
      return widget.multiRoutes!
          .where((MapRouteEntry e) => e.points.isNotEmpty)
          .toList(growable: false);
    }
    if (widget.points.isNotEmpty) {
      return <MapRouteEntry>[
        MapRouteEntry(
          id: widget.selectedRouteId ?? 'single_trip',
          points: widget.points,
          selected: true,
        ),
      ];
    }
    return const <MapRouteEntry>[];
  }

  String _activeStyleAsset() {
    return _mapMode == DarkMapMode.dayWarm
        ? GtaMapStyles.day
        : GtaMapStyles.night;
  }

  LatLngBounds? _computeTargetBounds(List<MapRouteEntry> entries) {
    Iterable<List<List<double>>> targetRoutes =
        entries.map((MapRouteEntry e) => e.points);
    if (widget.selectedRouteId != null) {
      for (final MapRouteEntry entry in entries) {
        if (entry.id == widget.selectedRouteId && entry.points.isNotEmpty) {
          targetRoutes = <List<List<double>>>[entry.points];
          break;
        }
      }
    }
    final ({double minLat, double maxLat, double minLon, double maxLon})? box =
        RouteGeometrySimplifier.computeGeographicBounds(targetRoutes);
    if (box == null) return null;
    return LatLngBounds(
      southwest: LatLng(box.minLat, box.minLon),
      northeast: LatLng(box.maxLat, box.maxLon),
    );
  }

  LatLng _initialCenter(List<MapRouteEntry> entries) {
    final LatLngBounds? b = _computeTargetBounds(entries);
    if (b != null) {
      return LatLng(
        (b.southwest.latitude + b.northeast.latitude) / 2.0,
        (b.southwest.longitude + b.northeast.longitude) / 2.0,
      );
    }
    if (widget.fallbackCenterLat != null && widget.fallbackCenterLon != null) {
      return LatLng(widget.fallbackCenterLat!, widget.fallbackCenterLon!);
    }
    return const LatLng(-6.175392, 106.827153);
  }

  double _initialZoom(List<MapRouteEntry> entries) {
    final DarkMapViewport vp = DarkMapViewport.fitMultiRoutes(
      routes: entries.map((MapRouteEntry e) => e.points),
      canvasSize: Size(360.0, widget.height.clamp(180.0, 900.0)),
      padding: widget.height >= 420.0 ? 64.0 : 40.0,
      paddingFraction: 0.18,
      fallbackLon: widget.fallbackCenterLon,
      fallbackLat: widget.fallbackCenterLat,
    );
    return vp.zoom.clamp(4.0, 16.5);
  }

  Future<void> _syncGeoJsonAndFitBounds({bool animate = true}) async {
    final MapLibreMapController? ctrl = _controller;
    if (ctrl == null || !_styleLoaded) return;

    final List<MapRouteEntry> entries = _resolvedEntries();
    final bool isMultiAll =
        entries.length > 1 && widget.selectedRouteId == null;

    // - Single trip: gunakan 100% titik GPS asli (tanpa simplifikasi!)
    // - Semua 79 rute sekaligus: Douglas-Peucker ultra-halus tolerance = 0.000015 (~1.5 meter)
    final Map<String, dynamic> routeFc =
        RouteGeometrySimplifier.buildGeoJsonFeatureCollection(
      entries,
      simplifyMultiRoute: isMultiAll,
      multiRouteTolerance: 0.000015,
    );
    final Map<String, dynamic> endpointsFc = _showTripMarkers
        ? RouteGeometrySimplifier.buildGeoJsonEndpointsCollection(
            entries,
            includeStart: true,
            includeEnd: true,
            multiRouteNodes: isMultiAll,
          )
        : <String, dynamic>{
            'type': 'FeatureCollection',
            'features': const <Map<String, dynamic>>[],
          };

    try {
      await ctrl.setGeoJsonSource(GtaMapStyles.routeSourceId, routeFc);
      await ctrl.setGeoJsonSource(GtaMapStyles.endpointsSourceId, endpointsFc);
    } catch (_) {
      return;
    }

    final LatLngBounds? bounds = _computeTargetBounds(entries);
    if (bounds != null) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted || _controller != ctrl) return;
      final bool isFullScreen = widget.height >= 420.0;
      final double padH = isFullScreen ? 48.0 : 36.0;
      final double padTop = isFullScreen ? 88.0 : 48.0;
      final double padBottom = isFullScreen ? 88.0 : 40.0;
      try {
        final CameraUpdate update = CameraUpdate.newLatLngBounds(
          bounds,
          left: padH,
          top: padTop,
          right: padH,
          bottom: padBottom,
        );
        if (animate) {
          await ctrl.animateCamera(update);
        } else {
          await ctrl.moveCamera(update);
        }
      } catch (_) {
        // Fallback aman jika kamera dibatalkan
      }
    }
  }

  void _onStyleLoaded() {
    if (!mounted) return;
    _styleLoaded = true;
    unawaited(_syncGeoJsonAndFitBounds(animate: true));
  }

  void _setMapMode(DarkMapMode mode) {
    if (_mapMode == mode) return;
    setState(() {
      _mapMode = mode;
      if (mode != DarkMapMode.offlineTachGrid) {
        _styleLoaded = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool useNative = shouldUseNativeMapLibre();
    final List<MapRouteEntry> entries = _resolvedEntries();
    final BorderRadius resolvedRadius =
        widget.borderRadius ?? AppRadius.panelBorder;

    if (!useNative || _mapMode == DarkMapMode.offlineTachGrid) {
      return RouteCanvas(
        points: widget.points,
        multiRoutes: widget.multiRoutes,
        selectedRouteId: widget.selectedRouteId,
        onShowAllRoutes: widget.onShowAllRoutes,
        height: widget.height,
        interactive: true,
        fitPaddingPx: 48.0,
        fitPaddingFraction: 0.20,
        cameraTiltDeg: 0.0,
        initialDarkMode: _mapMode,
        emptyTitle: widget.emptyTitle,
        emptySubtitle: widget.emptySubtitle,
        distanceBadgeText: widget.distanceBadgeText,
        fallbackCenterLon: widget.fallbackCenterLon,
        fallbackCenterLat: widget.fallbackCenterLat,
        onExpandFullMap: widget.onExpandFullMap,
        borderRadius: resolvedRadius,
      );
    }

    if (entries.isEmpty) {
      return ClipRRect(
        borderRadius: resolvedRadius,
        child: Container(
          height: widget.height,
          color: Map2DColors.navyBackground,
          child: Center(
            child: OdoEmptyState(
              stateKey: 'offline_map',
              compact: true,
              overrideTitle: widget.emptyTitle,
              overrideBody: widget.emptySubtitle,
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: resolvedRadius,
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: _mapMode == DarkMapMode.dayWarm
              ? Map2DColors.dayBackground
              : Map2DColors.navyBackground,
          borderRadius: resolvedRadius,
          border: Border.all(
            color: AppColors.alpha(AppColors.text, 0.14),
            width: 1.0,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            MapLibreMap(
              styleString: _activeStyleAsset(),
              initialCameraPosition: CameraPosition(
                target: _initialCenter(entries),
                zoom: _initialZoom(entries),
                tilt: 0.0,
                bearing: 0.0,
              ),
              compassEnabled: false,
              dragEnabled: false,
              trackCameraPosition: true,
              tiltGesturesEnabled: true,
              rotateGesturesEnabled: true,
              zoomGesturesEnabled: true,
              scrollGesturesEnabled: true,
              annotationOrder: const <AnnotationType>[],
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
              },
              onMapCreated: (MapLibreMapController controller) {
                _controller = controller;
              },
              onStyleLoadedCallback: _onStyleLoaded,
              onCameraIdle: () {
                final double? b = _controller?.cameraPosition?.bearing;
                if (b != null && b.isFinite && mounted) {
                  setState(() => _cameraBearingDeg = b);
                }
              },
            ),

            // Header Overlay Rapi: Kiri = Semua Rute, Kanan = Night | Day | Offline
            Positioned(
              top: 8.0,
              left: 8.0,
              right: 8.0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Flexible(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          widget.onShowAllRoutes?.call();
                          unawaited(_syncGeoJsonAndFitBounds(animate: true));
                        },
                        borderRadius: AppRadius.pillBorder,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.5,
                            vertical: 4.5,
                          ),
                          decoration: BoxDecoration(
                            color: widget.selectedRouteId != null
                                ? AppColors.primary
                                : const Color(0xE0111318),
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(
                              color: widget.selectedRouteId != null
                                  ? AppColors.active
                                  : AppColors.subtleBorder,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              OdoSvgIcon(
                                AssetRegistry.mapLayers,
                                size: 12.0,
                                color: widget.selectedRouteId != null
                                    ? AppColors.text
                                    : AppColors.active,
                              ),
                              const SizedBox(width: 4.0),
                              Flexible(
                                child: Text(
                                  'Semua Rute',
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.text,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 10.2,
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
                  const SizedBox(width: 8.0),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xE0111318),
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(color: AppColors.subtleBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _HistoryStylePill(
                          label: 'Night',
                          selected: _mapMode == DarkMapMode.minimalistDark,
                          onTap: () => _setMapMode(DarkMapMode.minimalistDark),
                        ),
                        _HistoryStylePill(
                          label: 'Day',
                          selected: _mapMode == DarkMapMode.dayWarm,
                          onTap: () => _setMapMode(DarkMapMode.dayWarm),
                        ),
                        _HistoryStylePill(
                          label: 'Offline',
                          selected: _mapMode == DarkMapMode.offlineTachGrid,
                          onTap: () => _setMapMode(DarkMapMode.offlineTachGrid),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Kanan Bawah: Kompas N + Zoom + / - / Fit Bounds / Expand
            Positioned(
              bottom: 8.0,
              right: 8.0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(right: 4.0, bottom: 4.0),
                    child: GestureDetector(
                      onTap: () => unawaited(
                        _controller?.animateCamera(CameraUpdate.bearingTo(0.0)),
                      ),
                      child: RotatingNorthCompassBadge(
                        bearingDeg: _cameraBearingDeg,
                      ),
                    ),
                  ),
                  _HistoryMapActionBtn(
                    iconAsset: AssetRegistry.mapZoomIn,
                    tooltip: 'Perbesar peta',
                    onTap: () => unawaited(
                      _controller?.animateCamera(CameraUpdate.zoomIn()),
                    ),
                  ),
                  _HistoryMapActionBtn(
                    iconAsset: AssetRegistry.mapZoomOut,
                    tooltip: 'Perkecil peta',
                    onTap: () => unawaited(
                      _controller?.animateCamera(CameraUpdate.zoomOut()),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _HistoryMapActionBtn(
                        iconAsset: AssetRegistry.mapFlag,
                        tooltip: 'Titik Perjalanan',
                        active: _showTripMarkers,
                        onTap: () {
                          setState(() => _showTripMarkers = !_showTripMarkers);
                          unawaited(_syncGeoJsonAndFitBounds(animate: false));
                        },
                      ),
                      if (widget.onExpandFullMap != null)
                        _HistoryMapActionBtn(
                          iconAsset: AssetRegistry.mapCanvas,
                          tooltip: 'Buka peta layar penuh',
                          onTap: widget.onExpandFullMap!,
                        ),
                      _HistoryMapActionBtn(
                        iconAsset: AssetRegistry.mapCompass,
                        tooltip: 'Fit Semua Rute',
                        onTap: () =>
                            unawaited(_syncGeoJsonAndFitBounds(animate: true)),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Kiri Bawah: Badge Jarak + Atribusi OpenFreeMap
            Positioned(
              left: 10.0,
              bottom: 8.0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7.0,
                      vertical: 3.0,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xD9111318),
                      borderRadius: BorderRadius.circular(6.0),
                      border: Border.all(color: AppColors.subtleBorder),
                    ),
                    child: Text(
                      '© OpenStreetMap • OpenFreeMap',
                      style: AppTypography.labelSmall.copyWith(
                        fontSize: 9.0,
                        color: AppColors.secondary,
                      ),
                    ),
                  ),
                  if (widget.distanceBadgeText != null) ...<Widget>[
                    const SizedBox(width: 6.0),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7.5,
                        vertical: 3.0,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xE0111318),
                        borderRadius: BorderRadius.circular(6.0),
                        border: Border.all(
                          color: const Color(0x8CFF4DB2),
                        ),
                      ),
                      child: Text(
                        widget.distanceBadgeText!,
                        style: AppTypography.numericSmall.copyWith(
                          fontSize: 10.0,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lingkaran kecil hitam (#111318) dengan huruf N putih yang berputar berlawanan bearing kamera
/// (Transform.rotate(angle: -bearingDeg * pi / 180)) agar N selalu menunjuk ke Utara sejati.
class RotatingNorthCompassBadge extends StatelessWidget {
  const RotatingNorthCompassBadge({
    super.key,
    required this.bearingDeg,
    this.size = 24.0,
  });

  final double bearingDeg;
  final double size;

  @override
  Widget build(BuildContext context) {
    final double radians = -bearingDeg * math.pi / 180.0;
    return Transform.rotate(
      angle: radians,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF111318),
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0x5CF1F5F4),
            width: 1.1,
          ),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 4.0,
              offset: Offset(0, 1),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: const Text(
          'N',
          style: TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

/// Marker Posisi Motor (Bawah-Tengah): Lingkaran hitam (#111318) berisi panah putih (▲) menghadap lurus ke atas
class _MotorcycleUpArrowOverlay extends StatelessWidget {
  const _MotorcycleUpArrowOverlay();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(24.0, 24.0),
      painter: _UpArrowBadgePainter(),
    );
  }
}

class _UpArrowBadgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2.0, size.height / 2.0);
    const double r = 10.5;
    canvas.drawCircle(
      c.translate(0.0, 1.5),
      r + 1.4,
      Paint()..color = const Color(0x73000000),
    );
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF111318));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = const Color(0xE6F1F5F4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    const double s = r * 0.56;
    final Path arrow = Path()
      ..moveTo(c.dx, c.dy - s * 1.08)
      ..lineTo(c.dx + s * 0.86, c.dy + s * 0.86)
      ..lineTo(c.dx, c.dy + s * 0.34)
      ..lineTo(c.dx - s * 0.86, c.dy + s * 0.86)
      ..close();
    canvas.drawPath(arrow, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _HistoryStylePill extends StatelessWidget {
  const _HistoryStylePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.5),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
        ),
        child: Text(
          label,
          style: AppTypography.labelSmall.copyWith(
            color: selected ? AppColors.text : AppColors.secondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 10.0,
          ),
        ),
      ),
    );
  }
}

class _HistoryMapActionBtn extends StatelessWidget {
  const _HistoryMapActionBtn({
    required this.iconAsset,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final String iconAsset;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(2.0),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: active ? AppColors.primary : const Color(0xD9111318),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8.0),
            side: BorderSide(
              color: active ? AppColors.active : AppColors.subtleBorder,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8.0),
            child: SizedBox(
              width: 30.0,
              height: 30.0,
              child: Center(
                child: OdoSvgIcon(
                  iconAsset,
                  size: 14.5,
                  color: AppColors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fallback Canvas 3D GTA VI ringan saat berjalan di lingkungan unit/widget test (non-Android/iOS)
class _GtaFallback3DNavPainter extends CustomPainter {
  const _GtaFallback3DNavPainter({
    required this.routePoints,
    required this.bearingDeg,
  });

  final List<List<double>> routePoints;
  final double bearingDeg;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF181C26),
    );

    final double w = size.width;
    final double h = size.height;

    // Badan jalan 3D perspektif
    final Path road = Path()
      ..moveTo(w * 0.24, h * 1.05)
      ..lineTo(w * 0.42, h * 0.08)
      ..lineTo(w * 0.58, h * 0.08)
      ..lineTo(w * 0.76, h * 1.05)
      ..close();
    canvas.drawPath(road, Paint()..color = const Color(0xFF2E3446));
    canvas.drawPath(
      road,
      Paint()
        ..color = const Color(0xFF3E465C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Blok gedung 3D (#222736 opacity 0.85)
    final Paint bldgPaint = Paint()..color = const Color(0xD9222736);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.04, h * 0.42, w * 0.20, h * 0.34),
        const Radius.circular(4.0),
      ),
      bldgPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.76, h * 0.34, w * 0.20, h * 0.38),
        const Radius.circular(4.0),
      ),
      bldgPaint,
    );

    // Garis rute neon pink (layer glow #FF2A9D 0.35 + layer inti #FF66B8)
    final Path routePath = Path()
      ..moveTo(w * 0.50, h * 0.78)
      ..quadraticBezierTo(w * 0.54, h * 0.46, w * 0.50, h * 0.16);
    canvas.drawPath(
      routePath,
      Paint()
        ..color = const Color(0x59FF2A9D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      routePath,
      Paint()
        ..color = const Color(0xFFFF66B8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );

    // Titik tujuan pink (#FF4DB2 + border #111318)
    final Offset dest = Offset(w * 0.50, h * 0.16);
    canvas.drawCircle(dest, 8.5, Paint()..color = const Color(0x59FF2A9D));
    canvas.drawCircle(dest, 5.8, Paint()..color = const Color(0xFF111318));
    canvas.drawCircle(dest, 4.4, Paint()..color = const Color(0xFFFF4DB2));
  }

  @override
  bool shouldRepaint(covariant _GtaFallback3DNavPainter oldDelegate) {
    return oldDelegate.bearingDeg != bearingDeg ||
        oldDelegate.routePoints.length != routePoints.length;
  }
}
