import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/cups.dart';
import 'package:match_predictor/insight.dart';

Map<String, dynamic> goal(String min, String team, {bool shootout = false}) => {
  'scoringPlay': true,
  'shootout': shootout,
  'clock': {'displayValue': min},
  'team': {'id': team},
};

Map<String, dynamic> event(
  String id,
  String status,
  bool done,
  String hs,
  String as,
  List<Map<String, dynamic>> details, {
  String state = 'post',
}) => {
  'id': id,
  'date': '2026-11-26T17:45Z',
  'season': {'slug': 'league-phase'},
  'status': {
    'type': {'name': status, 'completed': done, 'state': state},
  },
  'competitions': [
    {
      'competitors': [
        {
          'homeAway': 'home',
          'score': hs,
          'team': {'id': '1', 'displayName': 'Home FC'},
        },
        {
          'homeAway': 'away',
          'score': as,
          'team': {'id': '2', 'displayName': 'Away FC'},
        },
      ],
      'details': [
        {
          'scoringPlay': false,
          'clock': {'displayValue': "10'"},
        },
        ...details,
      ],
    },
  ],
};

void main() {
  test('reads an ESPN day: half-time and 90-minute score from goals', () {
    final day = parseCupDay('EL', {
      'events': [
        event('11', 'STATUS_FULL_TIME', true, '2', '1', [
          goal("12'", '1'),
          goal("45'+2'", '2'),
          goal("90'+3'", '1'),
        ]),
        event('12', 'STATUS_FINAL_AET', true, '2', '1', [
          goal("30'", '1'),
          goal("70'", '2'),
          goal("105'", '1'),
        ]),
        event('13', 'STATUS_SCHEDULED', false, '0', '0', [], state: 'pre'),
      ],
    }, 'Europa League');
    expect(day.fixtures.length, 3);
    final a = day.fixtures[0];
    expect(a.id, cupMatchBase + 11);
    expect(a.homeId, cupTeamBase + 1);
    expect(a.kickoff, DateTime.utc(2026, 11, 26, 17, 45));
    expect([a.ftH, a.ftA, a.htH, a.htA], [2, 1, 1, 1]);
    expect(a.finished, true);
    // Extra time does not count for bets: 1-1 after 90 minutes.
    final b = day.fixtures[1];
    expect([b.ftH, b.ftA, b.htH, b.htA], [1, 1, 1, 0]);
    expect(day.fixtures[2].finished, false);
    expect(day.fixtures[2].status, 'SCHEDULED');
    expect(day.teams[cupTeamBase + 2], 'Away FC');
    expect(day.games[0].leaguePhase, true);
  });

  test('goals that do not add up: keep the score, no half-time', () {
    final day = parseCupDay('ECL', {
      'events': [
        event('21', 'STATUS_FULL_TIME', true, '3', '0', [goal("5'", '1')]),
      ],
    }, 'Conference League');
    final f = day.fixtures.single;
    expect([f.ftH, f.ftA, f.htH, f.htA], [3, 0, null, null]);
  });

  test('the old seasons file loads', () {
    final a = CupArchive.parse(File('assets/cups.json').readAsStringSync());
    expect(a.games.length, greaterThan(1000));
    expect(a.games.every((g) => g.finished), true);
    expect(a.games.map((g) => g.comp).toSet(), {'EL', 'ECL'});
    expect(a.teams.length, greaterThan(100));
    final st = CupStudy();
    a.games.forEach(st.add);
    expect(
      st.share(st.home) + st.share(st.draw) + st.share(st.away),
      closeTo(1, 1e-9),
    );
    expect(st.withHalf, greaterThan(1000));
  });

  test('cup game saves and loads', () {
    final g = CupGame(
      cupMatchBase + 5,
      'EL',
      DateTime.utc(2026, 12, 10, 20),
      cupTeamBase + 1,
      cupTeamBase + 2,
      ftH: 1,
      ftA: 0,
      htH: 0,
      htA: 0,
      stage: 'round-of-16',
    );
    final b = CupGame.fromJson(g.toJson());
    expect(
      [b.id, b.comp, b.ftH, b.ftA, b.htH, b.htA, b.stage],
      [g.id, 'EL', 1, 0, 0, 0, 'round-of-16'],
    );
    expect(b.leaguePhase, false);
    expect(
      CupGame.fromJson(CupGame(1, 'EL', DateTime.utc(2026), 2, 3).toJson())
          .finished,
      false,
    );
  });

  test('league-phase stake', () {
    // 36 teams; team i has 18 - i/2 points after 7 games.
    List<Standing> table(int played) => [
      for (int i = 0; i < 36; i++)
        Standing(i)
          ..played = played
          ..won = (36 - i) ~/ 6
          ..drawn = (36 - i) % 6 ~/ 2
          ..lost = played - (36 - i) ~/ 6 - (36 - i) % 6 ~/ 2,
    ];
    final t = table(5);
    final top = cupStakeOf(0, t, leaguePhase: true, stage: 'league-phase');
    expect(top.needs, true);
    // With one game left, 18 points against 14 for 9th: already in the top 8.
    final safe = cupStakeOf(0, table(7), leaguePhase: true, stage: 'x');
    expect(safe.why, contains('Already sure of the top 8'));
    final out = cupStakeOf(
      35,
      [
        for (int i = 0; i < 36; i++)
          Standing(i)
            ..played = 7
            ..won = i < 24 ? 4 : 0,
      ],
      leaguePhase: true,
      stage: 'league-phase',
    );
    expect(out.label, 'Does not need this game');
    expect(out.why, contains('out of the cup'));
    final ko = cupStakeOf(1, t, leaguePhase: false, stage: 'round-of-16');
    expect(ko.label, 'Knock-out game');
    expect(cupSeason(DateTime(2026, 12, 10)), 2026);
    expect(cupSeason(DateTime(2027, 3, 1)), 2026);
  });
}
