import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../insight.dart';
import '../main.dart';
import '../markets.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// The match page: only the two teams, no bets.
class TeamPage extends StatelessWidget {
  final int matchId;
  const TeamPage({super.key, required this.matchId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final r = app.records[matchId];
        if (r == null) return const Scaffold(body: SizedBox());
        final a = app.teamDetail(r, true), b = app.teamDetail(r, false);
        final sa = app.stake(r, true), sb = app.stake(r, false);
        final d = app.danger(r);
        final (inj, lineups) = app.teamNews(r);
        final h2h = app
            .played(app.leagueFor(r.fx.homeId, r.fx.comp))
            .where(
              (m) =>
                  (m.homeId == r.fx.homeId && m.awayId == r.fx.awayId) ||
                  (m.homeId == r.fx.awayId && m.awayId == r.fx.homeId),
            )
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(
              '${r.fx.compName} · ${fmtDate(r.fx.kickoff)} ${fmtTime(r.fx.kickoff)}',
            ),
            titleTextStyle: const TextStyle(fontSize: 16, color: Colors.white),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(64),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Row(
                  children: [
                    Expanded(child: _teamName(r.fx.home)),
                    Text(
                      r.fx.finished ? '${r.fx.ftH} – ${r.fx.ftA}' : 'vs',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Expanded(child: _teamName(r.fx.away)),
                  ],
                ),
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const Hint(
                'Only the two teams: no bets here. The agent reads all of this before it decides.',
              ),
              Heading('This season'),
              _table(context, r, a, b),
              Heading('What is at stake'),
              _stake(r.fx.home, sa),
              _stake(r.fx.away, sb),
              InfoBox(
                color: d.level == 0 ? pitch : hot,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Strange-result risk: ${d.label}. ',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(text: d.text),
                    ],
                  ),
                ),
              ),
              Heading('When they score'),
              _half(context, r.fx.home, a.halfSplit.$1),
              _half(context, r.fx.away, b.halfSplit.$1),
              Heading('When they concede'),
              _half(context, r.fx.home, a.halfSplit.$2),
              _half(context, r.fx.away, b.halfSplit.$2),
              const Hint(
                'The free data gives the half-time and final score, so goals are split by half. Goals by minute need a paid plan.',
              ),
              Heading('${r.fx.home}: last 6 games'),
              ..._games(context, a),
              Heading('${r.fx.away}: last 6 games'),
              ..._games(context, b),
              Heading('Between them this season'),
              if (h2h.isEmpty)
                const Hint('They have not played each other yet this season.')
              else
                for (final m in h2h)
                  _gameRow(
                    context,
                    m.ftH > m.ftA ? 'W' : (m.ftH == m.ftA ? 'D' : 'L'),
                    '${app.clubName(m.homeId)} v ${app.clubName(m.awayId)}',
                    '${m.ftH}–${m.ftA}',
                    m.htH == null ? null : 'half-time ${m.htH}–${m.htA}',
                    neutral: true,
                  ),
              Heading('Injuries and missing players'),
              if (inj.isEmpty)
                const Hint(
                  'No injury news found in today\'s headlines. If you know something, write it in Notes: the app checks it in the news.',
                )
              else
                for (final n in inj.take(6)) _news(context, n),
              Heading('Line-ups'),
              if (lineups.isEmpty)
                const InfoBox(
                  color: pitch,
                  child: Text(
                    'Not announced yet. Teams usually give the line-up about 1 hour before kick-off. Pull down on Matches to refresh the news then.',
                  ),
                )
              else
                for (final n in lineups.take(4)) _news(context, n),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  HomeState.of(context)?.go(4);
                },
                icon: const Icon(Icons.sticky_note_2_outlined),
                label: const Text('Write a note for the agents'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _teamName(String n) => Text(
    n,
    textAlign: TextAlign.center,
    maxLines: 2,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 19,
      fontWeight: FontWeight.w800,
    ),
  );

  Widget _table(
    BuildContext context,
    MatchRecord r,
    TeamDetail a,
    TeamDetail b,
  ) {
    String p(double x) => pct(x);
    String f(double x) => x.toStringAsFixed(1);
    final rows = <(String, String, String)>[
      ('League position', '${a.position ?? '–'}', '${b.position ?? '–'}'),
      ('Played', '${a.n}', '${b.n}'),
      (
        'Won – Draw – Lost',
        '${a.row?.won ?? 0}–${a.row?.drawn ?? 0}–${a.row?.lost ?? 0}',
        '${b.row?.won ?? 0}–${b.row?.drawn ?? 0}–${b.row?.lost ?? 0}',
      ),
      ('Goals scored per game', f(a.gfPer), f(b.gfPer)),
      ('Goals against per game', f(a.gaPer), f(b.gaPer)),
      ('Scored at home / away', '${f(a.gfVenue)} home', '${f(b.gfVenue)} away'),
      (
        'Conceded at home / away',
        '${f(a.gaVenue)} home',
        '${f(b.gaVenue)} away',
      ),
      ('Games with no goal against', p(a.cleanSheets), p(b.cleanSheets)),
      ('Games without scoring', p(a.noScore), p(b.noScore)),
      ('Both teams scored', p(a.btts), p(b.btts)),
      ('Over 1.5 goals', p(a.over15), p(b.over15)),
      ('Over 2.5 goals', p(a.over25), p(b.over25)),
      ('Scored in the 1st half', p(a.scoredFirstHalf), p(b.scoredFirstHalf)),
      ('Won at least one half', p(a.wonAHalf), p(b.wonAHalf)),
      ('Form (last 6)', a.form, b.form),
    ];
    final hint = TextStyle(color: Theme.of(context).hintColor, fontSize: 14);
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.2),
        1: FlexColumnWidth(1),
        2: FlexColumnWidth(1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          children: [
            const SizedBox(),
            Text(
              shortName(r.fx.home),
              textAlign: TextAlign.center,
              style: hint,
            ),
            Text(
              shortName(r.fx.away),
              textAlign: TextAlign.center,
              style: hint,
            ),
          ],
        ),
        for (final (l, x, y) in rows)
          TableRow(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(l, style: hint),
              ),
              Text(
                x,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                y,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
      ],
    );
  }

  Widget _stake(String team, Stake s) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: '$team: ',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            children: [
              TextSpan(
                text: s.label,
                style: TextStyle(color: s.risky ? hot : pitch),
              ),
            ],
          ),
        ),
        Text(s.why),
      ],
    ),
  );

  Widget _half(BuildContext context, String team, double? first) {
    if (first == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Hint('$team: no half-time data yet.'),
      );
    }
    final f = (first * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(team, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                Expanded(
                  flex: f.clamp(1, 99),
                  child: Container(
                    height: 28,
                    color: pitch,
                    alignment: Alignment.center,
                    child: Text(
                      '1st half $f%',
                      maxLines: 1,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Expanded(
                  flex: (100 - f).clamp(1, 99),
                  child: Container(
                    height: 28,
                    color: pitchDark,
                    alignment: Alignment.center,
                    child: Text(
                      '2nd half ${100 - f}%',
                      maxLines: 1,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _games(BuildContext context, TeamDetail t) {
    if (t.games.isEmpty) return [const Hint('No games loaded yet.')];
    final hint = TextStyle(color: Theme.of(context).hintColor, fontSize: 12);
    Color col(int f, int a) =>
        f > a ? pitch : (f == a ? Colors.grey : Colors.red);
    Widget cell(int? f, int? a) => f == null || a == null
        ? const Text('–', textAlign: TextAlign.center)
        : Container(
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: col(f, a).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$f–$a',
              textAlign: TextAlign.center,
              style: TextStyle(color: col(f, a), fontWeight: FontWeight.w800),
            ),
          );
    final g6 = t.last6.toList();
    // Summary per period: goals for, against, won.
    (double, double, int, int) sum(
      int? Function(TeamGame) f,
      int? Function(TeamGame) a,
    ) {
      var n = 0, w = 0;
      var gf = 0.0, ga = 0.0;
      for (final g in g6) {
        final x = f(g), y = a(g);
        if (x == null || y == null) continue;
        n++;
        gf += x;
        ga += y;
        if (x > y) w++;
      }
      return (n == 0 ? 0 : gf / n, n == 0 ? 0 : ga / n, w, n);
    }

    final full = sum((g) => g.gf, (g) => g.ga);
    final h1 = sum((g) => g.hgf, (g) => g.hga);
    final h2 = sum(
      (g) => g.hgf == null ? null : g.gf - g.hgf!,
      (g) => g.hga == null ? null : g.ga - g.hga!,
    );
    String f1(double v) => v.toStringAsFixed(1);
    return [
      Table(
        columnWidths: const {
          0: FlexColumnWidth(3),
          1: FixedColumnWidth(54),
          2: FixedColumnWidth(54),
          3: FixedColumnWidth(54),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              Text('Game', style: hint),
              Text('Full', style: hint, textAlign: TextAlign.center),
              Text('1st half', style: hint, textAlign: TextAlign.center),
              Text('2nd half', style: hint, textAlign: TextAlign.center),
            ],
          ),
          for (final g in g6)
            TableRow(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    '${g.home ? 'H' : 'A'} v ${app.clubName(g.oppId)}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                cell(g.gf, g.ga),
                cell(g.hgf, g.hga),
                cell(
                  g.hgf == null ? null : g.gf - g.hgf!,
                  g.hga == null ? null : g.ga - g.hga!,
                ),
              ],
            ),
        ],
      ),
      const SizedBox(height: 8),
      Table(
        columnWidths: const {0: FlexColumnWidth(3)},
        children: [
          TableRow(
            children: [
              Text('Last 6', style: hint),
              Text('Scored', style: hint),
              Text('Against', style: hint),
              Text('Won', style: hint),
            ],
          ),
          for (final (l, x) in [
            ('Full game', full),
            ('1st half', h1),
            ('2nd half', h2),
          ])
            TableRow(
              children: [
                Text(l, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(f1(x.$1)),
                Text(f1(x.$2)),
                Text('${x.$3}/${x.$4}'),
              ],
            ),
        ],
      ),
      const Hint(
        'Scored and against are per game. "Won" counts the games (or halves) won.',
      ),
    ];
  }

  Widget _gameRow(
    BuildContext context,
    String res,
    String text,
    String score,
    String? sub, {
    bool neutral = false,
  }) {
    final c = neutral
        ? Colors.grey
        : (res == 'W' ? pitch : (res == 'D' ? Colors.grey : Colors.red));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              neutral ? '•' : res,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(text), if (sub != null) Hint(sub)],
            ),
          ),
          Text(
            score,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _news(BuildContext context, NewsItem n) => InfoBox(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(n.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        Hint('${n.source}${n.date == null ? '' : ' · ${fmtDate(n.date!)}'}'),
      ],
    ),
  );
}
