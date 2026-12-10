import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final fk = TextEditingController(text: app.settings.footballKey);
  late final dk = TextEditingController(text: app.settings.deepseekKey);
  late final ok = TextEditingController(text: app.settings.oddsKey);
  late final ak = TextEditingController(text: app.settings.afKey);
  late String bk = app.settings.bookmaker;
  late final lo = TextEditingController(
    text: app.settings.lo.toStringAsFixed(2),
  );
  late final hi = TextEditingController(
    text: app.settings.hi.toStringAsFixed(2),
  );
  bool show = false;

  @override
  void dispose() {
    for (final c in [fk, dk, ok, ak, lo, hi]) {
      c.dispose();
    }
    super.dispose();
  }

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  void _saveKeys() {
    app.settings.footballKey = fk.text.trim();
    app.settings.deepseekKey = dk.text.trim();
    final newOdds = ok.text.trim() != app.settings.oddsKey;
    app.settings.oddsKey = ok.text.trim();
    final newAf = ak.text.trim() != app.settings.afKey;
    app.settings.afKey = ak.text.trim();
    if (newAf) app.afSeasonOk = null;
    final b = bk;
    if (b != app.settings.bookmaker) {
      app.settings.bookmaker = b;
      for (final r in app.records.values) {
        if (!r.fx.started) r.quotes.clear();
      }
      app.oddsTime = null;
    }
    if (newOdds) app.oddsTime = null;
    app.changed();
    FocusScope.of(context).unfocus();
    _msg('Keys saved on this phone.');
    app.refresh(force: true);
    if (newAf && app.settings.afKey.isNotEmpty) app.testApiFootball();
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

  Widget _afBox(TextStyle hint) {
    final s = app.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'API-Football',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          s.afKey.isEmpty
              ? 'No key yet. With it: missing players, top scorers and the old-season study in the Odds Lab.'
              : '${app.afInfo ?? 'Not tested yet.'}${app.afLimit == null ? '' : ' ${app.afLeft} of ${app.afLimit} requests left today.'}',
        ),
        if (app.afLog.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            key: const Key('af:log'),
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              app.afLog.join('\n'),
              style: const TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'The free plan has 100 requests a day. The app uses about 5 a day, and about 21 once for the study.',
          style: hint,
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: s.afKey.isEmpty || app.afBusy
              ? null
              : () => app.testApiFootball(),
          icon: app.afBusy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.science_outlined),
          label: const Text('Test the key'),
        ),
      ],
    );
  }

  Widget _oddsBox(TextStyle hint) {
    final s = app.settings;
    final left = app.oddsLimit == null
        ? null
        : app.oddsLimit! - (app.oddsUsed ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Bookmaker odds',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          s.oddsKey.isEmpty
              ? 'No odds key yet. Without it the app uses fair odds (≈), from its own numbers.'
              : '${s.bookmaker} odds. ${left == null ? '' : '$left of ${app.oddsLimit} free requests left this month. '}'
                    '${app.oddsTime == null ? 'Not loaded yet.' : 'Last update: ${app.oddsTime!.hour.toString().padLeft(2, '0')}:${app.oddsTime!.minute.toString().padLeft(2, '0')} on ${app.oddsTime!.day}/${app.oddsTime!.month}.'}',
        ),
        if (app.oddsInfo != null) Text(app.oddsInfo!, style: hint),
        if (app.oddsLog.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            key: const Key('odds:log'),
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              app.oddsLog.join('\n'),
              style: const TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: app.oddsLog.join('\n')));
              _msg('Odds check copied. It has no key inside.');
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy odds check'),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'Odds update by themselves every 8 hours (about 2 requests each time). The free plan has 250 requests a month.',
          style: hint,
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: s.oddsKey.isEmpty || app.oddsLoading
              ? null
              : () => app.refreshOdds(force: true),
          icon: app.oddsLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
          label: const Text('Update odds now'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = TextStyle(fontSize: 13, color: Theme.of(context).hintColor);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          Row(
            children: [
              const AppLogo(size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Match Predictor · version $appVersion',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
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
          const SizedBox(height: 8),
          TextField(
            controller: ok,
            obscureText: !show,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Odds key (oddspapi.io)',
            ),
          ),
          TextButton(
            onPressed: () => launchUrl(
              Uri.parse('https://oddspapi.io'),
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Get a free odds key'),
          ),
          DropdownButtonFormField<String>(
            key: const Key('bookmaker'),
            initialValue: bookmakers.contains(bk) ? bk : '1xbet',
            decoration: const InputDecoration(labelText: 'Bookmaker'),
            items: [
              for (final b in bookmakers)
                DropdownMenuItem(value: b, child: Text(b)),
            ],
            onChanged: (v) => setState(() => bk = v ?? '1xbet'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: ak,
            obscureText: !show,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'API-Football key (api-football.com)',
            ),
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
          ListenableBuilder(
            listenable: app,
            builder: (context, _) => _oddsBox(hint),
          ),
          const SizedBox(height: 24),
          ListenableBuilder(
            listenable: app,
            builder: (context, _) => _afBox(hint),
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
          Text('My bets use only picks with odds in this range.', style: hint),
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
            'Match data: football-data.org and API-Football. Cups: ESPN. Odds: OddsPapi. News: BBC Sport, ESPN, Sky Sports, The Guardian. Chat: DeepSeek (only Utayac). The agent is free: it uses math only.',
            style: hint,
          ),
        ],
      ),
    );
  }
}
