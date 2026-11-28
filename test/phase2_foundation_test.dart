import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_odo/core/app_state.dart';
import 'package:moto_odo/core/asset_registry.dart';
import 'package:moto_odo/core/dark_map_engine.dart';
import 'package:moto_odo/core/formatters.dart';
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
import 'package:moto_odo/widgets/odo_bottom_nav.dart';
import 'package:moto_odo/widgets/odo_illustration_header.dart';
import 'package:moto_odo/widgets/route_canvas.dart';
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

  group('Phase 5 Home Screen Widget synchronization', () {
    const MethodChannel channel = MethodChannel('com.motoodo.app/telemetry');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('syncs odometer, settings, maintenance JSON, and widget deep-links', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final List<MethodCall> recordedCalls = <MethodCall>[];
      Map<String, dynamic> mockSnapshot = <String, dynamic>{
        'total': 510300.0,
        'tripA': 12400.0,
        'tripB': 64400.0,
        'history': '[]',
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
      expect(appState.totalKm, closeTo(510.3, 1e-3));
      expect(appState.selectedTab, 1);
      expect(appState.settings.autoTracking, isFalse);

      await appState.markMaintenanceServiced('oil', customOdometerKm: 500.0);
      final MethodCall syncCall = recordedCalls.lastWhere(
        (MethodCall c) => c.method == 'syncWidget',
      );
      final Map<dynamic, dynamic> syncArgs =
          syncCall.arguments as Map<dynamic, dynamic>;
      expect(syncArgs['autoTracking'], isFalse);
      expect(syncArgs['useMiles'], isFalse);
      final List<dynamic> maintPayload =
          jsonDecode(syncArgs['maintenance'] as String) as List<dynamic>;
      expect(maintPayload.length, 4);

      mockSnapshot = <String, dynamic>{
        'total': 512000.0,
        'tripA': 14100.0,
        'tripB': 66100.0,
        'history': '[]',
        'activeRoute': '[]',
        'running': true,
        'paused': true,
        'navTarget': 'maintenance',
      };
      await appState.refreshNativeSnapshot();
      expect(appState.selectedTab, 0);
      expect(appState.pendingOpenMaintenanceSheet, isTrue);
      expect(appState.isRunning, isTrue);
      expect(appState.isPaused, isTrue);
      appState.consumePendingMaintenanceSheet();
      expect(appState.pendingOpenMaintenanceSheet, isFalse);
      appState.dispose();
    });
  });

  group('Phase 6 Custom Minimalist Dark Map Engine', () {
    test('Web Mercator projection, inverse, and Ramer-Douglas-Peucker simplification', () {
      const double lon = 106.827153;
      const double lat = -6.175392;
      final double nx = DarkMapViewport.lonToNormX(lon);
      final double ny = DarkMapViewport.latToNormY(lat);
      expect(DarkMapViewport.normXToLon(nx), closeTo(lon, 1e-5));
      expect(DarkMapViewport.normYToLat(ny), closeTo(lat, 1e-5));

      final List<Offset> collinear = <Offset>[
        const Offset(0, 0),
        const Offset(10, 0.1),
        const Offset(20, -0.1),
        const Offset(30, 0),
        const Offset(30, 40),
      ];
      final List<Offset> simplified =
          RouteGeometrySimplifier.simplifyScreenPoints(
        collinear,
        epsilonPx: 1.0,
      );
      expect(simplified.length, 3);
      expect(simplified.first, const Offset(0, 0));
      expect(simplified.last, const Offset(30, 40));
    });

    testWidgets('RouteCanvas renders 4 minimalist dark map modes interactively', (
      WidgetTester tester,
    ) async {
      DarkMapTileProvider.instance.setNetworkDisabledForTests(true);
      const List<List<double>> sampleRoute = <List<double>>[
        <double>[106.8200, -6.1800],
        <double>[106.8240, -6.1770],
        <double>[106.8271, -6.1753],
        <double>[106.8310, -6.1720],
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: RouteCanvas(
              points: sampleRoute,
              height: 220.0,
              interactive: true,
              headingDeg: 45.0,
              activeProgressFraction: 0.5,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(DarkMapTileProvider.userAgentPackageName, 'com.motoodo.app');
      expect(
        DarkMapTileProvider.osmTileUrlTemplate,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(find.textContaining('Gelap Minimalis'), findsOneWidget);
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await tester.tap(find.byTooltip('Ganti mode peta gelap'));
      await tester.pump();
      expect(find.textContaining('Heatmap Kecepatan'), findsOneWidget);
      await tester.tap(find.byTooltip('Ganti mode peta gelap'));
      await tester.pump();
      expect(find.textContaining('AMOLED Pekat'), findsOneWidget);
      await tester.tap(find.byTooltip('Ganti mode peta gelap'));
      await tester.pump();
      expect(find.textContaining('Kanvas Offline'), findsOneWidget);
    });
  });
}
