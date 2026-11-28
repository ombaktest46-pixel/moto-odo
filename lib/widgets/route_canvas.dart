import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../theme/app_theme.dart';
import 'odo_empty_state.dart';
import 'odo_svg_icon.dart';

/// Backward-compatible enum alias
enum RouteLayerMode {
  tachGrid,
  minimal,
  highContrast,
}

/// Widget Peta 2D Top-Down MOTO ODO (Navy/Slate Matte + Pink Neon Route + Multi-Route Support)
/// - Marker Awal Perjalanan = Panah putih dalam lingkaran hitam
/// - Marker Akhir Perjalanan = Titik pink ber-outline gelap
/// - Kompas N kecil, Mode Night / Day / Rute Offline, & Toggle "Titik Perjalanan"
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
    this.statusBadgeText,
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

  /// Titik rute tunggal (digunakan jika [multiRoutes] null)
  final List<List<double>> points;

  /// Kumpulan seluruh perjalanan terpisah untuk mode "Semua Rute" di Riwayat
  final List<MapRouteEntry>? multiRoutes;

  /// ID rute yang sedang dipilih/difokuskan (jika null pada [multiRoutes], menampilkan Semua Rute)
  final String? selectedRouteId;

  /// Callback tombol "Semua Rute" untuk kembali melihat seluruh rute pada filter aktif
  final VoidCallback? onShowAllRoutes;

  final double height;
  final bool interactive;
  final bool showPreviewWhenEmpty;
  final String emptyTitle;
  final String emptySubtitle;
  final String? distanceBadgeText;
  final String? statusBadgeText;
  final RouteLayerMode initialLayer;
  final DarkMapMode initialDarkMode;
  final bool followLatestPoint;
  final double? headingDeg;

  /// Digunakan oleh Route Replay Scrubber (0.0 .. 1.0)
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

class _RouteCanvasState extends State<RouteCanvas> {
  late DarkMapMode _mapMode;
  DarkMapViewport? _viewport;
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

  @override
  void didUpdateWidget(covariant RouteCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool routesChanged = oldWidget.points != widget.points ||
        oldWidget.multiRoutes != widget.multiRoutes ||
        oldWidget.selectedRouteId != widget.selectedRouteId;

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
                ))
            .copyWith(
          centerLon: latest[0],
          centerLat: latest[1],
        );
      } else if (_lastLayoutSize != null) {
        final List<MapRouteEntry> entries = _resolvedEntries();
        _userPannedAway = false;
        _viewport = DarkMapViewport.fitMultiRoutes(
          routes: _targetRoutesForCamera(entries),
          canvasSize: _lastLayoutSize!,
          padding: widget.interactive ? 28.0 : 18.0,
          fallbackLon: widget.fallbackCenterLon,
          fallbackLat: widget.fallbackCenterLat,
        );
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
    setState(() {
      _viewport = _viewport!.copyWith(zoom: _viewport!.zoom + delta);
    });
  }

  void _recenterCamera() {
    if (_lastLayoutSize == null) return;
    setState(() {
      _userPannedAway = false;
      if (widget.followLatestPoint &&
          widget.points.isNotEmpty &&
          widget.points.last.length >= 2) {
        _viewport = DarkMapViewport(
          centerLon: widget.points.last[0],
          centerLat: widget.points.last[1],
          zoom: 16.0,
        );
      } else {
        final List<MapRouteEntry> entries = _resolvedEntries();
        _viewport = DarkMapViewport.fitMultiRoutes(
          routes: _targetRoutesForCamera(entries),
          canvasSize: _lastLayoutSize!,
          padding: widget.interactive ? 28.0 : 18.0,
          fallbackLon: widget.fallbackCenterLon,
          fallbackLat: widget.fallbackCenterLat,
        );
      }
    });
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
                _viewport ??= DarkMapViewport.fitMultiRoutes(
                  routes: _targetRoutesForCamera(entries),
                  canvasSize: canvasSize,
                  padding: widget.interactive ? 28.0 : 18.0,
                  fallbackLon: widget.fallbackCenterLon,
                  fallbackLat: widget.fallbackCenterLat,
                  defaultSinglePointZoom:
                      widget.followLatestPoint ? 16.0 : 14.8,
                );
              }

              final DarkMapViewport activeViewport = _viewport!;

              return GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onScaleStart: widget.interactive
                    ? (ScaleStartDetails details) {
                        _gestureStartZoom = activeViewport.zoom;
                        _lastFocalPoint = details.focalPoint;
                      }
                    : null,
                onScaleUpdate: widget.interactive
                    ? (ScaleUpdateDetails details) {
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
                      }
                    : null,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // LAYER 1 (RepaintBoundary): Base 2D Map Tiles (Navy Night / Warm Day / Rute Offline Grid)
                    RepaintBoundary(
                      child: ListenableBuilder(
                        listenable: DarkMapTileProvider.instance,
                        builder: (BuildContext context, Widget? _) {
                          return CustomPaint(
                            painter: _DarkBaseMapPainter(
                              viewport: activeViewport,
                              mapMode: _mapMode,
                              tileProvider: DarkMapTileProvider.instance,
                              overlayStyle: overlay,
                            ),
                          );
                        },
                      ),
                    ),

                    // LAYER 2 (RepaintBoundary): Multi-Route Pink Neon Polylines + Start Arrow + End Pink Dot
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _DarkRouteOverlayPainter(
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

                    // Kompas N kecil di pojok kanan atas untuk Mini-Map non-interaktif (sesuai gambar referensi)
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
                              0.86,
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

                    // Status badge kiri atas pada Mini-Map (mis. "Rute terakhir tersedia" atau "Rute Offline")
                    if (!widget.interactive &&
                        hasAnyCoordinates &&
                        (widget.statusBadgeText != null ||
                            _mapMode == DarkMapMode.offlineTachGrid))
                      Positioned(
                        top: 8.0,
                        left: 8.0,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7.0,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.alpha(
                                Map2DColors.navyBackground,
                                0.82,
                              ),
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(color: AppColors.subtleBorder),
                            ),
                            child: Text(
                              widget.statusBadgeText ?? 'Rute Offline',
                              style: AppTypography.labelSmall.copyWith(
                                fontSize: 9.5,
                                color: AppColors.secondary,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Badge jarak di kanan bawah pada Mini-Map (sesuai gambar referensi "4,54 km")
                    if (!widget.interactive &&
                        hasAnyCoordinates &&
                        widget.distanceBadgeText != null)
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
                                Map2DColors.navyBackground,
                                0.88,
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

                    // Kontrol Peta Interaktif (Riwayat / Detail Perjalanan / Layar Penuh)
                    if (widget.interactive) ...<Widget>[
                      // Kiri Atas: Pill "Semua Rute" + Mode Chip + Toggle Titik Perjalanan
                      Positioned(
                        top: 8.0,
                        left: 10.0,
                        right: 132.0,
                        child: Wrap(
                          spacing: 6.0,
                          runSpacing: 6.0,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            // Tombol Semua Rute (aktif/menonjol bila sedang memfokuskan 1 trip)
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  widget.onShowAllRoutes?.call();
                                  _recenterCamera();
                                },
                                borderRadius: AppRadius.pillBorder,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10.0,
                                    vertical: 5.0,
                                  ),
                                  decoration: BoxDecoration(
                                    color: widget.selectedRouteId != null
                                        ? AppColors.primary
                                        : AppColors.alpha(
                                            Map2DColors.navyBackground,
                                            0.90,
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
                                        size: 13.0,
                                        color: widget.selectedRouteId != null
                                            ? AppColors.text
                                            : AppColors.active,
                                      ),
                                      const SizedBox(width: 5.0),
                                      Text(
                                        'Semua Rute',
                                        style:
                                            AppTypography.labelSmall.copyWith(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Mode Label Pill (juga menjaga kompatibilitas test cycle mode)
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: _cycleMapMode,
                                borderRadius: AppRadius.pillBorder,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9.0,
                                    vertical: 5.0,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.alpha(
                                      Map2DColors.navyBackground,
                                      0.86,
                                    ),
                                    borderRadius: AppRadius.pillBorder,
                                    border: Border.all(
                                      color: AppColors.subtleBorder,
                                    ),
                                  ),
                                  child: Text(
                                    '${_mapMode.label} • Z${activeViewport.integerZoom}',
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.secondary,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Kanan Atas: Switcher Night / Day / Offline + Tombol Ganti Mode
                      Positioned(
                        top: 8.0,
                        right: 8.0,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              decoration: BoxDecoration(
                                color: AppColors.alpha(
                                  Map2DColors.navyBackground,
                                  0.90,
                                ),
                                borderRadius: AppRadius.pillBorder,
                                border:
                                    Border.all(color: AppColors.subtleBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  _ModePillSegment(
                                    iconAsset: AssetRegistry.genMoon,
                                    label: 'Night',
                                    selected:
                                        _mapMode == DarkMapMode.minimalistDark,
                                    onTap: () => _setMapMode(
                                      DarkMapMode.minimalistDark,
                                    ),
                                  ),
                                  _ModePillSegment(
                                    iconAsset: AssetRegistry.genSun,
                                    label: 'Day',
                                    selected: _mapMode == DarkMapMode.dayWarm,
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
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapLayers,
                              tooltip: 'Ganti mode peta gelap',
                              onTap: _cycleMapMode,
                            ),
                          ],
                        ),
                      ),

                      // Kanan Bawah: Kompas N + Toggle Titik Perjalanan + Zoom + / - / Fit Bounds
                      Positioned(
                        bottom: 6.0,
                        right: 6.0,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            const Padding(
                              padding: EdgeInsets.only(right: 6.0, bottom: 4.0),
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

                      // Kiri Bawah: Attribution OpenStreetMap (atau label Rute Offline) + Badge Jarak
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
                                    Map2DColors.navyBackground,
                                    0.84,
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
                            else if (_mapMode != DarkMapMode.amoledPitchBlack)
                              GestureDetector(
                                onTap: widget.onOpenAttribution ??
                                    () {
                                      showDialog<void>(
                                        context: context,
                                        builder: (BuildContext ctx) =>
                                            AlertDialog(
                                          title: const Text(
                                            'Atribusi Peta Geografis',
                                          ),
                                          content: const Text(
                                            'Data peta jalan disediakan oleh © OpenStreetMap contributors (https://www.openstreetmap.org/copyright) di bawah lisensi ODbL.',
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
                                      Map2DColors.navyBackground,
                                      0.80,
                                    ),
                                    borderRadius: BorderRadius.circular(6.0),
                                  ),
                                  child: Text(
                                    '© OpenStreetMap',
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
                                    Map2DColors.navyBackground,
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
                ),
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

/// Badge Kompas N kecil sesuai desain referensi (huruf N + segitiga penunjuk utara)
class _NorthCompassBadge extends StatelessWidget {
  const _NorthCompassBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24.0,
      height: 28.0,
      decoration: BoxDecoration(
        color: AppColors.alpha(Map2DColors.navyBackground, 0.86),
        borderRadius: BorderRadius.circular(8.0),
        border: Border.all(color: AppColors.subtleBorder),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            'N',
            style: AppTypography.labelSmall.copyWith(
              fontSize: 9.0,
              height: 1.0,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 1.5),
          CustomPaint(
            size: const Size(8.0, 7.0),
            painter: _NorthTrianglePainter(),
          ),
        ],
      ),
    );
  }
}

class _NorthTrianglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Path p = Path()
      ..moveTo(size.width / 2.0, 0.0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width / 2.0, size.height * 0.72)
      ..lineTo(0.0, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = AppColors.text);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 5.0),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.alpha(AppColors.text, 0.14)
              : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            OdoSvgIcon(
              iconAsset,
              size: 12.0,
              color: selected ? AppColors.text : AppColors.secondary,
            ),
            const SizedBox(width: 4.0),
            Text(
              label,
              style: AppTypography.labelSmall.copyWith(
                fontSize: 10.5,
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
              minWidth: 38.0,
              minHeight: 38.0,
            ),
            child: Center(
              child: Container(
                width: 32.0,
                height: 32.0,
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.primary
                      : AppColors.alpha(Map2DColors.navyBackground, 0.88),
                  borderRadius: AppRadius.smallBorder,
                  border: Border.all(color: AppColors.subtleBorder),
                ),
                child: Center(
                  child: OdoSvgIcon(
                    iconAsset,
                    size: 16.0,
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

/// Painter Layer 1: Merender ubin peta 2D OpenStreetMap (Night Navy / Day Warm) + Grid Rute Offline
class _DarkBaseMapPainter extends CustomPainter {
  const _DarkBaseMapPainter({
    required this.viewport,
    required this.mapMode,
    required this.tileProvider,
    required this.overlayStyle,
  });

  final DarkMapViewport viewport;
  final DarkMapMode mapMode;
  final DarkMapTileProvider tileProvider;
  final RouteOverlayStyle overlayStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final Color bgColor = switch (mapMode) {
      DarkMapMode.amoledPitchBlack => const Color(0xFF000000),
      DarkMapMode.dayWarm => Map2DColors.dayBackground,
      _ => Map2DColors.navyBackground,
    };
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    final bool renderSlippyTiles = mapMode == DarkMapMode.minimalistDark ||
        mapMode == DarkMapMode.dayWarm ||
        mapMode == DarkMapMode.speedHeatmap;

    bool allTilesReady = false;
    if (renderSlippyTiles) {
      allTilesReady = _drawSlippyTiles(canvas, size);
    }

    // Gambar grid halus bila mode Rute Offline / AMOLED atau saat tile belum termuat
    if (!renderSlippyTiles || !allTilesReady) {
      _drawMinimalistGrid(
        canvas,
        size,
        gridColor: mapMode == DarkMapMode.dayWarm
            ? Map2DColors.dayGridLine
            : Map2DColors.navyGridLine,
        opacity: renderSlippyTiles ? 0.55 : 0.85,
      );
    }

    // Vignette lembut di tepi kanvas
    final Paint vignettePaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width / 2.0, size.height / 2.0),
        math.max(size.width, size.height) * 0.78,
        <Color>[
          Colors.transparent,
          AppColors.alpha(bgColor, 0.36),
        ],
        <double>[0.66, 1.0],
      );
    canvas.drawRect(Offset.zero & size, vignettePaint);
  }

  bool _drawSlippyTiles(Canvas canvas, Size size) {
    final int z = viewport.integerZoom;
    final int maxTileIndex = 1 << z;
    final double scale = math.pow(2.0, viewport.zoom - z).toDouble();
    final double scaledTileSize = DarkMapViewport.tileSize * scale;

    final double centerTileX =
        DarkMapViewport.lonToNormX(viewport.centerLon) * maxTileIndex;
    final double centerTileY =
        DarkMapViewport.latToNormY(viewport.centerLat) * maxTileIndex;

    final double halfCols = (size.width / 2.0) / scaledTileSize;
    final double halfRows = (size.height / 2.0) / scaledTileSize;

    final int minTileX = (centerTileX - halfCols).floor();
    final int maxTileX = (centerTileX + halfCols).floor();
    final int minTileY =
        (centerTileY - halfRows).floor().clamp(0, maxTileIndex - 1);
    final int maxTileY =
        (centerTileY + halfRows).floor().clamp(0, maxTileIndex - 1);

    final ColorFilter filter = mapMode == DarkMapMode.dayWarm
        ? DarkMapTileProvider.dayWarmTileColorFilter
        : DarkMapTileProvider.obsidianTileColorFilter;

    final Paint tilePaint = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = filter;

    bool everyTileHit = true;

    for (int ty = minTileY; ty <= maxTileY; ty++) {
      for (int tx = minTileX; tx <= maxTileX; tx++) {
        final int wrappedX =
            ((tx % maxTileIndex) + maxTileIndex) % maxTileIndex;
        final SlippyTileKey key = SlippyTileKey(z, wrappedX, ty);

        final double left =
            size.width / 2.0 + (tx - centerTileX) * scaledTileSize;
        final double top =
            size.height / 2.0 + (ty - centerTileY) * scaledTileSize;
        final Rect dstRect = Rect.fromLTWH(
          left,
          top,
          scaledTileSize + 0.4,
          scaledTileSize + 0.4,
        );

        final ui.Image? tileImg = tileProvider.getOrQueueTile(key);
        if (tileImg != null) {
          final Rect srcRect = Rect.fromLTWH(
            0.0,
            0.0,
            tileImg.width.toDouble(),
            tileImg.height.toDouble(),
          );
          canvas.drawImageRect(tileImg, srcRect, dstRect, tilePaint);
        } else {
          everyTileHit = false;
          final ParentTileMipmap? fallback = tileProvider.findParentMipmap(key);
          if (fallback != null) {
            canvas.drawImageRect(
              fallback.image,
              fallback.srcRect,
              dstRect,
              tilePaint,
            );
          }
        }
      }
    }
    return everyTileHit;
  }

  void _drawMinimalistGrid(
    Canvas canvas,
    Size size, {
    required Color gridColor,
    required double opacity,
  }) {
    final Paint gridPaint = Paint()
      ..color = AppColors.alpha(gridColor, opacity)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const double spacing = 36.0;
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
  bool shouldRepaint(covariant _DarkBaseMapPainter oldDelegate) {
    return oldDelegate.viewport != viewport || oldDelegate.mapMode != mapMode;
  }
}

/// Painter Layer 2: Merender Seluruh Polyline Perjalanan Terpisah, Marker Panah Awal, & Titik Pink Akhir
class _DarkRouteOverlayPainter extends CustomPainter {
  const _DarkRouteOverlayPainter({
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
    // Anggaran titik adaptif agar kumpulan rute besar (mis. 80 trip) tetap mulus
    final int maxPtsPerRoute = routeCount <= 1
        ? 450
        : (2400 ~/ routeCount).clamp(32, 220);

    // Urutkan agar rute yang sedang dipilih digambar paling atas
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
      final List<List<double>> decimated =
          RouteGeometrySimplifier.decimateRouteForBudget(
        entry.points,
        maxPointsPerRoute: maxPtsPerRoute,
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

    // 1. Gambar semua garis rute terlebih dahulu (setiap trip adalah polyline TERPISAH)
    for (final _ProjectedRoute pr in projectedRoutes) {
      final List<Offset> pts = pr.screenPoints;
      if (pts.length < 2) continue;

      if (mapMode == DarkMapMode.speedHeatmap &&
          projectedRoutes.length == 1 &&
          speedProfile.length == pts.length - 1) {
        _drawSpeedHeatmapPolyline(canvas, pts);
      } else {
        final List<Offset> simplified =
            RouteGeometrySimplifier.simplifyScreenPoints(
          pts,
          epsilonPx: pr.isSelected ? 1.0 : 1.6,
        );
        Map2DMarkers.drawPinkRoutePolyline(
          canvas,
          simplified,
          coreWidth: miniMap ? 2.4 : (pr.isSelected ? 3.0 : 2.1),
          selected: pr.isSelected,
          miniMap: miniMap,
        );
      }
    }

    // 2. Gambar Marker Awal (Panah Putih dalam Lingkaran Hitam) & Akhir (Titik Pink)
    // Clustering / pengelompokan spasial otomatis saat zoom jauh & menampilkan banyak rute
    if (showTripMarkers) {
      final bool clusterUnselected =
          projectedRoutes.length > 5 && viewport.zoom < 13.5;
      final double minClusterDistSq =
          viewport.zoom < 11.5 ? 26.0 * 26.0 : 17.0 * 17.0;
      final List<Offset> drawnMarkerPositions = <Offset>[];

      final double baseStartRadius = miniMap
          ? 7.2
          : (viewport.zoom < 12.0 ? 6.8 : 8.5);
      final double baseEndRadius = miniMap
          ? 4.6
          : (viewport.zoom < 12.0 ? 4.2 : 5.4);

      for (final _ProjectedRoute pr in projectedRoutes) {
        final List<Offset> pts = pr.screenPoints;
        if (pts.isEmpty) continue;

        final Offset start = pts.first;
        final Offset end = pts.last;

        if (!pr.isSelected && clusterUnselected) {
          bool tooClose = false;
          for (final Offset existing in drawnMarkerPositions) {
            final double dx = existing.dx - start.dx;
            final double dy = existing.dy - start.dy;
            if (dx * dx + dy * dy < minClusterDistSq) {
              tooClose = true;
              break;
            }
          }
          if (tooClose) continue;
        }

        drawnMarkerPositions.add(start);
        drawnMarkerPositions.add(end);

        final double angleRad =
            RouteGeometrySimplifier.computeStartSegmentAngleRad(pts);

        // Titik akhir pink digambar lebih dulu, lalu panah awal hitam-putih
        if (pts.length >= 2) {
          Map2DMarkers.drawEndPinkMarker(
            canvas,
            end,
            radius: pr.isSelected ? baseEndRadius : baseEndRadius * 0.82,
            emphasized: pr.isSelected,
          );
        }

        Map2DMarkers.drawStartArrowMarker(
          canvas,
          start,
          angleRad: angleRad,
          radius: pr.isSelected ? baseStartRadius : baseStartRadius * 0.84,
        );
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
      ..strokeWidth = overlayStyle.lineWidth + 0.8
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
  bool shouldRepaint(covariant _DarkRouteOverlayPainter oldDelegate) {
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
