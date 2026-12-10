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
  final String short; // text on the button, like "Yes"
  final double p; // the model's chance
  final String? labelText;

  /// false = the app never chooses it by itself (the free data cannot check
  /// the result, or the line can end with the stake back).
  final bool auto;
  const Market(
    this.id,
    this.section,
    this.short,
    this.p, {
    String? label,
    this.auto = true,
  }) : labelText = label;
  String get label => labelText ?? '$section: $short';
  double get fairOdds => 1 / p.clamp(0.005, 1);
}

/// Sections in the order of the betting app.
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
  double get btts => byIdMap['BTTS_Y']!.p;
}

/// First half has about 45% of goals.
const firstHalfShare = 0.45;
const totalLines = [
  0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.5, 7.5, 8.5, //
];
const homeLines = [0.5, 1.5, 2.0, 2.5, 3.5, 4.5];
const awayLines = [0.5, 1.0, 1.5, 2.0, 2.5];
const handicaps = [-2, -1, 1, 2];

/// Share of goals scored by players who came on.
const subShare = 0.22;

String sgn(int h) => h > 0 ? '+$h' : '−${h.abs()}';

/// 2.0 -> "2", 2.5 -> "2.5".
String lineText(double l) =>
    l == l.roundToDouble() ? l.toInt().toString() : l.toString();

/// The short name of a team: "Real Betis" -> "Betis".
String shortName(String n) {
  final w = n.split(' ').where((x) => x.length > 2).toList();
  if (n.length <= 12 || w.isEmpty) return n;
  return w.last;
}

/// Chance that the first team wins a half (both teams' goals in that half).
double _winHalf(double a, double b) {
  double s = 0;
  for (int i = 1; i <= 8; i++) {
    for (int j = 0; j < i; j++) {
      s += poisson(a, i) * poisson(b, j);
    }
  }
  return s;
}

Prediction predict(String home, String away, double lh, double la) {
  final g = scoreGrid(lh, la);
  double w = 0, d = 0, x = 0, btts = 0, both2 = 0, best = 0;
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
      if (i > 1 && j > 1) both2 += p;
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
  double dsum(bool Function(int) f) =>
      diff.entries.where((e) => f(e.key)).fold(0.0, (s, e) => s + e.value);
  final t = lh + la;
  final eachHalf =
      (1 - poisson(t * firstHalfShare, 0)) *
      (1 - poisson(t * (1 - firstHalfShare), 0));
  const f1 = firstHalfShare, f2 = 1 - firstHalfShare;
  final h1Half =
      1 - (1 - _winHalf(lh * f1, la * f1)) * (1 - _winHalf(lh * f2, la * f2));
  final h2Half =
      1 - (1 - _winHalf(la * f1, lh * f1)) * (1 - _winHalf(la * f2, lh * f2));
  final H = shortName(home), A = shortName(away);
  final hn = home.isEmpty ? 'Team 1' : home,
      an = away.isEmpty ? 'Team 2' : away;

  // Over / under. A whole line (like 2) gives the stake back on exactly 2
  // goals, so its chance is counted without that score.
  List<List<Market>> ou(
    String pre,
    String name,
    List<double> dist,
    List<double> lines,
  ) => [
    for (final l in lines)
      () {
        double over = 0, push = 0;
        for (int k = 0; k < dist.length; k++) {
          if (k > l) over += dist[k];
          if (k == l) push += dist[k];
        }
        final rest = 1 - push;
        final lt = lineText(l);
        final whole = push > 0;
        return [
          Market(
            '${pre}O$lt',
            name,
            '($lt) Over',
            over / rest,
            label: '$name: Over $lt',
            auto: !whole,
          ),
          Market(
            '${pre}U$lt',
            name,
            '($lt) Under',
            (rest - over) / rest,
            label: '$name: Under $lt',
            auto: !whole,
          ),
        ];
      }(),
  ];

  double atLeast(int n) {
    double s = 0;
    for (int k = n; k < tot.length; k++) {
      s += tot[k];
    }
    return s;
  }

  List<Market> yn(
    String id,
    String sec,
    String name,
    double p, {
    bool auto = true,
  }) => [
    Market('${id}_Y', sec, 'Yes', p, label: '$name: Yes', auto: auto),
    Market('${id}_N', sec, 'No', 1 - p, label: '$name: No', auto: auto),
  ];

  final sections = [
    Section('1X2', [
      [
        Market('1', '1X2', 'W1', w, label: 'Win: $H'),
        Market('X', '1X2', 'X', d, label: 'Win: Draw'),
        Market('2', '1X2', 'W2', x, label: 'Win: $A'),
      ],
    ]),
    Section('Double chance', [
      [
        Market(
          '1X',
          'Double chance',
          '1X',
          w + d,
          label: 'Double chance: $H or draw',
        ),
        Market(
          '12',
          'Double chance',
          '12',
          w + x,
          label: 'Double chance: $H or $A',
        ),
        Market(
          'X2',
          'Double chance',
          '2X',
          x + d,
          label: 'Double chance: $A or draw',
        ),
      ],
    ]),
    Section('Both teams to score', [
      yn('BTTS', 'Both teams to score', 'Both teams to score', btts),
      [
        Market(
          'B2_Y',
          'Both teams to score',
          'Each team to score (2) or more - Yes',
          both2,
          label: 'Each team to score 2 or more: Yes',
        ),
        Market(
          'B2_N',
          'Both teams to score',
          'Each team to score (2) or more - No',
          1 - both2,
          label: 'Each team to score 2 or more: No',
        ),
      ],
    ]),
    Section('Total', ou('', 'Total', tot, totalLines)),
    Section('Total 1', ou('H', 'Total $H', hGoals, homeLines)),
    Section('Total 2', ou('A', 'Total $A', aGoals, awayLines)),
    Section('Next goal', [
      for (int n = 1; n <= 5; n++)
        [
          Market(
            'NG:$n:1',
            'Next goal',
            'Team 1 to score goal ($n)',
            atLeast(n) * lh / t,
            label: 'Goal $n: $H',
            auto: false,
          ),
          Market(
            'NG:$n:2',
            'Next goal',
            'Team 2 to score goal ($n)',
            atLeast(n) * la / t,
            label: 'Goal $n: $A',
            auto: false,
          ),
          Market(
            'NG:$n:0',
            'Next goal',
            'No goal ($n)',
            1 - atLeast(n),
            label: 'Goal $n: No goal',
            auto: false,
          ),
        ],
    ]),
    Section('Goal in each half', [
      yn('GBH', 'Goal in each half', 'Goal in each half', eachHalf),
    ]),
    Section('Team 1 to win at least one half', [
      yn(
        'W1H',
        'Team 1 to win at least one half',
        '$H to win at least one half',
        h1Half,
      ),
    ]),
    Section('Team 2 to win at least one half', [
      yn(
        'W2H',
        'Team 2 to win at least one half',
        '$A to win at least one half',
        h2Half,
      ),
    ]),
    Section('Substitute to score', [
      yn(
        'SUB',
        'Substitute to score',
        'Substitute to score',
        1 - exp(-t * subShare),
        auto: false,
      ),
    ]),
    Section('European handicap', [
      for (final h in handicaps)
        [
          // The handicap is given to the home team: (−1) = home must win by 2+.
          Market(
            'E:$h:1',
            'European handicap',
            'W1 (${sgn(h)})',
            dsum((k) => k + h > 0),
            label: 'Handicap: $H (${sgn(h)})',
          ),
          Market(
            'E:$h:X',
            'European handicap',
            'X (${sgn(h)})',
            dsum((k) => k + h == 0),
            label: 'Handicap: draw (${sgn(h)})',
          ),
          Market(
            'E:$h:2',
            'European handicap',
            'W2 (${sgn(-h)})',
            dsum((k) => k + h < 0),
            label: 'Handicap: $A (${sgn(-h)})',
          ),
        ],
    ]),
  ];
  // Keep the full names for the team sections.
  assert(hn.isNotEmpty && an.isNotEmpty);
  return Prediction(lh, la, w, d, x, bh, ba, sections);
}

/// The result of a bet after the match.
enum Outcome { won, lost, back, unknown }

/// What happened to a bet. [hh]/[ha] are the half-time goals (may be missing).
Outcome outcome(String id, int h, int a, int? hh, int? ha) {
  final total = h + a;
  Outcome b(bool x) => x ? Outcome.won : Outcome.lost;
  final halves = hh != null && ha != null;
  switch (id) {
    case '1':
      return b(h > a);
    case 'X':
      return b(h == a);
    case '2':
      return b(a > h);
    case '1X':
      return b(h >= a);
    case 'X2':
      return b(a >= h);
    case '12':
      return b(h != a);
    case 'BTTS_Y':
      return b(h > 0 && a > 0);
    case 'BTTS_N':
      return b(!(h > 0 && a > 0));
    case 'B2_Y':
      return b(h > 1 && a > 1);
    case 'B2_N':
      return b(!(h > 1 && a > 1));
    case 'GBH_Y':
    case 'GBH_N':
      if (!halves) return Outcome.unknown;
      final first = hh + ha, second = total - first;
      final yes = first > 0 && second > 0;
      return b(id == 'GBH_Y' ? yes : !yes);
    case 'W1H_Y':
    case 'W1H_N':
    case 'W2H_Y':
    case 'W2H_N':
      if (!halves) return Outcome.unknown;
      final d1 = hh - ha, d2 = (h - hh) - (a - ha);
      final yes = id.startsWith('W1') ? (d1 > 0 || d2 > 0) : (d1 < 0 || d2 < 0);
      return b(id.endsWith('_Y') ? yes : !yes);
    case 'SUB_Y':
    case 'SUB_N':
      // The free data has no goal scorers.
      return total == 0 ? b(id == 'SUB_N') : Outcome.unknown;
  }
  if (id.startsWith('NG:')) {
    final p = id.split(':');
    final n = int.parse(p[1]);
    if (total < n) return b(p[2] == '0');
    if (p[2] == '0') return Outcome.lost;
    // The free data has no goal order: we only know it when one team scored all.
    if (a == 0) return b(p[2] == '1');
    if (h == 0) return b(p[2] == '2');
    return Outcome.unknown;
  }
  if (id.startsWith('E:')) {
    final p = id.split(':');
    final d = h - a + int.parse(p[1]);
    return b(p[2] == '1' ? d > 0 : (p[2] == 'X' ? d == 0 : d < 0));
  }
  if (id.startsWith('EH:')) {
    // Old format from version 1.
    final p = id.split(':');
    final hcap = int.parse(p[2]);
    final d = (p[1] == 'H' ? h - a : a - h) - hcap;
    return b(p[3] == 'F' ? d > 0 : (p[3] == 'D' ? d == 0 : d < 0));
  }
  final m = RegExp(r'^([HA]?)([OU])([\d.]+)$').firstMatch(id);
  if (m != null) {
    final g = m.group(1) == 'H' ? h : (m.group(1) == 'A' ? a : total);
    final line = double.parse(m.group(3)!);
    if (g == line) return Outcome.back;
    return b(m.group(2) == 'O' ? g > line : g < line);
  }
  return Outcome.unknown;
}

/// Did the bet win? null = no answer (stake back, or the data cannot tell).
bool? settle(String id, int h, int a, int? hh, int? ha) {
  final o = outcome(id, h, a, hh, ha);
  return o == Outcome.won ? true : (o == Outcome.lost ? false : null);
}

/// Bet type, used for "who is better at what".
String groupOf(String id) {
  if (['1', 'X', '2'].contains(id)) return 'Win';
  if (['1X', 'X2', '12'].contains(id)) return 'Double chance';
  if (id.startsWith('E:') || id.startsWith('EH:')) return 'Handicap';
  if (id.startsWith('BTTS') || id.startsWith('B2')) {
    return 'Both teams to score';
  }
  if (id.startsWith('GBH')) return 'Goal in each half';
  if (id.startsWith('W1H') || id.startsWith('W2H')) return 'Win a half';
  if (id.startsWith('NG:')) return 'Next goal';
  if (id.startsWith('SUB')) return 'Substitute to score';
  if (id.startsWith('H') || id.startsWith('A')) return 'Team totals';
  return 'Total goals';
}

String confidence(double p) =>
    p >= 0.7 ? 'High' : (p >= 0.55 ? 'Medium' : 'Low');
String pct(double p) => '${(p * 100).round()}%';
