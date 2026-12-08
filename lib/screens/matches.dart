import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'match_page.dart';

class MatchesScreen extends StatefulWidget {
  const MatchesScreen({super.key});
  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

class _MatchesScreenState extends State<MatchesScreen> {
  int day = 0;
  String league = 'All';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final all = app.matchesOn(day);
        final lgs = [
          'All',
          ...{for (final r in all) r.fx.comp},
        ];
        if (!lgs.contains(league)) league = 'All';
        final list = all
            .where((r) => league == 'All' || r.fx.comp == league)
            .toList();
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Matches'),
              actions: [
                IconButton(
                  onPressed: app.loading
                      ? null
                      : () => app.refresh(force: true),
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh',
                ),
              ],
              bottom: TabBar(
                onTap: (i) => setState(() => day = i),
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                indicatorColor: hot,
                tabs: const [
                  Tab(text: 'Today'),
                  Tab(text: 'Tomorrow'),
                ],
              ),
            ),
            body: RefreshIndicator(
              onRefresh: () => app.refresh(force: true),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  if (app.loading)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(app.status)),
                        ],
                      ),
                    ),
                  if (app.error != null)
                    Card(
                      color: Colors.red.withValues(alpha: 0.12),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(app.error!),
                      ),
                    ),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final l in lgs)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                l == 'All' ? 'All' : (leagueCodes[l] ?? l),
                              ),
                              selected: league == l,
                              onSelected: (_) => setState(() => league = l),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (list.isEmpty && !app.loading)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        app.settings.footballKey.isEmpty
                            ? 'Add your football data key in Settings to see matches.'
                            : 'No matches in your leagues on this day. Pull down to refresh.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ..._grouped(list),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _grouped(List<MatchRecord> list) {
    final out = <Widget>[];
    String last = '';
    for (final r in list) {
      if (r.fx.comp != last) {
        last = r.fx.comp;
        out.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
            child: Text(
              leagueCodes[r.fx.comp] ?? r.fx.compName,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).hintColor,
              ),
            ),
          ),
        );
      }
      out.add(MatchCard(r));
    }
    return out;
  }
}

class MatchCard extends StatelessWidget {
  final MatchRecord r;
  const MatchCard(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = app.predictionFor(r);
    final f = r.fx;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => MatchPage(r.fx.id))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      fmtTime(f.kickoff),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${f.home}\n${f.away}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        f.finished
                            ? '${f.ftH}–${f.ftA}'
                            : '${p.likelyH}–${p.likelyA}',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        f.finished
                            ? 'final score'
                            : (f.started ? 'started' : 'likely score'),
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Row(
                  children: [
                    Expanded(
                      flex: (p.home * 1000).round(),
                      child: Container(height: 8, color: pitch),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: (p.draw * 1000).round(),
                      child: Container(height: 8, color: Colors.grey.shade400),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: (p.away * 1000).round(),
                      child: Container(
                        height: 8,
                        color: Colors.blueGrey.shade800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Home ${pct(p.home)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      'Draw ${pct(p.draw)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      'Away ${pct(p.away)}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
              for (final b in r.app) _line(context, 'App', hot, b),
              for (final b in r.picks) _line(context, 'You', youBlue, b),
              if (r.best != null) _line(context, 'Best', ourPurple, r.best!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String who, Color c, Bet b) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Tag(who, bg: c),
        const SizedBox(width: 8),
        Expanded(child: Text(b.label)),
        if (b.won != null)
          wonIcon(b.won)
        else
          Text(
            pct(b.prob),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        const SizedBox(width: 6),
        OddsBox(b.odds ?? 1 / b.prob, estimated: b.odds == null || b.estOdds),
      ],
    ),
  );
}
