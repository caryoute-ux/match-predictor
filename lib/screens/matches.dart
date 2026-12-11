import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'team_page.dart';

class MatchesScreen extends StatefulWidget {
  const MatchesScreen({super.key});
  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

class _MatchesScreenState extends State<MatchesScreen> {
  int day = 0;
  String league = 'All';
  bool live = false;

  static bool isLive(MatchRecord r) =>
      r.fx.started &&
      !r.fx.finished &&
      r.fx.status != 'VOID' &&
      DateTime.now().toUtc().difference(r.fx.kickoff).inMinutes < 150;

  /// About the minute of play, from the kick-off time.
  static String minute(MatchRecord r) {
    final m = DateTime.now().toUtc().difference(r.fx.kickoff).inMinutes;
    if (m <= 45) return "${max(1, m)}'";
    if (m <= 60) return 'HT';
    return m - 15 >= 90 ? "90+'" : "${m - 15}'";
  }

  final cal = ScrollController(initialScrollOffset: 6 * 66.0);

  @override
  void dispose() {
    cal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final liveNow = app.records.values.where(isLive).toList()
          ..sort((a, b) => a.fx.kickoff.compareTo(b.fx.kickoff));
        if (liveNow.isEmpty) live = false;
        final all = live ? liveNow : app.matchesOn(day);
        final lgs = [
          'All',
          ...{for (final r in all) r.fx.comp},
        ];
        if (!lgs.contains(league)) league = 'All';
        final list = all
            .where((r) => league == 'All' || r.fx.comp == league)
            .toList();
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 12,
            title: const Row(
              children: [
                AppLogo(size: 32),
                SizedBox(width: 10),
                Text('Matches'),
              ],
            ),
            actions: [
              IconButton(
                onPressed: app.loading ? null : () => app.refresh(force: true),
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
              ),
              settingsButton(context),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(86),
              child: SizedBox(
                height: 86,
                child: ListView(
                  controller: cal,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                  children: [for (int d = -7; d <= 7; d++) _dayChip(d)],
                ),
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: () => app.refresh(force: true),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (app.loading) _loadingRow(),
                if (app.error != null)
                  InfoBox(color: Colors.red, child: Text(app.error!)),
                if (app.settings.footballKey.isEmpty)
                  InfoBox(
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Add your free football key in Settings to load the matches.',
                          ),
                        ),
                        TextButton(
                          onPressed: () => openSettings(context),
                          child: const Text('Settings'),
                        ),
                      ],
                    ),
                  ),
                Heading(live ? 'Live now' : dayName(day)),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          key: const Key('live'),
                          avatar: const Icon(
                            Icons.circle,
                            size: 10,
                            color: Colors.redAccent,
                          ),
                          label: Text('Live (${liveNow.length})'),
                          selected: live,
                          showCheckmark: false,
                          selectedColor: Colors.redAccent,
                          onSelected: liveNow.isEmpty
                              ? null
                              : (v) => setState(() => live = v),
                        ),
                      ),
                      if (lgs.length > 2)
                        for (final l in lgs)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                l == 'All' ? 'All' : (leagueCodes[l] ?? l),
                              ),
                              selected: league == l,
                              onSelected: (_) => setState(() => league = l),
                            ),
                          ),
                    ],
                  ),
                ),
                if (list.isEmpty && !app.loading)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Hint(
                      day < 0
                          ? 'No matches saved for this day. The app only knows days when it was open.'
                          : 'No matches in your leagues on this day.',
                    ),
                  ),
                ..._grouped(list),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _loadingRow() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(app.status, style: const TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );

  Widget _dayChip(int d) {
    final on = d == day;
    final date = DateTime.now().add(Duration(days: d));
    const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final has = app.matchesOn(d).isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? pitch : navyChip,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('day:$d'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => day = d),
          child: SizedBox(
            width: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  d == 0 ? 'Today' : w[date.weekday - 1],
                  style: TextStyle(
                    fontSize: 12,
                    color: on ? Colors.white : const Color(0xFF8EA3C8),
                  ),
                ),
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: has ? hot : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _grouped(List<MatchRecord> list) {
    final out = <Widget>[];
    String? last;
    for (final r in list) {
      if (r.fx.comp != last) {
        last = r.fx.comp;
        out.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 16, 0, 6),
            child: Text(
              r.fx.compName,
              style: TextStyle(fontWeight: FontWeight.w700, color: navyText),
            ),
          ),
        );
      }
      out.add(_card(r));
    }
    return out;
  }

  Widget _card(MatchRecord r) {
    final hint = Theme.of(context).hintColor;
    final finished = r.fx.finished;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: Key('match:${r.fx.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (c) => Theme(
              data: lightPage(c),
              child: TeamPage(matchId: r.fx.id),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      fmtTime(r.fx.kickoff),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${r.fx.home}\n${r.fx.away}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (isLive(r))
                    Column(
                      children: [
                        Text(
                          r.fx.ftH == null
                              ? '–\n–'
                              : '${r.fx.ftH}\n${r.fx.ftA}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            color: Colors.redAccent,
                          ),
                        ),
                        Text(
                          'LIVE ${minute(r)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.redAccent,
                          ),
                        ),
                      ],
                    )
                  else if (finished)
                    Text(
                      '${r.fx.ftH}\n${r.fx.ftA}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    )
                  else if (r.fx.started)
                    Text(
                      r.fx.status == 'VOID' ? 'No result' : 'Playing',
                      style: const TextStyle(color: hot),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (finished) ..._results(r) else ..._chances(r, hint),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _chances(MatchRecord r, Color hint) {
    final p = app.predictionFor(r);
    Widget seg(double v, Color c) => Expanded(
      flex: (v * 1000).round().clamp(1, 1000),
      child: Container(
        height: 8,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
    final small = TextStyle(fontSize: 13.5, color: hint);
    const bold = TextStyle(fontWeight: FontWeight.w700);
    return [
      Row(
        children: [
          seg(p.home, ourPurple),
          seg(p.draw, Colors.grey.shade400),
          seg(p.away, faint),
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: '${shortName(r.fx.home)} ',
                style: small,
                children: [TextSpan(text: pct(p.home), style: bold)],
              ),
            ),
          ),
          Text.rich(
            TextSpan(
              text: 'Draw ',
              style: small,
              children: [TextSpan(text: pct(p.draw), style: bold)],
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: '${shortName(r.fx.away)} ',
                style: small,
                children: [TextSpan(text: pct(p.away), style: bold)],
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
      const Divider(height: 20),
      Row(
        children: [
          const Expanded(child: Text('Both teams to score')),
          Text(
            pct(p.btts),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ];
  }

  List<Widget> _results(MatchRecord r) {
    Widget line(String who, Bet b, [String? slip]) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text(
              players[who]!,
              style: TextStyle(
                color: playerColor(who),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              '${slip == null ? '' : '$slip '}${b.label}',
              style: const TextStyle(fontSize: 14),
            ),
          ),
          if (b.res == 'back')
            const Text('stake back', style: TextStyle(fontSize: 12))
          else if (b.res == 'unknown')
            const Text('?', style: TextStyle(fontSize: 14))
          else
            wonIcon(b.won),
        ],
      ),
    );
    final lines = [
      for (final c in app.slips)
        for (final l in c.legs)
          if (l.matchId == r.fx.id)
            line(
              c.who,
              Bet(l.marketId, l.label, l.prob, odds: l.odds, won: l.won),
              slipNames[c.kind]?.$1,
            ),
    ];
    return [
      if (r.fx.htH != null) Hint('Half-time ${r.fx.htH}–${r.fx.htA}'),
      if (lines.isEmpty) const Hint('No bets on this match.') else ...lines,
    ];
  }
}
