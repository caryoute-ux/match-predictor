import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/api.dart';
import 'package:match_predictor/markets.dart';
import 'package:match_predictor/models.dart';

void main() {
  group('predict', () {
    final p = predict('Home', 'Away', 1.8, 1.0);

    test('win, draw and away add up to 100%', () {
      expect(p.home + p.draw + p.away, closeTo(1, 0.001));
    });

    test('every pair of opposite bets adds up to 100%', () {
      for (final pair in [
        ['O2.5', 'U2.5'],
        ['BTTS_Y', 'BTTS_N'],
        ['GBH_Y', 'GBH_N'],
        ['HO1.5', 'HU1.5'],
      ]) {
        expect(
          p.byId(pair[0])!.p + p.byId(pair[1])!.p,
          closeTo(1, 0.001),
          reason: pair.join('/'),
        );
      }
    });

    test('European handicap: 3 results add up to 100%', () {
      for (final h in [1, 2]) {
        final s = [
          'F',
          'D',
          'U',
        ].map((o) => p.byId('EH:H:$h:$o')!.p).reduce((a, b) => a + b);
        expect(s, closeTo(1, 0.001));
      }
    });

    test('the stronger team is the home favourite', () {
      expect(p.home, greaterThan(p.away));
      expect(p.byId('EH:H:1:F'), isNotNull);
    });

    test('away favourite gets the handicap', () {
      final q = predict('Weak', 'Strong', 0.8, 2.0);
      expect(q.byId('EH:A:1:F'), isNotNull);
      expect(q.byId('EH:A:1:F')!.label, startsWith('Strong −1'));
    });
  });

  group('settle', () {
    test('win and double chance', () {
      expect(settle('1', 2, 1, null, null), true);
      expect(settle('X', 1, 1, null, null), true);
      expect(settle('2', 2, 1, null, null), false);
      expect(settle('1X', 1, 1, null, null), true);
      expect(settle('X2', 2, 0, null, null), false);
      expect(settle('12', 0, 0, null, null), false);
    });

    test('totals and team totals', () {
      expect(settle('O2.5', 2, 1, null, null), true);
      expect(settle('U2.5', 2, 1, null, null), false);
      expect(settle('O1.5', 1, 0, null, null), false);
      expect(settle('HO0.5', 1, 0, null, null), true);
      expect(settle('AU1.5', 3, 1, null, null), true);
      expect(settle('AO1.5', 0, 2, null, null), true);
    });

    test('European handicap', () {
      expect(settle('EH:H:1:F', 2, 0, null, null), true);
      expect(settle('EH:H:1:D', 2, 1, null, null), true);
      expect(settle('EH:H:1:U', 1, 1, null, null), true);
      expect(settle('EH:H:1:U', 2, 1, null, null), false);
      expect(settle('EH:A:2:F', 0, 3, null, null), true);
      expect(settle('EH:A:2:D', 1, 3, null, null), true);
      expect(settle('EH:A:2:U', 2, 3, null, null), true);
    });

    test('both teams score and goal in both halves', () {
      expect(settle('BTTS_Y', 1, 1, null, null), true);
      expect(settle('BTTS_N', 2, 0, null, null), true);
      expect(settle('GBH_Y', 2, 0, 1, 0), true);
      expect(settle('GBH_Y', 2, 0, 2, 0), false);
      expect(settle('GBH_N', 1, 0, 0, 0), true);
      expect(settle('GBH_Y', 1, 1, null, null), null);
    });

    test('every market can be settled', () {
      final p = predict('H', 'A', 1.5, 1.2);
      for (final m in p.markets) {
        expect(settle(m.id, 2, 1, 1, 0), isNotNull, reason: m.id);
        expect(groupOf(m.id), m.group, reason: m.id);
      }
    });
  });

  test('app picks stay in the odds range', () {
    final p = predict('H', 'A', 2.1, 0.8);
    final picks = appPicks(p, 1.2, 2.2);
    expect(picks, isNotEmpty);
    for (final m in picks) {
      expect(m.fairOdds, inInclusiveRange(1.199, 2.201));
    }
    if (picks.length == 2) {
      expect(picks[1].group, isNot(picks[0].group));
      expect(picks[1].fairOdds, greaterThanOrEqualTo(1.5));
    }
  });

  test('expected goals from season numbers', () {
    final ms = <Fixture>[];
    var id = 0;
    final start = DateTime.utc(2026, 8, 1);
    // Team 1 is strong at home, team 2 is weak away; other teams fill the league.
    for (int i = 0; i < 12; i++) {
      ms.add(
        Fixture(
          id: id++,
          comp: 'PL',
          compName: '',
          kickoff: start.add(Duration(days: i)),
          home: '',
          away: '',
          homeId: 1,
          awayId: 10 + i,
          status: 'FINISHED',
          ftH: 3,
          ftA: 0,
        ),
      );
      ms.add(
        Fixture(
          id: id++,
          comp: 'PL',
          compName: '',
          kickoff: start.add(Duration(days: i)),
          home: '',
          away: '',
          homeId: 20 + i,
          awayId: 2,
          status: 'FINISHED',
          ftH: 2,
          ftA: 0,
        ),
      );
      ms.add(
        Fixture(
          id: id++,
          comp: 'PL',
          compName: '',
          kickoff: start.add(Duration(days: i)),
          home: '',
          away: '',
          homeId: 30 + i,
          awayId: 40 + i,
          status: 'FINISHED',
          ftH: 1,
          ftA: 1,
        ),
      );
    }
    final lg = LeagueStats.fromMatches(ms);
    final fx = Fixture(
      id: 999,
      comp: 'PL',
      compName: 'PL',
      kickoff: DateTime.utc(2026, 12, 1),
      home: 'Strong',
      away: 'Weak',
      homeId: 1,
      awayId: 2,
    );
    final e = expectedGoals(fx, lg, lg);
    expect(e.lh, greaterThan(e.la * 2));
    expect(e.why, isNotEmpty);
  });

  test('news matching finds team names', () {
    final items = [
      NewsItem('Arsenal defender out for a month', '', 'BBC', null),
      NewsItem('Chelsea sign striker', '', 'BBC', null),
    ];
    expect(newsFor(items, 'Arsenal', 'Everton').length, 1);
    expect(teamWords('Real Betis'), contains('Betis'));
  });

  test('saved data comes back the same', () {
    final r = MatchRecord(
      fx: Fixture(
        id: 1,
        comp: 'PL',
        compName: 'Premier League',
        kickoff: DateTime.utc(2026, 12, 7, 20),
        home: 'A',
        away: 'B',
        homeId: 1,
        awayId: 2,
      ),
      lh: 1.5,
      la: 1.0,
      why: ['x'],
      app: [Bet('1', 'A win', 0.5, myPct: 60)],
      you: Bet('O2.5', 'Over 2.5 goals', 0.55, odds: 1.9),
    );
    final back = MatchRecord.fromJson(r.toJson());
    expect(back.app.first.myPct, 60);
    expect(back.you!.odds, 1.9);
  });
}
