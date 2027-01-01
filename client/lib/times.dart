/// Reads and writes the times and intervals that people type.
library;

const _units = {
  's': Duration(seconds: 1),
  'm': Duration(minutes: 1),
  'h': Duration(hours: 1),
  'd': Duration(days: 1),
  'w': Duration(days: 7),
};
const _unit =
    r'(seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|wks?|w)(?![a-z])';
final _part = RegExp(r'(\d+(?:\.\d+)?)\s*' + _unit);
final _months = RegExp(r'(\d+)\s*(months?|mos?|years?|yrs?|y)(?![a-z])');

const _numbers = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', //
  'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve',
];
const _anyUnit =
    r'(?=(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?|weeks?|months?|years?)\b)';
final _numberWord = RegExp('\\b(${_numbers.join('|')})\\b');
final _half = RegExp(r'\bhalf\s+(?:an?\s+)?' + _anyUnit);
final _few = RegExp(r'\b(?:a\s+)?(few|couple(?:\s+of)?)\s+' + _anyUnit);
final _one = RegExp(r'\ban?\s+' + _anyUnit);
final _andHalf = RegExp(r'\b(\d+)(\s+[a-z]+)?\s+and\s+a\s+half\b');

/// Writes out numbers: "half an hour" as "0.5 hour", "two days" as "2 days".
String _withDigits(String input) => input
    .toLowerCase()
    .trim()
    .replaceAllMapped(_numberWord, (m) => '${_numbers.indexOf(m[1]!)}')
    .replaceAll(_half, '0.5 ')
    .replaceAllMapped(_few, (m) => m[1] == 'few' ? '3 ' : '2 ')
    .replaceAll(_one, '1 ')
    .replaceAllMapped(_andHalf, (m) => '${m[1]}.5${m[2] ?? ''}');

Duration _sum(Iterable<RegExpMatch> parts) => parts.fold(
  Duration.zero,
  (sum, m) => sum + _units[m[2]![0]]! * double.parse(m[1]!),
);

/// Reads durations such as "10 minutes", "2h" or "1 hour 30 min".
Duration? parseDelay(String input) {
  final text = _withDigits(input).replaceFirst(RegExp(r'^in\s+'), '');
  final rest = text.replaceAll(_part, '').replaceAll(RegExp(r'[\s,]|and'), '');
  if (text.isEmpty || rest.isNotEmpty) return null;
  final total = _sum(_part.allMatches(text));
  return total > Duration.zero && total.inDays < 36500 ? total : null;
}

/// Reads how often something repeats: also "day", "every 2 weeks" or "daily".
Duration? parseInterval(String input) {
  final text = input.toLowerCase().trim().replaceFirst(
    RegExp(r'^every\s+'),
    '',
  );
  return switch (text) {
    'minute' => _units['m'],
    'hour' || 'hourly' => _units['h'],
    'day' || 'daily' => _units['d'],
    'week' || 'weekly' => _units['w'],
    _ => parseDelay(text),
  };
}

const _monthNames =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?';
const _dayNames =
    r'(mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)\b\.?';
const _year = r'(?:\s*,?\s*(\d{4})(?![\d:]))?';
const _zones = {
  'z': 0, 'utc': 0, 'gmt': 0, 'est': -5, 'edt': -4, 'cst': -6, //
  'cdt': -5, 'mst': -7, 'mdt': -6, 'pst': -8, 'pdt': -7,
};

final _yearFirst = RegExp(r'\b(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:t(?=\d)|\b)');
final _slashed = RegExp(
  r'\b(\d{1,2})(?:/(\d{1,2})(?:/(\d{4}|\d{2}))?|\.(\d{1,2})\.(\d{4}))\b',
);
final _monthDay = RegExp(
  '\\b$_monthNames'
  r'\s*(\d{1,2})(?:st|nd|rd|th)?(?![\d:]|\s*[ap]\.?m)'
  '$_year',
);
final _dayMonth = RegExp(
  r'\b(\d{1,2})(?:st|nd|rd|th)?\s*(?:of\s+)?'
  '$_monthNames$_year',
);
final _monthOnly = RegExp('\\b$_monthNames$_year');
final _dayOnly = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)\b');
final _weekday = RegExp('\\b(?:(this|next)\\s+)?$_dayNames');
final _next = RegExp(r'\bnext\s+(week|month|year)\b');
final _dayAfter = RegExp(r'\b(?:the\s+)?day\s+after\s+tomorrow\b');
final _tomorrow = RegExp(r'\b(?:tomorrow|tmrw?|tmw)\b');
final _today = RegExp(r'\btoday\b');
final _partOfDay = RegExp(
  r'\b(morning|afternoon|evening|tonight|night|noon|midday|midnight)\b',
);
final _clock = RegExp(
  r"(?<![\d:.])(\d{1,2})(?:[:.](\d{2})(?::(\d{2})(?:\.\d+)?)?)?\s*(?:([ap])(?:\.?m\b\.?|\b)|(o'?\s?clock\b))?"
  '(?:\\s*(${_zones.keys.join('|')})\\b)?(?![\\d:a-z])',
);
final _from = RegExp(r'\b(?:from|after)\b');
final _sinceNow = RegExp(
  r'\b(?:from\s+(?:now|today)|later|after\s+(?:now|today))\b',
);

/// These change the meaning, so ignoring them would give a wrong time.
final _unsupported = RegExp(
  r'\b(?:every|each|daily|weekly|hourly|monthly|yearly|until|till|ago|yesterday|last|before|except|not)\b',
);

/// Splits several times at their commas, but not "Jan 5, 2027" or "Fri, Jan 8".
List<String> splitTimes(String input) => input
    .split(
      RegExp(
        '(?<!\\b$_dayNames)\\s*,(?!\\s*\\d{4}(?![\\d/-]))|,(?=\\s*$_dayNames)',
        caseSensitive: false,
      ),
    )
    .where((t) => t.trim().isNotEmpty)
    .toList();

/// Adds months, and stays in the month that gives: a month after Jan 31 is Feb 28.
DateTime _addMonths(DateTime t, int months) {
  final last = DateTime(t.year, t.month + months + 1, 0).day;
  return DateTime(
    t.year,
    t.month + months,
    t.day > last ? last : t.day, //
    t.hour,
    t.minute,
    t.second,
  );
}

/// Reads a time the way people write it, like Utility-Discord-Bot does: a delay
/// such as "20 min" or "in 2 months", or a time such as "6pm", "tomorrow 9:00",
/// "Friday at 2pm", "December 5th at 5pm" or "2027-01-31 18:30". Other words
/// around it are ignored. What has no date or year is the next one to come.
DateTime? parseTime(String input, DateTime now) {
  final delay = parseDelay(input);
  if (delay != null) return now.add(delay);

  var text = _withDigits(input);
  if (_unsupported.hasMatch(text)) return null;
  // Gives the first match, and takes it out of what is left to read.
  RegExpMatch? take(RegExp what) {
    final m = what.firstMatch(text);
    if (m != null) text = text.replaceRange(m.start, m.end, ' ; ');
    return m;
  }

  final dayAfter = take(_dayAfter) != null;
  final sinceNow = take(_sinceNow) != null;

  // "2 months", perhaps followed by "3 days".
  var months = 0;
  final start = text;
  for (var m = take(_months); m != null; m = take(_months)) {
    months += int.parse(m[1]!) * (m[2]!.startsWith('y') ? 12 : 1);
  }
  final parts = <RegExpMatch>[];
  for (var m = take(_part); m != null; m = take(_part)) {
    parts.add(m);
  }
  final span = _sum(parts);
  if (months > 1200 || span.inDays > 36500) return null;
  final hasSpan = text != start;
  if (sinceNow && !hasSpan) return null;
  DateTime add(DateTime t) {
    t = _addMonths(t, months);
    final days = span.inDays;
    // Whole days keep the time of day when the clocks change.
    return DateTime(
      t.year,
      t.month,
      t.day + days,
      t.hour,
      t.minute,
      t.second, //
    ).add(span - Duration(days: days));
  }

  // "2 weeks from Friday"
  if (hasSpan && _from.hasMatch(text)) {
    final rest = text.substring(_from.firstMatch(text)!.end);
    final from = dayAfter
        ? DateTime(now.year, now.month, now.day + 2, now.hour, now.minute)
        : parseTime(rest, now);
    return from == null ? null : add(from);
  }

  // The day, and what to add to it if the time has passed already.
  DateTime? day;
  var keepsClock = false;
  DateTime Function(DateTime)? later;
  bool setDate(int? year, int month, int date) {
    if (year != null && year < 100) year += 2000;
    DateTime make(int y) => DateTime(y, month, date);
    day = make(year ?? now.year);
    // For February 29, the next year that has one.
    for (var i = 1; year == null && day!.month != month && i < 8; i++) {
      day = make(now.year + i);
    }
    if (year == null) {
      later = (t) =>
          DateTime(t.year + 1, t.month, t.day, t.hour, t.minute, t.second);
    }
    return day!.month == month && day!.day == date;
  }

  int? number(String? digits) => digits == null ? null : int.parse(digits);
  int monthOf(String name) =>
      'janfebmaraprmayjunjulaugsepoctnovdec'.indexOf(name.substring(0, 3)) ~/
          3 +
      1;

  if (take(_yearFirst) case final m?) {
    if (!setDate(number(m[1]), number(m[2])!, number(m[3])!)) return null;
  } else if (take(_slashed) case final m?) {
    final a = number(m[1])!, b = number(m[2] ?? m[4])!;
    final year = number(m[3] ?? m[5]);
    // Month first, unless only the other way is possible.
    if (!(a > 12 ? setDate(year, b, a) : setDate(year, a, b))) return null;
  } else if (take(_monthDay) case final m?) {
    if (!setDate(number(m[3]), monthOf(m[1]!), number(m[2])!)) return null;
  } else if (take(_dayMonth) case final m?) {
    if (!setDate(number(m[3]), monthOf(m[2]!), number(m[1])!)) return null;
  } else if (take(_monthOnly) case final m?) {
    setDate(number(m[2]), monthOf(m[1]!), 1);
  } else if (take(_dayOnly) case final m?) {
    final date = number(m[1])!;
    if (date < 1 || date > 31) return null;
    DateTime from(int month) {
      var d = DateTime(now.year, month, date);
      while (d.day != date) {
        d = DateTime(now.year, ++month, date);
      }
      return d;
    }

    day = from(now.month);
    later = (t) {
      final d = from(t.month + 1);
      return DateTime(d.year, d.month, d.day, t.hour, t.minute, t.second);
    };
  }

  final next = take(_next)?[1];
  final weekday = take(_weekday);
  if (day == null && weekday != null) {
    const names = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];
    final ahead = names.indexOf(weekday[2]!.substring(0, 3)) - now.weekday % 7;
    if (next != null && next != 'week') return null;
    final days = next == 'week' || weekday[1] == 'next' ? ahead + 7 : ahead % 7;
    day = DateTime(now.year, now.month, now.day + days);
    later = (t) =>
        DateTime(t.year, t.month, t.day + 7, t.hour, t.minute, t.second);
  } else if (next != null) {
    if (day != null) return null;
    keepsClock = true;
    day = switch (next) {
      'week' => DateTime(now.year, now.month, now.day + 7),
      'month' => _addMonths(now, 1),
      _ => _addMonths(now, 12),
    };
  }
  final tomorrow = take(_tomorrow) != null;
  final today = take(_today) != null;
  if (tomorrow || today || dayAfter) {
    if (day != null) return null;
    keepsClock = !today;
    day = DateTime(
      now.year,
      now.month,
      now.day +
          (dayAfter
              ? 2
              : tomorrow
              ? 1
              : 0), //
    );
  }
  if (hasSpan) {
    // "in 2 days at 5pm"
    if (day != null) return null;
    keepsClock = true;
    day = add(now);
  }

  final part = take(_partOfDay)?[1];
  if (part == 'tonight') day ??= DateTime(now.year, now.month, now.day);
  int? hour;
  var minute = 0, second = 0, moreDays = 0;
  int? zone;
  // Leaves "10" alone, which could be anything.
  for (final m in _clock.allMatches(text)) {
    final after = text.substring(0, m.start).trimRight();
    final at = after.endsWith('at') || after.endsWith('@');
    if (m[2] == null && m[4] == null && m[5] == null && !at) continue;
    text = text.replaceRange(m.start, m.end, ' ; ');
    hour = number(m[1])!;
    minute = number(m[2]) ?? 0;
    second = number(m[3]) ?? 0;
    zone = _zones[m[6]];
    if (m[4] != null) {
      if (hour < 1 || hour > 12) return null;
      hour = hour % 12 + (m[4] == 'p' ? 12 : 0);
    } else if (hour <= 12) {
      // "tonight at 8", "3:00 in the afternoon"
      if (part == 'tonight' || part == 'night') {
        hour = hour % 12 < 6 ? hour % 12 : hour + 12;
      } else if ((part == 'afternoon' || part == 'evening') && hour < 12) {
        hour += 12;
      }
    }
    if (hour > 23 || minute > 59 || second > 59) return null;
    if ((part == 'tonight' || part == 'night') && hour < 6) moreDays = 1;
    break;
  }
  if (hour == null && part != null) {
    hour = switch (part) {
      'morning' => 6,
      'noon' || 'midday' => 12,
      'afternoon' => 15,
      'evening' => 20,
      'midnight' => 0,
      _ => 22,
    };
    // The one that ends the day.
    if (part == 'midnight') moreDays = 1;
  }

  // Ignores words, but not a second time or a number that makes no sense.
  if (RegExp(r'\d').hasMatch(text) ||
      [
        _monthOnly,
        _weekday,
        _tomorrow,
        _today,
        _partOfDay,
      ].any((r) => r.hasMatch(text))) {
    return null;
  }
  if (hour == null) {
    // "today" alone isn't a time yet.
    if (day == null || today) return null;
    if (hasSpan) return day;
    hour = keepsClock ? now.hour : 12;
    minute = keepsClock ? now.minute : 0;
    second = keepsClock ? now.second : 0;
  } else if (day == null) {
    later = (t) =>
        DateTime(t.year, t.month, t.day + 1, t.hour, t.minute, t.second);
  }
  final on = day ?? now;
  DateTime result(DateTime d) => zone == null
      ? d
      : DateTime.utc(
          d.year,
          d.month,
          d.day,
          d.hour - zone,
          d.minute,
          d.second, //
        ).toLocal();
  final time = DateTime(
    on.year,
    on.month,
    on.day + moreDays,
    hour,
    minute,
    second, //
  );
  return later == null || result(time).isAfter(now)
      ? result(time)
      : result(later!(time));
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
  final text = typedInterval(seconds);
  return 'Every ${text.startsWith('1 ') ? text.substring(2) : text}';
}

/// Writes an interval the way [parseInterval] reads it.
String typedInterval(int seconds) {
  final (n, unit) = splitInterval(seconds);
  return n == 1 ? '1 ${unit.substring(0, unit.length - 1)}' : '$n $unit';
}

/// "4d 14h 35m 52s", without the parts that are zero.
String describeDuration(Duration d) {
  var left = d.inSeconds;
  final parts = <String>[];
  for (final (size, name) in const [
    (365 * 86400, 'y'),
    (86400, 'd'),
    (3600, 'h'),
    (60, 'm'),
    (1, 's'),
  ]) {
    if (left >= size) parts.add('${left ~/ size}$name');
    left %= size;
  }
  return parts.isEmpty ? '0s' : parts.join(' ');
}
