// Data saved on the phone. Everything converts to and from JSON.

class Fixture {
  final int id;
  final String comp; // competition code, like PL
  final String compName;
  final DateTime kickoff; // UTC
  final String home, away;
  final int homeId, awayId;
  String status;
  int? ftH, ftA, htH, htA;

  Fixture({
    required this.id,
    required this.comp,
    required this.compName,
    required this.kickoff,
    required this.home,
    required this.away,
    required this.homeId,
    required this.awayId,
    this.status = 'SCHEDULED',
    this.ftH,
    this.ftA,
    this.htH,
    this.htA,
  });

  bool get finished => status == 'FINISHED' && ftH != null && ftA != null;
  bool get started => DateTime.now().toUtc().isAfter(kickoff);

  Map<String, dynamic> toJson() => {
    'id': id,
    'comp': comp,
    'compName': compName,
    'kickoff': kickoff.toIso8601String(),
    'home': home,
    'away': away,
    'homeId': homeId,
    'awayId': awayId,
    'status': status,
    'ftH': ftH,
    'ftA': ftA,
    'htH': htH,
    'htA': htA,
  };

  factory Fixture.fromJson(Map<String, dynamic> j) => Fixture(
    id: j['id'],
    comp: j['comp'],
    compName: j['compName'],
    kickoff: DateTime.parse(j['kickoff']),
    home: j['home'],
    away: j['away'],
    homeId: j['homeId'],
    awayId: j['awayId'],
    status: j['status'] ?? 'SCHEDULED',
    ftH: j['ftH'],
    ftA: j['ftA'],
    htH: j['htH'],
    htA: j['htA'],
  );

  /// Reads one match from the football-data.org API.
  factory Fixture.fromApi(Map<String, dynamic> m) {
    String name(Map t) => (t['shortName'] ?? t['name'] ?? '?').toString();
    final score = (m['score'] ?? {}) as Map;
    final ft = (score['fullTime'] ?? {}) as Map;
    final ht = (score['halfTime'] ?? {}) as Map;
    return Fixture(
      id: m['id'],
      comp: m['competition']?['code'] ?? '',
      compName: m['competition']?['name'] ?? '',
      kickoff: DateTime.parse(m['utcDate']),
      home: name(m['homeTeam']),
      away: name(m['awayTeam']),
      homeId: m['homeTeam']['id'] ?? 0,
      awayId: m['awayTeam']['id'] ?? 0,
      status: m['status'] ?? 'SCHEDULED',
      ftH: ft['home'],
      ftA: ft['away'],
      htH: ht['home'],
      htA: ht['away'],
    );
  }
}

double? _d(dynamic v) => (v as num?)?.toDouble();

class Bet {
  String marketId;
  String label;
  double prob; // the app's chance, 0..1
  double? odds; // bookmaker odds (or your odds)
  bool estOdds; // true = no real odds, fair odds estimated by the app
  double? statsP; // chance from season statistics only
  double? marketP; // chance from the bookmaker odds only (margin removed)
  double? openOdds; // first odds the app saw
  double? closeOdds; // last odds before kick-off (from price history)
  int? myPct; // your chance for this bet, 1..100
  int? aiAgree; // AI agreement, 1..100
  int? myAgree; // your agreement, 1..100
  bool? won;
  String? res; // 'back' = stake back, 'unknown' = the free data cannot tell

  Bet(
    this.marketId,
    this.label,
    this.prob, {
    this.odds,
    this.estOdds = false,
    this.statsP,
    this.marketP,
    this.openOdds,
    this.closeOdds,
    this.myPct,
    this.aiAgree,
    this.myAgree,
    this.won,
    this.res,
  });

  /// Expected value per 1 unit: +0.05 means +5%.
  double? get value => odds == null ? null : prob * odds! - 1;

  Map<String, dynamic> toJson() => {
    'm': marketId,
    'l': label,
    'p': prob,
    'o': odds,
    'eo': estOdds,
    'sp': statsP,
    'kp': marketP,
    'oo': openOdds,
    'co': closeOdds,
    'mp': myPct,
    'aa': aiAgree,
    'ma': myAgree,
    'w': won,
    'x': res,
  };

  factory Bet.fromJson(Map<String, dynamic> j) => Bet(
    j['m'],
    j['l'],
    (j['p'] as num).toDouble(),
    odds: _d(j['o']),
    estOdds: j['eo'] ?? false,
    statsP: _d(j['sp']),
    marketP: _d(j['kp']),
    openOdds: _d(j['oo']),
    closeOdds: _d(j['co']),
    myPct: j['mp'],
    aiAgree: j['aa'],
    myAgree: j['ma'],
    won: j['w'],
    res: j['x'],
  );
}

class ChatMsg {
  final String role; // 'user' or 'ai'
  final String text;
  final DateTime at;
  ChatMsg(this.role, this.text, this.at);
  Map<String, dynamic> toJson() => {
    'r': role,
    't': text,
    'at': at.toIso8601String(),
  };
  factory ChatMsg.fromJson(Map<String, dynamic> j) =>
      ChatMsg(j['r'], j['t'], DateTime.parse(j['at']));
}

/// One bookmaker price for one pick, with the first price seen.
class Quote {
  double price;
  double open;
  DateTime openAt;
  DateTime at;
  Quote(this.price, this.open, this.openAt, this.at);
  double get move => (price - open) / open; // negative = odds dropped
  Map<String, dynamic> toJson() => {
    'p': price,
    'o': open,
    'oa': openAt.toIso8601String(),
    'a': at.toIso8601String(),
  };
  factory Quote.fromJson(Map<String, dynamic> j) => Quote(
    (j['p'] as num).toDouble(),
    (j['o'] as num).toDouble(),
    DateTime.parse(j['oa']),
    DateTime.parse(j['a']),
  );
}

/// Everything about one match: numbers, odds, bets, chat and result.
class MatchRecord {
  Fixture fx;
  double lh, la; // expected goals used (blend)
  double? lhStats, laStats; // from season statistics
  double? lhMarket, laMarket; // from the bookmaker odds
  List<String> why; // reasons from the statistics
  List<Bet> app; // my bets (1 or 2)
  List<Bet> picks; // your picks
  Bet? best; // best decision
  String? bestWhy;
  String? feel; // agent's feeling: "label|text"
  String note;
  bool? noteOk; // note checked in the news: true, false, null = not checked
  String? aiWhy;
  String? lesson;
  String? oddsFixtureId; // OddsPapi fixture id
  int hcSign; // 1 = bookmaker handicap is for the home team, -1 = away
  bool closeDone; // closing odds already looked up
  Map<String, Quote> quotes; // bookmaker odds per pick id
  List<ChatMsg> chat;

  MatchRecord({
    required this.fx,
    required this.lh,
    required this.la,
    required this.why,
    required this.app,
    this.lhStats,
    this.laStats,
    this.lhMarket,
    this.laMarket,
    List<Bet>? picks,
    this.best,
    this.bestWhy,
    this.feel,
    this.note = '',
    this.noteOk,
    this.aiWhy,
    this.lesson,
    this.oddsFixtureId,
    this.hcSign = 1,
    this.closeDone = false,
    Map<String, Quote>? quotes,
    List<ChatMsg>? chat,
  }) : picks = picks ?? [],
       quotes = quotes ?? {},
       chat = chat ?? [];

  bool get hasUserBet => picks.isNotEmpty || best != null;
  Iterable<Bet> get allBets sync* {
    yield* app;
    yield* picks;
    if (best != null) yield best!;
  }

  Map<String, dynamic> toJson() => {
    'fx': fx.toJson(),
    'lh': lh,
    'la': la,
    'lhS': lhStats,
    'laS': laStats,
    'lhM': lhMarket,
    'laM': laMarket,
    'why': why,
    'app': app.map((b) => b.toJson()).toList(),
    'picks': picks.map((b) => b.toJson()).toList(),
    'best': best?.toJson(),
    'bestWhy': bestWhy,
    'feel': feel,
    'note': note,
    'nok': noteOk,
    'aiWhy': aiWhy,
    'lesson': lesson,
    'opf': oddsFixtureId,
    'hs': hcSign,
    'cd': closeDone,
    'q': quotes.map((k, v) => MapEntry(k, v.toJson())),
    'chat': chat.map((c) => c.toJson()).toList(),
  };

  factory MatchRecord.fromJson(Map<String, dynamic> j) => MatchRecord(
    fx: Fixture.fromJson(j['fx']),
    lh: (j['lh'] as num).toDouble(),
    la: (j['la'] as num).toDouble(),
    lhStats: _d(j['lhS']),
    laStats: _d(j['laS']),
    lhMarket: _d(j['lhM']),
    laMarket: _d(j['laM']),
    why: List<String>.from(j['why'] ?? []),
    app: (j['app'] as List).map((b) => Bet.fromJson(b)).toList(),
    picks: [
      ...(j['picks'] as List? ?? []).map((b) => Bet.fromJson(b)),
      // Version 1 had one "your bet".
      if (j['picks'] == null && j['you'] != null) Bet.fromJson(j['you']),
    ],
    best: j['best'] != null
        ? Bet.fromJson(j['best'])
        : (j['our'] != null ? Bet.fromJson(j['our']) : null),
    bestWhy: j['bestWhy'],
    feel: j['feel'],
    note: j['note'] ?? '',
    noteOk: j['nok'],
    aiWhy: j['aiWhy'],
    lesson: j['lesson'],
    oddsFixtureId: j['opf'],
    hcSign: j['hs'] ?? 1,
    closeDone: j['cd'] ?? false,
    quotes: ((j['q'] as Map?) ?? {}).map(
      (k, v) => MapEntry(k as String, Quote.fromJson(v)),
    ),
    chat: (j['chat'] as List? ?? []).map((c) => ChatMsg.fromJson(c)).toList(),
  );
}

class ComboLeg {
  final int matchId;
  final String marketId, label, matchName;
  final double prob;
  final double? odds;
  final String? was; // the bet the agent replaced
  final String? why; // why the agent replaced it
  bool? won;
  ComboLeg(
    this.matchId,
    this.marketId,
    this.label,
    this.matchName,
    this.prob, {
    this.odds,
    this.won,
    this.was,
    this.why,
  });

  Map<String, dynamic> toJson() => {
    'id': matchId,
    'm': marketId,
    'l': label,
    'n': matchName,
    'p': prob,
    'o': odds,
    'w': won,
    if (was != null) 'was': was,
    if (why != null) 'why': why,
  };
  factory ComboLeg.fromJson(Map<String, dynamic> j) => ComboLeg(
    j['id'],
    j['m'],
    j['l'],
    j['n'],
    (j['p'] as num).toDouble(),
    odds: _d(j['o']),
    won: j['w'],
    was: j['was'],
    why: j['why'],
  );
}

class Combo {
  final DateTime created;
  List<ComboLeg> legs;
  double? odds;
  String who; // 'ronin', 'atlas' or 'you' (old: 'utayac', 'agent', 'high')
  String day; // like 2026-12-09
  String kind; // 'shield', 'power', 'singles', 'rocket' ('' = old combo)
  double stake; // money on the slip (on each bet for singles)
  String? note; // why the player chose this slip
  Combo(
    this.created,
    this.legs, {
    this.odds,
    this.who = '',
    this.day = '',
    this.kind = '',
    this.stake = 1,
    this.note,
  });

  bool get singles => kind == 'singles';

  /// Odds of one leg: the bookmaker's, else the fair odds of our chance.
  static double legOdds(ComboLeg l) => l.odds ?? 1 / l.prob.clamp(0.02, 1);

  double get totalOdds => legs.fold(1.0, (s, l) => s * legOdds(l));

  /// Money won or lost so far: a combo pays stake x (odds - 1) or loses
  /// the stake; singles count each bet alone. null = nothing settled yet.
  double? get profit {
    if (legs.isEmpty) return null;
    if (singles) {
      final done = legs.where((l) => l.won != null);
      if (done.isEmpty) return null;
      return done.fold<double>(
        0,
        (s, l) => s + (l.won! ? stake * (legOdds(l) - 1) : -stake),
      );
    }
    final w = won;
    if (w == null) return null;
    return w ? stake * (totalOdds - 1) : -stake;
  }

  /// Money put on the slip (settled part only).
  double get staked => singles
      ? legs.where((l) => l.won != null).length * stake
      : (won == null ? 0 : stake);

  double get prob => legs.fold(1.0, (s, l) => s * l.prob);

  /// true = won, false = lost, null = still waiting for results.
  bool? get won {
    if (legs.any((l) => l.won == false)) return false;
    if (legs.every((l) => l.won == true)) return true;
    return null;
  }

  Map<String, dynamic> toJson() => {
    'c': created.toIso8601String(),
    'legs': legs.map((l) => l.toJson()).toList(),
    'o': odds,
    'who': who,
    'day': day,
    'k': kind,
    'st': stake,
    if (note != null) 'nt': note,
  };
  factory Combo.fromJson(Map<String, dynamic> j) => Combo(
    DateTime.parse(j['c']),
    (j['legs'] as List).map((l) => ComboLeg.fromJson(l)).toList(),
    odds: _d(j['o']),
    who: j['who'] ?? '',
    day: j['day'] ?? '',
    kind: j['k'] ?? '',
    stake: _d(j['st']) ?? 1,
    note: j['nt'],
  );
}

class Settings {
  String footballKey;
  String deepseekKey;
  String oddsKey;
  String afKey; // API-Football
  String bookmaker;
  double lo, hi;
  double agentLo, agentHi; // odds per bet for Ronin and Atlas
  bool sameRange; // true = the same odds rule for you too
  double rocketMax; // highest odds of one Rocket bet
  double stake; // money on each slip, in dollars
  Map<String, bool> leagues;
  Settings({
    this.footballKey = '',
    this.deepseekKey = '',
    this.oddsKey = '',
    this.afKey = '',
    this.bookmaker = '1xbet',
    this.lo = 1.2,
    this.hi = 2.2,
    this.agentLo = 1.25,
    this.agentHi = 1.8,
    this.sameRange = false,
    this.rocketMax = 3.0,
    this.stake = 1,
    Map<String, bool>? leagues,
  }) : leagues = leagues ?? {for (final c in leagueCodes.keys) c: true};

  Map<String, dynamic> toJson() => {
    'fk': footballKey,
    'dk': deepseekKey,
    'ok': oddsKey,
    'ak': afKey,
    'bk': bookmaker,
    'lo': lo,
    'hi': hi,
    'alo': agentLo,
    'ahi': agentHi,
    'same': sameRange,
    'rmax': rocketMax,
    'stake': stake,
    'lg': leagues,
  };
  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    footballKey: j['fk'] ?? '',
    deepseekKey: j['dk'] ?? '',
    oddsKey: j['ok'] ?? '',
    afKey: j['ak'] ?? '',
    bookmaker: bookmakers.contains(j['bk']) ? j['bk'] : '1xbet',
    lo: _d(j['lo']) ?? 1.2,
    hi: _d(j['hi']) ?? 2.2,
    agentLo: _d(j['alo']) ?? 1.25,
    agentHi: _d(j['ahi']) ?? 1.8,
    sameRange: j['same'] ?? false,
    rocketMax: _d(j['rmax']) ?? 3.0,
    stake: _d(j['stake']) ?? 1,
    leagues: {
      for (final c in leagueCodes.keys)
        c: (j['lg'] as Map?)?[c] as bool? ?? true,
    },
  );
}

/// The 8 leagues in the free football-data.org plan, then the Europa League
/// and the Conference League (from ESPN, also free).
const leagueCodes = {
  'PL': 'Premier League',
  'PD': 'LaLiga',
  'SA': 'Serie A',
  'BL1': 'Bundesliga',
  'FL1': 'Ligue 1',
  'CL': 'Champions League',
  'EL': 'Europa League',
  'ECL': 'Conference League',
  'DED': 'Eredivisie',
  'PPL': 'Primeira Liga',
};

/// Bookmakers the odds service knows (its own names).
const bookmakers = [
  '1xbet',
  'bet365',
  'pinnacle',
  'williamhill',
  'paddypower',
  'ladbrokes',
];

/// OddsPapi league ids (same numbers as Sofascore / Betradar).
const oddsTournaments = {
  'PL': 17,
  'PD': 8,
  'SA': 23,
  'BL1': 35,
  'FL1': 34,
  'CL': 7,
  'EL': 679,
  'ECL': 17015,
  'DED': 37,
  'PPL': 238,
};
