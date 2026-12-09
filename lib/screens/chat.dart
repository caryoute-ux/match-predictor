import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class ChatScreen extends StatefulWidget {
  final int? initialMatch;
  const ChatScreen({super.key, this.initialMatch});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  int? open; // null = list, -1 = general chat, else match id

  @override
  void initState() {
    super.initState();
    open = widget.initialMatch;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        if (open != null && open != -1 && app.records[open] == null) {
          open = null;
        }
        if (open == null) return _list(context);
        final r = open == -1 ? null : app.records[open];
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => open = null);
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => open = null),
              ),
              title: Text(
                r == null ? 'General chat' : '${r.fx.home} – ${r.fx.away}',
                style: const TextStyle(fontSize: 17),
              ),
            ),
            body: r == null
                ? const _GeneralChat()
                : _MatchChat(r, key: ValueKey(r.fx.id)),
          ),
        );
      },
    );
  }

  Widget _list(BuildContext context) {
    final up = [...app.matchesOn(0), ...app.matchesOn(1)];
    final talked =
        app.records.values
            .where((r) => r.chat.isNotEmpty && !up.contains(r))
            .toList()
          ..sort((a, b) => b.fx.kickoff.compareTo(a.fx.kickoff));
    final withBets = up
        .where((r) => r.hasUserBet || r.chat.isNotEmpty)
        .toList();
    final others = up.where((r) => !withBets.contains(r)).toList();
    Widget tile(MatchRecord r) => ListTile(
      title: Text('${r.fx.home} – ${r.fx.away}'),
      subtitle: Text(
        '${leagueCodes[r.fx.comp] ?? r.fx.compName} · ${fmtDate(r.fx.kickoff)} ${fmtTime(r.fx.kickoff)}'
        '${r.chat.isEmpty ? '' : ' · ${r.chat.length} messages'}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => setState(() => open = r.fx.id),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.forum_outlined),
            title: const Text('General chat'),
            subtitle: const Text('Ask about today, combos or your results'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => open = -1),
          ),
          if (withBets.isNotEmpty) _head(context, 'Your matches'),
          ...withBets.map(tile),
          if (others.isNotEmpty)
            _head(context, 'Other matches today and tomorrow'),
          ...others.map(tile),
          if (talked.isNotEmpty) _head(context, 'Older chats'),
          ...talked.map(tile),
        ],
      ),
    );
  }

  Widget _head(BuildContext context, String t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      t,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: Theme.of(context).hintColor,
      ),
    ),
  );
}

class ChatBubble extends StatelessWidget {
  final ChatMsg m;
  const ChatBubble(this.m, {super.key});
  @override
  Widget build(BuildContext context) {
    final me = m.role == 'user';
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.85,
        ),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: me
              ? pitch
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: SelectableText(
          m.text,
          style: TextStyle(
            color: me ? Colors.white : null,
            fontSize: 15,
            height: 1.4,
          ),
        ),
      ),
    );
  }
}

class ChatInput extends StatefulWidget {
  final bool busy;
  final String hint;
  final ValueChanged<String> onSend;
  const ChatInput({
    super.key,
    required this.busy,
    required this.hint,
    required this.onSend,
  });
  @override
  State<ChatInput> createState() => ChatInputState();
}

class ChatInputState extends State<ChatInput> {
  final c = TextEditingController();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _send() {
    if (widget.busy || c.text.trim().isEmpty) return;
    widget.onSend(c.text);
    c.clear();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: c,
          minLines: 1,
          maxLines: 4,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _send(),
          decoration: InputDecoration(hintText: widget.hint),
        ),
      ),
      const SizedBox(width: 8),
      widget.busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : IconButton.filled(onPressed: _send, icon: const Icon(Icons.send)),
    ],
  );
}

class _MatchChat extends StatefulWidget {
  final MatchRecord r;
  const _MatchChat(this.r, {super.key});
  @override
  State<_MatchChat> createState() => _MatchChatState();
}

class _MatchChatState extends State<_MatchChat> {
  @override
  void initState() {
    super.initState();
    if (widget.r.chat.isEmpty && app.settings.deepseekKey.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => app.sendChat(widget.r, null),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final busy = app.thinking.contains(r.fx.id);
    final bets = <(String, String, Bet)>[
      for (int i = 0; i < r.app.length; i++)
        ('app', i == 0 ? 'App: safest' : 'App: bigger odds', r.app[i]),
      for (final b in r.picks) ('you', 'Your pick', b),
      if (r.best != null) ('best', 'Best decision', r.best!),
    ];
    return Column(
      children: [
        Expanded(
          child: ListView(
            reverse: true,
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'How much do we agree?',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'From 1% (not at all) to 100% (fully). The AI updates its number after each answer.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                      for (final (role, label, b) in bets)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Tag(label, bg: roleColor(role)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      b.label,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              FixedScale(
                                'AI',
                                (b.aiAgree ?? (b.prob * 100).round()) / 100,
                              ),
                              SliderScale('You', b.myAgree, (v) {
                                b.myAgree = v;
                                app.changed();
                              }),
                            ],
                          ),
                        ),
                      if (bets.isEmpty)
                        const Text(
                          'No bets yet. Choose your bet on the match page.',
                        ),
                    ],
                  ),
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('AI is thinking…'),
                ),
              ...r.chat.reversed.map((m) => ChatBubble(m)),
              if (r.chat.isEmpty && !busy)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(
                        app.settings.deepseekKey.isEmpty
                            ? 'Add your DeepSeek key in Settings to chat.'
                            : 'The AI will give its bets, its reasons and the latest news.',
                      ),
                      const SizedBox(height: 8),
                      if (app.settings.deepseekKey.isNotEmpty)
                        FilledButton(
                          onPressed: () => app.sendChat(r, null),
                          child: const Text('Start'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: ChatInput(
              busy: busy,
              hint: 'Your reasons or your news',
              onSend: (t) => app.sendChat(r, t),
            ),
          ),
        ),
      ],
    );
  }
}

class _GeneralChat extends StatelessWidget {
  const _GeneralChat();
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            reverse: true,
            padding: const EdgeInsets.all(12),
            children: [
              if (app.generalThinking)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('AI is thinking…'),
                ),
              ...app.general.reversed.map((m) => ChatBubble(m)),
              if (app.general.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Ask about today\'s matches, combos or your results. Example: "Which games look safest today?"',
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: ChatInput(
              busy: app.generalThinking,
              hint: 'Ask the AI',
              onSend: app.sendGeneral,
            ),
          ),
        ),
      ],
    );
  }
}
