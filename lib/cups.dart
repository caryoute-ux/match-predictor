// Europa League and Conference League.
// They are not in the free football-data.org plan, so fixtures and results
// come from ESPN's free scoreboard (no key). Old seasons ship with the app
// in assets/cups.json (built from the same source).

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'insight.dart';
import 'models.dart';

/// Our code -> ESPN league slug.
const cupSlugs = {'EL': 'uefa.europa', 'ECL': 'uefa.europa.conf'};

/// ESPN ids are moved up so they never meet football-data.org ids.
const cupTeamBase = 10000000;
const cupMatchBase = 1000000000;

bool isCup(String comp) => cupSlugs.containsKey(comp);

/// One cup match (finished or not).
class CupGame {
  final int id; // our match id (cupMatchBase + ESPN id)
  final String comp; // EL or ECL
  final DateTime kickoff; // UTC
  final int homeId, awayId; // our team ids (cupTeamBase + ESPN id)
  final int? ftH, ftA, htH, htA; // 90 minutes; null = not played
  final String stage; // league-phase, round-of-16 ...

  const CupGame(
    this.id,
    this.comp,
    this.kickoff,
    this.homeId,
    this.awayId, {
    this.ftH,
    this.ftA,
    this.htH,
    this.htA,
    this.stage = '',
  });

  bool get finished => ftH != null && ftA != null;
  bool get leaguePhase => stage == 'league-phase' || stage == 'group-stage';

  Played get played => Played(
    homeId,
    awayId,
    ftH!,
    ftA!,
    kickoff,
    htH: htH != null && htH! >= 0 ? htH : null,
    htA: htA != null && htA! >= 0 ? htA : null,
  );

  List<dynamic> toJson() => [
    id,
    comp,
    kickoff.millisecondsSinceEpoch,
    homeId,
    awayId,
    ftH ?? -1,
    ftA ?? -1,
    htH ?? -1,
    htA ?? -1,
    stage,
  ];

  factory CupGame.fromJson(List<dynamic> j) {
    int? n(dynamic v) => v is int && v >= 0 ? v : null;
    return CupGame(
      j[0] as int,
      j[1] as String,
      DateTime.fromMillisecondsSinceEpoch(j[2] as int, isUtc: true),
      j[3] as int,
      j[4] as int,
      ftH: n(j[5]),
      ftA: n(j[6]),
      htH: n(j[7]),
      htA: n(j[8]),
      stage: j.length > 9 ? '${j[9]}' : '',
    );
  }
}

/// The old seasons file shipped with the app.
class CupArchive {
  final List<CupGame> games;
  final Map<int, String> teams;
  CupArchive(this.games, this.teams);

  factory CupArchive.parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final stages = List<String>.from(j['stages'] ?? []);
    final teams = <int, String>{
      for (final e in (j['teams'] as Map).entries)
        cupTeamBase + int.parse(e.key as String): e.value as String,
    };
    final games = <CupGame>[];
    for (final r in j['rows'] as List) {
      final x = r as List;
      int? n(dynamic v) => v is int && v >= 0 ? v : null;
      final st = x[9] as int;
      games.add(
        CupGame(
          cupMatchBase + (x[0] as int),
          x[1] == 0 ? 'EL' : 'ECL',
          DateTime.fromMillisecondsSinceEpoch(x[2] as int, isUtc: true),
          cupTeamBase + (x[3] as int),
          cupTeamBase + (x[4] as int),
          ftH: n(x[5]),
          ftA: n(x[6]),
          htH: n(x[7]),
          htA: n(x[8]),
          stage: st >= 0 && st < stages.length ? stages[st] : '',
        ),
      );
    }
    return CupArchive(games, teams);
  }
}

/// One day of a cup from ESPN: the matches and the team names.
class CupDay {
  final List<CupGame> games;
  final List<Fixture> fixtures;
  final Map<int, String> teams;
  CupDay(this.games, this.fixtures, this.teams);
}

int _minute(String? s) {
  final m = RegExp(r"^(\d+)'").firstMatch(s ?? '');
  return m == null ? -1 : int.parse(m.group(1)!);
}

/// Reads one ESPN scoreboard answer.
CupDay parseCupDay(String comp, Map<String, dynamic> j, String compName) {
  final games = <CupGame>[];
  final fixtures = <Fixture>[];
  final teams = <int, String>{};
  for (final e in (j['events'] as List? ?? [])) {
    try {
      final c = (e['competitions'] as List).first as Map;
      final side = <String, Map>{
        for (final t in c['competitors'] as List) '${t['homeAway']}': t as Map,
      };
      final h = side['home'], a = side['away'];
      if (h == null || a == null) continue;
      final hid = int.parse('${h['team']['id']}');
      final aid = int.parse('${a['team']['id']}');
      final hName = '${h['team']['displayName'] ?? h['team']['name']}';
      final aName = '${a['team']['displayName'] ?? a['team']['name']}';
      teams[cupTeamBase + hid] = hName;
      teams[cupTeamBase + aid] = aName;
      final type = (e['status']?['type'] ?? {}) as Map;
      final name = '${type['name'] ?? ''}';
      final done = type['completed'] == true;
      int? ftH, ftA, htH, htA;
      String status;
      if (done) {
        final sh = int.tryParse('${h['score'] ?? ''}') ?? 0;
        final sa = int.tryParse('${a['score'] ?? ''}') ?? 0;
        // Goals with their minute: half-time and the 90-minute score.
        final tot = [0, 0], ht = [0, 0], ft = [0, 0];
        var ok = true;
        for (final g in (c['details'] as List? ?? [])) {
          if (g['scoringPlay'] != true || g['shootout'] == true) continue;
          final mi = _minute(g['clock']?['displayValue']?.toString());
          final tid = int.tryParse('${g['team']?['id']}');
          final s = tid == hid ? 0 : (tid == aid ? 1 : -1);
          if (mi < 0 || s < 0) {
            ok = false;
            break;
          }
          tot[s]++;
          if (mi <= 45) ht[s]++;
          if (mi <= 90) ft[s]++;
        }
        if (ok && tot[0] == sh && tot[1] == sa) {
          ftH = ft[0];
          ftA = ft[1];
          htH = ht[0];
          htA = ht[1];
        } else if (name == 'STATUS_FULL_TIME') {
          ftH = sh;
          ftA = sa;
        }
        status = ftH == null ? 'AWARDED' : 'FINISHED';
      } else if (name.contains('POSTPONED') || name.contains('CANCELED')) {
        status = 'POSTPONED';
      } else if (type['state'] == 'in') {
        status = 'IN_PLAY';
      } else {
        status = 'SCHEDULED';
      }
      final id = cupMatchBase + int.parse('${e['id']}');
      final kickoff = DateTime.parse('${e['date']}').toUtc();
      final stage = '${e['season']?['slug'] ?? ''}';
      games.add(
        CupGame(
          id,
          comp,
          kickoff,
          cupTeamBase + hid,
          cupTeamBase + aid,
          ftH: ftH,
          ftA: ftA,
          htH: htH,
          htA: htA,
          stage: stage,
        ),
      );
      fixtures.add(
        Fixture(
          id: id,
          comp: comp,
          compName: compName,
          kickoff: kickoff,
          home: hName,
          away: aName,
          homeId: cupTeamBase + hid,
          awayId: cupTeamBase + aid,
          status: status,
          ftH: ftH,
          ftA: ftA,
          htH: htH,
          htA: htA,
        ),
      );
    } catch (_) {
      // Skip a match we cannot read.
    }
  }
  return CupDay(games, fixtures, teams);
}

/// Loads one day of one cup. Free, no key.
Future<CupDay?> loadCupDay(String comp, DateTime day, String compName) async {
  final d =
      '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';
  try {
    final r = await http
        .get(
          Uri.parse(
            'https://site.api.espn.com/apis/site/v2/sports/soccer/${cupSlugs[comp]}/scoreboard?dates=$d',
          ),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return null;
    return parseCupDay(
      comp,
      jsonDecode(r.body) as Map<String, dynamic>,
      compName,
    );
  } catch (_) {
    return null;
  }
}

/// The season a date belongs to (July to June): 2026 for 2026-27.
int cupSeason(DateTime d) => d.month >= 7 ? d.year : d.year - 1;

/// What the stake is for a team in a cup.
/// League phase: 36 teams, 8 games. 1-8 go to the last 16, 9-24 to the
/// play-offs, 25-36 are out.
Stake cupStakeOf(
  int team,
  List<Standing> table, {
  required bool leaguePhase,
  required String stage,
  int? nextGameDays,
  String? nextGameName,
  String form = '',
}) {
  final soon = nextGameDays != null && nextGameDays <= 3;
  final soonText = soon
      ? ' Next game in $nextGameDays day${nextGameDays == 1 ? '' : 's'}${nextGameName == null ? '' : ': $nextGameName'}.'
      : '';
  if (!leaguePhase) {
    final s = stage.replaceAll('-', ' ');
    return Stake(
      'Knock-out game',
      'Cup knock-out (${s.isEmpty ? 'tie' : s}): the tie matters, but a team that won the first leg well may rest players.$form$soonText',
      risky: soon,
    );
  }
  final i = table.indexWhere((r) => r.team == team);
  if (i < 0 || table.length < 20) {
    return Stake(
      'Cup game',
      'League phase. Not enough table data yet.$form$soonText',
      risky: soon,
    );
  }
  final row = table[i];
  final pos = i + 1;
  final left = (8 - row.played).clamp(0, 8);
  final maxGain = left * 3;
  int ptsAt(int p) => p <= table.length ? table[p - 1].pts : 0;
  final where =
      'League phase: position $pos of ${table.length}, ${row.pts} points, $left game${left == 1 ? '' : 's'} left.';
  // Already sure of its place, and cannot move up or down a group.
  final canTop8 = pos <= 8 || row.pts + maxGain >= ptsAt(8);
  final sureTop8 = pos <= 8 && row.pts > ptsAt(9) + maxGain;
  final canTop24 = pos <= 24 || row.pts + maxGain >= ptsAt(24);
  final sureTop24 = pos <= 24 && row.pts > ptsAt(25) + maxGain;
  if (left == 0) {
    return Stake('Cup game', '$where$form$soonText', risky: soon);
  }
  if (sureTop8) {
    return Stake(
      'Does not need this game',
      'Already sure of the top 8 (last 16). $where$form$soonText',
      needs: false,
      risky: true,
    );
  }
  if (!canTop24) {
    return Stake(
      'Does not need this game',
      'Already out of the cup. $where$form$soonText',
      needs: false,
      risky: true,
    );
  }
  if (sureTop24 && !canTop8) {
    return Stake(
      'Does not need this game',
      'Sure of the play-offs (9-24) but cannot reach the top 8. $where$form$soonText',
      needs: false,
      risky: true,
    );
  }
  return Stake(
    'Needs the points',
    '${pos <= 8 ? 'Fighting to stay in the top 8.' : (pos <= 24 ? 'Fighting for the top 8 or to stay in the top 24.' : 'Fighting to reach the top 24.')} $where$form$soonText',
    risky: soon,
  );
}

/// Numbers for the Odds Lab: how cup games end.
class CupStudy {
  int n = 0, home = 0, draw = 0, away = 0, btts = 0, o15 = 0, o25 = 0;
  int withHalf = 0, eachHalf = 0, firstHalfGoals = 0, goals = 0;

  void add(CupGame g) {
    if (!g.finished) return;
    n++;
    final h = g.ftH!, a = g.ftA!;
    if (h > a) {
      home++;
    } else if (h == a) {
      draw++;
    } else {
      away++;
    }
    if (h > 0 && a > 0) btts++;
    if (h + a > 1) o15++;
    if (h + a > 2) o25++;
    if (g.htH != null && g.htA != null && g.htH! >= 0) {
      withHalf++;
      final f = g.htH! + g.htA!;
      firstHalfGoals += f;
      goals += h + a;
      if (f > 0 && h + a - f > 0) eachHalf++;
    }
  }

  double share(int x) => n == 0 ? 0 : x / n;
  double get eachHalfShare => withHalf == 0 ? 0 : eachHalf / withHalf;
  double get firstHalfShare => goals == 0 ? 0 : firstHalfGoals / goals;
}
