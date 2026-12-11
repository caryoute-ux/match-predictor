import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'screens/bets.dart';
import 'screens/challenge.dart';
import 'screens/lab.dart';
import 'screens/matches.dart';
import 'screens/notes.dart';
import 'store.dart';
import 'widgets.dart';

const pitch = Color(0xFFF26A00); // orange: odds, dates, selected tab
const pitchDark = Color(0xFFB34A00);
const hot = Color(0xFFD95F00); // darker orange for text on white
const youBlue = Color(0xFF0C0C0E); // you: black
const ourPurple = Color(0xFF2F7BFF); // Atlas: blue
const ink = Color(0xFF0E1C3A); // navy page
const navyBar = Color(0xFF0A1530); // top and bottom bars
const navyChip = Color(0xFF16294F);
const navyText = Color(0xFF9CC2FF); // titles on the navy page
const card = Colors.white;
const card2 = Color(0xFFEEF2FA);
const line = Color(0xFFDDE3EF);
const muted = Color(0xFF6B7280);
const muted2 = Color(0xFF4B5563);
const faint = Color(0xFF9AA3B2);
const softBg = Color(0xFFF3F5FA); // light page (Settings, match page)
const good = Color(0xFF12A150);
const bad = Color(0xFFE5383B);

/// A light page (for Settings and the match page).
ThemeData lightPage(BuildContext c) =>
    Theme.of(c).copyWith(scaffoldBackgroundColor: softBg);

/// true when the page behind a widget is the navy one.
bool onNavy(BuildContext c) =>
    Theme.of(c).scaffoldBackgroundColor.computeLuminance() < 0.2;

/// Set by the build: --dart-define=APP_VERSION=1.0.12
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.load();
  runApp(const PredictorApp());
}

ThemeData _theme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: ourPurple,
    brightness: Brightness.light,
    primary: ourPurple,
    onPrimary: Colors.white,
    secondary: pitch,
    tertiary: pitch,
    surface: Colors.white,
    onSurface: const Color(0xFF0C0C0E),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: card2,
    surfaceContainerHighest: card2,
    outlineVariant: line,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: ink,
    cardTheme: const CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    dividerTheme: const DividerThemeData(color: line),
    appBarTheme: const AppBarTheme(
      backgroundColor: navyBar,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: navyBar,
      indicatorColor: pitch.withValues(alpha: 0.22),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? const Color(0xFFFF9A3D)
              : const Color(0xFF8EA3C8),
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          color: s.contains(WidgetState.selected)
              ? const Color(0xFFFF9A3D)
              : const Color(0xFF8EA3C8),
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? pitch : navyChip,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.white
              : const Color(0xFFDBE6FF),
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: Color(0xFF23396A)),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: navyChip,
      selectedColor: ourPurple,
      side: const BorderSide(color: Color(0xFF23396A)),
      labelStyle: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
      checkmarkColor: Colors.white,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Color(0xFF8EA3C8),
      indicatorColor: pitch,
      dividerColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: pitch,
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
    theme: _theme(),
    darkTheme: _theme(),
    themeMode: ThemeMode.light,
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
