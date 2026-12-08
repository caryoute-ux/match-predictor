import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show ChangeNotifier;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'markets.dart';
import 'models.dart';

/// The whole app state. Saved as one JSON file on the phone.
class AppState extends ChangeNotifier {
  Settings settings = Settings();
  final Map<int, MatchRecord> records = {};
  final List<Combo> combos = [];
  final List<ChatMsg> general = [];
  Map<String, List<List<int>>> statsCache =
      {}; // comp -> [homeId, awayId, ftH, ftA, kickoffMs]
  Map<String, int> statsTime = {};
  List<NewsItem> news = [];
  DateTime? newsTime;

  bool loading = false;
  String? error;
  String status = '';
  DateTime? lastRefresh;
  final Map<String, LeagueStats> _leagues = {};

  File? _file;

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/match_predictor.json');
      if (await _file!.exists()) {
        importJson(await _file!.readAsString(), save: false);
      }
    } catch (e) {
      error = 'Could not read saved data: $e';
    }
    notifyListeners();
  }

  Future<void> save() async {
    try {
      await _file?.writeAsString(exportJson());
    } catch (_) {}
  }

  void changed() {
    notifyListeners();
    save();
  }

  String exportJson() => jsonEncode({
    'v': 1,
    'settings': settings.toJson(),
    'records': records.values.map((r) => r.toJson()).toList(),
    'combos': combos.map((c) => c.toJson()).toList(),
    'general': general.map((c) => c.toJson()).toList(),
    'statsCache': statsCache,
    'statsTime': statsTime,
    'news': news.map((n) => n.toJson()).toList(),
    'newsTime': newsTime?.toIso8601String(),
  });

  /// Backup export without the keys.
  String backupJson() {
    final j = jsonDecode(exportJson()) as Map<String, dynamic>;
    (j['settings'] as Map)
      ..remove('fk')
      ..remove('dk');
    j.remove('statsCache');
    j.remove('news');
    return jsonEncode(j);
  }

  void importJson(String text, {bool save = true}) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (j['settings'] != null) {
      final keepF = settings.footballKey, keepD = settings.deepseekKey;
      settings = Settings.fromJson(j['settings']);
      if (settings.footballKey.isEmpty) settings.footballKey = keepF;
      if (settings.deepseekKey.isEmpty) settings.deepseekKey = keepD;
    }
    for (final r in (j['records'] as List? ?? [])) {
      final m = MatchRecord.fromJson(r);
      records[m.fx.id] = m;
    }
    if (j['combos'] != null) {
      combos
        ..clear()
        ..addAll((j['combos'] as List).map((c) => Combo.fromJson(c)));
    }
    if (j['general'] != null) {
      general
        ..clear()
        ..addAll((j['general'] as List).map((c) => ChatMsg.fromJson(c)));
    }
    if (j['statsCache'] != null) {
      statsCache = (j['statsCache'] as Map).map(
        (k, v) => MapEntry(
          k as String,
          (v as List).map((e) => List<int>.from(e)).toList(),
        ),
      );
      statsTime = Map<String, int>.from(j['statsTime'] ?? {});
    }
    if (j['news'] != null) {
      news = (j['news'] as List).map((n) => NewsItem.fromJson(n)).toList();
      newsTime = j['newsTime'] == null
          ? null
          : DateTime.tryParse(j['newsTime']);
    }
    if (save) changed();
  }

  // ---------- Matches ----------

  List<String> get comps =>
      settings.leagues.entries.where((e) => e.value).map((e) => e.key).toList();

  List<MatchRecord> matchesOn(int dayOffset) {
    final now = DateTime.now();
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(Duration(days: dayOffset));
    final list =
        records.values.where((r) {
          final k = r.fx.kickoff.toLocal();
          return k.year == day.year &&
              k.month == day.month &&
              k.day == day.day &&
              (settings.leagues[r.fx.comp] ?? true);
        }).toList()..sort((a, b) {
          final c = leagueOrder(a.fx.comp).compareTo(leagueOrder(b.fx.comp));
          return c != 0 ? c : a.fx.kickoff.compareTo(b.fx.kickoff);
        });
    return list;
  }

  int leagueOrder(String c) {
    final i = leagueCodes.keys.toList().indexOf(c);
    return i < 0 ? 99 : i;
  }

  Prediction predictionFor(MatchRecord r) =>
      predict(r.fx.home, r.fx.away, r.lh, r.la);

  Future<void> refresh({bool force = false}) async {
    if (loading) return;
    if (!force &&
        lastRefresh != null &&
        DateTime.now().difference(lastRefresh!) < const Duration(minutes: 10)) {
      return;
    }
    loading = true;
    error = null;
    status = 'Loading matches…';
    notifyListeners();
    try {
      final api = FootballApi(settings.footballKey);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final fixtures = await api.matches(
        today,
        today.add(const Duration(days: 1)),
        comps,
      );

      // Results of past matches that are still open.
      await _updateResults(api);

      // Season statistics, one request per league, kept for 12 hours.
      final need = <String>{...fixtures.map((f) => f.comp)};
      if (need.contains('CL')) need.addAll(comps.where((c) => c != 'CL'));
      for (final c in need) {
        await _loadLeague(api, c);
      }

      for (final f in fixtures) {
        _upsert(f);
      }
      lastRefresh = DateTime.now();
      status = '';
      _loadNewsIfOld();
    } on ApiError catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Something went wrong: $e';
    }
    loading = false;
    changed();
  }

  Future<void> _loadLeague(FootballApi api, String comp) async {
    final t = statsTime[comp];
    final fresh =
        t != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(t)) <
            const Duration(hours: 12);
    if (!fresh) {
      status = 'Loading ${leagueCodes[comp] ?? comp} statistics…';
      notifyListeners();
      final ms = await api.finished(comp);
      statsCache[comp] = ms
          .where((m) => m.finished)
          .map(
            (m) => [
              m.homeId,
              m.awayId,
              m.ftH!,
              m.ftA!,
              m.kickoff.millisecondsSinceEpoch,
            ],
          )
          .toList();
      statsTime[comp] = DateTime.now().millisecondsSinceEpoch;
      _leagues.remove(comp);
    }
  }

  LeagueStats? league(String comp) {
    if (_leagues[comp] != null) return _leagues[comp];
    final raw = statsCache[comp];
    if (raw == null) return null;
    final fx = raw
        .map(
          (e) => Fixture(
            id: 0,
            comp: comp,
            compName: '',
            kickoff: DateTime.fromMillisecondsSinceEpoch(e[4], isUtc: true),
            home: '',
            away: '',
            homeId: e[0],
            awayId: e[1],
            status: 'FINISHED',
            ftH: e[2],
            ftA: e[3],
          ),
        )
        .toList();
    return _leagues[comp] = LeagueStats.fromMatches(fx);
  }

  /// For the Champions League, use the team's own league numbers when we have them.
  LeagueStats? leagueOfTeam(int teamId, String comp) {
    if (comp != 'CL') return league(comp);
    for (final c in leagueCodes.keys) {
      if (c == 'CL') continue;
      final l = league(c);
      if (l != null &&
          (l.teams[teamId]?.homeN ?? 0) + (l.teams[teamId]?.awayN ?? 0) >= 4) {
        return l;
      }
    }
    return league('CL');
  }

  void _upsert(Fixture f) {
    final old = records[f.id];
    if (old != null && old.fx.started) {
      old.fx = f..status = f.status;
      return;
    }
    final e = expectedGoals(
      f,
      leagueOfTeam(f.homeId, f.comp),
      leagueOfTeam(f.awayId, f.comp),
    );
    final p = predict(f.home, f.away, e.lh, e.la);
    final picks = appPicks(p, settings.lo, settings.hi);
    if (old == null) {
      records[f.id] = MatchRecord(
        fx: f,
        lh: e.lh,
        la: e.la,
        why: e.why,
        app: picks.map((m) => Bet(m.id, m.label, m.p)).toList(),
      );
    } else {
      old.fx = f;
      old.lh = e.lh;
      old.la = e.la;
      old.why = e.why;
      // Keep your scales and odds for app bets that stay the same.
      final keep = {for (final b in old.app) b.marketId: b};
      old.app = picks.map((m) {
        final k = keep[m.id];
        return Bet(
          m.id,
          m.label,
          m.p,
          odds: k?.odds,
          myPct: k?.myPct,
          aiAgree: k?.aiAgree,
          myAgree: k?.myAgree,
        );
      }).toList();
      for (final b in [old.you, old.our]) {
        final m = b == null ? null : p.byId(b.marketId);
        if (m != null) b!.prob = m.p;
      }
    }
  }

  Future<void> _updateResults(FootballApi api) async {
    final now = DateTime.now().toUtc();
    final open = records.values
        .where(
          (r) =>
              !r.fx.finished &&
              now.difference(r.fx.kickoff) >
                  const Duration(hours: 2, minutes: 15),
        )
        .toList();
    if (open.isEmpty) return;
    var from = open
        .map((r) => r.fx.kickoff)
        .reduce((a, b) => a.isBefore(b) ? a : b)
        .toLocal();
    final to = DateTime.now();
    if (to.difference(from).inDays > 9) {
      from = to.subtract(const Duration(days: 9));
    }
    status = 'Checking results…';
    notifyListeners();
    final res = await api.matches(
      DateTime(from.year, from.month, from.day),
      to,
      comps,
    );
    for (final f in res) {
      final r = records[f.id];
      if (r == null) continue;
      r.fx.status = f.status;
      r.fx.ftH = f.ftH;
      r.fx.ftA = f.ftA;
      r.fx.htH = f.htH;
      r.fx.htA = f.htA;
      if (r.fx.finished) _settle(r);
    }
    // Old matches that were cancelled or postponed: stop waiting after 4 days.
    for (final r in open) {
      if (!r.fx.finished && now.difference(r.fx.kickoff).inDays >= 4) {
        r.fx.status = 'VOID';
      }
    }
  }

  void _settle(MatchRecord r) {
    final f = r.fx;
    for (final b in r.allBets) {
      b.won = settle(b.marketId, f.ftH!, f.ftA!, f.htH, f.htA);
    }
    for (final c in combos) {
      for (final l in c.legs) {
        if (l.matchId == f.id) {
          l.won = settle(l.marketId, f.ftH!, f.ftA!, f.htH, f.htA);
        }
      }
    }
  }

  /// Settings changed (odds range): new app bets for matches not started.
  void recomputeOpen() {
    for (final r in records.values) {
      if (!r.fx.started) _upsert(r.fx);
    }
    changed();
  }

  // ---------- News ----------

  Future<void> _loadNewsIfOld() async {
    if (newsTime != null &&
        DateTime.now().difference(newsTime!) < const Duration(hours: 2)) {
      return;
    }
    final n = await fetchNews();
    if (n.isNotEmpty) {
      news = n;
      newsTime = DateTime.now();
      changed();
    }
  }

  Future<List<NewsItem>> newsForMatch(MatchRecord r) async {
    await _loadNewsIfOld();
    return newsFor(news, r.fx.home, r.fx.away);
  }

  // ---------- AI ----------

  String _context(MatchRecord r, List<NewsItem> items) {
    final p = predictionFor(r);
    final k = r.fx.kickoff.toLocal();
    String bet(String who, Bet b) {
      final parts = [
        '$who: "${b.label}" (app chance ${pct(b.prob)}, fair odds ${(1 / b.prob).toStringAsFixed(2)}',
      ];
      if (b.myPct != null) parts.add('user gives it ${b.myPct}%');
      if (b.odds != null) parts.add('bookmaker odds ${b.odds}');
      return '${parts.join(', ')})';
    }

    final bets = <String>[
      for (int i = 0; i < r.app.length; i++)
        bet(i == 0 ? 'App bet (safest)' : 'App bet (bigger odds)', r.app[i]),
      if (r.you != null) bet('User bet', r.you!),
      if (r.our != null) bet('Together bet', r.our!),
    ];
    return '''
You help the user choose football bets. Write in simple English (B2 level), with short sentences and short paragraphs. No tables.
Rules:
- Use ONLY the statistics, chances and news headlines below. Never invent injuries, news, line-ups or numbers.
- If there is no news about a team, say "No news found" for that team.
- Be honest. If a bet looks weak, say it clearly and say why.
- The user's odds range is ${settings.lo.toStringAsFixed(2)} to ${settings.hi.toStringAsFixed(2)}.

Match: ${r.fx.home} vs ${r.fx.away} (${r.fx.compName}), ${ymd(k)} ${k.hour.toString().padLeft(2, '0')}:${k.minute.toString().padLeft(2, '0')}.
Likely score: ${p.likelyH}-${p.likelyA}.
Statistics:
${r.why.map((w) => '- $w').join('\n')}
App chances for all bets:
${p.markets.map((m) => '- ${m.label}: ${pct(m.p)} (fair odds ${m.fairOdds.toStringAsFixed(2)})').join('\n')}
The bets for this match:
${bets.map((b) => '- $b').join('\n')}
User's view: ${r.note.isEmpty ? '(not written)' : r.note}
News headlines (${items.isEmpty ? 'none found' : '${items.length}'}):
${items.map((n) => '- [${n.source}${n.date == null ? '' : ', ${ymd(n.date!)}'}] ${n.title}${n.desc.isEmpty ? '' : ': ${n.desc}'}').join('\n')}

At the very end of every answer, write one line for each bet, exactly like this:
RATING|<bet name exactly as written above>|<number from 1 to 100>
The number is how much you agree with that bet now.''';
  }

  static final _ratingRe = RegExp(
    r'^\s*RATING\s*\|\s*(.+?)\s*\|\s*(\d{1,3})\s*%?\s*$',
    multiLine: true,
  );

  String _applyRatings(MatchRecord r, String text) {
    for (final m in _ratingRe.allMatches(text)) {
      final name = m.group(1)!.replaceAll('"', '').trim().toLowerCase();
      final v = int.parse(m.group(2)!).clamp(1, 100);
      for (final b in r.allBets) {
        if (b.label.toLowerCase() == name ||
            name.contains(b.label.toLowerCase())) {
          b.aiAgree = v;
        }
      }
    }
    return text.replaceAll(_ratingRe, '').trim();
  }

  final Set<int> thinking = {};

  Future<void> sendChat(MatchRecord r, String? userText) async {
    if (thinking.contains(r.fx.id)) return;
    if (userText != null && userText.trim().isNotEmpty) {
      r.chat.add(ChatMsg('user', userText.trim(), DateTime.now()));
    }
    thinking.add(r.fx.id);
    changed();
    try {
      final items = await newsForMatch(r);
      final msgs = <Map<String, String>>[
        {'role': 'system', 'content': _context(r, items)},
      ];
      if (r.chat.isEmpty) {
        msgs.add({
          'role': 'user',
          'content': 'Start the discussion. Give the app bets and the main reasons for each one: statistics first, then the latest news. Then comment on the user bet and the together bet if there are any. Finally ask me for my reasons and my news.',
        });
      }
      for (final c in r.chat) {
        msgs.add({
          'role': c.role == 'user' ? 'user' : 'assistant',
          'content': c.text,
        });
      }
      final reply = await DeepSeek(settings.deepseekKey).chat(msgs);
      r.chat.add(ChatMsg('ai', _applyRatings(r, reply), DateTime.now()));
    } on ApiError catch (e) {
      r.chat.add(ChatMsg('ai', '⚠ ${e.message}', DateTime.now()));
    } catch (e) {
      r.chat.add(ChatMsg('ai', '⚠ Something went wrong: $e', DateTime.now()));
    }
    thinking.remove(r.fx.id);
    changed();
  }

  bool generalThinking = false;

  Future<void> sendGeneral(String text) async {
    if (generalThinking || text.trim().isEmpty) return;
    general.add(ChatMsg('user', text.trim(), DateTime.now()));
    generalThinking = true;
    changed();
    try {
      final up = [...matchesOn(0), ...matchesOn(1)];
      final lines = up
          .map((r) {
            final p = predictionFor(r);
            return '- ${r.fx.home} vs ${r.fx.away} (${r.fx.compName}): home ${pct(p.home)}, draw ${pct(p.draw)}, away ${pct(p.away)}; app bets: ${r.app.map((b) => '${b.label} ${pct(b.prob)}').join(', ')}';
          })
          .join('\n');
      final sys =
          '''
You help the user choose football bets. Simple English (B2 level), short sentences, no tables.
Use ONLY the numbers below. Never invent news, injuries or numbers. If you don't know, say so.
The user's odds range is ${settings.lo.toStringAsFixed(2)} to ${settings.hi.toStringAsFixed(2)}.
Remember: in a combo, the chances multiply. Warn about combos with more than 3 picks.
Matches today and tomorrow:
${lines.isEmpty ? '(no matches loaded)' : lines}
Results so far: ${historyLine()}''';
      final msgs = <Map<String, String>>[
        {'role': 'system', 'content': sys},
        ...general.reversed
            .take(16)
            .toList()
            .reversed
            .map(
              (c) => {
                'role': c.role == 'user' ? 'user' : 'assistant',
                'content': c.text,
              },
            ),
      ];
      general.add(
        ChatMsg(
          'ai',
          await DeepSeek(settings.deepseekKey).chat(msgs),
          DateTime.now(),
        ),
      );
    } on ApiError catch (e) {
      general.add(ChatMsg('ai', '⚠ ${e.message}', DateTime.now()));
    } catch (e) {
      general.add(ChatMsg('ai', '⚠ Something went wrong: $e', DateTime.now()));
    }
    generalThinking = false;
    changed();
  }

  final Set<int> explaining = {};

  Future<void> explain(MatchRecord r) async {
    if (explaining.contains(r.fx.id)) return;
    explaining.add(r.fx.id);
    changed();
    try {
      final items = await newsForMatch(r);
      final txt = await DeepSeek(settings.deepseekKey).chat([
        {'role': 'system', 'content': _context(r, items)},
        {
          'role': 'user',
          'content': 'Explain the app bets for this match in 4 to 6 short sentences: statistics, then news. Do not add RATING lines this time.',
        },
      ]);
      r.aiWhy = txt.replaceAll(_ratingRe, '').trim();
    } on ApiError catch (e) {
      r.aiWhy = '⚠ ${e.message}';
    }
    explaining.remove(r.fx.id);
    changed();
  }

  bool reviewing = false;

  /// AI lessons for finished matches where you made a bet.
  Future<void> reviewLessons() async {
    final todo = records.values
        .where((r) => r.fx.finished && r.hasUserBet && r.lesson == null)
        .toList();
    if (todo.isEmpty || reviewing) return;
    reviewing = true;
    changed();
    try {
      final lines = todo
          .take(12)
          .map((r) {
            String b(String who, Bet x) =>
                '$who "${x.label}" (app ${pct(x.prob)}${x.myPct != null ? ', user ${x.myPct}%' : ''}): ${x.won == null ? 'unknown' : (x.won! ? 'WON' : 'LOST')}';
            return 'MATCH ${r.fx.id}: ${r.fx.home} ${r.fx.ftH}-${r.fx.ftA} ${r.fx.away} (half-time ${r.fx.htH ?? '?'}-${r.fx.htA ?? '?'}). '
                '${[for (final a in r.app) b('App', a), if (r.you != null) b('User', r.you!), if (r.our != null) b('Together', r.our!)].join('; ')}. '
                'Stats before the match: ${r.why.join(' ')} User view: ${r.note.isEmpty ? '-' : r.note}';
          })
          .join('\n');
      final txt = await DeepSeek(settings.deepseekKey).chat([
        {
          'role': 'system',
          'content': 'You review football bets after the match with the user, to learn from mistakes. Simple English (B2), 1 to 3 short sentences per match. Say who was right (app, user, together) and give one useful lesson. Use only the facts given; do not invent injuries or events.',
        },
        {
          'role': 'user',
          'content':
              'Write one line per match, exactly: LESSON|<match number>|<text>\n$lines',
        },
      ]);
      for (final m in RegExp(
        r'^\s*LESSON\s*\|\s*(\d+)\s*\|\s*(.+)$',
        multiLine: true,
      ).allMatches(txt)) {
        final r = records[int.parse(m.group(1)!)];
        if (r != null) r.lesson = m.group(2)!.trim();
      }
    } on ApiError catch (e) {
      error = e.message;
    }
    reviewing = false;
    changed();
  }

  // ---------- History ----------

  String historyLine() {
    final s = scores();
    return s.entries
        .map((e) => '${e.key} ${e.value.won}/${e.value.n}')
        .join(', ');
  }

  Map<String, Score> scores() {
    final out = {
      'App': Score(),
      'You': Score(),
      'Together': Score(),
      'Combos': Score(),
    };
    for (final r in records.values) {
      for (final b in r.app) {
        out['App']!.add(b.won, b.odds);
      }
      if (r.you != null) out['You']!.add(r.you!.won, r.you!.odds);
      if (r.our != null) out['Together']!.add(r.our!.won, r.our!.odds);
    }
    for (final c in combos) {
      out['Combos']!.add(c.won, c.odds);
    }
    return out;
  }

  /// App vs you, per bet type, on settled bets.
  Map<String, List<Score>> byGroup() {
    final out = <String, List<Score>>{
      for (final g in groups) g: [Score(), Score()],
    };
    for (final r in records.values) {
      for (final b in r.app) {
        out[groupOf(b.marketId)]![0].add(b.won, null);
      }
      if (r.you != null) {
        out[groupOf(r.you!.marketId)]![1].add(r.you!.won, null);
      }
    }
    out.removeWhere((k, v) => v[0].n == 0 && v[1].n == 0);
    return out;
  }
}

class Score {
  int n = 0, won = 0, withOdds = 0;
  double units = 0;
  void add(bool? w, double? odds) {
    if (w == null) return;
    n++;
    if (w) won++;
    if (odds != null && odds > 1) {
      withOdds++;
      units += w ? odds - 1 : -1;
    }
  }
}

final app = AppState();
