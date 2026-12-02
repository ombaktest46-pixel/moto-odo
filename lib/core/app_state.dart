import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import 'asset_registry.dart';
import 'formatters.dart';

enum MaintenanceUrgency {
  safe,
  dueSoon,
  overdue,
}

class TripRecord {
  const TripRecord({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.distanceMeters,
    required this.topSpeedKmh,
    required this.avgSpeedKmh,
    required this.route,
    this.source = '',
    this.title = '',
    this.note = '',
  });

  final String id;
  final int startMs;
  final int endMs;
  final double distanceMeters;
  final double topSpeedKmh;
  final double avgSpeedKmh;
  final List<List<double>> route;
  final String source;
  final String title;
  final String note;

  DateTime get startTime => DateTime.fromMillisecondsSinceEpoch(startMs);
  DateTime get endTime => DateTime.fromMillisecondsSinceEpoch(endMs);
  Duration get duration =>
      Duration(milliseconds: math.max(0, endMs - startMs));
  double get distanceKm => distanceMeters / 1000.0;

  TripRecord copyWith({
    String? title,
    String? note,
    double? distanceMeters,
  }) {
    return TripRecord(
      id: id,
      startMs: startMs,
      endMs: endMs,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      topSpeedKmh: topSpeedKmh,
      avgSpeedKmh: avgSpeedKmh,
      route: route,
      source: source,
      title: title ?? this.title,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'start': startMs,
      'end': endMs,
      'distance': distanceMeters,
      'top': topSpeedKmh,
      'average': avgSpeedKmh,
      if (source.isNotEmpty) 'source': source,
      'title': title,
      'note': note,
      'route': route,
    };
  }

  static TripRecord? tryFromDynamic(dynamic raw, {int fallbackIndex = 0}) {
    if (raw is! Map) return null;
    final int? start = (raw['start'] as num?)?.toInt();
    final int? end = (raw['end'] as num?)?.toInt();
    final double? distance = (raw['distance'] as num?)?.toDouble();
    if (start == null || end == null || distance == null) return null;
    if (!distance.isFinite || distance < 0 || start <= 0 || end < start) {
      return null;
    }
    final double top = ((raw['top'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 500.0);
    final double elapsedSec = math.max(1.0, (end - start) / 1000.0);
    final double computedAvg = (distance / elapsedSec) * 3.6;
    final double avg = ((raw['average'] as num?)?.toDouble() ?? computedAvg)
        .clamp(0.0, 500.0);

    final List<List<double>> parsedRoute = <List<double>>[];
    final dynamic rawRoute = raw['route'];
    if (rawRoute is List) {
      for (final dynamic pt in rawRoute) {
        if (pt is List && pt.length >= 2) {
          final double? lon = (pt[0] as num?)?.toDouble();
          final double? lat = (pt[1] as num?)?.toDouble();
          if (lon != null &&
              lat != null &&
              lon.isFinite &&
              lat.isFinite &&
              lon >= -180.0 &&
              lon <= 180.0 &&
              lat >= -90.0 &&
              lat <= 90.0) {
            parsedRoute.add(<double>[lon, lat,
              if (pt.length >= 4 && pt[2] is num && pt[3] is num &&
                  (pt[2] as num).toDouble().isFinite && (pt[3] as num).toDouble().isFinite)
                ...<double>[(pt[2] as num).toDouble(), (pt[3] as num).toDouble()],
            ]);
          }
        }
      }
    }

    final String id = (raw['id'] as String?)?.trim().isNotEmpty == true
        ? (raw['id'] as String).trim()
        : 'trip_${start}_$fallbackIndex';

    return TripRecord(
      id: id,
      startMs: start,
      endMs: end,
      distanceMeters: distance,
      topSpeedKmh: top.isFinite ? top : 0.0,
      avgSpeedKmh: avg.isFinite ? avg : 0.0,
      route: parsedRoute,
      source: raw['source'] is String ? raw['source'] as String : '',
      title: (raw['title'] as String?) ?? '',
      note: (raw['note'] as String?) ?? '',
    );
  }
}

class MaintenanceItem {
  const MaintenanceItem({
    required this.id,
    required this.name,
    required this.shortLabel,
    required this.iconAsset,
    required this.accentColorHex,
    required this.intervalKm,
    required this.lastServiceKm,
    this.enabled = true,
    this.note = '',
  });

  final String id;
  final String name;
  final String shortLabel;
  final String iconAsset;
  final int accentColorHex;
  final double intervalKm;
  final double lastServiceKm;
  final bool enabled;
  final String note;

  Color get accentColor => Color(accentColorHex);

  double usedKm(double currentOdometerKm) {
    return math.max(0.0, currentOdometerKm - lastServiceKm);
  }

  double remainingKm(double currentOdometerKm) {
    return intervalKm - usedKm(currentOdometerKm);
  }

  double wearFraction(double currentOdometerKm) {
    if (intervalKm <= 0) return 0.0;
    return (usedKm(currentOdometerKm) / intervalKm).clamp(0.0, 1.0);
  }

  MaintenanceUrgency urgency(double currentOdometerKm) {
    if (!enabled || intervalKm <= 0) return MaintenanceUrgency.safe;
    final double rem = remainingKm(currentOdometerKm);
    if (rem <= 0) return MaintenanceUrgency.overdue;
    if (rem <= math.min(300.0, intervalKm * 0.20)) {
      return MaintenanceUrgency.dueSoon;
    }
    return MaintenanceUrgency.safe;
  }

  String statusText(double currentOdometerKm, {bool miles = false}) {
    if (!enabled) return 'Nonaktif';
    final double rem = remainingKm(currentOdometerKm);
    final MaintenanceUrgency urg = urgency(currentOdometerKm);
    if (urg == MaintenanceUrgency.overdue) {
      return 'Lewat ${OdoFormatters.formatDistanceKm(rem.abs(), miles: miles, decimals: 0)}';
    }
    if (urg == MaintenanceUrgency.dueSoon) {
      return 'Sisa ${OdoFormatters.formatDistanceKm(rem, miles: miles, decimals: 0)}';
    }
    return 'Aman • ${OdoFormatters.formatDistanceKm(rem, miles: miles, decimals: 0)}';
  }

  MaintenanceItem copyWith({
    double? intervalKm,
    double? lastServiceKm,
    bool? enabled,
    String? note,
  }) {
    return MaintenanceItem(
      id: id,
      name: name,
      shortLabel: shortLabel,
      iconAsset: iconAsset,
      accentColorHex: accentColorHex,
      intervalKm: intervalKm ?? this.intervalKm,
      lastServiceKm: lastServiceKm ?? this.lastServiceKm,
      enabled: enabled ?? this.enabled,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'shortLabel': shortLabel,
      'iconAsset': iconAsset,
      'accentColorHex': accentColorHex,
      'intervalKm': intervalKm,
      'lastServiceKm': lastServiceKm,
      'enabled': enabled,
      'note': note,
    };
  }

  static MaintenanceItem? tryFromDynamic(
    dynamic raw,
    Map<String, MaintenanceItem> defaultsById,
  ) {
    if (raw is! Map) return null;
    final String? id = raw['id'] as String?;
    if (id == null || id.isEmpty) return null;
    final MaintenanceItem? base = defaultsById[id];
    final double? interval = (raw['intervalKm'] as num?)?.toDouble();
    final double? lastKm = (raw['lastServiceKm'] as num?)?.toDouble();
    if (interval == null ||
        !interval.isFinite ||
        interval <= 0 ||
        lastKm == null ||
        !lastKm.isFinite ||
        lastKm < 0) {
      return null;
    }
    return MaintenanceItem(
      id: id,
      name: (raw['name'] as String?) ?? base?.name ?? id,
      shortLabel: (raw['shortLabel'] as String?) ?? base?.shortLabel ?? id,
      iconAsset: base?.iconAsset ??
          (raw['iconAsset'] as String?) ??
          AssetRegistry.maintService,
      accentColorHex:
          base?.accentColorHex ?? (raw['accentColorHex'] as int?) ?? 0xFFF1F5F4,
      intervalKm: interval,
      lastServiceKm: lastKm,
      enabled: (raw['enabled'] as bool?) ?? true,
      note: (raw['note'] as String?) ?? '',
    );
  }

  static List<MaintenanceItem> defaultCatalog() {
    return const <MaintenanceItem>[
      MaintenanceItem(
        id: 'oil',
        name: 'Oli Mesin',
        shortLabel: 'Oli',
        iconAsset: AssetRegistry.maintOil,
        accentColorHex: 0xFF49CDA5,
        intervalKm: 2500.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'brake',
        name: 'Kampas & Minyak Rem',
        shortLabel: 'Rem',
        iconAsset: AssetRegistry.maintBrake,
        accentColorHex: 0xFFE6A23C,
        intervalKm: 6000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'wheel',
        name: 'Ban Depan & Belakang',
        shortLabel: 'Ban',
        iconAsset: AssetRegistry.maintWheel,
        accentColorHex: 0xFF4C9EFF,
        intervalKm: 12000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'service',
        name: 'Servis Berkala',
        shortLabel: 'Servis',
        iconAsset: AssetRegistry.maintService,
        accentColorHex: 0xFFEF5350,
        intervalKm: 4000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'battery',
        name: 'Aki & Kelistrikan',
        shortLabel: 'Aki',
        iconAsset: AssetRegistry.maintBattery,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 15000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'engine',
        name: 'Tune-Up & Celah Klep',
        shortLabel: 'Mesin',
        iconAsset: AssetRegistry.maintEngine,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 8000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'chain',
        name: 'Rantai & Gear Set',
        shortLabel: 'Rantai',
        iconAsset: AssetRegistry.maintChain,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 1000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'coolant',
        name: 'Air Radiator (Coolant)',
        shortLabel: 'Coolant',
        iconAsset: AssetRegistry.maintCoolant,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 10000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'tire_pressure',
        name: 'Tekanan Angin Ban',
        shortLabel: 'PSI Ban',
        iconAsset: AssetRegistry.maintTirePressure,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 500.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'spark_plug',
        name: 'Busi Pengapian',
        shortLabel: 'Busi',
        iconAsset: AssetRegistry.maintSparkPlug,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 8000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'cvt_belt',
        name: 'V-Belt & Roller CVT',
        shortLabel: 'CVT',
        iconAsset: AssetRegistry.maintCvtBelt,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 20000.0,
        lastServiceKm: 0.0,
      ),
      MaintenanceItem(
        id: 'helmet',
        name: 'Helm & Riding Gear',
        shortLabel: 'Helm',
        iconAsset: AssetRegistry.maintHelmet,
        accentColorHex: 0xFFF1F5F4,
        intervalKm: 3000.0,
        lastServiceKm: 0.0,
      ),
    ];
  }
}

class FuelLogEntry {
  const FuelLogEntry({
    required this.id,
    required this.timestampMs,
    required this.odometerKm,
    required this.liters,
    required this.pricePerLiterRp,
    this.fullTank = true,
    this.note = '',
  });

  final String id;
  final int timestampMs;
  final double odometerKm;
  final double liters;
  final double pricePerLiterRp;
  final bool fullTank;
  final String note;

  double get totalCostRp => liters * pricePerLiterRp;
  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(timestampMs);

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'timestampMs': timestampMs,
      'odometerKm': odometerKm,
      'liters': liters,
      'pricePerLiterRp': pricePerLiterRp,
      'fullTank': fullTank,
      'note': note,
    };
  }

  static FuelLogEntry? tryFromDynamic(dynamic raw, {int fallbackIndex = 0}) {
    if (raw is! Map) return null;
    final int? ts = (raw['timestampMs'] as num?)?.toInt();
    final double? odo = (raw['odometerKm'] as num?)?.toDouble();
    final double? liters = (raw['liters'] as num?)?.toDouble();
    final double? price = (raw['pricePerLiterRp'] as num?)?.toDouble();
    if (ts == null ||
        ts <= 0 ||
        odo == null ||
        !odo.isFinite ||
        odo < 0 ||
        liters == null ||
        !liters.isFinite ||
        liters <= 0 ||
        price == null ||
        !price.isFinite ||
        price < 0) {
      return null;
    }
    return FuelLogEntry(
      id: (raw['id'] as String?) ?? 'fuel_${ts}_$fallbackIndex',
      timestampMs: ts,
      odometerKm: odo,
      liters: liters,
      pricePerLiterRp: price,
      fullTank: (raw['fullTank'] as bool?) ?? true,
      note: (raw['note'] as String?) ?? '',
    );
  }
}

class AppSettingsData {
  const AppSettingsData({
    this.useMiles = false,
    this.keepScreenOn = false,
    this.autoTracking = true,
    this.highContrast = false,
    this.reduceMotion = false,
    this.serviceNotifications = true,
    this.speedAlertKmh = 100.0,
    this.tankCapacityLiters = 5.5,
    this.defaultFuelPriceRp = 10000.0,
    this.targetEfficiencyKmPerL = 40.0,
    this.bikeName = 'Motor Utama',
    this.monochromeBrandPreview = false,
  });

  final bool useMiles;
  final bool keepScreenOn;
  final bool autoTracking;
  final bool highContrast;
  final bool reduceMotion;
  final bool serviceNotifications;
  final double speedAlertKmh;
  final double tankCapacityLiters;
  final double defaultFuelPriceRp;
  final double targetEfficiencyKmPerL;
  final String bikeName;
  final bool monochromeBrandPreview;

  AppSettingsData copyWith({
    bool? useMiles,
    bool? keepScreenOn,
    bool? autoTracking,
    bool? highContrast,
    bool? reduceMotion,
    bool? serviceNotifications,
    double? speedAlertKmh,
    double? tankCapacityLiters,
    double? defaultFuelPriceRp,
    double? targetEfficiencyKmPerL,
    String? bikeName,
    bool? monochromeBrandPreview,
  }) {
    return AppSettingsData(
      useMiles: useMiles ?? this.useMiles,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      autoTracking: autoTracking ?? this.autoTracking,
      highContrast: highContrast ?? this.highContrast,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      serviceNotifications: serviceNotifications ?? this.serviceNotifications,
      speedAlertKmh: speedAlertKmh ?? this.speedAlertKmh,
      tankCapacityLiters: tankCapacityLiters ?? this.tankCapacityLiters,
      defaultFuelPriceRp: defaultFuelPriceRp ?? this.defaultFuelPriceRp,
      targetEfficiencyKmPerL:
          targetEfficiencyKmPerL ?? this.targetEfficiencyKmPerL,
      bikeName: bikeName ?? this.bikeName,
      monochromeBrandPreview:
          monochromeBrandPreview ?? this.monochromeBrandPreview,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'useMiles': useMiles,
      'keepScreenOn': keepScreenOn,
      'autoTracking': autoTracking,
      'highContrast': highContrast,
      'reduceMotion': reduceMotion,
      'serviceNotifications': serviceNotifications,
      'speedAlertKmh': speedAlertKmh,
      'tankCapacityLiters': tankCapacityLiters,
      'defaultFuelPriceRp': defaultFuelPriceRp,
      'targetEfficiencyKmPerL': targetEfficiencyKmPerL,
      'bikeName': bikeName,
      'monochromeBrandPreview': monochromeBrandPreview,
    };
  }

  static AppSettingsData fromMap(Map<String, dynamic> map) {
    double cleanDouble(dynamic v, double fallback, double min, double max) {
      final double? d = (v as num?)?.toDouble();
      if (d == null || !d.isFinite) return fallback;
      return d.clamp(min, max);
    }

    return AppSettingsData(
      useMiles: map['useMiles'] == true,
      keepScreenOn: map['keepScreenOn'] == true,
      autoTracking: (map['autoTracking'] as bool?) ?? true,
      highContrast: map['highContrast'] == true,
      reduceMotion: map['reduceMotion'] == true,
      serviceNotifications: (map['serviceNotifications'] as bool?) ?? true,
      speedAlertKmh: cleanDouble(map['speedAlertKmh'], 100.0, 20.0, 240.0),
      tankCapacityLiters:
          cleanDouble(map['tankCapacityLiters'], 5.5, 1.5, 35.0),
      defaultFuelPriceRp:
          cleanDouble(map['defaultFuelPriceRp'], 10000.0, 1000.0, 100000.0),
      targetEfficiencyKmPerL:
          cleanDouble(map['targetEfficiencyKmPerL'], 40.0, 5.0, 120.0),
      bikeName: ((map['bikeName'] as String?)?.trim().isNotEmpty == true)
          ? (map['bikeName'] as String).trim()
          : 'Motor Utama',
      monochromeBrandPreview: map['monochromeBrandPreview'] == true,
    );
  }
}

class ValidatedBackupPayload {
  const ValidatedBackupPayload({
    required this.exportedAtIso,
    required this.totalOdometerMeters,
    required this.tripAMeters,
    required this.tripBMeters,
    required this.trips,
    required this.maintenance,
    required this.fuelLogs,
    required this.settings,
  });

  final String exportedAtIso;
  final double totalOdometerMeters;
  final double tripAMeters;
  final double tripBMeters;
  final List<TripRecord> trips;
  final List<MaintenanceItem> maintenance;
  final List<FuelLogEntry> fuelLogs;
  final AppSettingsData settings;
}

class BackupValidationResult {
  const BackupValidationResult._({
    required this.isValid,
    this.errorMessage,
    this.payload,
  });

  factory BackupValidationResult.valid(ValidatedBackupPayload payload) {
    return BackupValidationResult._(isValid: true, payload: payload);
  }

  factory BackupValidationResult.invalid(String message) {
    return BackupValidationResult._(isValid: false, errorMessage: message);
  }

  final bool isValid;
  final String? errorMessage;
  final ValidatedBackupPayload? payload;
}

class SafSaveOutcome {
  const SafSaveOutcome({
    required this.saved,
    this.cancelled = false,
    this.fileName,
    this.errorMessage,
  });

  final bool saved;
  final bool cancelled;
  final String? fileName;
  final String? errorMessage;
}

class SafPickOutcome {
  const SafPickOutcome({
    required this.picked,
    this.cancelled = false,
    this.fileName,
    this.content,
    this.errorMessage,
  });

  final bool picked;
  final bool cancelled;
  final String? fileName;
  final String? content;
  final String? errorMessage;
}

class AppState extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('com.motoodo.app/telemetry');
  static const EventChannel _events =
      EventChannel('com.motoodo.app/telemetry/events');

  static const String _prefsSettingsKey = 'odo_v22_settings';
  static const String _prefsMaintenanceKey = 'odo_v22_maintenance';
  static const String _prefsFuelKey = 'odo_v22_fuel_logs';
  static const String _prefsFallbackHistoryKey = 'odo_v22_fallback_history';
  static const String _prefsFallbackTotalKey = 'odo_v22_fallback_total_m';
  static const String _prefsFallbackTripAKey = 'odo_v22_fallback_trip_a_m';
  static const String _prefsFallbackTripBKey = 'odo_v22_fallback_trip_b_m';

  SharedPreferences? _prefs;
  StreamSubscription<dynamic>? _telemetrySub;

  bool _initialized = false;
  bool _splashVisible = true;
  bool _busy = false;
  int _selectedTab = 0;
  bool _pendingOpenMaintenanceSheet = false;
  String? _pendingWidgetTripId;
  String? _bannerError;

  double _totalMeters = 0.0;
  double _tripAMeters = 0.0;
  double _tripBMeters = 0.0;
  double _speedKmh = 0.0;
  double _headingDeg = 0.0;
  double _accuracyMeters = -1.0;
  double _activeDistanceMeters = 0.0;
  int _elapsedMs = 0;
  double _leanDeg = 0.0;
  double _gForce = 0.0;
  double _topSpeedKmh = 0.0;
  double _avgSpeedKmh = 0.0;
  bool _isRunning = false;
  bool _isPaused = false;
  bool _gpsAvailable = false;
  bool get gpsAvailable => _gpsAvailable;

  bool _locationPermissionGranted = false;
  double? _lastLon;
  double? _lastLat;
  List<List<double>> _activeRoute = <List<double>>[];

  List<TripRecord> _trips = <TripRecord>[];
  List<MaintenanceItem> _maintenance = MaintenanceItem.defaultCatalog();
  List<FuelLogEntry> _fuelLogs = <FuelLogEntry>[];
  AppSettingsData _settings = const AppSettingsData();

  bool get initialized => _initialized;
  bool get splashVisible => _splashVisible;
  bool get busy => _busy;
  int get selectedTab => _selectedTab;
  bool get pendingOpenMaintenanceSheet => _pendingOpenMaintenanceSheet;
  String? get pendingWidgetTripId => _pendingWidgetTripId;
  String? get bannerError => _bannerError;

  double get totalMeters => _totalMeters;
  double get totalKm => _totalMeters / 1000.0;
  double get tripAMeters => _tripAMeters;
  double get tripBMeters => _tripBMeters;
  double get speedKmh => _speedKmh;
  double get headingDeg => _headingDeg;
  double get accuracyMeters => _accuracyMeters;
  String? dismissedWidgetSession;
  Future<void> dismissWidgetSession() async {
    await _invokeNative('dismissWidgetSession');
    await refreshNativeSnapshot();
  }
  TripRecord? _lastNativeAutoSession;
  TripRecord? get lastCompletedAutoTrackSession {
    TripRecord? latest = _lastNativeAutoSession;
    for (final trip in _trips) {
      if (trip.source == 'auto_track' && (latest == null || trip.endMs >= latest.endMs)) {
        latest = trip;
      }
    }
    return latest;
  }

  double get activeDistanceMeters => _activeDistanceMeters;
  Duration get activeDuration => Duration(milliseconds: _elapsedMs);
  double get leanDeg => _leanDeg;
  double get gForce => _gForce;
  double get topSpeedKmh => _topSpeedKmh;
  double get avgSpeedKmh => _avgSpeedKmh;
  bool get isRunning => _isRunning;
  bool get isPaused => _isPaused;
  bool get locationPermissionGranted => _locationPermissionGranted;
  double? get lastLon {
    if (_activeRoute.isNotEmpty && _activeRoute.last.length >= 2) {
      return _activeRoute.last[0];
    }
    if (_lastLon != null) return _lastLon;
    for (final TripRecord t in _trips) {
      if (t.route.isNotEmpty && t.route.last.length >= 2) {
        return t.route.last[0];
      }
    }
    return null;
  }

  double? get lastLat {
    if (_activeRoute.isNotEmpty && _activeRoute.last.length >= 2) {
      return _activeRoute.last[1];
    }
    if (_lastLat != null) return _lastLat;
    for (final TripRecord t in _trips) {
      if (t.route.isNotEmpty && t.route.last.length >= 2) {
        return t.route.last[1];
      }
    }
    return null;
  }

  List<List<double>> get activeRoute => _activeRoute;

  List<TripRecord> get trips => List<TripRecord>.unmodifiable(_trips);
  List<MaintenanceItem> get maintenance =>
      List<MaintenanceItem>.unmodifiable(_maintenance);
  List<FuelLogEntry> get fuelLogs =>
      List<FuelLogEntry>.unmodifiable(_fuelLogs);
  AppSettingsData get settings => _settings;

  List<MaintenanceItem> get primaryMaintenanceTiles {
    const List<String> priorityIds = <String>['oil', 'brake', 'wheel', 'service'];
    final List<MaintenanceItem> ordered = <MaintenanceItem>[];
    for (final String id in priorityIds) {
      for (final MaintenanceItem item in _maintenance) {
        if (item.id == id) {
          ordered.add(item);
          break;
        }
      }
    }
    if (ordered.length < 4) {
      for (final MaintenanceItem item in _maintenance) {
        if (!ordered.any((MaintenanceItem e) => e.id == item.id)) {
          ordered.add(item);
          if (ordered.length == 4) break;
        }
      }
    }
    return ordered;
  }

  /// Tepat 3 item perawatan (Oli | Rem | Servis) untuk Kartu Widget 4×2
  List<MaintenanceItem> get widgetSummaryMaintenanceTiles {
    const List<String> targetIds = <String>['oil', 'brake', 'service'];
    final List<MaintenanceItem> ordered = <MaintenanceItem>[];
    for (final String id in targetIds) {
      for (final MaintenanceItem item in _maintenance) {
        if (item.id == id) {
          ordered.add(item);
          break;
        }
      }
    }
    return ordered;
  }

  /// Perjalanan terbaru yang memiliki koordinat GPS valid (>= 2 titik atau >= 1 titik)
  TripRecord? get latestTripWithValidRoute {
    for (final TripRecord trip in _trips) {
      if (trip.route.length >= 2) {
        return trip;
      }
    }
    for (final TripRecord trip in _trips) {
      if (trip.route.isNotEmpty) {
        return trip;
      }
    }
    return null;
  }

  /// Bernilai true jika perjalanan paling baru (index 0) tidak punya rute,
  /// sehingga peta menampilkan rute dari perjalanan sebelumnya ("Rute terakhir tersedia").
  bool get isLatestRouteFromOlderTrip {
    if (_isRunning && _activeRoute.isNotEmpty) return false;
    if (_trips.isEmpty) return false;
    final TripRecord? validTrip = latestTripWithValidRoute;
    if (validTrip == null) return false;
    return _trips.first.id != validTrip.id;
  }

  List<List<double>> get latestSparklineRoute {
    if (_isRunning && _activeRoute.isNotEmpty) {
      return _activeRoute;
    }
    final TripRecord? validTrip = latestTripWithValidRoute;
    if (validTrip != null) {
      return validTrip.route;
    }
    return const <List<double>>[];
  }

  double get averageEfficiencyKmPerL {
    if (_fuelLogs.length >= 2) {
      final List<FuelLogEntry> sorted = List<FuelLogEntry>.from(_fuelLogs)
        ..sort((FuelLogEntry a, FuelLogEntry b) =>
            a.odometerKm.compareTo(b.odometerKm));
      final double spanKm = sorted.last.odometerKm - sorted.first.odometerKm;
      double litersUsed = 0.0;
      for (int i = 1; i < sorted.length; i++) {
        litersUsed += sorted[i].liters;
      }
      if (spanKm > 1.0 && litersUsed > 0.1) {
        return (spanKm / litersUsed).clamp(5.0, 120.0);
      }
    }
    return _settings.targetEfficiencyKmPerL;
  }

  double get estimatedFuelLevelFraction {
    if (_fuelLogs.isEmpty) return 0.65;
    final FuelLogEntry latest = _fuelLogs.first;
    final double kmSinceFill = math.max(0.0, totalKm - latest.odometerKm);
    final double consumedLiters = kmSinceFill / averageEfficiencyKmPerL;
    final double startLiters = latest.fullTank
        ? _settings.tankCapacityLiters
        : math.min(_settings.tankCapacityLiters, latest.liters);
    final double remaining =
        (startLiters - consumedLiters).clamp(0.0, _settings.tankCapacityLiters);
    if (_settings.tankCapacityLiters <= 0) return 0.0;
    return (remaining / _settings.tankCapacityLiters).clamp(0.0, 1.0);
  }

  double get totalFuelSpendRp {
    double sum = 0.0;
    for (final FuelLogEntry entry in _fuelLogs) {
      sum += entry.totalCostRp;
    }
    return sum;
  }

  List<double> dailyDistancesLast7DaysKm({DateTime? now}) {
    final DateTime anchor = (now ?? DateTime.now()).toLocal();
    final DateTime todayStart = DateTime(anchor.year, anchor.month, anchor.day);
    final List<double> buckets = List<double>.filled(7, 0.0);
    for (final TripRecord trip in _trips) {
      final DateTime d = trip.startTime.toLocal();
      final DateTime tripDay = DateTime(d.year, d.month, d.day);
      final int diffDays = todayStart.difference(tripDay).inDays;
      if (diffDays >= 0 && diffDays < 7) {
        buckets[6 - diffDays] += trip.distanceKm;
      }
    }
    if (_isRunning && _activeDistanceMeters > 0) {
      buckets[6] += _activeDistanceMeters / 1000.0;
    }
    return buckets;
  }

  double get last7DaysTotalKm {
    return dailyDistancesLast7DaysKm()
        .fold<double>(0.0, (double prev, double el) => prev + el);
  }

  Future<void> initialize() async {
    if (_initialized) return;
    final Stopwatch splashTimer = Stopwatch()..start();

    _prefs = await SharedPreferences.getInstance();
    _loadLocalPrefs();

    try {
      final PermissionStatus locStatus = await Permission.locationWhenInUse.status;
      _locationPermissionGranted = locStatus.isGranted;
    } catch (_) {
      _locationPermissionGranted = false;
    }

    _telemetrySub = _events.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is Map) {
          _onTelemetryEvent(Map<String, dynamic>.from(event));
        }
      },
      onError: (Object err) {
        _bannerError = '$err';
        notifyListeners();
      },
    );

    await refreshNativeSnapshot();
    await _invokeNative('screen', <String, dynamic>{
      'enabled': _settings.keepScreenOn,
    });

    if (_settings.autoTracking && _locationPermissionGranted && !_isRunning) {
      await startTracking(silentIfDenied: true);
    }
    await syncWidgetState();

    final int remainingSplashMs =
        AppMotion.splash.inMilliseconds - splashTimer.elapsedMilliseconds;
    if (remainingSplashMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: remainingSplashMs));
    }

    _initialized = true;
    _splashVisible = false;
    notifyListeners();
  }

  Future<void> onAppResumed() async {
    if (!_initialized) return;
    try {
      final PermissionStatus locStatus = await Permission.locationWhenInUse.status;
      _locationPermissionGranted = locStatus.isGranted;
    } catch (_) {}
    await refreshNativeSnapshot();
    await syncWidgetState();
  }

  Future<void> onAppPaused() async {
    if (!_initialized) return;
    await syncWidgetState();
  }

  void consumePendingMaintenanceSheet() {
    _pendingOpenMaintenanceSheet = false;
  }

  String? consumePendingWidgetTripId() {
    final String? id = _pendingWidgetTripId;
    _pendingWidgetTripId = null;
    return id;
  }

  Future<void> syncWidgetState({bool autoChanged = false}) async {
    final String maintJson = jsonEncode(
      primaryMaintenanceTiles
          .map((MaintenanceItem item) => item.toJson())
          .toList(growable: false),
    );
    await _invokeNative('syncWidget', <String, dynamic>{
      'autoTracking': _settings.autoTracking,
      'autoChanged': autoChanged,
      'useMiles': _settings.useMiles,
      'highContrast': _settings.highContrast,
      'bikeName': _settings.bikeName,
      'maintenance': maintJson,
      'fuelEfficiency': _settings.targetEfficiencyKmPerL,
      'fuelPrice': _settings.defaultFuelPriceRp,
    });
  }

  /// Render ulang snapshot widget terbaru dan munculkan dialog Android Pin Widget (requestPinWidget)
  /// untuk `MotoOdoWidgetProvider` (4x2). Mengembalikan `true` jika dialog pin native berhasil dipicu.
  Future<bool> requestPinHomeWidget() async {
    await syncWidgetState();
    final dynamic res = await _invokeNative(
      'requestPinWidget',
      <String, dynamic>{
        'name': 'MotoOdoWidgetProvider',
        'androidName': 'MotoOdoWidgetProvider',
      },
    );
    if (res is Map) {
      return res['supported'] == true && res['pinned'] == true;
    }
    return res == true;
  }

  void _applyWidgetNavTarget(String rawTarget) {
    final String target = rawTarget.trim().toLowerCase();
    if (target.startsWith('trip:')) {
      final String requestedId = rawTarget.trim().substring(5);
      final TripRecord? found = _trips
          .cast<TripRecord?>()
          .firstWhere((TripRecord? t) => t?.id == requestedId, orElse: () => null);
      if (found != null) {
        _selectedTab = 1;
        _pendingWidgetTripId = found.id;
      } else {
        _selectedTab = 1;
      }
      return;
    }

    switch (target) {
      case 'dashboard':
        _selectedTab = 0;
        break;
      case 'history':
        _selectedTab = 1;
        break;
      case 'latest_trip':
        final TripRecord? latest = latestTripWithValidRoute ??
            (_trips.isNotEmpty ? _trips.first : null);
        _selectedTab = 1;
        if (latest != null) {
          _pendingWidgetTripId = latest.id;
        }
        break;
      case 'maintenance':
        _selectedTab = 0;
        _pendingOpenMaintenanceSheet = true;
        break;
      case 'start_tracking':
        _selectedTab = 0;
        unawaited(toggleAutoTracking(true));
        break;
    }
  }

  void dismissBannerError() {
    if (_bannerError != null) {
      _bannerError = null;
      notifyListeners();
    }
  }

  void selectTab(int index) {
    final int clamped = index.clamp(0, 3);
    if (_selectedTab == clamped) return;
    _selectedTab = clamped;
    notifyListeners();
    if (clamped == 1 || clamped == 2) {
      refreshNativeSnapshot();
    }
  }

  void _loadLocalPrefs() {
    final SharedPreferences? p = _prefs;
    if (p == null) return;

    final String? rawSettings = p.getString(_prefsSettingsKey);
    if (rawSettings != null && rawSettings.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(rawSettings);
        if (decoded is Map<String, dynamic>) {
          _settings = AppSettingsData.fromMap(decoded);
        }
      } catch (_) {}
    } else {
      final bool legacyMiles = p.getBool('miles') ?? false;
      final bool legacyScreen = p.getBool('screen') ?? false;
      final double legacyAlert = p.getDouble('alert') ?? 100.0;
      _settings = _settings.copyWith(
        useMiles: legacyMiles,
        keepScreenOn: legacyScreen,
        speedAlertKmh: legacyAlert,
      );
    }

    final String? rawMaint = p.getString(_prefsMaintenanceKey);
    if (rawMaint != null && rawMaint.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(rawMaint);
        if (decoded is List) {
          final Map<String, MaintenanceItem> defaultsById = <String, MaintenanceItem>{
            for (final MaintenanceItem item in MaintenanceItem.defaultCatalog())
              item.id: item,
          };
          final List<MaintenanceItem> loaded = <MaintenanceItem>[];
          for (final dynamic entry in decoded) {
            final MaintenanceItem? parsed =
                MaintenanceItem.tryFromDynamic(entry, defaultsById);
            if (parsed != null) {
              loaded.add(parsed);
            }
          }
          if (loaded.isNotEmpty) {
            for (final MaintenanceItem def in MaintenanceItem.defaultCatalog()) {
              if (!loaded.any((MaintenanceItem e) => e.id == def.id)) {
                loaded.add(def);
              }
            }
            _maintenance = loaded;
          }
        }
      } catch (_) {}
    }

    final String? rawFuel = p.getString(_prefsFuelKey);
    if (rawFuel != null && rawFuel.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(rawFuel);
        if (decoded is List) {
          final List<FuelLogEntry> parsed = <FuelLogEntry>[];
          for (int i = 0; i < decoded.length; i++) {
            final FuelLogEntry? entry =
                FuelLogEntry.tryFromDynamic(decoded[i], fallbackIndex: i);
            if (entry != null) parsed.add(entry);
          }
          parsed.sort((FuelLogEntry a, FuelLogEntry b) =>
              b.timestampMs.compareTo(a.timestampMs));
          _fuelLogs = parsed;
        }
      } catch (_) {}
    }

    _totalMeters = p.getDouble(_prefsFallbackTotalKey) ?? 0.0;
    _tripAMeters = p.getDouble(_prefsFallbackTripAKey) ?? 0.0;
    _tripBMeters = p.getDouble(_prefsFallbackTripBKey) ?? 0.0;
    final String? fallbackHist = p.getString(_prefsFallbackHistoryKey);
    if (fallbackHist != null) {
      _trips = _parseHistoryJson(fallbackHist);
    }
  }

  Future<void> _persistSettings() async {
    await _prefs?.setString(_prefsSettingsKey, jsonEncode(_settings.toJson()));
  }

  Future<void> _persistMaintenance() async {
    await _prefs?.setString(
      _prefsMaintenanceKey,
      jsonEncode(_maintenance.map((MaintenanceItem e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistFuelLogs() async {
    await _prefs?.setString(
      _prefsFuelKey,
      jsonEncode(_fuelLogs.map((FuelLogEntry e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistFallbackTelemetry() async {
    final SharedPreferences? p = _prefs;
    if (p == null) return;
    await p.setDouble(_prefsFallbackTotalKey, _totalMeters);
    await p.setDouble(_prefsFallbackTripAKey, _tripAMeters);
    await p.setDouble(_prefsFallbackTripBKey, _tripBMeters);
    final List<Map<String, dynamic>> chronological = _trips.reversed
        .map((TripRecord t) => t.toJson())
        .toList(growable: false);
    await p.setString(_prefsFallbackHistoryKey, jsonEncode(chronological));
  }

  void _onTelemetryEvent(Map<String, dynamic> event) {
    if (event.containsKey('speed')) {
      _speedKmh = (event['speed'] as num?)?.toDouble() ?? 0.0;
    }
    if (event.containsKey('heading')) {
      _headingDeg = (event['heading'] as num?)?.toDouble() ?? _headingDeg;
    }
    if (event.containsKey('accuracy')) {
      _accuracyMeters = (event['accuracy'] as num?)?.toDouble() ?? -1.0;
    }
    if (event.containsKey('total')) {
      _totalMeters = (event['total'] as num?)?.toDouble() ?? _totalMeters;
    }
    if (event.containsKey('tripA')) {
      _tripAMeters = (event['tripA'] as num?)?.toDouble() ?? _tripAMeters;
    }
    if (event.containsKey('tripB')) {
      _tripBMeters = (event['tripB'] as num?)?.toDouble() ?? _tripBMeters;
    }
    if (event.containsKey('activeDistance')) {
      _activeDistanceMeters =
          (event['activeDistance'] as num?)?.toDouble() ?? _activeDistanceMeters;
    }
    if (event.containsKey('elapsedMs')) {
      _elapsedMs = (event['elapsedMs'] as num?)?.toInt() ?? _elapsedMs;
    }
    if (event.containsKey('lean')) {
      _leanDeg = (event['lean'] as num?)?.toDouble() ?? 0.0;
    }
    if (event.containsKey('g')) {
      _gForce = (event['g'] as num?)?.toDouble() ?? 0.0;
    }
    if (event.containsKey('top')) {
      _topSpeedKmh = (event['top'] as num?)?.toDouble() ?? _topSpeedKmh;
    }
    if (event.containsKey('average')) {
      _avgSpeedKmh = (event['average'] as num?)?.toDouble() ?? _avgSpeedKmh;
    }
    if (event.containsKey('running')) {
      final bool wasRunning = _isRunning;
      _isRunning = event['running'] == true;
      if (!_isRunning) {
        _isPaused = false;
        _speedKmh = 0.0;
        if (wasRunning) {
          unawaited(refreshNativeSnapshot());
        }
      }
    }
    if (event.containsKey('paused')) {
      _isPaused = event['paused'] == true;
    }
    if (event['gpsAvailable'] is bool) {
      _gpsAvailable = event['gpsAvailable'] as bool;
    }
    if (event['autoTracking'] is bool) {
      final bool nextAuto = event['autoTracking'] as bool;
      if (_settings.autoTracking != nextAuto) {
        _settings = _settings.copyWith(autoTracking: nextAuto);
        unawaited(_persistSettings());
      }
    }
    if (event.containsKey('activeRoute') && event['activeRoute'] is String) {
      _activeRoute = _parseRouteString(event['activeRoute'] as String);
    }
    if (event.containsKey('lastLon') && event['lastLon'] is num) {
      final double lon = (event['lastLon'] as num).toDouble();
      if (lon.isFinite && lon >= -180.0 && lon <= 180.0) {
        _lastLon = lon;
      }
    }
    if (event.containsKey('lastLat') && event['lastLat'] is num) {
      final double lat = (event['lastLat'] as num).toDouble();
      if (lat.isFinite && lat >= -90.0 && lat <= 90.0) {
        _lastLat = lat;
      }
    }
    if (event['navTarget'] is String) {
      _applyWidgetNavTarget(event['navTarget'] as String);
    }
    notifyListeners();
  }

  List<TripRecord> _parseHistoryJson(String rawJson) {
    try {
      final dynamic decoded = jsonDecode(rawJson);
      if (decoded is! List) return <TripRecord>[];
      final List<TripRecord> list = <TripRecord>[];
      for (int i = 0; i < decoded.length; i++) {
        final TripRecord? item =
            TripRecord.tryFromDynamic(decoded[i], fallbackIndex: i);
        if (item != null) list.add(item);
      }
      list.sort((TripRecord a, TripRecord b) => b.startMs.compareTo(a.startMs));
      return list;
    } catch (_) {
      return <TripRecord>[];
    }
  }

  List<List<double>> _parseRouteString(String rawJson) {
    try {
      final dynamic decoded = jsonDecode(rawJson);
      if (decoded is! List) return <List<double>>[];
      final List<List<double>> coords = <List<double>>[];
      for (final dynamic pt in decoded) {
        if (pt is List && pt.length >= 2) {
          final double? lon = (pt[0] as num?)?.toDouble();
          final double? lat = (pt[1] as num?)?.toDouble();
          if (lon != null && lat != null && lon.isFinite && lat.isFinite) {
            coords.add(<double>[lon, lat,
            if (pt.length >= 4 && pt[2] is num && pt[3] is num &&
                (pt[2] as num).toDouble().isFinite && (pt[3] as num).toDouble().isFinite)
              ...<double>[(pt[2] as num).toDouble(), (pt[3] as num).toDouble()],
          ]);
          }
        }
      }
      return coords;
    } catch (_) {
      return <List<double>>[];
    }
  }

  Future<dynamic> _invokeNative(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<dynamic>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      _bannerError = e.message ?? 'Operasi perangkat gagal.';
      notifyListeners();
      return null;
    }
  }

  Future<void> refreshNativeSnapshot() async {
    final dynamic snap = await _invokeNative('snapshot');
    if (snap is Map) {
      _totalMeters = (snap['total'] as num?)?.toDouble() ?? _totalMeters;
      _tripAMeters = (snap['tripA'] as num?)?.toDouble() ?? _tripAMeters;
      _tripBMeters = (snap['tripB'] as num?)?.toDouble() ?? _tripBMeters;
      final String? histRaw = snap['history'] as String?;
      if (histRaw != null) {
        _trips = _parseHistoryJson(histRaw);
      }
      dismissedWidgetSession = snap['dismissedSession'] as String?;
      final rawLast = snap['lastAutoTrackSession'];
      _lastNativeAutoSession = null;
      if (rawLast is String) {
        try {
          final trip = TripRecord.tryFromDynamic(jsonDecode(rawLast));
          if (trip?.source == 'auto_track') _lastNativeAutoSession = trip;
        } on FormatException {
          // Older installations can recover the session from history.
        }
      }
      _activeDistanceMeters = (snap['activeDistance'] as num?)?.toDouble() ?? 0.0;
      final String? activeRouteRaw = snap['activeRoute'] as String?;
      if (activeRouteRaw != null) {
        _activeRoute = _parseRouteString(activeRouteRaw);
      }
      if (snap['lastLon'] is num) {
        final double lon = (snap['lastLon'] as num).toDouble();
        if (lon.isFinite && lon >= -180.0 && lon <= 180.0) {
          _lastLon = lon;
        }
      }
      if (snap['lastLat'] is num) {
        final double lat = (snap['lastLat'] as num).toDouble();
        if (lat.isFinite && lat >= -90.0 && lat <= 90.0) {
          _lastLat = lat;
        }
      }
      if (snap['gpsAvailable'] is bool) {
        _gpsAvailable = snap['gpsAvailable'] as bool;
      }
      if (snap['running'] is bool) {
        _isRunning = snap['running'] as bool;
        if (!_isRunning) {
          _isPaused = false;
          _speedKmh = 0.0;
        }
      }
      if (snap['paused'] is bool) {
        _isPaused = _isRunning && (snap['paused'] as bool);
      }
      if (snap['widgetAutoTracking'] is bool) {
        final bool nextAuto = snap['widgetAutoTracking'] as bool;
        if (_settings.autoTracking != nextAuto) {
          _settings = _settings.copyWith(autoTracking: nextAuto);
          await _persistSettings();
        }
      }
      if (snap['navTarget'] is String) {
        _applyWidgetNavTarget(snap['navTarget'] as String);
      }
      await _persistFallbackTelemetry();
      notifyListeners();
    }
  }

  Future<bool> requestLocationPermission() async {
    try {
      final PermissionStatus status =
          await Permission.locationWhenInUse.request();
      final precise = await _invokeNative('preciseLocationGranted');
      _locationPermissionGranted = status.isGranted && precise != false;
      if (_locationPermissionGranted) {
        await Permission.notification.request();
        _bannerError = null;
      } else {
        _bannerError =
            'Aktifkan izin Lokasi presisi untuk MOTO ODO di pengaturan aplikasi, lalu nyalakan Auto Track.';
      }
      notifyListeners();
      return _locationPermissionGranted;
    } catch (_) {
      _locationPermissionGranted = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> startTracking({bool silentIfDenied = false}) async {
    if (_busy || _isRunning) return;
    _busy = true;
    _bannerError = null;
    notifyListeners();
    try {
      bool granted = _locationPermissionGranted;
      if (!granted) {
        if (silentIfDenied) {
          final PermissionStatus st = await Permission.locationWhenInUse.status;
          granted = st.isGranted;
          _locationPermissionGranted = granted;
        } else {
          granted = await requestLocationPermission();
        }
      }
      if (!granted) return;
      await _invokeNative('start');
      _isRunning = true;
      _isPaused = false;
      await syncWidgetState();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> pauseOrResumeTracking() async {
    if (!_isRunning || _busy) return;
    if (_isPaused) {
      await _invokeNative('resume');
      _isPaused = false;
    } else {
      await _invokeNative('pause');
      _isPaused = true;
      _speedKmh = 0.0;
    }
    notifyListeners();
  }

  Future<void> stopTracking() async {
    if (_busy || !_isRunning) return;
    _busy = true;
    notifyListeners();
    try {
      await _invokeNative('stop');
      _isRunning = false;
      _isPaused = false;
      _speedKmh = 0.0;
      _activeDistanceMeters = 0.0;
      _elapsedMs = 0;
      _activeRoute = <List<double>>[];
      await refreshNativeSnapshot();
      await syncWidgetState();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> toggleGpsTracking() async {
    if (_isRunning) {
      await stopTracking();
    } else {
      await startTracking();
    }
  }

  Future<void> toggleAutoTracking(bool enabled) async {
    _settings = _settings.copyWith(autoTracking: enabled);
    await _persistSettings();
    notifyListeners();
    if (enabled) {
      final granted = await requestLocationPermission();
      final ready = granted && await _invokeNative('ensureLocationEnabled') == true;
      if (!ready) {
        _settings = _settings.copyWith(autoTracking: false);
        await _persistSettings();
        _bannerError = 'Aktifkan lokasi dan izin Lokasi presisi untuk memulai Auto Track.';
      }
    }
    await syncWidgetState(autoChanged: true);
    await refreshNativeSnapshot();
  }

  Future<void> updateSettings(AppSettingsData updated) async {
    final bool autoChanged = updated.autoTracking != _settings.autoTracking;
    if (autoChanged) await toggleAutoTracking(updated.autoTracking);
    updated = updated.copyWith(autoTracking: _settings.autoTracking);
    final bool screenChanged = updated.keepScreenOn != _settings.keepScreenOn;
    _settings = updated;
    await _persistSettings();
    if (screenChanged) {
      await _invokeNative('screen', <String, dynamic>{
        'enabled': _settings.keepScreenOn,
      });
    }
    await syncWidgetState();
    notifyListeners();
  }

  Future<void> calibrateOdometerKm(double km) async {
    if (!km.isFinite || km < 0) return;
    _totalMeters = km * 1000.0;
    await _invokeNative('calibrate', <String, dynamic>{'km': km});
    await _persistFallbackTelemetry();
    await syncWidgetState();
    notifyListeners();
  }

  Future<void> resetTripMeter(String tripKey) async {
    if (tripKey != 'tripA' && tripKey != 'tripB') return;
    if (tripKey == 'tripA') {
      _tripAMeters = 0.0;
    } else {
      _tripBMeters = 0.0;
    }
    await _invokeNative('reset', <String, dynamic>{'trip': tripKey});
    await _persistFallbackTelemetry();
    notifyListeners();
  }

  Future<void> _syncTripsToNative() async {
    _lastNativeAutoSession = null;
    final List<Map<String, dynamic>> chronological = _trips.reversed
        .map((TripRecord t) => t.toJson())
        .toList(growable: false);
    final String encoded = jsonEncode(chronological);
    await _invokeNative('setHistory', <String, dynamic>{'history': encoded});
    await _persistFallbackTelemetry();
    await syncWidgetState();
  }

  Future<void> addManualTrip({
    required DateTime startTime,
    required Duration duration,
    required double distanceKm,
    String title = '',
    String note = '',
  }) async {
    final int startMs = startTime.millisecondsSinceEpoch;
    final int endMs = startTime.add(duration).millisecondsSinceEpoch;
    final double meters = math.max(0.0, distanceKm * 1000.0);
    final double hours = math.max(1.0 / 3600.0, duration.inSeconds / 3600.0);
    final double avg = (distanceKm / hours).clamp(0.0, 250.0);
    final TripRecord record = TripRecord(
      id: 'manual_$startMs',
      startMs: startMs,
      endMs: endMs,
      distanceMeters: meters,
      topSpeedKmh: avg,
      avgSpeedKmh: avg,
      route: const <List<double>>[],
      title: title.trim(),
      note: note.trim(),
    );
    _trips = <TripRecord>[record, ..._trips]
      ..sort((TripRecord a, TripRecord b) => b.startMs.compareTo(a.startMs));
    _totalMeters += meters;
    await _invokeNative('calibrate', <String, dynamic>{'km': totalKm});
    await _syncTripsToNative();
    notifyListeners();
  }

  Future<void> updateTrip(TripRecord updated) async {
    _trips = _trips
        .map((TripRecord item) => item.id == updated.id ? updated : item)
        .toList();
    await _syncTripsToNative();
    notifyListeners();
  }

  Future<void> deleteTrip(String tripId) async {
    _trips = _trips.where((TripRecord item) => item.id != tripId).toList();
    await _syncTripsToNative();
    notifyListeners();
  }

  Future<void> markMaintenanceServiced(
    String id, {
    double? customOdometerKm,
    String? note,
  }) async {
    final double serviceOdo = customOdometerKm ?? totalKm;
    _maintenance = _maintenance.map((MaintenanceItem item) {
      if (item.id != id) return item;
      return item.copyWith(
        lastServiceKm: serviceOdo,
        enabled: true,
        note: note ?? item.note,
      );
    }).toList();
    await _persistMaintenance();
    await syncWidgetState();
    notifyListeners();
  }

  Future<void> updateMaintenanceItem(MaintenanceItem updated) async {
    _maintenance = _maintenance
        .map((MaintenanceItem item) => item.id == updated.id ? updated : item)
        .toList();
    await _persistMaintenance();
    await syncWidgetState();
    notifyListeners();
  }

  Future<void> resetMaintenanceDefaults() async {
    _maintenance = MaintenanceItem.defaultCatalog();
    await _persistMaintenance();
    await syncWidgetState();
    notifyListeners();
  }

  Future<void> addFuelLog({
    required double liters,
    required double pricePerLiterRp,
    double? odometerKm,
    bool fullTank = true,
    String note = '',
  }) async {
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final FuelLogEntry entry = FuelLogEntry(
      id: 'fuel_$nowMs',
      timestampMs: nowMs,
      odometerKm: odometerKm ?? totalKm,
      liters: liters,
      pricePerLiterRp: pricePerLiterRp,
      fullTank: fullTank,
      note: note.trim(),
    );
    _fuelLogs = <FuelLogEntry>[entry, ..._fuelLogs]
      ..sort((FuelLogEntry a, FuelLogEntry b) =>
          b.timestampMs.compareTo(a.timestampMs));
    await _persistFuelLogs();
    notifyListeners();
  }

  Future<void> deleteFuelLog(String id) async {
    _fuelLogs = _fuelLogs.where((FuelLogEntry e) => e.id != id).toList();
    await _persistFuelLogs();
    notifyListeners();
  }

  String buildBackupJson({DateTime? now}) {
    final DateTime timestamp = (now ?? DateTime.now()).toUtc();
    final Map<String, dynamic> document = <String, dynamic>{
      'app': 'MOTO ODO',
      'schemaVersion': 2,
      'appVersion': '2.2.0',
      'exportedAt': timestamp.toIso8601String(),
      'odometer': <String, dynamic>{
        'totalMeters': double.parse(_totalMeters.toStringAsFixed(2)),
        'totalKm': double.parse(totalKm.toStringAsFixed(3)),
        'tripAMeters': double.parse(_tripAMeters.toStringAsFixed(2)),
        'tripBMeters': double.parse(_tripBMeters.toStringAsFixed(2)),
      },
      'trips': _trips.map((TripRecord t) => t.toJson()).toList(),
      'maintenance':
          _maintenance.map((MaintenanceItem m) => m.toJson()).toList(),
      'fuelLogs': _fuelLogs.map((FuelLogEntry f) => f.toJson()).toList(),
      'settings': _settings.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(document);
  }

  static BackupValidationResult validateBackupJson(String rawContent) {
    final String trimmed = rawContent.trim();
    if (trimmed.isEmpty) {
      return BackupValidationResult.invalid('File JSON kosong.');
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return BackupValidationResult.invalid(
        'Format JSON tidak valid atau file rusak.',
      );
    } catch (_) {
      return BackupValidationResult.invalid(
        'Tidak dapat membaca struktur file cadangan.',
      );
    }

    if (decoded is! Map) {
      return BackupValidationResult.invalid(
        'Akar dokumen JSON harus berupa objek.',
      );
    }

    final Map<String, dynamic> root = Map<String, dynamic>.from(decoded);
    if (root['app'] != 'MOTO ODO') {
      return BackupValidationResult.invalid(
        'File ini bukan cadangan resmi MOTO ODO (atribut "app" tidak sesuai).',
      );
    }

    final dynamic schemaVer = root['schemaVersion'];
    if (schemaVer is! int || schemaVer < 1 || schemaVer > 5) {
      return BackupValidationResult.invalid(
        'Versi skema cadangan tidak didukung.',
      );
    }

    final dynamic odoRaw = root['odometer'];
    if (odoRaw is! Map) {
      return BackupValidationResult.invalid(
        'Bagian "odometer" hilang atau tidak valid.',
      );
    }
    final double? totalMeters = (odoRaw['totalMeters'] as num?)?.toDouble();
    final double tripAMeters =
        ((odoRaw['tripAMeters'] as num?)?.toDouble() ?? 0.0);
    final double tripBMeters =
        ((odoRaw['tripBMeters'] as num?)?.toDouble() ?? 0.0);
    if (totalMeters == null ||
        !totalMeters.isFinite ||
        totalMeters < 0 ||
        !tripAMeters.isFinite ||
        tripAMeters < 0 ||
        !tripBMeters.isFinite ||
        tripBMeters < 0) {
      return BackupValidationResult.invalid(
        'Nilai jarak odometer pada file cadangan tidak valid.',
      );
    }

    final dynamic tripsRaw = root['trips'];
    if (tripsRaw is! List) {
      return BackupValidationResult.invalid(
        'Bagian "trips" (riwayat perjalanan) harus berupa daftar.',
      );
    }
    final List<TripRecord> parsedTrips = <TripRecord>[];
    for (int i = 0; i < tripsRaw.length; i++) {
      final TripRecord? t =
          TripRecord.tryFromDynamic(tripsRaw[i], fallbackIndex: i);
      if (t == null) {
        return BackupValidationResult.invalid(
          'Data perjalanan ke-${i + 1} rusak atau memiliki format tidak valid.',
        );
      }
      parsedTrips.add(t);
    }
    parsedTrips
        .sort((TripRecord a, TripRecord b) => b.startMs.compareTo(a.startMs));

    final dynamic maintRaw = root['maintenance'];
    if (maintRaw is! List) {
      return BackupValidationResult.invalid(
        'Bagian "maintenance" (perawatan motor) harus berupa daftar.',
      );
    }
    final Map<String, MaintenanceItem> defaultsById = <String, MaintenanceItem>{
      for (final MaintenanceItem item in MaintenanceItem.defaultCatalog())
        item.id: item,
    };
    final List<MaintenanceItem> parsedMaint = <MaintenanceItem>[];
    for (int i = 0; i < maintRaw.length; i++) {
      final MaintenanceItem? m =
          MaintenanceItem.tryFromDynamic(maintRaw[i], defaultsById);
      if (m == null) {
        return BackupValidationResult.invalid(
          'Item perawatan ke-${i + 1} pada file cadangan tidak valid.',
        );
      }
      parsedMaint.add(m);
    }
    for (final MaintenanceItem def in MaintenanceItem.defaultCatalog()) {
      if (!parsedMaint.any((MaintenanceItem e) => e.id == def.id)) {
        parsedMaint.add(def);
      }
    }

    final List<FuelLogEntry> parsedFuel = <FuelLogEntry>[];
    if (root.containsKey('fuelLogs')) {
      final dynamic fuelRaw = root['fuelLogs'];
      if (fuelRaw is! List) {
        return BackupValidationResult.invalid(
          'Bagian "fuelLogs" pada file cadangan tidak valid.',
        );
      }
      for (int i = 0; i < fuelRaw.length; i++) {
        final FuelLogEntry? f =
            FuelLogEntry.tryFromDynamic(fuelRaw[i], fallbackIndex: i);
        if (f == null) {
          return BackupValidationResult.invalid(
            'Catatan BBM ke-${i + 1} rusak atau bernilai negatif.',
          );
        }
        parsedFuel.add(f);
      }
      parsedFuel.sort((FuelLogEntry a, FuelLogEntry b) =>
          b.timestampMs.compareTo(a.timestampMs));
    }

    final dynamic settingsRaw = root['settings'];
    if (settingsRaw is! Map) {
      return BackupValidationResult.invalid(
        'Bagian "settings" (pengaturan) hilang atau tidak valid.',
      );
    }
    final AppSettingsData parsedSettings =
        AppSettingsData.fromMap(Map<String, dynamic>.from(settingsRaw));

    final String exportedAt =
        (root['exportedAt'] as String?)?.trim().isNotEmpty == true
            ? (root['exportedAt'] as String).trim()
            : '-';

    return BackupValidationResult.valid(
      ValidatedBackupPayload(
        exportedAtIso: exportedAt,
        totalOdometerMeters: totalMeters,
        tripAMeters: tripAMeters,
        tripBMeters: tripBMeters,
        trips: parsedTrips,
        maintenance: parsedMaint,
        fuelLogs: parsedFuel,
        settings: parsedSettings,
      ),
    );
  }

  Future<bool> applyValidatedBackup(ValidatedBackupPayload payload) async {
    _busy = true;
    notifyListeners();
    try {
      final List<Map<String, dynamic>> chronologicalTrips = payload.trips.reversed
          .map((TripRecord t) => t.toJson())
          .toList(growable: false);

      await _invokeNative('replaceData', <String, dynamic>{
        'total': payload.totalOdometerMeters,
        'tripA': payload.tripAMeters,
        'tripB': payload.tripBMeters,
        'history': jsonEncode(chronologicalTrips),
      });

      _isRunning = false;
      _isPaused = false;
      _speedKmh = 0.0;
      _activeDistanceMeters = 0.0;
      _elapsedMs = 0;
      _activeRoute = <List<double>>[];

      _totalMeters = payload.totalOdometerMeters;
      _tripAMeters = payload.tripAMeters;
      _tripBMeters = payload.tripBMeters;
      _trips = List<TripRecord>.from(payload.trips);
      _maintenance = List<MaintenanceItem>.from(payload.maintenance);
      _fuelLogs = List<FuelLogEntry>.from(payload.fuelLogs);
      _settings = payload.settings;

      await _persistSettings();
      await _persistMaintenance();
      await _persistFuelLogs();
      await _persistFallbackTelemetry();
      await _invokeNative('screen', <String, dynamic>{
        'enabled': _settings.keepScreenOn,
      });
      await refreshNativeSnapshot();
      await syncWidgetState(autoChanged: true);
      return true;
    } catch (_) {
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> resetAllData() async {
    const ValidatedBackupPayload empty = ValidatedBackupPayload(
      exportedAtIso: '-',
      totalOdometerMeters: 0.0,
      tripAMeters: 0.0,
      tripBMeters: 0.0,
      trips: <TripRecord>[],
      maintenance: <MaintenanceItem>[],
      fuelLogs: <FuelLogEntry>[],
      settings: AppSettingsData(),
    );
    await applyValidatedBackup(
      ValidatedBackupPayload(
        exportedAtIso: empty.exportedAtIso,
        totalOdometerMeters: 0.0,
        tripAMeters: 0.0,
        tripBMeters: 0.0,
        trips: const <TripRecord>[],
        maintenance: MaintenanceItem.defaultCatalog(),
        fuelLogs: const <FuelLogEntry>[],
        settings: const AppSettingsData(),
      ),
    );
  }

  Future<SafSaveOutcome> exportBackupJsonViaSaf() async {
    final DateTime now = DateTime.now();
    final String stamp = OdoFormatters.formatBackupTimestamp(now);
    final String fileName = 'moto-odo-backup-$stamp.json';
    final String content = buildBackupJson(now: now);
    return saveDocumentViaSaf(
      fileName: fileName,
      mimeType: 'application/json',
      content: content,
    );
  }

  Future<SafSaveOutcome> saveDocumentViaSaf({
    required String fileName,
    required String mimeType,
    required String content,
  }) async {
    try {
      final dynamic res = await _channel.invokeMethod<dynamic>(
        'saveDocument',
        <String, dynamic>{
          'fileName': fileName,
          'mimeType': mimeType,
          'content': content,
        },
      );
      if (res is Map) {
        if (res['saved'] == true) {
          return SafSaveOutcome(
            saved: true,
            fileName: (res['name'] as String?) ?? fileName,
          );
        }
        if (res['cancelled'] == true) {
          return const SafSaveOutcome(saved: false, cancelled: true);
        }
      }
      return const SafSaveOutcome(
        saved: false,
        errorMessage: 'Penyimpanan dibatalkan atau tidak didukung.',
      );
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: content));
      return SafSaveOutcome(
        saved: true,
        fileName: '$fileName (disalin ke papan klip)',
      );
    } on PlatformException catch (e) {
      return SafSaveOutcome(
        saved: false,
        errorMessage: e.message ?? 'Gagal mengekspor dokumen.',
      );
    }
  }

  Future<SafPickOutcome> pickBackupJsonViaSaf() async {
    try {
      final dynamic res = await _channel.invokeMethod<dynamic>('openDocument');
      if (res is Map) {
        if (res['picked'] == true && res['content'] is String) {
          return SafPickOutcome(
            picked: true,
            fileName: res['name'] as String?,
            content: res['content'] as String,
          );
        }
        if (res['cancelled'] == true) {
          return const SafPickOutcome(picked: false, cancelled: true);
        }
      }
      return const SafPickOutcome(
        picked: false,
        errorMessage: 'Tidak ada file yang dipilih.',
      );
    } on MissingPluginException {
      return const SafPickOutcome(
        picked: false,
        errorMessage: 'Pemilih file SAF memerlukan perangkat Android.',
      );
    } on PlatformException catch (e) {
      return SafPickOutcome(
        picked: false,
        errorMessage: e.message ?? 'Gagal membaca file JSON.',
      );
    }
  }

  Future<void> shareText({required String title, required String text}) async {
    try {
      await _channel.invokeMethod<dynamic>('shareText', <String, dynamic>{
        'title': title,
        'text': text,
      });
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  String buildTripsCsv() {
    final StringBuffer sb = StringBuffer();
    sb.writeln(
      'id,tanggal_mulai,tanggal_selesai,jarak_km,durasi_detik,kecepatan_rata_kmj,kecepatan_maks_kmj,judul,catatan',
    );
    for (final TripRecord t in _trips) {
      final String safeTitle = t.title.replaceAll('"', '""');
      final String safeNote = t.note.replaceAll('"', '""');
      sb.writeln(
        '${t.id},${t.startTime.toIso8601String()},${t.endTime.toIso8601String()},'
        '${t.distanceKm.toStringAsFixed(3)},${t.duration.inSeconds},'
        '${t.avgSpeedKmh.toStringAsFixed(1)},${t.topSpeedKmh.toStringAsFixed(1)},'
        '"$safeTitle","$safeNote"',
      );
    }
    return sb.toString();
  }

  String buildTripGpx(TripRecord trip) {
    final StringBuffer sb = StringBuffer();
    sb.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    sb.writeln(
      '<gpx version="1.1" creator="MOTO ODO v2.2" xmlns="http://www.topografix.com/GPX/1/1">',
    );
    sb.writeln('  <metadata>');
    sb.writeln(
      '    <name>${_escapeXml(trip.title.isEmpty ? OdoFormatters.formatTripDate(trip.startTime) : trip.title)}</name>',
    );
    sb.writeln('    <time>${trip.startTime.toUtc().toIso8601String()}</time>');
    sb.writeln('  </metadata>');
    sb.writeln('  <trk>');
    sb.writeln(
      '    <name>Perjalanan ${OdoFormatters.formatDistanceKm(trip.distanceKm, decimals: 2)}</name>',
    );
    sb.writeln('    <trkseg>');
    for (final List<double> pt in trip.route) {
      if (pt.length >= 2) {
        sb.writeln(
          '      <trkpt lat="${pt[1].toStringAsFixed(6)}" lon="${pt[0].toStringAsFixed(6)}"></trkpt>',
        );
      }
    }
    sb.writeln('    </trkseg>');
    sb.writeln('  </trk>');
    sb.writeln('</gpx>');
    return sb.toString();
  }

  String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  @override
  void dispose() {
    _telemetrySub?.cancel();
    super.dispose();
  }
}
