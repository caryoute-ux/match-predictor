import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// Chat with Utayac, the assistant that works with the agent.
class UtayacScreen extends StatefulWidget {
  const UtayacScreen({super.key});
  @override
  State<UtayacScreen> createState() => _UtayacScreenState();
}

class _UtayacScreenState extends State<UtayacScreen> {
  final input = TextEditingController();
  final scroll = ScrollController();

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _send([String? text]) {
    final t = (text ?? input.text).trim();
    if (t.isEmpty) return;
    input.clear();
    app.sendGeneral(t).then((_) => _down());
    _down();
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroll.hasClients) {
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final noKey = app.settings.deepseekKey.isEmpty;
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 72,
            title: const Row(
              children: [
                UtayacAvatar(size: 46),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Utayac',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Your football assistant. Works with the agent.',
                        maxLines: 2,
                        style: TextStyle(fontSize: 12.5, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [settingsButton(context)],
          ),
          body: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  children: [
                    if (noKey)
                      InfoBox(
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Utayac needs your DeepSeek key. Add it in Settings.',
                              ),
                            ),
                            TextButton(
                              onPressed: () => openSettings(context),
                              child: const Text('Settings'),
                            ),
                          ],
                        ),
                      ),
                    if (app.general.isEmpty)
                      const Hint(
                        'Tell Utayac what you know (an injury, a line-up, a feeling) or ask anything. When you tell it a fact, it first checks it in the news. If it is true, Utayac tells the agent, and the agent can change its bet. If not, it keeps it as your opinion.',
                      ),
                    for (final m in app.general) _bubble(m),
                    if (app.generalThinking)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Row(
                          children: [
                            UtayacAvatar(size: 24),
                            SizedBox(width: 8),
                            Text('Utayac is checking…'),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final q in const [
                      'Any new injuries today?',
                      'Why did the agent choose its bets?',
                      'Is my combo good?',
                      'Which game today is dangerous?',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(q),
                          onPressed: noKey || app.generalThinking
                              ? null
                              : () => _send(q),
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('utayac:input'),
                          controller: input,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Tell Utayac what you know, or ask…',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: noKey || app.generalThinking ? null : _send,
                        child: const Text('Send'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _bubble(ChatMsg m) {
    final me = m.role == 'user';
    var text = m.text;
    Widget? head;
    if (!me && text.startsWith('§')) {
      final nl = text.indexOf('\n');
      final line = nl < 0 ? text : text.substring(0, nl);
      text = nl < 0 ? '' : text.substring(nl + 1);
      final ok = line.startsWith('§c');
      final why = line.length > 3 ? line.substring(3).trim() : '';
      head = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          ok
              ? '✓ Checked${why.isEmpty ? '' : ' · $why'}'
              : '✗ Not confirmed${why.isEmpty ? '' : ' · $why'}',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: ok ? pitch : hot,
          ),
        ),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: me
              ? pitch
              : (dark ? const Color(0xFF1E2622) : const Color(0xFFF1F3F1)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ?head,
            SelectableText(
              text,
              style: TextStyle(color: me ? Colors.white : null, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}
