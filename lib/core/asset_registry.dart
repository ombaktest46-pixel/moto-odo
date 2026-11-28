import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class IconCatalogEntry {
  const IconCatalogEntry({
    required this.name,
    required this.category,
    required this.assetPath,
    required this.androidDrawable,
    this.defaultColor,
  });

  final String name;
  final String category;
  final String assetPath;
  final String androidDrawable;
  final Color? defaultColor;

  factory IconCatalogEntry.fromJson(Map<String, dynamic> json) {
    final String? hex = json['color'] as String?;
    Color? parsedColor;
    if (hex != null && hex.startsWith('#') && hex.length == 7) {
      parsedColor = Color(int.parse('FF${hex.substring(1)}', radix: 16));
    }
    final String rawSvg = json['svg'] as String? ?? '';
    return IconCatalogEntry(
      name: json['name'] as String? ?? '',
      category: json['category'] as String? ?? '',
      assetPath: rawSvg.startsWith('assets/') ? rawSvg : 'assets/$rawSvg',
      androidDrawable: json['android'] as String? ?? '',
      defaultColor: parsedColor,
    );
  }
}

class EmptyStateCopy {
  const EmptyStateCopy({
    required this.key,
    required this.title,
    required this.body,
    this.action,
  });

  final String key;
  final String title;
  final String body;
  final String? action;
}

class RouteOverlayStyle {
  const RouteOverlayStyle({
    required this.backgroundColor,
    required this.lineColor,
    required this.lineWidth,
  });

  final Color backgroundColor;
  final Color lineColor;
  final double lineWidth;
}

class AssetRegistry {
  AssetRegistry._();

  static const String manifestJson = 'assets/manifest.json';
  static const String colorsJson = 'assets/design-tokens/colors.json';
  static const String tokensJson = 'assets/design-tokens/tokens.json';

  static const String illustrationSplash = 'assets/illustrations/splash.webp';
  static const String illustrationDashboard = 'assets/illustrations/dashboard.webp';
  static const String illustrationHistory = 'assets/illustrations/history.webp';
  static const String illustrationStatistics = 'assets/illustrations/statistics.webp';
  static const String illustrationSettings = 'assets/illustrations/settings.webp';

  static const List<String> allIllustrations = <String>[
    illustrationSplash,
    illustrationDashboard,
    illustrationHistory,
    illustrationStatistics,
    illustrationSettings,
  ];

  static const String brandLogo = 'assets/branding/logo.svg';
  static const String brandLogoMonochrome = 'assets/branding/logo_monochrome.svg';
  static const String brandWordmarkHorizontal = 'assets/branding/wordmark_horizontal.svg';
  static const String brandAppIcon = 'assets/branding/app_icon.svg';
  static const String brandAdaptiveForeground = 'assets/branding/adaptive_foreground.svg';
  static const String brandAdaptiveBackground = 'assets/branding/adaptive_background.svg';

  static const List<String> allBranding = <String>[
    brandLogo,
    brandLogoMonochrome,
    brandWordmarkHorizontal,
    brandAppIcon,
    brandAdaptiveForeground,
    brandAdaptiveBackground,
  ];

  static const String lottieSplashPulse = 'assets/animations/splash_pulse.json';
  static const String lottieCockpitRadar = 'assets/animations/cockpit_radar.json';

  static const String iconsIndexJson = 'assets/icons/index.json';

  static const String navHome = 'assets/icons/navigation/home.svg';
  static const String navHistory = 'assets/icons/navigation/history.svg';
  static const String navStatistics = 'assets/icons/navigation/statistics.svg';
  static const String navSettings = 'assets/icons/navigation/settings.svg';
  static const String navGrid = 'assets/icons/navigation/grid.svg';
  static const String navBack = 'assets/icons/navigation/back.svg';

  static const String maintOil = 'assets/icons/maintenance/oil.svg';
  static const String maintBrake = 'assets/icons/maintenance/brake.svg';
  static const String maintWheel = 'assets/icons/maintenance/wheel.svg';
  static const String maintService = 'assets/icons/maintenance/service.svg';
  static const String maintBattery = 'assets/icons/maintenance/battery.svg';
  static const String maintEngine = 'assets/icons/maintenance/engine.svg';
  static const String maintChain = 'assets/icons/maintenance/chain.svg';
  static const String maintCoolant = 'assets/icons/maintenance/coolant.svg';
  static const String maintTirePressure = 'assets/icons/maintenance/tire_pressure.svg';
  static const String maintSparkPlug = 'assets/icons/maintenance/spark_plug.svg';
  static const String maintCvtBelt = 'assets/icons/maintenance/cvt_belt.svg';
  static const String maintHelmet = 'assets/icons/maintenance/helmet.svg';

  static const String trackOdometer = 'assets/icons/tracking/odometer.svg';
  static const String trackGps = 'assets/icons/tracking/gps.svg';
  static const String trackGpsOff = 'assets/icons/tracking/gps_off.svg';
  static const String trackRoute = 'assets/icons/tracking/route.svg';
  static const String trackPin = 'assets/icons/tracking/pin.svg';
  static const String trackNavigate = 'assets/icons/tracking/navigate.svg';
  static const String trackPlay = 'assets/icons/tracking/play.svg';
  static const String trackPause = 'assets/icons/tracking/pause.svg';
  static const String trackStop = 'assets/icons/tracking/stop.svg';
  static const String trackWeather = 'assets/icons/tracking/weather.svg';

  static const String mapCanvas = 'assets/icons/map/map.svg';
  static const String mapLayers = 'assets/icons/map/layers.svg';
  static const String mapZoomIn = 'assets/icons/map/zoom_in.svg';
  static const String mapZoomOut = 'assets/icons/map/zoom_out.svg';
  static const String mapCompass = 'assets/icons/map/compass.svg';
  static const String mapFlag = 'assets/icons/map/flag.svg';
  static const String mapGpx = 'assets/icons/map/gpx.svg';

  static const String fuelPump = 'assets/icons/fuel/pump.svg';
  static const String fuelDrop = 'assets/icons/fuel/drop.svg';
  static const String fuelEfficiency = 'assets/icons/fuel/efficiency.svg';
  static const String fuelWallet = 'assets/icons/fuel/wallet.svg';
  static const String fuelReceipt = 'assets/icons/fuel/receipt.svg';
  static const String fuelCalculator = 'assets/icons/fuel/calculator.svg';

  static const String statDistance = 'assets/icons/statistics/distance.svg';
  static const String statTrend = 'assets/icons/statistics/trend.svg';
  static const String statClock = 'assets/icons/statistics/clock.svg';
  static const String statSpeed = 'assets/icons/statistics/speed.svg';
  static const String statPie = 'assets/icons/statistics/pie.svg';
  static const String statCalendar = 'assets/icons/statistics/calendar.svg';

  static const String genChevron = 'assets/icons/general/chevron.svg';
  static const String genMoon = 'assets/icons/general/moon.svg';
  static const String genSun = 'assets/icons/general/sun.svg';
  static const String genBackup = 'assets/icons/general/backup.svg';
  static const String genInfo = 'assets/icons/general/info.svg';
  static const String genNotification = 'assets/icons/general/notification.svg';
  static const String genSearch = 'assets/icons/general/search.svg';
  static const String genAdd = 'assets/icons/general/add.svg';
  static const String genEdit = 'assets/icons/general/edit.svg';
  static const String genDelete = 'assets/icons/general/delete.svg';
  static const String genDownload = 'assets/icons/general/download.svg';
  static const String genUpload = 'assets/icons/general/upload.svg';
  static const String genExport = 'assets/icons/general/export.svg';
  static const String genShare = 'assets/icons/general/share.svg';
  static const String genCheck = 'assets/icons/general/check.svg';
  static const String genClose = 'assets/icons/general/close.svg';

  static const List<String> allIcons = <String>[
    navHome,
    navHistory,
    navStatistics,
    navSettings,
    navGrid,
    navBack,
    maintOil,
    maintBrake,
    maintWheel,
    maintService,
    maintBattery,
    maintEngine,
    maintChain,
    maintCoolant,
    maintTirePressure,
    maintSparkPlug,
    maintCvtBelt,
    maintHelmet,
    trackOdometer,
    trackGps,
    trackGpsOff,
    trackRoute,
    trackPin,
    trackNavigate,
    trackPlay,
    trackPause,
    trackStop,
    trackWeather,
    mapCanvas,
    mapLayers,
    mapZoomIn,
    mapZoomOut,
    mapCompass,
    mapFlag,
    mapGpx,
    fuelPump,
    fuelDrop,
    fuelEfficiency,
    fuelWallet,
    fuelReceipt,
    fuelCalculator,
    statDistance,
    statTrend,
    statClock,
    statSpeed,
    statPie,
    statCalendar,
    genChevron,
    genMoon,
    genSun,
    genBackup,
    genInfo,
    genNotification,
    genSearch,
    genAdd,
    genEdit,
    genDelete,
    genDownload,
    genUpload,
    genExport,
    genShare,
    genCheck,
    genClose,
  ];

  static const String emptyCopyJson = 'assets/empty-states/copy-id.json';
  static const String emptyNoTrips = 'assets/empty-states/no_trips.svg';
  static const String emptyNoStatistics = 'assets/empty-states/no_statistics.svg';
  static const String emptyGpsUnavailable = 'assets/empty-states/gps_unavailable.svg';
  static const String emptyNoFuelLogs = 'assets/empty-states/no_fuel_logs.svg';
  static const String emptyNoMaintenance = 'assets/empty-states/no_maintenance.svg';
  static const String emptyOfflineMap = 'assets/empty-states/offline_map.svg';

  static const Map<String, String> emptyStateSvgByKey = <String, String>{
    'no_trips': emptyNoTrips,
    'no_statistics': emptyNoStatistics,
    'gps_unavailable': emptyGpsUnavailable,
    'no_fuel_logs': emptyNoFuelLogs,
    'no_maintenance': emptyNoMaintenance,
    'offline_map': emptyOfflineMap,
  };

  static const String mapRouteOverlayJson = 'assets/map-style/maplibre-route-overlay.json';
  static const String mapRoutePreviewSvg = 'assets/map-style/route-preview.svg';

  static const String fontOflInter = 'assets/typography/OFL-Inter.txt';
  static const String fontOflManrope = 'assets/typography/OFL-Manrope.txt';

  static List<IconCatalogEntry>? _cachedIcons;
  static Map<String, EmptyStateCopy>? _cachedEmptyCopy;
  static RouteOverlayStyle? _cachedRouteStyle;
  static Map<String, dynamic>? _cachedManifest;
  static Map<String, Color>? _cachedPalette;
  static Map<String, dynamic>? _cachedTokens;

  static Future<List<IconCatalogEntry>> loadIconCatalog() async {
    if (_cachedIcons != null) return _cachedIcons!;
    final String raw = await rootBundle.loadString(iconsIndexJson);
    final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
    _cachedIcons = decoded
        .whereType<Map<String, dynamic>>()
        .map(IconCatalogEntry.fromJson)
        .toList(growable: false);
    return _cachedIcons!;
  }

  static Future<Map<String, EmptyStateCopy>> loadEmptyStateCopy() async {
    if (_cachedEmptyCopy != null) return _cachedEmptyCopy!;
    final String raw = await rootBundle.loadString(emptyCopyJson);
    final Map<String, dynamic> decoded = jsonDecode(raw) as Map<String, dynamic>;
    final Map<String, EmptyStateCopy> map = <String, EmptyStateCopy>{};
    decoded.forEach((String key, dynamic value) {
      if (value is Map<String, dynamic>) {
        map[key] = EmptyStateCopy(
          key: key,
          title: value['title'] as String? ?? '',
          body: value['body'] as String? ?? '',
          action: value['action'] as String?,
        );
      }
    });
    _cachedEmptyCopy = map;
    return map;
  }

  static Future<RouteOverlayStyle> loadRouteOverlayStyle() async {
    if (_cachedRouteStyle != null) return _cachedRouteStyle!;
    try {
      final String raw = await rootBundle.loadString(mapRouteOverlayJson);
      final Map<String, dynamic> decoded = jsonDecode(raw) as Map<String, dynamic>;
      final List<dynamic> layers = decoded['layers'] as List<dynamic>? ?? <dynamic>[];
      Color bg = const Color(0xFF0F1A1A);
      Color line = const Color(0xFF4C9EFF);
      double width = 3.0;
      for (final dynamic item in layers) {
        if (item is Map<String, dynamic>) {
          final Map<String, dynamic>? paint = item['paint'] as Map<String, dynamic>?;
          if (item['id'] == 'background' && paint != null) {
            bg = _parseHex(paint['background-color'] as String?, bg);
          } else if (item['id'] == 'route' && paint != null) {
            line = _parseHex(paint['line-color'] as String?, line);
            width = (paint['line-width'] as num?)?.toDouble() ?? width;
          }
        }
      }
      _cachedRouteStyle = RouteOverlayStyle(
        backgroundColor: bg,
        lineColor: line,
        lineWidth: width,
      );
    } catch (_) {
      _cachedRouteStyle = const RouteOverlayStyle(
        backgroundColor: Color(0xFF0F1A1A),
        lineColor: Color(0xFF4C9EFF),
        lineWidth: 3.0,
      );
    }
    return _cachedRouteStyle!;
  }

  static Future<Map<String, dynamic>> loadManifest() async {
    if (_cachedManifest != null) return _cachedManifest!;
    final String raw = await rootBundle.loadString(manifestJson);
    _cachedManifest = jsonDecode(raw) as Map<String, dynamic>;
    return _cachedManifest!;
  }

  static Future<Map<String, Color>> loadColorPalette() async {
    if (_cachedPalette != null) return _cachedPalette!;
    final String raw = await rootBundle.loadString(colorsJson);
    final Map<String, dynamic> decoded = jsonDecode(raw) as Map<String, dynamic>;
    final Map<String, Color> palette = <String, Color>{};
    decoded.forEach((String key, dynamic value) {
      if (value is String) {
        palette[key] = _parseHex(value, const Color(0xFFF1F5F4));
      }
    });
    _cachedPalette = palette;
    return palette;
  }

  static Future<Map<String, dynamic>> loadDesignTokens() async {
    if (_cachedTokens != null) return _cachedTokens!;
    final String raw = await rootBundle.loadString(tokensJson);
    _cachedTokens = jsonDecode(raw) as Map<String, dynamic>;
    return _cachedTokens!;
  }

  static Future<String> loadFontLicense({required bool manrope}) {
    return rootBundle.loadString(manrope ? fontOflManrope : fontOflInter);
  }

  static void clearCache() {
    _cachedIcons = null;
    _cachedEmptyCopy = null;
    _cachedRouteStyle = null;
    _cachedManifest = null;
    _cachedPalette = null;
    _cachedTokens = null;
  }

  static Color _parseHex(String? hex, Color fallback) {
    if (hex == null || !hex.startsWith('#') || hex.length != 7) {
      return fallback;
    }
    return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  }
}
