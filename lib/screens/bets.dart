import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// Bets: the four slips of Ronin, Atlas and you, for today or tomorrow.
class BetsScreen extends StatefulWidget {
  const BetsScreen({super.key});
  @override
  State<BetsScreen> createState() => _BetsScreenState();
}

class _BetsScreenState extends State<BetsScreen> {
  int day = 0;
  String who = 'ronin';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Bets'),
          actions: [settingsButton(context)],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Today')),
                ButtonSegment(value: 1, label: Text('Tomorrow')),
              ],
              selected: {day},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => day = v.first),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final p in AppState.players)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _playerTab(p),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _ruleCard(),
            if (who == 'ronin') ..._roninStatus(),
            for (final k in AppState.slipKinds)
              SlipCard(
                key: Key('slip:$who:$k'),
                slip: app.slip(who, k, day),
                who: who,
                kind: k,
                onAdd: who == 'you' ? () => _addBet(k) : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _playerTab(String p) {
    final on = who == p;
    final sub = {'ronin': 'DeepSeek AI', 'atlas': 'Math', 'you': 'Owner'}[p]!;
    return Material(
      color: on ? card2 : card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key('player:$p'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => who = p),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? playerColor(p) : line),
          ),
          child: Column(
            children: [
              Text(
                players[p]!,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: on ? playerColor(p) : Colors.white70,
                ),
              ),
              Text(
                sub,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ruleCard() {
    final s = app.settings;
    final (lo, hi) = app.rangeFor(who);
    final mine = who == 'you' && !s.sameRange;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mine ? 'Your odds: free choice' : 'Odds per bet',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${s.sameRange ? 'Same rule for all three' : 'Rule for Ronin and Atlas'} · stake ${money(s.stake, sign: false)} per slip · Rocket bets up to ${s.rocketMax.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ],
              ),
            ),
            if (!mine)
              Text(
                '${lo.toStringAsFixed(2)}–${hi.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: pitch,
                ),
              ),
            TextButton(
              key: const Key('rule:change'),
              onPressed: _changeRule,
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeRule() async {
    final s = app.settings;
    final lo = TextEditingController(text: s.agentLo.toStringAsFixed(2));
    final hi = TextEditingController(text: s.agentHi.toStringAsFixed(2));
    final rm = TextEditingController(text: s.rocketMax.toStringAsFixed(2));
    final st = TextEditingController(text: s.stake.toStringAsFixed(2));
    var same = s.sameRange;
    double? num(TextEditingController c) =>
        double.tryParse(c.text.replaceAll(',', '.').trim());
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Odds rule and stake'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: lo,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: 'From'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: hi,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: 'To'),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: same,
                  onChanged: (v) => set(() => same = v),
                  title: const Text('Same rule for me too'),
                  subtitle: const Text('Off: only Ronin and Atlas'),
                ),
                TextField(
                  controller: rm,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Highest odds of one Rocket bet',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: st,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Stake per slip (\$)',
                    helperText: 'Singles: this stake on each bet',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final a = num(lo), b = num(hi), r = num(rm), k = num(st);
    if (a != null && b != null && a >= 1.01 && b > a) {
      s.agentLo = a;
      s.agentHi = b;
    }
    if (r != null && r >= 1.5) s.rocketMax = r;
    if (k != null && k > 0) s.stake = k;
    s.sameRange = same;
    app.changed();
  }

  List<Widget> _roninStatus() {
    final key = app.settings.deepseekKey.isNotEmpty;
    final info = app.roninInfo;
    return [
      if (!key)
        InfoBox(
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Ronin needs your DeepSeek key. Add it in Settings.',
                ),
              ),
              TextButton(
                onPressed: () => openSettings(context),
                child: const Text('Settings'),
              ),
            ],
          ),
        ),
      if (info != null) InfoBox(color: Colors.red, child: Text(info)),
      if (key)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OutlinedButton.icon(
            key: const Key('ronin:ask'),
            onPressed: app.roninBusy
                ? null
                : () => app.roninDecide(force: true),
            icon: app.roninBusy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            label: Text(
              app.roninBusy
                  ? 'Ronin is thinking…'
                  : 'Ask Ronin again (open slips only)',
            ),
          ),
        ),
    ];
  }

  /// Add a bet to one of your slips: choose a match, then a bet.
  Future<void> _addBet(String kind) async {
    final list = app.matchesOn(day).where((r) => !r.fx.started).toList();
    final r = await showModalBottomSheet<MatchRecord>(
      context: context,
      showDragHandle: true,
      backgroundColor: card,
      builder: (c) => ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Choose a match',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No match left to bet on this day.'),
            ),
          for (final r in list)
            ListTile(
              key: Key('pickmatch:${r.fx.id}'),
              title: Text('${r.fx.home} – ${r.fx.away}'),
              subtitle: Text('${fmtTime(r.fx.kickoff)} · ${r.fx.compName}'),
              onTap: () => Navigator.pop(c, r),
            ),
        ],
      ),
    );
    if (r == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: card,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        builder: (c, sc) => MarketPicker(
          controller: sc,
          r: r,
          onPick: (m) {
            app.addToSlip(kind, day, r, m.id);
            Navigator.pop(c);
          },
        ),
      ),
    );
  }
}

/// Every bet of a match, grouped like in the betting app.
class MarketPicker extends StatelessWidget {
  final ScrollController? controller;
  final MatchRecord r;
  final void Function(Market) onPick;
  const MarketPicker({
    super.key,
    this.controller,
    required this.r,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final p = app.predictionFor(r);
    final prices = app.pricesOf(r);
    final s = app.settings;
    final (lo, hi) = s.sameRange ? (s.agentLo, s.agentHi) : (s.lo, s.hi);
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
      children: [
        Text(
          '${r.fx.home} – ${r.fx.away}',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        Text(
          'Tap a bet to add it. Odds outside ${lo.toStringAsFixed(2)}–${hi.toStringAsFixed(2)} are grey. ≈ = no bookmaker odds yet.',
          style: const TextStyle(fontSize: 12.5, color: Colors.white54),
        ),
        for (final sec in p.sections) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 0, 6),
            child: Text(
              sec.title.toUpperCase(),
              style: const TextStyle(
                color: hot,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                letterSpacing: 0.8,
              ),
            ),
          ),
          for (final row in sec.rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  for (int i = 0; i < row.length; i++) ...[
                    if (i > 0) const SizedBox(width: 7),
                    Expanded(child: _pill(row[i], prices[row[i].id], lo, hi)),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _pill(Market m, double? price, double lo, double hi) {
    final o = price ?? m.fairOdds;
    final out = o < lo || o > hi;
    return Opacity(
      opacity: out ? 0.4 : 1,
      child: Material(
        color: card2,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: Key('opt:${m.id}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => onPick(m),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      m.short,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ),
                  Text(
                    price == null
                        ? '≈${m.fairOdds.toStringAsFixed(2)}'
                        : price.toStringAsFixed(2),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: pitch,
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
}

/// One slip: its bets, total odds, chance, stake and money result.
class SlipCard extends StatelessWidget {
  final Combo? slip;
  final String who, kind;
  final VoidCallback? onAdd;
  const SlipCard({
    super.key,
    required this.slip,
    required this.who,
    required this.kind,
    this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, title, sub) = slipNames[kind]!;
    final c = slip;
    final legs = c?.legs ?? const <ComboLeg>[];
    final locked = app.slipLocked(c);
    final profit = c?.profit;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(icon, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        sub,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white54,
                        ),
                      ),
                    ],
                  ),
                ),
                if (profit != null)
                  _tag(
                    money(profit),
                    profit >= 0 ? Colors.greenAccent : Colors.redAccent,
                  )
                else if (locked)
                  _tag('Playing', hot),
              ],
            ),
            if (legs.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  who == 'you'
                      ? 'No bet yet.'
                      : (who == 'ronin'
                            ? 'Ronin has no slip here yet.'
                            : 'Atlas found nothing good enough today.'),
                  style: const TextStyle(color: Colors.white54),
                ),
              ),
            for (final l in legs) _leg(l, c!, locked),
            if (legs.isNotEmpty) ..._totals(c!),
            if (c?.note != null && c!.note!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '💬 ${c.note}',
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
              ),
            if (onAdd != null && !locked)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  key: Key('add:$kind'),
                  onPressed: kind == 'singles' && legs.length >= 5
                      ? null
                      : onAdd,
                  icon: const Icon(Icons.add),
                  label: Text(kind == 'singles' ? 'Add a single' : 'Add a bet'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      t,
      style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 13),
    ),
  );

  Widget _leg(ComboLeg l, Combo c, bool locked) {
    final started = app.records[l.matchId]?.fx.started ?? true;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${l.matchName} · ${pct(l.prob)}',
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
              ],
            ),
          ),
          Text(
            l.odds == null
                ? '≈${Combo.legOdds(l).toStringAsFixed(2)}'
                : l.odds!.toStringAsFixed(2),
            style: const TextStyle(fontWeight: FontWeight.w800, color: pitch),
          ),
          const SizedBox(width: 6),
          if (l.won != null)
            wonIcon(l.won)
          else if (who == 'you' && !started)
            IconButton(
              key: Key('del:${l.matchId}:${l.marketId}'),
              visualDensity: VisualDensity.compact,
              onPressed: () => app.removeFromSlip(c, l),
              icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
            ),
        ],
      ),
    );
  }

  List<Widget> _totals(Combo c) {
    final st = c.stake;
    Widget box(String a, String b) => Expanded(
      child: Column(
        children: [
          Text(
            b,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          Text(a, style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      ),
    );
    if (c.singles) {
      final ret = c.legs.fold(0.0, (s, l) => s + st * Combo.legOdds(l));
      final exp = c.legs.fold(
        0.0,
        (s, l) => s + st * (l.prob * Combo.legOdds(l) - 1),
      );
      return [
        const Divider(height: 22),
        Row(
          children: [
            box('Staked', money(st * c.legs.length, sign: false)),
            box('If all win', money(ret, sign: false)),
            box('Expected', money(exp)),
          ],
        ),
      ];
    }
    final o = c.totalOdds, p = c.prob;
    return [
      const Divider(height: 22),
      Row(
        children: [
          box('Total odds', o.toStringAsFixed(o < 10 ? 2 : 1)),
          box('Chance', pct(p)),
          box(
            'Stake ${money(st, sign: false)} wins',
            money(st * o, sign: false),
          ),
        ],
      ),
      if (kind == 'rocket' && o < 10)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            '⚠ Total odds under 10: add a bet.',
            style: TextStyle(color: hot, fontSize: 13),
          ),
        ),
      if (c.legs.any((l) => l.odds == null))
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            '≈ Some odds are estimated: no bookmaker price yet.',
            style: TextStyle(fontSize: 12, color: Colors.white54),
          ),
        ),
    ];
  }
}
