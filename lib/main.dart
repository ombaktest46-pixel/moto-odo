import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/app_state.dart';
import 'screens/dashboard_tab.dart';
import 'screens/history_tab.dart';
import 'screens/settings_tab.dart';
import 'screens/sheets/maintenance_sheet.dart';
import 'screens/sheets/trip_detail_sheet.dart';
import 'screens/splash_screen.dart';
import 'screens/statistics_tab.dart';
import 'theme/app_theme.dart';
import 'widgets/animations/page_transition.dart';
import 'widgets/odo_bottom_nav.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(AppTheme.overlayStyle);
  runApp(const MotoOdoApp());
}

class MotoOdoApp extends StatefulWidget {
  const MotoOdoApp({
    super.key,
    this.externalState,
  });

  final AppState? externalState;

  @override
  State<MotoOdoApp> createState() => _MotoOdoAppState();
}

class _MotoOdoAppState extends State<MotoOdoApp> with WidgetsBindingObserver {
  late final AppState _state;
  late final bool _ownsState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsState = widget.externalState == null;
    _state = widget.externalState ?? AppState();
    _state.initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _state.onAppResumed();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _state.onAppPaused();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsState) {
      _state.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (BuildContext context, Widget? _) {
        return MaterialApp(
          title: 'MOTO ODO',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(
            highContrast: _state.settings.highContrast,
          ),
          home: AnnotatedRegion<SystemUiOverlayStyle>(
            value: AppTheme.overlayStyle,
            child: _state.splashVisible
                ? SplashScreen(
                    reduceMotionPreference: _state.settings.reduceMotion,
                  )
                : MainShell(state: _state),
          ),
        );
      },
    );
  }
}

class MainShell extends StatelessWidget {
  const MainShell({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  Widget build(BuildContext context) {
    if (state.pendingOpenMaintenanceSheet) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && state.pendingOpenMaintenanceSheet) {
          state.consumePendingMaintenanceSheet();
          showMaintenanceSheet(context, state);
        }
      });
    }

    if (state.pendingWidgetTripId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final String? targetId = state.consumePendingWidgetTripId();
        if (targetId == null) return;
        for (final TripRecord trip in state.trips) {
          if (trip.id == targetId) {
            showTripDetailSheet(context, state, trip);
            break;
          }
        }
      });
    }

    final bool reduceMotion = AppMotion.shouldReduce(
      context,
      userPreference: state.settings.reduceMotion,
    );

    final Widget activePage = switch (state.selectedTab) {
      0 => DashboardTab(state: state),
      1 => HistoryTab(state: state),
      2 => StatisticsTab(state: state),
      _ => SettingsTab(state: state),
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      body: OdoPageTransition(
        currentIndex: state.selectedTab,
        reduceMotion: reduceMotion,
        child: activePage,
      ),
      bottomNavigationBar: OdoBottomNav(
        currentIndex: state.selectedTab,
        reduceMotion: reduceMotion,
        onTap: state.selectTab,
      ),
    );
  }
}
