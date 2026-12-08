import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'markets.dart';
import 'models.dart';

class Tag extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  const Tag(this.text, {super.key, this.bg = hot, this.fg = Colors.white});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13),
    ),
  );
}

Tag confTag(double p) {
  final c = confidence(p);
  final col = c == 'High'
      ? Colors.green
      : (c == 'Medium' ? Colors.amber.shade800 : Colors.grey);
  return Tag(c, bg: col.withValues(alpha: 0.18), fg: col);
}

class OddsBox extends StatelessWidget {
  final double odds;
  final bool estimated; // no bookmaker odds: "≈" and grey
  const OddsBox(this.odds, {super.key, this.estimated = false});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      '${estimated ? '≈' : ''}${odds.toStringAsFixed(2)}',
      style: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 14,
        color: estimated ? Theme.of(context).hintColor : null,
      ),
    ),
  );
}

/// Odds movement since the app first saw them: "↓ was 1.80".
Widget moveTag(BuildContext context, Quote? q) {
  if (q == null || q.move.abs() < 0.03) return const SizedBox.shrink();
  final down = q.move < 0;
  final strong = q.move.abs() >= 0.08;
  return Text(
    '${down ? '↓' : '↑'} was ${q.open.toStringAsFixed(2)}${strong && down ? ' · money coming' : ''}',
    style: TextStyle(
      fontSize: 13,
      fontWeight: strong ? FontWeight.w700 : FontWeight.normal,
      color: strong
          ? (down ? Colors.green.shade700 : hot)
          : Theme.of(context).hintColor,
    ),
  );
}

/// "Value +6%" when chance × odds is above 1.
Widget valueTag(double p, double? odds) {
  if (odds == null) return const SizedBox.shrink();
  final v = p * odds - 1;
  if (v < 0.02) return const SizedBox.shrink();
  return Tag(
    'Value +${(v * 100).round()}%',
    bg: Colors.green.withValues(alpha: 0.18),
    fg: Colors.green.shade800,
  );
}

/// One row: "App ███████░░░ 81%".
class FixedScale extends StatelessWidget {
  final String who;
  final double value; // 0..1
  final Color color;
  const FixedScale(this.who, this.value, {super.key, this.color = hot});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 40,
        child: Text(
          who,
          style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
        ),
      ),
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 8,
            color: color,
            backgroundColor: Theme.of(context).dividerColor,
          ),
        ),
      ),
      SizedBox(
        width: 48,
        child: Text(
          '${(value * 100).round()}%',
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
    ],
  );
}

/// One row with a slider: "You ──●───── 70%".
class SliderScale extends StatelessWidget {
  final String who;
  final int? value; // 1..100
  final ValueChanged<int>? onChanged;
  const SliderScale(this.who, this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 40,
        child: Text(
          who,
          style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
        ),
      ),
      Expanded(
        child: Opacity(
          opacity: value == null ? 0.45 : 1,
          child: Slider(
            value: (value ?? 50).toDouble(),
            min: 1,
            max: 100,
            activeColor: youBlue,
            onChanged: onChanged == null ? null : (v) => onChanged!(v.round()),
          ),
        ),
      ),
      SizedBox(
        width: 48,
        child: Text(
          value == null ? '–' : '$value%',
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
    ],
  );
}

Color roleColor(String role) =>
    role == 'you' ? youBlue : (role == 'best' ? ourPurple : hot);

String fmtTime(DateTime utc) {
  final k = utc.toLocal();
  return '${k.hour.toString().padLeft(2, '0')}:${k.minute.toString().padLeft(2, '0')}';
}

String fmtDate(DateTime utc) {
  final k = utc.toLocal();
  const m = [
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
  return '${k.day} ${m[k.month - 1]}';
}

Widget wonIcon(bool? w) => w == null
    ? const Icon(Icons.schedule, size: 18, color: Colors.grey)
    : Icon(
        w ? Icons.check_circle : Icons.cancel,
        size: 18,
        color: w ? Colors.green : Colors.red,
      );

String betLine(Bet b) => b.label;
