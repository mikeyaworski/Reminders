import 'package:material_ui/material_ui.dart';

/// "Today 18:30", "Tomorrow 9:00" or "Sun, Jan 31 18:30", in the local format.
String formatTime(BuildContext context, DateTime t) {
  final now = DateTime.now(), l = MaterialLocalizations.of(context);
  final days = DateTime.utc(
    t.year,
    t.month,
    t.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final day = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ =>
      t.year == now.year
          ? l.formatMediumDate(t)
          : '${l.formatMediumDate(t)}, ${t.year}',
  };
  final clock = l.formatTimeOfDay(
    TimeOfDay.fromDateTime(t),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '$day $clock';
}
