import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../store.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final fk = TextEditingController(text: app.settings.footballKey);
  late final dk = TextEditingController(text: app.settings.deepseekKey);
  late final lo = TextEditingController(
    text: app.settings.lo.toStringAsFixed(2),
  );
  late final hi = TextEditingController(
    text: app.settings.hi.toStringAsFixed(2),
  );
  bool show = false;

  @override
  void dispose() {
    for (final c in [fk, dk, lo, hi]) {
      c.dispose();
    }
    super.dispose();
  }

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  void _saveKeys() {
    app.settings.footballKey = fk.text.trim();
    app.settings.deepseekKey = dk.text.trim();
    app.changed();
    FocusScope.of(context).unfocus();
    _msg('Keys saved on this phone.');
    app.refresh(force: true);
  }

  void _saveRange() {
    final l = double.tryParse(lo.text.replaceAll(',', '.'));
    final h = double.tryParse(hi.text.replaceAll(',', '.'));
    if (l == null || h == null || l <= 1 || h <= l) {
      _msg('Odds range is not valid. Example: 1.20 to 2.20.');
      return;
    }
    app.settings.lo = l;
    app.settings.hi = h;
    app.recomputeOpen();
    FocusScope.of(context).unfocus();
    _msg('Odds range saved. App bets updated.');
  }

  Future<void> _restore() async {
    final data = await Clipboard.getData('text/plain');
    final t = data?.text ?? '';
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore backup?'),
        content: const Text(
          'This reads the backup you copied. Matches with the same id are replaced.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      app.importJson(t);
      _msg('Backup restored.');
    } catch (_) {
      _msg('The copied text is not a backup from this app.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final hint = TextStyle(fontSize: 13, color: Theme.of(context).hintColor);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          const Text(
            'Keys',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: fk,
            obscureText: !show,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Football data key (football-data.org)',
            ),
          ),
          TextButton(
            onPressed: () => launchUrl(
              Uri.parse('https://www.football-data.org/client/register'),
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Get a free key'),
          ),
          TextField(
            controller: dk,
            obscureText: !show,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'DeepSeek API key'),
          ),
          Row(
            children: [
              Checkbox(
                value: show,
                onChanged: (v) => setState(() => show = v!),
              ),
              const Expanded(child: Text('Show keys')),
              FilledButton(
                onPressed: _saveKeys,
                child: const Text('Save keys'),
              ),
            ],
          ),
          Text(
            'Keys stay only on this phone. They are never in the backup.',
            style: hint,
          ),
          const SizedBox(height: 24),
          const Text(
            'Your odds range',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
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
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: hi,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'To'),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: _saveRange, child: const Text('Save')),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'The app bets use only picks with fair odds in this range.',
            style: hint,
          ),
          const SizedBox(height: 24),
          const Text(
            'Leagues',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          ListenableBuilder(
            listenable: app,
            builder: (context, _) => Column(
              children: [
                for (final e in leagueCodes.entries)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(e.value),
                    value: app.settings.leagues[e.key] ?? true,
                    onChanged: (v) {
                      app.settings.leagues[e.key] = v;
                      app.changed();
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Backup',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'Copy your history, then paste it somewhere safe (for example in a note or an email to yourself). To restore, copy that text again and tap Restore.',
            style: hint,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: app.backupJson()),
                    );
                    _msg('History copied. Paste it somewhere safe.');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy history'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _restore,
                  icon: const Icon(Icons.restore),
                  label: const Text('Restore'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'Match data: football-data.org. News: BBC Sport, ESPN, Sky Sports, The Guardian. AI: DeepSeek.',
            style: hint,
          ),
        ],
      ),
    );
  }
}
