import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/main.dart';
import 'package:match_predictor/markets.dart';
import 'package:match_predictor/model.dart';
import 'package:match_predictor/models.dart';
import 'package:match_predictor/screens/match_page.dart';
import 'package:match_predictor/store.dart';
import 'package:material_ui/material_ui.dart';

MatchRecord sample(
  int id,
  String h,
  String a,
  double lh,
  double la,
  int hoursFromNow, {
  bool finished = false,
}) {
  final k = DateTime.now().toUtc().add(Duration(hours: hoursFromNow));
  final fx = Fixture(
    id: id,
    comp: 'PL',
    compName: 'Premier League',
    kickoff: k,
    home: h,
    away: a,
    homeId: id * 10,
    awayId: id * 10 + 1,
  );
  if (finished) {
    fx
      ..status = 'FINISHED'
      ..ftH = 2
      ..ftA = 1
      ..htH = 1
      ..htA = 0;
  }
  final p = predict(h, a, lh, la);
  // Fake bookmaker odds for the first match, none for the others.
  final prices = id == 1
      ? {for (final m in p.markets) m.id: 1 / (m.p * 1.05)}
      : <String, double>{};
  final now = DateTime.now();
  final picks = chooseAppBets(p, prices, 1.2, 2.2);
  final r = MatchRecord(
    fx: fx,
    lh: lh,
    la: la,
    lhStats: lh,
    laStats: la,
    why: ['$h at home: 2.1 goals per game.'],
    app: picks.map((m) => Bet(m.id, m.label, m.p, odds: prices[m.id])).toList(),
    quotes: {
      for (final e in prices.entries)
        e.key: Quote(e.value, e.value * 1.1, now, now),
    },
  );
  if (finished) {
    r.picks.add(
      Bet(
        'BTTS_Y',
        'Both teams score: yes',
        p.byId('BTTS_Y')!.p,
        odds: 1.9,
        myPct: 60,
      ),
    );
    r.best = Bet('O1.5', 'Total goals: Over 1.5', 0.75, odds: 1.4);
    for (final b in r.allBets) {
      b.won = settle(b.marketId, 2, 1, 1, 0);
    }
    r.lesson = 'You were right.';
  }
  return r;
}

void main() {
  testWidgets('every screen opens without errors on a phone', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final hoursToEvening = 21 - now.hour;
    for (final r in [
      sample(
        1,
        'Arsenal',
        'Everton',
        2.1,
        0.8,
        hoursToEvening > 1 ? hoursToEvening : 1,
      ),
      sample(
        2,
        'Wolverhampton Wanderers',
        'Brighton & Hove Albion',
        1.3,
        1.4,
        hoursToEvening > 1 ? hoursToEvening : 1,
      ),
      sample(3, 'Chelsea', 'Fulham', 1.7, 1.0, -30, finished: true),
    ]) {
      app.records[r.fx.id] = r;
    }
    app.settings.footballKey = '';

    await tester.pumpWidget(const PredictorApp());
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);

    for (final label in ['Matches', 'Combo', 'Chat', 'Agent']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    // The agent tab shows the history it reads.
    expect(find.text('Study my history'), findsOneWidget);
    final h = app.historyText();
    expect(h, contains('Chelsea 2-1 Fulham'));
    expect(h, contains('User "Both teams score: yes"'));
    expect(h, contains('WON'));

    // Open a match and choose bets.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Matches'),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.text('Arsenal\nEverton');
    if (card.evaluate().isNotEmpty) {
      await tester.tap(card);
      await tester.pumpAndSettle();
      final pageScroll = find
          .descendant(
            of: find.byType(MatchPage),
            matching: find.byType(Scrollable),
          )
          .first;
      // Choose your picks with the option buttons.
      for (final id in ['X', 'BTTS_Y', 'E:-1:1', 'AU1.5', 'GBH_Y']) {
        final opt = find.byKey(Key('opt:$id'));
        await tester.scrollUntilVisible(opt, 300, scrollable: pageScroll);
        await tester.pumpAndSettle();
        await tester.tap(opt);
        await tester.pumpAndSettle();
      }
      expect(
        app.records[1]!.picks.map((b) => b.marketId),
        containsAll(['X', 'BTTS_Y', 'E:-1:1', 'AU1.5', 'GBH_Y']),
      );
      expect(app.records[1]!.picks.first.odds, isNotNull);
      final decide = find.text('Make the best decision');
      await tester.scrollUntilVisible(decide, -300, scrollable: pageScroll);
      await tester.pumpAndSettle();
      await tester.tap(decide);
      await tester.pumpAndSettle();
      expect(app.records[1]!.best, isNotNull);
      expect(find.textContaining('Best decision: '), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Explain with AI'),
        300,
        scrollable: pageScroll,
      );
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });
}
