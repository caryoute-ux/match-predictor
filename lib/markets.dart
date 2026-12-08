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

class Market {
  final String id;
  final String label;
  final String group;
  final double p;
  const Market(this.id, this.label, this.group, this.p);
  double get fairOdds => 1 / p;
}

const groups = ['Win', 'Total', 'Team totals', 'Handicap', 'BTTS'];

class Prediction {
  final double lh, la;
  final double home, draw, away;
  final int likelyH, likelyA;
  final List<Market> markets;
  Prediction(
    this.lh,
    this.la,
    this.home,
    this.draw,
    this.away,
    this.likelyH,
    this.likelyA,
    this.markets,
  );
  Market? byId(String id) {
    for (final m in markets) {
      if (m.id == id) return m;
    }
    return null;
  }
}

/// First half has about 45% of goals.
const firstHalfShare = 0.45;

Prediction predict(String home, String away, double lh, double la) {
  double w = 0, d = 0, x = 0, btts = 0, best = 0;
  int bh = 0, ba = 0;
  final diff = <int, double>{};
  for (int i = 0; i <= 10; i++) {
    for (int j = 0; j <= 10; j++) {
      final p = poisson(lh, i) * poisson(la, j);
      if (i > j) {
        w += p;
      } else if (i == j) {
        d += p;
      } else {
        x += p;
      }
      if (i > 0 && j > 0) btts += p;
      diff[i - j] = (diff[i - j] ?? 0) + p;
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
  final both =
      (1 - poisson(t * firstHalfShare, 0)) *
      (1 - poisson(t * (1 - firstHalfShare), 0));
  final m = <Market>[
    Market('1', '$home win', 'Win', w),
    Market('X', 'Draw', 'Win', d),
    Market('2', '$away win', 'Win', x),
    Market('1X', '$home or draw', 'Win', w + d),
    Market('X2', '$away or draw', 'Win', x + d),
    Market('12', '$home or $away', 'Win', w + x),
  ];
  for (final l in [1.5, 2.5, 3.5]) {
    final o = overLine(t, l);
    m.add(Market('O$l', 'Over $l goals', 'Total', o));
    m.add(Market('U$l', 'Under $l goals', 'Total', 1 - o));
  }
  for (final side in ['H', 'A']) {
    final name = side == 'H' ? home : away;
    final l = side == 'H' ? lh : la;
    m.add(
      Market('${side}O0.5', '$name over 0.5', 'Team totals', overLine(l, 0.5)),
    );
    m.add(
      Market('${side}O1.5', '$name over 1.5', 'Team totals', overLine(l, 1.5)),
    );
    m.add(
      Market(
        '${side}U1.5',
        '$name under 1.5',
        'Team totals',
        1 - overLine(l, 1.5),
      ),
    );
  }
  // European handicap: the favourite gets -1 and -2.
  final favHome = lh >= la;
  final fav = favHome ? home : away, und = favHome ? away : home;
  final s = favHome ? 'H' : 'A';
  final sg = favHome ? 1 : -1;
  for (final hcap in [1, 2]) {
    m.add(
      Market(
        'EH:$s:$hcap:F',
        '$fav −$hcap (wins by ${hcap + 1} or more)',
        'Handicap',
        dsum((k) => sg * k > hcap),
      ),
    );
    m.add(
      Market(
        'EH:$s:$hcap:D',
        'Handicap draw (−$hcap): $fav wins by exactly $hcap',
        'Handicap',
        dsum((k) => sg * k == hcap),
      ),
    );
    m.add(
      Market(
        'EH:$s:$hcap:U',
        hcap == 1
            ? '$und +1 (draw or win)'
            : '$und +2 (draw, win, or lose by 1)',
        'Handicap',
        dsum((k) => sg * k < hcap),
      ),
    );
  }
  m.add(Market('BTTS_Y', 'Both teams score: yes', 'BTTS', btts));
  m.add(Market('BTTS_N', 'Both teams score: no', 'BTTS', 1 - btts));
  m.add(Market('GBH_Y', 'Goal in both halves: yes', 'BTTS', both));
  m.add(Market('GBH_N', 'Goal in both halves: no', 'BTTS', 1 - both));
  return Prediction(lh, la, w, d, x, bh, ba, m);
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
  if (id.startsWith('EH:')) {
    final p = id.split(':');
    final hcap = int.parse(p[2]);
    final d = (p[1] == 'H' ? h - a : a - h) - hcap;
    switch (p[3]) {
      case 'F':
        return d > 0;
      case 'D':
        return d == 0;
      default:
        return d < 0;
    }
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

String groupOf(String id) {
  if (['1', 'X', '2', '1X', 'X2', '12'].contains(id)) return 'Win';
  if (id.startsWith('EH:')) return 'Handicap';
  if (id.startsWith('BTTS') || id.startsWith('GBH')) return 'BTTS';
  if (id.startsWith('H') || id.startsWith('A')) return 'Team totals';
  return 'Total';
}

/// The app's own bets: the safest pick in the odds range, plus one with
/// bigger odds (1.50 or more) from another bet type, if it is good enough.
List<Market> appPicks(Prediction p, double lo, double hi) {
  final inRange =
      p.markets
          .where((m) => m.fairOdds >= lo - 0.001 && m.fairOdds <= hi + 0.001)
          .toList()
        ..sort((a, b) => b.p.compareTo(a.p));
  if (inRange.isEmpty) return [];
  final first = inRange.first;
  final out = [first];
  for (final m in inRange) {
    if (m.group != first.group && m.fairOdds >= 1.5 && m.p >= 0.5) {
      out.add(m);
      break;
    }
  }
  return out;
}

/// The safest pick for a combo: fair odds about 1.19 to 1.43.
Market? comboPick(Prediction p) {
  final c = p.markets.where((m) => m.p >= 0.70 && m.p <= 0.84).toList()
    ..sort((a, b) => b.p.compareTo(a.p));
  return c.isEmpty ? null : c.first;
}

String confidence(double p) =>
    p >= 0.7 ? 'High' : (p >= 0.55 ? 'Medium' : 'Low');
String pct(double p) => '${(p * 100).round()}%';
