import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(title: 'MOTO ODO', theme: AppTheme.darkTheme, home: const Cockpit(), debugShowCheckedModeBanner: false));
}

class Cockpit extends StatefulWidget {
  const Cockpit({super.key});
  @override
  State<Cockpit> createState() => _CockpitState();
}

class _CockpitState extends State<Cockpit> {
  static const channel = MethodChannel('com.motoodo.app/telemetry');
  static const events = EventChannel('com.motoodo.app/telemetry/events');
  StreamSubscription<dynamic>? subscription;
  Map<String, dynamic> data = {};
  List<dynamic> history = [];
  bool splash = true, busy = false, miles = false, keepScreen = false;
  double alert = 100;
  int page = 0;
  String? error;
  SharedPreferences? prefs;
  double get factor => miles ? 0.621371 : 1;
  String get unit => miles ? 'mi' : 'km';
  bool get running => data['running'] == true;
  double value(String key) => (data[key] as num?)?.toDouble() ?? 0;
  @override
  void initState() {
    super.initState();
    subscription = events.receiveBroadcastStream().listen((dynamic event) {
      if (mounted) setState(() => data.addAll(Map<String, dynamic>.from(event as Map)));
    }, onError: (Object e) { if (mounted) setState(() => error = '$e'); });
    initialize();
  }
  Future<void> initialize() async {
    prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      miles = prefs!.getBool('miles') ?? false;
      keepScreen = prefs!.getBool('screen') ?? false;
      alert = prefs!.getDouble('alert') ?? 100;
    });
    await invoke('screen', {'enabled': keepScreen});
    await Future<void>.delayed(AppMotion.splash);
    if (mounted) setState(() => splash = false);
  }
  Future<dynamic> invoke(String method, [Map<String, dynamic>? args]) async {
    try { return await channel.invokeMethod<dynamic>(method, args); }
    on PlatformException catch (e) { if (mounted) setState(() => error = e.message); }
    on MissingPluginException { if (mounted) setState(() => error = 'Telemetry memerlukan perangkat Android.'); }
  }
  Future<void> toggle() async {
    setState(() { busy = true; error = null; });
    try {
      if (running) {
        await invoke('stop');
      } else {
        final permission = await Permission.locationWhenInUse.request();
        if (!permission.isGranted) {
          setState(() => error = 'Izin lokasi presisi diperlukan. Aktifkan melalui pengaturan aplikasi.');
          return;
        }
        await Permission.notification.request();
        await invoke('start');
      }
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> loadHistory() async {
    final raw = await invoke('history');
    if (mounted && raw is String) setState(() => history = (jsonDecode(raw) as List).reversed.toList());
  }
  @override
  void dispose() { subscription?.cancel(); super.dispose(); }
  Widget icon(String path) => SvgPicture.asset('assets/icons/$path.svg', width: 24, height: 24);
  Widget panel(Widget child) => Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: AppColors.surface, borderRadius: AppRadius.panelBorder), child: child);
  Widget metric(String label, String text, {Widget? action}) => panel(Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: AppTypography.labelMedium), Text(text, style: AppTypography.headlineMedium)])), if (action != null) action]));
  @override
  Widget build(BuildContext context) {
    if (splash) return Scaffold(body: Stack(fit: StackFit.expand, children: [Image.asset('assets/illustrations/splash.webp', fit: BoxFit.cover), SafeArea(child: Column(children: [const SizedBox(height: 48), SvgPicture.asset('assets/branding/logo.svg', height: 100), const Text('MOTO ODO', style: AppTypography.wordmarkMoto), if (!MediaQuery.disableAnimationsOf(context)) Lottie.asset('assets/animations/splash_pulse.json', height: 160)]))]));
    return Scaffold(
      appBar: AppBar(title: Text(['Riding Cockpit', 'Riwayat Perjalanan', 'Pengaturan'][page])),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        if (error != null) MaterialBanner(content: Text(error!), actions: [TextButton(onPressed: openAppSettings, child: const Text('Izin')), TextButton(onPressed: () => setState(() => error = null), child: const Text('Tutup'))]),
        if (page == 0) ...dashboard(),
        if (page == 1) ...trips(),
        if (page == 2) ...settings(),
      ])),
      bottomNavigationBar: NavigationBar(selectedIndex: page, onDestinationSelected: (index) { setState(() => page = index); if (index == 1) loadHistory(); }, destinations: [NavigationDestination(icon: icon('navigation/home'), label: 'Cockpit'), NavigationDestination(icon: icon('navigation/history'), label: 'Riwayat'), NavigationDestination(icon: icon('navigation/settings'), label: 'Pengaturan')]),
    );
  }
  List<Widget> dashboard() => [
    ClipRRect(borderRadius: AppRadius.panelBorder, child: Image.asset('assets/illustrations/dashboard.webp', height: 144, width: double.infinity, fit: BoxFit.cover)),
    const SizedBox(height: 12),
    panel(Column(children: [Row(children: [icon('tracking/gps'), const SizedBox(width: 8), Expanded(child: Text(!running ? 'Tracking berhenti' : value('accuracy') < 0 ? 'Mencari GPS…' : 'GPS ±${value('accuracy').toStringAsFixed(0)} m'))]),
      RepaintBoundary(child: TweenAnimationBuilder<double>(tween: Tween(end: value('speed') * factor), duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 280), builder: (context, speed, child) => SizedBox(height: 260, child: Stack(alignment: Alignment.center, children: [Positioned.fill(child: CustomPaint(painter: SpeedPainter(speed / (180 * factor), value('speed') > alert))), Column(mainAxisSize: MainAxisSize.min, children: [Text(speed.toStringAsFixed(0), style: AppTypography.speedometerHero), Text('$unit/h'), if (value('speed') > alert) const Text('BATAS KECEPATAN', style: TextStyle(color: AppColors.danger))])])))),
      SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: busy ? null : toggle, icon: icon(running ? 'tracking/stop' : 'tracking/play'), label: Text(running ? 'Selesai & simpan' : 'Mulai perjalanan'))),
    ])),
    metric('TOTAL ODOMETER', '${(value('total') / 1000 * factor).toStringAsFixed(1)} $unit'),
    for (final trip in ['tripA', 'tripB']) metric(trip == 'tripA' ? 'TRIP A' : 'TRIP B', '${(value(trip) / 1000 * factor).toStringAsFixed(2)} $unit', action: IconButton(tooltip: 'Reset trip', onPressed: () async { final yes = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Reset trip?'), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset'))])); if (yes == true) { await invoke('reset', {'trip': trip}); if (mounted) setState(() => data[trip] = 0); } }, icon: const Icon(Icons.restart_alt))),
    metric('RATA-RATA / TOP SPEED', '${(value('average') * factor).toStringAsFixed(0)} / ${(value('top') * factor).toStringAsFixed(0)} $unit/h'),
    panel(Column(children: [const Text('LEAN ANGLE • ESTIMASI'), Transform.rotate(angle: value('lean') * math.pi / 180, child: const Icon(Icons.two_wheeler, size: 64, color: AppColors.active)), Text('${value('lean').toStringAsFixed(1)}°  •  ${value('g').toStringAsFixed(2)} G', style: AppTypography.headlineMedium), const Text('Pasang ponsel tegak dan sejajar motor. Bukan instrumen keselamatan.', textAlign: TextAlign.center)])),
  ];
  List<Widget> trips() => [
    Image.asset('assets/illustrations/history.webp', height: 120, fit: BoxFit.cover),
    const SizedBox(height: 16),
    if (history.isEmpty) panel(Column(children: [SvgPicture.asset('assets/empty-states/no_trips.svg', height: 160), const Text('Belum ada perjalanan', style: AppTypography.titleLarge), const Text('Mulai pelacakan untuk mencatat rute pertama.')])),
    for (final dynamic trip in history) panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(DateTime.fromMillisecondsSinceEpoch((trip['start'] as num).toInt()).toLocal().toString().split('.').first, style: AppTypography.titleMedium), Text('${((trip['distance'] as num) / 1000 * factor).toStringAsFixed(2)} $unit • ${(((trip['end'] as num) - (trip['start'] as num)) / 60000).toStringAsFixed(0)} menit'), RoutePreview(points: trip['route'] as List<dynamic>), const Text('Rute offline • tanpa peta jalan', style: AppTypography.labelSmall)])),
  ];
  List<Widget> settings() => [
    Image.asset('assets/illustrations/settings.webp', height: 120, fit: BoxFit.cover),
    SwitchListTile(title: const Text('Unit imperial'), subtitle: Text(miles ? 'Mil / mph' : 'Kilometer / km/h'), value: miles, onChanged: (v) { setState(() => miles = v); prefs?.setBool('miles', v); }),
    SwitchListTile(title: const Text('Layar tetap menyala'), value: keepScreen, onChanged: (v) { setState(() => keepScreen = v); prefs?.setBool('screen', v); invoke('screen', {'enabled': v}); }),
    panel(Column(children: [Text('Peringatan kecepatan: ${(alert * factor).round()} $unit/h'), Slider(value: alert, min: 20, max: 200, divisions: 36, onChanged: (v) => setState(() => alert = v), onChangeEnd: (v) => prefs?.setDouble('alert', v))])),
    ListTile(leading: icon('tracking/odometer'), title: const Text('Kalibrasi total odometer'), subtitle: const Text('Masukkan jarak total dalam kilometer'), onTap: () async {
      final controller = TextEditingController(text: (value('total') / 1000).toStringAsFixed(1));
      final result = await showDialog<double>(context: context, builder: (context) => AlertDialog(title: const Text('Total odometer (km)'), content: TextField(controller: controller, keyboardType: const TextInputType.numberWithOptions(decimal: true)), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')), TextButton(onPressed: () { final v = double.tryParse(controller.text.replaceAll(',', '.')); if (v != null && v.isFinite && v >= 0) Navigator.pop(context, v); }, child: const Text('Simpan'))]));
      if (result != null) { await invoke('calibrate', {'km': result}); if (mounted) setState(() => data['total'] = result * 1000); }
    }),
    const ListTile(title: Text('Privasi offline-first'), subtitle: Text('Lokasi disimpan hanya pada perangkat. GPS dan sensor memiliki keterbatasan akurasi.')),
  ];
}

class SpeedPainter extends CustomPainter {
  SpeedPainter(this.fraction, this.alert);
  final double fraction;
  final bool alert;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: Offset(size.width / 2, size.height / 2), radius: math.min(size.width, size.height) / 2 - 16);
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 10..strokeCap = StrokeCap.round..color = AppColors.surface2;
    canvas.drawArc(rect, math.pi * 5 / 6, math.pi * 4 / 3, false, paint);
    paint.color = alert ? AppColors.danger : AppColors.active;
    canvas.drawArc(rect, math.pi * 5 / 6, math.pi * 4 / 3 * fraction.clamp(0, 1), false, paint);
  }
  @override
  bool shouldRepaint(SpeedPainter old) => fraction != old.fraction || alert != old.alert;
}

class RoutePreview extends StatelessWidget {
  const RoutePreview({super.key, required this.points});
  final List<dynamic> points;
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(future: rootBundle.loadString('assets/map-style/maplibre-route-overlay.json'), builder: (context, snapshot) {
    if (!snapshot.hasData) return const SizedBox(height: 144);
    final style = jsonDecode(snapshot.data!) as Map<String, dynamic>;
    final paint = (style['layers'] as List)[1]['paint'] as Map;
    final color = Color(int.parse((paint['line-color'] as String).replaceFirst('#', 'ff'), radix: 16));
    return SizedBox(height: 144, width: double.infinity, child: CustomPaint(painter: RoutePainter(points, color, (paint['line-width'] as num).toDouble())));
  });
}

class RoutePainter extends CustomPainter {
  RoutePainter(this.points, this.color, this.width);
  final List<dynamic> points;
  final Color color;
  final double width;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final coords = points.map((dynamic p) { final lat = (p[1] as num).toDouble().clamp(-85.0, 85.0) * math.pi / 180; return Offset((p[0] as num).toDouble() * math.pi / 180, math.log(math.tan(math.pi / 4 + lat / 2))); }).toList();
    final minX = coords.map((p) => p.dx).reduce(math.min), maxX = coords.map((p) => p.dx).reduce(math.max);
    final minY = coords.map((p) => p.dy).reduce(math.min), maxY = coords.map((p) => p.dy).reduce(math.max);
    final scale = math.min((size.width - 32) / math.max(maxX - minX, 0.000001), (size.height - 32) / math.max(maxY - minY, 0.000001));
    final path = Path();
    for (var i = 0; i < coords.length; i++) {
      final x = size.width / 2 + (coords[i].dx - (maxX + minX) / 2) * scale;
      final y = size.height / 2 - (coords[i].dy - (maxY + minY) / 2) * scale;
      if (i == 0) { path.moveTo(x, y); } else { path.lineTo(x, y); }
    }
    canvas.drawPath(path, Paint()..color = color..strokeWidth = width..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);
  }
  @override
  bool shouldRepaint(RoutePainter old) => old.points != points || old.color != color;
}
