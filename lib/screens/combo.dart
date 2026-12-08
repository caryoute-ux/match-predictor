import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class ComboScreen extends StatefulWidget {
  const ComboScreen({super.key});
  @override
  State<ComboScreen> createState() => _ComboScreenState();
}

class _ComboScreenState extends State<ComboScreen> {
  Set<int>? chosen;
  bool touched = false;
  final odds = TextEditingController();

  @override
  void dispose() {
    odds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final cands = <(MatchRecord, Market)>[];
        for (final r in [...app.matchesOn(0), ...app.matchesOn(1)]) {
          if (r.fx.started) continue;
          final m = comboPick(app.predictionFor(r));
          if (m != null) cands.add((r, m));
        }
        if (chosen == null || (!touched && chosen!.isEmpty)) {
          chosen = ([...cands]..sort((a, b) => b.$2.p.compareTo(a.$2.p)))
              .take(3)
              .map((c) => c.$1.fx.id)
              .toSet();
        }
        chosen!.removeWhere((id) => !cands.any((c) => c.$1.fx.id == id));
        final legs = cands.where((c) => chosen!.contains(c.$1.fx.id)).toList();
        final prob = legs.fold(1.0, (s, c) => s * c.$2.p);
        return Scaffold(
          appBar: AppBar(title: const Text('Combo')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Text(
                'Only the safest pick from each match. One pick per match.',
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _big(
                      context,
                      legs.isEmpty ? '–' : pct(prob),
                      'chance to win',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _big(
                      context,
                      legs.isEmpty ? '–' : (1 / prob).toStringAsFixed(2),
                      'fair odds',
                    ),
                  ),
                ],
              ),
              if (legs.length > 3)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: hot),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Careful: ${legs.length} picks. Each pick you add lowers the chance a lot. 3 picks is usually the best balance.',
                  ),
                ),
              const SizedBox(height: 8),
              if (cands.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No safe picks in the matches that have not started yet.',
                  ),
                ),
              for (final (r, m) in cands)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: chosen!.contains(r.fx.id),
                  onChanged: (v) => setState(() {
                    touched = true;
                    v! ? chosen!.add(r.fx.id) : chosen!.remove(r.fx.id);
                  }),
                  title: Text(
                    '${r.fx.home} – ${r.fx.away}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${m.label}\n${fmtDate(r.fx.kickoff)} ${fmtTime(r.fx.kickoff)} · ${pct(m.p)} · fair odds ${m.fairOdds.toStringAsFixed(2)}',
                  ),
                  isThreeLine: true,
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: TextField(
                      controller: odds,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Combo odds you got',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: legs.isEmpty
                          ? null
                          : () {
                              app.combos.insert(
                                0,
                                Combo(
                                  DateTime.now(),
                                  [
                                    for (final (r, m) in legs)
                                      ComboLeg(
                                        r.fx.id,
                                        m.id,
                                        m.label,
                                        '${r.fx.home} – ${r.fx.away}',
                                        m.p,
                                      ),
                                  ],
                                  odds: double.tryParse(
                                    odds.text.replaceAll(',', '.'),
                                  ),
                                ),
                              );
                              odds.clear();
                              app.changed();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Combo saved. It is checked after the matches.',
                                  ),
                                ),
                              );
                            },
                      child: const Text('Save combo'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (app.combos.isNotEmpty)
                const Text(
                  'Your combos',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              for (final c in app.combos.take(30)) _saved(context, c),
            ],
          ),
        );
      },
    );
  }

  Widget _big(BuildContext context, String n, String label) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n,
            style: const TextStyle(fontSize: 38, fontWeight: FontWeight.bold),
          ),
          Text(label),
        ],
      ),
    ),
  );

  Widget _saved(BuildContext context, Combo c) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              wonIcon(c.won),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${fmtDate(c.created.toUtc())} · ${c.legs.length} picks · ${pct(c.prob)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              OddsBox(c.odds ?? 1 / c.prob),
            ],
          ),
          for (final l in c.legs)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  wonIcon(l.won),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${l.matchName}: ${l.label}',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
