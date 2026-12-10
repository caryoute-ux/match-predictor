import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api.dart' show ApiError;

/// OddsPapi (oddspapi.io): bookmaker odds, 1xBet included.
/// Free plan: 250 requests per month. /account and /historical-odds are free.
class OddsPapi {
  final String key;
  OddsPapi(this.key);

  static const base = 'https://api.oddspapi.io/v4';
  static DateTime _last = DateTime(2000);

  /// What the last odds request answered, for the odds check (no key inside).
  static String lastShape = '';

  Future<dynamic> _get(
    String path,
    Map<String, String> q, {
    Duration gap = const Duration(milliseconds: 1100),
  }) async {
    if (key.isEmpty) throw ApiError('Add your odds key in Settings.');
    final wait = gap - DateTime.now().difference(_last);
    if (wait > Duration.zero) await Future.delayed(wait);
    final uri = Uri.parse('$base$path')
        .replace(queryParameters: {...q, 'apiKey': key});
    http.Response r;
    try {
      r = await http.get(uri).timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiError('No internet, or the odds service is not answering.');
    } finally {
      _last = DateTime.now();
    }
    if (r.statusCode == 429) {
      // Too fast: wait a little and try once more.
      await Future.delayed(gap * 2);
      r = await http.get(uri).timeout(const Duration(seconds: 30));
      _last = DateTime.now();
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw ApiError(
        'The odds key is wrong, or the monthly free requests are finished.',
      );
    }
    if (r.statusCode != 200) {
      throw ApiError('Odds service error ${r.statusCode}. Try again later.');
    }
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// Free. Returns (used, limit) requests this month.
  Future<(int, int)> account() async {
    final j = await _get('/account', {}, gap: Duration.zero);
    final used = _findNum(j, 'request_count') ?? _findNum(j, 'requestCount');
    final limit = _findNum(j, 'request_limit') ?? _findNum(j, 'requestLimit');
    return (used?.toInt() ?? 0, limit?.toInt() ?? 250);
  }

  /// 1 request. The list of all markets, kept forever on the phone.
  Future<Map<String, CatMarket>> catalogue() async {
    final j = await _get('/markets', {});
    final out = <String, CatMarket>{};
    for (final m in _list(j)) {
      final c = CatMarket.fromApi(m);
      if (c != null && c.useful) out[c.id] = c;
    }
    return out;
  }

  /// 1 request. Soccer team names: id -> name.
  Future<Map<String, String>> participants() async {
    final j = await _get('/participants', {'sportId': '10'});
    final out = <String, String>{};
    if (j is Map) {
      j.forEach((k, v) {
        if (v is String) {
          out['$k'] = v;
        } else if (v is Map) {
          final n = v['name'] ?? v['participantName'];
          if (n != null) out['${v['participantId'] ?? v['id'] ?? k}'] = '$n';
        }
      });
    } else {
      for (final v in _list(j)) {
        final n = v['name'] ?? v['participantName'];
        final id = v['participantId'] ?? v['id'];
        if (n != null && id != null) out['$id'] = '$n';
      }
    }
    return out;
  }

  /// 1 request for up to 5 leagues: all coming matches with odds.
  Future<List<OddsFixture>> byTournaments(
    List<int> ids,
    String bookmaker,
  ) async {
    final j = await _get('/odds-by-tournaments', {
      'tournamentIds': ids.join(','),
      'bookmaker': bookmaker,
    });
    lastShape = describeShape(j, bookmaker);
    return _list(j)
        .map((f) => OddsFixture.fromApi(f, bookmaker))
        .whereType<OddsFixture>()
        .toList();
  }

  /// 1 request. Team names of one league's coming matches: id -> name.
  Future<Map<String, String>> fixtureNames(int tournamentId) async {
    dynamic j;
    try {
      j = await _get('/fixtures', {
        'tournamentId': '$tournamentId',
        'statusId': '0',
      });
    } on ApiError {
      j = await _get('/fixtures', {'tournamentId': '$tournamentId'});
    }
    final out = <String, String>{};
    for (final f in _list(j)) {
      for (final k in ['1', '2']) {
        final id = f['participant${k}Id'], n = f['participant${k}Name'];
        if (id != null && n != null && '$n'.isNotEmpty) out['$id'] = '$n';
      }
    }
    return out;
  }

  /// 1 request. All soccer leagues (only used if a league id is wrong).
  Future<List<Map<String, dynamic>>> tournaments() async =>
      _list(await _get('/tournaments', {'sportId': '10'}));

  /// Free, finished matches only. Price history per market/outcome,
  /// newest first: marketId -> outcomeId -> [(time, price)].
  Future<Map<String, Map<String, List<(DateTime, double)>>>> history(
    String fixtureId,
    String bookmaker,
  ) async {
    final j = await _get('/historical-odds', {
      'fixtureId': fixtureId,
      'bookmakers': bookmaker,
    }, gap: const Duration(milliseconds: 5200));
    final bk = _book(j, bookmaker);
    final out = <String, Map<String, List<(DateTime, double)>>>{};
    final markets = bk?['markets'];
    if (markets is! Map) return out;
    markets.forEach((mid, m) {
      final outs = m is Map ? m['outcomes'] : null;
      if (outs is! Map) return;
      outs.forEach((oid, o) {
        final pl = o is Map ? o['players'] : null;
        var raw = pl is Map ? (pl['0'] ?? pl.values.firstOrNull) : o;
        if (raw is Map) raw = raw['history'] ?? raw['prices'] ?? [raw];
        if (raw is! List) return;
        final pts = <(DateTime, double)>[];
        for (final e in raw) {
          if (e is! Map) continue;
          final t = DateTime.tryParse(
            '${e['createdAt'] ?? e['changedAt'] ?? ''}',
          );
          final p = (e['price'] as num?)?.toDouble();
          if (t != null && p != null && p > 1) pts.add((t, p));
        }
        pts.sort((a, b) => b.$1.compareTo(a.$1)); // newest first
        if (pts.isNotEmpty) (out['$mid'] ??= {})['$oid'] = pts;
      });
    });
    return out;
  }
}

num? _findNum(dynamic j, String key) {
  if (j is Map) {
    if (j[key] is num) return j[key];
    for (final v in j.values) {
      final r = _findNum(v, key);
      if (r != null) return r;
    }
  } else if (j is List) {
    for (final v in j) {
      final r = _findNum(v, key);
      if (r != null) return r;
    }
  }
  return null;
}

List<Map<String, dynamic>> _list(dynamic j) {
  if (j is List) return j.whereType<Map<String, dynamic>>().toList();
  if (j is Map) {
    for (final k in ['data', 'fixtures', 'markets', 'tournaments', 'items']) {
      if (j[k] is List) return _list(j[k]);
    }
    // A map of id -> object.
    final v = j.values.whereType<Map<String, dynamic>>().toList();
    if (v.length == j.length) return v;
  }
  return [];
}

Map? _book(dynamic j, String slug) {
  if (j is! Map) return null;
  for (final k in ['bookmakerOdds', 'bookmakers']) {
    final b = j[k];
    if (b is Map && b[slug] is Map) return b[slug];
  }
  if (j['markets'] is Map) return j;
  return null;
}

/// One market from the OddsPapi catalogue.
class CatMarket {
  final String id, type, period;
  final double handicap;
  final Map<String, String> outcomes; // outcomeId -> name
  CatMarket(this.id, this.type, this.period, this.handicap, this.outcomes);

  static const types = {
    '1x2',
    'doublechance',
    'bothteamsscore',
    'totals',
    'teamtotals-team1',
    'teamtotals-team2',
    'spreads-european',
  };
  bool get useful =>
      types.contains(type) &&
      (period == 'fulltime' ||
          (type == 'totals' &&
              handicap == 0.5 &&
              (period == 'p1' || period == 'p2')));

  static CatMarket? fromApi(Map<String, dynamic> m) {
    final id = m['marketId'];
    if (id == null) return null;
    final outs = <String, String>{};
    for (final o in (m['outcomes'] as List? ?? [])) {
      if (o is Map && o['outcomeId'] != null) {
        outs['${o['outcomeId']}'] = '${o['outcomeName'] ?? ''}';
      }
    }
    return CatMarket(
      '$id',
      '${m['marketType'] ?? ''}'.toLowerCase(),
      '${m['period'] ?? 'fulltime'}'.toLowerCase(),
      (m['handicap'] as num?)?.toDouble() ?? 0,
      outs,
    );
  }

  Map<String, dynamic> toJson() => {
    'i': id,
    't': type,
    'p': period,
    'h': handicap,
    'o': outcomes,
  };
  factory CatMarket.fromJson(Map<String, dynamic> j) => CatMarket(
    j['i'],
    j['t'],
    j['p'],
    (j['h'] as num).toDouble(),
    Map<String, String>.from(j['o']),
  );
}

/// One coming match with its odds: marketId -> outcomeId -> price.
class OddsFixture {
  final String id, p1, p2;
  final int? tournament;
  final DateTime start;
  final Map<String, Map<String, double>> odds;
  OddsFixture(
    this.id,
    this.p1,
    this.p2,
    this.tournament,
    this.start,
    this.odds,
  );

  static OddsFixture? fromApi(Map<String, dynamic> f, String slug) {
    final id = f['fixtureId'];
    final start = DateTime.tryParse('${f['startTime'] ?? ''}');
    if (id == null || start == null) return null;
    final odds = <String, Map<String, double>>{};
    final markets = _book(f, slug)?['markets'];
    if (markets is Map) {
      markets.forEach((mid, m) {
        final outs = m is Map ? m['outcomes'] : null;
        if (outs is! Map) return;
        outs.forEach((oid, o) {
          final pl = o is Map ? o['players'] : null;
          final pr = pl is Map ? (pl['0'] ?? pl.values.firstOrNull) : o;
          if (pr is! Map || pr['active'] == false) return;
          final price = (pr['price'] as num?)?.toDouble();
          if (price != null && price > 1) (odds['$mid'] ??= {})['$oid'] = price;
        });
      });
    }
    return OddsFixture(
      '$id',
      '${f['participant1Id'] ?? ''}',
      '${f['participant2Id'] ?? ''}',
      (f['tournamentId'] as num?)?.toInt(),
      start.toUtc(),
      odds,
    );
  }
}

// ---------- From OddsPapi markets to the app's bet ids ----------

String? _fmtLine(double l) {
  // Only half lines (0.5, 1.5 ...): no money back, simple to settle.
  final twice = l * 2;
  if (twice != twice.roundToDouble() || twice.round().isEven) return null;
  return '$l';
}

/// Turns raw odds into prices for the app's bet ids.
/// [hcSign] is 1 if the European handicap is given to the home team, -1 if
/// it is given to the away team. Returns null keys for unknown markets.
/// Also returns the first-half / second-half "over 0.5" fair chances.
class Mapped {
  final Map<String, double> prices = {};
  double? goal1H, goal2H; // fair chance of a goal in each half
}

Mapped mapOdds(
  Map<String, Map<String, double>> odds,
  Map<String, CatMarket> cat, {
  int hcSign = 1,
}) {
  final out = Mapped();
  odds.forEach((mid, outs) {
    final c = cat[mid];
    if (c == null) return;
    outs.forEach((oid, price) {
      final n = (c.outcomes[oid] ?? '').toLowerCase().replaceAll(' ', '');
      String? id;
      switch (c.type) {
        case '1x2':
          id = {'1': '1', 'x': 'X', 'draw': 'X', '2': '2'}[n];
        case 'doublechance':
          id = {
            '1x': '1X',
            'x1': '1X',
            '12': '12',
            '21': '12',
            'x2': 'X2',
            '2x': 'X2',
          }[n];
        case 'bothteamsscore':
          id = n.startsWith('y')
              ? 'BTTS_Y'
              : (n.startsWith('n') ? 'BTTS_N' : null);
        case 'totals':
          if (c.period != 'fulltime') return;
          final ou = n.startsWith('o') ? 'O' : (n.startsWith('u') ? 'U' : null);
          final l = _fmtLine(c.handicap);
          if (ou != null && l != null) id = '$ou$l';
        case 'teamtotals-team1':
        case 'teamtotals-team2':
          final ou = n.startsWith('o') ? 'O' : (n.startsWith('u') ? 'U' : null);
          final t = c.type.endsWith('1') ? 'H' : 'A';
          final l = _fmtLine(c.handicap);
          if (ou != null && l != null) id = '$t$ou$l';
        case 'spreads-european':
          final h = c.handicap.round();
          if (h == c.handicap && h != 0) {
            final o = {'1': '1', 'x': 'X', 'draw': 'X', '2': '2'}[n];
            if (o != null) id = 'E:${h * hcSign}:$o';
          }
      }
      if (id != null) out.prices[id] = price;
    });
  });
  // Goal in each half: from the first-half and second-half over/under 0.5.
  for (final p in ['p1', 'p2']) {
    for (final e in odds.entries) {
      final c = cat[e.key];
      if (c == null || c.type != 'totals' || c.period != p) continue;
      double? o, u;
      e.value.forEach((oid, price) {
        final n = (c.outcomes[oid] ?? '').toLowerCase();
        if (n.startsWith('o')) o = price;
        if (n.startsWith('u')) u = price;
      });
      if (o != null && u != null) {
        final f = (1 / o!) / (1 / o! + 1 / u!);
        if (p == 'p1') {
          out.goal1H = f;
        } else {
          out.goal2H = f;
        }
      }
    }
  }
  return out;
}

/// Odds groups that add up to 100% (used to remove the bookmaker margin).
List<List<String>> marketGroups(Iterable<String> ids) {
  final s = ids.toSet();
  final g = <List<String>>[
    ['1', 'X', '2'],
    ['BTTS_Y', 'BTTS_N'],
  ];
  for (final id in s) {
    final m = RegExp(r'^([HA]?)O([\d.]+)$').firstMatch(id);
    if (m != null) g.add([id, '${m.group(1)}U${m.group(2)}']);
    if (id.startsWith('E:') && id.endsWith(':1')) {
      final h = id.split(':')[1];
      g.add(['E:$h:1', 'E:$h:X', 'E:$h:2']);
    }
  }
  return g.where((x) => x.every(s.contains)).toList();
}

/// Fair chances (bookmaker margin removed) for every id in a full group.
Map<String, double> fairChances(Map<String, double> prices) {
  final out = <String, double>{};
  for (final g in marketGroups(prices.keys)) {
    final inv = g.map((i) => 1 / prices[i]!).toList();
    final s = inv.fold(0.0, (a, b) => a + b);
    for (int k = 0; k < g.length; k++) {
      out[g[k]] = inv[k] / s;
    }
  }
  return out;
}

// ---------- Team names ----------

const _accents = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
  'ñ': 'n',
  'ß': 'ss',
  'ł': 'l',
  'š': 's',
  'ž': 'z',
  'ć': 'c',
  'č': 'c',
};
const _noise = {
  'fc',
  'cf',
  'afc',
  'ac',
  'as',
  'sc',
  'ssc',
  'club',
  'de',
  'calcio',
  'sv',
  'vfl',
  'vfb',
  'tsg',
  'fsv',
  'rc',
  'ogc',
  'sl',
  'cd',
  'ud',
  'rcd',
  'sd',
  'the',
  'and',
  '1',
  '04',
  '05',
  '1899',
  '1900',
  '1901',
  '1907',
  '1909',
  '1913',
};

// Same club, different names in different data sources.
const _aliases = {
  'hsv': 'hamburger',
  'koln': 'cologne',
  'koeln': 'cologne',
  'munchen': 'munich',
  'muenchen': 'munich',
  'nurnberg': 'nuremberg',
  'gladbach': 'monchengladbach',
  'psg': 'paris',
  'inter': 'internazionale',
  'milano': 'milan',
  'roma': 'rome',
  'napoli': 'naples',
};

List<String> nameWords(String s) {
  var t = s.toLowerCase();
  _accents.forEach((k, v) => t = t.replaceAll(k, v));
  t = t.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  return t
      .split(' ')
      .where((w) => w.isNotEmpty && !_noise.contains(w))
      .map((w) => _aliases[w] ?? w)
      .toList();
}

/// How similar two team names are, 0..1.
double nameSim(String a, String b) {
  final x = nameWords(a), y = nameWords(b);
  if (x.isEmpty || y.isEmpty) return 0;
  // Word starts: "man utd" ~ "manchester united".
  int hit = 0;
  final short = x.length <= y.length ? x : y,
      long = x.length <= y.length ? y : x;
  for (final w in short) {
    if (long.any(
      (v) =>
          v == w ||
          (w.length >= 3 && v.startsWith(w)) ||
          (v.length >= 3 && w.startsWith(v)),
    )) {
      hit++;
    }
  }
  final words = hit / short.length;
  // Letter groups: "barca" ~ "barcelona".
  Set<String> tri(List<String> ws) {
    final s = ws.join(' ');
    return {for (int i = 0; i + 3 <= s.length; i++) s.substring(i, i + 3)};
  }

  final ta = tri(x), tb = tri(y);
  final inter = ta.intersection(tb).length;
  final letters = ta.isEmpty || tb.isEmpty
      ? 0.0
      : inter / (ta.length < tb.length ? ta.length : tb.length);
  return words > letters ? words : letters;
}

/// A short description of an odds answer: its shape and the bookmakers in it.
String describeShape(dynamic j, String slug) {
  final l = _list(j);
  final top = j is Map
      ? 'an object with keys ${j.keys.take(6).join(', ')}'
      : (j is List ? 'a list of ${j.length}' : j.runtimeType.toString());
  if (l.isEmpty) return 'Answer: $top. No matches inside.';
  final f = l.first;
  final books = <String>{};
  int withSlug = 0;
  for (final x in l) {
    final b = x['bookmakerOdds'] ?? x['bookmakers'];
    if (b is Map) {
      books.addAll(b.keys.map((k) => '$k'));
      if (b[slug] is Map) withSlug++;
    }
  }
  return 'Answer: $top, ${l.length} matches. First match keys: ${f.keys.take(8).join(', ')}. '
      'Bookmakers seen: ${books.isEmpty ? 'none' : books.take(6).join(', ')}. '
      'Matches with "$slug": $withSlug.';
}
