import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../model.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'chat.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final s = app.scores();
        final g = app.byGroup();
        final done =
            app.records.values
                .where((r) => r.fx.finished && r.allBets.isNotEmpty)
                .toList()
              ..sort((a, b) => b.fx.kickoff.compareTo(a.fx.kickoff));
        final mine = done.where((r) => r.hasUserBet).toList();
        final waiting = app.records.values
            .where(
              (r) =>
                  !r.fx.finished &&
                  r.fx.status != 'VOID' &&
                  r.fx.started &&
                  r.hasUserBet,
            )
            .length;
        final total = s['App']!.n + s['You']!.n;
        return Scaffold(
          appBar: AppBar(title: const Text('Agent')),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                6,
                12,
                6 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: ChatInput(
                busy: app.agentBusy,
                hint: 'Ask the agent about your history…',
                onSend: app.agentAsk,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Text(
                'The agent reads all your finished bets and results. It finds what works, what loses, and writes rules for the next bets.',
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 10),
              _agentCard(context, done.length),
              if (app.agentChat.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final m
                    in app.agentChat.reversed.take(8).toList().reversed)
                  ChatBubble(m),
              ],
              if (app.agentBusy)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('The agent is reading your history…'),
                ),
              const SizedBox(height: 18),
              const Text(
                'The history the agent reads',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'The day after, the app checks every bet. 1 unit = your normal stake.',
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 10),
              for (final pair in [
                ['App', 'You'],
                ['Best', 'Combos'],
              ])
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _scoreCard(context, pair[0], s[pair[0]]!),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _scoreCard(context, pair[1], s[pair[1]]!),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                'Units use the bookmaker odds the app saw before kick-off. ${waiting > 0 ? '$waiting of your matches are waiting for results.' : ''}',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).hintColor,
                ),
              ),
              if (total < 100)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'We need about 100 bets before we really know who is better.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              _learnCard(context),
              if (g.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text(
                  'Who is better at what?',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                for (final e in g.entries)
                  _groupRow(context, e.key, e.value[0], e.value[1]),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Review',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (mine.any((r) => r.lesson == null))
                    OutlinedButton.icon(
                      onPressed: app.reviewing ? null : app.reviewLessons,
                      icon: app.reviewing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.school_outlined),
                      label: const Text('AI lessons'),
                    ),
                ],
              ),
              if (done.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No finished matches yet. Results come the day after.',
                  ),
                ),
              for (final r in done.take(60)) _review(context, r),
            ],
          ),
        );
      },
    );
  }

  Widget _agentCard(BuildContext context, int n) {
    final hint = TextStyle(fontSize: 13, color: Theme.of(context).hintColor);
    final noKey = app.settings.deepseekKey.isEmpty;
    final t = app.agentTime;
    return Card(
      color: ourPurple.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Agent report',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            if (app.agentReport == null)
              Text(
                n == 0
                    ? 'No finished bets yet. The agent can start after your first results.'
                    : 'The agent has not studied your history yet. $n finished matches are ready.',
              )
            else ...[
              Text(
                'Made on ${fmtDate(t!.toUtc())} from ${app.agentSeen} matches.${app.agentNew > 0 ? ' ${app.agentNew} new since then.' : ''}',
                style: hint,
              ),
              const SizedBox(height: 6),
              SelectableText(
                app.agentReport!,
                style: const TextStyle(height: 1.4),
              ),
            ],
            if (app.rules.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Rules for the next bets',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Text(
                'The AI gets these rules in every match chat and best decision. Tap × to remove a rule you do not agree with.',
                style: hint,
              ),
              for (final r in app.rules)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 12, right: 6),
                      child: Icon(Icons.rule, size: 18, color: ourPurple),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(r),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Remove rule',
                      onPressed: () => app.removeRule(r),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: ourPurple),
              onPressed: n == 0 || noKey || app.agentBusy
                  ? null
                  : app.agentStudy,
              icon: app.agentBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.psychology_outlined),
              label: Text(
                app.agentReport == null ? 'Study my history' : 'Study again',
              ),
            ),
            if (noKey)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Add your DeepSeek key in Settings first.',
                  style: hint,
                ),
              ),
            if (n > 0 && n < 30)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Only $n matches: patterns can still be luck. The agent gets better with 30 or more.',
                  style: hint,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _learnCard(BuildContext context) {
    final l = app.learned;
    final hint = TextStyle(fontSize: 13, color: Theme.of(context).hintColor);
    Widget cal(String who, List<CalRow> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(who, style: const TextStyle(fontWeight: FontWeight.w600)),
        for (final c in rows)
          Text(
            '${c.range}: said ${(c.avg * 100).round()}% → won ${c.won}/${c.n} (${(c.won * 100 / c.n).round()}%)',
            style: const TextStyle(fontSize: 14),
          ),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'What the app learned',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Trust in bookmaker odds: ${(l.wMarket * 100).round()}%, statistics: ${(100 - l.wMarket * 100).round()}%',
            ),
            Text(
              l.marketLearned
                  ? 'Learned from ${l.nMatches} finished matches.'
                  : 'Starts learning after 30 finished matches with odds (now ${l.nMatches}).',
              style: hint,
            ),
            if (l.lossStats != null && l.lossMarket != null)
              Text(
                'Error score (lower is better): statistics ${l.lossStats!.toStringAsFixed(3)}, odds ${l.lossMarket!.toStringAsFixed(3)}, mix ${l.lossBlend!.toStringAsFixed(3)}',
                style: hint,
              ),
            const SizedBox(height: 6),
            Text('Trust in your %: ${(l.wUser * 100).round()}%'),
            Text(
              l.userLearned
                  ? 'Learned from ${l.nUserBets} of your scales.'
                  : 'Starts learning after 20 finished bets where you moved "You" (now ${l.nUserBets}).',
              style: hint,
            ),
            if (l.clvN > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Our odds were better than the last odds before kick-off in ${l.clvBeat}/${l.clvN} bets (average ${signedPct(l.clvAvg)}). Above 50% means we bet at good moments.',
              ),
            ],
            if (l.steamN > 0)
              Text(
                'Odds dropped 8%+ before the match: won ${l.steamWon}/${l.steamN}.',
              ),
            if (l.driftN > 0)
              Text(
                'Odds went up 8%+ before the match: won ${l.driftWon}/${l.driftN}.',
              ),
            if (l.appCal.isNotEmpty) cal('Are my chances honest?', l.appCal),
            if (l.userCal.isNotEmpty)
              cal('Are your chances honest?', l.userCal),
            const SizedBox(height: 6),
            Text(
              'The AI gets all this in every chat, with the last lessons.',
              style: hint,
            ),
          ],
        ),
      ),
    );
  }

  Widget _scoreCard(BuildContext context, String name, Score sc) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name),
          Text(
            '${sc.won}/${sc.n}',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
          ),
          Text(
            sc.withOdds == 0
                ? 'no odds yet'
                : '${sc.units >= 0 ? '+' : '−'}${sc.units.abs().toStringAsFixed(2)} units',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: sc.withOdds == 0
                  ? Theme.of(context).hintColor
                  : (sc.units >= 0 ? Colors.green : Colors.red),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _groupRow(BuildContext context, String name, Score a, Score y) {
    double f(Score s) => s.n == 0 ? 0 : s.won / s.n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(name)),
              Text(
                'App ${a.won}/${a.n} · You ${y.won}/${y.n}',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FixedScale('App', f(a)),
          FixedScale('You', f(y), color: youBlue),
        ],
      ),
    );
  }

  Widget _review(BuildContext context, MatchRecord r) {
    Widget line(String who, Color c, Bet b) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          wonIcon(b.won),
          const SizedBox(width: 6),
          SizedBox(
            width: 72,
            child: Text(
              who,
              style: TextStyle(
                fontSize: 13,
                color: c,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Text(b.label, style: const TextStyle(fontSize: 14))),
          if (b.myPct != null)
            Text(
              'you ${b.myPct}%  ',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).hintColor,
              ),
            ),
          OddsBox(b.odds ?? 1 / b.prob),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${r.fx.home} ${r.fx.ftH}–${r.fx.ftA} ${r.fx.away}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          Text(
            '${fmtDate(r.fx.kickoff)} · half-time ${r.fx.htH ?? '?'}–${r.fx.htA ?? '?'}',
            style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
          ),
          for (final b in r.app) line('App', hot, b),
          for (final b in r.picks) line('You', youBlue, b),
          if (r.best != null) line('Best', ourPurple, r.best!),
          if (r.lesson != null)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(r.lesson!),
            ),
        ],
      ),
    );
  }
}
