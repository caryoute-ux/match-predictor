import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key});
  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  int day = 0;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: ListenableBuilder(
        listenable: app,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const Row(
              children: [
                Icon(Icons.smart_toy),
                SizedBox(width: 10),
                Text('Agent'),
              ],
            ),
            actions: [settingsButton(context)],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Decisions'),
                Tab(text: 'Memory'),
              ],
            ),
          ),
          body: TabBarView(children: [_decisions(), _memory()]),
        ),
      ),
    );
  }

  Widget _scores() {
    final s = app.scores();
    Widget box(String who, Score sc) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                players[who]!,
                style: TextStyle(
                  color: playerColor(who),
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${sc.won}/${sc.n}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Hint(sc.n == 0 ? 'no results yet' : '${pct(sc.won / sc.n)} won'),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        box('utayac', s['App']!),
        box('you', s['You']!),
        box('agent', s['Best']!),
      ],
    );
  }

  Widget _decisions() {
    final ms = app.matchesOn(day);
    final open = ms.where((r) => !r.fx.started).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        _scores(),
        const Hint(
          'For each match: Utayac\'s bets, your bets, and the agent\'s own bet. The agent uses the numbers first, then its feeling about the game.',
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
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const Key('agent:decide'),
          onPressed: app.agentDeciding || open == 0
              ? null
              : () => app.agentDecide(day),
          icon: app.agentDeciding
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.bolt),
          label: Text(
            app.agentDeciding
                ? 'The agent is thinking…'
                : 'Decide ${dayName(day).toLowerCase()} again',
          ),
        ),
        const Hint(
          'Free: the agent decides by itself every day, with the numbers, the stakes, the danger and what it learned. Tap to decide again with the newest odds.',
        ),
        if (app.agentInfo != null) InfoBox(child: Text(app.agentInfo!)),
        if (ms.isEmpty) const Hint('No matches on this day.'),
        for (final r in ms) _match(r),
      ],
    );
  }

  Widget _match(MatchRecord r) {
    final rows = <String, Bet>{
      for (final b in [...r.app, ...r.picks, ?r.best]) b.marketId: b,
    };
    final mine = {for (final b in r.picks) b.marketId};
    final ua = {for (final b in r.app) b.marketId};
    final hint = TextStyle(color: Theme.of(context).hintColor, fontSize: 12);
    final feel = r.feel?.split('|');
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${fmtTime(r.fx.kickoff)}   ${r.fx.home} – ${r.fx.away}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              const Hint('No bets yet for this match.')
            else
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: FixedColumnWidth(46),
                  2: FixedColumnWidth(50),
                  3: FixedColumnWidth(34),
                  4: FixedColumnWidth(44),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      Text('Bet', style: hint),
                      Text('Odds', style: hint),
                      Text('Utayac', style: hint),
                      Text('You', style: hint),
                      Text('Agent', style: hint),
                    ],
                  ),
                  for (final b in rows.values)
                    TableRow(
                      decoration: BoxDecoration(
                        color: r.best?.marketId == b.marketId
                            ? ourPurple.withValues(alpha: 0.10)
                            : null,
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            b.label,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        Text(oddsText(b.odds, b.prob)),
                        Text(
                          ua.contains(b.marketId) ? pct(b.prob) : '–',
                          style: const TextStyle(
                            color: hot,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        mine.contains(b.marketId)
                            ? const Icon(Icons.check, color: youBlue, size: 18)
                            : const Text('–'),
                        r.best?.marketId == b.marketId
                            ? const Icon(Icons.star, color: ourPurple)
                            : const SizedBox(),
                      ],
                    ),
                ],
              ),
            ..._judge(r),
            if (r.best != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ourPurple.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Agent bet: ${r.best!.label}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    OddsBox(
                      r.best!.odds ?? 1 / r.best!.prob,
                      estimated: r.best!.odds == null,
                    ),
                  ],
                ),
              ),
              if (r.bestWhy != null) Hint(r.bestWhy!),
              if (feel != null && feel.length > 1)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: ourPurple.withValues(alpha: 0.5)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Feeling: ${feel[0]}. ',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        TextSpan(text: feel.sublist(1).join('|')),
                      ],
                    ),
                  ),
                ),
              if (r.best!.won != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      wonIcon(r.best!.won),
                      const SizedBox(width: 6),
                      Text(r.best!.won! ? 'The agent won' : 'The agent lost'),
                    ],
                  ),
                ),
            ] else if (!r.fx.started)
              const Hint('The agent has not decided yet.'),
          ],
        ),
      ),
    );
  }

  /// The agent's word on Utayac's bets and yours.
  List<Widget> _judge(MatchRecord r) {
    final items = [
      for (final b in r.app) ('Utayac', b),
      for (final b in r.picks) ('You', b),
    ];
    if (items.isEmpty) return const [];
    Color col(String v) => switch (v) {
      'Good' => pitch,
      'Risky' => Colors.orange,
      _ => Colors.red,
    };
    return [
      const SizedBox(height: 8),
      Text(
        'The agent judges',
        style: TextStyle(
          color: Theme.of(context).hintColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      for (final (who, b) in items)
        Builder(
          builder: (_) {
            final (v, why) = app.verdict(r, b.marketId);
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: col(v).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      v,
                      style: TextStyle(
                        color: col(v),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$who: ${b.label} · $why',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
    ];
  }

  Widget _memory() {
    final settled = app.settledMatches;
    final bets = settled.fold<int>(
      0,
      (s, r) => s + r.allBets.where((b) => b.won != null).length,
    );
    final lessons =
        (app.records.values.where((r) => r.lesson != null).toList()
              ..sort((a, b) => b.fx.kickoff.compareTo(a.fx.kickoff)))
            .take(6)
            .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _scores(),
        Heading('What the agent remembers'),
        Text(
          '${settled.length} finished matches with bets · $bets bets · ${app.combos.where((c) => c.won != null).length} combos',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const Hint(
          'The agent keeps every bet and every result. You don\'t need to read the history: it studies it for you.',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: settled.isEmpty ? null : app.agentStudy,
          icon: const Icon(Icons.psychology),
          label: Text(
            (app.agentNew > 0
                ? 'Study my history (${app.agentNew} new)'
                : 'Study my history'),
          ),
        ),
        const Hint(
          'Free: the agent studies by itself once a day and after new results. The button studies again now.',
        ),
        if (settled.length < 30)
          const Hint(
            'With fewer than 30 finished matches, patterns can be luck. The rules get better with time.',
          ),
        Heading('Rules it learned'),
        if (app.rules.isEmpty)
          const Hint(
            'No rules yet. A rule appears only when the results clearly show it (15 bets or more of a type).',
          )
        else
          for (final x in app.rules)
            Card(
              child: ListTile(
                leading: const Icon(Icons.rule, color: ourPurple),
                title: Text(x),
                trailing: IconButton(
                  onPressed: () => app.removeRule(x),
                  icon: const Icon(Icons.close),
                  tooltip: 'Remove this rule',
                ),
              ),
            ),
        if (app.agentReport != null) ...[
          Heading('Last report'),
          Text(app.agentReport!),
        ],
        Heading('Last lessons'),
        if (lessons.isEmpty)
          const Hint('Lessons come after matches where you made a bet.')
        else
          for (final r in lessons)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r.fx.home} ${r.fx.ftH}–${r.fx.ftA} ${r.fx.away}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(r.lesson!),
                ],
              ),
            ),
        Heading('What it reads before deciding'),
        for (final (t, d) in const [
          (
            'Every detail of both teams',
            'Season numbers, goals by half, last games, the table, what is at stake.',
          ),
          ('The odds', 'Bookmaker odds and how they moved.'),
          (
            'The news',
            'Injuries and line-ups from the headlines, and facts Utayac checked.',
          ),
          (
            'Your history',
            'Every bet of Utayac, you and the agent, and the rules above.',
          ),
          ('The Odds Lab', 'Which odds win most, and the danger of each game.'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
                Hint(d),
              ],
            ),
          ),
      ],
    );
  }
}
