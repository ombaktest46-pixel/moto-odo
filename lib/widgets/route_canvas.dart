import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/asset_registry.dart';
import '../core/dark_map_engine.dart';
import '../theme/app_theme.dart';
import 'odo_empty_state.dart';
import 'odo_svg_icon.dart';

/// Backward-compatible enum alias untuk kode lama yang menggunakan RouteLayerMode
enum RouteLayerMode {
  tachGrid,
  minimal,
  highContrast,
}

/// Widget Peta Gelap Minimalis & Visualisasi Rute GPU-Accelerated
/// Menggunakan Dual-RepaintBoundary:
/// 1. Base Layer: Slippy Dark Tiles (OpenStreetMap + Dark-Mode Matrix LUT) + Tach Grid
/// 2. Route Overlay: Neon Glow Route Polyline, Speed Heatmap, & Live Heading Marker
class RouteCanvas extends StatefulWidget {
  const RouteCanvas({
    super.key,
    required this.points,
    this.height = AppLayout.mapCardHeight,
    this.interactive = false,
    this.showPreviewWhenEmpty = false,
    this.initialLayer = RouteLayerMode.tachGrid,
    this.initialDarkMode = DarkMapMode.minimalistDark,
    this.followLatestPoint = false,
    this.headingDeg,
    this.activeProgressFraction,
    this.fallbackCenterLon,
    this.fallbackCenterLat,
    this.onTap,
    this.onExpandFullMap,
    this.borderRadius,
  });

  final List<List<double>> points;
  final double height;
  final bool interactive;
  final bool showPreviewWhenEmpty;
  final RouteLayerMode initialLayer;
  final DarkMapMode initialDarkMode;
  final bool followLatestPoint;
  final double? headingDeg;

  /// Digunakan oleh Route Replay Scrubber (0.0 .. 1.0) untuk menyorot posisi motor sepanjang rute
  final double? activeProgressFraction;
  final double? fallbackCenterLon;
  final double? fallbackCenterLat;
  final VoidCallback? onTap;
  final VoidCallback? onExpandFullMap;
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
  bool _showFinishFlag = false;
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

  @override
  void didUpdateWidget(covariant RouteCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      _speedProfile = RouteGeometrySimplifier.computeNormalizedSpeedProfile(
        widget.points,
      );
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
      } else if (!widget.followLatestPoint && _lastLayoutSize != null) {
        _viewport = DarkMapViewport.fitRoute(
          points: widget.points,
          canvasSize: _lastLayoutSize!,
          fallbackLon: widget.fallbackCenterLon,
          fallbackLat: widget.fallbackCenterLat,
        );
      }
    } else if ((oldWidget.fallbackCenterLon != widget.fallbackCenterLon ||
            oldWidget.fallbackCenterLat != widget.fallbackCenterLat) &&
        widget.points.isEmpty &&
        !_userPannedAway &&
        widget.fallbackCenterLon != null &&
        widget.fallbackCenterLat != null) {
      _viewport = (_viewport ?? DarkMapViewport.fallbackIndonesia).copyWith(
        centerLon: widget.fallbackCenterLon,
        centerLat: widget.fallbackCenterLat,
      );
    }
  }

  void _cycleMapMode() {
    setState(() {
      final List<DarkMapMode> modes = DarkMapMode.values;
      _mapMode = modes[(_mapMode.index + 1) % modes.length];
    });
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
        _viewport = DarkMapViewport.fitRoute(
          points: widget.points,
          canvasSize: _lastLayoutSize!,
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
              backgroundColor: AppColors.surface,
              lineColor: AppColors.info,
              lineWidth: 3.0,
            );

        final bool hasRoute = widget.points.length >= 2;
        final bool hasSingleFix =
            widget.points.length == 1 && widget.points.first.length >= 2;
        final bool hasFallbackCoords = widget.fallbackCenterLon != null &&
            widget.fallbackCenterLat != null;

        Widget content;

        if (!hasRoute &&
            !hasSingleFix &&
            !hasFallbackCoords &&
            !widget.showPreviewWhenEmpty &&
            !widget.interactive) {
          content = ColoredBox(
            color: overlay.backgroundColor,
            child: const Center(
              child: OdoEmptyState(
                stateKey: 'offline_map',
                compact: true,
                overrideTitle: 'Rute belum terekam',
                overrideBody:
                    'Koordinat GPS akan digambar otomatis saat bergerak.',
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
                _viewport ??= DarkMapViewport.fitRoute(
                  points: widget.points,
                  canvasSize: canvasSize,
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
                    // LAYER 1 (RepaintBoundary): Base Dark Map Tiles & Obsidian Grid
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

                    // LAYER 2 (RepaintBoundary): Vector Route Polyline, Heatmap, & Markers
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _DarkRouteOverlayPainter(
                          points: widget.points,
                          speedProfile: _speedProfile,
                          viewport: activeViewport,
                          mapMode: _mapMode,
                          overlayStyle: overlay,
                          emphasizeFinish: _showFinishFlag,
                          headingDeg: widget.headingDeg,
                          activeProgressFraction: widget.activeProgressFraction,
                          showPreviewSpline:
                              !hasRoute && widget.showPreviewWhenEmpty,
                        ),
                      ),
                    ),

                    // HUD Badge Kiri Bawah untuk Sparkline Non-Interaktif
                    if (!widget.interactive && widget.showPreviewWhenEmpty)
                      Positioned(
                        left: 10.0,
                        bottom: 8.0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 3.0,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.alpha(AppColors.background, 0.78),
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(color: AppColors.subtleBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 6.0,
                                height: 6.0,
                                decoration: BoxDecoration(
                                  color: hasRoute
                                      ? AppColors.active
                                      : AppColors.info,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5.0),
                              Text(
                                hasRoute ? 'Peta Gelap' : 'Siap merekam',
                                style: AppTypography.labelSmall.copyWith(
                                  color: AppColors.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Kontrol Peta Interaktif
                    if (widget.interactive) ...<Widget>[
                      Positioned(
                        top: 8.0,
                        left: 10.0,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: _cycleMapMode,
                            borderRadius: AppRadius.pillBorder,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10.0,
                                vertical: 5.0,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    AppColors.alpha(AppColors.background, 0.88),
                                borderRadius: AppRadius.pillBorder,
                                border:
                                    Border.all(color: AppColors.subtleBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  OdoSvgIcon(
                                    _showFinishFlag
                                        ? AssetRegistry.mapFlag
                                        : AssetRegistry.mapLayers,
                                    size: 14.0,
                                    color: _mapMode == DarkMapMode.speedHeatmap
                                        ? AppColors.accent
                                        : AppColors.active,
                                  ),
                                  const SizedBox(width: 6.0),
                                  Text(
                                    '${_mapMode.label} • Z${activeViewport.integerZoom}',
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.text,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 2.0,
                        right: 4.0,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapLayers,
                              tooltip: 'Ganti mode peta gelap',
                              onTap: _cycleMapMode,
                            ),
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapFlag,
                              tooltip: 'Sorot titik finis',
                              active: _showFinishFlag,
                              onTap: () => setState(
                                () => _showFinishFlag = !_showFinishFlag,
                              ),
                            ),
                            if (widget.onExpandFullMap != null)
                              _MapMiniControl(
                                iconAsset: AssetRegistry.mapCanvas,
                                tooltip: 'Buka peta layar penuh',
                                onTap: widget.onExpandFullMap!,
                              ),
                          ],
                        ),
                      ),
                      Positioned(
                        bottom: 2.0,
                        right: 4.0,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapZoomOut,
                              tooltip: 'Perkecil peta',
                              onTap: () => _zoomBy(-0.75),
                            ),
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapZoomIn,
                              tooltip: 'Perbesar peta',
                              onTap: () => _zoomBy(0.75),
                            ),
                            _MapMiniControl(
                              iconAsset: AssetRegistry.mapCompass,
                              tooltip: 'Pusatkan kembali rute',
                              active: _userPannedAway,
                              onTap: _recenterCamera,
                            ),
                          ],
                        ),
                      ),
                      // Attribution mini badge (OpenStreetMap) di pojok kiri bawah
                      if (_mapMode != DarkMapMode.offlineTachGrid &&
                          _mapMode != DarkMapMode.amoledPitchBlack)
                        Positioned(
                          left: 10.0,
                          bottom: 8.0,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6.0,
                                vertical: 2.0,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    AppColors.alpha(AppColors.background, 0.72),
                                borderRadius: BorderRadius.circular(6.0),
                              ),
                              child: Text(
                                '© OpenStreetMap',
                                style: AppTypography.labelSmall.copyWith(
                                  fontSize: 9.5,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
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
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Center(
              child: Container(
                width: 36.0,
                height: 36.0,
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.primary
                      : AppColors.alpha(AppColors.background, 0.86),
                  borderRadius: AppRadius.smallBorder,
                  border: Border.all(color: AppColors.subtleBorder),
                ),
                child: Center(
                  child: OdoSvgIcon(
                    iconAsset,
                    size: 18.0,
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

/// Painter Layer 1: Merender ubin peta gelap OpenStreetMap + Dark-Mode LUT + Mipmap Fallback + Grid Takometer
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
    final Color bgColor = mapMode == DarkMapMode.amoledPitchBlack
        ? const Color(0xFF000000)
        : AppColors.background;
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    final bool renderSlippyTiles =
        mapMode == DarkMapMode.minimalistDark ||
            mapMode == DarkMapMode.speedHeatmap;

    bool allTilesReady = false;
    if (renderSlippyTiles) {
      allTilesReady = _drawSlippyDarkTiles(canvas, size);
    }

    // Gambar grid vektor takometer halus bila mode offline/AMOLED atau saat tile sedang dimuat
    if (!renderSlippyTiles || !allTilesReady) {
      _drawMinimalistRadarGrid(
        canvas,
        size,
        opacity: renderSlippyTiles ? 0.35 : 0.72,
      );
    }

    // Vignette radial halus di tepi kanvas agar menyatu dengan panel kaca MOTO ODO
    final Paint vignettePaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width / 2.0, size.height / 2.0),
        math.max(size.width, size.height) * 0.75,
        <Color>[
          Colors.transparent,
          AppColors.alpha(bgColor, 0.52),
        ],
        <double>[0.62, 1.0],
      );
    canvas.drawRect(Offset.zero & size, vignettePaint);
  }

  bool _drawSlippyDarkTiles(Canvas canvas, Size size) {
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

    final Paint tilePaint = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = DarkMapTileProvider.obsidianTileColorFilter;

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
        // Sedikit overlap 0.4px untuk mencegah celah sub-piksel antar ubin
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

  void _drawMinimalistRadarGrid(
    Canvas canvas,
    Size size, {
    required double opacity,
  }) {
    final Paint gridPaint = Paint()
      ..color = AppColors.alpha(AppColors.mapGridLine, opacity)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const double spacing = 44.0;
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

    // Lingkaran radar konsentris halus di tengah kanvas
    final Offset center = Offset(size.width / 2.0, size.height / 2.0);
    final Paint ringPaint = Paint()
      ..color = AppColors.alpha(AppColors.active, opacity * 0.14)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    final double minDim = math.min(size.width, size.height);
    canvas.drawCircle(center, minDim * 0.24, ringPaint);
    canvas.drawCircle(center, minDim * 0.44, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _DarkBaseMapPainter oldDelegate) {
    return oldDelegate.viewport != viewport || oldDelegate.mapMode != mapMode;
  }
}

/// Painter Layer 2: Merender Polyline Rute Neon, Glow, Speed Heatmap, dan Marker GPS
class _DarkRouteOverlayPainter extends CustomPainter {
  const _DarkRouteOverlayPainter({
    required this.points,
    required this.speedProfile,
    required this.viewport,
    required this.mapMode,
    required this.overlayStyle,
    required this.emphasizeFinish,
    required this.showPreviewSpline,
    this.headingDeg,
    this.activeProgressFraction,
  });

  final List<List<double>> points;
  final List<double> speedProfile;
  final DarkMapViewport viewport;
  final DarkMapMode mapMode;
  final RouteOverlayStyle overlayStyle;
  final bool emphasizeFinish;
  final bool showPreviewSpline;
  final double? headingDeg;
  final double? activeProgressFraction;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) {
      if (showPreviewSpline) {
        _drawStandbyPreviewSpline(canvas, size);
      }
      return;
    }

    final List<Offset> rawScreenPoints = <Offset>[];
    for (final List<double> pt in points) {
      if (pt.length < 2) continue;
      rawScreenPoints.add(viewport.projectToScreen(pt[0], pt[1], size));
    }

    if (rawScreenPoints.isEmpty) return;

    if (rawScreenPoints.length == 1) {
      _drawCurrentPositionMarker(
        canvas,
        rawScreenPoints.first,
        headingDeg: headingDeg,
      );
      return;
    }

    if (mapMode == DarkMapMode.speedHeatmap &&
        speedProfile.length == rawScreenPoints.length - 1) {
      _drawSpeedHeatmapPolyline(canvas, rawScreenPoints);
    } else {
      final List<Offset> simplified =
          RouteGeometrySimplifier.simplifyScreenPoints(
        rawScreenPoints,
        epsilonPx: 1.1,
      );
      _drawNeonGlowPolyline(canvas, simplified);
    }

    // Gambar titik awal & titik akhir / posisi motor saat ini
    final Offset start = rawScreenPoints.first;
    final Offset end = rawScreenPoints.last;
    final Color bgRing = mapMode == DarkMapMode.amoledPitchBlack
        ? Colors.black
        : AppColors.background;

    final Paint borderPaint = Paint()
      ..color = bgRing
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    // Titik Start
    canvas.drawCircle(start, 5.5, Paint()..color = AppColors.active);
    canvas.drawCircle(start, 5.5, borderPaint);
    canvas.drawCircle(start, 2.0, Paint()..color = AppColors.text);

    // Titik Scrubber Replay (jika sedang di-scrub di TripDetailSheet)
    if (activeProgressFraction != null && rawScreenPoints.length >= 2) {
      final double clamped = activeProgressFraction!.clamp(0.0, 1.0);
      final double exactIdx = clamped * (rawScreenPoints.length - 1);
      final int lower = exactIdx.floor().clamp(0, rawScreenPoints.length - 1);
      final int upper = exactIdx.ceil().clamp(0, rawScreenPoints.length - 1);
      final double t = exactIdx - lower;
      final Offset scrubPos =
          Offset.lerp(rawScreenPoints[lower], rawScreenPoints[upper], t) ??
              end;

      // Halo glow pada titik scrubber
      canvas.drawCircle(
        scrubPos,
        13.0,
        Paint()..color = AppColors.alpha(AppColors.accent, 0.26),
      );
      canvas.drawCircle(scrubPos, 6.5, Paint()..color = AppColors.accent);
      canvas.drawCircle(scrubPos, 6.5, borderPaint);
      canvas.drawCircle(scrubPos, 2.4, Paint()..color = AppColors.text);
    }

    // Titik Akhir / Live Heading Arrow
    if (headingDeg != null) {
      _drawCurrentPositionMarker(canvas, end, headingDeg: headingDeg);
    } else {
      final Color finishColor =
          emphasizeFinish ? AppColors.accent : AppColors.info;
      final double finishRadius = emphasizeFinish ? 6.8 : 5.6;
      canvas.drawCircle(
        end,
        finishRadius + 4.0,
        Paint()..color = AppColors.alpha(finishColor, 0.22),
      );
      canvas.drawCircle(end, finishRadius, Paint()..color = finishColor);
      canvas.drawCircle(end, finishRadius, borderPaint);
      canvas.drawCircle(end, 2.0, Paint()..color = AppColors.text);
    }
  }

  void _drawNeonGlowPolyline(Canvas canvas, List<Offset> pts) {
    if (pts.length < 2) return;
    final Path path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final Color primaryColor = mapMode == DarkMapMode.amoledPitchBlack
        ? AppColors.active
        : overlayStyle.lineColor;

    // Outer Neon Halo
    final Paint glowPaint = Paint()
      ..color = AppColors.alpha(primaryColor, 0.28)
      ..strokeWidth = overlayStyle.lineWidth + 5.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
    canvas.drawPath(path, glowPaint);

    // Core Crisp Vector Line
    final Paint corePaint = Paint()
      ..color = primaryColor
      ..strokeWidth = overlayStyle.lineWidth + 0.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, corePaint);

    // Waypoint Nodes
    if (pts.length >= 5) {
      final int step = math.max(1, pts.length ~/ 5);
      final Paint nodeFill = Paint()..color = primaryColor;
      final Paint nodeCore = Paint()..color = AppColors.background;
      for (int i = step; i < pts.length - 1; i += step) {
        canvas.drawCircle(pts[i], 3.2, nodeFill);
        canvas.drawCircle(pts[i], 1.4, nodeCore);
      }
    }
  }

  void _drawSpeedHeatmapPolyline(Canvas canvas, List<Offset> pts) {
    final Paint segPaint = Paint()
      ..strokeWidth = overlayStyle.lineWidth + 1.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < pts.length - 1; i++) {
      final double norm =
          i < speedProfile.length ? speedProfile[i] : 0.5;
      final Color segColor = _heatmapColorForSpeed(norm);
      segPaint.color = segColor;
      canvas.drawLine(pts[i], pts[i + 1], segPaint);
    }
  }

  Color _heatmapColorForSpeed(double t) {
    if (t < 0.5) {
      return Color.lerp(AppColors.info, AppColors.active, t * 2.0) ??
          AppColors.active;
    }
    return Color.lerp(AppColors.active, AppColors.accent, (t - 0.5) * 2.0) ??
        AppColors.accent;
  }

  void _drawCurrentPositionMarker(
    Canvas canvas,
    Offset pos, {
    double? headingDeg,
  }) {
    // Radar pulse halo
    canvas.drawCircle(
      pos,
      15.0,
      Paint()..color = AppColors.alpha(AppColors.active, 0.20),
    );
    canvas.drawCircle(
      pos,
      9.0,
      Paint()..color = AppColors.alpha(AppColors.active, 0.35),
    );

    if (headingDeg != null && headingDeg.isFinite) {
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(headingDeg * math.pi / 180.0);
      final Path arrow = Path()
        ..moveTo(0.0, -9.5)
        ..lineTo(6.2, 6.5)
        ..lineTo(0.0, 3.2)
        ..lineTo(-6.2, 6.5)
        ..close();
      canvas.drawPath(arrow, Paint()..color = AppColors.active);
      canvas.drawPath(
        arrow,
        Paint()
          ..color = AppColors.background
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      canvas.restore();
    } else {
      canvas.drawCircle(pos, 5.8, Paint()..color = AppColors.active);
      canvas.drawCircle(pos, 2.2, Paint()..color = AppColors.text);
    }
  }

  void _drawStandbyPreviewSpline(Canvas canvas, Size size) {
    final List<Offset> sample = <Offset>[
      Offset(size.width * 0.16, size.height * 0.76),
      Offset(size.width * 0.35, size.height * 0.56),
      Offset(size.width * 0.54, size.height * 0.64),
      Offset(size.width * 0.72, size.height * 0.40),
      Offset(size.width * 0.85, size.height * 0.26),
    ];
    _drawNeonGlowPolyline(canvas, sample);
    canvas.drawCircle(sample.first, 4.5, Paint()..color = AppColors.active);
    canvas.drawCircle(sample.last, 4.5, Paint()..color = AppColors.info);
  }

  @override
  bool shouldRepaint(covariant _DarkRouteOverlayPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.viewport != viewport ||
        oldDelegate.mapMode != mapMode ||
        oldDelegate.emphasizeFinish != emphasizeFinish ||
        oldDelegate.headingDeg != headingDeg ||
        oldDelegate.activeProgressFraction != activeProgressFraction;
  }
}
