import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart' show ChangeNotifier;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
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
      {}; // comp -> [homeId, awayId, ftH, ftA, kickoffMs]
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
    if (save) {
      relearn();
      changed();
    }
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
      relearn();
      await refreshOdds();
      await _closingOdds();
      relearn();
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
    r.app = chooseAppBets(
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
    try {
      final api = OddsPapi(settings.oddsKey);
      final (used, limit) = await api.account();
      oddsUsed = used;
      oddsLimit = limit;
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
        return;
      }
      if (catalogue.isEmpty) {
        catalogue = await api.catalogue();
        oddsUsed = oddsUsed! + 1;
      }
      final fixtures = <OddsFixture>[];
      for (int i = 0; i < tids.length; i += 5) {
        fixtures.addAll(
          await api.byTournaments(
            tids.sublist(i, min(i + 5, tids.length)),
            settings.bookmaker,
          ),
        );
        oddsUsed = oddsUsed! + 1;
      }
      final unknown = {
        for (final f in fixtures) ...[f.p1, f.p2],
      }.where((id) => !teamNames.containsKey(id));
      if (unknown.isNotEmpty &&
          (teamsTime == null ||
              now.difference(teamsTime!) > const Duration(hours: 20))) {
        final all = await api.participants();
        oddsUsed = oddsUsed! + 1;
        teamsTime = now;
        for (final f in fixtures) {
          for (final id in [f.p1, f.p2]) {
            if (all[id] != null) teamNames[id] = all[id]!;
          }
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
          if (f.start.difference(r.fx.kickoff).inMinutes.abs() > 180) continue;
          final s1 = nameSim(r.fx.home, teamNames[f.p1] ?? '');
          final s2 = nameSim(r.fx.away, teamNames[f.p2] ?? '');
          if (s1 < 0.34 || s2 < 0.34) continue;
          if (s1 + s2 > bs) {
            bs = s1 + s2;
            best = f;
          }
        }
        if (best == null || best.odds.isEmpty) continue;
        found++;
        foundComps.add(r.fx.comp);
        r.oddsFixtureId = best.id;
        _applyOdds(r, best.odds);
        _compute(r);
      }
      oddsTime = now;
      oddsInfo = 'Odds found for $found of ${todo.length} matches.';
      final missing = comps.where((c) => !foundComps.contains(c)).toList();
      if (missing.isNotEmpty) {
        oddsInfo =
            '$oddsInfo No odds yet for: ${missing.map((c) => leagueCodes[c] ?? c).join(', ')}.';
        if (!tournamentsTried && fixtures.isNotEmpty) {
          await _fixTournaments(api, missing);
        }
      }
    } on ApiError catch (e) {
      oddsInfo = e.message;
    } catch (e) {
      oddsInfo = 'Odds problem: $e';
    } finally {
      oddsLoading = false;
      status = '';
      changed();
    }
  }

  /// If a league id is wrong, look for the right one (once).
  Future<void> _fixTournaments(OddsPapi api, List<String> comps) async {
    tournamentsTried = true;
    const country = {
      'PL': 'england',
      'PD': 'spain',
      'SA': 'italy',
      'BL1': 'germany',
      'FL1': 'france',
      'DED': 'netherlands',
      'PPL': 'portugal',
      'CL': '',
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
