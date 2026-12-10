import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/api.dart';
import 'package:match_predictor/markets.dart';
import 'package:match_predictor/model.dart';
import 'package:match_predictor/models.dart';
import 'package:match_predictor/odds.dart';
import 'package:match_predictor/store.dart';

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
      for (final h in handicaps) {
        final s = [
          '1',
          'X',
          '2',
        ].map((o) => p.byId('E:$h:$o')!.p).reduce((a, b) => a + b);
        expect(s, closeTo(1, 0.001));
      }
    });

    test('the stronger team is the home favourite', () {
      expect(p.home, greaterThan(p.away));
      expect(p.byId('E:-1:1')!.p, lessThan(p.home));
    });

    test('handicap labels show both sides', () {
      final q = predict('Weak', 'Strong', 0.8, 2.0);
      expect(q.byId('E:1:2')!.short, 'W2 (−1)');
      expect(q.byId('E:1:1')!.short, 'W1 (+1)');
      expect(q.byId('E:1:2')!.label, 'Handicap: Strong (−1)');
    });
  });

  group('new markets', () {
    test('whole lines give the stake back', () {
      expect(outcome('O2', 1, 1, 0, 0), Outcome.back);
      expect(outcome('O2', 2, 1, 0, 0), Outcome.won);
      expect(outcome('HU1', 1, 3, 0, 0), Outcome.back);
      expect(settle('O2', 1, 1, 0, 0), isNull);
    });
    test('each team 2 or more, win a half, next goal', () {
      expect(settle('B2_Y', 2, 2, null, null), true);
      expect(settle('B2_Y', 2, 1, null, null), false);
      // 1-0 at half-time, 1-2 at the end: home won the 1st half, away the 2nd.
      expect(settle('W1H_Y', 1, 2, 1, 0), true);
      expect(settle('W2H_Y', 1, 2, 1, 0), true);
      expect(settle('W1H_Y', 0, 0, 0, 0), false);
      expect(settle('W1H_Y', 1, 0, null, null), isNull);
      expect(settle('NG:3:0', 1, 1, 0, 0), true);
      expect(settle('NG:2:1', 3, 0, 1, 0), true);
      expect(settle('NG:2:2', 3, 0, 1, 0), false);
      expect(settle('NG:1:1', 1, 1, 0, 0), isNull);
    });
    test('chances add up', () {
      final p = predict('H', 'A', 1.6, 1.1);
      for (final s in p.sections) {
        for (final r in s.rows) {
          if (s.title == 'Next goal') {
            expect(r.fold(0.0, (t, m) => t + m.p), closeTo(1, 0.001));
          } else if (r.length == 2) {
            expect(r[0].p + r[1].p, closeTo(1, 0.001), reason: r[0].id);
          }
        }
      }
      expect(p.byId('O2')!.auto, isFalse);
      expect(p.byId('O2.5')!.auto, isTrue);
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

    test('European handicap (new ids)', () {
      expect(settle('E:-1:1', 2, 0, null, null), true);
      expect(settle('E:-1:X', 2, 1, null, null), true);
      expect(settle('E:-1:2', 1, 1, null, null), true);
      expect(settle('E:2:1', 0, 1, null, null), true);
      expect(settle('E:2:X', 0, 2, null, null), true);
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
        final o = outcome(m.id, 2, 1, 1, 0);
        // Only the scorer markets need data the free plan does not have.
        if (o == Outcome.unknown) {
          expect(
            m.id.startsWith('SUB') || m.id.startsWith('NG:'),
            isTrue,
            reason: m.id,
          );
        }
        expect(betGroups, contains(groupOf(m.id)), reason: m.id);
      }
    });
  });

  test('app bets without odds stay in the odds range', () {
    final p = predict('H', 'A', 2.1, 0.8);
    final picks = chooseAppBets(p, {}, 1.2, 2.2);
    expect(picks, isNotEmpty);
    for (final m in picks) {
      expect(m.fairOdds, inInclusiveRange(1.199, 2.201));
    }
    if (picks.length == 2) {
      expect(groupOf(picks[1].id), isNot(groupOf(picks[0].id)));
      expect(picks[1].fairOdds, greaterThanOrEqualTo(1.5));
    }
  });

  group('bookmaker odds', () {
    // Odds made from a known match (1.6 - 1.1 goals) with a 6% margin.
    Map<String, double> fakeOdds(double lh, double la) {
      final p = predict('H', 'A', lh, la);
      return {for (final m in p.markets) m.id: 1 / (m.p * 1.06)};
    }

    test('margin is removed', () {
      final f = fairChances(fakeOdds(1.6, 1.1));
      expect(f['1']! + f['X']! + f['2']!, closeTo(1, 1e-9));
      expect(f['O2.5']! + f['U2.5']!, closeTo(1, 1e-9));
      expect(
        f['BTTS_Y'],
        closeTo(predict('', '', 1.6, 1.1).byId('BTTS_Y')!.p, 0.02),
      );
    });

    test('Poisson finds the expected goals hidden in the odds', () {
      final fit = fitMarket(fairChances(fakeOdds(1.6, 1.1)))!;
      expect(fit.$1, closeTo(1.6, 0.06));
      expect(fit.$2, closeTo(1.1, 0.06));
    });

    test('handicap sign is found', () {
      final odds = fakeOdds(2.0, 0.7);
      final f = fairChances(odds);
      // The same odds written the other way (handicap for the away team).
      final flipped = <String, double>{};
      f.forEach((k, v) {
        if (k.startsWith('E:')) {
          final p = k.split(':');
          flipped['E:${-int.parse(p[1])}:${p[2]}'] = v;
        } else {
          flipped[k] = v;
        }
      });
      expect(handicapSign(f, flipped, 2.0, 0.7), 1);
      expect(handicapSign(flipped, f, 2.0, 0.7), -1);
    });

    test('odds from the odds service become app bets', () {
      final cat = {
        '101': CatMarket('101', '1x2', 'fulltime', 0, {
          '101': '1',
          '102': 'X',
          '103': '2',
        }),
        '104': CatMarket('104', 'bothteamsscore', 'fulltime', 0, {
          '104': 'Yes',
          '105': 'No',
        }),
        '1010': CatMarket('1010', 'totals', 'fulltime', 2.5, {
          '1': 'Over',
          '2': 'Under',
        }),
        '1011': CatMarket('1011', 'totals', 'fulltime', 2.0, {
          '1': 'Over',
          '2': 'Under',
        }),
        '1012': CatMarket('1012', 'teamtotals-team2', 'fulltime', 1.5, {
          '1': 'Over 1.5',
          '2': 'Under 1.5',
        }),
        '1013': CatMarket('1013', 'spreads-european', 'fulltime', -1, {
          '1': '1',
          '2': 'X',
          '3': '2',
        }),
        '1014': CatMarket('1014', 'totals', 'p1', 0.5, {
          '1': 'Over',
          '2': 'Under',
        }),
        '1015': CatMarket('1015', 'totals', 'p2', 0.5, {
          '1': 'Over',
          '2': 'Under',
        }),
      };
      final raw = {
        '101': {'101': 1.8, '102': 3.6, '103': 4.5},
        '104': {'104': 1.7, '105': 2.1},
        '1010': {'1': 1.9, '2': 1.9},
        '1011': {'1': 1.5, '2': 2.5},
        '1012': {'1': 3.1, '2': 1.35},
        '1013': {'1': 3.2, '2': 3.7, '3': 2.0},
        '1014': {'1': 1.4, '2': 2.8},
        '1015': {'1': 1.25, '2': 3.8},
      };
      final m = mapOdds(raw, cat);
      expect(m.prices['1'], 1.8);
      expect(m.prices['BTTS_N'], 2.1);
      expect(m.prices['O2.5'], 1.9);
      expect(m.prices.containsKey('O2.0'), false); // whole lines are skipped
      expect(m.prices['AU1.5'], 1.35);
      expect(m.prices['E:-1:2'], 2.0);
      expect(mapOdds(raw, cat, hcSign: -1).prices['E:1:X'], 3.7);
      final gbh = eachHalfOdds(m.goal1H, m.goal2H);
      expect(gbh['GBH_Y'], inInclusiveRange(1.3, 2.2));
    });

    test('app bets use real odds and value', () {
      final p = predict('H', 'A', 1.6, 1.1);
      final prices = fakeOdds(1.6, 1.1);
      // One price is generous: the app should see the value.
      prices['BTTS_Y'] = prices['BTTS_Y']! * 1.15;
      final picks = chooseAppBets(p, prices, 1.2, 2.2);
      expect(picks, isNotEmpty);
      expect(picks.map((m) => m.id), contains('BTTS_Y'));
      for (final m in picks) {
        expect(prices[m.id], inInclusiveRange(1.199, 2.201));
      }
    });

    test('best decision mixes both chances', () {
      final p = predict('H', 'A', 1.6, 1.1);
      final prices = fakeOdds(1.6, 1.1);
      final appB = [Bet('1X', 'x', p.byId('1X')!.p, myPct: 50)];
      final you = [Bet('O1.5', 'y', p.byId('O1.5')!.p, myPct: 95)];
      final d = bestDecision(p, appB, you, prices, 0.25, 1.2, 2.2)!;
      expect(d.market.id, 'O1.5');
      expect(d.chance, greaterThan(p.byId('O1.5')!.p));
    });

    test('team names match', () {
      expect(nameSim('Man United', 'Manchester United'), greaterThan(0.9));
      expect(nameSim('Barça', 'FC Barcelona'), greaterThan(0.5));
      expect(nameSim('Bayern', 'FC Bayern München'), greaterThan(0.9));
      expect(nameSim('Arsenal', 'Chelsea'), lessThan(0.34));
    });
  });

  test('learning moves trust towards the better source', () {
    final recs = <MatchRecord>[];
    final rnd = [2, 0, 1, 3, 0, 2, 1, 1, 4, 0];
    for (int i = 0; i < 60; i++) {
      final r = MatchRecord(
        fx: Fixture(
          id: i,
          comp: 'PL',
          compName: '',
          kickoff: DateTime.utc(2026, 1, 1),
          home: 'A',
          away: 'B',
          homeId: 1,
          awayId: 2,
          status: 'FINISHED',
          ftH: rnd[i % 10],
          ftA: rnd[(i + 3) % 10] ~/ 2,
        ),
        lh: 1.5,
        la: 1,
        why: [],
        app: [],
        // Statistics are wild; the bookmaker is close to the real goals.
        lhStats: 3.5,
        laStats: 0.3,
        lhMarket: 1.7,
        laMarket: 0.8,
      );
      recs.add(r);
    }
    final l = learn(recs);
    expect(l.marketLearned, true);
    expect(l.wMarket, greaterThan(0.65));
    expect(l.lossMarket!, lessThan(l.lossStats!));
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
      app: [Bet('1', 'A win', 0.5, myPct: 60, statsP: 0.4)],
      picks: [Bet('O2.5', 'Over 2.5 goals', 0.55, odds: 1.9)],
      best: Bet('BTTS_Y', 'Both', 0.6),
      quotes: {'1': Quote(1.8, 2.0, DateTime.utc(2026), DateTime.utc(2026))},
    );
    final back = MatchRecord.fromJson(r.toJson());
    expect(back.app.first.myPct, 60);
    expect(back.app.first.statsP, 0.4);
    expect(back.picks.first.odds, 1.9);
    expect(back.best!.marketId, 'BTTS_Y');
    expect(back.quotes['1']!.move, closeTo(-0.1, 1e-9));
  });

  test('data from version 1 still loads', () {
    final j =
        MatchRecord(
            fx: Fixture(
              id: 1,
              comp: 'PL',
              compName: '',
              kickoff: DateTime.utc(2026),
              home: 'A',
              away: 'B',
              homeId: 1,
              awayId: 2,
            ),
            lh: 1,
            la: 1,
            why: [],
            app: [],
          ).toJson()
          ..remove('picks')
          ..remove('best')
          ..remove('q')
          ..['you'] = Bet('X', 'Draw', 0.3).toJson()
          ..['our'] = Bet('1X', 'A or draw', 0.6).toJson();
    final back = MatchRecord.fromJson(j);
    expect(back.picks.single.marketId, 'X');
    expect(back.best!.marketId, '1X');
  });
}
