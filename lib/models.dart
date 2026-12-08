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

class Bet {
  String marketId;
  String label;
  double prob; // the app's chance, 0..1
  double? odds; // the odds you got
  int? myPct; // your chance for this bet, 1..100
  int? aiAgree; // AI agreement, 1..100
  int? myAgree; // your agreement, 1..100
  bool? won;

  Bet(
    this.marketId,
    this.label,
    this.prob, {
    this.odds,
    this.myPct,
    this.aiAgree,
    this.myAgree,
    this.won,
  });

  Map<String, dynamic> toJson() => {
    'm': marketId,
    'l': label,
    'p': prob,
    'o': odds,
    'mp': myPct,
    'aa': aiAgree,
    'ma': myAgree,
    'w': won,
  };

  factory Bet.fromJson(Map<String, dynamic> j) => Bet(
    j['m'],
    j['l'],
    (j['p'] as num).toDouble(),
    odds: (j['o'] as num?)?.toDouble(),
    myPct: j['mp'],
    aiAgree: j['aa'],
    myAgree: j['ma'],
    won: j['w'],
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

/// Everything about one match: the numbers, the 3 bets, the chat and the result.
class MatchRecord {
  Fixture fx;
  double lh, la; // expected goals
  List<String> why; // reasons from the statistics
  List<Bet> app;
  Bet? you;
  Bet? our;
  String note;
  String? aiWhy;
  String? lesson;
  List<ChatMsg> chat;

  MatchRecord({
    required this.fx,
    required this.lh,
    required this.la,
    required this.why,
    required this.app,
    this.you,
    this.our,
    this.note = '',
    this.aiWhy,
    this.lesson,
    List<ChatMsg>? chat,
  }) : chat = chat ?? [];

  bool get hasUserBet => you != null || our != null;
  Iterable<Bet> get allBets sync* {
    yield* app;
    if (you != null) yield you!;
    if (our != null) yield our!;
  }

  Map<String, dynamic> toJson() => {
    'fx': fx.toJson(),
    'lh': lh,
    'la': la,
    'why': why,
    'app': app.map((b) => b.toJson()).toList(),
    'you': you?.toJson(),
    'our': our?.toJson(),
    'note': note,
    'aiWhy': aiWhy,
    'lesson': lesson,
    'chat': chat.map((c) => c.toJson()).toList(),
  };

  factory MatchRecord.fromJson(Map<String, dynamic> j) => MatchRecord(
    fx: Fixture.fromJson(j['fx']),
    lh: (j['lh'] as num).toDouble(),
    la: (j['la'] as num).toDouble(),
    why: List<String>.from(j['why'] ?? []),
    app: (j['app'] as List).map((b) => Bet.fromJson(b)).toList(),
    you: j['you'] == null ? null : Bet.fromJson(j['you']),
    our: j['our'] == null ? null : Bet.fromJson(j['our']),
    note: j['note'] ?? '',
    aiWhy: j['aiWhy'],
    lesson: j['lesson'],
    chat: (j['chat'] as List? ?? []).map((c) => ChatMsg.fromJson(c)).toList(),
  );
}

class ComboLeg {
  final int matchId;
  final String marketId, label, matchName;
  final double prob;
  bool? won;
  ComboLeg(
    this.matchId,
    this.marketId,
    this.label,
    this.matchName,
    this.prob, {
    this.won,
  });
  Map<String, dynamic> toJson() => {
    'id': matchId,
    'm': marketId,
    'l': label,
    'n': matchName,
    'p': prob,
    'w': won,
  };
  factory ComboLeg.fromJson(Map<String, dynamic> j) => ComboLeg(
    j['id'],
    j['m'],
    j['l'],
    j['n'],
    (j['p'] as num).toDouble(),
    won: j['w'],
  );
}

class Combo {
  final DateTime created;
  final List<ComboLeg> legs;
  double? odds;
  Combo(this.created, this.legs, {this.odds});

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
  };
  factory Combo.fromJson(Map<String, dynamic> j) => Combo(
    DateTime.parse(j['c']),
    (j['legs'] as List).map((l) => ComboLeg.fromJson(l)).toList(),
    odds: (j['o'] as num?)?.toDouble(),
  );
}

class Settings {
  String footballKey;
  String deepseekKey;
  double lo, hi;
  Map<String, bool> leagues;
  Settings({
    this.footballKey = '',
    this.deepseekKey = '',
    this.lo = 1.2,
    this.hi = 2.2,
    Map<String, bool>? leagues,
  }) : leagues = leagues ?? {for (final c in leagueCodes.keys) c: true};

  Map<String, dynamic> toJson() => {
    'fk': footballKey,
    'dk': deepseekKey,
    'lo': lo,
    'hi': hi,
    'lg': leagues,
  };
  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    footballKey: j['fk'] ?? '',
    deepseekKey: j['dk'] ?? '',
    lo: (j['lo'] as num?)?.toDouble() ?? 1.2,
    hi: (j['hi'] as num?)?.toDouble() ?? 2.2,
    leagues: {
      for (final c in leagueCodes.keys)
        c: (j['lg'] as Map?)?[c] as bool? ?? true,
    },
  );
}

/// The 8 leagues in the free football-data.org plan.
const leagueCodes = {
  'PL': 'Premier League',
  'PD': 'LaLiga',
  'SA': 'Serie A',
  'BL1': 'Bundesliga',
  'FL1': 'Ligue 1',
  'CL': 'Champions League',
  'DED': 'Eredivisie',
  'PPL': 'Primeira Liga',
};
