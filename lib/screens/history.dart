import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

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
          appBar: AppBar(title: const Text('History')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Text(
                'The day after, the app checks every bet. 1 unit = your normal stake.',
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 10),
              for (final pair in [
                ['App', 'You'],
                ['Together', 'Combos'],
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
                'Units count only bets where you typed the odds. ${waiting > 0 ? '$waiting of your matches are waiting for results.' : ''}',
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
          if (r.you != null) line('You', youBlue, r.you!),
          if (r.our != null) line('Together', ourPurple, r.our!),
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
