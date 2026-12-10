import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'screens/agent.dart';
import 'screens/bets.dart';
import 'screens/lab.dart';
import 'screens/matches.dart';
import 'screens/utayac.dart';
import 'store.dart';
import 'widgets.dart';

const pitch = Color(0xFF08875A); // green
const pitchDark = Color(0xFF065F46);
const hot = Color(0xFFF97316); // orange
const youBlue = Color(0xFF2F5BD3);
const ourPurple = Color(0xFF7A3FD1); // the agent

/// Set by the build: --dart-define=APP_VERSION=1.0.12
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.load();
  runApp(const PredictorApp());
}

ThemeData _theme(Brightness b) {
  final light = b == Brightness.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: pitch,
    brightness: b,
    primary: light ? pitch : const Color(0xFF34D399),
    secondary: hot,
    tertiary: hot,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    appBarTheme: const AppBarTheme(
      backgroundColor: pitch,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: hot.withValues(alpha: 0.22),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) =>
            IconThemeData(color: s.contains(WidgetState.selected) ? hot : null),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Colors.white70,
      indicatorColor: hot,
      dividerColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: hot,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: true,
    ),
  );
}

class PredictorApp extends StatelessWidget {
  const PredictorApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Match Predictor',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: const Home(),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => HomeState();
}

class HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  Timer? _live;
  DateTime? _away;

  static HomeState? of(BuildContext c) =>
      c.findAncestorStateOfType<HomeState>();

  void go(int i) => setState(() => tab = i);

  /// Every 2 minutes: refresh while a match with a bet is playing.
  void _tick() {
    final now = DateTime.now();
    final live = app.records.values.any(
      (r) =>
          r.fx.started &&
          !r.fx.finished &&
          now.difference(r.fx.kickoff.toLocal()).inMinutes < 150 &&
          (r.app.isNotEmpty || r.picks.isNotEmpty || r.best != null),
    );
    if (live && !app.loading) app.refresh(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _away = DateTime.now();
      _live?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      final back = _away;
      _away = null;
      _live?.cancel();
      _live = Timer.periodic(const Duration(minutes: 2), (_) => _tick());
      if (back != null &&
          DateTime.now().difference(back).inMinutes >= 10 &&
          app.settings.footballKey.isNotEmpty) {
        app.refresh(force: true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _live?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _live = Timer.periodic(const Duration(minutes: 2), (_) => _tick());
    if (app.settings.footballKey.isNotEmpty) {
      app.refresh(force: true);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openSettings(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const pages = [
      MatchesScreen(),
      BetsScreen(),
      AgentScreen(),
      UtayacScreen(),
      LabScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: go,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.sports_soccer_outlined),
            selectedIcon: Icon(Icons.sports_soccer),
            label: 'Matches',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Bets',
          ),
          NavigationDestination(
            icon: Icon(Icons.smart_toy_outlined),
            selectedIcon: Icon(Icons.smart_toy),
            label: 'Agent',
          ),
          NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum),
            label: 'Utayac',
          ),
          NavigationDestination(icon: Icon(Icons.percent), label: 'Odds Lab'),
        ],
      ),
    );
  }
}
