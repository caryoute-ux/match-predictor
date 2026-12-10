import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/main.dart';
import 'package:match_predictor/markets.dart';
import 'package:match_predictor/model.dart';
import 'package:match_predictor/models.dart';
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
  final picks = utayacBets(p, prices, 1.2, 2.2);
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

    // A small league table with half-time scores.
    final t0 = DateTime.now().toUtc().subtract(const Duration(days: 60));
    final rows = <List<int>>[];
    final teams = [10, 11, 20, 21, 30, 31, 40, 41];
    var k = 0;
    for (final h in teams) {
      for (final a in teams) {
        if (h == a) continue;
        k++;
        final gh = (h + a + k) % 4, ga = (h * a + k) % 3;
        rows.add([
          h,
          a,
          gh,
          ga,
          t0.add(Duration(days: k % 50)).millisecondsSinceEpoch,
          gh ~/ 2,
          ga ~/ 2,
        ]);
      }
    }
    app.statsCache['PL'] = rows;
    app.statsTime['PL'] = DateTime.now().millisecondsSinceEpoch;
    for (final id in teams) {
      app.clubs[id] = 'Club $id';
    }

    final now = DateTime.now();
    final hoursToEvening = 21 - now.hour;
    final h = hoursToEvening > 1 ? hoursToEvening : 1;
    for (final r in [
      sample(1, 'Arsenal', 'Everton', 2.1, 0.8, h),
      sample(
        2,
        'Wolverhampton Wanderers',
        'Brighton & Hove Albion',
        1.3,
        1.4,
        h,
      ),
      sample(3, 'Chelsea', 'Fulham', 1.7, 1.0, -30, finished: true),
    ]) {
      app.records[r.fx.id] = r;
    }
    app.settings.footballKey = '';

    await tester.pumpWidget(const PredictorApp());
    await tester.pumpAndSettle();
    // Without a key, Settings opens first.
    expect(find.textContaining('version'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    Future<void> nav(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final label in ['Bets', 'Challenge', 'Lab', 'Notes', 'Matches']) {
      await nav(label);
    }

    // The history the agent remembers.
    final hist = app.historyText();
    expect(hist, contains('Chelsea 2-1 Fulham'));
    expect(hist, contains('WON'));

    final today = app.matchesOn(0).any((r) => r.fx.id == 1);
    final d = today ? 0 : 1;
    if (!today) {
      await tester.tap(find.byKey(const Key('day:1')));
      await tester.pumpAndSettle();
    }
    // The match page opens.
    await tester.tap(find.byKey(const Key('match:1')));
    await tester.pumpAndSettle();
    expect(find.text('This season'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Atlas makes its slips by itself, inside its odds rule.
    app.syncCombos();
    final atlas = AppState.slipKinds
        .map((k) => app.slip('atlas', k, d))
        .whereType<Combo>()
        .toList();
    expect(atlas, isNotEmpty);
    for (final c in atlas.where((c) => c.kind != 'rocket')) {
      for (final l in c.legs) {
        expect(Combo.legOdds(l), inInclusiveRange(1.25, 1.8001));
      }
    }

    // You build a slip tap by tap, and delete a bet with the X.
    await nav('Bets');
    if (!today) {
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('player:you')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add:power')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pickmatch:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('opt:1X')));
    await tester.pumpAndSettle();
    expect(app.slip('you', 'power', d)!.legs.single.marketId, '1X');
    await tester.tap(find.byKey(const Key('del:1:1X')));
    await tester.pumpAndSettle();
    expect(app.slip('you', 'power', d), isNull);
    await tester.tap(find.byKey(const Key('player:atlas')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player:ronin')));
    await tester.pumpAndSettle();

    // A note for the agents.
    await nav('Notes');
    app.setNote(app.records[1]!, 'Saka out, injured');
    await tester.pumpAndSettle();
    expect(find.text('"Saka out, injured"'), findsOneWidget);

    await nav('Challenge');
    expect(find.text('Scoreboard by slip'), findsOneWidget);
    await nav('Lab');
    expect(find.text('🎯 Which odds win?'), findsOneWidget);
  });

  test('profit is counted in real money', () {
    ComboLeg leg(double o, bool won) =>
        ComboLeg(1, '1', 'Win', 'A – B', 0.5, odds: o, won: won);
    Combo combo(List<ComboLeg> l) =>
        Combo(DateTime.now(), l, who: 'ronin', kind: 'power', stake: 1);
    // 3 combos at odds 3, $1 each: one won, two lost = break even.
    final a = [
      combo([leg(3, true)]),
      combo([leg(3, false)]),
      combo([leg(3, false)]),
    ];
    expect(a.fold(0.0, (s, c) => s + c.profit!), closeTo(0, 1e-9));
    // Two lost at odds 3, one won at odds 2 = $1 lost.
    final b = [
      combo([leg(3, false)]),
      combo([leg(3, false)]),
      combo([leg(2, true)]),
    ];
    expect(b.fold(0.0, (s, c) => s + c.profit!), closeTo(-1, 1e-9));
    // A combo pays the product of its odds.
    expect(combo([leg(1.5, true), leg(2, true)]).profit, closeTo(2, 1e-9));
    // Singles: each bet alone.
    final s = Combo(
      DateTime.now(),
      [leg(1.5, true), leg(1.8, false)],
      kind: 'singles',
      stake: 2,
    );
    expect(s.profit, closeTo(1 - 2, 1e-9));
  });
}
