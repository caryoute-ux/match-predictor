import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'markets.dart';
import 'models.dart';
import 'screens/settings.dart';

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

Color roleColor(String role) => role == 'you'
    ? youBlue
    : (role == 'best' || role == 'agent' ? ourPurple : hot);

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

// ---------- Shared pieces of the new design ----------

void openSettings(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

/// The simple settings button for app bars.
Widget settingsButton(BuildContext context) => IconButton(
  onPressed: () => openSettings(context),
  icon: const Icon(Icons.settings_outlined),
  tooltip: 'Settings',
);

/// The app logo: a ball on green with an orange rising line.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 34});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _LogoPainter());
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final u = s.width / 64;
    final bg = RRect.fromRectAndRadius(
      Offset.zero & s,
      Radius.circular(15 * u),
    );
    c.drawRRect(bg, Paint()..color = pitch);
    final ring = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5 * u;
    c.drawCircle(Offset(30 * u, 32 * u), 18 * u, ring);
    final pent = Path()
      ..moveTo(30 * u, 22.5 * u)
      ..lineTo(38.5 * u, 28.7 * u)
      ..lineTo(35.3 * u, 38.7 * u)
      ..lineTo(24.7 * u, 38.7 * u)
      ..lineTo(21.5 * u, 28.7 * u)
      ..close();
    c.drawPath(pent, Paint()..color = ink);
    final line = Path()
      ..moveTo(12 * u, 50 * u)
      ..lineTo(26 * u, 38 * u)
      ..lineTo(34 * u, 43 * u)
      ..lineTo(51 * u, 22 * u);
    c.drawPath(
      line,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * u
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    c.drawCircle(
      Offset(52 * u, 21 * u),
      4.5 * u,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Utayac's face.
class UtayacAvatar extends StatelessWidget {
  final double size;
  const UtayacAvatar({super.key, this.size = 40});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: size > 30 ? 2 : 0),
    ),
    child: ClipOval(child: Image.asset('assets/utayac.png', fit: BoxFit.cover)),
  );
}

/// A big section title, like "This season".
class Heading extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const Heading(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Small grey text.
class Hint extends StatelessWidget {
  final String text;
  const Hint(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: TextStyle(fontSize: 13.5, color: Theme.of(context).hintColor),
    ),
  );
}

/// A coloured box for warnings and tips.
class InfoBox extends StatelessWidget {
  final Widget child;
  final Color color;
  const InfoBox({super.key, required this.child, this.color = hot});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

/// A thin progress bar for percentages.
class PctBar extends StatelessWidget {
  final double value; // 0..1
  final Color color;
  final double height;
  const PctBar(this.value, {super.key, this.color = pitch, this.height = 8});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: LinearProgressIndicator(
      value: value.clamp(0, 1),
      minHeight: height,
      color: color,
      backgroundColor: Theme.of(context).dividerColor.withValues(alpha: 0.35),
    ),
  );
}

/// Odds text: "1.45", or "≈1.45" when the app estimated it.
String oddsText(double? odds, double p) =>
    odds == null ? '≈${(1 / p).toStringAsFixed(2)}' : odds.toStringAsFixed(2);

/// The three players (and old names from earlier versions).
const players = {
  'ronin': 'Ronin',
  'atlas': 'Atlas',
  'you': 'You',
  'utayac': 'Utayac',
  'agent': 'Agent',
  'high': 'High stake',
};
Color playerColor(String who) => switch (who) {
  'you' => youBlue,
  'atlas' || 'agent' => ourPurple,
  'high' => Colors.red,
  _ => pitch,
};

const slipNames = {
  'shield': ('🛡', 'Shield', 'Safe combo'),
  'power': ('⚡', 'Power', 'Main combo'),
  'singles': ('🎯', 'Singles', 'Up to 5 single bets'),
  'rocket': ('🚀', 'Rocket', 'Total odds 10 or more'),
};

String money(double v, {bool sign = true}) {
  final s = v.abs() >= 100
      ? v.abs().toStringAsFixed(0)
      : v.abs().toStringAsFixed(2);
  return '${v < 0 ? '−' : (sign && v > 0 ? '+' : '')}\$$s';
}

/// "Today", "Tomorrow", "Yesterday" or "Mon 7".
String dayName(int offset) {
  if (offset == 0) return 'Today';
  if (offset == 1) return 'Tomorrow';
  if (offset == -1) return 'Yesterday';
  final d = DateTime.now().add(Duration(days: offset));
  const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${w[d.weekday - 1]} ${d.day}';
}
