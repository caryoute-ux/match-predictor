import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiError implements Exception {
  final String message;
  ApiError(this.message);
  @override
  String toString() => message;
}

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// football-data.org, free plan: 10 requests per minute.
class FootballApi {
  final String key;
  FootballApi(this.key);

  Future<Map<String, dynamic>> _get(String path, {int tries = 2}) async {
    if (key.isEmpty) {
      throw ApiError('Add your football data key in Settings.');
    }
    final http.Response r;
    try {
      r = await http
          .get(
            Uri.parse('https://api.football-data.org/v4$path'),
            headers: {'X-Auth-Token': key},
          )
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw ApiError(
        'No internet connection, or the football data service is not answering.',
      );
    }
    if (r.statusCode == 429 && tries > 1) {
      // Too many requests: wait and try again.
      await Future.delayed(const Duration(seconds: 61));
      return _get(path, tries: tries - 1);
    }
    if (r.statusCode == 400 || r.statusCode == 403) {
      throw ApiError(
        'The football data key is wrong, or your plan does not allow this. Check the key in Settings.',
      );
    }
    if (r.statusCode != 200) {
      throw ApiError('Football data error ${r.statusCode}. Try again later.');
    }
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<List<Fixture>> matches(
    DateTime from,
    DateTime to,
    List<String> comps,
  ) async {
    final j = await _get(
      '/matches?dateFrom=${ymd(from)}&dateTo=${ymd(to)}&competitions=${comps.join(',')}',
    );
    return (j['matches'] as List).map((m) => Fixture.fromApi(m)).toList();
  }

  /// All finished matches of the current season of one competition.
  Future<List<Fixture>> finished(String comp) async {
    final j = await _get('/competitions/$comp/matches?status=FINISHED');
    return (j['matches'] as List).map((m) => Fixture.fromApi(m)).toList();
  }
}

class TeamStats {
  int homeN = 0, homeGF = 0, homeGA = 0;
  int awayN = 0, awayGF = 0, awayGA = 0;
  final List<String> form = []; // last results, newest last: W, D, L
  final List<int> formGF = [], formGA = [];
}

/// Season numbers for one competition.
class LeagueStats {
  final Map<int, TeamStats> teams = {};
  double avgHome = 1.5, avgAway = 1.2;
  int games = 0;

  LeagueStats.fromMatches(List<Fixture> ms) {
    ms.sort((a, b) => a.kickoff.compareTo(b.kickoff));
    int hg = 0, ag = 0;
    for (final m in ms) {
      if (!m.finished) continue;
      games++;
      hg += m.ftH!;
      ag += m.ftA!;
      final h = teams.putIfAbsent(m.homeId, () => TeamStats());
      final a = teams.putIfAbsent(m.awayId, () => TeamStats());
      h.homeN++;
      h.homeGF += m.ftH!;
      h.homeGA += m.ftA!;
      a.awayN++;
      a.awayGF += m.ftA!;
      a.awayGA += m.ftH!;
      final r = m.ftH! > m.ftA! ? 'W' : (m.ftH! == m.ftA! ? 'D' : 'L');
      final ra = r == 'W' ? 'L' : (r == 'L' ? 'W' : 'D');
      h.form.add(r);
      h.formGF.add(m.ftH!);
      h.formGA.add(m.ftA!);
      a.form.add(ra);
      a.formGF.add(m.ftA!);
      a.formGA.add(m.ftH!);
    }
    if (games >= 10) {
      avgHome = hg / games;
      avgAway = ag / games;
    }
  }
}

/// Moves a strength toward 1.0 (average) when there are few games.
double _shrink(double raw, int n, {int k = 4}) => (raw * n + k) / (n + k);

class Expected {
  final double lh, la;
  final List<String> why;
  Expected(this.lh, this.la, this.why);
}

String _f(double x) => x.toStringAsFixed(1);

/// Expected goals for both teams, from season numbers (75%) and the last 6 games (25%).
Expected expectedGoals(
  Fixture fx,
  LeagueStats? homeLeague,
  LeagueStats? awayLeague,
) {
  final lgH = homeLeague ?? awayLeague;
  final lgA = awayLeague ?? homeLeague;
  final h = homeLeague?.teams[fx.homeId];
  final a = awayLeague?.teams[fx.awayId];
  final avgH = lgH?.avgHome ?? 1.5, avgA = lgA?.avgAway ?? 1.2;
  final why = <String>[];

  double hAtt = 1, hDef = 1, aAtt = 1, aDef = 1;
  if (h != null && h.homeN > 0) {
    hAtt = _shrink(h.homeGF / h.homeN / avgH, h.homeN);
    hDef = _shrink(h.homeGA / h.homeN / avgA, h.homeN);
    why.add(
      '${fx.home} at home: ${_f(h.homeGF / h.homeN)} goals scored and ${_f(h.homeGA / h.homeN)} conceded per game (${h.homeN} games).',
    );
  } else {
    why.add(
      'Little data for ${fx.home} this season, so the app uses average numbers.',
    );
  }
  if (a != null && a.awayN > 0) {
    aAtt = _shrink(a.awayGF / a.awayN / avgA, a.awayN);
    aDef = _shrink(a.awayGA / a.awayN / avgH, a.awayN);
    why.add(
      '${fx.away} away: ${_f(a.awayGF / a.awayN)} goals scored and ${_f(a.awayGA / a.awayN)} conceded per game (${a.awayN} games).',
    );
  } else {
    why.add(
      'Little data for ${fx.away} this season, so the app uses average numbers.',
    );
  }
  double lh = avgH * hAtt * aDef;
  double la = avgA * aAtt * hDef;

  // Recent form: last 6 games, home and away together.
  double recent(List<int> xs) {
    final l = xs.length > 6 ? xs.sublist(xs.length - 6) : xs;
    return l.isEmpty ? 0 : l.reduce((s, v) => s + v) / l.length;
  }

  if (h != null && a != null && h.formGF.length >= 4 && a.formGF.length >= 4) {
    final avgAll = (avgH + avgA) / 2;
    final lhForm =
        avgH * (recent(h.formGF) / avgAll) * (recent(a.formGA) / avgAll);
    final laForm =
        avgA * (recent(a.formGF) / avgAll) * (recent(h.formGA) / avgAll);
    lh = 0.75 * lh + 0.25 * lhForm;
    la = 0.75 * la + 0.25 * laForm;
    String last(TeamStats t) =>
        (t.form.length > 5 ? t.form.sublist(t.form.length - 5) : t.form).join(
          ' ',
        );
    why.add(
      'Last 5 results: ${fx.home} ${last(h)} · ${fx.away} ${last(a)} (newest last).',
    );
  }
  lh = lh.clamp(0.2, 4.5);
  la = la.clamp(0.2, 4.5);
  why.add(
    'Expected goals: ${fx.home} ${lh.toStringAsFixed(2)}, ${fx.away} ${la.toStringAsFixed(2)}.',
  );
  return Expected(lh, la, why);
}

/// DeepSeek chat API.
class DeepSeek {
  final String key;
  DeepSeek(this.key);

  /// Tokens of the last answer (for the cost on the Challenge page).
  static int lastIn = 0, lastOut = 0;

  Future<String> chat(List<Map<String, String>> messages) async {
    if (key.isEmpty) throw ApiError('Add your DeepSeek key in Settings.');
    final http.Response r;
    try {
      r = await http
          .post(
            Uri.parse('https://api.deepseek.com/chat/completions'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': 'deepseek-chat',
              'messages': messages,
              'temperature': 0.6,
            }),
          )
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      throw ApiError('No internet connection, or DeepSeek is not answering.');
    }
    if (r.statusCode == 401) {
      throw ApiError('The DeepSeek key is wrong. Check it in Settings.');
    }
    if (r.statusCode == 402) {
      throw ApiError('Your DeepSeek account has no money left.');
    }
    if (r.statusCode != 200) {
      throw ApiError('DeepSeek error ${r.statusCode}. Try again later.');
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final u = j['usage'];
    if (u is Map) {
      lastIn = (u['prompt_tokens'] as num?)?.toInt() ?? 0;
      lastOut = (u['completion_tokens'] as num?)?.toInt() ?? 0;
    }
    return (j['choices'][0]['message']['content'] as String).trim();
  }
}

class NewsItem {
  final String title, desc, source;
  final DateTime? date;
  NewsItem(this.title, this.desc, this.source, this.date);
  Map<String, dynamic> toJson() => {
    't': title,
    'd': desc,
    's': source,
    'at': date?.toIso8601String(),
  };
  factory NewsItem.fromJson(Map<String, dynamic> j) => NewsItem(
    j['t'],
    j['d'],
    j['s'],
    j['at'] == null ? null : DateTime.tryParse(j['at']),
  );
}

/// Free football news feeds (headlines only).
const newsFeeds = {
  'BBC Sport': 'https://feeds.bbci.co.uk/sport/football/rss.xml',
  'ESPN': 'https://www.espn.com/espn/rss/soccer/news',
  'Sky Sports': 'https://www.skysports.com/rss/12040',
  'The Guardian': 'https://www.theguardian.com/football/rss',
};

String _clean(String s) => s
    .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .trim();

Future<List<NewsItem>> fetchNews() async {
  final out = <NewsItem>[];
  await Future.wait(
    newsFeeds.entries.map((f) async {
      try {
        final r = await http
            .get(Uri.parse(f.value))
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) return;
        final body = utf8.decode(r.bodyBytes, allowMalformed: true);
        for (final it in RegExp(r'<item>([\s\S]*?)</item>').allMatches(body)) {
          String tag(String t) => _clean(
            RegExp('<$t>([\\s\\S]*?)</$t>')
                    .firstMatch(it.group(1)!)
                    ?.group(1) ??
                '',
          );
          final date = _parseRssDate(tag('pubDate'));
          out.add(NewsItem(tag('title'), tag('description'), f.key, date));
        }
      } catch (_) {
        // One feed failing is fine.
      }
    }),
  );
  return out;
}

DateTime? _parseRssDate(String s) {
  // Example: Mon, 07 Dec 2026 18:30:00 GMT
  final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2})').firstMatch(s);
  if (m == null) return null;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final mo = months.indexOf(m.group(2)!) + 1;
  if (mo == 0) return null;
  return DateTime.utc(
    int.parse(m.group(3)!),
    mo,
    int.parse(m.group(1)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
  );
}

/// Words that find a team in a headline, like "Arsenal" or "Betis".
List<String> teamWords(String name) {
  const skip = {
    'fc',
    'cf',
    'afc',
    'sc',
    'ac',
    'as',
    'rc',
    'cd',
    'ud',
    'sv',
    'vfb',
    'vfl',
    'tsg',
    'the',
    'de',
    'real',
    'club',
    'city',
    'united',
    'sporting',
    'olympique',
    'stade',
    'borussia',
    'inter',
  };
  final words = name
      .split(RegExp(r'[\s\-]+'))
      .where((w) => w.length >= 4 && !skip.contains(w.toLowerCase()))
      .toList();
  if (words.isEmpty) return [name];
  // Keep full name too for names like "Man City" or "Inter".
  return [name, ...words];
}

List<NewsItem> newsFor(List<NewsItem> all, String home, String away) {
  final hw = teamWords(home), aw = teamWords(away);
  bool has(NewsItem n, List<String> ws) {
    final t = '${n.title} ${n.desc}'.toLowerCase();
    return ws.any((w) => t.contains(w.toLowerCase()));
  }

  return all.where((n) => has(n, hw) || has(n, aw)).take(8).toList();
}
