// Team details, league tables, "what is at stake", danger warnings,
// the old-seasons study and combo math. Pure functions: no network here.
import 'dart:math';

/// One finished league match from the free data.
class Played {
  final int homeId, awayId, ftH, ftA;
  final int? htH, htA;
  final DateTime kickoff; // UTC
  const Played(
    this.homeId,
    this.awayId,
    this.ftH,
    this.ftA,
    this.kickoff, {
    this.htH,
    this.htA,
  });

  /// From the saved list: [home, away, ftH, ftA, kickoffMs, htH, htA].
  /// Half-time is -1 when missing; old saves have only 5 numbers.
  factory Played.fromRow(List<int> e) => Played(
    e[0],
    e[1],
    e[2],
    e[3],
    DateTime.fromMillisecondsSinceEpoch(e[4], isUtc: true),
    htH: e.length > 6 && e[5] >= 0 ? e[5] : null,
    htA: e.length > 6 && e[6] >= 0 ? e[6] : null,
  );
}

/// One game seen from one team.
class TeamGame {
  final DateTime date;
  final int oppId;
  final bool home;
  final int gf, ga;
  final int? hgf, hga; // half-time
  const TeamGame(
    this.date,
    this.oppId,
    this.home,
    this.gf,
    this.ga, {
    this.hgf,
    this.hga,
  });
  String get res => gf > ga ? 'W' : (gf == ga ? 'D' : 'L');
}

List<TeamGame> gamesOf(int team, List<Played> all) {
  final out = <TeamGame>[];
  for (final m in all) {
    if (m.homeId == team) {
      out.add(
        TeamGame(
          m.kickoff,
          m.awayId,
          true,
          m.ftH,
          m.ftA,
          hgf: m.htH,
          hga: m.htA,
        ),
      );
    } else if (m.awayId == team) {
      out.add(
        TeamGame(
          m.kickoff,
          m.homeId,
          false,
          m.ftA,
          m.ftH,
          hgf: m.htA,
          hga: m.htH,
        ),
      );
    }
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

class Standing {
  final int team;
  int played = 0, won = 0, drawn = 0, lost = 0, gf = 0, ga = 0;
  Standing(this.team);
  int get pts => won * 3 + drawn;
  int get gd => gf - ga;
}

/// League table from results. Sorted: points, goal difference, goals.
List<Standing> tableOf(List<Played> all) {
  final t = <int, Standing>{};
  void add(int id, int f, int a) {
    final r = t[id] ??= Standing(id);
    r.played++;
    r.gf += f;
    r.ga += a;
    if (f > a) {
      r.won++;
    } else if (f == a) {
      r.drawn++;
    } else {
      r.lost++;
    }
  }

  for (final m in all) {
    add(m.homeId, m.ftH, m.ftA);
    add(m.awayId, m.ftA, m.ftH);
  }
  final out = t.values.toList()
    ..sort((a, b) {
      final c = b.pts.compareTo(a.pts);
      if (c != 0) return c;
      final d = b.gd.compareTo(a.gd);
      return d != 0 ? d : b.gf.compareTo(a.gf);
    });
  return out;
}

double _share(Iterable<TeamGame> g, bool Function(TeamGame) f) =>
    g.isEmpty ? 0 : g.where(f).length / g.length;

/// Everything the match page shows for one team.
class TeamDetail {
  final int team;
  final int? position, teams;
  final Standing? row;
  final List<TeamGame> games; // whole season, oldest first
  final bool home; // plays at home in this match
  TeamDetail(
    this.team,
    this.games,
    this.home,
    this.position,
    this.teams,
    this.row,
  );

  factory TeamDetail.of(int team, List<Played> all, bool home) {
    final t = tableOf(all);
    final i = t.indexWhere((r) => r.team == team);
    return TeamDetail(
      team,
      gamesOf(team, all),
      home,
      i < 0 ? null : i + 1,
      t.length,
      i < 0 ? null : t[i],
    );
  }

  int get n => games.length;
  Iterable<TeamGame> get venue => games.where((g) => g.home == home);
  double get gfPer => n == 0 ? 0 : games.fold(0, (s, g) => s + g.gf) / n;
  double get gaPer => n == 0 ? 0 : games.fold(0, (s, g) => s + g.ga) / n;
  double get gfVenue {
    final v = venue.toList();
    return v.isEmpty ? 0 : v.fold(0, (s, g) => s + g.gf) / v.length;
  }

  double get gaVenue {
    final v = venue.toList();
    return v.isEmpty ? 0 : v.fold(0, (s, g) => s + g.ga) / v.length;
  }

  double get cleanSheets => _share(games, (g) => g.ga == 0);
  double get noScore => _share(games, (g) => g.gf == 0);
  double get btts => _share(games, (g) => g.gf > 0 && g.ga > 0);
  double get over15 => _share(games, (g) => g.gf + g.ga > 1);
  double get over25 => _share(games, (g) => g.gf + g.ga > 2);
  Iterable<TeamGame> get withHalf => games.where((g) => g.hgf != null);
  double get scoredFirstHalf => _share(withHalf, (g) => g.hgf! > 0);
  double get wonAHalf => _share(
    withHalf,
    (g) => g.hgf! > g.hga! || (g.gf - g.hgf!) > (g.ga - g.hga!),
  );

  /// Share of goals in the first half: (scored, conceded). null = no data.
  (double?, double?) get halfSplit {
    int f1 = 0, f = 0, a1 = 0, a = 0;
    for (final g in withHalf) {
      f1 += g.hgf!;
      f += g.gf;
      a1 += g.hga!;
      a += g.ga;
    }
    return (f == 0 ? null : f1 / f, a == 0 ? null : a1 / a);
  }

  List<TeamGame> get last6 => games.reversed.take(6).toList();
  String get form => last6.reversed.map((g) => g.res).join();
  int get winStreak {
    int s = 0;
    for (final g in games.reversed) {
      if (g.res != 'W') break;
      s++;
    }
    return s;
  }

  int get winless {
    int s = 0;
    for (final g in games.reversed) {
      if (g.res == 'W') break;
      s++;
    }
    return s;
  }
}

/// Why a team needs (or does not need) this game.
class Stake {
  final String label; // like "Needs the points"
  final String why;
  final bool needs; // true = fights for something
  final bool risky; // true = a reason to play below its level
  const Stake(this.label, this.why, {this.needs = true, this.risky = false});
}

Stake stakeOf(
  TeamDetail t, {
  int? nextGameDays,
  String? nextGameName,
  bool cup = false,
}) {
  final pos = t.position, n = t.teams, row = t.row;
  final notes = <String>[];
  if (t.winStreak >= 3) notes.add('${t.winStreak} wins in a row');
  if (t.winless >= 4) notes.add('no win in ${t.winless} games');
  final form = notes.isEmpty ? '' : ' Form: ${notes.join(', ')}.';
  final soon = nextGameDays != null && nextGameDays <= 3;
  final soonText = soon
      ? ' Next game in $nextGameDays day${nextGameDays == 1 ? '' : 's'}${nextGameName == null ? '' : ': $nextGameName'}.'
      : '';
  if (cup) {
    return Stake(
      'Cup game',
      'A knock-out or group game: the result matters, but big teams sometimes rest players.$form',
      risky: false,
    );
  }
  if (pos == null || n == null || row == null || n < 6) {
    return Stake(
      'Unknown',
      'Not enough table data yet.$form$soonText',
      needs: true,
      risky: soon,
    );
  }
  // We need the whole table for the gaps; rebuilt by the caller is costly,
  // so the gaps come from the team's own numbers and the table size.
  final total = (n - 1) * 2;
  final left = max(0, total - row.played);
  final late = left <= 8;
  String where() => 'Position $pos of $n, ${row.pts} points, $left games left.';
  if (pos <= 2) {
    return Stake(
      'Needs the points',
      'Title race. ${where()}$form$soonText',
      risky: soon,
    );
  }
  if (pos <= 6) {
    return Stake(
      'Needs the points',
      'Fighting for Europe. ${where()}$form$soonText',
      risky: soon,
    );
  }
  if (pos >= n - 3) {
    return Stake(
      'Needs the points',
      'Fighting against going down. ${where()}$form$soonText',
      risky: soon,
    );
  }
  if (late) {
    return Stake(
      'Does not need this game',
      'Safe in the middle of the table, with little left to play for. ${where()}$form$soonText',
      needs: false,
      risky: true,
    );
  }
  return Stake(
    'Middle of the table',
    '${where()}$form$soonText',
    needs: true,
    risky: soon,
  );
}

/// Danger for a match: a favourite with a reason to play below its level.
class Danger {
  final int level; // 0 low, 1 medium, 2 high
  final String text;
  final List<(String, String)> signals; // text, source
  const Danger(this.level, this.text, {this.signals = const []});
  bool get high => level >= 2;
  String get label => ['low', 'MEDIUM', 'HIGH'][level];
}

Danger dangerOf(
  String home,
  String away,
  Stake sh,
  Stake sa,
  double pHome,
  double pAway,
) {
  final favHome = pHome >= pAway;
  final fav = favHome ? sh : sa, dog = favHome ? sa : sh;
  final favName = favHome ? home : away;
  final strong = max(pHome, pAway) >= 0.6;
  if (fav.risky && strong) {
    return Danger(
      2,
      '$favName is the favourite, but ${fav.needs ? 'it has a big game very soon' : 'it does not need this game'}. '
      'Favourites lose or draw more often in games like this, even at small odds.',
    );
  }
  if (fav.risky || (dog.needs && !fav.needs)) {
    return Danger(
      1,
      'One team has more reason to fight than the other. Be careful with small odds.',
    );
  }
  return const Danger(
    0,
    'Both teams have a normal reason to play. A normal game is expected.',
  );
}

// ---------- Old seasons (football-data.co.uk) ----------

const oldLeagueFiles = {
  'PL': 'E0',
  'PD': 'SP1',
  'SA': 'I1',
  'BL1': 'D1',
  'FL1': 'F1',
  'DED': 'N1',
  'PPL': 'P1',
};

/// Season codes, newest first: "2627", "2526", …
List<String> seasonCodes(DateTime now, int count) {
  final start = now.month >= 7 ? now.year : now.year - 1;
  return [
    for (int i = 0; i < count; i++)
      '${(start - i) % 100}'.padLeft(2, '0') +
          '${(start - i + 1) % 100}'.padLeft(2, '0'),
  ];
}

class Band {
  final String label;
  final double lo, hi;
  int n = 0, won = 0;
  double said = 0; // sum of 1 / odds
  Band(this.label, this.lo, this.hi);
  double get winRate => n == 0 ? 0 : won / n;
  double get saidRate => n == 0 ? 0 : said / n;
  Map<String, dynamic> toJson() => {'l': label, 'n': n, 'w': won, 's': said};
  void addJson(Map<String, dynamic> j) {
    n += (j['n'] as num).toInt();
    won += (j['w'] as num).toInt();
    said += (j['s'] as num).toDouble();
  }
}

List<Band> newBands() => [
  Band('1.01–1.20', 1.0, 1.20),
  Band('1.21–1.40', 1.20, 1.40),
  Band('1.41–1.60', 1.40, 1.60),
  Band('1.61–1.80', 1.60, 1.80),
  Band('1.81–2.20', 1.80, 2.20),
  Band('2.21–3.00', 2.20, 3.00),
];

Band? bandOf(List<Band> bands, double odds) {
  for (final b in bands) {
    if (odds > b.lo && odds <= b.hi) return b;
  }
  return null;
}

/// Favourites (odds 1.40 or less) by situation.
const situations = [
  'Needed the game, normal week',
  'On a win streak of 5 or more',
  'Busy week (3 days or less since the last game)',
  'Top of the table, title nearly won',
  'Did not need the game (late season, safe)',
];

// ---------- Flexible risk factors for favourites ----------

/// Every reason the lab checks for a favourite at small odds. The lab
/// measures each one in old seasons and our own bets, and keeps only
/// those the data supports.
const riskFactors = {
  'streak': 'On a win streak of 5 or more',
  'lostLast': 'Lost its last game',
  'busy': 'Busy week (3 days or less of rest)',
  'title': 'Title nearly won',
  'safe': 'Nothing to play for (late season)',
  'away': 'Plays away',
  'late': 'Last 8 games of the season',
  'early': 'First 5 games of the season',
  'drift': 'Its odds went up before kick-off',
  'dogForm': 'The other team is unbeaten in 3',
  'dogNeeds': 'The other team fights against relegation',
  'goals': 'A high-scoring game expected',
  'conceded': 'Conceded 2+ in its last game',
};

/// Which factors are true for a favourite.
Set<String> favFactors({
  required List<String> favRes, // oldest first: W/D/L
  required List<String> dogRes,
  int? restDays,
  bool titleNearlyWon = false,
  bool safe = false,
  bool away = false,
  int? played,
  int? total,
  double? openOdds,
  double? closeOdds,
  bool dogNeeds = false,
  double? over25Odds,
  int? lastConceded,
}) {
  final f = <String>{};
  if (favRes.length >= 5 &&
      favRes.skip(favRes.length - 5).every((x) => x == 'W')) {
    f.add('streak');
  }
  if (favRes.isNotEmpty && favRes.last == 'L') f.add('lostLast');
  if (restDays != null && restDays <= 3) f.add('busy');
  if (titleNearlyWon) f.add('title');
  if (safe) f.add('safe');
  if (away) f.add('away');
  if (played != null && total != null && total - played <= 8) f.add('late');
  if (played != null && played < 5) f.add('early');
  if (openOdds != null && closeOdds != null && closeOdds > openOdds + 0.04) {
    f.add('drift');
  }
  if (dogRes.length >= 3 &&
      dogRes.skip(dogRes.length - 3).every((x) => x != 'L')) {
    f.add('dogForm');
  }
  if (dogNeeds) f.add('dogNeeds');
  if (over25Odds != null && over25Odds < 1.6) f.add('goals');
  if (lastConceded != null && lastConceded >= 2) f.add('conceded');
  return f;
}

/// How much a factor lowers a favourite's chance: the odds said minus
/// what really happened. Null when there are fewer than 40 games.
double? factorGap(Band? b) =>
    b == null || b.n < 40 ? null : b.saidRate - b.winRate;

class OldStudy {
  final List<Band> bands = newBands();
  final Map<String, Band> sit = {for (final s in situations) s: Band(s, 0, 0)};
  // Flexible factors: favourites at 1.50 or less, by factor (a game can
  // have several). 'all' = every such favourite.
  final Map<String, Band> fx = {
    for (final k in [...riskFactors.keys, 'all']) k: Band(k, 0, 0),
  };
  int matches = 0, files = 0;
  DateTime? at;

  Map<String, dynamic> toJson() => {
    'b': bands.map((b) => b.toJson()).toList(),
    's': sit.map((k, v) => MapEntry(k, v.toJson())),
    'x': fx.map((k, v) => MapEntry(k, v.toJson())),
    'm': matches,
    'f': files,
    'at': at?.toIso8601String(),
  };

  static OldStudy fromJson(Map<String, dynamic> j) {
    final o = OldStudy();
    final b = j['b'] as List? ?? [];
    for (int i = 0; i < b.length && i < o.bands.length; i++) {
      o.bands[i].addJson(b[i]);
    }
    (j['s'] as Map? ?? {}).forEach((k, v) => o.sit[k]?.addJson(v));
    (j['x'] as Map? ?? {}).forEach((k, v) => o.fx[k]?.addJson(v));
    o.matches = j['m'] ?? 0;
    o.files = j['f'] ?? 0;
    o.at = j['at'] == null ? null : DateTime.tryParse(j['at']);
    return o;
  }

  /// Studies one league-season file. Rows are in date order.
  void addCsv(String text) {
    final lines = text
        .replaceAll('\r', '')
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) return;
    final head = lines.first.replaceAll('﻿', '').split(',');
    int col(List<String> names) {
      for (final n in names) {
        final i = head.indexOf(n);
        if (i >= 0) return i;
      }
      return -1;
    }

    final cDate = col(['Date']),
        cH = col(['HomeTeam']),
        cA = col(['AwayTeam']),
        cFH = col(['FTHG']),
        cFA = col(['FTAG']);
    // Odds columns, best first: 1xBet, then the average, then Bet365.
    List<int> cols(List<String> names) =>
        [for (final n in names) head.indexOf(n)]..removeWhere((i) => i < 0);
    final oH = cols(['1XBH', 'AvgH', 'B365H']),
        oD = cols(['1XBD', 'AvgD', 'B365D']),
        oA = cols(['1XBA', 'AvgA', 'B365A']),
        oO = cols(['Avg>2.5', 'B365>2.5']),
        cH2 = cols(['AvgCH', 'B365CH', 'PSCH']),
        cA2 = cols(['AvgCA', 'B365CA', 'PSCA']),
        oU = cols(['Avg<2.5', 'B365<2.5']);
    if ([cDate, cH, cA, cFH, cFA].contains(-1) || oH.isEmpty || oA.isEmpty) {
      return;
    }
    final rows = lines.skip(1).map((l) => l.split(',')).toList();
    final teams = <String>{
      for (final r in rows)
        if (r.length > cA) ...[r[cH], r[cA]],
    };
    final nTeams = teams.length;
    if (nTeams < 6) return;
    final total = (nTeams - 1) * 2;
    final pts = <String, int>{}, played = <String, int>{};
    final res = <String, List<String>>{};
    final last = <String, DateTime>{};
    final lastGa = <String, int>{};
    files++;

    DateTime? date(String s) {
      final p = s.split('/');
      if (p.length != 3) return null;
      var y = int.tryParse(p[2]) ?? 0;
      if (y < 100) y += 2000;
      return DateTime.utc(y, int.tryParse(p[1]) ?? 1, int.tryParse(p[0]) ?? 1);
    }

    double? num(List<String> r, List<int> cs) {
      for (final c in cs) {
        if (c >= r.length) continue;
        final v = double.tryParse(r[c]);
        if (v != null && v > 1) return v;
      }
      return null;
    }

    for (final r in rows) {
      if (r.length <= max(cFA, max(cH, cA))) continue;
      final h = r[cH], a = r[cA];
      final fh = int.tryParse(r[cFH]), fa = int.tryParse(r[cFA]);
      final d = date(r[cDate]);
      if (fh == null || fa == null || d == null) continue;
      matches++;
      final oh = num(r, oH), od = num(r, oD), oa = num(r, oA);
      final oo = num(r, oO), ou = num(r, oU);
      void band(double? o, bool won) {
        if (o == null || o <= 1) return;
        final b = bandOf(bands, o);
        if (b == null) return;
        b.n++;
        b.said += 1 / o;
        if (won) b.won++;
      }

      band(oh, fh > fa);
      band(od, fh == fa);
      band(oa, fa > fh);
      band(oo, fh + fa > 2);
      band(ou, fh + fa < 3);

      // Favourite at 1.40 or less: in which situation was it?
      if (oh != null && oa != null && min(oh, oa) <= 1.40) {
        final favHome = oh <= oa;
        final fav = favHome ? h : a;
        final o = favHome ? oh : oa;
        final won = favHome ? fh > fa : fa > fh;
        final sorted = pts.values.toList()..sort((x, y) => y.compareTo(x));
        int ptsAt(int i) => i < sorted.length ? sorted[i] : 0;
        final p = pts[fav] ?? 0;
        final left = total - (played[fav] ?? 0);
        final pos = sorted.indexOf(p) + 1;
        final rs = res[fav] ?? const [];
        String s;
        if (pos == 1 && p - ptsAt(1) > 3 * max(1, left - 2)) {
          s = situations[3];
        } else if (left <= 8 &&
            ptsAt(3) - p > 3 * left &&
            p - ptsAt(nTeams - 3) > 3 * left) {
          s = situations[4];
        } else if (last[fav] != null && d.difference(last[fav]!).inDays <= 3) {
          s = situations[2];
        } else if (rs.length >= 5 &&
            rs.skip(rs.length - 5).every((x) => x == 'W')) {
          s = situations[1];
        } else {
          s = situations[0];
        }
        final b = sit[s]!;
        b.n++;
        b.said += 1 / o;
        if (won) b.won++;
      }

      // Flexible factors: favourite at 1.50 or less.
      if (oh != null && oa != null && min(oh, oa) <= 1.50) {
        final favHome = oh <= oa;
        final fav = favHome ? h : a, dog = favHome ? a : h;
        final o = favHome ? oh : oa;
        final oc = num(r, favHome ? cH2 : cA2);
        final won = favHome ? fh > fa : fa > fh;
        final sorted = pts.values.toList()..sort((x, y) => y.compareTo(x));
        int ptsAt(int i) => i < sorted.length ? sorted[i] : 0;
        final p = pts[fav] ?? 0, pd = pts[dog] ?? 0;
        final left = total - (played[fav] ?? 0);
        final pos = sorted.indexOf(p) + 1;
        final dogPos = sorted.indexOf(pd) + 1;
        final fs = favFactors(
          favRes: res[fav] ?? const [],
          dogRes: res[dog] ?? const [],
          restDays: last[fav] == null ? null : d.difference(last[fav]!).inDays,
          titleNearlyWon: pos == 1 && p - ptsAt(1) > 3 * max(1, left - 2),
          safe:
              left <= 8 &&
              ptsAt(3) - p > 3 * left &&
              p - ptsAt(nTeams - 3) > 3 * left,
          away: !favHome,
          played: played[fav] ?? 0,
          total: total,
          openOdds: o,
          closeOdds: oc,
          dogNeeds: (played[dog] ?? 0) >= 10 && dogPos >= nTeams - 3,
          over25Odds: oo,
          lastConceded: lastGa[fav],
        );
        for (final k in [...fs, 'all']) {
          final b = fx[k]!;
          b.n++;
          b.said += 1 / (oc ?? o);
          if (won) b.won++;
        }
      }

      void upd(String t, int f, int g) {
        lastGa[t] = g;
        pts[t] = (pts[t] ?? 0) + (f > g ? 3 : (f == g ? 1 : 0));
        played[t] = (played[t] ?? 0) + 1;
        (res[t] ??= []).add(f > g ? 'W' : (f == g ? 'D' : 'L'));
        last[t] = d;
      }

      upd(h, fh, fa);
      upd(a, fa, fh);
    }
  }
}

// ---------- Combo math ----------

class Leg {
  final String match, bet;
  final double p; // our chance
  final double? odds;
  const Leg(this.match, this.bet, this.p, this.odds);
  double get price => odds ?? 1 / p;
}

class ComboMath {
  final List<Leg> legs;
  const ComboMath(this.legs);
  double get chance => legs.fold(1.0, (s, l) => s * l.p);
  double get odds => legs.fold(1.0, (s, l) => s * l.price);
  double get fairOdds => 1 / max(chance, 0.0001);

  /// Chance the bookmaker gives (1 / odds, with its cut inside).
  double get bookChance => 1 / odds;

  /// Expected gain per 1 unit: +0.05 = +5%.
  double get value => chance * odds - 1;

  /// Step by step: "87% × 67% = 58%", then "58% × 88% = 51%".
  List<String> get steps {
    final out = <String>[];
    var c = 1.0;
    for (int i = 0; i < legs.length; i++) {
      final n = c * legs[i].p;
      if (i > 0) {
        out.add('${_p(c)} × ${_p(legs[i].p)} = ${_p(n)}');
      }
      c = n;
    }
    return out;
  }

  /// Safe stake: a quarter of the Kelly stake, as a share of your money.
  double get stake {
    final o = odds;
    if (o <= 1) return 0;
    final k = (chance * o - 1) / (o - 1);
    return max(0, k / 4);
  }
}

String _p(double x) => '${(x * 100).round()}%';
