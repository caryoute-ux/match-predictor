import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/main.dart';
import 'package:match_predictor/markets.dart';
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
  final picks = appPicks(p, 1.2, 2.2);
  final r = MatchRecord(
    fx: fx,
    lh: lh,
    la: la,
    why: ['$h at home: 2.1 goals per game.'],
    app: picks.map((m) => Bet(m.id, m.label, m.p)).toList(),
  );
  if (finished) {
    r.you = Bet(
      'BTTS_Y',
      'Both teams score: yes',
      p.byId('BTTS_Y')!.p,
      odds: 1.9,
      myPct: 60,
    );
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

    for (final label in ['Matches', 'Combo', 'Chat', 'History']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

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
      Finder chip(String g) =>
          find.descendant(of: find.byType(ChoiceChip), matching: find.text(g));
      await tester.scrollUntilVisible(chip('Win'), 300, scrollable: pageScroll);
      await tester.pumpAndSettle();
      final chipScroll = find.descendant(
        of: find.byKey(const Key('groupChips')),
        matching: find.byType(Scrollable),
      );
      for (final g in ['Total', 'Team totals', 'Handicap', 'BTTS', 'Win']) {
        await tester.scrollUntilVisible(
          chip(g),
          g == 'Win' ? -100 : 100,
          scrollable: chipScroll,
        );
        await tester.pumpAndSettle();
        await tester.tap(chip(g));
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(
        find.text('Draw'),
        300,
        scrollable: pageScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draw'));
      await tester.pumpAndSettle();
      expect(app.records[1]!.you?.marketId, 'X');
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
