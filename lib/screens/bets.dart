import 'package:material_ui/material_ui.dart';

import '../insight.dart';
import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class BetsScreen extends StatefulWidget {
  const BetsScreen({super.key});
  @override
  State<BetsScreen> createState() => _BetsScreenState();
}

class _BetsScreenState extends State<BetsScreen> {
  int day = 0;
  int? open; // match whose picker is open
  final closed = <String>{}; // closed sections

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final ms = app.matchesOn(day);
          return Scaffold(
            appBar: AppBar(
              title: const Text('Bets'),
              actions: [settingsButton(context)],
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'Utayac'),
                  Tab(text: 'You'),
                  Tab(text: 'Combo'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _page([..._dayChips(), ..._utayac(ms)]),
                _page([..._dayChips(), ..._you(ms)]),
                _page([..._dayChips(), ..._combos()]),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _page(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
    children: children,
  );

  List<Widget> _dayChips() => [
    Row(
      children: [
        for (final d in [0, 1])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(dayName(d)),
              selected: day == d,
              onSelected: (_) => setState(() {
                day = d;
                open = null;
              }),
            ),
          ),
      ],
    ),
    const SizedBox(height: 6),
  ];

  Widget _betLine(Bet b, Color c) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Container(width: 4, height: 34, color: c),
        const SizedBox(width: 10),
        Expanded(child: Text(b.label, style: const TextStyle(fontSize: 15))),
        Text(
          oddsText(b.odds, b.prob),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        SizedBox(
          width: 52,
          child: Text(
            pct(b.prob),
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: FontWeight.w700, color: c),
          ),
        ),
      ],
    ),
  );

  Widget _matchHead(MatchRecord r, {Widget? trailing}) => Row(
    children: [
      SizedBox(
        width: 52,
        child: Text(
          fmtTime(r.fx.kickoff),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      Expanded(
        child: Text(
          '${r.fx.home} – ${r.fx.away}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      ?trailing,
    ],
  );

  // ---------- Utayac ----------

  List<Widget> _utayac(List<MatchRecord> ms) => [
    const Row(
      children: [
        UtayacAvatar(size: 34),
        SizedBox(width: 10),
        Expanded(
          child: Hint(
            'All the bets Utayac thinks can happen, best chance first.',
          ),
        ),
      ],
    ),
    if (ms.isEmpty) const Hint('No matches on this day.'),
    for (final r in ms)
      Card(
        margin: const EdgeInsets.only(top: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _matchHead(r),
              if (r.app.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Hint('No good bet in your odds range.'),
                )
              else
                for (final b in r.app) _betLine(b, hot),
            ],
          ),
        ),
      ),
  ];

  // ---------- You ----------

  List<Widget> _you(List<MatchRecord> ms) => [
    const Hint(
      'Tap a match, then tap the picks you want. Same list as your betting app. Tap again to remove.',
    ),
    if (ms.isEmpty) const Hint('No matches on this day.'),
    for (final r in ms) _youCard(r),
  ];

  Widget _youCard(MatchRecord r) {
    final isOpen = open == r.fx.id;
    final n = r.picks.length;
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              key: Key('open:${r.fx.id}'),
              onTap: () => setState(() => open = isOpen ? null : r.fx.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _matchHead(
                  r,
                  trailing: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: n > 0 ? youBlue : Colors.transparent,
                          border: Border.all(color: youBlue),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          r.fx.started
                              ? 'started'
                              : (n > 0 ? '$n chosen' : 'choose'),
                          style: TextStyle(
                            color: n > 0 ? Colors.white : youBlue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(isOpen ? Icons.expand_less : Icons.expand_more),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                children: [for (final b in r.picks) _betLine(b, youBlue)],
              ),
            ),
            if (isOpen) ..._picker(r),
          ],
        ),
      ),
    );
  }

  List<Widget> _picker(MatchRecord r) {
    final p = app.predictionFor(r);
    final prices = app.pricesOf(r);
    final chosen = {for (final b in r.picks) b.marketId};
    final locked = r.fx.started;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 10, right: 8),
        child: Hint('Team 1 = ${r.fx.home} · Team 2 = ${r.fx.away}'),
      ),
      if (r.quotes.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: InfoBox(
            color: Colors.red,
            child: Text(
              'No bookmaker odds for this match yet. Prices with ≈ are the app\'s own estimate, not 1xBet. Settings → Bookmaker odds → Update odds now shows why.',
            ),
          ),
        ),
      for (final s in p.sections) ...[
        const Divider(height: 1, thickness: 5),
        InkWell(
          key: Key('sec:${s.title}'),
          onTap: () => setState(
            () => closed.contains(s.title)
                ? closed.remove(s.title)
                : closed.add(s.title),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  closed.contains(s.title)
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_up,
                  color: hot,
                ),
              ],
            ),
          ),
        ),
        if (!closed.contains(s.title))
          for (final row in s.rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < row.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _pill(
                        r,
                        row[i],
                        prices[row[i].id],
                        chosen.contains(row[i].id),
                        locked,
                      ),
                    ),
                  ],
                ],
              ),
            ),
      ],
      Padding(
        padding: const EdgeInsets.only(right: 8, top: 4),
        child: FilledButton(
          onPressed: () => setState(() => open = null),
          child: const Text('Done'),
        ),
      ),
    ];
  }

  Widget _pill(MatchRecord r, Market m, double? price, bool sel, bool locked) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = sel
        ? youBlue
        : (dark ? const Color(0xFF1C2A23) : const Color(0xFFEAEDF2));
    final label = sel
        ? Colors.white70
        : (dark ? const Color(0xFF93A598) : const Color(0xFF7B8C99));
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key('opt:${m.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: locked ? null : () => app.togglePick(r, m),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    m.short,
                    style: TextStyle(color: label, fontSize: 13.5),
                  ),
                ),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 52),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      price == null
                          ? '≈${m.fairOdds.toStringAsFixed(2)}'
                          : price.toStringAsFixed(2),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: sel ? Colors.white : null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Combos ----------

  List<Widget> _combos() => [
    const Hint(
      'We aim to win, not for big odds. You make a combo, Utayac makes one, and the agent corrects yours.',
    ),
    _comboCard(
      'you',
      app.comboFor('you', day),
      empty: 'You have no bets for this day. Choose them in the You tab, and they come here.',
      note: 'Tap ✕ to delete a bet you don\'t like.',
    ),
    _comboCard(
      'utayac',
      app.comboFor('utayac', day),
      empty: 'Utayac found no safe bets for this day yet.',
      note: 'Utayac\'s own combo, built with the Odds Lab: bets from the odds zone that wins most (1.21–1.60), and no dangerous games.',
    ),
    _comboCard(
      'agent',
      app.comboFor('agent', day),
      empty: 'The agent needs your bets or Utayac\'s bets first.',
      note: app.comboFor('you', day) == null
          ? 'Without your bets, the agent starts from Utayac\'s combo.'
          : 'The agent checks every bet of your combo. A crossed-out bet was replaced, with the reason.',
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () => HomeState.of(context)?.go(4),
      icon: const Icon(Icons.percent),
      label: const Text('Compare the 3 combos in the Odds Lab'),
    ),
  ];

  Widget _comboCard(
    String who,
    Combo? c, {
    required String empty,
    required String note,
  }) {
    final col = playerColor(who);
    final legs = c?.legs ?? const <ComboLeg>[];
    final m = ComboMath([
      for (final l in legs) Leg(l.matchName, l.label, l.prob, l.odds),
    ]);
    final fixed = legs.any((l) => app.records[l.matchId]?.fx.started ?? false);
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
                if (who == 'utayac') ...[
                  const UtayacAvatar(size: 28),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    who == 'you'
                        ? 'Your combo'
                        : (who == 'agent'
                              ? 'Agent\'s combo ★'
                              : 'Utayac\'s combo'),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: col,
                    ),
                  ),
                ),
                if (fixed) const Hint('fixed'),
              ],
            ),
            if (legs.isEmpty) Hint(empty),
            for (final l in legs)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Hint(l.matchName),
                          if (l.was != null)
                            Text(
                              l.was!,
                              style: const TextStyle(
                                color: Colors.red,
                                decoration: TextDecoration.lineThrough,
                                fontSize: 13,
                              ),
                            ),
                          Text(
                            l.label,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          if (l.why != null)
                            Text(
                              l.why!,
                              style: const TextStyle(
                                color: ourPurple,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      oddsText(l.odds, l.prob),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(
                      width: 48,
                      child: Text(
                        pct(l.prob),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (who == 'you')
                      IconButton(
                        key: Key('del:${l.matchId}:${l.marketId}'),
                        onPressed: fixed
                            ? null
                            : () => app.removePick(l.matchId, l.marketId),
                        icon: const Icon(Icons.close, color: Colors.red),
                        tooltip: 'Delete this bet',
                      ),
                    if (l.won != null) wonIcon(l.won),
                  ],
                ),
              ),
            if (legs.isNotEmpty) ...[
              const Divider(thickness: 2),
              Row(
                children: [
                  _total('Total odds', m.odds.toStringAsFixed(2)),
                  _total('Chance to win', pct(m.chance)),
                  _total('Wins about', '1 in ${m.fairOdds.toStringAsFixed(1)}'),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Hint(note),
          ],
        ),
      ),
    );
  }

  Widget _total(String l, String v) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Hint(l),
        Text(
          v,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}
