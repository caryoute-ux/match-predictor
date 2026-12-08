import 'dart:math';

/// Chance of exactly [k] goals when a team is expected to score [l] goals.
double poisson(double l, int k) {
  double f = 1;
  for (int i = 2; i <= k; i++) {
    f *= i;
  }
  return exp(-l) * pow(l, k) / f;
}

/// Chance of more than [line] goals (line like 1.5).
double overLine(double l, double line) {
  double c = 0;
  for (int k = 0; k <= line.floor(); k++) {
    c += poisson(l, k);
  }
  return 1 - c;
}

/// Dixon-Coles correction: real football has a few more 0-0 and 1-1 results
/// and fewer 1-0 / 0-1 than a plain Poisson model.
const dcRho = -0.08;

double _dc(int i, int j, double lh, double la) {
  if (i == 0 && j == 0) return 1 - lh * la * dcRho;
  if (i == 0 && j == 1) return 1 + lh * dcRho;
  if (i == 1 && j == 0) return 1 + la * dcRho;
  if (i == 1 && j == 1) return 1 - dcRho;
  return 1;
}

/// Score table: chance of every score from 0-0 to 10-10.
List<List<double>> scoreGrid(double lh, double la) {
  final g = List.generate(11, (_) => List.filled(11, 0.0));
  double sum = 0;
  for (int i = 0; i <= 10; i++) {
    for (int j = 0; j <= 10; j++) {
      final p = poisson(lh, i) * poisson(la, j) * _dc(i, j, lh, la);
      g[i][j] = p;
      sum += p;
    }
  }
  for (final r in g) {
    for (int j = 0; j < r.length; j++) {
      r[j] /= sum;
    }
  }
  return g;
}

/// One pick, like "Both teams to score: Yes".
class Market {
  final String id;
  final String section; // like "Both teams to score"
  final String short; // like "Yes"
  final double p; // the model's chance
  const Market(this.id, this.section, this.short, this.p);
  String get label => '$section: $short';
  double get fairOdds => 1 / p;
}

/// Sections in the order of a betting app.
class Section {
  final String title;
  final List<List<Market>> rows;
  const Section(this.title, this.rows);
}

class Prediction {
  final double lh, la;
  final double home, draw, away;
  final int likelyH, likelyA;
  final List<Section> sections;
  final Map<String, Market> byIdMap;
  Prediction(
    this.lh,
    this.la,
    this.home,
    this.draw,
    this.away,
    this.likelyH,
    this.likelyA,
    this.sections,
  ) : byIdMap = {
        for (final s in sections)
          for (final r in s.rows)
            for (final m in r) m.id: m,
      };
  Market? byId(String id) => byIdMap[id];
  Iterable<Market> get markets => byIdMap.values;
}

/// First half has about 45% of goals.
const firstHalfShare = 0.45;
const totalLines = [0.5, 1.5, 2.5, 3.5, 4.5];
const teamLines = [0.5, 1.5, 2.5];
const handicaps = [-2, -1, 1, 2];

String sgn(int h) => h > 0 ? '+$h' : '−${h.abs()}';

/// The short name of a team for buttons: "Real Betis" -> "Betis".
String shortName(String n) {
  final w = n.split(' ').where((x) => x.length > 2).toList();
  if (n.length <= 12 || w.isEmpty) return n;
  return w.last;
}

Prediction predict(String home, String away, double lh, double la) {
  final g = scoreGrid(lh, la);
  double w = 0, d = 0, x = 0, btts = 0, best = 0;
  int bh = 0, ba = 0;
  final diff = <int, double>{};
  final hGoals = List.filled(11, 0.0),
      aGoals = List.filled(11, 0.0),
      tot = List.filled(21, 0.0);
  for (int i = 0; i <= 10; i++) {
    for (int j = 0; j <= 10; j++) {
      final p = g[i][j];
      if (i > j) {
        w += p;
      } else if (i == j) {
        d += p;
      } else {
        x += p;
      }
      if (i > 0 && j > 0) btts += p;
      diff[i - j] = (diff[i - j] ?? 0) + p;
      hGoals[i] += p;
      aGoals[j] += p;
      tot[i + j] += p;
      if (p > best) {
        best = p;
        bh = i;
        ba = j;
      }
    }
  }
  double over(List<double> dist, double line) {
    double s = 0;
    for (int k = line.ceil(); k < dist.length; k++) {
      s += dist[k];
    }
    return s;
  }

  double dsum(bool Function(int) f) =>
      diff.entries.where((e) => f(e.key)).fold(0.0, (s, e) => s + e.value);
  final t = lh + la;
  final both =
      (1 - poisson(t * firstHalfShare, 0)) *
      (1 - poisson(t * (1 - firstHalfShare), 0));
  final H = shortName(home), A = shortName(away);

  List<List<Market>> ou(
    String pre,
    String sec,
    List<double> dist,
    List<double> lines,
  ) => [
    for (final l in lines)
      [
        Market('${pre}O$l', sec, 'Over $l', over(dist, l)),
        Market('${pre}U$l', sec, 'Under $l', 1 - over(dist, l)),
      ],
  ];

  final sections = [
    Section('Win', [
      [
        Market('1', 'Win', H, w),
        Market('X', 'Win', 'Draw', d),
        Market('2', 'Win', A, x),
      ],
    ]),
    Section('Double chance', [
      [
        Market('1X', 'Double chance', '$H or draw', w + d),
        Market('X2', 'Double chance', '$A or draw', x + d),
        Market('12', 'Double chance', '$H or $A', w + x),
      ],
    ]),
    Section('Both teams to score', [
      [
        Market('BTTS_Y', 'Both teams to score', 'Yes', btts),
        Market('BTTS_N', 'Both teams to score', 'No', 1 - btts),
      ],
    ]),
    Section('Goal in each half', [
      [
        Market('GBH_Y', 'Goal in each half', 'Yes', both),
        Market('GBH_N', 'Goal in each half', 'No', 1 - both),
      ],
    ]),
    Section('Total goals', ou('', 'Total goals', tot, totalLines)),
    Section('Total $home', ou('H', 'Total $home', hGoals, teamLines)),
    Section('Total $away', ou('A', 'Total $away', aGoals, teamLines)),
    Section('Handicap', [
      for (final h in handicaps)
        [
          // The handicap is given to the home team: (−1) = home must win by 2+.
          Market(
            'E:$h:1',
            'Handicap',
            '$H (${sgn(h)})',
            dsum((k) => k + h > 0),
          ),
          Market(
            'E:$h:X',
            'Handicap',
            'Draw (${sgn(h)})',
            dsum((k) => k + h == 0),
          ),
          Market(
            'E:$h:2',
            'Handicap',
            '$A (${sgn(-h)})',
            dsum((k) => k + h < 0),
          ),
        ],
    ]),
  ];
  return Prediction(lh, la, w, d, x, bh, ba, sections);
}

/// Did the bet win? null = cannot decide (for example, no half-time score).
bool? settle(String id, int h, int a, int? hh, int? ha) {
  final total = h + a;
  switch (id) {
    case '1':
      return h > a;
    case 'X':
      return h == a;
    case '2':
      return a > h;
    case '1X':
      return h >= a;
    case 'X2':
      return a >= h;
    case '12':
      return h != a;
    case 'BTTS_Y':
      return h > 0 && a > 0;
    case 'BTTS_N':
      return !(h > 0 && a > 0);
    case 'GBH_Y':
    case 'GBH_N':
      if (hh == null || ha == null) return null;
      final first = hh + ha, second = total - first;
      final yes = first > 0 && second > 0;
      return id == 'GBH_Y' ? yes : !yes;
  }
  if (id.startsWith('E:')) {
    final p = id.split(':');
    final d = h - a + int.parse(p[1]);
    return p[2] == '1' ? d > 0 : (p[2] == 'X' ? d == 0 : d < 0);
  }
  if (id.startsWith('EH:')) {
    // Old format from version 1.
    final p = id.split(':');
    final hcap = int.parse(p[2]);
    final d = (p[1] == 'H' ? h - a : a - h) - hcap;
    return p[3] == 'F' ? d > 0 : (p[3] == 'D' ? d == 0 : d < 0);
  }
  final team = RegExp(r'^([HA])([OU])([\d.]+)$').firstMatch(id);
  if (team != null) {
    final g = team.group(1) == 'H' ? h : a;
    final line = double.parse(team.group(3)!);
    return team.group(2) == 'O' ? g > line : g < line;
  }
  final tot = RegExp(r'^([OU])([\d.]+)$').firstMatch(id);
  if (tot != null) {
    final line = double.parse(tot.group(2)!);
    return tot.group(1) == 'O' ? total > line : total < line;
  }
  return null;
}

/// Bet type, used for "who is better at what".
String groupOf(String id) {
  if (['1', 'X', '2'].contains(id)) return 'Win';
  if (['1X', 'X2', '12'].contains(id)) return 'Double chance';
  if (id.startsWith('E:') || id.startsWith('EH:')) return 'Handicap';
  if (id.startsWith('BTTS')) return 'Both teams to score';
  if (id.startsWith('GBH')) return 'Goal in each half';
  if (id.startsWith('H') || id.startsWith('A')) return 'Team totals';
  return 'Total goals';
}

String confidence(double p) =>
    p >= 0.7 ? 'High' : (p >= 0.55 ? 'Medium' : 'Low');
String pct(double p) => '${(p * 100).round()}%';
