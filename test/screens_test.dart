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

    for (final label in ['Bets', 'Agent', 'Utayac', 'Odds Lab', 'Matches']) {
      await nav(label);
    }
    expect(find.text('Combo challenge'), findsNothing);

    // The history the agent remembers.
    final hist = app.historyText();
    expect(hist, contains('Chelsea 2-1 Fulham'));
    expect(hist, contains('WON'));

    final today = app.matchesOn(0).any((r) => r.fx.id == 1);
    if (today) {
      // The match page: only the two teams.
      await tester.tap(find.byKey(const Key('match:1')));
      await tester.pumpAndSettle();
      expect(find.text('This season'), findsOneWidget);
      final page = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('Line-ups'),
        400,
        scrollable: page,
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Your bets, with the betting-app list.
      await nav('Bets');
      await tester.tap(find.text('You'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open:1')));
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).at(1);
      for (final id in ['1X', 'BTTS_Y', 'O2.5', 'W1H_Y']) {
        final opt = find.byKey(Key('opt:$id'));
        await tester.scrollUntilVisible(opt, 300, scrollable: list);
        await tester.pumpAndSettle();
        await tester.tap(opt);
        await tester.pumpAndSettle();
      }
      expect(
        app.records[1]!.picks.map((b) => b.marketId),
        containsAll(['1X', 'BTTS_Y', 'O2.5', 'W1H_Y']),
      );

      // Combos: yours, Utayac's and the agent's.
      await tester.tap(find.text('Combo'));
      await tester.pumpAndSettle();
      expect(find.text('Your combo'), findsOneWidget);
      expect(app.comboFor('you', 0)!.legs.length, 4);
      expect(app.comboFor('agent', 0), isNotNull);
      final del = find.byKey(const Key('del:1:W1H_Y'));
      await tester.ensureVisible(del);
      await tester.pumpAndSettle();
      await tester.tap(del);
      await tester.pumpAndSettle();
      expect(app.comboFor('you', 0)!.legs.length, 3);

      // Utayac builds a combo for the odds asked.
      final chip = find.byKey(const Key('target:utayac:3'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      final uc = app.comboFor('utayac', 0);
      if (uc != null) {
        final o = uc.legs.fold(1.0, (s, l) => s * (l.odds ?? 1 / l.prob));
        expect(o, inInclusiveRange(2.7, 3.36));
      }
      expect(app.judgeCombo(app.comboFor('you', 0)), isNotNull);

      // High stake tab opens and takes the odds asked.
      await tester.tap(find.text('High stake'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('target:high:5')));
      await tester.pumpAndSettle();
      expect(app.comboTargets['high|${app.dayKey(0)}'], 5);

      // The agent decides (math only without a DeepSeek key).
      await nav('Agent');
      await tester.tap(find.byKey(const Key('agent:decide')));
      await tester.pumpAndSettle();
      expect(app.records[1]!.best, isNotNull);
      expect(
        find.textContaining('Agent bet: ', skipOffstage: false),
        findsWidgets,
      );

      // The lab compares the three combos.
      await nav('Odds Lab');
      expect(find.text('Combo challenge'), findsOneWidget);
      expect(find.textContaining('Step by step'), findsWidgets);
      for (final t in [
        'Our bets: what wins, what loses',
        'Risk: why small odds lose',
        'Missing players and second team',
        'The agent\'s rule',
      ]) {
        await tester.dragUntilVisible(
          find.text(t),
          find.byKey(const Key('lab:list')),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(find.text(t), findsOneWidget);
      }
    }
    expect(tester.takeException(), isNull);
  });
}
