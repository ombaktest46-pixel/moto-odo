import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../core/mvt_vector_tile.dart';
import '../theme/app_theme.dart';
import 'odo_empty_state.dart';
import 'odo_svg_icon.dart';

/// Backward-compatible enum alias
enum RouteLayerMode {
  tachGrid,
  minimal,
  highContrast,
}

/// Widget Peta Vector HD Gaya GTA VI MOTO ODO (Zero API Key • OpenFreeMap Vector Tiles)
/// - Mode GTA Night (#1A1E29) & Mode GTA Day (#A9A9A4) tanpa teks/label yang menabrak rute
/// - Perspektif 2.5D/3D (cameraTiltDeg 35°–42°) dengan ekstrusi blok gedung 3D halus
/// - Garis Rute Neon Pink Menyala (#FF1E90 outer glow 0.35 + #FF52B4 core)
/// - Anti Marker Menumpuk pada mode Semua Rute (titik rute #FF85C8 bersinar lembut + 1 panah & 1 titik pink)
class RouteCanvas extends StatefulWidget {
  const RouteCanvas({
    super.key,
    required this.points,
    this.multiRoutes,
    this.selectedRouteId,
    this.onShowAllRoutes,
    this.height = AppLayout.mapCardHeight,
    this.interactive = false,
    this.showPreviewWhenEmpty = false,
    this.emptyTitle = 'Rute tidak tersedia',
    this.emptySubtitle = 'Koordinat GPS belum tersedia untuk perjalanan ini.',
    this.distanceBadgeText,
    this.distanceBadgeTopLeft = false,
    this.statusBadgeText,
    this.fitPaddingPx,
    this.fitPaddingFraction,
    this.zoomOffset = 0.0,
    this.focusLatestOnCloseUp = false,
    this.cameraTiltDeg = 38.0,
    this.initialLayer = RouteLayerMode.tachGrid,
    this.initialDarkMode = DarkMapMode.minimalistDark,
    this.followLatestPoint = false,
    this.headingDeg,
    this.activeProgressFraction,
    this.fallbackCenterLon,
    this.fallbackCenterLat,
    this.onTap,
    this.onExpandFullMap,
    this.onOpenAttribution,
    this.borderRadius,
  });

  final List<List<double>> points;
  final List<MapRouteEntry>? multiRoutes;
  final String? selectedRouteId;
  final VoidCallback? onShowAllRoutes;
  final double height;
  final bool interactive;
  final bool showPreviewWhenEmpty;
  final String emptyTitle;
  final String emptySubtitle;
  final String? distanceBadgeText;

  /// Bila true, badge jarak ditempatkan di pojok kiri atas (seperti pada referensi GTA VI & Widget 4x2)
  final bool distanceBadgeTopLeft;
  final String? statusBadgeText;

  /// Padding eksplisit dalam piksel untuk fit-bounds (mis. 36.0 di Semua Rute, 40.0 di Single Trip, 16.0 di Dashboard Atas)
  final double? fitPaddingPx;

  /// Proporsi padding fit-bounds (mis. 0.20 = 20% margin lega di sekeliling seluruh rute)
  final double? fitPaddingFraction;

  /// Offset zoom tambahan (mis. +1.65 untuk close-up zoom ala minimap GTA VI di Widget 4x2)
  final double zoomOffset;

  /// Bila true dan [zoomOffset] > 0.4, kamera close-up berfokus ke rute terbaru / area terpadat
  final bool focusLatestOnCloseUp;

  /// Sudut kemiringan perspektif kamera GTA VI (35.0 .. 45.0 derajat)
  final double cameraTiltDeg;

  final RouteLayerMode initialLayer;
  final DarkMapMode initialDarkMode;
  final bool followLatestPoint;
  final double? headingDeg;
  final double? activeProgressFraction;
  final double? fallbackCenterLon;
  final double? fallbackCenterLat;
  final VoidCallback? onTap;
  final VoidCallback? onExpandFullMap;
  final VoidCallback? onOpenAttribution;
  final BorderRadius? borderRadius;

  @override
  State<RouteCanvas> createState() => _RouteCanvasState();
}

class _RouteCanvasState extends State<RouteCanvas>
    with SingleTickerProviderStateMixin {
  late DarkMapMode _mapMode;
  DarkMapViewport? _viewport;
  DarkMapViewport? _animFromViewport;
  DarkMapViewport? _animToViewport;
  late final AnimationController _cameraAnimCtrl;
  Size? _lastLayoutSize;
  double _gestureStartZoom = 14.5;
  Offset? _lastFocalPoint;
  bool _userPannedAway = false;
  bool _showTripMarkers = true;
  List<double> _speedProfile = const <double>[];

  @override
  void initState() {
    super.initState();
    _mapMode = _resolveInitialMode();
    _speedProfile = RouteGeometrySimplifier.computeNormalizedSpeedProfile(
      widget.points,
    );
    _cameraAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..addListener(() {
        if (_animFromViewport != null && _animToViewport != null) {
          final double t = Curves.easeOutCubic.transform(_cameraAnimCtrl.value);
          setState(() {
            _viewport = DarkMapViewport.lerp(
              _animFromViewport!,
              _animToViewport!,
              t,
            );
          });
        }
      });
  }

  @override
  void dispose() {
    _cameraAnimCtrl.dispose();
    super.dispose();
  }

  DarkMapMode _resolveInitialMode() {
    if (widget.initialDarkMode != DarkMapMode.minimalistDark) {
      return widget.initialDarkMode;
    }
    switch (widget.initialLayer) {
      case RouteLayerMode.tachGrid:
        return DarkMapMode.minimalistDark;
      case RouteLayerMode.minimal:
        return DarkMapMode.offlineTachGrid;
      case RouteLayerMode.highContrast:
        return DarkMapMode.amoledPitchBlack;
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
          id: 'single_route',
          points: widget.points,
          selected: true,
        ),
      ];
    }
    return const <MapRouteEntry>[];
  }

  Iterable<List<List<double>>> _targetRoutesForCamera(
    List<MapRouteEntry> entries,
  ) {
    if (widget.selectedRouteId != null) {
      for (final MapRouteEntry entry in entries) {
        if (entry.id == widget.selectedRouteId && entry.points.isNotEmpty) {
          return <List<List<double>>>[entry.points];
        }
      }
    }
    return entries.map((MapRouteEntry e) => e.points);
  }

  double _resolvedPaddingPx() {
    if (widget.fitPaddingPx != null) return widget.fitPaddingPx!;
    if (widget.interactive) {
      return widget.selectedRouteId != null ? 40.0 : 36.0;
    }
    return 16.0;
  }

  DarkMapViewport _computeFittedViewport(
    List<MapRouteEntry> entries,
    Size canvasSize,
  ) {
    final bool isSingleSelected = widget.selectedRouteId != null;
    return DarkMapViewport.fitMultiRoutes(
      routes: _targetRoutesForCamera(entries),
      canvasSize: canvasSize,
      padding: _resolvedPaddingPx(),
      paddingFraction: widget.fitPaddingFraction ??
          (widget.interactive ? (isSingleSelected ? 0.18 : 0.20) : null),
      fallbackLon: widget.fallbackCenterLon,
      fallbackLat: widget.fallbackCenterLat,
      defaultSinglePointZoom: widget.followLatestPoint ? 16.0 : 14.8,
      tiltDeg: widget.cameraTiltDeg,
      zoomOffset: isSingleSelected ? 0.0 : widget.zoomOffset,
      focusLatestOnCloseUp:
          !isSingleSelected && widget.focusLatestOnCloseUp,
    );
  }

  void _animateCameraTo(DarkMapViewport target) {
    final bool disableAnim =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (_viewport == null || disableAnim) {
      setState(() => _viewport = target);
      return;
    }
    _animFromViewport = _viewport;
    _animToViewport = target;
    _cameraAnimCtrl.forward(from: 0.0);
  }

  @override
  void didUpdateWidget(covariant RouteCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool routesChanged = oldWidget.points != widget.points ||
        oldWidget.multiRoutes != widget.multiRoutes ||
        oldWidget.selectedRouteId != widget.selectedRouteId ||
        oldWidget.zoomOffset != widget.zoomOffset;

    if (oldWidget.points != widget.points) {
      _speedProfile = RouteGeometrySimplifier.computeNormalizedSpeedProfile(
        widget.points,
      );
    }

    if (routesChanged) {
      if (widget.followLatestPoint &&
          !_userPannedAway &&
          widget.points.isNotEmpty &&
          widget.points.last.length >= 2) {
        final List<double> latest = widget.points.last;
        _viewport = (_viewport ??
                DarkMapViewport(
                  centerLon: latest[0],
                  centerLat: latest[1],
                  zoom: 16.0,
                  tiltDeg: widget.cameraTiltDeg,
                ))
            .copyWith(
          centerLon: latest[0],
          centerLat: latest[1],
        );
      } else if (_lastLayoutSize != null) {
        final List<MapRouteEntry> entries = _resolvedEntries();
        _userPannedAway = false;
        final DarkMapViewport nextTarget = _computeFittedViewport(
          entries,
          _lastLayoutSize!,
        );
        if (oldWidget.selectedRouteId != widget.selectedRouteId &&
            widget.interactive) {
          _animateCameraTo(nextTarget);
        } else {
          _viewport = nextTarget;
        }
      }
    }
  }

  void _cycleMapMode() {
    setState(() {
      final List<DarkMapMode> modes = DarkMapMode.values;
      _mapMode = modes[(_mapMode.index + 1) % modes.length];
    });
  }

  void _setMapMode(DarkMapMode mode) {
    if (_mapMode == mode) return;
    setState(() => _mapMode = mode);
  }

  void _zoomBy(double delta) {
    if (_viewport == null) return;
    _animateCameraTo(_viewport!.copyWith(zoom: _viewport!.zoom + delta));
  }

  void _recenterCamera() {
    if (_lastLayoutSize == null) return;
    _userPannedAway = false;
    if (widget.followLatestPoint &&
        widget.points.isNotEmpty &&
        widget.points.last.length >= 2) {
      _animateCameraTo(
        DarkMapViewport(
          centerLon: widget.points.last[0],
          centerLat: widget.points.last[1],
          zoom: 16.0,
          tiltDeg: widget.cameraTiltDeg,
        ),
      );
    } else {
      final List<MapRouteEntry> entries = _resolvedEntries();
      final DarkMapViewport target = _computeFittedViewport(
        entries,
        _lastLayoutSize!,
      );
      _animateCameraTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final BorderRadius resolvedRadius =
        widget.borderRadius ?? AppRadius.panelBorder;

    return FutureBuilder<RouteOverlayStyle>(
      future: AssetRegistry.loadRouteOverlayStyle(),
      builder: (
        BuildContext context,
        AsyncSnapshot<RouteOverlayStyle> snapshot,
      ) {
        final RouteOverlayStyle overlay = snapshot.data ??
            const RouteOverlayStyle(
              backgroundColor: Map2DColors.navyBackground,
              lineColor: Map2DColors.routeCore,
              lineWidth: 3.0,
            );

        final List<MapRouteEntry> entries = _resolvedEntries();
        final bool hasAnyCoordinates = entries.isNotEmpty;

        Widget content;

        if (!hasAnyCoordinates && !widget.showPreviewWhenEmpty) {
          content = ColoredBox(
            color: Map2DColors.navyBackground,
            child: Center(
              child: OdoEmptyState(
                stateKey: 'offline_map',
                compact: true,
                overrideTitle: widget.emptyTitle,
                overrideBody: widget.emptySubtitle,
              ),
            ),
          );
        } else {
          content = LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Size canvasSize = Size(
                constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0,
                constraints.maxHeight.isFinite
                    ? constraints.maxHeight
                    : widget.height,
              );

              if (_viewport == null || _lastLayoutSize != canvasSize) {
                _lastLayoutSize = canvasSize;
                _viewport ??= _computeFittedViewport(entries, canvasSize);
              }

              final DarkMapViewport activeViewport = _viewport!;

              final Widget mapStack = Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // LAYER 1 (RepaintBoundary): GTA VI Vector Map Base Layer
                  // Saat non-interaktif (mini-map Dashboard), tidak berlangganan stream tile live agar 60 FPS ringan!
                  RepaintBoundary(
                    child: widget.interactive
                        ? ListenableBuilder(
                            listenable: DarkMapTileProvider.instance,
                            builder: (BuildContext context, Widget? _) {
                              return CustomPaint(
                                painter: _GtaVectorBaseMapPainter(
                                  viewport: activeViewport,
                                  mapMode: _mapMode,
                                  tileProvider: DarkMapTileProvider.instance,
                                  staticCanvasOnly: false,
                                ),
                              );
                            },
                          )
                        : CustomPaint(
                            painter: _GtaVectorBaseMapPainter(
                              viewport: activeViewport,
                              mapMode: _mapMode,
                              tileProvider: DarkMapTileProvider.instance,
                              staticCanvasOnly: true,
                            ),
                          ),
                  ),

                  // LAYER 2 (RepaintBoundary): GTA VI Neon Pink GPS Line & Anti-Clutter Markers
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _GtaRouteOverlayPainter(
                        entries: entries,
                        selectedRouteId: widget.selectedRouteId,
                        speedProfile: _speedProfile,
                        viewport: activeViewport,
                        mapMode: _mapMode,
                        overlayStyle: overlay,
                        showTripMarkers: _showTripMarkers,
                        miniMap: !widget.interactive,
                        headingDeg: widget.headingDeg,
                        activeProgressFraction: widget.activeProgressFraction,
                      ),
                    ),
                  ),

                    // Kompas N bulat hitam-putih ala GTA VI di kanan atas untuk Mini-Map non-interaktif
                    if (!widget.interactive)
                      const Positioned(
                        top: 8.0,
                        right: 8.0,
                        child: IgnorePointer(
                          child: _NorthCompassBadge(),
                        ),
                      ),

                    // Empty overlay "Siap Berkendara" bila belum ada rute sama sekali pada Mini-Map
                    if (!hasAnyCoordinates && widget.showPreviewWhenEmpty)
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12.0,
                            vertical: 6.0,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.alpha(
                              Map2DColors.navyBackground,
                              0.88,
                            ),
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(color: AppColors.subtleBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 6.0,
                                height: 6.0,
                                decoration: const BoxDecoration(
                                  color: AppColors.active,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6.0),
                              Text(
                                widget.statusBadgeText ?? 'Siap Berkendara',
                                style: AppTypography.labelSmall.copyWith(
                                  color: AppColors.text,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Badge Jarak di Pojok Kiri Atas pada Mini-Map / Widget 4x2 (sesuai referensi GTA VI "263,0 km" / "4,54 km")
                    if (!widget.interactive &&
                        hasAnyCoordinates &&
                        widget.distanceBadgeText != null &&
                        widget.distanceBadgeTopLeft)
                      Positioned(
                        top: 8.0,
                        left: 8.0,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8.0,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.alpha(
                                Map2DColors.startMarkerFill,
                                0.84,
                              ),
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(color: AppColors.subtleBorder),
                            ),
                            child: Text(
                              widget.distanceBadgeText!,
                              style: AppTypography.numericSmall.copyWith(
                                fontSize: 11.0,
                                fontWeight: FontWeight.w700,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Badge Jarak di Kanan Bawah pada Mini-Map (jika distanceBadgeTopLeft == false)
                    if (!widget.interactive &&
                        hasAnyCoordinates &&
                        widget.distanceBadgeText != null &&
                        !widget.distanceBadgeTopLeft)
                      Positioned(
                        right: 8.0,
                        bottom: 8.0,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8.0,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.alpha(
                                Map2DColors.startMarkerFill,
                                0.86,
                              ),
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(color: AppColors.subtleBorder),
                            ),
                            child: Text(
                              widget.distanceBadgeText!,
                              style: AppTypography.numericSmall.copyWith(
                                fontSize: 11.0,
                                fontWeight: FontWeight.w600,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Status badge kiri bawah pada Mini-Map (mis. "Rute terakhir tersedia")
                    if (!widget.interactive &&
                        hasAnyCoordinates &&
                        widget.statusBadgeText != null)
                      Positioned(
                        left: 8.0,
                        bottom: 8.0,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7.0,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.alpha(
                                Map2DColors.startMarkerFill,
                                0.82,
                              ),
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(color: AppColors.subtleBorder),
                            ),
                            child: Text(
                              widget.statusBadgeText!,
                              style: AppTypography.labelSmall.copyWith(
                                fontSize: 9.2,
                                color: AppColors.secondary,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // KONTROL PETA INTERAKTIF (Header Overlay Rapi & Lega Tanpa Bertabrakan!)
                    if (widget.interactive) ...<Widget>[
                      Positioned(
                        top: 8.0,
                        left: 8.0,
                        right: 8.0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            // Kiri: Pill "Semua Rute" yang ringkas & rapi
                            Flexible(
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () {
                                    widget.onShowAllRoutes?.call();
                                    _recenterCamera();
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
                                          : AppColors.alpha(
                                              Map2DColors.startMarkerFill,
                                              0.88,
                                            ),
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
                                            style: AppTypography.labelSmall
                                                .copyWith(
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

                            // Kanan: Segmented Pill Switcher (Night | Day | Offline) + Cycle Button
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.alpha(
                                      Map2DColors.startMarkerFill,
                                      0.88,
                                    ),
                                    borderRadius: AppRadius.pillBorder,
                                    border: Border.all(
                                      color: AppColors.subtleBorder,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      _ModePillSegment(
                                        iconAsset: AssetRegistry.genMoon,
                                        label: 'Night',
                                        selected: _mapMode ==
                                            DarkMapMode.minimalistDark,
                                        onTap: () => _setMapMode(
                                          DarkMapMode.minimalistDark,
                                        ),
                                      ),
                                      _ModePillSegment(
                                        iconAsset: AssetRegistry.genSun,
                                        label: 'Day',
                                        selected:
                                            _mapMode == DarkMapMode.dayWarm,
                                        onTap: () =>
                                            _setMapMode(DarkMapMode.dayWarm),
                                      ),
                                      _ModePillSegment(
                                        iconAsset: AssetRegistry.trackRoute,
                                        label: 'Offline',
                                        selected: _mapMode ==
                                            DarkMapMode.offlineTachGrid,
                                        onTap: () => _setMapMode(
                                          DarkMapMode.offlineTachGrid,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 2.0),
                                _MapMiniControl(
                                  iconAsset: AssetRegistry.mapLayers,
                                  tooltip: 'Ganti mode peta gelap',
                                  onTap: _cycleMapMode,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Kanan Bawah: Kompas N + Zoom + / - / Fit Bounds + Toggle Titik Perjalanan
                      Positioned(
                        bottom: 6.0,
                        right: 6.0,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            const Padding(
                              padding: EdgeInsets.only(right: 5.0, bottom: 4.0),
                              child: _NorthCompassBadge(),
                            ),
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapZoomIn,
                              tooltip: 'Perbesar peta',
                              onTap: () => _zoomBy(0.75),
                            ),
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapZoomOut,
                              tooltip: 'Perkecil peta',
                              onTap: () => _zoomBy(-0.75),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _MapMiniControl(
                                  iconAsset: AssetRegistry.mapFlag,
                                  tooltip: 'Titik Perjalanan',
                                  active: _showTripMarkers,
                                  onTap: () => setState(
                                    () => _showTripMarkers = !_showTripMarkers,
                                  ),
                                ),
                                if (widget.onExpandFullMap != null)
                                  _MapMiniControl(
                                    iconAsset: AssetRegistry.mapCanvas,
                                    tooltip: 'Buka peta layar penuh',
                                    onTap: widget.onExpandFullMap!,
                                  ),
                                _MapMiniControl(
                                  iconAsset: AssetRegistry.mapCompass,
                                  tooltip: 'Fit Bounds rute',
                                  active: _userPannedAway,
                                  onTap: _recenterCamera,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Kiri Bawah: Atribusi Vector / Mode Badge + Badge Jarak
                      Positioned(
                        left: 10.0,
                        bottom: 8.0,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (_mapMode == DarkMapMode.offlineTachGrid)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7.0,
                                  vertical: 3.0,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.alpha(
                                    Map2DColors.startMarkerFill,
                                    0.86,
                                  ),
                                  borderRadius: BorderRadius.circular(6.0),
                                  border: Border.all(
                                    color: AppColors.subtleBorder,
                                  ),
                                ),
                                child: Text(
                                  'Rute Offline',
                                  style: AppTypography.labelSmall.copyWith(
                                    fontSize: 9.5,
                                    color: AppColors.secondary,
                                  ),
                                ),
                              )
                            else
                              GestureDetector(
                                onTap: widget.onOpenAttribution ??
                                    () {
                                      showDialog<void>(
                                        context: context,
                                        builder: (BuildContext ctx) =>
                                            AlertDialog(
                                          title: const Text(
                                            'Atribusi Peta Vector HD',
                                          ),
                                          content: const Text(
                                            'Peta Vector HD menggunakan OpenFreeMap (https://openfreemap.org) dengan data geografis © OpenStreetMap contributors.',
                                          ),
                                          actions: <Widget>[
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx),
                                              child: const Text('Tutup'),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7.0,
                                    vertical: 3.0,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.alpha(
                                      Map2DColors.startMarkerFill,
                                      0.80,
                                    ),
                                    borderRadius: BorderRadius.circular(6.0),
                                  ),
                                  child: Text(
                                    '© OpenStreetMap • ${_mapMode.label} • Z${activeViewport.displayZoom}',
                                    style: AppTypography.labelSmall.copyWith(
                                      fontSize: 9.5,
                                      color: AppColors.secondary,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.distanceBadgeText != null) ...<Widget>[
                              const SizedBox(width: 6.0),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8.0,
                                  vertical: 3.0,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.alpha(
                                    Map2DColors.startMarkerFill,
                                    0.88,
                                  ),
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: AppColors.subtleBorder,
                                  ),
                                ),
                                child: Text(
                                  widget.distanceBadgeText!,
                                  style: AppTypography.numericSmall.copyWith(
                                    fontSize: 11.0,
                                    color: AppColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );

              if (!widget.interactive) {
                return IgnorePointer(child: mapStack);
              }

              return GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onScaleStart: (ScaleStartDetails details) {
                  _cameraAnimCtrl.stop();
                  _gestureStartZoom = activeViewport.zoom;
                  _lastFocalPoint = details.focalPoint;
                },
                onScaleUpdate: (ScaleUpdateDetails details) {
                  setState(() {
                    _userPannedAway = true;
                    DarkMapViewport next = activeViewport;
                    if (_lastFocalPoint != null) {
                      final Offset delta =
                          details.focalPoint - _lastFocalPoint!;
                      next = next.panByPixels(delta);
                    }
                    _lastFocalPoint = details.focalPoint;
                    if ((details.scale - 1.0).abs() > 0.015) {
                      final double zDelta =
                          math.log(details.scale) / math.ln2;
                      next = next.copyWith(
                        zoom: _gestureStartZoom + zDelta,
                      );
                    }
                    _viewport = next;
                  });
                },
                child: mapStack,
              );
            },
          );
        }

        final Widget clipped = ClipRRect(
          borderRadius: resolvedRadius,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: widget.height,
              minWidth: double.infinity,
            ),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: content,
            ),
          ),
        );

        if (widget.onTap == null) {
          return Container(
            decoration: BoxDecoration(
              borderRadius: resolvedRadius,
              border: Border.all(color: AppColors.subtleBorder),
            ),
            child: clipped,
          );
        }

        return Material(
          color: Colors.transparent,
          borderRadius: resolvedRadius,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: resolvedRadius,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: resolvedRadius,
                border: Border.all(color: AppColors.subtleBorder),
              ),
              child: clipped,
            ),
          ),
        );
      },
    );
  }
}

/// Badge Kompas N Bulat Hitam-Putih Khas Minimap GTA VI
class _NorthCompassBadge extends StatelessWidget {
  const _NorthCompassBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24.0,
      height: 24.0,
      decoration: BoxDecoration(
        color: Map2DColors.startMarkerFill,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.alpha(AppColors.text, 0.28),
          width: 1.2,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 4.0,
          ),
        ],
      ),
      child: Center(
        child: Text(
          'N',
          style: AppTypography.labelSmall.copyWith(
            fontSize: 10.5,
            height: 1.0,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _ModePillSegment extends StatelessWidget {
  const _ModePillSegment({
    required this.iconAsset,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String iconAsset;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 4.5),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.alpha(AppColors.text, 0.16)
              : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            OdoSvgIcon(
              iconAsset,
              size: 11.0,
              color: selected ? AppColors.text : AppColors.secondary,
            ),
            const SizedBox(width: 3.0),
            Text(
              label,
              style: AppTypography.labelSmall.copyWith(
                fontSize: 9.8,
                color: selected ? AppColors.text : AppColors.secondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapMiniControl extends StatelessWidget {
  const _MapMiniControl({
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
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.smallBorder,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 34.0,
              minHeight: 34.0,
            ),
            child: Center(
              child: Container(
                width: 30.0,
                height: 30.0,
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.primary
                      : AppColors.alpha(Map2DColors.startMarkerFill, 0.88),
                  borderRadius: AppRadius.smallBorder,
                  border: Border.all(color: AppColors.subtleBorder),
                ),
                child: Center(
                  child: OdoSvgIcon(
                    iconAsset,
                    size: 15.0,
                    color: active ? AppColors.text : AppColors.secondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Painter Layer 1: Merender Vector Tiles OpenFreeMap MVT dengan Palet GTA VI Night & Day
/// - 0% teks/label yang mengganggu (symbol layers dibuang total)
/// - Perspektif 2.5D/3D (camera tilt) dengan ekstrusi blok gedung 3D lembut (#262C3A / #8C92A0)
/// - Jalan raya & gang lebar, mulus vektor (#32394A casing #252B38 pada Night, #D6D6D0 pada Day)
class _GtaVectorBaseMapPainter extends CustomPainter {
  const _GtaVectorBaseMapPainter({
    required this.viewport,
    required this.mapMode,
    required this.tileProvider,
    this.staticCanvasOnly = false,
  });

  final DarkMapViewport viewport;
  final DarkMapMode mapMode;
  final DarkMapTileProvider tileProvider;
  final bool staticCanvasOnly;

  @override
  void paint(Canvas canvas, Size size) {
    final bool isDay = mapMode == DarkMapMode.dayWarm;
    final bool isAmoled = mapMode == DarkMapMode.amoledPitchBlack;

    final Color bgColor = isAmoled
        ? const Color(0xFF000000)
        : (isDay ? Map2DColors.dayBackground : Map2DColors.navyBackground);

    // 1. Background / Land Matte Bersih (Bebas burik!)
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    final bool renderVectorTiles = !staticCanvasOnly &&
        (mapMode == DarkMapMode.minimalistDark ||
            mapMode == DarkMapMode.dayWarm ||
            mapMode == DarkMapMode.speedHeatmap);

    // Terapkan perspektif miring 2.5D/3D halus ala minimap GTA VI pada layer bangunan & jalan
    final double tiltRad =
        (viewport.tiltDeg.clamp(0.0, 45.0)) * math.pi / 180.0;
    final double cosTilt = math.cos(tiltRad);

    bool anyVectorDrawn = false;
    if (renderVectorTiles) {
      canvas.save();
      if (tiltRad > 0.05) {
        // Transformasi perspektif 2.5D berpusat di tengah kanvas
        canvas.translate(size.width / 2.0, size.height / 2.0);
        canvas.scale(1.0, cosTilt.clamp(0.76, 1.0));
        canvas.translate(-size.width / 2.0, -size.height / 2.0);
      }
      anyVectorDrawn = _drawOpenFreeMapVectorTiles(
        canvas,
        size,
        isDay: isDay,
        tiltRad: tiltRad,
      );
      canvas.restore();
    }

    // 2. Jika mode Vektor Offline atau sembari menunggu vector tile diunduh,
    // gambar blok jalan & grid vektor halus tanpa burik
    if (!renderVectorTiles || !anyVectorDrawn) {
      _drawCleanGtaOfflineVectorGrid(
        canvas,
        size,
        isDay: isDay,
        tiltRad: tiltRad,
      );
    }

    // 3. Vignette lembut di tepi minimap
    final Paint vignettePaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width / 2.0, size.height / 2.0),
        math.max(size.width, size.height) * 0.80,
        <Color>[
          Colors.transparent,
          AppColors.alpha(bgColor, isDay ? 0.18 : 0.32),
        ],
        <double>[0.68, 1.0],
      );
    canvas.drawRect(Offset.zero & size, vignettePaint);
  }

  bool _drawOpenFreeMapVectorTiles(
    Canvas canvas,
    Size size, {
    required bool isDay,
    required double tiltRad,
  }) {
    final int z = viewport.integerZoom;
    final int maxTileIndex = 1 << z;
    final double scale = math.pow(2.0, viewport.zoom - z).toDouble();
    final double scaledTileSize = DarkMapViewport.tileSize * scale;

    final double centerTileX =
        DarkMapViewport.lonToNormX(viewport.centerLon) * maxTileIndex;
    final double centerTileY =
        DarkMapViewport.latToNormY(viewport.centerLat) * maxTileIndex;

    final double halfCols = (size.width / 2.0) / scaledTileSize + 0.5;
    final double halfRows = (size.height / 2.0) / scaledTileSize + 0.6;

    final int minTileX = (centerTileX - halfCols).floor();
    final int maxTileX = (centerTileX + halfCols).floor();
    final int minTileY =
        (centerTileY - halfRows).floor().clamp(0, maxTileIndex - 1);
    final int maxTileY =
        (centerTileY + halfRows).floor().clamp(0, maxTileIndex - 1);

    final Paint waterPaint = Paint()
      ..color = isDay ? Map2DColors.dayWater : Map2DColors.navyWater
      ..style = PaintingStyle.fill;

    final Paint parkPaint = Paint()
      ..color = isDay ? Map2DColors.dayParks : Map2DColors.navyParks
      ..style = PaintingStyle.fill;

    final Color roadCasingColor =
        isDay ? Map2DColors.dayRoadCasing : Map2DColors.navyRoadCasing;
    final Color roadFillColor =
        isDay ? Map2DColors.dayRoadFill : Map2DColors.navyRoadFill;

    final Paint bldgWallPaint = Paint()
      ..color = isDay
          ? Map2DColors.dayBuildingExtrusion
          : Map2DColors.navyBuildingExtrusion
      ..style = PaintingStyle.fill;

    final Paint bldgRoofPaint = Paint()
      ..color =
          isDay ? Map2DColors.dayBuildingRoof : Map2DColors.navyBuildingRoof
      ..style = PaintingStyle.fill;

    final Paint bldgStrokePaint = Paint()
      ..color = AppColors.alpha(roadCasingColor, 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;

    bool hasAnyTileGeometry = false;

    for (int ty = minTileY; ty <= maxTileY; ty++) {
      for (int tx = minTileX; tx <= maxTileX; tx++) {
        final int wrappedX =
            ((tx % maxTileIndex) + maxTileIndex) % maxTileIndex;
        final SlippyTileKey key = SlippyTileKey(z, wrappedX, ty);

        double tileOriginX =
            size.width / 2.0 + (tx - centerTileX) * scaledTileSize;
        double tileOriginY =
            size.height / 2.0 + (ty - centerTileY) * scaledTileSize;
        double tileSpan = scaledTileSize;

        DecodedVectorTile? vectorTile = tileProvider.getOrQueueVectorTile(key);
        if (vectorTile == null) {
          final ({DecodedVectorTile tile, int zoomDiff, int subX, int subY})?
              parent = tileProvider.findParentVectorTile(key);
          if (parent != null) {
            vectorTile = parent.tile;
            final int factor = 1 << parent.zoomDiff;
            tileSpan = scaledTileSize * factor;
            tileOriginX -= parent.subX * scaledTileSize;
            tileOriginY -= parent.subY * scaledTileSize;
          }
        }

        if (vectorTile == null || vectorTile.isEmpty) continue;
        hasAnyTileGeometry = true;

        // 1. Water Polygons (#11151E Night / #7D939E Day)
        for (final List<List<OffsetLike>> poly in vectorTile.waterPolygons) {
          final Path p = _buildPolygonPath(
            poly,
            tileOriginX,
            tileOriginY,
            tileSpan,
          );
          canvas.drawPath(p, waterPaint);
        }

        // 2. Parks / Landuse Polygons (#1F2633 Night / #688469 Day)
        for (final List<List<OffsetLike>> poly in vectorTile.parkPolygons) {
          final Path p = _buildPolygonPath(
            poly,
            tileOriginX,
            tileOriginY,
            tileSpan,
          );
          canvas.drawPath(p, parkPaint);
        }

        // 3. Roads Casing & Fill (Lebar, tegas, mulus vektor tanpa teks!)
        final double minorWidth = (1.6 * scale).clamp(1.2, 4.5);
        final double majorWidth = (3.2 * scale).clamp(2.4, 8.5);
        final double highwayWidth = (4.8 * scale).clamp(3.6, 12.0);

        _drawRoadBatch(
          canvas,
          vectorTile.minorRoads,
          tileOriginX,
          tileOriginY,
          tileSpan,
          casingColor: roadCasingColor,
          fillColor: roadFillColor,
          width: minorWidth,
        );
        _drawRoadBatch(
          canvas,
          vectorTile.majorRoads,
          tileOriginX,
          tileOriginY,
          tileSpan,
          casingColor: roadCasingColor,
          fillColor: roadFillColor,
          width: majorWidth,
        );
        _drawRoadBatch(
          canvas,
          vectorTile.highwayRoads,
          tileOriginX,
          tileOriginY,
          tileSpan,
          casingColor: roadCasingColor,
          fillColor: roadFillColor,
          width: highwayWidth,
        );

        // 4. Buildings 3D Extrusion (#262C3A opacity 0.85 Night / #8C92A0 Day)
        if (viewport.zoom >= 13.0 && vectorTile.buildings.isNotEmpty) {
          final double extrudeShiftY =
              -math.sin(tiltRad) * (1.8 * scale).clamp(1.5, 7.0);
          final double extrudeShiftX = extrudeShiftY * 0.25;

          for (final MvtFeature bldg in vectorTile.buildings) {
            final Path baseFootprint = _buildPolygonPath(
              bldg.rings,
              tileOriginX,
              tileOriginY,
              tileSpan,
            );
            canvas.drawPath(baseFootprint, bldgWallPaint);

            if (extrudeShiftY.abs() > 0.6) {
              final double hFactor = (bldg.renderHeight / 10.0).clamp(0.7, 2.4);
              final Path roofPath = baseFootprint.shift(
                Offset(extrudeShiftX * hFactor, extrudeShiftY * hFactor),
              );
              canvas.drawPath(roofPath, bldgRoofPaint);
              canvas.drawPath(roofPath, bldgStrokePaint);
            } else {
              canvas.drawPath(baseFootprint, bldgStrokePaint);
            }
          }
        }
      }
    }

    return hasAnyTileGeometry;
  }

  Path _buildPolygonPath(
    List<List<OffsetLike>> rings,
    double ox,
    double oy,
    double span,
  ) {
    final Path path = Path();
    for (final List<OffsetLike> ring in rings) {
      if (ring.length < 3) continue;
      path.moveTo(ox + ring.first.dx * span, oy + ring.first.dy * span);
      for (int i = 1; i < ring.length; i++) {
        path.lineTo(ox + ring[i].dx * span, oy + ring[i].dy * span);
      }
      path.close();
    }
    return path;
  }

  void _drawRoadBatch(
    Canvas canvas,
    List<List<OffsetLike>> lines,
    double ox,
    double oy,
    double span, {
    required Color casingColor,
    required Color fillColor,
    required double width,
  }) {
    if (lines.isEmpty) return;
    final Path batchPath = Path();
    for (final List<OffsetLike> line in lines) {
      if (line.length < 2) continue;
      batchPath.moveTo(ox + line.first.dx * span, oy + line.first.dy * span);
      for (int i = 1; i < line.length; i++) {
        batchPath.lineTo(ox + line[i].dx * span, oy + line[i].dy * span);
      }
    }

    canvas.drawPath(
      batchPath,
      Paint()
        ..color = casingColor
        ..strokeWidth = width + 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      batchPath,
      Paint()
        ..color = fillColor
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Blok Jalan & Gedung 3D Vektor GTA VI Halus (ketika mode Offline dipilih atau sebelum vector tile selesai diunduh)
  /// 100% bebas burik dan tanpa label teks!
  void _drawCleanGtaOfflineVectorGrid(
    Canvas canvas,
    Size size, {
    required bool isDay,
    required double tiltRad,
  }) {
    final double w = size.width;
    final double h = size.height;

    // Taman & Kanal Air Vektor Halus
    final Paint parkPaint = Paint()
      ..color = isDay ? Map2DColors.dayParks : Map2DColors.navyParks
      ..style = PaintingStyle.fill;
    final Path parkPath = Path()
      ..moveTo(0.0, 0.0)
      ..lineTo(w * 0.34, 0.0)
      ..lineTo(w * 0.25, h * 0.34)
      ..lineTo(0.0, h * 0.40)
      ..close();
    canvas.drawPath(parkPath, parkPaint);

    final Paint waterPaint = Paint()
      ..color = isDay ? Map2DColors.dayWater : Map2DColors.navyWater
      ..style = PaintingStyle.fill;
    final Path waterPath = Path()
      ..moveTo(w * 0.74, 0.0)
      ..lineTo(w, 0.0)
      ..lineTo(w, h * 0.28)
      ..lineTo(w * 0.66, h * 0.18)
      ..close();
    canvas.drawPath(waterPath, waterPaint);

    // Blok Gedung 3D Ekstrusi Halus (#262C3A Night / #8C92A0 Day)
    final Paint wallPaint = Paint()
      ..color = isDay
          ? Map2DColors.dayBuildingExtrusion
          : Map2DColors.navyBuildingExtrusion
      ..style = PaintingStyle.fill;
    final Paint roofPaint = Paint()
      ..color =
          isDay ? Map2DColors.dayBuildingRoof : Map2DColors.navyBuildingRoof
      ..style = PaintingStyle.fill;

    final List<RRect> blocks = <RRect>[
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.08, h * 0.50, w * 0.26, h * 0.32),
        const Radius.circular(6.0),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.54, h * 0.44, w * 0.32, h * 0.34),
        const Radius.circular(6.0),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.44, h * 0.10, w * 0.22, h * 0.20),
        const Radius.circular(5.0),
      ),
    ];
    final double shiftY = -math.sin(tiltRad).clamp(0.2, 0.7) * 5.0;
    final double shiftX = shiftY * 0.35;
    for (final RRect b in blocks) {
      canvas.drawRRect(b, wallPaint);
      canvas.drawRRect(b.shift(Offset(shiftX, shiftY)), roofPaint);
    }

    // Jalan Raya & Gang Vektor Lebar (#32394A casing #252B38 Night / #D6D6D0 Day)
    final Color casingColor =
        isDay ? Map2DColors.dayRoadCasing : Map2DColors.navyRoadCasing;
    final Color fillColor =
        isDay ? Map2DColors.dayRoadFill : Map2DColors.navyRoadFill;

    final Path roadNetwork = Path()
      ..moveTo(-12.0, h * 0.44)
      ..quadraticBezierTo(w * 0.48, h * 0.36, w + 12.0, h * 0.32)
      ..moveTo(w * 0.38, -12.0)
      ..quadraticBezierTo(w * 0.44, h * 0.50, w * 0.52, h + 12.0)
      ..moveTo(w * 0.16, h + 12.0)
      ..lineTo(w * 0.84, -12.0);

    canvas.drawPath(
      roadNetwork,
      Paint()
        ..color = casingColor
        ..strokeWidth = 14.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      roadNetwork,
      Paint()
        ..color = fillColor
        ..strokeWidth = 10.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Grid Vektor Halus
    final Color gridColor =
        isDay ? Map2DColors.dayGridLine : Map2DColors.navyGridLine;
    final Paint gridPaint = Paint()
      ..color = AppColors.alpha(gridColor, 0.45)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;

    const double spacing = 42.0;
    final double world = viewport.worldSizePixels;
    final double offsetX =
        -(DarkMapViewport.lonToNormX(viewport.centerLon) * world) % spacing;
    final double offsetY =
        -(DarkMapViewport.latToNormY(viewport.centerLat) * world) % spacing;

    for (double x = offsetX; x < size.width; x += spacing) {
      canvas.drawLine(Offset(x, 0.0), Offset(x, size.height), gridPaint);
    }
    for (double y = offsetY; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0.0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GtaVectorBaseMapPainter oldDelegate) {
    return oldDelegate.viewport != viewport || oldDelegate.mapMode != mapMode;
  }
}

/// Painter Layer 2: Merender Garis Rute Neon Pink Menyala (GTA VI GPS Line)
/// - Mode Semua Rute (Multi-Route): Merender semua garis rute neon pink + titik rute kecil
///   berdenyut/bersinar lembut (#FF85C8, radius 3.0, stroke putih tipis) + hanya 1 marker panah hitam (▲)
///   di lokasi terakhir & 1 titik pink (●) di titik awal paling lama (ANTI NUMPUK!).
/// - Mode Single Trip Focus: Menampilkan 1 Marker Panah Hitam-Putih (▲) di titik awal
///   dan 1 Marker Titik Pink Outline Hitam (●) di titik tujuan.
class _GtaRouteOverlayPainter extends CustomPainter {
  const _GtaRouteOverlayPainter({
    required this.entries,
    required this.selectedRouteId,
    required this.speedProfile,
    required this.viewport,
    required this.mapMode,
    required this.overlayStyle,
    required this.showTripMarkers,
    required this.miniMap,
    this.headingDeg,
    this.activeProgressFraction,
  });

  final List<MapRouteEntry> entries;
  final String? selectedRouteId;
  final List<double> speedProfile;
  final DarkMapViewport viewport;
  final DarkMapMode mapMode;
  final RouteOverlayStyle overlayStyle;
  final bool showTripMarkers;
  final bool miniMap;
  final double? headingDeg;
  final double? activeProgressFraction;

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.isEmpty) return;

    final int routeCount = entries.length;
    final int maxPtsPerRoute = routeCount <= 1
        ? 450
        : (2400 ~/ routeCount).clamp(32, 220);

    final List<MapRouteEntry> ordered = <MapRouteEntry>[
      ...entries.where(
        (MapRouteEntry e) =>
            selectedRouteId != null && e.id != selectedRouteId,
      ),
      ...entries.where(
        (MapRouteEntry e) =>
            selectedRouteId == null || e.id == selectedRouteId,
      ),
    ];

    final List<_ProjectedRoute> projectedRoutes = <_ProjectedRoute>[];

    for (final MapRouteEntry entry in ordered) {
      final bool isSingleRoute = routeCount == 1;
      final List<List<double>> decimated =
          RouteGeometrySimplifier.decimateRouteForBudget(
        entry.points,
        maxPointsPerRoute: maxPtsPerRoute,
        preserveRawPoints: isSingleRoute,
        cacheKey: entry.id,
      );

      final List<Offset> screenPts = <Offset>[];
      for (final List<double> pt in decimated) {
        if (pt.length < 2) continue;
        screenPts.add(viewport.projectToScreen(pt[0], pt[1], size));
      }
      if (screenPts.isEmpty) continue;

      final bool isSelected =
          selectedRouteId == null || entry.id == selectedRouteId;

      projectedRoutes.add(
        _ProjectedRoute(
          entry: entry,
          screenPoints: screenPts,
          isSelected: isSelected,
        ),
      );
    }

    if (projectedRoutes.isEmpty) return;

    // 1. Gambar semua garis rute neon pink (Outer Glow #FF2A9D 0.35 + Core #FF66B8)
    for (final _ProjectedRoute pr in projectedRoutes) {
      final List<Offset> pts = pr.screenPoints;
      if (pts.length < 2) continue;

      if (mapMode == DarkMapMode.speedHeatmap &&
          projectedRoutes.length == 1 &&
          speedProfile.length == pts.length - 1) {
        _drawSpeedHeatmapPolyline(canvas, pts);
      } else {
        final List<Offset> simplified = projectedRoutes.length == 1
            ? pts
            : RouteGeometrySimplifier.simplifyScreenPoints(
                pts,
                epsilonPx: pr.isSelected ? 0.5 : 1.0,
              );
        Map2DMarkers.drawPinkRoutePolyline(
          canvas,
          simplified,
          coreWidth: miniMap ? 3.4 : (pr.isSelected ? 4.5 : 3.0),
          selected: pr.isSelected,
          miniMap: miniMap,
        );
      }
    }

    // 2. Gambar Marker sesuai mode (ANTI NUMPUK pada mode Semua Rute!)
    if (showTripMarkers) {
      final bool isMultiRouteAllView =
          projectedRoutes.length > 1 && selectedRouteId == null;

      if (isMultiRouteAllView) {
        // Mode Semua Rute (mis. 79 perjalanan):
        // JANGAN render 79 panah + 79 titik pink besar!
        // Tampilkan titik-titik rute kecil bersinar lembut (radius 3.0, #FF85C8, stroke putih tipis)
        // pada titik awal/akhir tiap perjalanan, ditambah 1 marker panah hitam (▲) & 1 titik pink (●).
        for (final _ProjectedRoute pr in projectedRoutes) {
          if (pr.screenPoints.isEmpty) continue;
          Map2DMarkers.drawMultiRouteEndpointDot(
            canvas,
            pr.screenPoints.first,
            radius: miniMap ? 2.6 : 3.0,
          );
          if (pr.screenPoints.length >= 2) {
            Map2DMarkers.drawMultiRouteEndpointDot(
              canvas,
              pr.screenPoints.last,
              radius: miniMap ? 2.6 : 3.0,
            );
          }
        }

        // Hanya 1 Marker Panah Hitam-Putih (▲) & 1 Marker Titik Pink (●) utama
        final _ProjectedRoute firstRoute = projectedRoutes.first;
        final _ProjectedRoute lastRoute = projectedRoutes.last;
        if (lastRoute.screenPoints.length >= 2) {
          Map2DMarkers.drawEndPinkMarker(
            canvas,
            lastRoute.screenPoints.last,
            radius: miniMap ? 4.8 : 5.6,
            emphasized: true,
          );
        }
        final double startAngle =
            RouteGeometrySimplifier.computeStartSegmentAngleRad(
          firstRoute.screenPoints,
        );
        Map2DMarkers.drawStartArrowMarker(
          canvas,
          firstRoute.screenPoints.first,
          angleRad: startAngle,
          radius: miniMap ? 7.4 : 8.8,
        );
      } else {
        // Mode Single Trip Focus (atau Tracking Aktif berjalan):
        final _ProjectedRoute focused = projectedRoutes.lastWhere(
          (_ProjectedRoute r) => r.isSelected,
          orElse: () => projectedRoutes.last,
        );
        final List<Offset> pts = focused.screenPoints;
        if (pts.isNotEmpty) {
          if (headingDeg != null && headingDeg!.isFinite) {
            // Saat tracking aktif berjalan, kamera mengikuti posisi GPS real-time dengan marker panah hitam-putih (▲)
            if (pts.length >= 2) {
              Map2DMarkers.drawMultiRouteEndpointDot(
                canvas,
                pts.first,
                radius: miniMap ? 2.8 : 3.2,
              );
            }
            final double liveAngleRad =
                (headingDeg! - 90.0) * math.pi / 180.0;
            Map2DMarkers.drawStartArrowMarker(
              canvas,
              pts.last,
              angleRad: liveAngleRad,
              radius: miniMap ? 7.8 : 9.2,
            );
          } else {
            // Single Trip Focus: 1 Marker Panah Hitam-Putih (▲) di titik awal & 1 Titik Pink Outline Hitam (●) di titik tujuan
            if (pts.length >= 2) {
              Map2DMarkers.drawEndPinkMarker(
                canvas,
                pts.last,
                radius: miniMap ? 5.0 : 6.0,
                emphasized: true,
              );
            }
            final double angleRad =
                RouteGeometrySimplifier.computeStartSegmentAngleRad(pts);
            Map2DMarkers.drawStartArrowMarker(
              canvas,
              pts.first,
              angleRad: angleRad,
              radius: miniMap ? 7.6 : 9.2,
            );
          }
        }
      }
    }

    // 3. Titik Scrubber Replay (jika aktif pada TripDetailSheet)
    if (activeProgressFraction != null && projectedRoutes.isNotEmpty) {
      final List<Offset> activePts = projectedRoutes.last.screenPoints;
      if (activePts.length >= 2) {
        final double clamped = activeProgressFraction!.clamp(0.0, 1.0);
        final double exactIdx = clamped * (activePts.length - 1);
        final int lower = exactIdx.floor().clamp(0, activePts.length - 1);
        final int upper = exactIdx.ceil().clamp(0, activePts.length - 1);
        final double t = exactIdx - lower;
        final Offset scrubPos =
            Offset.lerp(activePts[lower], activePts[upper], t) ??
                activePts.last;

        canvas.drawCircle(
          scrubPos,
          12.0,
          Paint()..color = Map2DColors.routeOuterGlow,
        );
        canvas.drawCircle(
          scrubPos,
          6.0,
          Paint()..color = Map2DColors.routeCore,
        );
        canvas.drawCircle(
          scrubPos,
          6.0,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      }
    }
  }

  void _drawSpeedHeatmapPolyline(Canvas canvas, List<Offset> pts) {
    final Paint segPaint = Paint()
      ..strokeWidth = overlayStyle.lineWidth + 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < pts.length - 1; i++) {
      final double norm = i < speedProfile.length ? speedProfile[i] : 0.5;
      segPaint.color = _heatmapColorForSpeed(norm);
      canvas.drawLine(pts[i], pts[i + 1], segPaint);
    }
  }

  Color _heatmapColorForSpeed(double t) {
    if (t < 0.5) {
      return Color.lerp(
            AppColors.info,
            Map2DColors.routeCore,
            t * 2.0,
          ) ??
          Map2DColors.routeCore;
    }
    return Color.lerp(
          Map2DColors.routeCore,
          AppColors.accent,
          (t - 0.5) * 2.0,
        ) ??
        AppColors.accent;
  }

  @override
  bool shouldRepaint(covariant _GtaRouteOverlayPainter oldDelegate) {
    return oldDelegate.entries != entries ||
        oldDelegate.selectedRouteId != selectedRouteId ||
        oldDelegate.viewport != viewport ||
        oldDelegate.mapMode != mapMode ||
        oldDelegate.showTripMarkers != showTripMarkers ||
        oldDelegate.headingDeg != headingDeg ||
        oldDelegate.activeProgressFraction != activeProgressFraction;
  }
}

class _ProjectedRoute {
  const _ProjectedRoute({
    required this.entry,
    required this.screenPoints,
    required this.isSelected,
  });

  final MapRouteEntry entry;
  final List<Offset> screenPoints;
  final bool isSelected;
}
