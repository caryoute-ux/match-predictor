import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../markets.dart';
import '../model.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// Challenge: Ronin, Atlas and you. Profit in real money, the state of each
/// player, its own mistakes and the lessons they share.
class ChallengeScreen extends StatefulWidget {
  const ChallengeScreen({super.key});
  @override
  State<ChallengeScreen> createState() => _ChallengeScreenState();
}

class _ChallengeScreenState extends State<ChallengeScreen> {
  String who = 'ronin';
  int? days = 7; // null = all time

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final rows = {
          for (final p in AppState.players) p: app.money(p, days: days),
        };
        final best = rows.entries.reduce(
          (a, b) => b.value.$1 > a.value.$1 ? b : a,
        );
        final anyDone = rows.values.any((x) => x.$4 > 0);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Challenge'),
            actions: [settingsButton(context)],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 7, label: Text('7 days')),
                  ButtonSegment(value: 30, label: Text('30 days')),
                  ButtonSegment(value: 0, label: Text('All')),
                ],
                selected: {days ?? 0},
                showSelectedIcon: false,
                onSelectionChanged: (v) =>
                    setState(() => days = v.first == 0 ? null : v.first),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final p in AppState.players)
                    Expanded(
                      child: _big(
                        p,
                        rows[p]!,
                        anyDone && best.key == p && best.value.$1 > 0,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const Hint(
                'Real money: each slip has your stake. A combo pays stake × (odds − 1) or loses the stake. Singles count each bet alone.',
              ),
              _scoreboard(),
              _headToHead(),
              const Heading('Each player'),
              Row(
                children: [
                  for (final p in AppState.players)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                          key: Key('state:$p'),
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              players[p]!,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          selected: who == p,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => who = p),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _state(),
              _mistakes(),
              _shared(),
              _cost(),
            ],
          ),
        );
      },
    );
  }

  Widget _big(String p, (double, double, int, int) m, bool lead) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 3),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: lead ? pitch : line, width: lead ? 1.6 : 1),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      child: Column(
        children: [
          Text(
            '${players[p]}${lead ? ' 👑' : ''}',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: playerColor(p),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            child: Text(
              money(m.$1),
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: m.$1 > 0
                    ? Colors.greenAccent
                    : (m.$1 < 0 ? Colors.redAccent : Colors.white),
              ),
            ),
          ),
          Text(
            m.$4 == 0
                ? 'no result yet'
                : 'staked ${money(m.$2, sign: false)} · ${m.$3}/${m.$4} won',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
        ],
      ),
    ),
  );

  Widget _scoreboard() {
    String cell(String p, String k) {
      final m = app.money(p, kind: k, days: days);
      return m.$4 == 0 ? '–' : '${m.$3}/${m.$4}\n${money(m.$1)}';
    }

    return Card(
      margin: const EdgeInsets.only(top: 6, bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Scoreboard by slip',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Table(
              columnWidths: const {0: FlexColumnWidth(1.3)},
              children: [
                TableRow(
                  children: [
                    const Text(
                      'Player',
                      style: TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                    for (final k in AppState.slipKinds)
                      Text(slipNames[k]!.$1, textAlign: TextAlign.center),
                  ],
                ),
                for (final p in AppState.players)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          players[p]!,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: playerColor(p),
                          ),
                        ),
                      ),
                      for (final k in AppState.slipKinds)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            cell(p, k),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Today's matches where at least two players chose a bet.
  Widget _headToHead() {
    final byMatch = <int, Map<String, ComboLeg>>{};
    for (final c in app.slips.where((c) => c.day == app.dayKey(0))) {
      for (final l in c.legs) {
        byMatch.putIfAbsent(l.matchId, () => {})[c.who] ??= l;
      }
    }
    final rows = byMatch.entries.where((e) => e.value.length >= 2).take(4);
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Today head to head',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            for (final e in rows) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(
                  e.value.values.first.matchName,
                  style: const TextStyle(color: hot, fontSize: 13),
                ),
              ),
              for (final p in AppState.players)
                Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(
                        players[p]!,
                        style: TextStyle(
                          color: playerColor(p),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        e.value[p]?.label ?? 'No pick',
                        style: TextStyle(
                          fontSize: 13,
                          color: e.value[p] == null ? Colors.white38 : null,
                        ),
                      ),
                    ),
                    if (e.value[p] != null)
                      Text(
                        Combo.legOdds(e.value[p]!).toStringAsFixed(2),
                        style: const TextStyle(fontSize: 13, color: pitch),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _state() {
    final (said, won, n) = app.honesty(who);
    final f = app.form(who);
    String cal;
    if (n < 10) {
      cal = 'Needs 10 finished bets ($n now)';
    } else if (who == 'you') {
      cal = 'Won ${pct(won)} of your bets';
    } else {
      final gap = ((said - won) * 100).round();
      cal = gap.abs() <= 3
          ? 'Honest: says what really happens'
          : (gap > 0
                ? 'Too sure by $gap points'
                : 'Too careful by ${-gap} points');
    }
    final gaps = app.typeGap(who).entries.where((e) => e.value.$1 >= 5).toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    Widget bar(String l, double v, Color c) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(l, style: const TextStyle(fontSize: 13))),
              Text(pct(v), style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: v,
              minHeight: 7,
              color: c,
              backgroundColor: card2,
            ),
          ),
        ],
      ),
    );
    return Card(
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
                    'State of ${players[who]}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  f.map((w) => w ? 'W' : 'L').join(' '),
                  style: const TextStyle(
                    color: hot,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            if (n > 0 && who != 'you')
              bar('Said it would win', said, Colors.white38),
            if (n > 0) bar('Really won', won, playerColor(who)),
            const SizedBox(height: 8),
            Text('Honesty check: $cal', style: const TextStyle(fontSize: 13)),
            if (gaps.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Best type: ${gaps.first.key} (${signedPct(gaps.first.value.$2)} vs expected)',
                style: const TextStyle(fontSize: 13, color: Colors.greenAccent),
              ),
              if (gaps.length > 1)
                Text(
                  'Worst type: ${gaps.last.key} (${signedPct(gaps.last.value.$2)} vs expected)',
                  style: const TextStyle(fontSize: 13, color: Colors.redAccent),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _mistakes() {
    final lost = app
        .settledLegs(who)
        .where((x) => x.$2.won == false)
        .toList()
        .reversed
        .take(5)
        .toList();
    final corr = app.corrections(who);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Learning from its own mistakes',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            if (lost.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'No lost bet yet.',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            for (final (c, l) in lost) ...[
              const Divider(height: 18),
              Text(
                '✗ ${l.matchName}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                '${slipNames[c.kind]?.$1 ?? ''} ${l.label} · ${Combo.legOdds(l).toStringAsFixed(2)} · said ${pct(l.prob)}',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
              Text(
                'Why: ${app.whyLost(l)}',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
              Text(
                '↳ ${app.fixFor(app.whyLost(l))}',
                style: const TextStyle(fontSize: 13, color: hot),
              ),
            ],
            if (corr.isNotEmpty && who != 'you') ...[
              const Divider(height: 18),
              const Text(
                'Corrections in use (15 bets or more of a type)',
                style: TextStyle(fontSize: 13, color: Colors.white54),
              ),
              for (final e in corr.entries)
                Text(
                  '${e.key}: ${signedPct(e.value)} on its chance',
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _shared() {
    final all = app.typeGap(null).entries.where((e) => e.value.$1 >= 8).toList()
      ..sort((a, b) => b.value.$2.abs().compareTo(a.value.$2.abs()));
    final others = [
      for (final p in AppState.players)
        if (p != who)
          ...app
              .settledLegs(p)
              .where((x) => x.$2.won == false)
              .toList()
              .reversed
              .take(2)
              .map((x) => (p, x.$2)),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '🔁 Shared lessons',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            Text(
              '${players[who]} also learns from the others. Only lessons are shared, never the picks.',
              style: const TextStyle(fontSize: 12.5, color: Colors.white54),
            ),
            if (others.isEmpty && all.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'No lessons yet: they come with finished bets.',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            for (final (p, l) in others) ...[
              const Divider(height: 18),
              Text(
                '${players[p]}\'s mistake: ${l.label} (${l.matchName})',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '↳ ${app.fixFor(app.whyLost(l))}',
                style: const TextStyle(fontSize: 13, color: hot),
              ),
            ],
            if (all.isNotEmpty) ...[
              const Divider(height: 18),
              const Text(
                'All three players together',
                style: TextStyle(fontSize: 13, color: Colors.white54),
              ),
              for (final e in all.take(4))
                Text(
                  '${e.key}: ${e.value.$1} bets, ${signedPct(e.value.$2)} vs expected',
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cost() => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Cost this month',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(child: Text('Ronin (DeepSeek), about')),
              Text('\$${app.roninCost.toStringAsFixed(2)}'),
            ],
          ),
          const Row(
            children: [
              Expanded(child: Text('Atlas (math)')),
              Text('free'),
            ],
          ),
        ],
      ),
    ),
  );
}
