import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_odo/core/app_state.dart';
import 'package:moto_odo/core/asset_registry.dart';
import 'package:moto_odo/core/dark_map_engine.dart';
import 'package:moto_odo/core/formatters.dart';
import 'package:moto_odo/core/hybrid_heading_controller.dart';
import 'package:moto_odo/screens/dashboard_tab.dart';
import 'package:moto_odo/screens/history_tab.dart';
import 'package:moto_odo/theme/app_theme.dart';
import 'package:moto_odo/widgets/animations/fuel_level_anim.dart';
import 'package:moto_odo/widgets/animations/odometer_roll_anim.dart';
import 'package:moto_odo/widgets/animations/odo_lottie_pulse.dart';
import 'package:moto_odo/widgets/animations/page_transition.dart';
import 'package:moto_odo/widgets/animations/service_alert_pulse.dart';
import 'package:moto_odo/widgets/animations/speed_gauge_anim.dart';
import 'package:moto_odo/widgets/animations/splash_logo_sequence.dart';
import 'package:moto_odo/widgets/animations/splash_reveal.dart';
import 'package:moto_odo/widgets/animations/tracking_indicator.dart';
import 'package:moto_odo/widgets/gta_maplibre_view.dart';
import 'package:moto_odo/widgets/moto_odo_gta_widget_card.dart';
import 'package:moto_odo/widgets/odo_bottom_nav.dart';
import 'package:moto_odo/widgets/odo_illustration_header.dart';
import 'package:moto_odo/widgets/route_canvas.dart';
import 'package:moto_odo/widgets/trip_route_thumbnail.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('OdoFormatters id_ID locale formatting', () {
    test('formats decimals with comma and dots for thousands', () {
      expect(OdoFormatters.formatDecimal(510.3, decimals: 1), '510,3');
      expect(OdoFormatters.formatDecimal(18676.0, decimals: 0), '18.676');
      expect(OdoFormatters.formatDecimal(12345.67, decimals: 2), '12.345,67');
      expect(OdoFormatters.formatDistanceKm(64.4), '64,4 km');
      expect(OdoFormatters.formatSpeed(31.1), '31,1 km/j');
      expect(OdoFormatters.formatRupiah(45000), 'Rp 45.000');
    });

    test('formats clock duration HH:mm:ss', () {
      expect(
        OdoFormatters.formatDurationClock(
          const Duration(hours: 8, minutes: 18, seconds: 12),
        ),
        '08:18:12',
      );
    });

    test('parses flexible Indonesian and standard numbers', () {
      expect(OdoFormatters.parseFlexibleDouble('510,3'), closeTo(510.3, 1e-6));
      expect(
        OdoFormatters.parseFlexibleDouble('18.676,5'),
        closeTo(18676.5, 1e-6),
      );
      expect(OdoFormatters.parseFlexibleDouble('42.5'), closeTo(42.5, 1e-6));
    });
  });

  group('AssetRegistry completeness', () {
    test('maps 63 unique icons, 5 illustrations, 6 branding, 6 empty states', () {
      expect(AssetRegistry.allIcons.toSet().length, 63);
      expect(AssetRegistry.allIllustrations.length, 5);
      expect(AssetRegistry.allBranding.length, 6);
      expect(AssetRegistry.emptyStateSvgByKey.length, 6);
    });
  });

  group('OdoIllustrationHeader and OdoScrollPage layout', () {
    testWidgets('preserves top status bar inset inside OdoScrollPage and uses 3-stop gradient', (
      WidgetTester tester,
    ) async {
      const double statusBarTop = 34.0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              padding: EdgeInsets.only(top: statusBarTop),
              viewPadding: EdgeInsets.only(top: statusBarTop),
            ),
            child: Scaffold(
              body: OdoScrollPage(
                header: const OdoIllustrationHeader(
                  illustrationAsset: AssetRegistry.illustrationDashboard,
                  title: 'Selamat Pagi',
                  subtitle: 'Perjalananmu hari ini',
                  contentHeight: AppLayout.headerHeight,
                ),
                children: const <Widget>[
                  SizedBox(height: 100),
                ],
              ),
            ),
          ),
        ),
      );

      final Size headerSize = tester.getSize(find.byType(OdoIllustrationHeader));
      expect(
        headerSize.height,
        greaterThanOrEqualTo(statusBarTop + AppLayout.headerHeight),
      );

      final DecoratedBox gradientBox = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .firstWhere((DecoratedBox box) {
        final Decoration dec = box.decoration;
        return dec is BoxDecoration && dec.gradient is LinearGradient;
      });
      final LinearGradient gradient =
          (gradientBox.decoration as BoxDecoration).gradient! as LinearGradient;
      expect(gradient.colors, const <Color>[
        Color(0x590B1112),
        Color(0x260B1112),
        Color(0xFF0B1112),
      ]);
      expect(gradient.stops, const <double>[0.0, 0.48, 1.0]);
    });
  });

  group('Animations respect OS disableAnimations and user reduceMotion', () {
    testWidgets('renders static states without active repeat tickers under OS disableAnimations', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: Column(
                children: const <Widget>[
                  SplashReveal(
                    reduceMotion: false,
                    child: SplashLogoSequence(
                      reduceMotion: false,
                      logo: SizedBox(width: 24, height: 24),
                      wordmark: Text('MOTO ODO'),
                    ),
                  ),
                  OdometerRollAnim(targetKm: 510.3, reduceMotion: false),
                  SpeedGaugeAnim(speedKmh: 65.0, reduceMotion: false, size: 120),
                  FuelLevelAnim(levelFraction: 0.35, reduceMotion: false),
                  ServiceAlertPulse(urgent: true, reduceMotion: false),
                  TrackingIndicator(active: true, reduceMotion: false),
                  SplashPulseLottie(reduceMotion: false, size: 48),
                  CockpitRadarLottie(active: true, reduceMotion: false, size: 24),
                  OdoPageTransition(
                    currentIndex: 0,
                    reduceMotion: false,
                    child: Text('Tab 0'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.textContaining('510,3'), findsOneWidget);
      expect(find.text('MOTO ODO'), findsOneWidget);
    });

    testWidgets('OdoBottomNav enforces >=48dp touch targets and updates tab index', (
      WidgetTester tester,
    ) async {
      int tappedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            bottomNavigationBar: OdoBottomNav(
              currentIndex: 0,
              onTap: (int idx) => tappedIndex = idx,
            ),
          ),
        ),
      );

      final Finder historyTab = find.byTooltip('Riwayat');
      expect(tester.getSize(historyTab).height, greaterThanOrEqualTo(48.0));
      expect(tester.getSize(historyTab).width, greaterThanOrEqualTo(48.0));
      await tester.tap(historyTab);
      expect(tappedIndex, 1);
    });
  });

  group('Phase 5 Home Screen Widget synchronization & Data Protection', () {
    const MethodChannel channel = MethodChannel('com.motoodo.app/telemetry');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('syncs odometer, preserves permanent odometer when deleting history, and validates backup v2', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final List<MethodCall> recordedCalls = <MethodCall>[];
      Map<String, dynamic> mockSnapshot = <String, dynamic>{
        'total': 514900.0,
        'tripA': 262900.0,
        'tripB': 64400.0,
        'history': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'trip_1',
            'start': 1700000000000,
            'end': 1700000780000,
            'distance': 4540.0,
            'top': 48.7,
            'average': 20.9,
            'route': <List<double>>[
              <double>[106.8200, -6.1800],
              <double>[106.8240, -6.1770],
            ],
          },
          <String, dynamic>{
            'id': 'trip_2',
            'start': 1700010000000,
            'end': 1700010720000,
            'distance': 5110.0,
            'top': 56.3,
            'average': 25.6,
            'route': <List<double>>[
              <double>[106.8300, -6.1700],
              <double>[106.8350, -6.1650],
            ],
          },
        ]),
        'activeRoute': '[]',
        'running': false,
        'paused': false,
        'navTarget': 'history',
        'widgetAutoTracking': false,
      };

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        recordedCalls.add(call);
        if (call.method == 'snapshot') {
          return mockSnapshot;
        }
        if (call.method == 'syncWidget') {
          return true;
        }
        return null;
      });

      final AppState appState = AppState();
      await appState.refreshNativeSnapshot();
      expect(appState.totalKm, closeTo(514.9, 1e-3));
      expect(appState.trips.length, 2);

      // Menghapus riwayat perjalanan TIDAK boleh mengurangi total odometer permanen
      await appState.deleteTrip('trip_1');
      expect(appState.trips.length, 1);
      expect(appState.totalKm, closeTo(514.9, 1e-3));

      // Verifikasi kompatibilitas ekspor & validasi Backup JSON schemaVersion 2
      final String backupJson = appState.buildBackupJson();
      final BackupValidationResult validation =
          AppState.validateBackupJson(backupJson);
      expect(validation.isValid, isTrue);
      expect(validation.payload!.totalOdometerMeters, closeTo(514900.0, 1.0));
      expect(validation.payload!.trips.length, 1);

      // Verifikasi deep-link widget ke trip tertentu
      mockSnapshot = <String, dynamic>{
        'total': 514900.0,
        'tripA': 262900.0,
        'tripB': 64400.0,
        'history': mockSnapshot['history'],
        'activeRoute': '[]',
        'running': false,
        'paused': false,
        'navTarget': 'trip:trip_2',
      };
      await appState.refreshNativeSnapshot();
      expect(appState.selectedTab, 1);
      expect(appState.consumePendingWidgetTripId(), 'trip_2');

      // Verifikasi hanya 3 item (oil, brake, service) pada widgetSummaryMaintenanceTiles
      expect(
        appState.widgetSummaryMaintenanceTiles
            .map((MaintenanceItem e) => e.id)
            .toList(),
        <String>['oil', 'brake', 'service'],
      );
      appState.dispose();
    });
  });

  group('Phase 6 2D Navy Map Engine, All Trips History Map, & 4x2 Widget Card', () {
    test('Web Mercator projection, multi-route bounds, start arrow angle, and maintenance color ratio', () {
      const double lon = 106.827153;
      const double lat = -6.175392;
      final double nx = DarkMapViewport.lonToNormX(lon);
      final double ny = DarkMapViewport.latToNormY(lat);
      expect(DarkMapViewport.normXToLon(nx), closeTo(lon, 1e-5));
      expect(DarkMapViewport.normYToLat(ny), closeTo(lat, 1e-5));

      final DarkMapViewport multiVp = DarkMapViewport.fitMultiRoutes(
        routes: const <List<List<double>>>[
          <List<double>>[
            <double>[106.80, -6.20],
            <double>[106.82, -6.18],
          ],
          <List<double>>[
            <double>[106.85, -6.15],
            <double>[106.88, -6.12],
          ],
        ],
        canvasSize: const Size(320, 200),
        padding: 36.0,
        paddingFraction: 0.20,
      );
      expect(multiVp.centerLon, closeTo(106.84, 0.01));
      expect(multiVp.centerLat, closeTo(-6.16, 0.01));

      final DarkMapViewport closeUpVp = DarkMapViewport.fitMultiRoutes(
        routes: const <List<List<double>>>[
          <List<double>>[
            <double>[106.80, -6.20],
            <double>[106.82, -6.18],
          ],
          <List<double>>[
            <double>[106.85, -6.15],
            <double>[106.88, -6.12],
          ],
        ],
        canvasSize: const Size(320, 200),
        padding: 14.0,
        zoomOffset: 1.75,
        focusLatestOnCloseUp: true,
      );
      expect(closeUpVp.zoom, greaterThan(multiVp.zoom + 1.4));

      // Verifikasi warna maintenance berdasarkan remainingRatio (>30% hijau, 10-30% amber, <10% merah)
      const MaintenanceItem sampleOil = MaintenanceItem(
        id: 'oil',
        name: 'Oli Mesin',
        shortLabel: 'Oli',
        iconAsset: AssetRegistry.maintOil,
        accentColorHex: 0xFF49CDA5,
        intervalKm: 1000.0,
        lastServiceKm: 0.0,
      );
      expect(
        MotoOdoGtaWidgetCard.maintenanceStatusColor(sampleOil, 500.0),
        AppColors.active, // 50% tersisa -> Hijau
      );
      expect(
        MotoOdoGtaWidgetCard.maintenanceStatusColor(sampleOil, 700.0),
        AppColors.warning, // 30% tersisa (batas) -> Amber
      );
      expect(
        MotoOdoGtaWidgetCard.maintenanceStatusColor(sampleOil, 900.0),
        AppColors.warning, // 10% tersisa (batas) -> Amber
      );
      expect(
        MotoOdoGtaWidgetCard.maintenanceStatusColor(sampleOil, 950.0),
        AppColors.danger, // 5% tersisa -> Merah
      );

      // Verifikasi simplifyRoute ultra-halus (tolerance = 0.000015 ~1.5m) memangkas titik lurus
      // namun menjaga tikungan presisi & di-memoize di memori
      final List<List<double>> denseRoute = List<List<double>>.generate(
        200,
        (int i) {
          final double t = i / 199.0;
          final double bend = (i > 90 && i < 110) ? 0.0025 : 0.0;
          return <double>[106.80 + t * 0.05, -6.20 + t * 0.05 + bend];
        },
      );
      final List<List<double>> simplified =
          RouteGeometrySimplifier.simplifyRoute(
        denseRoute,
        tolerance: 0.000015,
        cacheKey: 'test_dense_route',
      );
      expect(simplified.length, lessThan(denseRoute.length ~/ 4));
      expect(
        identical(
          simplified,
          RouteGeometrySimplifier.simplifyRoute(
            denseRoute,
            tolerance: 0.000015,
            cacheKey: 'test_dense_route',
          ),
        ),
        isTrue,
      );

      // Verifikasi setiap trip dipisah menjadi Feature LineString tersendiri di GeoJSON FeatureCollection
      // dan trip tunggal mempertahankan 100% titik GPS asli
      final Map<String, dynamic> singleFc =
          RouteGeometrySimplifier.buildGeoJsonFeatureCollection(
        <MapRouteEntry>[
          MapRouteEntry(id: 'single', points: denseRoute, selected: true),
        ],
      );
      final List<dynamic> singleFeatures = singleFc['features'] as List<dynamic>;
      expect(singleFeatures.length, 1);
      expect(
        ((singleFeatures.first as Map<String, dynamic>)['geometry']
            as Map<String, dynamic>)['type'],
        'LineString',
      );
      expect(
        (((singleFeatures.first as Map<String, dynamic>)['geometry']
                as Map<String, dynamic>)['coordinates'] as List<dynamic>)
            .length,
        denseRoute.length,
      );

      final Map<String, dynamic> multiFc =
          RouteGeometrySimplifier.buildGeoJsonFeatureCollection(
        const <MapRouteEntry>[
          MapRouteEntry(
            id: 'trip_a',
            points: <List<double>>[
              <double>[106.80, -6.20],
              <double>[106.81, -6.19],
            ],
          ),
          MapRouteEntry(
            id: 'trip_b',
            points: <List<double>>[
              <double>[106.85, -6.15],
              <double>[106.86, -6.14],
            ],
          ),
        ],
      );
      expect((multiFc['features'] as List<dynamic>).length, 2);

      // Verifikasi HybridHeadingController: Kompas (< 5 km/h) dengan shortest-angle lerp (0.25)
      // dan GPS Course (>= 5 km/h)
      expect(
        HybridHeadingController.shortestAngleLerp(355.0, 5.0, factor: 0.25),
        closeTo(357.5, 1e-4),
      );
      final HybridHeadingController heading = HybridHeadingController(
        initialBearingDeg: 0.0,
        autoStart: false,
      );
      // Diam (0 km/h): putar HP ke kanan (90°), lalu berbalik ke belakang (180°)
      heading.onCompassReading(90.0);
      expect(heading.smoothBearing, closeTo(90.0, 1e-4));
      heading.onCompassReading(180.0);
      expect(heading.smoothBearing, closeTo(112.5, 1e-4)); // 90 + (180-90)*0.25
      expect(heading.shouldUpdateCamera(90.0), isTrue);

      // Berkendara >= 5 km/h: beralih ke GPS heading
      heading.updateTelemetry(speedKmh: 28.0, gpsHeadingDeg: 270.0);
      expect(heading.isUsingGpsCourse, isTrue);
      heading.dispose();
    });

    testWidgets('RouteCanvas renders Night / Day / Rute Offline modes and Semua Rute button', (
      WidgetTester tester,
    ) async {
      DarkMapTileProvider.instance.setNetworkDisabledForTests(true);
      const List<MapRouteEntry> multiEntries = <MapRouteEntry>[
        MapRouteEntry(
          id: 't1',
          points: <List<double>>[
            <double>[106.8200, -6.1800],
            <double>[106.8240, -6.1770],
          ],
        ),
        MapRouteEntry(
          id: 't2',
          points: <List<double>>[
            <double>[106.8310, -6.1720],
            <double>[106.8360, -6.1680],
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: const <Widget>[
                RouteCanvas(
                  points: <List<double>>[],
                  multiRoutes: multiEntries,
                  height: 210.0,
                  interactive: true,
                  distanceBadgeText: '9,65 km',
                ),
                TripRouteThumbnail(
                  route: <List<double>>[
                    <double>[106.8200, -6.1800],
                    <double>[106.8240, -6.1770],
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(DarkMapTileProvider.userAgentPackageName, 'com.motoodo.app');
      expect(
        DarkMapTileProvider.openFreeMapStyleUrl,
        'https://tiles.openfreemap.org/styles/positron',
      );
      expect(find.text('Semua Rute'), findsOneWidget);
      expect(find.textContaining('© OpenStreetMap'), findsOneWidget);

      await tester.tap(find.text('Day'));
      await tester.pump();
      expect(find.textContaining('Day • Z'), findsOneWidget);

      await tester.tap(find.text('Offline'));
      await tester.pump();
      expect(find.text('Rute Offline'), findsOneWidget);
    });

    testWidgets('Auto Track and navigation arrow on the dashboard widget', (tester) async {
      final trip = TripRecord.tryFromDynamic(<String, dynamic>{
        'id': 'heatmap', 'start': 1000, 'end': 2000, 'distance': 10,
        'source': 'auto_track', 'route': <List<double>>[
          <double>[112.7, -7.6, 15, 1000], <double>[112.701, -7.6, 65, 2000],
        ],
      })!;
      expect(trip.toJson()['route'], trip.route);
      expect(trip.route.last[2], 65);
      final heatmap = RouteGeometrySimplifier.buildGeoJsonFeatureCollection(
        <MapRouteEntry>[MapRouteEntry(id: trip.id, points: trip.route)],
      );
      expect((heatmap['features'] as List).single['properties']['speedColor'], '#EF5350');

      const channel = MethodChannel('com.motoodo.app/telemetry');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      bool gps = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'snapshot') return <String, dynamic>{'gpsAvailable': gps, 'total': 80000.0};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final state = AppState();
      await state.refreshNativeSnapshot();
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: SizedBox(width: 360, child: MotoOdoGtaWidgetCard(state: state)),
      )));
      expect(state.totalEstimatedFuelLiters, 2.0);
      expect(state.totalEstimatedFuelCostRp, 20000.0);
      expect(find.byTooltip('Tutup hasil sesi'), findsNothing);
      final button = find.byKey(const ValueKey<String>('widget_4x2_auto_tracking_btn'));
      Color? fill() => tester.widget<Material>(button).color;
      expect(fill(), const Color(0xFF402127));
      gps = true;
      await state.refreshNativeSnapshot();
      await tester.pump();
      expect(fill(), const Color(0xFF19332D));
      await tester.tap(button);
      await tester.pump();
      expect(state.settings.autoTracking, isFalse);
      expect(fill(), const Color(0xFF1A2029));
      gps = false;
      await state.refreshNativeSnapshot();
      await tester.pump();
      expect(fill(), const Color(0xFF1A2029));
      final arrow = find.byKey(const ValueKey<String>('navigation_arrow'));
      expect(arrow, findsNothing);
      expect(find.text('Belum ada rute GPS'), findsOneWidget);
      await tester.pumpWidget(const MaterialApp(home: GtaMapLibre3DNavigationMap(
        routePoints: <List<double>>[<double>[112.7, -7.6]],
        liveLon: 112.7, liveLat: -7.6, isGpsRunning: true,
        distanceBadgeText: '0,00 km', speedKmh: 0,
      )));
      await tester.pump();
      expect(arrow, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });

    testWidgets('Dashboard bottom MotoOdoGtaWidgetCard (with Pasang Widget button & All-Trips map) and HistoryTab render without overflow', (
      WidgetTester tester,
    ) async {
      DarkMapTileProvider.instance.setNetworkDisabledForTests(true);
      const MethodChannel channel = MethodChannel('com.motoodo.app/telemetry');
      bool pinRequested = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'requestPinWidget') {
          pinRequested = true;
          return <String, dynamic>{'supported': true, 'pinned': true};
        }
        if (call.method == 'snapshot') {
          return <String, dynamic>{
            'total': 514900.0,
            'tripA': 262900.0,
            'tripB': 12000.0,
            'history': jsonEncode(<Map<String, dynamic>>[
              // Trip mikro 0,01 km (10 meter) paling baru — HARUS dilewati agar Widget 4x2 tidak nyangkut 0,01 km!
              <String, dynamic>{
                'id': 'trip_micro_10m',
                'start': DateTime.now()
                    .subtract(const Duration(minutes: 15))
                    .millisecondsSinceEpoch,
                'end': DateTime.now()
                    .subtract(const Duration(minutes: 14))
                    .millisecondsSinceEpoch,
                'distance': 10.0,
                'top': 4.0,
                'average': 2.0,
                'route': <List<double>>[
                  <double>[106.8200, -6.1800],
                  <double>[106.8201, -6.1800],
                ],
              },
              <String, dynamic>{
                'id': 'trip_a',
                'start': DateTime.now()
                    .subtract(const Duration(hours: 2))
                    .millisecondsSinceEpoch,
                'end': DateTime.now()
                    .subtract(const Duration(hours: 1, minutes: 47))
                    .millisecondsSinceEpoch,
                'distance': 4540.0,
                'top': 48.7,
                'average': 20.9,
                'route': <List<double>>[
                  <double>[106.8200, -6.1800],
                  <double>[106.8240, -6.1770],
                ],
              },
              <String, dynamic>{
                'id': 'trip_b_no_gps',
                'start': DateTime.now()
                    .subtract(const Duration(hours: 5))
                    .millisecondsSinceEpoch,
                'end': DateTime.now()
                    .subtract(const Duration(hours: 4, minutes: 48))
                    .millisecondsSinceEpoch,
                'distance': 5110.0,
                'top': 56.3,
                'average': 25.6,
                'route': <List<double>>[],
              },
            ]),
            'activeRoute': '[]',
            'running': true,
            'paused': false,
          };
        }
        return null;
      });

      final AppState state = AppState();
      await state.refreshNativeSnapshot();

      // A newly enabled session starts at zero even when older routes exist.
      final ({List<List<double>> route, double distanceMeters}) selected =
          MotoOdoGtaWidgetCard.selectDisplayRoute(state);
      expect(selected.distanceMeters, 0.0);
      expect(selected.route, isEmpty);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: DashboardTab(state: state),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(MotoOdoGtaWidgetCard), findsOneWidget);
      expect(find.byType(GtaMapLibre3DNavigationMap), findsOneWidget);
      expect(find.byType(RotatingNorthCompassBadge), findsOneWidget);
      expect(find.text('0,00 km'), findsWidgets);
      expect(find.text('GPS OFF'), findsNothing);
      expect(find.text('GPS ON • Merekam'), findsNothing);
      expect(find.text('Pasang Widget'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Pasang Widget'),
        150.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Uji toggle Auto Tracking di sisi kiri Widget 4x2 sinkron 100% dengan pengaturan Auto Tracking
      await tester.tap(
        find.byKey(const ValueKey<String>('widget_4x2_auto_tracking_btn')),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(state.settings.autoTracking, isFalse);
      await tester.tap(find.text('Pasang Widget'));
      await tester.pump();
      expect(pinRequested, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: HistoryTab(state: state),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(GtaMapLibreHistoryMap), findsOneWidget);
      expect(
        find.textContaining('tersimpan terpisah dan tidak berkurang'),
        findsOneWidget,
      );
      expect(find.text('Semua Rute'), findsOneWidget);
      expect(find.text('Rute tidak tersedia'), findsOneWidget);
      expect(find.textContaining('Maks '), findsWidgets);

      state.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
  });
}
