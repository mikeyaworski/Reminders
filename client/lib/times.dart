/// Reads and writes the times and intervals that people type.
library;

const _units = {
  's': Duration(seconds: 1),
  'm': Duration(minutes: 1),
  'h': Duration(hours: 1),
  'd': Duration(days: 1),
  'w': Duration(days: 7),
};
final _part = RegExp(
  r'(\d+(?:\.\d+)?)\s*(seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w)(?![a-z])',
);

/// Reads durations such as "10 minutes", "2h" or "1 hour 30 min".
Duration? parseDelay(String input) {
  final text = input.toLowerCase().trim().replaceFirst(RegExp(r'^in\s+'), '');
  final rest = text.replaceAll(_part, '').replaceAll(RegExp(r'[\s,]|and'), '');
  if (text.isEmpty || rest.isNotEmpty) return null;
  var total = Duration.zero;
  for (final m in _part.allMatches(text)) {
    total += _units[m[2]![0]]! * double.parse(m[1]!);
  }
  return total > Duration.zero && total.inDays < 36500 ? total : null;
}

final _date = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[t\s]+|$)');
final _clock = RegExp(
  r'^(\d{1,2})(?::(\d{2})(?::(\d{2}))?)?\s*(?:([ap])\.?m?\.?)?$',
);

/// Reads a delay from now, or "18:30", "6pm", "tomorrow 9:00" or
/// "2027-01-31 18:30". A time without a day is the next one to come.
DateTime? parseTime(String input, DateTime now) {
  final delay = parseDelay(input);
  if (delay != null) return now.add(delay);

  var text = input.toLowerCase().trim();
  DateTime? day;
  final date = _date.firstMatch(text);
  if (date != null) {
    final [y, m, d] = [for (var i = 1; i <= 3; i++) int.parse(date[i]!)];
    day = DateTime(y, m, d);
    if (day.month != m || day.day != d) return null;
    text = text.substring(date.end);
  } else if (text.startsWith('today')) {
    day = DateTime(now.year, now.month, now.day);
    text = text.substring(5);
  } else if (text.startsWith('tomorrow')) {
    day = DateTime(now.year, now.month, now.day + 1);
    text = text.substring(8);
  }
  text = text.trim().replaceFirst(RegExp(r'^at\s+'), '');

  final clock = _clock.firstMatch(text);
  if (clock == null) return null;
  var hour = int.parse(clock[1]!);
  final minute = int.parse(clock[2] ?? '0');
  final second = int.parse(clock[3] ?? '0');
  final half = clock[4];
  // "10" alone could be anything.
  if (clock[2] == null && half == null) return null;
  if (half != null) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (half == 'p' ? 12 : 0);
  }
  if (hour > 23 || minute > 59 || second > 59) return null;
  if (day != null) {
    return DateTime(day.year, day.month, day.day, hour, minute, second);
  }
  final today = DateTime(now.year, now.month, now.day, hour, minute, second);
  return today.isAfter(now)
      ? today
      : DateTime(now.year, now.month, now.day + 1, hour, minute, second);
}

/// Writes a time the way [parseTime] reads it.
String typedTime(DateTime t) {
  String two(int n) => '$n'.padLeft(2, '0');
  final seconds = t.second == 0 ? '' : ':${two(t.second)}';
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}$seconds';
}

/// The number and unit that an interval in seconds is easiest to read in.
(int, String) splitInterval(int seconds) {
  for (final (size, name) in const [
    (604800, 'weeks'),
    (86400, 'days'),
    (3600, 'hours'),
    (60, 'minutes'),
  ]) {
    if (seconds % size == 0) return (seconds ~/ size, name);
  }
  return (seconds, 'seconds');
}

String describeInterval(int seconds) {
  final (n, unit) = splitInterval(seconds);
  final one = unit.substring(0, unit.length - 1);
  return n == 1 ? 'Every $one' : 'Every $n $unit';
}

/// "in 5 min", "in 3 h 20 min" or "in 12 days".
String describeWait(Duration wait) {
  if (wait.inSeconds < 60) return 'in less than a minute';
  if (wait.inMinutes < 60) return 'in ${wait.inMinutes} min';
  if (wait.inHours < 24) {
    final minutes = wait.inMinutes % 60;
    return 'in ${wait.inHours} h${minutes == 0 ? '' : ' $minutes min'}';
  }
  return wait.inDays == 1 ? 'in 1 day' : 'in ${wait.inDays} days';
}
