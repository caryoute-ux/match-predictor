import 'package:flutter_test/flutter_test.dart';
import 'package:match_predictor/insight.dart';
import 'package:match_predictor/odds.dart';

void main() {
  test('favourite factors: streak, rest, drift and the other team', () {
    final f = favFactors(
      favRes: ['W', 'W', 'W', 'W', 'W'],
      dogRes: ['D', 'W', 'D'],
      restDays: 3,
      away: true,
      played: 30,
      total: 38,
      openOdds: 1.30,
      closeOdds: 1.40,
      lastConceded: 2,
    );
    expect(
      f,
      containsAll([
        'streak',
        'busy',
        'away',
        'late',
        'drift',
        'dogForm',
        'conceded',
      ]),
    );
    expect(f.contains('lostLast'), isFalse);
  });

  test('a factor needs 40 games before it counts', () {
    final b = Band('x', 0, 0)
      ..n = 39
      ..won = 20
      ..said = 30;
    expect(factorGap(b), isNull);
    b
      ..n = 40
      ..said = 32;
    expect(factorGap(b)!, closeTo(0.3, 1e-9));
  });

  test('old seasons learn the flexible factors', () {
    final rows = StringBuffer(
      'Date,HomeTeam,AwayTeam,FTHG,FTAG,AvgH,AvgD,AvgA\n',
    );
    final teams = List.generate(10, (i) => 'T$i');
    var d = 1;
    for (int round = 0; round < 6; round++) {
      for (int i = 0; i < 10; i += 2) {
        final h = teams[(i + round) % 10], a = teams[(i + 1 + round * 3) % 10];
        if (h == a) continue;
        rows.writeln('${(d % 28) + 1}/08/2024,$h,$a,2,0,1.30,5.0,9.0');
      }
      d += 4;
    }
    final o = OldStudy()..addCsv(rows.toString());
    expect(o.fx['all']!.n, greaterThan(0));
    expect(o.fx['early']!.n, greaterThan(0));
  });

  test('team names from different sources match', () {
    expect(nameSim('HSV', 'Hamburger SV'), greaterThanOrEqualTo(0.5));
    expect(nameSim('1. FC Köln', '1. FC Cologne'), greaterThanOrEqualTo(0.8));
    expect(nameSim('FC Schalke 04', 'Schalke 04'), greaterThanOrEqualTo(0.8));
    expect(nameSim('Manchester United', 'Manchester City'), lessThan(0.8));
  });
}
