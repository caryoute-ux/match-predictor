import 'package:material_ui/material_ui.dart';

import '../insight.dart';
import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// Pure math on the odds: the combo challenge, danger warnings and the
/// history of which odds win.
class LabScreen extends StatefulWidget {
  const LabScreen({super.key});
  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  int day = 0;
  bool own = false; // graph: our bets instead of old seasons

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final old = app.oldStudy;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Odds Lab'),
            actions: [
              IconButton(
                onPressed: app.oldLoading
                    ? null
                    : () => app.loadOld(force: true),
                icon: const Icon(Icons.refresh),
                tooltip: 'Study the newest results',
              ),
              settingsButton(context),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Hint(
                app.oldLoading
                    ? 'Studying old seasons… this takes a minute the first time.'
                    : (old == null
                          ? (app.oldInfo ?? 'Old seasons are not studied yet.')
                          : 'Pure math on the odds. Studied ${old.matches} matches${old.at == null ? '' : ', updated ${fmtDate(old.at!.toUtc())} ${fmtTime(old.at!.toUtc())}'}.'),
              ),
              Row(
                children: [
                  for (final d in [0, 1])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(dayName(d)),
                        selected: day == d,
                        onSelected: (_) => setState(() => day = d),
                      ),
                    ),
                ],
              ),
              Heading('Dangerous games'),
              ..._danger(),
              Heading('Combo challenge'),
              const Hint(
                'The chance of each combo, by pure math, step by step. The best chance wins the challenge.',
              ),
              ..._challenge(old),
              Heading('Which odds win most?'),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('Old seasons'),
                    selected: !own,
                    onSelected: (_) => setState(() => own = false),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Our bets'),
                    selected: own,
                    onSelected: (_) => setState(() => own = true),
                  ),
                ],
              ),
              _graph(own ? app.ownBands() : (old?.bands ?? newBands())),
              const Hint(
                'Grey = what the bookmaker\'s odds say. Green = how often these odds really won. Red = they lost more than the odds say.',
              ),
              ..._bestZone(own ? app.ownBands() : (old?.bands ?? newBands())),
              Heading('Risk: why small odds lose'),
              const Hint(
                'Favourites at odds 1.40 or less in old seasons. How often they won, by situation:',
              ),
              ..._situations(old),
              Heading('European cups'),
              const Hint(
                'How Europa League and Conference League games ended, from 2023 to today. These old games have no odds, so they are not in the odds graph.',
              ),
              ..._cups(),
              Heading('The laws we use'),
              for (final (t, d) in const [
                ('Chance from odds', 'chance = 1 ÷ odds. Odds 1.60 → 62.5%.'),
                (
                  'Remove the cut',
                  'Divide each chance by the total of the market. Then they add up to 100%.',
                ),
                (
                  'Value',
                  'value = our chance × odds − 1. Above 0 is a good price.',
                ),
                (
                  'Combos',
                  'Chances multiply: 75% × 75% × 75% = 42%. The bookmaker\'s cut multiplies too.',
                ),
                (
                  'Safe stake',
                  'A quarter of the Kelly stake: (chance × odds − 1) ÷ (odds − 1) ÷ 4. No value = no stake.',
                ),
                (
                  'Big numbers',
                  'With 20 bets, luck decides. A line is only true after 100+ bets.',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Hint(d),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _danger() {
    final ms = app.matchesOn(day).where((r) => !r.fx.finished).toList();
    final list = [
      for (final r in ms)
        if (app.danger(r).level > 0) (r, app.danger(r)),
    ]..sort((a, b) => b.$2.level.compareTo(a.$2.level));
    if (list.isEmpty) {
      return [
        const InfoBox(
          color: pitch,
          child: Text('No dangerous game found on this day.'),
        ),
      ];
    }
    return [
      for (final (r, d) in list)
        InfoBox(
          color: d.high ? Colors.red : hot,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '⚠ ${r.fx.home} – ${r.fx.away} · risk ${d.label}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(d.text),
            ],
          ),
        ),
      const Hint(
        'The lab checks the table, the form and the next games. It cannot know if a game is "sold". It only sees when a team has less reason to fight.',
      ),
    ];
  }

  List<Widget> _challenge(OldStudy? old) {
    final all = {for (final w in players.keys) w: app.comboFor(w, day)};
    final chances = {
      for (final e in all.entries)
        if (e.value != null)
          e.key: ComboMath([
            for (final l in e.value!.legs)
              Leg(l.matchName, l.label, l.prob, l.odds),
          ]).chance,
    };
    final best = chances.isEmpty
        ? null
        : chances.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    return [
      for (final w in players.keys) _comboMath(w, all[w], w == best, old),
    ];
  }

  Widget _comboMath(String who, Combo? c, bool best, OldStudy? old) {
    final col = playerColor(who);
    final (won, done) = app.comboRecord(who);
    final legs = c?.legs ?? const <ComboLeg>[];
    final m = ComboMath([
      for (final l in legs) Leg(l.matchName, l.label, l.prob, l.odds),
    ]);
    final warns = _warnings(legs, old);
    final small = TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor);
    return Card(
      margin: const EdgeInsets.only(top: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: col.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  players[who]!,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: col,
                  ),
                ),
                if (best) ...[
                  const SizedBox(width: 8),
                  Tag(
                    'best chance',
                    bg: pitch.withValues(alpha: 0.15),
                    fg: pitch,
                  ),
                ],
                const Spacer(),
                Text(
                  legs.isEmpty ? '–' : pct(m.chance),
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            PctBar(legs.isEmpty ? 0 : m.chance, color: col, height: 10),
            Hint('Combos won so far: $won of $done'),
            if (legs.isEmpty)
              const Hint('No combo yet for this day. Make it in Bets → Combo.')
            else ...[
              const SizedBox(height: 6),
              // Each bet: our chance, the odds, and what the odds say.
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: FixedColumnWidth(52),
                  2: FixedColumnWidth(48),
                  3: FixedColumnWidth(56),
                  4: FixedColumnWidth(52),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      Text('Bet', style: small),
                      Text('Chance', style: small),
                      Text('Odds', style: small),
                      Text('Odds say', style: small),
                      Text('Value', style: small),
                    ],
                  ),
                  for (final l in legs)
                    TableRow(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '${l.label}\n${l.matchName}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          pct(l.prob),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(oddsText(l.odds, l.prob)),
                        Text(l.odds == null ? '–' : pct(1 / l.odds!)),
                        Text(
                          l.odds == null
                              ? '–'
                              : signedPctText(l.prob * l.odds! - 1),
                          style: TextStyle(
                            color: l.odds == null
                                ? null
                                : (l.prob * l.odds! >= 1 ? pitch : Colors.red),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Step by step',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              if (m.steps.isEmpty)
                Hint('One bet only: ${pct(m.chance)}.')
              else
                for (final s in m.steps)
                  Text(s, style: const TextStyle(fontSize: 15)),
              const Divider(height: 20),
              Wrap(
                spacing: 18,
                runSpacing: 8,
                children: [
                  _fig('Chance to win', pct(m.chance)),
                  _fig('Total odds', m.odds.toStringAsFixed(2)),
                  _fig('Fair odds', m.fairOdds.toStringAsFixed(2)),
                  _fig('Odds say', pct(m.bookChance)),
                  _fig('Value', signedPctText(m.value)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                m.value >= 0
                    ? 'The price is good: the bookmaker pays more than the chance needs.'
                    : 'The bookmaker pays ${m.odds.toStringAsFixed(2)}, but a fair price is ${m.fairOdds.toStringAsFixed(2)}. It keeps the difference.',
              ),
              InfoBox(
                color: m.stake > 0 ? pitch : hot,
                child: Text(
                  m.stake > 0
                      ? 'Safe stake: at most ${(m.stake * 100).toStringAsFixed(1)}% of your betting money on this combo.'
                      : 'Risk management: no value here, so the math says no stake, or only a very small one for fun.',
                ),
              ),
              for (final w in warns)
                InfoBox(color: Colors.red, child: Text('⚠ $w')),
              if (warns.isEmpty)
                const InfoBox(color: pitch, child: Text('✓ No risk warning.')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _fig(String l, String v) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Hint(l),
      Text(
        v,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
    ],
  );

  /// Risk warnings for the bets of a combo.
  List<String> _warnings(List<ComboLeg> legs, OldStudy? old) {
    final out = <String>[];
    final noNeed = old?.sit[situations[4]];
    for (final l in legs) {
      final r = app.records[l.matchId];
      if (r == null || r.fx.finished) continue;
      final d = app.danger(r);
      final o = l.odds ?? 1 / l.prob;
      if (d.high && o <= 1.4) {
        out.add(
          '${l.matchName}: odds ${o.toStringAsFixed(2)} look safe, but this game is dangerous. '
          '${noNeed != null && noNeed.n >= 20 ? 'In old seasons, favourites that did not need the game won only ${pct(noNeed.winRate)}, while the odds said ${pct(noNeed.saidRate)}.' : 'Small odds lose much more often in games like this.'}',
        );
      } else if (d.level > 0) {
        out.add('${l.matchName}: risky game. ${d.text}');
      }
      if (l.prob < 0.5) {
        out.add(
          '${l.label}: only ${pct(l.prob)} chance. Too weak for a combo.',
        );
      }
      if (l.odds != null && l.prob * l.odds! - 1 < -0.08) {
        out.add(
          '${l.label}: bad price. The odds pay much less than the chance needs.',
        );
      }
    }
    if (legs.length > 4) {
      out.add(
        '${legs.length} bets is too many. Each bet makes the combo harder to win.',
      );
    }
    return out;
  }

  Widget _graph(List<Band> bands) {
    final has = bands.any((b) => b.n > 0);
    if (!has) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Hint('No data yet for this graph.'),
      );
    }
    return SizedBox(
      height: 210,
      child: Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final b in bands)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _bar(b.n == 0 ? 0 : b.saidRate, Colors.grey),
                          const SizedBox(width: 2),
                          _bar(
                            b.n == 0 ? 0 : b.winRate,
                            b.winRate < b.saidRate - 0.03 ? Colors.red : pitch,
                          ),
                          const SizedBox(width: 6),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(b.label, style: const TextStyle(fontSize: 10)),
                    Text(
                      '${b.n}',
                      style: const TextStyle(fontSize: 10, color: Colors.grey),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bar(double v, Color c) => Expanded(
    child: LayoutBuilder(
      builder: (context, box) => Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            v == 0 ? '' : '${(v * 100).round()}',
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
          Container(
            height: (box.maxHeight - 16) * v.clamp(0, 1),
            decoration: BoxDecoration(
              color: c,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _bestZone(List<Band> bands) {
    final good = bands
        .where((b) => b.n >= 30 && b.winRate >= b.saidRate)
        .toList();
    final bad = bands
        .where((b) => b.n >= 30 && b.winRate < b.saidRate - 0.03)
        .toList();
    if (good.isEmpty && bad.isEmpty) {
      return const [Hint('Not enough bets yet to find the best odds zone.')];
    }
    return [
      InfoBox(
        color: pitch,
        child: Text(
          [
            if (good.isNotEmpty)
              'Good zone: ${good.map((b) => b.label).join(', ')}. These odds win at least as often as they say.',
            if (bad.isNotEmpty)
              'Careful with ${bad.map((b) => b.label).join(', ')}: they lose more than the odds say.',
          ].join(' '),
        ),
      ),
    ];
  }

  List<Widget> _situations(OldStudy? old) {
    if (old == null || old.sit.values.every((b) => b.n == 0)) {
      return const [Hint('Waiting for the old seasons to be studied.')];
    }
    return [
      for (final s in situations)
        if (old.sit[s]!.n > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(s)),
                    Text(
                      pct(old.sit[s]!.winRate),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: old.sit[s]!.winRate < old.sit[s]!.saidRate - 0.03
                            ? Colors.red
                            : pitch,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                PctBar(
                  old.sit[s]!.winRate,
                  color: old.sit[s]!.winRate < old.sit[s]!.saidRate - 0.03
                      ? Colors.red
                      : pitch,
                ),
                Hint(
                  '${old.sit[s]!.n} games · the odds said ${pct(old.sit[s]!.saidRate)}',
                ),
              ],
            ),
          ),
      const InfoBox(
        child: Text(
          'Risk management: even at odds 1.10, a favourite can lose when it has no reason to fight or a big game soon. The lab warns you when one of the three players bets on such a game.',
        ),
      ),
    ];
  }

  List<Widget> _cups() {
    final st = app.cupStudy();
    if (st.values.every((x) => x.n == 0)) {
      return const [Hint('No cup games yet.')];
    }
    return [
      for (final e in st.entries)
        if (e.value.n > 0)
          InfoBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${leagueCodes[e.key]} · ${e.value.n} games',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                for (final (l, v) in [
                  ('Home win', e.value.share(e.value.home)),
                  ('Draw', e.value.share(e.value.draw)),
                  ('Away win', e.value.share(e.value.away)),
                  ('Both teams score', e.value.share(e.value.btts)),
                  ('Over 1.5 goals', e.value.share(e.value.o15)),
                  ('Over 2.5 goals', e.value.share(e.value.o25)),
                  ('Goal in each half', e.value.eachHalfShare),
                  ('Goals in the first half', e.value.firstHalfShare),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(l)),
                        Text(
                          pct(v),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
    ];
  }
}

String signedPctText(double v) =>
    '${v >= 0 ? '+' : '−'}${(v.abs() * 100).round()}%';
