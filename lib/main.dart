import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'screens/bets.dart';
import 'screens/challenge.dart';
import 'screens/lab.dart';
import 'screens/matches.dart';
import 'screens/notes.dart';
import 'store.dart';
import 'widgets.dart';

const pitch = Color(0xFFFF7A1A); // orange: the main colour
const pitchDark = Color(0xFF9A4A12);
const hot = Color(0xFFFFB066); // light orange
const youBlue = Color(0xFFF5F5F5); // you: white
const ourPurple = Color(0xFF4FB3FF); // Atlas: blue
const ink = Color(0xFF0C0C0E); // black background
const card = Color(0xFF16161A);
const card2 = Color(0xFF1E1E23);
const line = Color(0xFF2A2A31);

/// Set by the build: --dart-define=APP_VERSION=1.0.12
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.load();
  runApp(const PredictorApp());
}

ThemeData _theme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: pitch,
    brightness: Brightness.dark,
    primary: pitch,
    onPrimary: Colors.black,
    secondary: hot,
    tertiary: hot,
    surface: ink,
    onSurface: const Color(0xFFF5F5F5),
    surfaceContainerLowest: ink,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: card2,
    surfaceContainerHighest: card2,
    outlineVariant: line,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: ink,
    cardTheme: const CardThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        side: BorderSide(color: line),
      ),
    ),
    dividerTheme: const DividerThemeData(color: line),
    appBarTheme: const AppBarTheme(
      backgroundColor: ink,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      indicatorColor: pitch.withValues(alpha: 0.18),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? pitch : Colors.white60,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          color: s.contains(WidgetState.selected) ? pitch : Colors.white60,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: pitch,
      unselectedLabelColor: Colors.white60,
      indicatorColor: pitch,
      dividerColor: Colors.transparent,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: card2,
      selectedColor: pitch,
      side: const BorderSide(color: line),
      labelStyle: WidgetStateTextStyle.resolveWith(
        (s) => TextStyle(
          color: s.contains(WidgetState.selected) ? Colors.black : Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      checkmarkColor: Colors.black,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: pitch,
        foregroundColor: Colors.black,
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
    theme: _theme(),
    darkTheme: _theme(),
    themeMode: ThemeMode.dark,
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
          r.fx.status != 'VOID',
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
      ChallengeScreen(),
      LabScreen(),
      NotesScreen(),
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
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events),
            label: 'Challenge',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Lab',
          ),
          NavigationDestination(
            icon: Icon(Icons.sticky_note_2_outlined),
            selectedIcon: Icon(Icons.sticky_note_2),
            label: 'Notes',
          ),
        ],
      ),
    );
  }
}
