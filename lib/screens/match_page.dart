import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class MatchPage extends StatefulWidget {
  final int id;
  const MatchPage(this.id, {super.key});
  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> {
  String group = 'Win';
  String mode = 'you';
  final Map<String, TextEditingController> _odds = {};
  late final TextEditingController _note;

  MatchRecord get r => app.records[widget.id]!;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: r.note);
  }

  @override
  void dispose() {
    for (final c in _odds.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  TextEditingController _oddsCtl(String role, Bet b) {
    final key = '$role:${b.marketId}';
    return _odds.putIfAbsent(
      key,
      () => TextEditingController(text: b.odds?.toString() ?? ''),
    );
  }

  Future<void> _search(String site) async {
    final q = Uri.encodeQueryComponent('${r.fx.home} vs ${r.fx.away} $site');
    await launchUrl(
      Uri.parse('https://www.google.com/search?q=$q'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final f = r.fx;
        final p = app.predictionFor(r);
        final locked = f.started;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              '${leagueCodes[f.comp] ?? f.compName} · ${fmtDate(f.kickoff)} ${fmtTime(f.kickoff)}',
              style: const TextStyle(fontSize: 16),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Container(
                color: pitch,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        f.home,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Column(
                      children: [
                        Text(
                          f.finished
                              ? '${f.ftH}–${f.ftA}'
                              : '${p.likelyH}–${p.likelyA}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 42,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          f.finished ? 'final score' : 'likely score',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Text(
                        f.away,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    _betsCard(context, locked),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 44,
                      child: ListView(
                        key: const Key('groupChips'),
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final g in groups)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(g),
                                selected: g == group,
                                onSelected: (_) => setState(() => group = g),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (group == 'Handicap')
                      _hint(
                        'European handicap: 3 results. Example with −1: the team must win by 2 or more. If it wins by exactly 1, the result is "handicap draw".',
                      ),
                    if (group == 'BTTS')
                      _hint(
                        'Goal in both halves: at least 1 goal in the 1st half and at least 1 goal in the 2nd half.',
                      ),
                    for (final m in p.markets.where((m) => m.group == group))
                      _marketRow(context, m, locked),
                    const SizedBox(height: 6),
                    Text(
                      'Grey picks are outside your odds (${app.settings.lo.toStringAsFixed(2)}–${app.settings.hi.toStringAsFixed(2)}). Fair odds = 1 ÷ chance.',
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _whyCard(context),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _hint(String t) => Container(
    margin: const EdgeInsets.only(top: 8, bottom: 4),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      t,
      style: TextStyle(fontSize: 14, color: Theme.of(context).hintColor),
    ),
  );

  Widget _betsCard(BuildContext context, bool locked) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              locked ? 'Bets for this match (closed)' : '3 bets for this match',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            if (r.app.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'No app bet: no pick has fair odds between ${app.settings.lo.toStringAsFixed(2)} and ${app.settings.hi.toStringAsFixed(2)}.',
                ),
              ),
            for (int i = 0; i < r.app.length; i++)
              _bet(
                context,
                'app$i',
                i == 0 ? 'App: safest' : 'App: bigger odds',
                r.app[i],
                locked,
              ),
            _bet(context, 'you', 'Your bet', r.you, locked),
            _bet(context, 'our', 'Together', r.our, locked),
            if (!locked) ...[
              const SizedBox(height: 10),
              Text(
                'Tapping a pick below sets:',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).hintColor,
                ),
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'you', label: Text('Your bet')),
                  ButtonSegment(value: 'our', label: Text('Together')),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() => mode = s.first),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: 'Your view',
                hintText: 'Example: Everton have 3 players injured.',
              ),
              onChanged: (v) {
                r.note = v;
                app.save();
              },
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  HomeState.of(context)?.openChat(r.fx.id);
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Talk with AI about these bets'),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _search('sofascore'),
                    child: const Text('SofaScore'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _search('365scores'),
                    child: const Text('365Scores'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bet(
    BuildContext context,
    String role,
    String label,
    Bet? b,
    bool locked,
  ) {
    final color = roleColor(role.startsWith('app') ? 'app' : role);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tag(label, bg: color),
              const SizedBox(width: 8),
              Expanded(
                child: b == null
                    ? Text(
                        locked ? 'No bet' : 'Not chosen: tap a pick below',
                        style: TextStyle(
                          color: Theme.of(context).hintColor,
                          fontSize: 14,
                        ),
                      )
                    : Text(
                        b.label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
              ),
              if (b?.won != null) wonIcon(b!.won),
            ],
          ),
          if (b != null) ...[
            const SizedBox(height: 8),
            FixedScale('App', b.prob),
            SliderScale(
              'You',
              b.myPct,
              locked
                  ? null
                  : (v) {
                      b.myPct = v;
                      app.changed();
                    },
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  'Fair odds ${(1 / b.prob).toStringAsFixed(2)}',
                  style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).hintColor,
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _oddsCtl(role, b),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Your odds'),
                    onChanged: (v) {
                      b.odds = double.tryParse(v.replaceAll(',', '.'));
                      app.changed();
                    },
                  ),
                ),
                if (b.odds != null && b.odds! > 1 / b.prob)
                  Tag(
                    'Good value',
                    bg: Colors.green.withValues(alpha: 0.18),
                    fg: Colors.green,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _marketRow(BuildContext context, Market m, bool locked) {
    final inRange =
        m.fairOdds >= app.settings.lo - 0.001 &&
        m.fairOdds <= app.settings.hi + 0.001;
    final isApp = r.app.any((b) => b.marketId == m.id);
    final isYou = r.you?.marketId == m.id, isOur = r.our?.marketId == m.id;
    return Opacity(
      opacity: inRange ? 1 : 0.5,
      child: InkWell(
        onTap: locked
            ? null
            : () {
                final current = mode == 'you' ? r.you : r.our;
                final nb = current?.marketId == m.id
                    ? null
                    : Bet(m.id, m.label, m.p);
                if (mode == 'you') {
                  r.you = nb;
                } else {
                  r.our = nb;
                }
                app.changed();
              },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: (isYou || isOur) ? hot.withValues(alpha: 0.08) : null,
            border: Border(
              bottom: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.label,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                  Text(
                    pct(m.p),
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: m.p,
                  minHeight: 6,
                  color: isApp ? hot : pitch,
                  backgroundColor: Theme.of(context).dividerColor,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  confTag(m.p),
                  OddsBox(m.fairOdds),
                  if (isApp) const Tag('App'),
                  if (isYou) const Tag('You', bg: youBlue),
                  if (isOur) const Tag('Together', bg: ourPurple),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _whyCard(BuildContext context) {
    final busy = app.explaining.contains(r.fx.id);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Why? The numbers',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            for (final w in r.why)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $w'),
              ),
            const SizedBox(height: 10),
            const Text(
              'AI explanation',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            if (r.aiWhy != null) Text(r.aiWhy!),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : () => app.explain(r),
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome),
              label: Text(
                r.aiWhy == null ? 'Explain with AI' : 'Explain again',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'The numbers make the prediction. DeepSeek explains them, using news headlines from BBC Sport, ESPN, Sky Sports and The Guardian.',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).hintColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
