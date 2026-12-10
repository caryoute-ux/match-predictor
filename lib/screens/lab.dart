import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../insight.dart';
import '../main.dart';
import '../markets.dart';
import '../model.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// Lab: numbers and graphs only.
class LabScreen extends StatelessWidget {
  const LabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Lab'),
          actions: [settingsButton(context)],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            _profit(),
            _oddsZones(),
            _types(),
            _honesty(),
            _movement(),
            _smallOdds(),
            _alerts(),
          ],
        ),
      ),
    );
  }

  static Widget _card(String title, List<Widget> children, {String? tag}) =>
      Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (tag != null)
                    Text(
                      tag,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white54,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      );

  static Widget _note(String t) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      t,
      style: const TextStyle(fontSize: 12.5, color: Colors.white54),
    ),
  );

  static Widget _legend(List<(String, Color)> items) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final (t, c) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 12, height: 4, color: c),
              const SizedBox(width: 5),
              Text(t, style: const TextStyle(fontSize: 12)),
            ],
          ),
      ],
    ),
  );

  // 1. Profit over time.
  Widget _profit() {
    const n = 14;
    final lines = {for (final p in AppState.players) p: app.profitLine(p, n)};
    final any = app.slips.any((c) => c.profit != null);
    final labels = [
      for (int i = -n + 1; i <= 0; i++) app.dayKey(i).substring(8),
    ];
    return _card('📈 Profit over time', tag: 'real money, 14 days', [
      if (!any)
        _note('The graph starts when the first slips are finished.')
      else ...[
        SizedBox(
          height: 170,
          child: CustomPaint(
            size: Size.infinite,
            painter: LineChart(
              [
                for (final p in AppState.players)
                  (lines[p]!, playerColor(p), false),
              ],
              labels,
              unit: '\$',
              zero: true,
            ),
          ),
        ),
        _legend([
          for (final p in AppState.players)
            ('${players[p]} ${money(lines[p]!.last)}', playerColor(p)),
        ]),
      ],
    ]);
  }

  // 2. Which odds win.
  Widget _oddsZones() {
    final os = app.oldStudy;
    final bands = os?.bands ?? newBands();
    final dots = <String, List<double?>>{};
    for (final p in AppState.players) {
      final own = newBands();
      for (final (_, l) in app.settledLegs(p)) {
        final b = bandOf(own, Combo.legOdds(l));
        if (b == null) continue;
        b.n++;
        if (l.won!) b.won++;
      }
      dots[p] = [for (final b in own) b.n >= 3 ? b.winRate : null];
    }
    return _card('🎯 Which odds win?', [
      if (os == null)
        _note('Old seasons are still loading. Open Settings → Odds Lab data.')
      else ...[
        SizedBox(
          height: 180,
          child: CustomPaint(
            size: Size.infinite,
            painter: ZoneChart(
              [for (final b in bands) (b.label, b.saidRate, b.winRate)],
              {for (final p in AppState.players) playerColor(p): dots[p]!},
            ),
          ),
        ),
        _legend([
          ('Bookmaker says', Colors.white24),
          ('Really won (old seasons)', pitch),
          for (final p in AppState.players) ('● ${players[p]}', playerColor(p)),
        ]),
        _note(
          '${os.matches} old games. A dot above the orange bar means that player beats the bookmaker in that zone (3 bets or more).',
        ),
      ],
    ]);
  }

  // 3. Which picks win, for each player.
  Widget _types() {
    final gaps = {for (final p in AppState.players) p: _rates(p)};
    final groups = {for (final g in gaps.values) ...g.keys}.toList()
      ..sort((a, b) => betGroups.indexOf(a).compareTo(betGroups.indexOf(b)));
    return _card('📊 Which picks win, for each player', [
      if (groups.isEmpty)
        _note('Starts with the first finished bets.')
      else
        Table(
          columnWidths: const {0: FlexColumnWidth(1.5)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                const Text(
                  'Pick type',
                  style: TextStyle(fontSize: 12, color: Colors.white54),
                ),
                for (final p in AppState.players)
                  Text(
                    players[p]!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: playerColor(p)),
                  ),
              ],
            ),
            for (final g in groups)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(g, style: const TextStyle(fontSize: 13)),
                  ),
                  for (final p in AppState.players) _rateCell(gaps[p]![g], p),
                ],
              ),
          ],
        ),
    ]);
  }

  static Map<String, (int, int)> _rates(String who) {
    final out = <String, (int, int)>{};
    for (final (_, l) in app.settledLegs(who)) {
      final g = groupOf(l.marketId);
      final x = out[g] ?? (0, 0);
      out[g] = (x.$1 + (l.won! ? 1 : 0), x.$2 + 1);
    }
    return out;
  }

  static Widget _rateCell((int, int)? x, String p) {
    if (x == null) {
      return const Text(
        '–',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white38),
      );
    }
    final r = x.$1 / x.$2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: r,
              minHeight: 6,
              color: playerColor(p),
              backgroundColor: card2,
            ),
          ),
          Text(
            '${pct(r)} (${x.$2})',
            style: TextStyle(
              fontSize: 11,
              color: r >= 0.65
                  ? Colors.greenAccent
                  : (r < 0.5 ? Colors.redAccent : null),
            ),
          ),
        ],
      ),
    );
  }

  // 4. Honesty check: what each agent said against what really won.
  Widget _honesty() {
    const cuts = [0.5, 0.6, 0.7, 0.8, 0.9, 1.01];
    final labels = ['50%', '60%', '70%', '80%', '90%'];
    final series = <(List<double>, Color, bool)>[
      ([0.55, 0.65, 0.75, 0.85, 0.95], Colors.white38, true),
    ];
    var enough = false;
    for (final p in ['ronin', 'atlas']) {
      final won = List.filled(5, 0), n = List.filled(5, 0);
      for (final (_, l) in app.settledLegs(p)) {
        for (int i = 0; i < 5; i++) {
          if (l.prob >= cuts[i] && l.prob < cuts[i + 1]) {
            n[i]++;
            if (l.won!) won[i]++;
          }
        }
      }
      if (n.where((x) => x >= 3).length >= 2) {
        enough = true;
        series.add((
          [
            for (int i = 0; i < 5; i++)
              n[i] >= 3 ? won[i] / n[i] : 0.55 + i * 0.1,
          ],
          playerColor(p),
          false,
        ));
      }
    }
    return _card('🧭 Honesty check', tag: 'said vs won', [
      if (!enough)
        _note('Needs a few finished bets in each chance zone.')
      else ...[
        SizedBox(
          height: 160,
          child: CustomPaint(
            size: Size.infinite,
            painter: LineChart(
              [
                for (final s in series)
                  (s.$1.map((v) => v * 100).toList(), s.$2, s.$3),
              ],
              labels,
              unit: '%',
            ),
          ),
        ),
        _legend([
          ('Perfect', Colors.white38),
          ('Ronin', playerColor('ronin')),
          ('Atlas', playerColor('atlas')),
        ]),
        _note(
          'Bottom: the chance the agent gave. Line: how often those bets really won. Under the grey line = too sure.',
        ),
      ],
    ]);
  }

  // 5. Odds movement today.
  Widget _movement() {
    final moves = <(String, String, double, double)>[];
    for (final r in [...app.matchesOn(0), ...app.matchesOn(1)]) {
      if (r.fx.started) continue;
      final p = app.predictionFor(r);
      for (final e in r.quotes.entries) {
        final q = e.value;
        if (q.open <= 1 || (q.move).abs() < 0.04) continue;
        moves.add((
          '${r.fx.home} – ${r.fx.away}',
          p.byId(e.key)?.label ?? e.key,
          q.open,
          q.price,
        ));
      }
    }
    moves.sort(
      (a, b) =>
          ((b.$4 - b.$3) / b.$3).abs().compareTo(((a.$4 - a.$3) / a.$3).abs()),
    );
    final top = moves.take(6).toList();
    final big = top.isEmpty
        ? 1.0
        : top.map((m) => ((m.$4 - m.$3) / m.$3).abs()).reduce(max);
    return _card('📉 Odds movement', tag: 'first seen → now', [
      if (top.isEmpty)
        _note('No big move yet (4% or more) for today and tomorrow.'),
      for (final (n, l, o, p) in top) ...[
        const SizedBox(height: 6),
        Text(l, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(
          '$n · ${o.toStringAsFixed(2)} → ${p.toStringAsFixed(2)} · ${p < o ? 'money coming in' : 'money going out'}',
          style: const TextStyle(fontSize: 12, color: Colors.white54),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Expanded(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (((p - o) / o).abs() / big).clamp(0.05, 1),
                child: Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: p < o ? Colors.greenAccent : Colors.redAccent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 52,
              child: Text(
                '${p < o ? '▼' : '▲'} ${(((p - o) / o).abs() * 100).round()}%',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  color: p < o ? Colors.greenAccent : Colors.redAccent,
                ),
              ),
            ),
          ],
        ),
      ],
    ]);
  }

  // 6. Why small odds lose (flexible: any reason with 40 games or more).
  Widget _smallOdds() {
    final os = app.oldStudy;
    final rows = [
      for (final e in (os?.fx ?? const <String, Band>{}).entries)
        if (e.key != 'all' && e.value.n >= 40)
          (
            riskFactors[e.key] ?? e.key,
            e.value.winRate,
            e.value.saidRate,
            e.value.n,
          ),
    ]..sort((a, b) => (a.$2 - a.$3).compareTo(b.$2 - b.$3));
    return _card('⚠ Why small odds lose', tag: 'favourites at 1.50 or less', [
      if (rows.isEmpty)
        _note('Needs old seasons: open Settings → Odds Lab data.')
      else
        for (final (l, won, said, n) in rows.take(6)) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: Text(l, style: const TextStyle(fontSize: 13))),
              Text(
                '${signedPct(won - said)} ($n)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: won < said ? Colors.redAccent : Colors.greenAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: won,
                  minHeight: 7,
                  color: won < said ? Colors.redAccent : pitch,
                  backgroundColor: card2,
                ),
              ),
              Positioned.fill(
                child: Align(
                  alignment: Alignment(said * 2 - 1, 0),
                  child: Container(width: 2, height: 11, color: Colors.white),
                ),
              ),
            ],
          ),
        ],
      if (rows.isNotEmpty)
        _note(
          'Bar: how often the favourite really won. White mark: what the bookmaker said.',
        ),
    ]);
  }

  // 7. Alerts.
  Widget _alerts() {
    final out = <(String, String, int)>[];
    final picked = <int, Set<String>>{};
    for (final c in app.slips) {
      if (c.day != app.dayKey(0) && c.day != app.dayKey(1)) continue;
      for (final l in c.legs) {
        picked.putIfAbsent(l.matchId, () => {}).add(c.who);
        final r = app.records[l.matchId];
        final q = r?.quotes[l.marketId];
        if (r != null && !r.fx.started && q != null && q.move > 0.04) {
          out.add((
            '${players[c.who]}: ${l.label}',
            '${l.matchName} · odds rising ${q.open.toStringAsFixed(2)} → ${q.price.toStringAsFixed(2)}',
            1,
          ));
        }
        if (c.kind == 'rocket' && l.odds != null && l.prob * l.odds! < 0.97) {
          out.add((
            '${players[c.who]}\'s Rocket: ${l.label}',
            '${l.matchName} · no edge over the bookmaker',
            1,
          ));
        }
      }
    }
    for (final r in [...app.matchesOn(0), ...app.matchesOn(1)]) {
      if (r.fx.started) continue;
      final d = app.danger(r);
      if (d.level == 0) continue;
      final who = picked[r.fx.id];
      out.add((
        '${r.fx.home} – ${r.fx.away}',
        '${d.text}${who == null ? '' : ' · picked by ${who.map((w) => players[w]).join(', ')}'}',
        d.level,
      ));
    }
    out.sort((a, b) => b.$3.compareTo(a.$3));
    return _card('🚨 Alerts', [
      if (out.isEmpty) _note('No alert for today and tomorrow.'),
      for (final (t, s, lv) in out.take(10))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      s,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                lv >= 2 ? 'High' : 'Medium',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: lv >= 2 ? Colors.redAccent : hot,
                ),
              ),
            ],
          ),
        ),
    ]);
  }
}

/// Lines over days (or zones). Each series: values, colour, dashed.
class LineChart extends CustomPainter {
  final List<(List<double>, Color, bool)> series;
  final List<String> labels;
  final String unit;
  final bool zero;
  LineChart(this.series, this.labels, {this.unit = '', this.zero = false});

  @override
  void paint(Canvas c, Size s) {
    const pl = 34.0, pb = 18.0, pt = 6.0;
    final all = [for (final x in series) ...x.$1];
    if (all.isEmpty) return;
    var lo = all.reduce(min), hi = all.reduce(max);
    if (zero) {
      lo = min(lo, 0);
      hi = max(hi, 0);
    }
    if (hi - lo < 1e-6) {
      hi += 1;
      lo -= 1;
    }
    final pad = (hi - lo) * 0.1;
    lo -= pad;
    hi += pad;
    final w = s.width - pl - 4, h = s.height - pb - pt;
    final n = labels.length;
    double x(int i) => pl + (n == 1 ? w / 2 : i * w / (n - 1));
    double y(double v) => pt + h - (v - lo) / (hi - lo) * h;
    final grid = Paint()..color = line;
    for (int k = 0; k <= 4; k++) {
      final v = lo + (hi - lo) * k / 4;
      c.drawLine(Offset(pl, y(v)), Offset(s.width - 4, y(v)), grid);
      _text(
        c,
        '${v.toStringAsFixed(hi - lo < 5 ? 1 : 0)}$unit',
        Offset(pl - 4, y(v) - 6),
        right: true,
      );
    }
    if (zero) {
      c.drawLine(
        Offset(pl, y(0)),
        Offset(s.width - 4, y(0)),
        Paint()
          ..color = Colors.white38
          ..strokeWidth = 1,
      );
    }
    final step = (n / 7).ceil();
    for (int i = 0; i < n; i += step) {
      _text(c, labels[i], Offset(x(i), s.height - 13), center: true);
    }
    for (final (v, col, dash) in series) {
      final p = Paint()
        ..color = col
        ..strokeWidth = dash ? 1.5 : 2.4
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      final path = Path();
      for (int i = 0; i < v.length && i < n; i++) {
        i == 0 ? path.moveTo(x(i), y(v[i])) : path.lineTo(x(i), y(v[i]));
      }
      c.drawPath(path, p);
      if (v.isNotEmpty && !dash) {
        final i = min(v.length, n) - 1;
        c.drawCircle(Offset(x(i), y(v[i])), 3.5, Paint()..color = col);
      }
    }
  }

  static void _text(
    Canvas c,
    String t,
    Offset at, {
    bool right = false,
    bool center = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: const TextStyle(fontSize: 10, color: Colors.white54),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final double dx = right ? -tp.width : (center ? -tp.width / 2 : 0.0);
    tp.paint(c, at + Offset(dx, 0));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

/// Odds zones: bookmaker's chance (grey) vs really won (orange), with a
/// dot for each player.
class ZoneChart extends CustomPainter {
  final List<(String, double, double)> zones;
  final Map<Color, List<double?>> dots;
  ZoneChart(this.zones, this.dots);

  @override
  void paint(Canvas c, Size s) {
    const pl = 30.0, pb = 18.0, pt = 6.0;
    final w = s.width - pl, h = s.height - pb - pt;
    double y(double v) => pt + h - v * h;
    for (int k = 0; k <= 4; k++) {
      final v = k / 4;
      c.drawLine(
        Offset(pl, y(v)),
        Offset(s.width, y(v)),
        Paint()..color = line,
      );
      LineChart._text(
        c,
        '${(v * 100).round()}%',
        Offset(pl - 4, y(v) - 6),
        right: true,
      );
    }
    final gw = w / zones.length;
    for (int i = 0; i < zones.length; i++) {
      final (l, said, won) = zones[i];
      final x0 = pl + i * gw + 5, bw = (gw - 14) / 2;
      final r = const Radius.circular(3);
      c.drawRRect(
        RRect.fromLTRBR(x0, y(said), x0 + bw, y(0), r),
        Paint()..color = Colors.white24,
      );
      c.drawRRect(
        RRect.fromLTRBR(x0 + bw + 3, y(won), x0 + 2 * bw + 3, y(0), r),
        Paint()..color = pitch,
      );
      var j = 0;
      for (final e in dots.entries) {
        final v = i < e.value.length ? e.value[i] : null;
        if (v != null) {
          final o = Offset(x0 + 4 + j * (2 * bw - 5) / 2, y(v));
          c.drawCircle(o, 4.2, Paint()..color = ink);
          c.drawCircle(o, 3.2, Paint()..color = e.key);
        }
        j++;
      }
      LineChart._text(c, l, Offset(x0 + bw, s.height - 13), center: true);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
