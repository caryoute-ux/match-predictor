// API-Football (api-sports.io). The free plan has 100 requests a day and,
// as far as we know, only old seasons (2022-2024). The app tests the key
// first and uses only what the plan gives.

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api.dart' show ApiError;

/// Our league code -> API-Football league id.
const afLeagues = {
  'PL': 39,
  'PD': 140,
  'SA': 135,
  'BL1': 78,
  'FL1': 61,
  'CL': 2,
  'EL': 3,
  'ECL': 848,
  'DED': 88,
  'PPL': 94,
};

class ApiFootball {
  final String key;
  ApiFootball(this.key);

  static const base = 'https://v3.football.api-sports.io';

  /// Calls one endpoint. Returns the "response" part.
  /// A plan limit comes back as an error with the reason.
  Future<List<dynamic>> get(String path, Map<String, String> q) async {
    if (key.isEmpty) throw ApiError('Add your API-Football key in Settings.');
    http.Response r;
    try {
      r = await http
          .get(
            Uri.parse('$base$path').replace(queryParameters: q),
            headers: {'x-apisports-key': key},
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiError('No internet, or API-Football is not answering.');
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw ApiError('The API-Football key is wrong.');
    }
    if (r.statusCode == 429) {
      throw ApiError('API-Football: too many requests. Try later.');
    }
    if (r.statusCode != 200) {
      throw ApiError('API-Football error ${r.statusCode}.');
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final err = j is Map ? j['errors'] : null;
    if (err is Map && err.isNotEmpty) {
      throw ApiError('API-Football: ${err.values.join(' ')}');
    }
    if (err is List && err.isNotEmpty) {
      throw ApiError('API-Football: ${err.join(' ')}');
    }
    return (j is Map ? j['response'] : null) as List? ?? [];
  }

  /// Plan name and requests used today. Does not count.
  Future<(String, int, int)> status() async {
    final r = await http
        .get(Uri.parse('$base/status'), headers: {'x-apisports-key': key})
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) {
      throw ApiError('API-Football key test failed (${r.statusCode}).');
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final err = j is Map ? j['errors'] : null;
    if (err is Map && err.isNotEmpty) {
      throw ApiError('API-Football: ${err.values.join(' ')}');
    }
    final res = j['response'];
    if (res is! Map) throw ApiError('API-Football: the key was not accepted.');
    final plan = '${res['subscription']?['plan'] ?? '?'}';
    final used = (res['requests']?['current'] as num?)?.toInt() ?? 0;
    final limit = (res['requests']?['limit_day'] as num?)?.toInt() ?? 100;
    return (plan, used, limit);
  }
}

/// One finished or coming match from API-Football.
class AfFixture {
  final int id;
  final DateTime date;
  final int homeId, awayId;
  final String home, away;
  final int? ftH, ftA, htH, htA;
  AfFixture(
    this.id,
    this.date,
    this.homeId,
    this.awayId,
    this.home,
    this.away,
    this.ftH,
    this.ftA,
    this.htH,
    this.htA,
  );

  static AfFixture? fromApi(dynamic f) {
    try {
      final st = '${f['fixture']['status']?['short'] ?? ''}';
      final done = st == 'FT' || st == 'AET' || st == 'PEN';
      int? n(dynamic v) => v is num ? v.toInt() : null;
      return AfFixture(
        f['fixture']['id'] as int,
        DateTime.parse('${f['fixture']['date']}').toUtc(),
        f['teams']['home']['id'] as int,
        f['teams']['away']['id'] as int,
        '${f['teams']['home']['name']}',
        '${f['teams']['away']['name']}',
        // 90 minutes when known (after extra time, the full-time score).
        done
            ? n(f['score']?['fulltime']?['home']) ?? n(f['goals']['home'])
            : null,
        done
            ? n(f['score']?['fulltime']?['away']) ?? n(f['goals']['away'])
            : null,
        n(f['score']?['halftime']?['home']),
        n(f['score']?['halftime']?['away']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// One missing player.
class AfMissing {
  final int team, player, fixture;
  final String teamName, name, type, reason;
  AfMissing(
    this.team,
    this.player,
    this.fixture,
    this.teamName,
    this.name,
    this.type,
    this.reason,
  );

  bool get out => type.toLowerCase().contains('missing');

  static AfMissing? fromApi(dynamic x) {
    try {
      return AfMissing(
        x['team']['id'] as int,
        x['player']['id'] as int,
        x['fixture']['id'] as int,
        '${x['team']['name']}',
        '${x['player']['name']}',
        '${x['player']['type'] ?? ''}',
        '${x['player']['reason'] ?? ''}',
      );
    } catch (_) {
      return null;
    }
  }

  List<dynamic> toJson() => [
    team,
    player,
    fixture,
    teamName,
    name,
    type,
    reason,
  ];
  factory AfMissing.fromJson(List<dynamic> j) => AfMissing(
    j[0] as int,
    j[1] as int,
    j[2] as int,
    j[3] as String,
    j[4] as String,
    j[5] as String,
    j[6] as String,
  );
}

/// Goals of the best scorers: player id -> (team id, name, goals).
Map<int, (int, String, int)> parseScorers(List<dynamic> res) {
  final out = <int, (int, String, int)>{};
  for (final x in res) {
    try {
      final s = (x['statistics'] as List).first;
      final g = (s['goals']?['total'] as num?)?.toInt() ?? 0;
      out[x['player']['id'] as int] = (
        s['team']['id'] as int,
        '${x['player']['name']}',
        g,
      );
    } catch (_) {}
  }
  return out;
}

/// What missing players do to a team, learned from old seasons:
/// goals scored compared with the team's own average, by the share of the
/// team's goals that its missing players had scored.
class MissingStudy {
  // Buckets: 0 = nobody important missing, 1 = under 15% of goals,
  // 2 = 15-30%, 3 = over 30%.
  MissingStudy();

  final List<double> ratioSum = [0, 0, 0, 0];
  final List<int> n = [0, 0, 0, 0];
  int seasons = 0, games = 0;

  static int bucketOf(double share) =>
      share <= 0 ? 0 : (share < 0.15 ? 1 : (share < 0.30 ? 2 : 3));

  static const labels = [
    'Nobody important missing',
    'Missing players with under 15% of the goals',
    'Missing players with 15-30% of the goals',
    'Missing players with over 30% of the goals',
  ];

  /// Goals compared with normal (1.0 = normal) for this bucket.
  double ratio(int b) => n[b] < 15 ? _prior[b] : ratioSum[b] / n[b];
  static const _prior = [1.0, 0.95, 0.85, 0.75];

  /// Multiplier for a team's attack when players with [share] of the
  /// goals are missing.
  double factorFor(double share) {
    if (share <= 0) return 1;
    final b = bucketOf(share);
    final base = ratio(0) <= 0 ? 1.0 : ratio(0);
    return (ratio(b) / base).clamp(0.5, 1.1);
  }

  /// Adds one league season.
  void addSeason(
    List<AfFixture> fixtures,
    List<AfMissing> missing,
    Map<int, (int, String, int)> scorers,
  ) {
    seasons++;
    final teamGoals = <int, int>{}, teamGames = <int, int>{};
    for (final f in fixtures) {
      if (f.ftH == null) continue;
      teamGoals[f.homeId] = (teamGoals[f.homeId] ?? 0) + f.ftH!;
      teamGoals[f.awayId] = (teamGoals[f.awayId] ?? 0) + f.ftA!;
      teamGames[f.homeId] = (teamGames[f.homeId] ?? 0) + 1;
      teamGames[f.awayId] = (teamGames[f.awayId] ?? 0) + 1;
    }
    final byFix = <int, List<AfMissing>>{};
    for (final m in missing) {
      if (m.out) (byFix[m.fixture] ??= []).add(m);
    }
    for (final f in fixtures) {
      if (f.ftH == null) continue;
      for (final (team, goals) in [(f.homeId, f.ftH!), (f.awayId, f.ftA!)]) {
        final tg = teamGoals[team] ?? 0, gp = teamGames[team] ?? 0;
        if (gp < 10 || tg < 10) continue;
        double share = 0;
        for (final m in byFix[f.id] ?? const <AfMissing>[]) {
          if (m.team != team) continue;
          final s = scorers[m.player];
          if (s != null && s.$1 == team) share += s.$3 / tg;
        }
        final b = bucketOf(share);
        ratioSum[b] += goals / (tg / gp);
        n[b]++;
        games++;
      }
    }
  }

  Map<String, dynamic> toJson() => {
    'r': ratioSum,
    'n': n,
    's': seasons,
    'g': games,
  };
  factory MissingStudy.fromJson(Map<String, dynamic> j) {
    final m = MissingStudy();
    final r = j['r'] as List, c = j['n'] as List;
    for (int i = 0; i < 4; i++) {
      m.ratioSum[i] = (r[i] as num).toDouble();
      m.n[i] = c[i] as int;
    }
    m.seasons = j['s'] ?? 0;
    m.games = j['g'] ?? 0;
    return m;
  }
}
