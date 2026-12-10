import 'dart:math';

import 'markets.dart';
import 'models.dart';

/// The "brain": mixes statistics with bookmaker odds, chooses bets, and
/// learns its weights from finished matches.

// ---------- 1. Expected goals hidden in the bookmaker odds ----------

/// Finds the expected goals (home, away) that best explain the bookmaker's
/// fair chances, with the same Poisson + Dixon-Coles model. Returns null if
/// there are not enough odds.
(double, double, double)? fitMarket(Map<String, double> fair) {
  const core = {'1', 'X', '2', '1X', 'X2', '12', 'BTTS_Y', 'BTTS_N'};
  final half = RegExp(r'^[HA]?[OU]\d+\.5$');
  final ids = fair.keys
      .where((k) => core.contains(k) || half.hasMatch(k))
      .toList();
  if (ids.length < 3) return null;
  double weight(String id) => ['1', 'X', '2'].contains(id)
      ? 2
      : (id == 'O2.5' || id == 'U2.5' ? 1.5 : 1);
  double err(double lh, double la) {
    final m = quickChances(lh, la);
    double e = 0;
    for (final id in ids) {
      final q = m(id);
      if (q == null) continue;
      final d = q - fair[id]!;
      e += weight(id) * d * d;
    }
    return e;
  }

  double bh = 1.4, ba = 1.1, be = double.infinity;
  for (double h = 0.2; h <= 4.01; h += 0.1) {
    for (double a = 0.2; a <= 4.01; a += 0.1) {
      final e = err(h, a);
      if (e < be) {
        be = e;
        bh = h;
        ba = a;
      }
    }
  }
  final ch = bh, ca = ba;
  for (double h = ch - 0.1; h <= ch + 0.101; h += 0.02) {
    for (double a = ca - 0.1; a <= ca + 0.101; a += 0.02) {
      if (h < 0.1 || a < 0.1) continue;
      final e = err(h, a);
      if (e < be) {
        be = e;
        bh = h;
        ba = a;
      }
    }
  }
  return (bh, ba, sqrt(be / ids.length));
}

final _ouRe = RegExp(r'^([HA]?)([OU])([\d.]+)$');

/// Fast chances for one pair of expected goals (no handicap).
double? Function(String) quickChances(double lh, double la) {
  final g = scoreGrid(lh, la);
  double w = 0, d = 0, a = 0, b = 0;
  final tot = List.filled(21, 0.0),
      hg = List.filled(11, 0.0),
      ag = List.filled(11, 0.0);
  for (int i = 0; i < g.length; i++) {
    for (int j = 0; j < g[i].length; j++) {
      final p = g[i][j];
      if (i > j) {
        w += p;
      } else if (i == j) {
        d += p;
      } else {
        a += p;
      }
      if (i > 0 && j > 0) b += p;
      tot[i + j] += p;
      hg[i] += p;
      ag[j] += p;
    }
  }
  double over(List<double> dist, double line) {
    double s = 0;
    for (int k = line.ceil(); k < dist.length; k++) {
      s += dist[k];
    }
    return s;
  }

  return (String id) {
    switch (id) {
      case '1':
        return w;
      case 'X':
        return d;
      case '2':
        return a;
      case '1X':
        return w + d;
      case 'X2':
        return a + d;
      case '12':
        return w + a;
      case 'BTTS_Y':
        return b;
      case 'BTTS_N':
        return 1 - b;
    }
    final m = _ouRe.firstMatch(id);
    if (m == null) return null;
    final dist = m.group(1) == 'H' ? hg : (m.group(1) == 'A' ? ag : tot);
    final o = over(dist, double.parse(m.group(3)!));
    return m.group(2) == 'O' ? o : 1 - o;
  };
}

/// The bookmaker may give the European handicap to the home team or to the
/// away team. Returns 1 or -1, whichever matches the model better.
int handicapSign(
  Map<String, double> fairPlus,
  Map<String, double> fairMinus,
  double lh,
  double la,
) {
  final m = predict('', '', lh, la).byIdMap;
  double err(Map<String, double> f) {
    double e = 0;
    int n = 0;
    f.forEach((id, q) {
      if (!id.startsWith('E:')) return;
      final p = m[id]?.p;
      if (p == null) return;
      e += (p - q) * (p - q);
      n++;
    });
    return n == 0 ? 0 : e / n;
  }

  return err(fairMinus) < err(fairPlus) ? -1 : 1;
}

/// Estimated bookmaker odds for "goal in each half" (no real market exists).
Map<String, double> eachHalfOdds(double? g1, double? g2) {
  if (g1 == null || g2 == null) return {};
  final yes = g1 * g2;
  const margin = 1.06;
  return {'GBH_Y': 1 / (yes * margin), 'GBH_N': 1 / ((1 - yes) * margin)};
}

// ---------- 2. Choosing bets ----------

double? valueOf(double p, double? odds) => odds == null ? null : p * odds - 1;

/// My bets: the safest one, and one with bigger odds if it is worth it.
/// [prices] are bookmaker odds by bet id (may be empty).
List<Market> chooseAppBets(
  Prediction p,
  Map<String, double> prices,
  double lo,
  double hi,
) {
  double oddsOf(Market m) => prices[m.id] ?? m.fairOdds;
  final hasOdds = prices.length >= 3;
  final inRange = p.markets.where((m) {
    if (!m.auto) return false;
    if (hasOdds && prices[m.id] == null) return false;
    final o = oddsOf(m);
    return o >= lo - 0.001 && o <= hi + 0.001;
  }).toList()..sort((a, b) => b.p.compareTo(a.p));
  if (inRange.isEmpty) return [];

  if (!hasOdds) {
    // No bookmaker odds: only the statistics decide.
    final first = inRange.first;
    final out = [first];
    for (final m in inRange) {
      if (groupOf(m.id) != groupOf(first.id) &&
          m.fairOdds >= 1.5 &&
          m.p >= 0.5) {
        out.add(m);
        break;
      }
    }
    return out;
  }

  double v(Market m) => valueOf(m.p, prices[m.id])!;
  // Safest: highest chance where the odds are fair enough.
  final fair = inRange.where((m) => v(m) >= -0.04).toList();
  final first = fair.isNotEmpty
      ? fair.first
      : (inRange.where((m) => m.p >= 0.55).toList()
                  ..sort((a, b) => v(b).compareTo(v(a))))
                .firstOrNull ??
            inRange.first;
  final out = [first];
  // Bigger odds: best value with odds 1.5+ and a real chance.
  final big =
      inRange
          .where(
            (m) =>
                groupOf(m.id) != groupOf(first.id) &&
                prices[m.id]! >= 1.5 &&
                m.p >= 0.45 &&
                v(m) >= -0.03,
          )
          .toList()
        ..sort((a, b) => v(b).compareTo(v(a)));
  if (big.isNotEmpty) out.add(big.first);
  return out;
}

/// Utayac's bets: all the bets it thinks can happen. Up to [max], one per
/// bet type, chance 55% or more, odds in the range, best chance first.
/// Utayac's bets: only what it thinks will win (70% or more), one per bet
/// type. Usually 1 or 2 per match; up to 4 only when the match is very
/// clear (3 bets of 78% or more). None when it is not sure.
List<Market> utayacBets(
  Prediction p,
  Map<String, double> prices,
  double lo,
  double hi, {
  int max = 4,
}) {
  final hasOdds = prices.length >= 3;
  final c = p.markets.where((m) {
    if (!m.auto || m.p < 0.70) return false;
    final o = prices[m.id] ?? m.fairOdds;
    if (o < lo - 0.001 || o > hi + 0.001) return false;
    // With real odds, skip bets that are clearly a bad price.
    if (hasOdds && prices[m.id] != null && m.p * prices[m.id]! - 1 < -0.06) {
      return false;
    }
    return true;
  }).toList()..sort((a, b) => b.p.compareTo(a.p));
  final sure = <Market>[];
  final seen = <String>{};
  for (final m in c) {
    if (seen.add(groupOf(m.id))) sure.add(m);
  }
  final strong = sure.where((m) => m.p >= 0.78).length;
  final n = strong >= 3 ? max : (strong >= 2 ? 2 : 1);
  return sure.take(n).toList();
}

class Decision {
  final Market market;
  final double chance; // app + you
  final double? odds;
  final String why;
  Decision(this.market, this.chance, this.odds, this.why);
}

/// Best decision: mixes the app's chance with your % and looks for the best
/// value. Bets chosen by both of us get a small bonus.
Decision? bestDecision(
  Prediction p,
  List<Bet> appBets,
  List<Bet> yourPicks,
  Map<String, double> prices,
  double wUser,
  double lo,
  double hi,
) {
  final ids = <String>{
    ...appBets.map((b) => b.marketId),
    ...yourPicks.map((b) => b.marketId),
  };
  final mine = {
    for (final b in [...appBets, ...yourPicks])
      if (b.myPct != null) b.marketId: b.myPct!,
  };
  final cands = <Decision>[];
  for (final id in ids) {
    final m = p.byId(id);
    if (m == null) continue;
    final u = mine[id];
    final pc = u == null ? m.p : (1 - wUser) * m.p + wUser * u / 100;
    final odds = prices[id];
    final both =
        appBets.any((b) => b.marketId == id) &&
        yourPicks.any((b) => b.marketId == id);
    final parts = <String>[
      'App chance ${pct(m.p)}${u == null ? '' : ', your chance $u%'}, together ${pct(pc)}.',
      if (odds != null)
        'Odds ${odds.toStringAsFixed(2)}: value ${_signed(valueOf(pc, odds)!)}.'
      else
        'No bookmaker odds; fair odds ${(1 / pc).toStringAsFixed(2)}.',
      if (both) 'We both chose it.',
    ];
    cands.add(Decision(m, pc, odds, parts.join(' ')));
  }
  if (cands.isEmpty) return null;
  double score(Decision d) {
    final o = d.odds ?? 1 / d.market.p;
    var s = d.chance * o - 1;
    final both =
        appBets.any((b) => b.marketId == d.market.id) &&
        yourPicks.any((b) => b.marketId == d.market.id);
    if (both) s += 0.03;
    if (o < lo - 0.001 || o > hi + 0.3) s -= 0.1;
    return s;
  }

  final ok = cands.where((d) => d.chance >= 0.5).toList()
    ..sort((a, b) {
      final c = score(b).compareTo(score(a));
      return c != 0 ? c : b.chance.compareTo(a.chance);
    });
  if (ok.isNotEmpty) return ok.first;
  cands.sort((a, b) => b.chance.compareTo(a.chance));
  return cands.first;
}

String _signed(double v) => '${v >= 0 ? '+' : '−'}${(v.abs() * 100).round()}%';
String signedPct(double v) => _signed(v);

/// The safest bet of a match for a combo, or null.
Market? comboCandidate(Prediction p, Map<String, double> prices) {
  final c = p.markets.where((m) {
    final o = prices[m.id] ?? m.fairOdds;
    return m.auto && m.p >= 0.70 && o >= 1.15 && o <= 1.6;
  }).toList()..sort((a, b) => b.p.compareTo(a.p));
  return c.firstOrNull;
}

// ---------- 3. Learning from finished matches ----------

class CalRow {
  final String range;
  final int n, won;
  final double avg; // average chance we gave
  CalRow(this.range, this.n, this.won, this.avg);
}

class Learned {
  double wMarket = 0.65; // how much we trust the bookmaker odds
  double wUser = 0.25; // how much we trust your %
  int nMatches = 0; // finished matches with both statistics and odds
  int nUserBets = 0; // finished bets with your %
  double? lossStats, lossMarket, lossBlend; // lower = better
  List<CalRow> appCal = [], userCal = [];
  int clvN = 0, clvBeat = 0;
  double clvAvg = 0; // odds taken / closing odds - 1
  int steamN = 0, steamWon = 0; // bets whose odds dropped 8%+
  int driftN = 0, driftWon = 0; // bets whose odds went up 8%+

  bool get marketLearned => nMatches >= 30;
  bool get userLearned => nUserBets >= 20;
}

/// [5 chances] home, draw, away, over 2.5, both score.
List<double> _core(double lh, double la) {
  final g = scoreGrid(lh, la);
  double w = 0, d = 0, a = 0, o = 0, b = 0;
  for (int i = 0; i < g.length; i++) {
    for (int j = 0; j < g[i].length; j++) {
      final p = g[i][j];
      if (i > j) {
        w += p;
      } else if (i == j) {
        d += p;
      } else {
        a += p;
      }
      if (i + j > 2) o += p;
      if (i > 0 && j > 0) b += p;
    }
  }
  return [w, d, a, o, b];
}

double _ll(double p) => -log(p.clamp(0.01, 0.99));

double _matchLoss(MatchRecord r, double lh, double la) {
  final c = _core(lh, la);
  final h = r.fx.ftH!, a = r.fx.ftA!;
  return _ll(h > a ? c[0] : (h == a ? c[1] : c[2])) +
      _ll(h + a > 2 ? c[3] : 1 - c[3]) +
      _ll(h > 0 && a > 0 ? c[4] : 1 - c[4]);
}

Learned learn(Iterable<MatchRecord> all) {
  final l = Learned();
  final done = all.where((r) => r.fx.finished).toList();

  // a) Statistics vs bookmaker: which mix of the two predicts best?
  final both = done
      .where(
        (r) =>
            r.lhStats != null &&
            r.laStats != null &&
            r.lhMarket != null &&
            r.laMarket != null,
      )
      .toList();
  l.nMatches = both.length;
  if (both.isNotEmpty) {
    double loss(double w) =>
        both.fold(
          0.0,
          (s, r) =>
              s +
              _matchLoss(
                r,
                w * r.lhMarket! + (1 - w) * r.lhStats!,
                w * r.laMarket! + (1 - w) * r.laStats!,
              ),
        ) /
        both.length;
    l.lossStats = loss(0);
    l.lossMarket = loss(1);
    if (l.marketLearned) {
      double bw = 0.65, bl = double.infinity;
      for (int k = 0; k <= 20; k++) {
        final w = k / 20;
        final x = loss(w);
        if (x < bl) {
          bl = x;
          bw = w;
        }
      }
      // Move slowly: never trust a small sample fully.
      final trust = min(1.0, both.length / 150);
      l.wMarket = 0.65 + (bw - 0.65) * trust;
    }
    l.lossBlend = loss(l.wMarket);
  }

  // b) Your % vs the app's chance.
  final bets = <Bet>[];
  for (final r in done) {
    bets.addAll(r.app);
    bets.addAll(r.picks);
  }
  final settled = bets.where((b) => b.won != null).toList();
  final withYou = settled.where((b) => b.myPct != null).toList();
  l.nUserBets = withYou.length;
  if (l.userLearned) {
    double bw = 0.25, bl = double.infinity;
    for (int k = 0; k <= 20; k++) {
      final w = k / 20;
      final x = withYou.fold(0.0, (s, b) {
        final p = (1 - w) * b.prob + w * b.myPct! / 100;
        return s + _ll(b.won! ? p : 1 - p);
      });
      if (x < bl) {
        bl = x;
        bw = w;
      }
    }
    final trust = min(1.0, withYou.length / 100);
    l.wUser = 0.25 + (bw - 0.25) * trust;
  }

  // c) Are our chances honest? (calibration)
  List<CalRow> cal(List<(double, bool)> xs) {
    const cuts = [0.0, 0.5, 0.6, 0.7, 0.8, 1.01];
    final rows = <CalRow>[];
    for (int i = 0; i + 1 < cuts.length; i++) {
      final b = xs.where((x) => x.$1 >= cuts[i] && x.$1 < cuts[i + 1]).toList();
      if (b.isEmpty) continue;
      final label = i == 0
          ? 'under 50%'
          : (i == cuts.length - 2
                ? '80%+'
                : '${(cuts[i] * 100).round()}–${(cuts[i + 1] * 100).round()}%');
      rows.add(
        CalRow(
          label,
          b.length,
          b.where((x) => x.$2).length,
          b.fold(0.0, (s, x) => s + x.$1) / b.length,
        ),
      );
    }
    return rows;
  }

  l.appCal = cal([for (final b in settled) (b.prob, b.won!)]);
  l.userCal = cal([for (final b in withYou) (b.myPct! / 100, b.won!)]);

  // d) Odds movement and closing odds.
  for (final r in done) {
    for (final b in r.allBets) {
      if (b.won == null) continue;
      if (b.odds != null &&
          b.closeOdds != null &&
          b.closeOdds! > 1 &&
          !b.estOdds) {
        l.clvN++;
        final x = b.odds! / b.closeOdds! - 1;
        l.clvAvg += x;
        if (x > 0) l.clvBeat++;
      }
      final q = r.quotes[b.marketId];
      final move = q == null
          ? (b.openOdds != null && b.closeOdds != null
                ? b.closeOdds! / b.openOdds! - 1
                : null)
          : q.move;
      if (move == null) continue;
      if (move <= -0.08) {
        l.steamN++;
        if (b.won!) l.steamWon++;
      } else if (move >= 0.08) {
        l.driftN++;
        if (b.won!) l.driftWon++;
      }
    }
  }
  if (l.clvN > 0) l.clvAvg /= l.clvN;
  return l;
}

/// Short text about what was learned, given to the AI in every chat.
String memoryText(
  Learned l,
  Map<String, (int, int)> hits,
  List<String> lessons,
) {
  String r((int, int) x) =>
      x.$2 == 0 ? '-' : '${x.$1}/${x.$2} (${(x.$1 * 100 / x.$2).round()}%)';
  final lines = <String>[
    'Results so far: ${hits.entries.map((e) => '${e.key} ${r(e.value)}').join(', ')}.',
    'Trust in bookmaker odds: ${(l.wMarket * 100).round()}% (statistics ${(100 - l.wMarket * 100).round()}%). '
        '${l.marketLearned ? 'Learned from ${l.nMatches} matches.' : 'Default value; learning starts after 30 matches with odds (now ${l.nMatches}).'}',
    'Trust in the user\'s %: ${(l.wUser * 100).round()}%. '
        '${l.userLearned ? 'Learned from ${l.nUserBets} bets.' : 'Default value; learning starts after 20 bets with a % (now ${l.nUserBets}).'}',
    if (l.appCal.isNotEmpty)
      'App chances vs real results: ${l.appCal.map((c) => '${c.range}: said ${(c.avg * 100).round()}%, won ${c.won}/${c.n}').join('; ')}.',
    if (l.userCal.isNotEmpty)
      'User % vs real results: ${l.userCal.map((c) => '${c.range}: said ${(c.avg * 100).round()}%, won ${c.won}/${c.n}').join('; ')}.',
    if (l.clvN > 0)
      'Our odds beat the closing odds in ${l.clvBeat}/${l.clvN} bets (average ${signedPct(l.clvAvg)}).',
    if (l.steamN > 0)
      'Bets whose odds dropped 8%+ before kick-off won ${l.steamWon}/${l.steamN}.',
    if (l.driftN > 0)
      'Bets whose odds went up 8%+ before kick-off won ${l.driftWon}/${l.driftN}.',
    if (lessons.isNotEmpty)
      'Last lessons:\n${lessons.map((x) => '- $x').join('\n')}',
  ];
  return lines.join('\n');
}
