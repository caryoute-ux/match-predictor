import 'package:material_ui/material_ui.dart';

import 'screens/chat.dart';
import 'screens/combo.dart';
import 'screens/history.dart';
import 'screens/matches.dart';
import 'screens/settings.dart';
import 'store.dart';

const pitch = Color(0xFF0E6B3F);
const hot = Color(0xFFFF5A36);
const youBlue = Color(0xFF2F5BD3);
const ourPurple = Color(0xFF7A3FD1);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.load();
  runApp(const PredictorApp());
}

ThemeData _theme(Brightness b) {
  final scheme = ColorScheme.fromSeed(
    seedColor: pitch,
    brightness: b,
    primary: b == Brightness.light ? pitch : const Color(0xFF3FBF7F),
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    appBarTheme: const AppBarTheme(
      backgroundColor: pitch,
      foregroundColor: Colors.white,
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

class HomeState extends State<Home> {
  int tab = 0;
  int? chatMatch;

  static HomeState? of(BuildContext c) =>
      c.findAncestorStateOfType<HomeState>();

  void openChat(int matchId) => setState(() {
    chatMatch = matchId;
    tab = 2;
  });

  @override
  void initState() {
    super.initState();
    if (app.settings.footballKey.isEmpty) {
      tab = 4;
    } else {
      app.refresh(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const MatchesScreen(),
      const ComboScreen(),
      ChatScreen(initialMatch: chatMatch, key: ValueKey(chatMatch)),
      const HistoryScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.sports_soccer),
            label: 'Matches',
          ),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Combo'),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Chat',
          ),
          NavigationDestination(
            icon: Icon(Icons.psychology_outlined),
            label: 'Agent',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
