import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// Notes: short info for the agents (injuries, line-ups, rotation...).
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});
  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  MatchRecord? match;
  final text = TextEditingController();

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final open = [
          for (final d in [0, 1, 2]) ...app.matchesOn(d),
        ].where((r) => !r.fx.started).toList();
        final notes =
            app.records.values
                .where(
                  (r) =>
                      r.note.isNotEmpty &&
                      DateTime.now().difference(r.fx.kickoff).inDays < 2,
                )
                .toList()
              ..sort((a, b) => a.fx.kickoff.compareTo(b.fx.kickoff));
        return Scaffold(
          appBar: AppBar(
            title: const Text('Notes'),
            actions: [settingsButton(context)],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        '📝 Note for the agents',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'Short info only: injuries, line-ups, rotation, weather. The app checks it in the news. Ronin reads every note; a checked missing player also changes the numbers.',
                        style: TextStyle(fontSize: 12.5, color: Colors.white54),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        key: const Key('note:match'),
                        initialValue: open.any((r) => r.fx.id == match?.fx.id)
                            ? match!.fx.id
                            : null,
                        isExpanded: true,
                        hint: const Text('Pick a match'),
                        items: [
                          for (final r in open)
                            DropdownMenuItem(
                              value: r.fx.id,
                              child: Text(
                                '${r.fx.home} – ${r.fx.away}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (id) =>
                            setState(() => match = app.records[id]),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('note:text'),
                        controller: text,
                        maxLines: 3,
                        maxLength: 200,
                        decoration: const InputDecoration(
                          hintText: 'e.g. Mbappé out, flu',
                        ),
                      ),
                      FilledButton(
                        key: const Key('note:send'),
                        onPressed: match == null
                            ? null
                            : () {
                                app.setNote(match!, text.text);
                                text.clear();
                                FocusScope.of(context).unfocus();
                              },
                        child: const Text('Send to the agents'),
                      ),
                    ],
                  ),
                ),
              ),
              const Heading('Your notes'),
              if (notes.isEmpty) const Hint('No note yet.'),
              for (final r in notes) _note(r),
            ],
          ),
        );
      },
    );
  }

  Widget _note(MatchRecord r) {
    final ok = r.noteOk == true;
    final missing = app.noteFactor(r, true) < 1 || app.noteFactor(r, false) < 1;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${r.fx.home} – ${r.fx.away}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  ok ? '✓ Checked' : '? Not confirmed',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ok ? Colors.greenAccent : hot,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: r.fx.started ? null : () => app.setNote(r, ''),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            Text('"${r.note}"'),
            const SizedBox(height: 4),
            Text(
              ok
                  ? (missing
                        ? '↳ Found in the news. The team\'s goals are lowered by 10%, and Ronin reads it.'
                        : '↳ Found in the news. Ronin reads it.')
                  : '↳ Not found in the news yet. Ronin reads it as a warning only; the numbers do not change.',
              style: const TextStyle(fontSize: 12.5, color: hot),
            ),
          ],
        ),
      ),
    );
  }
}
