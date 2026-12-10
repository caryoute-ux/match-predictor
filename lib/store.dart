import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ChangeNotifier;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'apifootball.dart';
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
  String agentDay = ''; // day the agent last decided by itself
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

  @override
  void notifyListeners() {
    _dangerCache.clear();
    super.notifyListeners();
  }

  void changed() {
    _dangerCache.clear();
    syncCombos();
    notifyListeners();
    save();
  }

  String exportJson() => jsonEncode({
    'v': 1,
    'settings': settings.toJson(),
    'records': records.values.map((r) => r.toJson()).toList(),
    'combos': combos.map((c) => c.toJson()).toList(),
    'ronin': {'days': roninDays, 'm': costMonth, 'i': tokIn, 'o': tokOut},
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
    'agentDay': agentDay,
    'targets': comboTargets,
    'rules': rules,
    'agentChat': agentChat.map((c) => c.toJson()).toList(),
    'ttried': tournamentsTried,
    'ttried2': triedComps.toList(),
    'clubs': clubs.map((k, v) => MapEntry('$k', v)),
    'oldBase': oldBase?.toJson(),
    'oldNow': oldNow?.toJson(),
    'cupLive': cupLive.values.map((g) => g.toJson()).toList(),
    'af': _afJson(),
  });

  /// Backup export without the keys.
  String backupJson() {
    final j = jsonDecode(exportJson()) as Map<String, dynamic>;
    (j['settings'] as Map)
      ..remove('fk')
      ..remove('dk')
      ..remove('ok')
      ..remove('ak');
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
          keepO = settings.oddsKey,
          keepA = settings.afKey;
      settings = Settings.fromJson(j['settings']);
      if (settings.footballKey.isEmpty) settings.footballKey = keepF;
      if (settings.deepseekKey.isEmpty) settings.deepseekKey = keepD;
      if (settings.oddsKey.isEmpty) settings.oddsKey = keepO;
      if (settings.afKey.isEmpty) settings.afKey = keepA;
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
    if (j['ronin'] is Map) {
      final x = j['ronin'] as Map;
      roninDays = Map<String, String>.from(x['days'] ?? {});
      costMonth = x['m'] ?? '';
      tokIn = x['i'] ?? 0;
      tokOut = x['o'] ?? 0;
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
      agentDay = j['agentDay'] ?? '';
      comboTargets = {
        for (final e in ((j['targets'] as Map?) ?? const {}).entries)
          '${e.key}': (e.value as num).toDouble(),
      };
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
    if (j['af'] is Map) _afFromJson(Map<String, dynamic>.from(j['af']));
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
      agentDaily();
      syncCombos();
      roninDecide();
      loadOld();
      apiFootballDaily();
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
    // Missing players lower the statistics part (the odds already know).
    final st = secondTeam(r);
    final lhS =
        (r.lhStats ?? r.lh) *
        missingFactor(r, true) *
        noteFactor(r, true) *
        (st == null ? 1 : (st.$1 ? 0.85 : 1.10));
    final laS =
        (r.laStats ?? r.la) *
        missingFactor(r, false) *
        noteFactor(r, false) *
        (st == null ? 1 : (st.$1 ? 1.10 : 0.85));
    final prices = pricesOf(r);
    final fair = fairChances(prices);
    final fit = fitMarket(fair);
    if (fit != null) {
      r.lhMarket = fit.$1;
      r.laMarket = fit.$2;
    }
    final w = (_sample[r.fx.id] ?? 99) < 6
        ? max(learned.wMarket, 0.85)
        : learned.wMarket;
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
          // Same league, same kick-off and one team clearly the same:
          // enough, because a team plays only one game at a time
          // ("HSV" = "Hamburger SV" when "Schalke" = "Schalke 04").
          final sameTime =
              gap <= 20 &&
              (max(s1, s2) >= 0.8 ||
                  (max(s1, s2) >= 0.6 && min(s1, s2) >= 0.15));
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

  /// The agent studies the whole history alone, with math (free):
  /// a report and rules for the next bets.
  Future<void> agentStudy() async {
    final n = settledMatches.length;
    if (n == 0) return;
    final out = <String>[];
    final rep = StringBuffer();
    // Who wins most.
    final s = scores();
    rep.writeln('Who wins most:');
    s.forEach((k, v) {
      if (v.n > 0) {
        rep.writeln('• $k: ${v.won}/${v.n} (${pct(v.won / v.n)})');
      }
    });
    // Bet types: won against expected.
    final n2 = <String, int>{}, w2 = <String, int>{}, e2 = <String, double>{};
    for (final r in records.values) {
      for (final b in [...r.app, ...r.picks, ?r.best]) {
        if (b.won == null) continue;
        final g = groupOf(b.marketId);
        n2[g] = (n2[g] ?? 0) + 1;
        w2[g] = (w2[g] ?? 0) + (b.won! ? 1 : 0);
        e2[g] = (e2[g] ?? 0) + b.prob;
      }
    }
    rep.writeln('\nBet types (won / expected):');
    final gs = n2.keys.toList()
      ..sort((a, b) => (w2[b]! / n2[b]!).compareTo(w2[a]! / n2[a]!));
    for (final g in gs) {
      final wr = w2[g]! / n2[g]!, ex = e2[g]! / n2[g]!;
      rep.writeln(
        '• $g: ${w2[g]}/${n2[g]} won (${pct(wr)}), expected ${pct(ex)}',
      );
      if (n2[g]! >= 15 && wr - ex >= 0.06) {
        out.add(
          '$g bets win more than our chances say (${pct(wr)} vs ${pct(ex)}): trust them more.',
        );
      }
      if (n2[g]! >= 15 && ex - wr >= 0.06) {
        out.add(
          '$g bets win less than our chances say (${pct(wr)} vs ${pct(ex)}): choose them only with a clear edge.',
        );
      }
    }
    // Odds bands of our bets.
    for (final b in ownBands()) {
      if (b.n < 20) continue;
      final wr = b.won / b.n, said = b.said / b.n;
      if (wr - said >= 0.06) {
        out.add(
          'Odds ${b.label}: we win ${pct(wr)}, the bookmaker says ${pct(said)}. A good zone for us.',
        );
      } else if (said - wr >= 0.06) {
        out.add(
          'Odds ${b.label}: we win only ${pct(wr)}, the bookmaker says ${pct(said)}. Avoid this zone.',
        );
      }
    }
    // Dangerous games.
    var dn = 0, dw = 0;
    for (final r in settledMatches) {
      if (danger(r).level == 0) continue;
      for (final b in r.allBets) {
        if (b.won == null || (b.odds ?? 1 / b.prob) > 1.5) continue;
        dn++;
        if (b.won!) dw++;
      }
    }
    if (dn >= 10) {
      rep.writeln(
        '\nSmall odds in risky games: $dw/$dn won (${pct(dw / dn)}).',
      );
      if (dw / dn < 0.7) {
        out.add(
          'Small odds in risky games won only ${pct(dw / dn)}: skip them.',
        );
      }
    }
    if (n < 30) {
      rep.writeln('\nOnly $n finished matches: patterns can still be luck.');
    }
    rules = out.take(6).toList();
    agentReport = rep.toString().trim();
    agentTime = DateTime.now();
    agentSeen = n;
    changed();
  }

  /// A short lesson for each finished match with bets: free, from the facts.
  void writeLessonsFree() {
    for (final r in records.values) {
      if (!r.fx.finished || r.lesson != null) continue;
      final bets = [
        for (final b in r.app) ('Utayac', b),
        for (final b in r.picks) ('You', b),
        if (r.best != null) ('Agent', r.best!),
      ].where((x) => x.$2.won != null).toList();
      if (bets.isEmpty) continue;
      final goals = (r.fx.ftH ?? 0) + (r.fx.ftA ?? 0);
      final exp = r.lh + r.la;
      final won = bets.where((x) => x.$2.won!).map((x) => x.$1).toSet();
      final lost = bets.where((x) => !x.$2.won!).map((x) => x.$1).toSet()
        ..removeAll(won);
      final parts = <String>[
        if (won.isNotEmpty) '${won.join(', ')} won',
        if (lost.isNotEmpty) '${lost.join(', ')} lost',
      ];
      String note;
      if (goals >= exp + 1.5) {
        note =
            'More goals than expected ($goals vs ${exp.toStringAsFixed(1)}).';
      } else if (goals <= exp - 1.5) {
        note =
            'Fewer goals than expected ($goals vs ${exp.toStringAsFixed(1)}).';
      } else {
        note = 'Goals as expected ($goals vs ${exp.toStringAsFixed(1)}).';
      }
      final big = bets.where((x) => !x.$2.won! && x.$2.prob >= 0.75).toList();
      if (big.isNotEmpty) {
        note +=
            ' "${big.first.$2.label}" lost at ${pct(big.first.$2.prob)}: check what was at stake.';
      }
      final d = danger(r);
      if (d.level > 0) note += ' The game was marked ${d.label}.';
      r.lesson = '${parts.join('; ')}. $note';
    }
  }

  /// Runs once a day by itself, after new results: lessons, study and
  /// the agent's bets for today and tomorrow. Free.
  void agentDaily() {
    _dangerCache.clear();
    writeLessonsFree();
    final day = dayKey(0);
    if (agentSeen < settledMatches.length || agentDay != day) {
      if (settledMatches.isNotEmpty) agentStudy();
    }
    if (agentDay != day) {
      agentDecideFree(0);
      agentDecideFree(1);
      agentDay = day;
    } else {
      agentDecideFree(0, keep: true);
      agentDecideFree(1, keep: true);
    }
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

  // ---------- API-Football ----------

  /// What the key's plan gives: null = not tested, true = this season,
  /// false = old seasons only.
  bool? afSeasonOk;
  String? afPlan, afInfo;
  int? afUsed, afLimit;
  DateTime? afTested, afDayTime;
  bool afBusy = false;
  List<String> afLog = [];
  Map<int, List<AfMissing>> afMissing = {}; // our match id -> missing players
  Map<int, int> afFixtureOf = {}; // our match id -> API-Football match id
  Map<String, Map<int, (int, String, int)>> afScorers = {}; // comp -> scorers
  Map<String, int> afScorersTime = {};
  MissingStudy? missingStudy;

  int get afLeft => (afLimit ?? 100) - (afUsed ?? 0);

  /// The current season number, as API-Football writes it (2026 = 2026-27).
  int get afSeason {
    final n = DateTime.now();
    return n.month >= 7 ? n.year : n.year - 1;
  }

  /// Tests the key: plan, requests, and whether this season is open.
  Future<void> testApiFootball() async {
    if (settings.afKey.isEmpty || afBusy) return;
    afBusy = true;
    final log = <String>[
      'API-Football test ${DateTime.now().toString().substring(0, 16)}',
    ];
    afLog = log;
    notifyListeners();
    final api = ApiFootball(settings.afKey);
    try {
      final (plan, used, limit) = await api.status();
      afPlan = plan;
      afUsed = used;
      afLimit = limit;
      log.add('1. Key works. Plan: $plan. Requests today: $used of $limit.');
      try {
        final res = await api.get('/fixtures', {
          'league': '39',
          'season': '$afSeason',
          'next': '1',
        });
        afUsed = afUsed! + 1;
        afSeasonOk = true;
        log.add(
          '2. This season ($afSeason): open ✓ (${res.length} match found). Injuries, line-ups and top scorers will be used.',
        );
      } on ApiError catch (e) {
        afUsed = afUsed! + 1;
        afSeasonOk = false;
        log.add('2. This season ($afSeason): closed ✗. ${e.message}');
        log.add(
          '   The app uses old seasons for the Odds Lab study of missing players. Today\'s injuries come from the news.',
        );
      }
      afTested = DateTime.now();
      afInfo = afSeasonOk!
          ? 'Plan $plan: this season is open.'
          : 'Plan $plan: old seasons only.';
    } on ApiError catch (e) {
      afInfo = e.message;
      log.add('✗ ${e.message}');
    } catch (e) {
      afInfo = 'API-Football problem: $e';
      log.add('✗ $e');
    }
    afBusy = false;
    changed();
    await apiFootballDaily();
  }

  /// Once a day: today's missing players (if the season is open) and, once,
  /// the old-season study of missing players.
  Future<void> apiFootballDaily({bool force = false}) async {
    if (settings.afKey.isEmpty || afBusy) return;
    if (afSeasonOk == null) {
      await testApiFootball();
      return;
    }
    afBusy = true;
    final api = ApiFootball(settings.afKey);
    try {
      final now = DateTime.now();
      // 1. The study of old seasons, once (about 3 requests per league).
      if (missingStudy == null || missingStudy!.seasons == 0) {
        await _missingStudy(api);
      }
      // 2. This season: injuries for today and tomorrow, every 3 hours.
      if (afSeasonOk! &&
          (force ||
              afDayTime == null ||
              now.difference(afDayTime!) > const Duration(hours: 3)) &&
          afLeft > 10) {
        await _todayMissing(api);
        afDayTime = now;
      }
    } on ApiError catch (e) {
      afInfo = e.message;
      afLog.add('✗ ${e.message}');
    } catch (e) {
      afLog.add('✗ $e');
    }
    afBusy = false;
    relearnMissing();
    changed();
  }

  Future<void> _missingStudy(ApiFootball api) async {
    final season = afSeasonOk == true ? afSeason - 1 : 2024;
    final st = MissingStudy();
    for (final c in ['PL', 'PD', 'SA', 'BL1', 'FL1', 'DED', 'PPL']) {
      if (afLeft < 15) break;
      final id = '${afLeagues[c]}';
      try {
        final fx = (await api.get('/fixtures', {
          'league': id,
          'season': '$season',
        })).map(AfFixture.fromApi).whereType<AfFixture>().toList();
        final inj = (await api.get('/injuries', {
          'league': id,
          'season': '$season',
        })).map(AfMissing.fromApi).whereType<AfMissing>().toList();
        final sc = parseScorers(
          await api.get('/players/topscorers', {
            'league': id,
            'season': '$season',
          }),
        );
        afUsed = (afUsed ?? 0) + 3;
        st.addSeason(fx, inj, sc);
        afLog.add(
          'Study ${leagueCodes[c]} $season: ${fx.length} matches, ${inj.length} missing players, ${sc.length} top scorers.',
        );
      } on ApiError catch (e) {
        afUsed = (afUsed ?? 0) + 1;
        afLog.add('✗ Study ${leagueCodes[c]} $season: ${e.message}');
      }
    }
    if (st.games > 0) missingStudy = st;
  }

  Future<void> _todayMissing(ApiFootball api) async {
    final now = DateTime.now();
    for (int d = 0; d <= 1; d++) {
      final day = now.add(Duration(days: d));
      final ds =
          '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      // Matches of the day: to find each of our matches in API-Football.
      final fx = (await api.get('/fixtures', {
        'date': ds,
      })).map(AfFixture.fromApi).whereType<AfFixture>().toList();
      final inj = (await api.get('/injuries', {
        'date': ds,
      })).map(AfMissing.fromApi).whereType<AfMissing>().toList();
      afUsed = (afUsed ?? 0) + 2;
      int found = 0;
      for (final r in records.values) {
        if (r.fx.started) continue;
        AfFixture? best;
        double bs = 1.0;
        for (final f in fx) {
          if (f.date.difference(r.fx.kickoff).inMinutes.abs() > 30) continue;
          final s = nameSim(r.fx.home, f.home) + nameSim(r.fx.away, f.away);
          if (s > bs) {
            bs = s;
            best = f;
          }
        }
        if (best == null) continue;
        afFixtureOf[r.fx.id] = best.id;
        afMissing[r.fx.id] = inj.where((m) => m.fixture == best!.id).toList();
        found++;
      }
      afLog.add(
        'Missing players $ds: ${inj.length} in ${fx.length} matches; $found of our matches found.',
      );
    }
    // Top scorers of the leagues with matches soon (once a week each).
    final comps = {
      for (final r in records.values)
        if (!r.fx.started &&
            r.fx.kickoff.difference(now.toUtc()) < const Duration(hours: 48))
          r.fx.comp,
    };
    for (final c in comps) {
      final t = afScorersTime[c];
      if (t != null &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(t)) <
              const Duration(days: 7)) {
        continue;
      }
      if (afLeft < 10 || afLeagues[c] == null) continue;
      afScorers[c] = parseScorers(
        await api.get('/players/topscorers', {
          'league': '${afLeagues[c]}',
          'season': '$afSeason',
        }),
      );
      afUsed = (afUsed ?? 0) + 1;
      afScorersTime[c] = now.millisecondsSinceEpoch;
    }
  }

  /// Share of a team's goals scored by its missing players, and their names.
  (double, List<String>) missingShare(MatchRecord r, bool home) {
    final list = afMissing[r.fx.id] ?? const <AfMissing>[];
    if (list.isEmpty) return (0, const []);
    final name = home ? r.fx.home : r.fx.away;
    final other = home ? r.fx.away : r.fx.home;
    final mine = list.where(
      (m) => m.out && nameSim(name, m.teamName) > nameSim(other, m.teamName),
    );
    if (mine.isEmpty) return (0, const []);
    final id = home ? r.fx.homeId : r.fx.awayId;
    final l = league(leagueFor(id, r.fx.comp));
    final t = l?.teams[id];
    final teamGoals = t == null ? 0 : t.homeGF + t.awayGF;
    final sc =
        afScorers[r.fx.comp] ?? afScorers[leagueFor(id, r.fx.comp)] ?? {};
    double share = 0;
    final names = <String>[];
    for (final m in mine) {
      final s = sc[m.player];
      final g = s?.$3 ?? 0;
      if (teamGoals >= 5 && g > 0) share += g / teamGoals;
      names.add('${m.name}${g > 0 ? ' ($g goals)' : ''} – ${m.reason}');
    }
    return (share.clamp(0, 0.7), names);
  }

  /// Attack multiplier for a team, from its missing players.
  double missingFactor(MatchRecord r, bool home) {
    final (share, _) = missingShare(r, home);
    return (missingStudy ?? MissingStudy()).factorFor(share);
  }

  void relearnMissing() {
    for (final r in records.values) {
      if (!r.fx.started && afMissing.containsKey(r.fx.id)) _compute(r);
    }
  }

  Map<String, dynamic> _afJson() => {
    'ok': afSeasonOk,
    'plan': afPlan,
    'used': afUsed,
    'limit': afLimit,
    'tested': afTested?.toIso8601String(),
    'day': afDayTime?.toIso8601String(),
    'miss': afMissing.map(
      (k, v) => MapEntry('$k', v.map((m) => m.toJson()).toList()),
    ),
    'fx': afFixtureOf.map((k, v) => MapEntry('$k', v)),
    'sc': afScorers.map(
      (c, m) =>
          MapEntry(c, m.map((k, v) => MapEntry('$k', [v.$1, v.$2, v.$3]))),
    ),
    'sct': afScorersTime,
    'study': missingStudy?.toJson(),
  };

  void _afFromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.tryParse(j[k]);
    afSeasonOk = j['ok'];
    afPlan = j['plan'];
    afUsed = j['used'];
    afLimit = j['limit'];
    afTested = t('tested');
    afDayTime = t('day');
    afMissing = (j['miss'] as Map? ?? {}).map(
      (k, v) => MapEntry(
        int.parse('$k'),
        (v as List).map((x) => AfMissing.fromJson(x as List)).toList(),
      ),
    );
    afFixtureOf = (j['fx'] as Map? ?? {}).map(
      (k, v) => MapEntry(int.parse('$k'), v as int),
    );
    afScorers = (j['sc'] as Map? ?? {}).map(
      (c, m) => MapEntry(
        '$c',
        (m as Map).map((k, v) {
          final l = v as List;
          return MapEntry(int.parse('$k'), (
            l[0] as int,
            '${l[1]}',
            l[2] as int,
          ));
        }),
      ),
    );
    afScorersTime = Map<String, int>.from(j['sct'] ?? {});
    if (j['study'] != null) missingStudy = MissingStudy.fromJson(j['study']);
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
    int games(int id, LeagueStats l) {
      final t = l.teams[id];
      return t == null ? 0 : t.homeN + t.awayN;
    }

    _sample[f.id] = min(games(h, lh), games(a, la));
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
    var e = expectedGoals(proxy, lh, la);
    // Fix 1: a team with under 6 games moves toward the average.
    final nH = games(h, lh).clamp(0, 6) / 6, nA = games(a, la).clamp(0, 6) / 6;
    if (nH < 1 || nA < 1) {
      final w = min(nH, nA);
      e = Expected(w * e.lh + (1 - w) * 1.45, w * e.la + (1 - w) * 1.15, e.why);
    }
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

  OldStudy? _osCache;
  final Map<int, Danger> _dangerCache = {};

  /// Flexible danger for a match: many signals, each with its source.
  /// The weight of a signal comes from the data (old seasons) when there
  /// is enough of it.
  Danger danger(MatchRecord r) => _dangerCache[r.fx.id] ??= _danger(r);

  Danger _danger(MatchRecord r) {
    final p = predictionFor(r);
    final sh = stake(r, true), sa = stake(r, false);
    final base = dangerOf(r.fx.home, r.fx.away, sh, sa, p.home, p.away);
    final favHome = p.home >= p.away;
    final favP = max(p.home, p.away);
    final fav = favHome ? r.fx.home : r.fx.away;
    final sig = <(String, String, double)>[]; // text, source, weight
    if (base.level > 0) {
      sig.add((base.text, 'table and calendar', base.level * 0.06));
    }

    if (favP >= 0.55) {
      final tf = teamDetail(r, favHome), td = teamDetail(r, !favHome);
      final gf = tf.games, gd = td.games;
      final rest = gf.isEmpty
          ? null
          : r.fx.kickoff.difference(gf.last.date).inDays;
      final prices = pricesOf(r);
      final q = r.quotes[favHome ? '1' : '2'];
      final teams = tf.teams ?? 20;
      final fs = favFactors(
        favRes: [for (final g in gf) g.res],
        dogRes: [for (final g in gd) g.res],
        restDays: rest,
        safe: (favHome ? sh : sa).risky && !(favHome ? sh : sa).needs,
        away: !favHome,
        played: isCup(r.fx.comp) ? null : tf.n,
        total: isCup(r.fx.comp) ? null : (teams - 1) * 2,
        openOdds: q?.open,
        closeOdds: q?.price,
        dogNeeds: (favHome ? sa : sh).needs && (td.position ?? 0) >= teams - 3,
        over25Odds: prices['O2.5'],
        lastConceded: gf.isEmpty ? null : gf.last.ga,
      );
      final os = oldStudy;
      for (final k in fs) {
        final b = os?.fx[k];
        final gap = factorGap(b);
        if (gap == null || gap < 0.025) continue;
        sig.add((
          '$fav: ${riskFactors[k]!.toLowerCase()}. Favourites like this won ${pct(b!.winRate)}, the odds said ${pct(b.saidRate)}.',
          'old seasons, ${b.n} games',
          gap,
        ));
      }
      final (share, names) = missingShare(r, favHome);
      if (share >= 0.12) {
        sig.add((
          '$fav misses players who scored ${pct(share)} of its goals: ${names.take(2).join('; ')}.',
          'API-Football',
          share * 0.25,
        ));
      }
      final qo = q?.open;
      if (q != null && qo != null && q.price > qo + 0.06) {
        sig.add((
          'The odds on $fav went up from ${qo.toStringAsFixed(2)} to ${q.price.toStringAsFixed(2)}: money goes against it.',
          'odds',
          0.03,
        ));
      }
    }
    final st = secondTeam(r);
    if (st != null && st.$1 == favHome) {
      sig.add(('$fav may play a second team: "${st.$2}"', 'news', 0.05));
    }
    final (inj, _) = teamNews(r);
    if (inj.isNotEmpty) {
      sig.add(('Injury news: ${inj.first.title}', 'news', 0.02));
    }
    final w = sig.fold(0.0, (s, x) => s + x.$3);
    var level = w >= 0.12 ? 2 : (w >= 0.05 ? 1 : 0);
    level = max(level, base.level);
    if (sig.isEmpty) return base;
    return Danger(
      level,
      sig.map((x) => '${x.$1} (${x.$2})').join('\n'),
      signals: [for (final x in sig) (x.$1, x.$2)],
    );
  }

  static const _rotationWords = [
    'rotat',
    'rest players',
    'rested',
    'second string',
    'weakened',
    'reserves',
    'youngsters',
    'b team',
    'changes',
  ];

  /// News that a team may play its second team: (home?, headline).
  (bool, String)? secondTeam(MatchRecord r) {
    for (final n in newsFor(news, r.fx.home, r.fx.away)) {
      final t = '${n.title} ${n.desc}'.toLowerCase();
      if (!_rotationWords.any(t.contains)) continue;
      final h = nameSim(r.fx.home, n.title), a = nameSim(r.fx.away, n.title);
      final sh = t.contains(shortName(r.fx.home).toLowerCase());
      final sa = t.contains(shortName(r.fx.away).toLowerCase());
      if (sh == sa && h == a) continue;
      return (sh != sa ? sh : h > a, n.title);
    }
    return null;
  }

  /// Chances before and after: missing players and a second team.
  /// Returns null when nothing is known for this match.
  ({Prediction before, Prediction after, List<String> why})? missingEffect(
    MatchRecord r,
  ) {
    final why = <String>[];
    var lh = r.lhStats ?? r.lh, la = r.laStats ?? r.la;
    final before = predict(r.fx.home, r.fx.away, lh, la);
    for (final home in [true, false]) {
      final (share, names) = missingShare(r, home);
      if (share > 0) {
        final f = missingFactor(r, home);
        if (home) {
          lh *= f;
        } else {
          la *= f;
        }
        why.add(
          '${home ? r.fx.home : r.fx.away} misses ${names.length} player${names.length > 1 ? 's' : ''} (${pct(share)} of its goals): attack ×${f.toStringAsFixed(2)}.',
        );
      }
    }
    final st = secondTeam(r);
    if (st != null) {
      final (home, title) = st;
      if (home) {
        lh *= 0.85;
        la *= 1.10;
      } else {
        la *= 0.85;
        lh *= 1.10;
      }
      why.add(
        '${home ? r.fx.home : r.fx.away} may play a second team ("$title"): attack ×0.85, goals against ×1.10.',
      );
    }
    if (why.isEmpty) return null;
    return (
      before: before,
      after: predict(r.fx.home, r.fx.away, lh, la),
      why: why,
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

  // Combos on demand: the odds asked for, by player and day ("utayac|day").
  Map<String, double> comboTargets = {};

  /// A bet of a match as a leg: real odds when we have them.
  ComboLeg _mkLeg(MatchRecord r, Market m, {String? why}) => ComboLeg(
    r.fx.id,
    m.id,
    m.label,
    '${r.fx.home} – ${r.fx.away}',
    m.p,
    odds: pricesOf(r)[m.id],
    why: why,
  );

  /// The best chance for the odds asked for: one bet per match, any day
  /// in the calendar from [offset], no dangerous game. A small search over
  /// all matches (like a knapsack on the odds).
  List<ComboLeg>? buildForOdds(
    double target,
    int offset, {
    double minP = 0.5,
    double loOdds = 1.15,
    double hiOdds = 3.2,
    bool needValue = false,
    String Function(MatchRecord, Market)? why,
  }) {
    final lo = log(target * 0.9), hi = log(target * 1.12);
    var states = <int, (double, double, List<(MatchRecord, Market)>)>{
      0: (0, 0, const []),
    };
    for (final r in matchesOn(offset)) {
      if (r.fx.started || danger(r).high) continue;
      final prices = pricesOf(r);
      final opts =
          predictionFor(r).markets.where((m) {
            if (!m.auto || m.p < minP) return false;
            final o = prices[m.id] ?? m.fairOdds;
            if (o < loOdds || o > hiOdds) return false;
            if (needValue && (prices[m.id] == null || m.p * o <= 1.0)) {
              return false;
            }
            return true;
          }).toList()..sort((a, b) {
            double cost(Market m) =>
                -log(m.p) / log(prices[m.id] ?? m.fairOdds);
            return cost(a).compareTo(cost(b));
          });
      final next = Map.of(states);
      for (final st in states.values) {
        for (final m in opts.take(5)) {
          final o = prices[m.id] ?? m.fairOdds;
          final lo2 = st.$2 + log(o);
          if (lo2 > hi) continue;
          final k = (lo2 / 0.03).round();
          final lp = st.$1 + log(needValue ? m.p * o : m.p);
          final cur = next[k];
          if (cur == null || cur.$1 < lp) {
            next[k] = (lp, lo2, [...st.$3, (r, m)]);
          }
        }
      }
      states = next;
    }
    final ok = states.values.where((s) => s.$2 >= lo).toList()
      ..sort((a, b) => b.$1.compareTo(a.$1));
    if (ok.isEmpty) return null;
    return [
      for (final (r, m) in ok.first.$3) _mkLeg(r, m, why: why?.call(r, m)),
    ];
  }

  /// Sets the odds you want for Utayac's or the High stake combo.
  void setComboTarget(String who, int offset, double? odds) {
    final k = '$who|${dayKey(offset)}';
    if (odds == null) {
      comboTargets.remove(k);
    } else {
      comboTargets[k] = odds;
    }
    // A new target rebuilds the combo, unless a match already started.
    final c = comboFor(who, offset);
    if (c != null &&
        !c.legs.any((x) => records[x.matchId]?.fx.started ?? true)) {
      combos.remove(c);
    }
    changed();
  }

  /// Keeps today's and tomorrow's combos up to date until the first match
  /// of a combo starts. Then the combo is fixed and waits for its results.
  void syncCombos() {
    _syncAtlas();
  }

  /// The agent's mark for a combo (1-10) and why.
  (int, String)? judgeCombo(Combo? c) {
    final legs = c?.legs ?? const <ComboLeg>[];
    if (legs.isEmpty) return null;
    final p = legs.fold(1.0, (s, l) => s * l.prob);
    final o = legs.fold(1.0, (s, l) => s * (l.odds ?? 1 / l.prob));
    final ev = p * o - 1;
    final noOdds = legs.where((l) => l.odds == null).length;
    final risky = legs.where((l) {
      final r = records[l.matchId];
      return l.prob < 0.55 || (r != null && danger(r).high);
    }).length;
    var score = 5 + ev * 20 - risky * 1.5 + (p > 0.3 ? 1 : 0);
    if (legs.length > 4) score -= 1;
    final mark = score.round().clamp(1, 10);
    final why = [
      noOdds == legs.length
          ? 'No real odds yet, so the value is unknown.'
          : (ev >= 0
                ? 'Good value: ${signedPct(ev)} for each euro.'
                : 'Bad value: the price is ${(-ev * 100).round()}% too low for the chance.'),
      risky == 0
          ? 'No risky bet.'
          : '$risky risky bet${risky > 1 ? 's' : ''} (under 55%, or a dangerous game).',
      if (legs.length > 4) 'Too many bets: each one makes the combo harder.',
    ].join(' ');
    return (mark, why);
  }

  /// The agent's word on one bet: Good, Risky, Bad price or Trap.
  (String, String) verdict(MatchRecord r, String marketId) {
    final m = predictionFor(r).byId(marketId);
    if (m == null) return ('?', '');
    final o = pricesOf(r)[marketId];
    final ev = o == null ? null : m.p * o - 1;
    if (m.p < 0.55) return ('Risky', 'only ${pct(m.p)} chance');
    if (ev != null && ev < -0.06) {
      return ('Bad price', 'value ${signedPct(ev)}');
    }
    if (danger(r).high && (o ?? m.fairOdds) < 1.35) {
      return ('Trap', 'small odds in a dangerous game');
    }
    return (
      'Good',
      '${pct(m.p)} chance${ev == null ? '' : ', value ${signedPct(ev)}'}',
    );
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

  /// How each bet type did against what we expected: won minus expected,
  /// per bet, from every settled bet (Utayac, you and the agent).
  /// Only types with 15 bets or more count; the rest give 0.
  Map<String, double> groupEdge() {
    final n = <String, int>{}, gap = <String, double>{};
    for (final r in records.values) {
      for (final b in [...r.app, ...r.picks, ?r.best]) {
        if (b.won == null) continue;
        final g = groupOf(b.marketId);
        n[g] = (n[g] ?? 0) + 1;
        gap[g] = (gap[g] ?? 0) + (b.won! ? 1 : 0) - b.prob;
      }
    }
    return {
      for (final g in n.keys)
        if (n[g]! >= 15) g: (gap[g]! / n[g]!).clamp(-0.08, 0.08),
    };
  }

  Map<String, double>? _edgeCache;

  /// The agent's score for a bet: value first, chance next, what we
  /// learned per bet type, careful with dangerous games.
  double _agentScore(MatchRecord r, Market m, Map<String, double> prices) {
    final real = prices[m.id];
    final o = real ?? m.fairOdds;
    var s = real == null ? -0.02 : m.p * real - 1;
    s += (m.p - 0.6) * 0.5;
    s += (_edgeCache ?? const {})[groupOf(m.id)] ?? 0;
    final d = danger(r);
    if (d.high && o < 1.4) s -= 0.12;
    if (d.level == 1 && o < 1.3) s -= 0.04;
    if (o < settings.lo - 0.001 || o > settings.hi + 0.3) s -= 0.05;
    return s;
  }

  /// The agent's own bet for a match: any bet, chosen alone.
  Market? agentPick(MatchRecord r) {
    final prices = pricesOf(r);
    final list =
        predictionFor(r).markets.where((m) {
          final o = prices[m.id] ?? m.fairOdds;
          return m.auto && m.p >= 0.62 && o >= 1.15;
        }).toList()..sort(
          (a, b) =>
              _agentScore(r, b, prices).compareTo(_agentScore(r, a, prices)),
        );
    return list.firstOrNull;
  }

  /// The agent's feeling, from the situation: no AI, so it is free.
  (String, String) agentFeeling(MatchRecord r) {
    final sh = stake(r, true), sa = stake(r, false), d = danger(r);
    final p = predictionFor(r);
    final favHome = p.home >= p.away;
    final fav = favHome ? r.fx.home : r.fx.away;
    if (d.high) return ('Trap game', d.text);
    final (soonH, soonA) = (sh.risky && sh.needs, sa.risky && sa.needs);
    if (soonH || soonA) {
      return (
        'Tired team',
        '${soonH ? r.fx.home : r.fx.away} has a big game very soon and may rest players.',
      );
    }
    if (sh.needs && sa.needs && (p.home - p.away).abs() < 0.15) {
      return ('Hot game', 'Both teams need the points and are close: a fight.');
    }
    if ((favHome ? sa : sh).needs && !(favHome ? sh : sa).needs) {
      return (
        'Must-win game',
        '${favHome ? r.fx.away : r.fx.home} needs this game more than $fav.',
      );
    }
    final miss = afMissing[r.fx.id] ?? const [];
    if (miss.isNotEmpty) {
      return (
        'Missing players',
        '${miss.length} player${miss.length > 1 ? 's' : ''} out: ${miss.take(3).map((x) => x.name).join(', ')}.',
      );
    }
    return ('Calm game', 'Both teams have a normal reason to play.');
  }

  /// The agent decides a day's matches alone, with math only (free).
  void agentDecideFree(int offset, {bool keep = false}) {
    _edgeCache = groupEdge();
    for (final r in matchesOn(offset)) {
      if (r.fx.started) continue;
      if (keep && r.best != null) continue;
      final m = agentPick(r);
      if (m == null) {
        r.best = null;
        r.bestWhy = 'No bet: nothing is safe enough here.';
        r.feel = null;
        continue;
      }
      final prices = pricesOf(r);
      final o = prices[m.id];
      r.best = Bet(m.id, m.label, m.p, odds: o, openOdds: r.quotes[m.id]?.open);
      final edge = (_edgeCache ?? const {})[groupOf(m.id)];
      final why = [
        'Numbers: ${pct(m.p)} chance',
        if (o != null)
          'odds ${o.toStringAsFixed(2)}, value ${signedPct(m.p * o - 1)}',
        if (o == null) 'no real odds yet',
        if (edge != null && edge.abs() >= 0.02)
          '${groupOf(m.id)} bets ${edge > 0 ? 'win more' : 'win less'} than expected for us (${signedPct(edge)})',
        if (danger(r).level > 0) 'danger ${danger(r).label}',
      ];
      r.bestWhy = '${why.join(', ')}.';
      final (f, t) = agentFeeling(r);
      r.feel = '$f|$t';
    }
    _edgeCache = null;
  }

  /// The button: decide again now.
  Future<void> agentDecide(int offset) async {
    agentDecideFree(offset);
    agentInfo = 'The agent decided with the numbers, the stakes, the danger and what it learned. Free, no AI cost.';
    syncCombos();
    changed();
  }

  // ---------- The challenge: Ronin, Atlas and you ----------

  static const players = ['ronin', 'atlas', 'you'];
  static const slipKinds = ['shield', 'power', 'singles', 'rocket'];

  /// Odds rule for one player.
  (double, double) rangeFor(String who) => who == 'you' && !settings.sameRange
      ? (1.01, 50.0)
      : (settings.agentLo, settings.agentHi);

  Combo? slip(String who, String kind, int offset) => combos
      .where((c) => c.who == who && c.kind == kind && c.day == dayKey(offset))
      .firstOrNull;

  bool _locked(Combo c) =>
      c.legs.any((l) => records[l.matchId]?.fx.started ?? true);

  bool slipLocked(Combo? c) => c != null && _locked(c);

  /// Every slip of the new challenge (not the old combos).
  Iterable<Combo> get slips =>
      combos.where((c) => players.contains(c.who) && c.kind.isNotEmpty);

  // --- Fix 1: small samples lean on the bookmaker and the average ---
  final Map<int, int> _sample = {}; // match id -> fewest games of a team

  // --- What every player learned, per bet type (needs 15 bets) ---

  /// Settled legs of a player's slips, with the slip's kind.
  List<(Combo, ComboLeg)> settledLegs(String? who) => [
    for (final c in slips)
      if (who == null || c.who == who)
        for (final l in c.legs)
          if (l.won != null) (c, l),
  ];

  /// Won minus expected per bet type. [who] = null pools all three
  /// players: the shared lessons.
  Map<String, (int, double)> typeGap(String? who) {
    final n = <String, int>{}, gap = <String, double>{};
    for (final (_, l) in settledLegs(who)) {
      final g = groupOf(l.marketId);
      n[g] = (n[g] ?? 0) + 1;
      gap[g] = (gap[g] ?? 0) + (l.won! ? 1 : 0) - l.prob;
    }
    return {for (final g in n.keys) g: (n[g]!, gap[g]! / n[g]!)};
  }

  /// Corrections used in the decisions: own lessons count twice as much
  /// as the shared ones, and a type needs 15 bets.
  Map<String, double> corrections(String who) {
    final own = typeGap(who), all = typeGap(null);
    final out = <String, double>{};
    for (final g in {...own.keys, ...all.keys}) {
      final o = own[g], a = all[g];
      var v = 0.0, w = 0.0;
      if (o != null && o.$1 >= 15) {
        v += o.$2 * 2;
        w += 2;
      }
      if (a != null && a.$1 >= 15) {
        v += a.$2;
        w += 1;
      }
      if (w > 0) out[g] = (v / w).clamp(-0.08, 0.08);
    }
    // Fix 6: bet types you win more than expected count a little more.
    final you = typeGap('you');
    you.forEach((g, x) {
      if (x.$1 >= 8 && x.$2 > 0.05) out[g] = (out[g] ?? 0) + 0.02;
    });
    return out;
  }

  /// Why a lost bet failed, from what we knew then.
  String whyLost(ComboLeg l) {
    final r = records[l.matchId];
    if (r == null) return 'Bad luck: it had ${pct(l.prob)} chance.';
    final f = r.fx;
    final goals = (f.ftH ?? 0) + (f.ftA ?? 0);
    final q = r.quotes[l.marketId];
    final mk = fairChances(pricesOf(r))[l.marketId];
    final small = (_sample[f.id] ?? 99) < 6;
    if (small) return 'Too little data: a team had fewer than 6 games.';
    if (mk != null && l.prob - mk > 0.08) {
      return 'Too sure: we said ${pct(l.prob)}, the bookmaker ${pct(mk)}.';
    }
    if (q != null && q.move > 0.03) {
      return 'The odds rose before kick-off (${q.open.toStringAsFixed(2)} → ${q.price.toStringAsFixed(2)}): money went the other way.';
    }
    if (_isUnder(l.marketId) && goals >= 4) {
      return 'An "under" in a game with $goals goals.';
    }
    if (danger(r).level > 0) return 'Dangerous game: ${danger(r).text}';
    return 'Normal bad luck: it had ${pct(l.prob)} chance.';
  }

  /// The correction that comes from a lost bet's reason.
  String fixFor(String why) {
    if (why.startsWith('Too little')) {
      return 'Teams with under 6 games now lean on the bookmaker.';
    }
    if (why.startsWith('Too sure')) {
      return 'A chance 10 points above the bookmaker is now a warning, not a bet.';
    }
    if (why.startsWith('The odds rose')) {
      return 'Rising odds now lower the score of a bet.';
    }
    if (why.startsWith('An "under"')) {
      return 'Unders need a bigger margin in cups and high-scoring games.';
    }
    if (why.startsWith('Dangerous')) return 'Dangerous games are skipped.';
    return 'No change: one loss at this chance is normal.';
  }

  static bool _isUnder(String id) =>
      id.startsWith('U') ||
      ((id.startsWith('H') || id.startsWith('A')) && id.contains('U'));

  // --- Atlas: the math player ---

  /// A bet Atlas may use, with its score; null = not allowed.
  double? _atlasScore(
    MatchRecord r,
    Market m,
    Map<String, double> prices,
    Map<String, double> fair,
    Map<String, double> corr,
    double lo,
    double hi,
  ) {
    if (!m.auto) return null;
    final o = prices[m.id] ?? m.fairOdds;
    if (o < lo - 0.001 || o > hi + 0.001) return null;
    final mk = fair[m.id];
    // Fix 2: far above the bookmaker = the app is probably wrong.
    if (mk != null && m.p - mk > 0.10) return null;
    var s = prices[m.id] == null ? -0.02 : m.p * prices[m.id]! - 1;
    s += (m.p - 0.6) * 0.5;
    s += corr[groupOf(m.id)] ?? 0;
    final q = r.quotes[m.id];
    if (q != null && q.move > 0.03) s -= 0.04;
    // Fix 5: unders need more proof in cups and high-scoring games.
    if (_isUnder(m.id) && (isCup(r.fx.comp) || r.lh + r.la > 2.9)) s -= 0.06;
    if ((_sample[r.fx.id] ?? 99) < 6) s -= 0.03;
    return s;
  }

  List<(MatchRecord, Market, double)> _atlasOptions(
    int offset,
    double lo,
    double hi,
  ) {
    final corr = corrections('atlas');
    final out = <(MatchRecord, Market, double)>[];
    for (final r in matchesOn(offset)) {
      if (r.fx.started || danger(r).high) continue;
      final prices = pricesOf(r), fair = fairChances(prices);
      for (final m in predictionFor(r).markets) {
        final s = _atlasScore(r, m, prices, fair, corr, lo, hi);
        if (s != null) out.add((r, m, s));
      }
    }
    out.sort((a, b) => b.$3.compareTo(a.$3));
    return out;
  }

  /// Best legs, one per match, different bet types, at most one under.
  List<ComboLeg> _pickLegs(
    List<(MatchRecord, Market, double)> opts,
    int n, {
    bool diverse = true,
    Set<String> avoid = const {},
  }) {
    final out = <ComboLeg>[];
    final usedM = <int>{}, usedG = <String>{};
    var unders = 0;
    for (final pass in [0, 1]) {
      for (final (r, m, _) in opts) {
        if (out.length >= n) break;
        if (usedM.contains(r.fx.id)) continue;
        final g = groupOf(m.id);
        if (diverse && pass == 0 && usedG.contains(g)) continue;
        if (_isUnder(m.id) && unders >= 1) continue;
        if (pass == 0 && avoid.contains('${r.fx.id}|${m.id}')) continue;
        usedM.add(r.fx.id);
        usedG.add(g);
        if (_isUnder(m.id)) unders++;
        out.add(_mkLeg(r, m));
      }
    }
    return out;
  }

  Map<String, List<ComboLeg>> atlasSlips(int offset) {
    final (lo, hi) = rangeFor('atlas');
    final opts = _atlasOptions(offset, lo, hi);
    // Shield: the 3 safest bets.
    final safe = [...opts.where((x) => x.$2.p >= 0.7)]
      ..sort((a, b) => b.$2.p.compareTo(a.$2.p));
    final shield = _pickLegs(safe, 3, diverse: false);
    // Power: 2-3 bets with the best score, new ideas each day (fix 3).
    final yesterday = slip('atlas', 'power', offset - 1);
    final avoid = {
      for (final l in yesterday?.legs ?? const <ComboLeg>[])
        '${l.matchId}|${l.marketId}',
      for (final l in shield) '${l.matchId}|${l.marketId}',
    };
    final power = _pickLegs(opts, 3, avoid: avoid);
    // Singles (fix 4): statistics and bookmaker both 68%+, odds 1.30+.
    final singles = <(MatchRecord, Market, double)>[];
    for (final x in opts) {
      final (r, m, _) = x;
      final prices = pricesOf(r);
      final o = prices[m.id] ?? m.fairOdds;
      final mk = fairChances(prices)[m.id];
      final st = r.lhStats == null
          ? m.p
          : predict(
                  r.fx.home,
                  r.fx.away,
                  r.lhStats!,
                  r.laStats!,
                ).byId(m.id)?.p ??
                m.p;
      if (o < 1.3 || st < 0.68) continue;
      if (mk != null ? mk < 0.68 : m.p < 0.72) continue;
      singles.add(x);
    }
    final single = _pickLegs(singles, 5, diverse: false);
    // Rocket: total odds 10+ with bets up to the Rocket limit.
    final rocket =
        buildForOdds(
          10,
          offset,
          minP: 0.4,
          loOdds: lo,
          hiOdds: settings.rocketMax,
        ) ??
        const <ComboLeg>[];
    return {
      'shield': shield.length >= 2 ? shield : const [],
      'power': power.length >= 2 ? power : const [],
      'singles': single,
      'rocket': rocket,
    };
  }

  void _syncAtlas() {
    for (final d in [0, 1]) {
      final day = dayKey(d);
      atlasSlips(d).forEach((kind, legs) {
        final c = slip('atlas', kind, d);
        if (c != null && _locked(c)) return;
        if (legs.isEmpty) {
          if (c != null) combos.remove(c);
          return;
        }
        if (c == null) {
          combos.add(
            Combo(
              DateTime.now(),
              legs,
              who: 'atlas',
              day: day,
              kind: kind,
              stake: settings.stake,
            ),
          );
        } else {
          c
            ..legs = legs
            ..stake = settings.stake;
        }
      });
    }
  }

  // --- You: your own slips, tap by tap ---

  void addToSlip(String kind, int offset, MatchRecord r, String marketId) {
    if (r.fx.started) return;
    final m = predictionFor(r).byId(marketId);
    if (m == null) return;
    var c = slip('you', kind, offset);
    if (c != null && _locked(c)) return;
    if (c == null) {
      c = Combo(
        DateTime.now(),
        [],
        who: 'you',
        day: dayKey(offset),
        kind: kind,
        stake: settings.stake,
      );
      combos.add(c);
    }
    // One bet per match in a combo; singles may have 5 bets.
    c.legs.removeWhere(
      (l) => l.matchId == r.fx.id && (kind != 'singles' || l.marketId == m.id),
    );
    if (kind == 'singles' && c.legs.length >= 5) return;
    c.legs.add(_mkLeg(r, m));
    changed();
  }

  void removeFromSlip(Combo c, ComboLeg l) {
    if (records[l.matchId]?.fx.started ?? true) return;
    c.legs.remove(l);
    if (c.legs.isEmpty) combos.remove(c);
    changed();
  }

  // --- Ronin: DeepSeek, once a day ---

  Map<String, String> roninDays = {}; // day -> 'ok' or the error
  String? roninInfo;
  bool roninBusy = false;
  String costMonth = '';
  int tokIn = 0, tokOut = 0;

  /// About what Ronin cost this month (DeepSeek prices, an estimate).
  double get roninCost => tokIn / 1e6 * 0.28 + tokOut / 1e6 * 0.42;

  /// What the two agents and you learned, as text for Ronin.
  String lessonsText() {
    final b = StringBuffer();
    for (final who in players) {
      final lost = settledLegs(who)
          .where((x) => x.$2.won == false)
          .toList()
          .reversed
          .take(6);
      for (final (_, l) in lost) {
        b.writeln(
          '- ${playerName(who)} lost "${l.label}" (${l.matchName}): ${whyLost(l)}',
        );
      }
    }
    typeGap(null).forEach((g, x) {
      if (x.$1 >= 8) {
        b.writeln(
          '- All players, $g: ${x.$1} bets, won ${signedPct(x.$2)} vs expected.',
        );
      }
    });
    return b.isEmpty ? 'No finished bets yet.' : b.toString();
  }

  static String playerName(String who) =>
      {'ronin': 'Ronin', 'atlas': 'Atlas', 'you': 'You'}[who] ?? who;

  Future<void> roninDecide({bool force = false}) async {
    if (roninBusy || settings.deepseekKey.isEmpty) return;
    final days = [
      for (final d in [0, 1])
        if (force || roninDays[dayKey(d)] != 'ok') d,
    ];
    if (days.isEmpty) return;
    roninBusy = true;
    notifyListeners();
    try {
      for (final d in days) {
        await _roninDay(d);
      }
      roninInfo = null;
    } on ApiError catch (e) {
      roninInfo = e.message;
      for (final d in days) {
        roninDays[dayKey(d)] = e.message;
      }
    } catch (e) {
      roninInfo = 'Ronin could not decide: $e';
    }
    roninBusy = false;
    changed();
  }

  Future<void> _roninDay(int d) async {
    final day = dayKey(d);
    final (lo, hi) = rangeFor('ronin');
    final cands = <String, (MatchRecord, Market)>{};
    final lines = StringBuffer();
    final per = <int, int>{};
    for (final r in matchesOn(d)) {
      if (r.fx.started) continue;
      final prices = pricesOf(r), fair = fairChances(prices);
      final opts = predictionFor(r).markets.where((m) {
        if (!m.auto) return false;
        final o = prices[m.id] ?? m.fairOdds;
        return o >= lo && o <= max(hi, settings.rocketMax) && m.p >= 0.35;
      }).toList()..sort((a, b) => b.p.compareTo(a.p));
      if (opts.isEmpty) continue;
      final dg = danger(r);
      lines.writeln(
        '\n## ${r.fx.home} – ${r.fx.away} (${r.fx.compName}) · xG ${r.lh.toStringAsFixed(2)}-${r.la.toStringAsFixed(2)}'
        '${dg.level > 0 ? ' · DANGER: ${dg.text}' : ''}'
        '${(_sample[r.fx.id] ?? 99) < 6 ? ' · little data' : ''}'
        '${r.note.isNotEmpty ? ' · OWNER NOTE (${r.noteOk == true ? 'checked in news' : 'not confirmed'}): ${r.note}' : ''}',
      );
      for (final m in opts.take(9)) {
        final id = 'c${cands.length + 1}';
        cands[id] = (r, m);
        per[r.fx.id] = (per[r.fx.id] ?? 0) + 1;
        final o = prices[m.id];
        final mk = fair[m.id];
        lines.writeln(
          '$id | ${m.label} | our ${pct(m.p)}${mk == null ? '' : ' | bookmaker ${pct(mk)}'} | odds ${o == null ? '≈${m.fairOdds.toStringAsFixed(2)} (estimated)' : o.toStringAsFixed(2)}',
        );
      }
    }
    if (cands.isEmpty) {
      roninDays[day] = 'ok';
      return;
    }
    final prompt =
        '''
You are Ronin, a football betting agent in a challenge against Atlas (pure math) and the owner. You decide alone.
Day: $day. Odds rule: each bet between ${lo.toStringAsFixed(2)} and ${hi.toStringAsFixed(2)}, except Rocket bets (up to ${settings.rocketMax.toStringAsFixed(2)}).
Make 4 slips from the candidate ids below:
- shield: 2-3 bets, the safest you can find (different matches).
- power: 2-3 bets, your best idea of the day (different matches).
- singles: 1-5 single bets you really believe in. Fewer is better than weak bets.
- rocket: 3-6 bets (different matches), total odds 10 or more.
Avoid DANGER games and bets where our chance is far above the bookmaker's. Use your football knowledge and feeling too, but explain.
Lessons from finished bets (learn from your own and the others' mistakes):
${lessonsText()}
Candidates:
$lines
Answer ONLY with JSON like {"shield":["c1","c5"],"power":["c2","c9"],"singles":["c3"],"rocket":["c4","c7","c8","c11"],"why":{"shield":"...","power":"...","singles":"...","rocket":"..."}}''';
    final text = await DeepSeek(settings.deepseekKey).chat([
      {'role': 'user', 'content': prompt},
    ]);
    final month = day.substring(0, 7);
    if (costMonth != month) {
      costMonth = month;
      tokIn = tokOut = 0;
    }
    tokIn += DeepSeek.lastIn;
    tokOut += DeepSeek.lastOut;
    final s = text.indexOf('{'), e = text.lastIndexOf('}');
    if (s < 0 || e <= s) throw ApiError('Ronin answered without a decision.');
    final j = jsonDecode(text.substring(s, e + 1)) as Map<String, dynamic>;
    final why = (j['why'] as Map?) ?? const {};
    for (final kind in slipKinds) {
      final old = slip('ronin', kind, d);
      if (old != null && _locked(old)) continue;
      final legs = <ComboLeg>[];
      final used = <int>{};
      for (final id in (j[kind] as List? ?? const [])) {
        final x = cands['$id'];
        if (x == null) continue;
        final (r, m) = x;
        final o = pricesOf(r)[m.id] ?? m.fairOdds;
        if (kind != 'rocket' && (o < lo - 0.001 || o > hi + 0.001)) continue;
        if (kind != 'singles' && used.contains(r.fx.id)) continue;
        used.add(r.fx.id);
        legs.add(_mkLeg(r, m));
      }
      final cap = kind == 'singles' ? 5 : (kind == 'rocket' ? 6 : 3);
      if (legs.length > cap) legs.removeRange(cap, legs.length);
      if (old != null) combos.remove(old);
      if (legs.isEmpty) continue;
      combos.add(
        Combo(
          DateTime.now(),
          legs,
          who: 'ronin',
          day: day,
          kind: kind,
          stake: settings.stake,
          note: why[kind]?.toString(),
        ),
      );
    }
    roninDays[day] = 'ok';
  }

  // --- Scores ---

  /// Profit, money staked, slips won and slips settled for a player
  /// (and a slip kind).
  (double, double, int, int) money(String who, {String? kind, int? days}) {
    var p = 0.0, st = 0.0, w = 0, n = 0;
    final from = days == null ? null : dayKey(-days);
    for (final c in slips) {
      if (c.who != who || (kind != null && c.kind != kind)) continue;
      if (from != null && c.day.compareTo(from) < 0) continue;
      final pr = c.profit;
      if (pr == null) continue;
      p += pr;
      st += c.staked;
      if (c.singles) {
        w += c.legs.where((l) => l.won == true).length;
        n += c.legs.where((l) => l.won != null).length;
      } else {
        if (c.won == true) w++;
        if (c.won != null) n++;
      }
    }
    return (p, st, w, n);
  }

  /// Profit per day for the graph (cumulative), last [days] days.
  List<double> profitLine(String who, int days) {
    var run = 0.0;
    final out = <double>[];
    for (var i = -days + 1; i <= 0; i++) {
      final k = dayKey(i);
      for (final c in slips) {
        if (c.who == who && c.day == k) run += c.profit ?? 0;
      }
      out.add(run);
    }
    return out;
  }

  /// What a player said (average chance) and how often it really won.
  (double, double, int) honesty(String who) {
    final legs = settledLegs(who);
    if (legs.isEmpty) return (0, 0, 0);
    final said = legs.fold(0.0, (s, x) => s + x.$2.prob) / legs.length;
    final won = legs.where((x) => x.$2.won!).length / legs.length;
    return (said, won, legs.length);
  }

  /// Last results, newest last: true = won.
  List<bool> form(String who, {int n = 7}) {
    final l = settledLegs(who).map((x) => x.$2.won!).toList();
    return l.length <= n ? l : l.sublist(l.length - n);
  }

  // --- Notes for the agents ---

  static final _missWords = RegExp(
    r'\b(out|injur\w*|miss\w*|absent|suspend\w*|ruled out|doubt\w*|rest\w*|bench\w*|not play\w*|flu|ill)\b',
    caseSensitive: false,
  );

  /// Saves a note and checks it in the news headlines.
  void setNote(MatchRecord r, String text) {
    r.note = text.trim();
    r.noteOk = r.note.isEmpty ? null : _checkNote(r);
    _compute(r);
    changed();
  }

  bool _checkNote(MatchRecord r) {
    final words = RegExp(r"[A-Za-zÀ-ÿ']{4,}")
        .allMatches(r.note)
        .map((m) => m.group(0)!.toLowerCase())
        .where(
          (w) => !{
            'injured',
            'injury',
            'will',
            'play',
            'with',
            'that',
            'this',
            'game',
            'match',
            'from',
            'training',
            'today',
            'tomorrow',
          }.contains(w),
        )
        .toSet();
    for (final n in newsFor(news, r.fx.home, r.fx.away)) {
      final t = '${n.title} ${n.desc}'.toLowerCase();
      if (words.any(t.contains) && _missWords.hasMatch(t)) {
        return true;
      }
    }
    return false;
  }

  /// A checked note about a missing player lowers that team's attack.
  double noteFactor(MatchRecord r, bool home) {
    if (r.noteOk != true || !_missWords.hasMatch(r.note)) return 1;
    final t = r.note.toLowerCase();
    final h = nameWordsHit(t, r.fx.home), a = nameWordsHit(t, r.fx.away);
    if (h == a) return 1; // team unclear
    return (home ? h : a) ? 0.9 : 1;
  }

  static bool nameWordsHit(String text, String team) => team
      .toLowerCase()
      .split(RegExp(r'[\s.\-]+'))
      .where((w) => w.length >= 3 && !{'fc', 'afc', 'club'}.contains(w))
      .any(text.contains);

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
    if (_osCache != null) return _osCache;
    final o = OldStudy();
    for (final x in [oldBase, oldNow]) {
      if (x == null) continue;
      final j = x.toJson();
      final bl = j['b'] as List;
      for (int i = 0; i < o.bands.length && i < bl.length; i++) {
        o.bands[i].addJson(bl[i]);
      }
      (j['s'] as Map).forEach((k, v) => o.sit[k]?.addJson(v));
      (j['x'] as Map).forEach((k, v) => o.fx[k]?.addJson(v));
      o.matches += x.matches;
      o.files += x.files;
    }
    o.at = oldNow?.at ?? oldBase?.at;
    return _osCache = o;
  }

  /// Downloads old seasons once, and this season once a day, then studies
  /// them on the phone.
  Future<void> loadOld({bool force = false}) async {
    if (oldLoading) return;
    final now = DateTime.now();
    final needBase =
        oldBase == null || oldBase!.files == 0 || oldBase!.fx['all']!.n == 0;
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
        _osCache = null;
      }
      if (needNow) {
        final o = OldStudy();
        for (final f in oldLeagueFiles.values) {
          final t = await get(codes.first, f);
          if (t != null) o.addCsv(t);
        }
        o.at = now;
        if (o.files > 0 || oldNow == null) oldNow = o;
        _osCache = null;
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
