import 'package:material_ui/material_ui.dart';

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
  late final TextEditingController _note;

  MatchRecord get r => app.records[widget.id]!;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: r.note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  TextStyle get _hintStyle =>
      TextStyle(fontSize: 13, color: Theme.of(context).hintColor);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final f = r.fx;
        final p = app.predictionFor(r);
        final locked = f.started;
        final prices = app.pricesOf(r);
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
              _hero(f, p),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    if (prices.isEmpty && !locked) _noOddsHint(),
                    _myBets(locked),
                    const SizedBox(height: 12),
                    _yourPicks(locked),
                    const SizedBox(height: 12),
                    _bestCard(locked),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () {
                        HomeState.of(context)?.openChat(r.fx.id);
                        Navigator.of(context)
                            .popUntil((route) => route.isFirst);
                      },
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Talk with AI about these bets'),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      locked ? 'All picks' : 'All picks: tap to choose yours',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Big number = ${prices.isEmpty ? 'fair odds (≈)' : '${app.settings.bookmaker} odds (≈ = estimated)'}. Small number = app chance. Orange border = my bet. Faded = outside your odds ${app.settings.lo.toStringAsFixed(2)}–${app.settings.hi.toStringAsFixed(2)}.',
                      style: _hintStyle,
                    ),
                    for (final s in p.sections) _section(s, prices, locked),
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

  Widget _hero(Fixture f, Prediction p) => Container(
    color: pitch,
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
    child: Row(
      children: [
        Expanded(child: _team(f.home)),
        Column(
          children: [
            Text(
              f.finished ? '${f.ftH}–${f.ftA}' : '${p.likelyH}–${p.likelyA}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 42,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              f.finished ? 'final score' : 'likely score',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
        Expanded(child: _team(f.away)),
      ],
    ),
  );

  Widget _team(String n) => Text(
    n,
    textAlign: TextAlign.center,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 19,
      fontWeight: FontWeight.bold,
    ),
  );

  Widget _noOddsHint() => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.amber.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      app.settings.oddsKey.isEmpty
          ? 'No bookmaker odds yet. Add your free odds key in Settings to see ${app.settings.bookmaker} odds for every pick.'
          : (app.oddsInfo ??
                'No bookmaker odds for this match yet. Pull down on the Matches page to refresh.'),
      style: const TextStyle(fontSize: 14),
    ),
  );

  Widget _card({
    required Widget title,
    required List<Widget> children,
    Color? color,
  }) => Card(
    color: color,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [title, ...children],
      ),
    ),
  );

  Widget _title(String t, Color c, {String? sub}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      if (sub != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(sub, style: _hintStyle),
        ),
    ],
  );

  /// "• Both teams to score: Yes |1.62|" with movement, value and scales.
  Widget _betRow(Bet b, bool locked, {String? tag, VoidCallback? onRemove}) {
    final q = r.quotes[b.marketId];
    final odds = b.odds ?? (b.prob > 0 ? 1 / b.prob : null);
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
              Expanded(
                child: Text(
                  '• ${b.label}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              if (odds != null)
                OddsBox(odds, estimated: b.odds == null || b.estOdds),
              if (b.won != null) ...[const SizedBox(width: 6), wonIcon(b.won)],
              if (onRemove != null && !locked)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Remove',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 20),
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (tag != null) Text(tag, style: _hintStyle),
              moveTag(context, q),
              valueTag(b.prob, b.estOdds ? null : b.odds),
            ],
          ),
          const SizedBox(height: 6),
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
        ],
      ),
    );
  }

  Widget _myBets(bool locked) => _card(
    title: _title(
      'My bets',
      hot,
      sub: '${r.fx.home} vs ${r.fx.away}. Move "You" to give your chance.',
    ),
    children: [
      if (r.app.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'No bet: no pick has good odds between ${app.settings.lo.toStringAsFixed(2)} and ${app.settings.hi.toStringAsFixed(2)}.',
          ),
        ),
      for (int i = 0; i < r.app.length; i++)
        _betRow(r.app[i], locked, tag: i == 0 ? 'Safest' : 'Bigger odds'),
    ],
  );

  Widget _yourPicks(bool locked) => _card(
    title: _title(
      'Your picks',
      youBlue,
      sub: r.picks.isEmpty && !locked
          ? 'Choose with the buttons in "All picks" below.'
          : null,
    ),
    children: [
      for (final b in r.picks)
        _betRow(
          b,
          locked,
          onRemove: () {
            final m = app.predictionFor(r).byId(b.marketId);
            if (m != null) {
              app.togglePick(r, m);
            } else {
              r.picks.remove(b);
              app.changed();
            }
          },
        ),
      const SizedBox(height: 8),
      TextField(
        controller: _note,
        maxLines: 3,
        minLines: 1,
        decoration: const InputDecoration(
          labelText: 'Your view (optional)',
          hintText: 'Example: Everton have 3 players injured.',
        ),
        onChanged: (v) {
          r.note = v;
          app.save();
        },
      ),
    ],
  );

  Widget _bestCard(bool locked) {
    final busy = app.deciding.contains(r.fx.id);
    final b = r.best;
    final can = !locked && (r.app.isNotEmpty || r.picks.isNotEmpty);
    return _card(
      color: ourPurple.withValues(alpha: 0.08),
      title: _title('Best decision', ourPurple),
      children: [
        if (b == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              locked ? 'No best decision for this match.' : 'When you have chosen your picks and moved your scales, make the best decision. It mixes my chance, your chance and the odds.',
              style: const TextStyle(fontSize: 14),
            ),
          )
        else ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Best decision: ${b.label}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: ourPurple,
                  ),
                ),
              ),
              OddsBox(
                b.odds ?? 1 / b.prob,
                estimated: b.odds == null || b.estOdds,
              ),
              if (b.won != null) ...[const SizedBox(width: 6), wonIcon(b.won)],
            ],
          ),
          const SizedBox(height: 6),
          FixedScale('Best', b.prob, color: ourPurple),
          if (r.bestWhy != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(r.bestWhy!, style: const TextStyle(fontSize: 14)),
            ),
        ],
        if (!locked) ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: ourPurple),
            onPressed: can && !busy ? () => app.decide(r) : null,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.balance),
            label: Text(
              b == null ? 'Make the best decision' : 'Update the best decision',
            ),
          ),
        ],
      ],
    );
  }

  Widget _section(Section s, Map<String, double> prices, bool locked) {
    String? hint;
    if (s.title == 'Handicap') {
      hint = 'European handicap. (−1): the team must win by 2 or more. Win by exactly 1 = "Draw (−1)". (+2): the team must not lose by 2 or more.';
    } else if (s.title == 'Goal in each half') {
      hint = 'Yes = at least 1 goal in the 1st half AND at least 1 goal in the 2nd half. Odds are estimated from the half-time totals.';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(hint, style: _hintStyle),
            ),
          const SizedBox(height: 6),
          for (final row in s.rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  for (final m in row)
                    Expanded(child: _option(m, prices, locked)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _option(Market m, Map<String, double> prices, bool locked) {
    final price = prices[m.id];
    final odds = price ?? m.fairOdds;
    final est = price == null || m.id.startsWith('GBH');
    final chosen = r.picks.any((b) => b.marketId == m.id);
    final isApp = r.app.any((b) => b.marketId == m.id);
    final isBest = r.best?.marketId == m.id;
    final inRange =
        odds >= app.settings.lo - 0.001 && odds <= app.settings.hi + 0.001;
    final scheme = Theme.of(context).colorScheme;
    final fg = chosen ? Colors.white : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Opacity(
        opacity: inRange || chosen ? 1 : 0.5,
        child: Material(
          key: Key('opt:${m.id}'),
          color: chosen ? youBlue : scheme.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: isBest ? ourPurple : (isApp ? hot : Colors.transparent),
              width: 2,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: locked ? null : () => app.togglePick(r, m),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Column(
                children: [
                  Text(
                    m.short,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: fg),
                  ),
                  Text(
                    '${est ? '≈' : ''}${odds.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: fg,
                    ),
                  ),
                  Text(
                    pct(m.p),
                    style: TextStyle(
                      fontSize: 12,
                      color: fg.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _whyCard(BuildContext context) {
    final busy = app.explaining.contains(r.fx.id);
    final l = app.learned;
    String g(double h, double a) =>
        '${h.toStringAsFixed(2)} – ${a.toStringAsFixed(2)}';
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
            const SizedBox(height: 6),
            const Text(
              'Expected goals (home – away):',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            Text('• Statistics: ${g(r.lhStats ?? r.lh, r.laStats ?? r.la)}'),
            if (r.lhMarket != null)
              Text('• Bookmaker odds: ${g(r.lhMarket!, r.laMarket!)}'),
            Text(
              '• Used: ${g(r.lh, r.la)}${r.lhMarket == null ? '' : ' (${(l.wMarket * 100).round()}% odds, ${(100 - l.wMarket * 100).round()}% statistics)'}',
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
              'Poisson model: season statistics + bookmaker odds. DeepSeek explains, with news headlines from BBC Sport, ESPN, Sky Sports and The Guardian, and what we learned from past matches.',
              style: _hintStyle,
            ),
          ],
        ),
      ),
    );
  }
}
