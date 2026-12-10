import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ChangeNotifier;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'cups.dart';
import 'insight.dart';
import 'markets.dart';
import 'model.dart';
import 'models.dart';
import 'odds.dart';

const betGroups = [
  'Win',
  'Double chance',
  'Handicap',
  'Both teams to score',
  'Goal in each half',
  'Win a half',
  'Next goal',
  'Substitute to score',
  'Team totals',
  'Total goals',
];

/// The whole app state. Saved as one JSON file on the phone.
class AppState extends ChangeNotifier {
  Settings settings = Settings();
  final Map<int, MatchRecord> records = {};
  final List<Combo> combos = [];
  final List<ChatMsg> general = [];
  Map<String, List<List<int>>> statsCache =
      {}; // comp -> [homeId, awayId, ftH, ftA, kickoffMs, htH, htA]
  Map<int, String> clubs = {}; // team id -> name

  // Europa League and Conference League (ESPN, free).
  CupArchive? cupArchive; // old seasons, shipped with the app
  Map<int, CupGame> cupLive = {}; // this season, loaded day by day
  List<CupGame>? _cupAll;
  final Map<int, int?> _domestic = {}; // cup team -> football-data team

  // Old seasons (football-data.co.uk), studied on the phone.
  OldStudy? oldBase; // finished seasons, loaded once
  OldStudy? oldNow; // this season, loaded again every day
  String? oldInfo;
  bool oldLoading = false;
  Map<String, int> statsTime = {};
  List<NewsItem> news = [];
  DateTime? newsTime;

  // Odds (OddsPapi).
  Map<String, CatMarket> catalogue = {};
  Map<String, String> teamNames = {}; // OddsPapi team id -> name
  DateTime? teamsTime, oddsTime;
  int? oddsUsed, oddsLimit;
  String? oddsInfo;
  Map<String, int> tournamentFix = {};
  bool tournamentsTried = false;
  Set<String> triedComps = {}; // leagues whose odds id was looked for
  List<String> oddsLog = []; // the last odds check, step by step
  bool oddsLoading = false;

  // The history agent.
  String? agentReport;
  DateTime? agentTime;
  int agentSeen = 0; // finished matches with bets when the report was made
  List<String> rules = []; // rules the agent found; given to every AI chat
  final List<ChatMsg> agentChat = [];
  bool agentBusy = false;

  /// What the app learned from finished matches (computed, not saved).
  Learned learned = Learned();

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
      await loadCupArchive();
      relearn();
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
    syncCombos();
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
    'cat': catalogue.map((k, v) => MapEntry(k, v.toJson())),
    'teams': teamNames,
    'teamsTime': teamsTime?.toIso8601String(),
    'oddsTime': oddsTime?.toIso8601String(),
    'oddsUsed': oddsUsed,
    'oddsLimit': oddsLimit,
    'tfix': tournamentFix,
    'agentReport': agentReport,
    'agentTime': agentTime?.toIso8601String(),
    'agentSeen': agentSeen,
    'rules': rules,
    'agentChat': agentChat.map((c) => c.toJson()).toList(),
    'ttried': tournamentsTried,
    'ttried2': triedComps.toList(),
    'clubs': clubs.map((k, v) => MapEntry('$k', v)),
    'oldBase': oldBase?.toJson(),
    'oldNow': oldNow?.toJson(),
    'cupLive': cupLive.values.map((g) => g.toJson()).toList(),
  });

  /// Backup export without the keys.
  String backupJson() {
    final j = jsonDecode(exportJson()) as Map<String, dynamic>;
    (j['settings'] as Map)
      ..remove('fk')
      ..remove('dk')
      ..remove('ok');
    for (final k in ['statsCache', 'news', 'cat', 'teams']) {
      j.remove(k);
    }
    return jsonEncode(j);
  }

  void importJson(String text, {bool save = true}) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (j['settings'] != null) {
      final keepF = settings.footballKey,
          keepD = settings.deepseekKey,
          keepO = settings.oddsKey;
      settings = Settings.fromJson(j['settings']);
      if (settings.footballKey.isEmpty) settings.footballKey = keepF;
      if (settings.deepseekKey.isEmpty) settings.deepseekKey = keepD;
      if (settings.oddsKey.isEmpty) settings.oddsKey = keepO;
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
    DateTime? t(String k) => j[k] == null ? null : DateTime.tryParse(j[k]);
    if (j['cat'] != null) {
      catalogue = (j['cat'] as Map).map(
        (k, v) => MapEntry(k as String, CatMarket.fromJson(v)),
      );
    }
    if (j['teams'] != null) {
      teamNames = Map<String, String>.from(j['teams']);
      teamsTime = t('teamsTime');
    }
    if (j.containsKey('oddsTime')) {
      oddsTime = t('oddsTime');
      oddsUsed = j['oddsUsed'];
      oddsLimit = j['oddsLimit'];
      tournamentFix = Map<String, int>.from(j['tfix'] ?? {});
      tournamentsTried = j['ttried'] ?? false;
      triedComps = Set<String>.from(j['ttried2'] ?? []);
    }
    if (j.containsKey('rules')) {
      agentReport = j['agentReport'];
      agentTime = t('agentTime');
      agentSeen = j['agentSeen'] ?? 0;
      rules = List<String>.from(j['rules'] ?? []);
      agentChat
        ..clear()
        ..addAll(
          (j['agentChat'] as List? ?? []).map((c) => ChatMsg.fromJson(c)),
        );
    }
    if (j['clubs'] != null) {
      clubs = (j['clubs'] as Map).map(
        (k, v) => MapEntry(int.parse(k as String), v as String),
      );
    }
    if (j['oldBase'] != null) oldBase = OldStudy.fromJson(j['oldBase']);
    if (j['oldNow'] != null) oldNow = OldStudy.fromJson(j['oldNow']);
    if (j['cupLive'] != null) {
      cupLive = {
        for (final x in j['cupLive'] as List)
          (x as List)[0] as int: CupGame.fromJson(x),
      };
      _cupChanged();
    }
    if (save) {
      relearn();
      changed();
    }
  }

  // ---------- Matches ----------

  List<String> get comps =>
      settings.leagues.entries.where((e) => e.value).map((e) => e.key).toList();

  /// The chosen competitions that football-data.org gives for free.
  List<String> get fdComps => comps.where((c) => !isCup(c)).toList();

  /// The chosen Europa / Conference League.
  List<String> get cupComps => comps.where(isCup).toList();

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
      // The calendar: 7 days back and 7 days ahead.
      final fd = fdComps;
      final fixtures = [
        if (fd.isNotEmpty) ...[
          ...await api.matches(
            today.subtract(const Duration(days: 7)),
            today.subtract(const Duration(days: 1)),
            fd,
          ),
          ...await api.matches(today, today.add(const Duration(days: 7)), fd),
        ],
      ];

      // Europa League and Conference League (free, from ESPN).
      fixtures.addAll(await _loadCups(today));

      // Results of past matches that are still open.
      if (fd.isNotEmpty) await _updateResults(api);
      await _updateCupResults();

      // Season statistics, one request per league, kept for 12 hours.
      final need = <String>{
        ...fixtures
            .where((f) => f.kickoff.difference(now.toUtc()).inDays < 3)
            .map((f) => f.comp),
      };
      if (need.any((c) => c == 'CL' || isCup(c))) {
        need.addAll(fd.where((c) => c != 'CL'));
      }
      need.removeWhere(isCup);
      if (fd.isEmpty) need.clear();
      for (final c in need) {
        await _loadLeague(api, c);
      }

      for (final f in fixtures) {
        _upsert(f);
        if (f.finished) {
          final r = records[f.id]!;
          r.fx.htH = f.htH;
          r.fx.htA = f.htA;
          _settle(r);
        }
      }
      lastRefresh = DateTime.now();
      status = '';
      _loadNewsIfOld();
      relearn();
      await refreshOdds();
      await _closingOdds();
      relearn();
      loadOld();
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
    final rows = statsCache[comp];
    final fresh =
        rows != null &&
        rows.every((e) => e.length >= 7) &&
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
              m.htH ?? -1,
              m.htA ?? -1,
            ],
          )
          .toList();
      for (final m in ms) {
        clubs[m.homeId] = m.home;
        clubs[m.awayId] = m.away;
      }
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
    final e = isCup(f.comp)
        ? _cupExpected(f)
        : expectedGoals(
            f,
            leagueOfTeam(f.homeId, f.comp),
            leagueOfTeam(f.awayId, f.comp),
          );
    final r =
        old ?? MatchRecord(fx: f, lh: e.lh, la: e.la, why: e.why, app: []);
    r.fx = f;
    r.lhStats = e.lh;
    r.laStats = e.la;
    r.why = e.why;
    records[f.id] = r;
    _compute(r);
  }

  /// Bookmaker odds by bet id for a match.
  Map<String, double> pricesOf(MatchRecord r) =>
      r.quotes.map((k, v) => MapEntry(k, v.price));

  Bet _bet(
    MatchRecord r,
    Market m,
    Map<String, double> prices,
    Map<String, double> fair,
    Map<String, Market> stats,
    Map<String, Market>? market,
    Bet? keep,
  ) => Bet(
    m.id,
    m.label,
    m.p,
    odds: prices[m.id],
    estOdds: m.id.startsWith('GBH'),
    statsP: stats[m.id]?.p,
    marketP: fair[m.id] ?? market?[m.id]?.p,
    openOdds: r.quotes[m.id]?.open,
    myPct: keep?.myPct,
    aiAgree: keep?.aiAgree,
    myAgree: keep?.myAgree,
  );

  /// Mixes statistics and bookmaker odds, then chooses the app bets.
  void _compute(MatchRecord r) {
    if (r.fx.started) return;
    final lhS = r.lhStats ?? r.lh, laS = r.laStats ?? r.la;
    final prices = pricesOf(r);
    final fair = fairChances(prices);
    final fit = fitMarket(fair);
    if (fit != null) {
      r.lhMarket = fit.$1;
      r.laMarket = fit.$2;
    }
    final w = learned.wMarket;
    r.lh = r.lhMarket == null ? lhS : w * r.lhMarket! + (1 - w) * lhS;
    r.la = r.laMarket == null ? laS : w * r.laMarket! + (1 - w) * laS;
    final p = predictionFor(r);
    final stats = predict(r.fx.home, r.fx.away, lhS, laS).byIdMap;
    final market = r.lhMarket == null
        ? null
        : predict(r.fx.home, r.fx.away, r.lhMarket!, r.laMarket!).byIdMap;
    final keep = {for (final b in r.app) b.marketId: b};
    r.app = utayacBets(
      p,
      prices,
      settings.lo,
      settings.hi,
    ).map((m) => _bet(r, m, prices, fair, stats, market, keep[m.id])).toList();
    r.picks = r.picks.map((b) {
      final m = p.byId(b.marketId);
      return m == null ? b : _bet(r, m, prices, fair, stats, market, b);
    }).toList();
    final b = r.best;
    if (b != null) {
      b.odds = prices[b.marketId];
      b.openOdds = r.quotes[b.marketId]?.open;
      b.statsP = stats[b.marketId]?.p;
      b.marketP = fair[b.marketId] ?? market?[b.marketId]?.p;
    }
  }

  /// Your pick: add it, or take it away if it is already chosen.
  void togglePick(MatchRecord r, Market m) {
    if (r.fx.started) return;
    final i = r.picks.indexWhere((b) => b.marketId == m.id);
    if (i >= 0) {
      r.picks.removeAt(i);
    } else {
      final prices = pricesOf(r);
      final fair = fairChances(prices);
      final stats = predict(
        r.fx.home,
        r.fx.away,
        r.lhStats ?? r.lh,
        r.laStats ?? r.la,
      ).byIdMap;
      final market = r.lhMarket == null
          ? null
          : predict(r.fx.home, r.fx.away, r.lhMarket!, r.laMarket!).byIdMap;
      r.picks.add(_bet(r, m, prices, fair, stats, market, null));
    }
    changed();
  }

  final Set<int> deciding = {};

  /// Best decision: math first (app chance + your % + odds), then the AI
  /// gives its opinion if there is a DeepSeek key.
  Future<void> decide(MatchRecord r) async {
    if (r.fx.started || deciding.contains(r.fx.id)) return;
    final p = predictionFor(r);
    final prices = pricesOf(r);
    final d = bestDecision(
      p,
      r.app,
      r.picks,
      prices,
      learned.wUser,
      settings.lo,
      settings.hi,
    );
    if (d == null) return;
    final fair = fairChances(prices);
    final stats = predict(
      r.fx.home,
      r.fx.away,
      r.lhStats ?? r.lh,
      r.laStats ?? r.la,
    ).byIdMap;
    final market = r.lhMarket == null
        ? null
        : predict(r.fx.home, r.fx.away, r.lhMarket!, r.laMarket!).byIdMap;
    final keep = r.best?.marketId == d.market.id ? r.best : null;
    r.best = _bet(r, d.market, prices, fair, stats, market, keep)
      ..prob = d.chance;
    r.bestWhy = d.why;
    if (settings.deepseekKey.isEmpty) {
      changed();
      return;
    }
    deciding.add(r.fx.id);
    changed();
    try {
      final items = await newsForMatch(r);
      final txt = await DeepSeek(settings.deepseekKey).chat([
        {'role': 'system', 'content': _context(r, items)},
        {
          'role': 'user',
          'content':
              'The math chose this best decision: "${r.best!.label}". ${d.why} '
              'Give your opinion in 2 to 4 short sentences. Use what we learned from past matches. '
              'If you think another bet from the list is clearly better, say which one and why. Do not add RATING lines.',
        },
      ]);
      r.bestWhy = '${d.why}\n\nAI: ${txt.replaceAll(_ratingRe, '').trim()}';
    } on ApiError catch (e) {
      r.bestWhy = '${d.why}\n\n⚠ ${e.message}';
    } catch (_) {}
    deciding.remove(r.fx.id);
    changed();
  }

  // ---------- Odds ----------

  /// Loads bookmaker odds for today and tomorrow. Uses 1 request per
  /// 5 leagues, so the free 250 requests last the month.
  Future<void> refreshOdds({bool force = false}) async {
    if (settings.oddsKey.isEmpty || oddsLoading) return;
    final now = DateTime.now();
    if (!force &&
        oddsTime != null &&
        now.difference(oddsTime!) < const Duration(hours: 8)) {
      return;
    }
    final todo = records.values
        .where(
          (r) =>
              !r.fx.started &&
              r.fx.kickoff.difference(now.toUtc()) <
                  const Duration(hours: 48) &&
              (settings.leagues[r.fx.comp] ?? true),
        )
        .toList();
    if (todo.isEmpty) return;
    oddsLoading = true;
    status = 'Loading odds…';
    notifyListeners();
    final log = <String>[
      'Odds check ${DateTime.now().toString().substring(0, 16)} · bookmaker "${settings.bookmaker}"',
    ];
    oddsLog = log;
    try {
      final api = OddsPapi(settings.oddsKey);
      final (used, limit) = await api.account();
      oddsUsed = used;
      oddsLimit = limit;
      log.add('1. Key works. Requests used: $used of $limit.');
      final comps = todo.map((r) => r.fx.comp).toSet().toList();
      final tids = comps
          .map((c) => tournamentFix[c] ?? oddsTournaments[c])
          .whereType<int>()
          .toList();
      final need = (catalogue.isEmpty ? 1 : 0) + (tids.length / 5).ceil();
      final left = limit - used;
      if (left - need < (force ? 3 : 20)) {
        oddsInfo =
            'Only $left odds requests left this month. Odds update stops to save them. New requests come on the 1st of the month.';
        log.add('✗ Stopped: only $left requests left.');
        return;
      }
      if (catalogue.isEmpty) {
        catalogue = await api.catalogue();
        oddsUsed = oddsUsed! + 1;
      }
      final types = <String, int>{};
      for (final c in catalogue.values) {
        types[c.type] = (types[c.type] ?? 0) + 1;
      }
      log.add(
        '2. Market list: ${catalogue.length} useful markets (${types.entries.map((e) => '${e.key} ${e.value}').join(', ')}).',
      );
      log.add(
        '3. Leagues asked: ${comps.map((c) => '${leagueCodes[c] ?? c} = ${tournamentFix[c] ?? oddsTournaments[c]}').join(', ')}.',
      );
      final fixtures = <OddsFixture>[];
      for (int i = 0; i < tids.length; i += 5) {
        final got = await api.byTournaments(
          tids.sublist(i, min(i + 5, tids.length)),
          settings.bookmaker,
        );
        fixtures.addAll(got);
        oddsUsed = oddsUsed! + 1;
        log.add(
          '4. Request for ids ${tids.sublist(i, min(i + 5, tids.length)).join(', ')}: ${OddsPapi.lastShape} '
          'League ids in the answer: ${got.map((f) => f.tournament).toSet().join(', ')}.',
        );
      }
      // Team names: asked once per league that has new teams
      // (1 request each), then kept on the phone.
      final unknownBy = <int, int>{};
      for (final f in fixtures) {
        for (final id in [f.p1, f.p2]) {
          if (!teamNames.containsKey(id) && f.tournament != null) {
            unknownBy[f.tournament!] = (unknownBy[f.tournament!] ?? 0) + 1;
          }
        }
      }
      for (final t in unknownBy.keys) {
        if (limit - (oddsUsed ?? 0) < 5) break;
        try {
          final names = await api.fixtureNames(t);
          oddsUsed = oddsUsed! + 1;
          teamNames.addAll(names);
          log.add(
            '4b. Team names for league $t: ${names.length} found (${unknownBy[t]} were missing).',
          );
        } on ApiError catch (e) {
          log.add('✗ Team names for league $t: ${e.message}');
        }
      }
      final stillUnknown = {
        for (final f in fixtures) ...[f.p1, f.p2],
      }.where((id) => !teamNames.containsKey(id));
      if (stillUnknown.isNotEmpty &&
          (teamsTime == null ||
              now.difference(teamsTime!) > const Duration(hours: 20))) {
        final all = await api.participants();
        oddsUsed = oddsUsed! + 1;
        teamsTime = now;
        for (final id in stillUnknown) {
          if (all[id] != null) teamNames[id] = all[id]!;
        }
      }
      int found = 0;
      final foundComps = <String>{};
      for (final r in todo) {
        final tid = tournamentFix[r.fx.comp] ?? oddsTournaments[r.fx.comp];
        OddsFixture? best;
        double bs = 0;
        for (final f in fixtures) {
          if (f.id == r.oddsFixtureId) {
            best = f;
            break;
          }
          if (tid != null && f.tournament != null && f.tournament != tid) {
            continue;
          }
          final gap = f.start.difference(r.fx.kickoff).inMinutes.abs();
          if (gap > 180) continue;
          final s1 = nameSim(r.fx.home, teamNames[f.p1] ?? '');
          final s2 = nameSim(r.fx.away, teamNames[f.p2] ?? '');
          // Same kick-off and one team clearly the same: enough
          // ("HSV" = "Hamburger SV" when "Schalke" = "Schalke 04").
          final sameTime =
              gap <= 20 && max(s1, s2) >= 0.6 && min(s1, s2) >= 0.15;
          if (!sameTime && (s1 < 0.34 || s2 < 0.34)) continue;
          if (s1 + s2 > bs) {
            bs = s1 + s2;
            best = f;
          }
        }
        if (best == null || best.odds.isEmpty) {
          // For the check: the closest match, even below the limits.
          OddsFixture? near;
          double ns = -1;
          for (final f in fixtures) {
            final s =
                nameSim(r.fx.home, teamNames[f.p1] ?? '') +
                nameSim(r.fx.away, teamNames[f.p2] ?? '');
            if (s > ns) {
              ns = s;
              near = f;
            }
          }
          if (log.length < 40) {
            log.add(
              best != null
                  ? '✗ ${r.fx.home} – ${r.fx.away}: found, but no ${settings.bookmaker} odds in it.'
                  : near == null
                  ? '✗ ${r.fx.home} – ${r.fx.away}: no match in the answer.'
                  : '✗ ${r.fx.home} – ${r.fx.away}: not found. Closest: ${teamNames[near.p1] ?? near.p1} – ${teamNames[near.p2] ?? near.p2}, '
                        'names ${(ns / 2 * 100).round()}% alike, ${near.start.difference(r.fx.kickoff).inMinutes} min apart, league id ${near.tournament}.',
            );
          }
          continue;
        }
        found++;
        foundComps.add(r.fx.comp);
        r.oddsFixtureId = best.id;
        _applyOdds(r, best.odds);
        _compute(r);
        if (r.quotes.isEmpty && log.length < 40) {
          log.add(
            '✗ ${r.fx.home} – ${r.fx.away}: found with odds, but no market is known. Market ids: ${best.odds.keys.take(8).join(', ')}.',
          );
        }
      }
      log.add(
        '5. Team names known: ${teamNames.length}. Matched with odds: $found of ${todo.length}.',
      );
      oddsTime = now;
      oddsInfo = 'Odds found for $found of ${todo.length} matches.';
      final missing = comps.where((c) => !foundComps.contains(c)).toList();
      if (missing.isNotEmpty) {
        oddsInfo =
            '$oddsInfo No odds yet for: ${missing.map((c) => leagueCodes[c] ?? c).join(', ')}.';
        final fresh = missing.where((c) => !triedComps.contains(c)).toList();
        if (fresh.isNotEmpty) {
          await _fixTournaments(api, fresh);
          log.add(
            '6. Looked for the right league ids of ${fresh.map((c) => leagueCodes[c] ?? c).join(', ')}: ${fresh.map((c) => '${leagueCodes[c] ?? c} = ${tournamentFix[c] ?? 'not found'}').join(', ')}. The next update uses them.',
          );
        }
      }
    } on ApiError catch (e) {
      oddsInfo = e.message;
      log.add('✗ Stopped: ${e.message}');
    } catch (e) {
      oddsInfo = 'Odds problem: $e';
      log.add('✗ Stopped: $e');
    } finally {
      oddsLoading = false;
      status = '';
      changed();
    }
  }

  /// If a league id is wrong, look for the right one (once).
  Future<void> _fixTournaments(OddsPapi api, List<String> comps) async {
    tournamentsTried = true;
    triedComps.addAll(comps);
    const country = {
      'PL': 'england',
      'PD': 'spain',
      'SA': 'italy',
      'BL1': 'germany',
      'FL1': 'france',
      'DED': 'netherlands',
      'PPL': 'portugal',
      'CL': '',
      'EL': '',
      'ECL': '',
    };
    const names = {
      'PL': ['Premier League'],
      'PD': ['LaLiga', 'La Liga'],
      'SA': ['Serie A'],
      'BL1': ['Bundesliga'],
      'FL1': ['Ligue 1'],
      'DED': ['Eredivisie'],
      'PPL': ['Primeira Liga', 'Liga Portugal'],
      'CL': ['UEFA Champions League', 'Champions League'],
      'EL': ['UEFA Europa League', 'Europa League'],
      'ECL': [
        'UEFA Conference League',
        'UEFA Europa Conference League',
        'Conference League',
      ],
    };
    final all = await api.tournaments();
    oddsUsed = (oddsUsed ?? 0) + 1;
    for (final c in comps) {
      for (final t in all) {
        final n = '${t['tournamentName'] ?? t['name'] ?? ''}';
        final cat =
            '${t['categoryName'] ?? t['category'] ?? t['countryName'] ?? ''}'
                .toLowerCase();
        final id = t['tournamentId'] ?? t['id'];
        if (id is! num) continue;
        final same = names[c]!.any(
          (x) => nameWords(x).join(' ') == nameWords(n).join(' '),
        );
        if (same && cat.contains(country[c]!)) {
          if (id.toInt() != oddsTournaments[c]) {
            tournamentFix[c] = id.toInt();
            oddsTime = null; // try again at the next refresh
          }
          break;
        }
      }
    }
  }

  void _applyOdds(MatchRecord r, Map<String, Map<String, double>> raw) {
    final plus = mapOdds(raw, catalogue, hcSign: 1);
    final minus = mapOdds(raw, catalogue, hcSign: -1);
    final fp = fairChances(plus.prices);
    final fit = fitMarket(fp);
    r.hcSign = handicapSign(
      fp,
      fairChances(minus.prices),
      fit?.$1 ?? r.lhStats ?? r.lh,
      fit?.$2 ?? r.laStats ?? r.la,
    );
    final m = r.hcSign == 1 ? plus : minus;
    final prices = {...m.prices, ...eachHalfOdds(m.goal1H, m.goal2H)};
    final now = DateTime.now();
    r.quotes.removeWhere((k, _) => !prices.containsKey(k));
    prices.forEach((id, price) {
      final q = r.quotes[id];
      if (q == null) {
        r.quotes[id] = Quote(price, price, now, now);
      } else {
        q.price = price;
        q.at = now;
      }
    });
  }

  /// After the match: the last odds before kick-off (free requests).
  Future<void> _closingOdds() async {
    if (settings.oddsKey.isEmpty || catalogue.isEmpty) return;
    final now = DateTime.now().toUtc();
    final todo = records.values
        .where(
          (r) =>
              r.fx.finished &&
              !r.closeDone &&
              r.oddsFixtureId != null &&
              now.difference(r.fx.kickoff) > const Duration(hours: 4),
        )
        .take(6)
        .toList();
    final api = OddsPapi(settings.oddsKey);
    for (final r in todo) {
      try {
        final h = await api.history(r.oddsFixtureId!, settings.bookmaker);
        final close = <String, Map<String, double>>{};
        final open = <String, Map<String, double>>{};
        h.forEach((mid, outs) {
          outs.forEach((oid, pts) {
            final before = pts.where((x) => !x.$1.isAfter(r.fx.kickoff));
            if (before.isNotEmpty) (close[mid] ??= {})[oid] = before.first.$2;
            (open[mid] ??= {})[oid] = pts.last.$2;
          });
        });
        final cm = mapOdds(close, catalogue, hcSign: r.hcSign);
        final om = mapOdds(open, catalogue, hcSign: r.hcSign);
        final cp = {...cm.prices, ...eachHalfOdds(cm.goal1H, cm.goal2H)};
        final op = {...om.prices, ...eachHalfOdds(om.goal1H, om.goal2H)};
        for (final b in r.allBets) {
          b.closeOdds = cp[b.marketId];
          final o = op[b.marketId];
          if (o != null &&
              (b.openOdds == null || !r.quotes.containsKey(b.marketId))) {
            b.openOdds = o;
          }
        }
        r.closeDone = true;
      } on ApiError {
        break;
      } catch (_) {
        r.closeDone = true;
      }
    }
  }

  /// Learns again from all finished matches.
  void relearn() {
    learned = learn(records.values);
  }

  Future<void> _updateResults(FootballApi api) async {
    final now = DateTime.now().toUtc();
    final open = records.values
        .where(
          (r) =>
              !isCup(r.fx.comp) &&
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
      fdComps,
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
      final o = outcome(b.marketId, f.ftH!, f.ftA!, f.htH, f.htA);
      b.won = o == Outcome.won ? true : (o == Outcome.lost ? false : null);
      b.res = o == Outcome.back
          ? 'back'
          : (o == Outcome.unknown ? 'unknown' : null);
    }
    for (final c in combos) {
      for (final l in c.legs) {
        if (l.matchId == f.id) {
          final o = outcome(l.marketId, f.ftH!, f.ftA!, f.htH, f.htA);
          // Stake back counts as a winning leg at odds 1.
          l.won = o == Outcome.lost
              ? false
              : (o == Outcome.unknown ? null : true);
        }
      }
    }
  }

  /// Settings changed (odds range): new app bets for matches not started.
  void recomputeOpen() {
    for (final r in records.values) {
      if (!r.fx.started) _compute(r);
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
    final prices = pricesOf(r);
    String odds(String id) {
      final q = r.quotes[id];
      if (q == null) return 'no bookmaker odds';
      final est = id.startsWith('GBH') ? ' (estimated)' : '';
      final mv = q.open == q.price
          ? ''
          : ', opened at ${q.open.toStringAsFixed(2)}';
      return '${settings.bookmaker} odds ${q.price.toStringAsFixed(2)}$est$mv';
    }

    String bet(String who, Bet b) {
      final parts = [
        '$who: "${b.label}" (${who == 'Best decision' ? 'app + user chance' : 'app chance'} ${pct(b.prob)}, ${odds(b.marketId)}',
      ];
      if (b.statsP != null) parts.add('statistics alone ${pct(b.statsP!)}');
      if (b.marketP != null) parts.add('bookmaker alone ${pct(b.marketP!)}');
      if (b.myPct != null) parts.add('user gives it ${b.myPct}%');
      return '${parts.join(', ')})';
    }

    final bets = <String>[
      for (int i = 0; i < r.app.length; i++)
        bet(i == 0 ? 'App bet (safest)' : 'App bet (bigger odds)', r.app[i]),
      for (final b in r.picks) bet('User pick', b),
      if (r.best != null) bet('Best decision', r.best!),
    ];
    return '''
You help the user choose football bets. Write in simple English (B2 level), with short sentences and short paragraphs. No tables.
Rules:
- Use ONLY the statistics, chances and news headlines below. Never invent injuries, news, line-ups or numbers.
- If there is no news about a team, say "No news found" for that team.
- Be honest. If a bet looks weak, say it clearly and say why.
- The user's odds range is ${settings.lo.toStringAsFixed(2)} to ${settings.hi.toStringAsFixed(2)}.
- The app chance mixes season statistics (Poisson model) with the bookmaker odds (margin removed). Value = chance × odds − 1; positive value is good.
- Odds that dropped a lot before the match often mean that money came on that bet.

What we learned from past matches:
${memory()}

Match: ${r.fx.home} vs ${r.fx.away} (${r.fx.compName}), ${ymd(k)} ${k.hour.toString().padLeft(2, '0')}:${k.minute.toString().padLeft(2, '0')}.
Likely score: ${p.likelyH}-${p.likelyA}.
Statistics:
${r.why.map((w) => '- $w').join('\n')}
Expected goals: statistics ${(r.lhStats ?? r.lh).toStringAsFixed(2)}-${(r.laStats ?? r.la).toStringAsFixed(2)}${r.lhMarket == null ? '' : ', bookmaker ${r.lhMarket!.toStringAsFixed(2)}-${r.laMarket!.toStringAsFixed(2)}'}, used ${r.lh.toStringAsFixed(2)}-${r.la.toStringAsFixed(2)}.
App chances for all bets:
${p.markets.map((m) => '- ${m.label}: ${pct(m.p)}${prices[m.id] == null ? ' (fair odds ${m.fairOdds.toStringAsFixed(2)})' : ' (${odds(m.id)}, value ${signedPct(m.p * prices[m.id]! - 1)})'}').join('\n')}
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

  static final _checkRe = RegExp(
    r'^\s*CHECK\s*\|\s*([^|\n]+?)\s*(?:\|\s*(.*))?$',
    multiLine: true,
  );
  static final _factRe = RegExp(
    r'^\s*FACT\s*\|\s*(\d+)\s*\|\s*(.+)$',
    multiLine: true,
  );

  /// Chat with Utayac. When the user tells it something new, Utayac checks it
  /// against the news and the data, and tells the agent what is confirmed.
  Future<void> sendGeneral(String text) async {
    if (generalThinking || text.trim().isEmpty) return;
    general.add(ChatMsg('user', text.trim(), DateTime.now()));
    generalThinking = true;
    changed();
    try {
      await _loadNewsIfOld();
      final up = [...matchesOn(0), ...matchesOn(1)];
      final lines = up
          .map((r) {
            final p = predictionFor(r);
            final d = danger(r);
            return '- [${r.fx.id}] ${r.fx.home} vs ${r.fx.away} (${r.fx.compName}): '
                'home ${pct(p.home)}, draw ${pct(p.draw)}, away ${pct(p.away)}, both score ${pct(p.btts)}. '
                'Utayac bets: ${r.app.map((b) => '${b.label} ${pct(b.prob)}${b.odds == null ? '' : ' @${b.odds!.toStringAsFixed(2)}'}').join(', ')}. '
                '${r.picks.isEmpty ? '' : 'User picks: ${r.picks.map((b) => b.label).join(', ')}. '}'
                '${r.best == null ? '' : 'Agent bet: ${r.best!.label}. '}'
                'Danger ${d.label}: ${d.text}${r.note.isEmpty ? '' : ' Notes: ${r.note}'}'
                '${isCup(r.fx.comp) ? ' ${cupLines(r).replaceAll('\n', ' ')}' : ''}';
          })
          .join('\n');
      final heads = news
          .take(60)
          .map(
            (n) =>
                '- [${n.source}${n.date == null ? '' : ', ${ymd(n.date!)}'}] ${n.title}',
          )
          .join('\n');
      final sys =
          '''
You are Utayac, the football assistant in a betting app. You work with the app's agent, who makes the final bets.
Write in simple English (B2 level), short sentences, no tables. You can discuss and argue, but stay honest.
Use ONLY the numbers and news below. Never invent news, injuries, line-ups or numbers. If you don't know, say so.
When the user tells you a fact (an injury, a line-up, news), CHECK it against the news headlines below:
- The FIRST line of your answer must be exactly one of:
  CHECK|confirmed|<the sources that say it>
  CHECK|not confirmed|<short reason>
  CHECK|none   (when the user gave no fact to check)
- If a fact is confirmed and it is about one of the matches below, add one line: FACT|<match number in brackets>|<the fact in a few words>
  The agent will use it. Then say how it changes the chances.
- If it is not confirmed, say you keep it as the user's opinion.
The user's odds range is ${settings.lo.toStringAsFixed(2)} to ${settings.hi.toStringAsFixed(2)}. In a combo, chances multiply.
Matches today and tomorrow:
${lines.isEmpty ? '(no matches loaded)' : lines}
News headlines:
${heads.isEmpty ? '(none loaded)' : heads}
What we learned from past matches:
${memory()}''';
      final msgs = <Map<String, String>>[
        {'role': 'system', 'content': sys},
        ...general.reversed
            .take(16)
            .toList()
            .reversed
            .map(
              (c) => {
                'role': c.role == 'user' ? 'user' : 'assistant',
                'content': c.text.startsWith('§')
                    ? c.text.substring(c.text.indexOf('\n') + 1)
                    : c.text,
              },
            ),
      ];
      var reply = await DeepSeek(settings.deepseekKey).chat(msgs);
      for (final m in _factRe.allMatches(reply)) {
        final r = records[int.parse(m.group(1)!)];
        if (r != null) {
          final f = 'Checked by Utayac: ${m.group(2)!.trim()}';
          r.note = r.note.isEmpty ? f : '${r.note}\n$f';
        }
      }
      reply = reply.replaceAll(_factRe, '');
      final c = _checkRe.firstMatch(reply);
      var head = '';
      if (c != null) {
        final kind = c.group(1)!.toLowerCase();
        final why = (c.group(2) ?? '').trim();
        if (kind.startsWith('confirmed')) head = '§c|$why\n';
        if (kind.startsWith('not')) head = '§n|$why\n';
        reply = reply.replaceAll(_checkRe, '');
      }
      general.add(ChatMsg('ai', head + reply.trim(), DateTime.now()));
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
                '${[for (final a in r.app) b('App', a), for (final y in r.picks) b('User', y), if (r.best != null) b('Best decision', r.best!)].join('; ')}. '
                'Stats before the match: ${r.why.join(' ')} User view: ${r.note.isEmpty ? '-' : r.note}';
          })
          .join('\n');
      final txt = await DeepSeek(settings.deepseekKey).chat([
        {
          'role': 'system',
          'content': 'You review football bets after the match with the user, to learn from mistakes. Simple English (B2), 1 to 3 short sentences per match. Say who was right (app, user, best decision) and give one useful lesson. Use only the facts given; do not invent injuries or events.',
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

  /// Safest bets for a combo: today and tomorrow, not started.
  List<(MatchRecord, Market, double?)> comboCandidates() {
    final out = <(MatchRecord, Market, double?)>[];
    for (final r in [...matchesOn(0), ...matchesOn(1)]) {
      if (r.fx.started) continue;
      final prices = pricesOf(r);
      final m = comboCandidate(predictionFor(r), prices);
      if (m != null) out.add((r, m, prices[m.id]));
    }
    out.sort((a, b) => b.$2.p.compareTo(a.$2.p));
    return out;
  }

  // ---------- History ----------

  /// What the app learned, for the AI.
  String memory() {
    final s = scores();
    final lessons =
        (records.values.where((r) => r.lesson != null).toList()
              ..sort((a, b) => b.fx.kickoff.compareTo(a.fx.kickoff)))
            .take(6)
            .map((r) => '${r.fx.home} vs ${r.fx.away}: ${r.lesson}')
            .toList();
    final text = memoryText(learned, {
      for (final e in s.entries) e.key: (e.value.won, e.value.n),
    }, lessons);
    if (rules.isEmpty) return text;
    return '$text\nRules from the history agent (follow them, and say when a bet breaks one):\n${rules.map((x) => '- $x').join('\n')}';
  }

  // ---------- History agent ----------

  /// Finished matches where a bet was made, newest first.
  List<MatchRecord> get settledMatches =>
      records.values
          .where((r) => r.fx.finished && r.allBets.any((b) => b.won != null))
          .toList()
        ..sort((a, b) => b.fx.kickoff.compareTo(a.fx.kickoff));

  /// New finished matches since the agent's last report.
  int get agentNew => max(0, settledMatches.length - agentSeen);

  /// The whole history as text for the agent: one line per match.
  String historyText({int maxMatches = 120}) {
    String bet(String who, Bet b) {
      final q = b.openOdds != null && b.odds != null && b.openOdds != b.odds
          ? ', opened ${b.openOdds!.toStringAsFixed(2)}'
          : '';
      return '$who "${b.label}" chance ${pct(b.prob)}'
          '${b.myPct != null ? ', user ${b.myPct}%' : ''}'
          '${b.odds != null ? ', odds ${b.odds!.toStringAsFixed(2)}$q' : ''}'
          ' = ${b.won! ? 'WON' : 'LOST'}';
    }

    final all = settledMatches;
    final lines = all.take(maxMatches).map((r) {
      final f = r.fx;
      final bets = [
        for (final b in r.app.where((b) => b.won != null)) bet('App', b),
        for (final b in r.picks.where((b) => b.won != null)) bet('User', b),
        if (r.best?.won != null) bet('Best decision', r.best!),
      ];
      return '${ymd(f.kickoff.toLocal())} ${f.comp}: ${f.home} ${f.ftH}-${f.ftA} ${f.away}'
          ' (half-time ${f.htH ?? '?'}-${f.htA ?? '?'}; expected goals ${r.lh.toStringAsFixed(1)}-${r.la.toStringAsFixed(1)}). '
          '${bets.join('; ')}.'
          '${r.note.isEmpty ? '' : ' User view: ${r.note}.'}'
          '${r.lesson == null ? '' : ' Lesson: ${r.lesson}'}';
    });
    final sc = scores();
    final types = byGroup().entries
        .map(
          (e) =>
              '${e.key}: app ${e.value[0].won}/${e.value[0].n}, user ${e.value[1].won}/${e.value[1].n}',
        )
        .join('; ');
    final cs = combos
        .where((c) => c.won != null)
        .take(20)
        .map(
          (c) =>
              '${c.legs.length} picks, chance ${pct(c.prob)}${c.odds == null ? '' : ', odds ${c.odds!.toStringAsFixed(2)}'} = ${c.won! ? 'WON' : 'LOST'}',
        )
        .join('; ');
    return '''
Totals and what the math learned:
${memoryText(learned, {for (final e in sc.entries) e.key: (e.value.won, e.value.n)}, const [])}
Units won or lost (1 unit per bet, bets with odds only): ${sc.entries.map((e) => '${e.key} ${e.value.units >= 0 ? '+' : ''}${e.value.units.toStringAsFixed(2)}').join(', ')}.
By bet type (won/played): ${types.isEmpty ? 'no data' : types}.
Combos: ${cs.isEmpty ? 'none finished' : cs}.
Matches, newest first (${all.length} in total):
${lines.join('\n')}''';
  }

  static const _agentSystem = '''
You are the history agent of a football betting app. You read the user's full betting history and help the user and the app learn from it.
Write in simple English (B2 level), short sentences, no tables.
Use ONLY the history given. Never invent matches, results, news or numbers. Count carefully.
Be honest: with fewer than 30 bets, say clearly that the sample is small and patterns may be luck.
"App" = the app's own bets. "User" = the user's picks. "Best decision" = the mix of both.''';

  static final _ruleRe = RegExp(r'^\s*RULE\s*\|\s*(.+)$', multiLine: true);

  /// The agent studies the whole history: report + rules for the next bets.
  Future<void> agentStudy() async {
    if (agentBusy) return;
    final n = settledMatches.length;
    if (n == 0) return;
    agentBusy = true;
    changed();
    try {
      final txt = await DeepSeek(settings.deepseekKey).chat([
        {'role': 'system', 'content': _agentSystem},
        {
          'role': 'user',
          'content': '''
Study this history and write a report with these 4 short parts:
1. What works (bet types, odds, leagues or situations that win).
2. What loses.
3. Mistakes that repeat (for the app, and for the user).
4. Who to trust more now: the app, the user, or the best decision.

Then write 3 to 6 rules for the next bets. Each rule on its own line, exactly like this:
RULE|<one short, clear rule that follows from the history>
Only write a rule if the history supports it. If the history is too small, write fewer rules and make them careful.

History:
${historyText()}''',
        },
      ]);
      rules = _ruleRe
          .allMatches(txt)
          .map((m) => m.group(1)!.trim())
          .where((x) => x.isNotEmpty)
          .take(6)
          .toList();
      agentReport = txt.replaceAll(_ruleRe, '').trim();
      agentTime = DateTime.now();
      agentSeen = n;
    } on ApiError catch (e) {
      agentChat.add(ChatMsg('ai', '⚠ ${e.message}', DateTime.now()));
    } catch (e) {
      agentChat.add(
        ChatMsg('ai', '⚠ Something went wrong: $e', DateTime.now()),
      );
    }
    agentBusy = false;
    changed();
  }

  /// Ask the agent a question about the history.
  Future<void> agentAsk(String text) async {
    if (agentBusy || text.trim().isEmpty) return;
    agentChat.add(ChatMsg('user', text.trim(), DateTime.now()));
    agentBusy = true;
    changed();
    try {
      final reply = await DeepSeek(settings.deepseekKey).chat([
        {
          'role': 'system',
          'content':
              '$_agentSystem\n${rules.isEmpty ? '' : 'Your current rules:\n${rules.map((x) => '- $x').join('\n')}\n'}History:\n${historyText()}',
        },
        ...agentChat.reversed
            .take(12)
            .toList()
            .reversed
            .where((c) => !c.text.startsWith('⚠'))
            .map(
              (c) => {
                'role': c.role == 'user' ? 'user' : 'assistant',
                'content': c.text,
              },
            ),
      ]);
      agentChat.add(ChatMsg('ai', reply, DateTime.now()));
    } on ApiError catch (e) {
      agentChat.add(ChatMsg('ai', '⚠ ${e.message}', DateTime.now()));
    } catch (e) {
      agentChat.add(
        ChatMsg('ai', '⚠ Something went wrong: $e', DateTime.now()),
      );
    }
    agentBusy = false;
    changed();
  }

  void removeRule(String r) {
    rules.remove(r);
    changed();
  }

  String historyLine() {
    final s = scores();
    return s.entries
        .map((e) => '${e.key} ${e.value.won}/${e.value.n}')
        .join(', ');
  }

  // ---------- Europa League and Conference League ----------

  /// Reads the old cup seasons shipped with the app (once).
  Future<void> loadCupArchive() async {
    if (cupArchive != null) return;
    try {
      cupArchive = CupArchive.parse(
        await rootBundle.loadString('assets/cups.json'),
      );
      for (final e in cupArchive!.teams.entries) {
        clubs.putIfAbsent(e.key, () => e.value);
      }
      _cupChanged();
    } catch (_) {}
  }

  void _cupChanged() {
    _cupAll = null;
    _leagues.remove('EUR');
    _domestic.clear();
    _details.clear();
  }

  /// Every cup match we know: old seasons plus this season.
  List<CupGame> get cupGames {
    if (_cupAll != null) return _cupAll!;
    final m = <int, CupGame>{
      for (final g in cupArchive?.games ?? const <CupGame>[]) g.id: g,
      ...cupLive,
    };
    return _cupAll = m.values.toList()
      ..sort((a, b) => a.kickoff.compareTo(b.kickoff));
  }

  /// Loads 7 days back and 7 days ahead of the chosen cups. Cups play on
  /// Tuesday, Wednesday and Thursday, so only those days are asked.
  Future<List<Fixture>> _loadCups(DateTime today) async {
    final out = <Fixture>[];
    if (cupComps.isEmpty) return out;
    status = 'Loading Europa / Conference League…';
    notifyListeners();
    for (final c in cupComps) {
      for (int d = -7; d <= 7; d++) {
        final day = today.add(Duration(days: d));
        if (day.weekday < DateTime.tuesday || day.weekday > DateTime.thursday) {
          continue;
        }
        final r = await loadCupDay(c, day, leagueCodes[c] ?? c);
        if (r == null) continue;
        _addCupDay(r);
        out.addAll(r.fixtures);
      }
    }
    return out;
  }

  void _addCupDay(CupDay r) {
    for (final g in r.games) {
      cupLive[g.id] = g;
    }
    clubs.addAll(r.teams);
    _cupChanged();
  }

  /// Cup matches older than the calendar that still wait for a result.
  Future<void> _updateCupResults() async {
    final now = DateTime.now().toUtc();
    final open = records.values
        .where(
          (r) =>
              isCup(r.fx.comp) &&
              !r.fx.finished &&
              r.fx.status != 'VOID' &&
              now.difference(r.fx.kickoff) >
                  const Duration(hours: 2, minutes: 15),
        )
        .toList();
    final days = <String, (String, DateTime)>{};
    for (final r in open) {
      final k = r.fx.kickoff;
      days['${r.fx.comp}${k.year}-${k.month}-${k.day}'] = (
        r.fx.comp,
        DateTime(k.year, k.month, k.day),
      );
    }
    for (final (c, day) in days.values) {
      final res = await loadCupDay(c, day, leagueCodes[c] ?? c);
      if (res == null) continue;
      _addCupDay(res);
      for (final f in res.fixtures) {
        final r = records[f.id];
        if (r == null) continue;
        r.fx.status = f.status;
        r.fx.ftH = f.ftH;
        r.fx.ftA = f.ftA;
        r.fx.htH = f.htH;
        r.fx.htA = f.htA;
        if (r.fx.finished) _settle(r);
      }
    }
    for (final r in open) {
      if (!r.fx.finished && now.difference(r.fx.kickoff).inDays >= 4) {
        r.fx.status = 'VOID';
      }
    }
  }

  /// Finished cup games of the last two seasons, both cups together.
  List<Played> cupPlayed() {
    final from = DateTime.now().toUtc().subtract(const Duration(days: 540));
    return [
      for (final g in cupGames)
        if (g.finished && g.kickoff.isAfter(from)) g.played,
    ];
  }

  /// Cup numbers of all teams (last two seasons) for expected goals.
  LeagueStats cupPool() {
    final l = _leagues['EUR'];
    if (l != null) return l;
    final fx = [
      for (final p in cupPlayed())
        Fixture(
          id: 0,
          comp: 'EUR',
          compName: '',
          kickoff: p.kickoff,
          home: '',
          away: '',
          homeId: p.homeId,
          awayId: p.awayId,
          status: 'FINISHED',
          ftH: p.ftH,
          ftA: p.ftA,
        ),
    ];
    return _leagues['EUR'] = LeagueStats.fromMatches(fx);
  }

  /// The same club in one of our 7 leagues, found by name.
  int? domesticId(int cupTeam) {
    if (_domestic.containsKey(cupTeam)) return _domestic[cupTeam];
    final name = clubs[cupTeam];
    int? best;
    if (name != null) {
      // A club plays only one European cup a season: not a Champions League team.
      final inCl = <int>{
        for (final e in statsCache['CL'] ?? const <List<int>>[]) ...[
          e[0],
          e[1],
        ],
      };
      double bs = 0.8;
      for (final c in leagueCodes.keys) {
        if (c == 'CL' || isCup(c)) continue;
        final ids = <int>{
          for (final e in statsCache[c] ?? const <List<int>>[]) ...[e[0], e[1]],
        };
        for (final id in ids) {
          if (inCl.contains(id)) continue;
          final s = nameSim(name, clubs[id] ?? '');
          if (s > bs) {
            bs = s;
            best = id;
          }
        }
      }
    }
    return _domestic[cupTeam] = best;
  }

  /// Expected goals for a cup match: the team's own league numbers when we
  /// have them, else its cup numbers from the last two seasons.
  Expected _cupExpected(Fixture f) {
    (int, LeagueStats) side(int id) {
      final d = domesticId(id);
      if (d != null) {
        for (final c in leagueCodes.keys) {
          if (c == 'CL' || isCup(c)) continue;
          final l = league(c);
          final t = l?.teams[d];
          if (t != null && t.homeN + t.awayN >= 4) return (d, l!);
        }
      }
      return (id, cupPool());
    }

    final (h, lh) = side(f.homeId);
    final (a, la) = side(f.awayId);
    final proxy = Fixture(
      id: f.id,
      comp: f.comp,
      compName: f.compName,
      kickoff: f.kickoff,
      home: f.home,
      away: f.away,
      homeId: h,
      awayId: a,
    );
    final e = expectedGoals(proxy, lh, la);
    final why = [
      if (lh.teams.containsKey(h) && h == f.homeId)
        '${f.home}: numbers from European cup games (last 2 seasons).',
      if (la.teams.containsKey(a) && a == f.awayId)
        '${f.away}: numbers from European cup games (last 2 seasons).',
      if (h != f.homeId) '${f.home}: numbers from its own league.',
      if (a != f.awayId) '${f.away}: numbers from its own league.',
      ...e.why,
    ];
    return Expected(e.lh, e.la, why);
  }

  /// League-phase table of this season for one cup.
  List<Standing> cupTable(String comp) {
    final season = cupSeason(DateTime.now());
    return tableOf([
      for (final g in cupGames)
        if (g.comp == comp &&
            g.finished &&
            g.leaguePhase &&
            cupSeason(g.kickoff) == season)
          g.played,
    ]);
  }

  CupGame? cupGameOf(MatchRecord r) => cupLive[r.fx.id];

  /// A team's European record (last 2 seasons), for the agent and Utayac.
  String cupRecord(int team, String name) {
    final t = TeamDetail.of(team, cupPlayed(), true);
    if (t.n == 0) return '$name: no European cup games in the last 2 seasons.';
    final w = t.games.where((g) => g.gf > g.ga).length;
    final dr = t.games.where((g) => g.gf == g.ga).length;
    return '$name in Europe (last 2 seasons): ${t.n} games, $w W $dr D ${t.n - w - dr} L, '
        'goals ${t.gfPer.toStringAsFixed(1)} for and ${t.gaPer.toStringAsFixed(1)} against per game, '
        'both scored ${pct(t.btts)}, over 2.5 ${pct(t.over25)}, last games ${t.form}.';
  }

  /// Extra lines for a cup match: European record and own league.
  String cupLines(MatchRecord r) {
    if (!isCup(r.fx.comp)) return '';
    final b = StringBuffer();
    for (final (id, name) in [
      (r.fx.homeId, r.fx.home),
      (r.fx.awayId, r.fx.away),
    ]) {
      b.writeln(cupRecord(id, name));
      final d = domesticId(id);
      if (d != null) {
        final c = leagueFor(d, 'CL');
        final t = TeamDetail.of(d, played(c), true);
        if (t.n > 0) {
          b.writeln(
            '$name in ${leagueCodes[c] ?? c}: position ${t.position ?? '?'} of ${t.teams ?? '?'}, last games ${t.form}.',
          );
        }
      }
    }
    return b.toString().trim();
  }

  /// Odds Lab: how cup games ended, per cup, in old seasons and this one.
  Map<String, CupStudy> cupStudy() {
    final out = {'EL': CupStudy(), 'ECL': CupStudy()};
    for (final g in cupGames) {
      out[g.comp]?.add(g);
    }
    return out;
  }

  // ---------- Team details ----------

  /// League results for a competition.
  List<Played> played(String comp) =>
      (statsCache[comp] ?? []).map(Played.fromRow).toList();

  /// The league whose table we use for a team (its own league for the
  /// Champions League).
  String leagueFor(int teamId, String comp) {
    if (comp != 'CL') return comp;
    for (final c in leagueCodes.keys) {
      if (c == 'CL' || isCup(c)) continue;
      if ((statsCache[c] ?? []).any((e) => e[0] == teamId || e[1] == teamId)) {
        return c;
      }
    }
    return comp;
  }

  final Map<String, TeamDetail> _details = {};

  TeamDetail teamDetail(MatchRecord r, bool home) {
    final id = home ? r.fx.homeId : r.fx.awayId;
    if (isCup(r.fx.comp)) {
      // Form from European games; position from this season's league phase.
      final key = 'cup/$id/${r.fx.comp}/${cupGames.length}/$home';
      return _details[key] ??= () {
        final t = cupTable(r.fx.comp);
        final i = t.indexWhere((x) => x.team == id);
        return TeamDetail(
          id,
          gamesOf(id, cupPlayed()),
          home,
          i < 0 ? null : i + 1,
          t.length,
          i < 0 ? null : t[i],
        );
      }();
    }
    final comp = leagueFor(id, r.fx.comp);
    final key = '$id/$comp/${statsTime[comp]}/${statsCache[comp]?.length}';
    return _details[key] ??= TeamDetail.of(id, played(comp), home);
  }

  String clubName(int id) => clubs[id] ?? '?';

  /// The team's next game after this one, from the loaded fixtures.
  (int, String)? nextGame(MatchRecord r, int teamId) {
    MatchRecord? best;
    for (final o in records.values) {
      if (o.fx.id == r.fx.id || !o.fx.kickoff.isAfter(r.fx.kickoff)) continue;
      if (o.fx.homeId != teamId && o.fx.awayId != teamId) continue;
      if (best == null || o.fx.kickoff.isBefore(best.fx.kickoff)) best = o;
    }
    if (best == null) return null;
    final days = best.fx.kickoff.difference(r.fx.kickoff).inHours ~/ 24;
    return (days, '${best.fx.home} – ${best.fx.away} (${best.fx.compName})');
  }

  Stake stake(MatchRecord r, bool home) {
    final id = home ? r.fx.homeId : r.fx.awayId;
    final n = nextGame(r, id);
    if (isCup(r.fx.comp)) {
      final t = teamDetail(r, home);
      final notes = [
        if (t.winStreak >= 3) '${t.winStreak} wins in a row',
        if (t.winless >= 4) 'no win in ${t.winless} games',
      ];
      final g = cupGameOf(r);
      return cupStakeOf(
        id,
        cupTable(r.fx.comp),
        leaguePhase: g == null || g.leaguePhase,
        stage: g?.stage ?? '',
        nextGameDays: n?.$1,
        nextGameName: n?.$2,
        form: notes.isEmpty ? '' : ' Form: ${notes.join(', ')}.',
      );
    }
    return stakeOf(
      teamDetail(r, home),
      nextGameDays: n?.$1,
      nextGameName: n?.$2,
      cup: r.fx.comp == 'CL',
    );
  }

  Danger danger(MatchRecord r) {
    final p = predictionFor(r);
    return dangerOf(
      r.fx.home,
      r.fx.away,
      stake(r, true),
      stake(r, false),
      p.home,
      p.away,
    );
  }

  static const _injuryWords = [
    'injur',
    'ruled out',
    ' out for',
    'doubt',
    'miss ',
    'misses',
    'suspend',
    'ban ',
    'hamstring',
    'knee',
    'ankle',
    'fitness',
    'sidelined',
    'surgery',
  ];
  static const _lineupWords = [
    'line-up',
    'lineup',
    'line up',
    'starting xi',
    'team news',
    'starts',
  ];

  /// News about injuries and line-ups for a match.
  (List<NewsItem>, List<NewsItem>) teamNews(MatchRecord r) {
    final all = newsFor(news, r.fx.home, r.fx.away);
    bool has(NewsItem n, List<String> w) {
      final t = '${n.title} ${n.desc}'.toLowerCase();
      return w.any(t.contains);
    }

    return (
      all.where((n) => has(n, _injuryWords)).toList(),
      all.where((n) => has(n, _lineupWords)).toList(),
    );
  }

  // ---------- Combos: you, Utayac and the agent ----------

  String dayKey(int offset) {
    final n = DateTime.now();
    return ymd(DateTime(n.year, n.month, n.day).add(Duration(days: offset)));
  }

  ComboLeg _leg(MatchRecord r, Bet b, {String? was, String? why}) => ComboLeg(
    r.fx.id,
    b.marketId,
    b.label,
    '${r.fx.home} – ${r.fx.away}',
    b.prob,
    odds: b.odds,
    was: was,
    why: why,
  );

  List<ComboLeg> _yourLegs(int offset) => [
    for (final r in matchesOn(offset))
      for (final b in r.picks) _leg(r, b),
  ];

  List<ComboLeg> _utayacLegs(int offset) {
    final out = <ComboLeg>[];
    for (final r in matchesOn(offset)) {
      if (r.app.isEmpty || danger(r).high) continue;
      // The odds zone that wins most (Odds Lab): 1.21 to 1.60.
      final b = r.app.firstWhere((b) {
        final o = b.odds ?? 1 / b.prob;
        return o > 1.2 && o <= 1.6;
      }, orElse: () => r.app.first);
      out.add(_leg(r, b));
    }
    out.sort((a, b) => b.prob.compareTo(a.prob));
    return out.take(3).toList();
  }

  List<ComboLeg> _agentLegs(int offset, List<ComboLeg> yours) {
    if (yours.isEmpty) return _utayacLegs(offset);
    final out = <ComboLeg>[];
    for (final l in yours) {
      final r = records[l.matchId]!;
      final better = l.prob >= 0.72
          ? null
          : r.app.where((b) => b.prob > l.prob + 0.04).firstOrNull;
      final leg = better == null
          ? l
          : _leg(
              r,
              better,
              was: '${l.label} ${(l.odds ?? 1 / l.prob).toStringAsFixed(2)}',
              why: groupOf(l.marketId) == 'Win'
                  ? 'A win is risky here. This bet has a much better chance.'
                  : ((l.odds ?? 0) > 1.8
                        ? 'Odds above 1.80 lose too often in a combo.'
                        : 'This bet on the same match is safer.'),
            );
      if (!out.any(
        (x) => x.matchId == leg.matchId && x.marketId == leg.marketId,
      )) {
        out.add(leg);
      }
    }
    return out;
  }

  /// Keeps today's and tomorrow's combos up to date until the first match
  /// of a combo starts. Then the combo is fixed and waits for its results.
  void syncCombos() {
    for (final d in [0, 1]) {
      final day = dayKey(d);
      final yours = _yourLegs(d);
      final legs = {
        'you': yours,
        'utayac': _utayacLegs(d),
        'agent': _agentLegs(d, yours),
      };
      legs.forEach((who, l) {
        final c = combos.where((c) => c.who == who && c.day == day).firstOrNull;
        if (c != null &&
            c.legs.any((x) => records[x.matchId]?.fx.started ?? true)) {
          return;
        }
        if (l.isEmpty) {
          if (c != null) combos.remove(c);
          return;
        }
        if (c == null) {
          combos.add(Combo(DateTime.now(), l, who: who, day: day));
        } else {
          c.legs = l;
        }
      });
    }
  }

  Combo? comboFor(String who, int offset) =>
      combos.where((c) => c.who == who && c.day == dayKey(offset)).firstOrNull;

  /// Combos won and finished, per player.
  (int, int) comboRecord(String who) {
    final done = combos.where((c) => c.who == who && c.won != null);
    return (done.where((c) => c.won!).length, done.length);
  }

  /// Delete one of your bets (from the combo and from your picks).
  void removePick(int matchId, String marketId) {
    final r = records[matchId];
    if (r == null || r.fx.started) return;
    r.picks.removeWhere((b) => b.marketId == marketId);
    changed();
  }

  // ---------- The agent's own bets ----------

  bool agentDeciding = false;
  String? agentInfo;
  static final _agentRe = RegExp(
    r'^\s*AGENT\s*\|\s*(\d+)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*(.+)$',
    multiLine: true,
  );

  /// The math choice: the best mix of chance and odds among Utayac's bets
  /// and yours, careful with dangerous games.
  Bet? _agentMath(MatchRecord r) {
    final d = danger(r);
    final c = <String, Bet>{
      for (final b in [...r.app, ...r.picks]) b.marketId: b,
    };
    if (c.isEmpty) return null;
    double score(Bet b) {
      final o = b.odds ?? 1 / b.prob;
      var s = b.prob * o - 1;
      if (r.app.any((x) => x.marketId == b.marketId) &&
          r.picks.any((x) => x.marketId == b.marketId)) {
        s += 0.03;
      }
      if (d.high && groupOf(b.marketId) == 'Win') s -= 0.1;
      if (b.prob < 0.55) s -= 0.2;
      return s;
    }

    final list = c.values.toList()
      ..sort((a, b) => score(b).compareTo(score(a)));
    return list.first;
  }

  /// The agent decides all of a day's matches: one AI call for the day.
  Future<void> agentDecide(int offset) async {
    if (agentDeciding) return;
    final ms = matchesOn(offset).where((r) => !r.fx.started).toList();
    if (ms.isEmpty) return;
    agentDeciding = true;
    agentInfo = null;
    changed();
    // 1. Math first, so there is always a decision.
    for (final r in ms) {
      final b = _agentMath(r);
      if (b == null) continue;
      r.best = Bet(
        b.marketId,
        b.label,
        b.prob,
        odds: b.odds,
        statsP: b.statsP,
        marketP: b.marketP,
        openOdds: b.openOdds,
      );
      r.bestWhy =
          'Numbers: ${pct(b.prob)} chance${b.odds == null ? '' : ', odds ${b.odds!.toStringAsFixed(2)}, value ${signedPct(b.prob * b.odds! - 1)}'}.';
      r.feel = null;
    }
    // 2. Then the AI: it may choose any bet, and adds its feeling.
    if (settings.deepseekKey.isNotEmpty) {
      try {
        await _loadNewsIfOld();
        final txt = await DeepSeek(settings.deepseekKey).chat([
          {'role': 'system', 'content': _agentDayPrompt(ms)},
          {
            'role': 'user',
            'content':
                'Decide every match. One line per match, exactly:\n'
                'AGENT|<match number>|<bet id from its list>|<feeling: Calm game, Hot game, Trap game, Revenge game, Tired team or Must-win game>|<one sentence for the feeling> REASON: <one or two sentences with the numbers that decide>',
          },
        ]);
        for (final m in _agentRe.allMatches(txt)) {
          final r = records[int.parse(m.group(1)!)];
          if (r == null || r.fx.started) continue;
          final mk = predictionFor(r).byId(m.group(2)!.trim());
          if (mk == null) continue;
          final prices = pricesOf(r);
          final rest = m.group(4)!.trim();
          final i = rest.indexOf('REASON:');
          final feelText = (i < 0 ? rest : rest.substring(0, i)).trim();
          final reason = i < 0 ? '' : rest.substring(i + 7).trim();
          r.best = Bet(
            mk.id,
            mk.label,
            mk.p,
            odds: prices[mk.id],
            openOdds: r.quotes[mk.id]?.open,
          );
          r.bestWhy =
              'Numbers: ${pct(mk.p)} chance${prices[mk.id] == null ? '' : ', odds ${prices[mk.id]!.toStringAsFixed(2)}, value ${signedPct(mk.p * prices[mk.id]! - 1)}'}. $reason'
                  .trim();
          r.feel = '${m.group(3)!.trim()}|$feelText';
        }
      } on ApiError catch (e) {
        agentInfo =
            'The AI could not answer (${e.message}). The agent used the math only.';
      } catch (e) {
        agentInfo = 'The AI could not answer. The agent used the math only.';
      }
    } else {
      agentInfo =
          'No DeepSeek key: the agent used the math only, without feeling.';
    }
    agentDeciding = false;
    changed();
  }

  String _agentDayPrompt(List<MatchRecord> ms) {
    final b = StringBuffer('''
You are the agent of a football betting app. You make your own decision for each match: one bet.
You may choose ANY bet from the match's list, even one that neither Utayac nor the user chose.
Decide with the numbers first (chance, odds, value = chance × odds − 1), then the situation: what is at stake, danger, form, news.
Some games are played with feelings (derby, revenge, a team that does not need the game, a tired team). Give your feeling, but never let it beat clear numbers.
Use ONLY the data below. Never invent injuries or news. The user aims to WIN bets, not to get big odds. Odds range ${settings.lo.toStringAsFixed(2)}–${settings.hi.toStringAsFixed(2)}.
What we learned from past matches:
${memory()}
''');
    for (final r in ms) {
      final p = predictionFor(r);
      final prices = pricesOf(r);
      final sh = stake(r, true), sa = stake(r, false), d = danger(r);
      final th = teamDetail(r, true), ta = teamDetail(r, false);
      final (inj, _) = teamNews(r);
      final list = p.markets
          .where((m) {
            if (!m.auto || m.p < 0.5) return false;
            final o = prices[m.id] ?? m.fairOdds;
            return o >= settings.lo - 0.001 && o <= settings.hi + 0.3;
          })
          .map(
            (m) =>
                '  ${m.id} = ${m.label}: chance ${pct(m.p)}, ${prices[m.id] == null ? 'fair odds ${m.fairOdds.toStringAsFixed(2)}' : 'odds ${prices[m.id]!.toStringAsFixed(2)}'}',
          )
          .join('\n');
      b.writeln('''
MATCH ${r.fx.id}: ${r.fx.home} vs ${r.fx.away} (${r.fx.compName})
Chances: home ${pct(p.home)}, draw ${pct(p.draw)}, away ${pct(p.away)}. Expected goals ${r.lh.toStringAsFixed(2)}-${r.la.toStringAsFixed(2)}.
${r.fx.home}: ${sh.label}. ${sh.why} Last games: ${th.form}.
${r.fx.away}: ${sa.label}. ${sa.why} Last games: ${ta.form}.
Danger ${d.label}: ${d.text}
${cupLines(r)}
Utayac bets: ${r.app.map((x) => '${x.marketId} (${x.label})').join(', ')}
User bets: ${r.picks.isEmpty ? 'none' : r.picks.map((x) => '${x.marketId} (${x.label})').join(', ')}
Injury news: ${inj.isEmpty ? 'none found' : inj.take(3).map((n) => n.title).join(' / ')}
Notes: ${r.note.isEmpty ? '-' : r.note}
Bets to choose from:
$list''');
    }
    return b.toString();
  }

  // ---------- Odds Lab ----------

  /// Our own bets with odds, by odds band.
  List<Band> ownBands() {
    final bands = newBands();
    for (final r in records.values) {
      for (final b in r.allBets) {
        if (b.won == null || b.odds == null) continue;
        final band = bandOf(bands, b.odds!);
        if (band == null) continue;
        band.n++;
        band.said += 1 / b.odds!;
        if (b.won!) band.won++;
      }
    }
    return bands;
  }

  /// Old seasons and this season together.
  OldStudy? get oldStudy {
    if (oldBase == null && oldNow == null) return null;
    final o = OldStudy();
    for (final x in [oldBase, oldNow]) {
      if (x == null) continue;
      final j = x.toJson();
      final bl = j['b'] as List;
      for (int i = 0; i < o.bands.length && i < bl.length; i++) {
        o.bands[i].addJson(bl[i]);
      }
      (j['s'] as Map).forEach((k, v) => o.sit[k]?.addJson(v));
      o.matches += x.matches;
      o.files += x.files;
    }
    o.at = oldNow?.at ?? oldBase?.at;
    return o;
  }

  /// Downloads old seasons once, and this season once a day, then studies
  /// them on the phone.
  Future<void> loadOld({bool force = false}) async {
    if (oldLoading) return;
    final now = DateTime.now();
    final needBase = oldBase == null || oldBase!.files == 0;
    final needNow =
        force ||
        oldNow == null ||
        oldNow!.at == null ||
        now.difference(oldNow!.at!) > const Duration(hours: 20);
    if (!needBase && !needNow) return;
    oldLoading = true;
    oldInfo = 'Studying old seasons…';
    notifyListeners();
    final codes = seasonCodes(now, 4);
    Future<String?> get(String season, String file) async {
      try {
        final r = await http
            .get(
              Uri.parse(
                'https://www.football-data.co.uk/mmz4281/$season/$file.csv',
              ),
            )
            .timeout(const Duration(seconds: 25));
        return r.statusCode == 200 ? r.body : null;
      } catch (_) {
        return null;
      }
    }

    try {
      if (needBase) {
        final o = OldStudy();
        for (final season in codes.skip(1)) {
          for (final f in oldLeagueFiles.values) {
            final t = await get(season, f);
            if (t != null) o.addCsv(t);
          }
        }
        o.at = now;
        if (o.files > 0) oldBase = o;
      }
      if (needNow) {
        final o = OldStudy();
        for (final f in oldLeagueFiles.values) {
          final t = await get(codes.first, f);
          if (t != null) o.addCsv(t);
        }
        o.at = now;
        if (o.files > 0 || oldNow == null) oldNow = o;
      }
      final s = oldStudy;
      oldInfo = s == null || s.files == 0
          ? 'Old seasons could not be loaded. The app will try again later.'
          : null;
    } finally {
      oldLoading = false;
      changed();
    }
  }

  Map<String, Score> scores() {
    final out = {
      'App': Score(),
      'You': Score(),
      'Best': Score(),
      'Combos': Score(),
    };
    for (final r in records.values) {
      for (final b in r.app) {
        out['App']!.add(b.won, b.odds);
      }
      for (final b in r.picks) {
        out['You']!.add(b.won, b.odds);
      }
      if (r.best != null) out['Best']!.add(r.best!.won, r.best!.odds);
    }
    for (final c in combos) {
      out['Combos']!.add(c.won, c.odds);
    }
    return out;
  }

  /// App vs you, per bet type, on settled bets.
  Map<String, List<Score>> byGroup() {
    final out = <String, List<Score>>{
      for (final g in betGroups) g: [Score(), Score()],
    };
    for (final r in records.values) {
      for (final b in r.app) {
        out[groupOf(b.marketId)]![0].add(b.won, null);
      }
      for (final b in r.picks) {
        out[groupOf(b.marketId)]![1].add(b.won, null);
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
