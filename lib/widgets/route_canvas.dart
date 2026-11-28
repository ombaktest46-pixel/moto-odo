import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/asset_registry.dart';
import '../theme/app_theme.dart';
import 'odo_empty_state.dart';
import 'odo_svg_icon.dart';

enum RouteLayerMode {
  tachGrid,
  minimal,
  highContrast,
}

class RouteCanvas extends StatefulWidget {
  const RouteCanvas({
    super.key,
    required this.points,
    this.height = AppLayout.mapCardHeight,
    this.interactive = false,
    this.showPreviewWhenEmpty = false,
    this.initialLayer = RouteLayerMode.tachGrid,
    this.onTap,
    this.borderRadius,
  });

  final List<List<double>> points;
  final double height;
  final bool interactive;
  final bool showPreviewWhenEmpty;
  final RouteLayerMode initialLayer;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  @override
  State<RouteCanvas> createState() => _RouteCanvasState();
}

class _RouteCanvasState extends State<RouteCanvas> {
  late RouteLayerMode _layerMode;
  double _zoom = 1.0;
  Offset _pan = Offset.zero;
  bool _showFinishFlag = false;

  @override
  void initState() {
    super.initState();
    _layerMode = widget.initialLayer;
  }

  @override
  void didUpdateWidget(covariant RouteCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLayer != widget.initialLayer) {
      _layerMode = widget.initialLayer;
    }
    if (oldWidget.points != widget.points) {
      _zoom = 1.0;
      _pan = Offset.zero;
    }
  }

  void _cycleLayer() {
    setState(() {
      final List<RouteLayerMode> values = RouteLayerMode.values;
      _layerMode = values[(_layerMode.index + 1) % values.length];
    });
  }

  void _zoomBy(double delta) {
    setState(() {
      _zoom = (_zoom + delta).clamp(0.75, 3.0);
    });
  }

  void _resetCompass() {
    setState(() {
      _zoom = 1.0;
      _pan = Offset.zero;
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
        Widget content;

        if (!hasRoute && widget.showPreviewWhenEmpty) {
          content = Stack(
            fit: StackFit.expand,
            children: <Widget>[
              SvgPicture.asset(
                AssetRegistry.mapRoutePreviewSvg,
                fit: BoxFit.cover,
              ),
              Positioned(
                left: 10.0,
                bottom: 8.0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8.0,
                    vertical: 3.0,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.alpha(AppColors.background, 0.72),
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    'Siap merekam',
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.secondary,
                    ),
                  ),
                ),
              ),
            ],
          );
        } else if (!hasRoute) {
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
          content = GestureDetector(
            onScaleUpdate: widget.interactive
                ? (ScaleUpdateDetails details) {
                    setState(() {
                      if ((details.scale - 1.0).abs() > 0.02) {
                        _zoom = (_zoom * details.scale).clamp(0.75, 3.0);
                      }
                      _pan += details.focalPointDelta;
                    });
                  }
                : null,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _RouteCanvasPainter(
                      points: widget.points,
                      overlayStyle: overlay,
                      layerMode: _layerMode,
                      zoom: _zoom,
                      pan: _pan,
                      emphasizeFinish: _showFinishFlag,
                    ),
                  ),
                ),
                if (widget.interactive) ...<Widget>[
                  Positioned(
                    top: 8.0,
                    left: 10.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10.0,
                        vertical: 5.0,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.alpha(AppColors.background, 0.85),
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(color: AppColors.subtleBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          OdoSvgIcon(
                            _showFinishFlag
                                ? AssetRegistry.mapFlag
                                : AssetRegistry.trackPin,
                            size: 14.0,
                            color: _showFinishFlag
                                ? AppColors.accent
                                : AppColors.active,
                          ),
                          const SizedBox(width: 6.0),
                          Text(
                            _layerLabel(_layerMode),
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.text,
                            ),
                          ),
                        ],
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
                          tooltip: 'Ganti layer kanvas',
                          onTap: _cycleLayer,
                        ),
                        _MapMiniControl(
                          iconAsset: AssetRegistry.mapFlag,
                          tooltip: 'Tandai titik finis',
                          active: _showFinishFlag,
                          onTap: () => setState(
                            () => _showFinishFlag = !_showFinishFlag,
                          ),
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
                          tooltip: 'Perkecil rute',
                          onTap: () => _zoomBy(-0.25),
                        ),
                        _MapMiniControl(
                          iconAsset: AssetRegistry.mapZoomIn,
                          tooltip: 'Perbesar rute',
                          onTap: () => _zoomBy(0.25),
                        ),
                        _MapMiniControl(
                          iconAsset: AssetRegistry.mapCompass,
                          tooltip: 'Reset orientasi utara',
                          onTap: _resetCompass,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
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

  String _layerLabel(RouteLayerMode mode) {
    switch (mode) {
      case RouteLayerMode.tachGrid:
        return 'Kanvas Takometer';
      case RouteLayerMode.minimal:
        return 'Minimalis Offline';
      case RouteLayerMode.highContrast:
        return 'Kontras Tinggi';
    }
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
                      : AppColors.alpha(AppColors.background, 0.84),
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

class _RouteCanvasPainter extends CustomPainter {
  const _RouteCanvasPainter({
    required this.points,
    required this.overlayStyle,
    required this.layerMode,
    required this.zoom,
    required this.pan,
    required this.emphasizeFinish,
  });

  final List<List<double>> points;
  final RouteOverlayStyle overlayStyle;
  final RouteLayerMode layerMode;
  final double zoom;
  final Offset pan;
  final bool emphasizeFinish;

  @override
  void paint(Canvas canvas, Size size) {
    final Color bgColor = layerMode == RouteLayerMode.highContrast
        ? AppColors.background
        : overlayStyle.backgroundColor;
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    if (layerMode != RouteLayerMode.minimal) {
      final Paint gridPaint = Paint()
        ..color = layerMode == RouteLayerMode.highContrast
            ? AppColors.alpha(AppColors.muted, 0.25)
            : AppColors.mapGridLine
        ..strokeWidth = 1.0;

      const int cols = 7;
      const int rows = 5;
      for (int i = 0; i <= cols; i++) {
        final double xTop = (size.width / cols) * i - 16.0;
        final double xBottom = xTop + 28.0;
        canvas.drawLine(
          Offset(xTop, 0.0),
          Offset(xBottom, size.height),
          gridPaint,
        );
      }
      for (int j = 1; j <= rows; j++) {
        final double yLeft = (size.height / (rows + 1)) * j - 6.0;
        final double yRight = yLeft + 12.0;
        canvas.drawLine(
          Offset(0.0, yLeft),
          Offset(size.width, yRight),
          gridPaint,
        );
      }
    }

    if (points.length < 2) return;

    final List<Offset> projected = <Offset>[];
    double minX = double.infinity;
    double maxX = -double.infinity;
    double minY = double.infinity;
    double maxY = -double.infinity;

    for (final List<double> pt in points) {
      if (pt.length < 2) continue;
      final double lonRad = pt[0] * math.pi / 180.0;
      final double latClamped = pt[1].clamp(-85.0, 85.0) * math.pi / 180.0;
      final double mercY = math.log(math.tan(math.pi / 4.0 + latClamped / 2.0));
      projected.add(Offset(lonRad, mercY));
      if (lonRad < minX) minX = lonRad;
      if (lonRad > maxX) maxX = lonRad;
      if (mercY < minY) minY = mercY;
      if (mercY > maxY) maxY = mercY;
    }

    if (projected.length < 2) return;

    const double pad = 16.0;
    final double availW = math.max(16.0, size.width - pad * 2.0);
    final double availH = math.max(16.0, size.height - pad * 2.0);
    final double spanX = math.max(maxX - minX, 1e-7);
    final double spanY = math.max(maxY - minY, 1e-7);
    final double baseScale = math.min(availW / spanX, availH / spanY) * zoom;
    final double cx = (minX + maxX) / 2.0;
    final double cy = (minY + maxY) / 2.0;

    final List<Offset> screenPoints = projected.map((Offset p) {
      final double sx = size.width / 2.0 + (p.dx - cx) * baseScale + pan.dx;
      final double sy = size.height / 2.0 - (p.dy - cy) * baseScale + pan.dy;
      return Offset(sx, sy);
    }).toList(growable: false);

    final Path path = Path()
      ..moveTo(screenPoints.first.dx, screenPoints.first.dy);
    for (int i = 1; i < screenPoints.length; i++) {
      path.lineTo(screenPoints[i].dx, screenPoints[i].dy);
    }

    final Color lineColor = layerMode == RouteLayerMode.highContrast
        ? AppColors.active
        : overlayStyle.lineColor;

    final Paint routePaint = Paint()
      ..color = lineColor
      ..strokeWidth = overlayStyle.lineWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, routePaint);

    if (screenPoints.length >= 4) {
      final int step = math.max(1, screenPoints.length ~/ 5);
      final Paint nodePaint = Paint()..color = lineColor;
      final Paint nodeCenterPaint = Paint()..color = bgColor;
      for (int i = step; i < screenPoints.length - 1; i += step) {
        canvas.drawCircle(screenPoints[i], 3.0, nodePaint);
        canvas.drawCircle(screenPoints[i], 1.3, nodeCenterPaint);
      }
    }

    final Offset start = screenPoints.first;
    final Offset end = screenPoints.last;
    final Paint markerBorder = Paint()
      ..color = bgColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    canvas.drawCircle(start, 5.5, Paint()..color = AppColors.active);
    canvas.drawCircle(start, 5.5, markerBorder);
    canvas.drawCircle(start, 2.0, Paint()..color = AppColors.text);

    final Color finishColor = emphasizeFinish ? AppColors.accent : AppColors.info;
    final double finishRadius = emphasizeFinish ? 6.5 : 5.5;
    canvas.drawCircle(end, finishRadius, Paint()..color = finishColor);
    canvas.drawCircle(end, finishRadius, markerBorder);
    canvas.drawCircle(end, 2.0, Paint()..color = AppColors.text);
  }

  @override
  bool shouldRepaint(covariant _RouteCanvasPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.layerMode != layerMode ||
        oldDelegate.zoom != zoom ||
        oldDelegate.pan != pan ||
        oldDelegate.emphasizeFinish != emphasizeFinish ||
        oldDelegate.overlayStyle.lineColor != overlayStyle.lineColor;
  }
}
