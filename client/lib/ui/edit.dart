import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_model.dart';
import '../times.dart';
import 'format.dart';
import 'theme.dart';

/// What a reminder without a message says.
const _noMessage = 'Timer is up!';

enum _End { never, date, count }

/// Smaller than usual, so that all of it fits on a phone.
const _text = TextStyle(fontSize: 14);

/// Dropdowns are at least 24 high inside. With lines of that height and less around
/// them, they are as high as the other fields, and so is a field next to one.
const _besideDropdown = TextStyle(fontSize: 14, height: 24 / 14);
const _besideDropdownPadding = EdgeInsets.symmetric(
  horizontal: 12,
  vertical: 12.5,
);

/// Creates a reminder, or changes [reminder].
class EditDialog extends StatefulWidget {
  final AppModel app;
  final Reminder? reminder;
  const EditDialog({super.key, required this.app, this.reminder});
  @override
  State<EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<EditDialog> {
  late final _old = widget.reminder;
  late final _message = TextEditingController(text: _old?.message);
  late final _time = TextEditingController(
    text: _old == null ? '' : typedTime(fromEpoch(_old.time)),
  );
  late bool _repeat = _old?.interval != null;
  late final _every = TextEditingController(
    text: typedInterval(_old?.interval ?? 86400),
  );
  late _End _end = _old?.endTime != null
      ? _End.date
      : _old?.maxOccurrences != null
      ? _End.count
      : _End.never;
  late final _endTime = TextEditingController(
    text: _old?.endTime == null ? '' : typedTime(fromEpoch(_old!.endTime!)),
  );
  late final _count = TextEditingController(
    text: '${_old?.maxOccurrences ?? 10}',
  );
  late bool _sensitive = _old?.sensitive ?? false;
  late bool _silent = _old?.silent ?? false;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_message, _time, _every, _endTime, _count]) {
      c.dispose();
    }
    super.dispose();
  }

  /// There can be several, separated by commas. Each gives its own reminder.
  List<DateTime?> _times() {
    final now = DateTime.now();
    return [for (final t in splitTimes(_time.text)) parseTime(t, now)];
  }

  Future<void> _save() async {
    if (_busy) return;
    String? error;
    final now = DateTime.now();
    final times = _times();
    final end = parseTime(_endTime.text, now);
    final count = int.tryParse(_count.text.trim()) ?? 0;
    final interval = _repeat ? parseInterval(_every.text)?.inSeconds : null;
    final message = _message.text.trim().isEmpty
        ? _noMessage
        : _message.text.trim();
    if (utf8.encode(message).length > 2000) {
      // Encrypted, it has to fit into a push notification.
      error = 'The message is too long.';
    } else if (times.isEmpty || times.contains(null)) {
      error = 'Enter a time, such as "20 min", "6:30 pm" or "Friday at 2pm".';
    } else if (!_repeat && times.any((t) => t!.isBefore(now))) {
      error = 'That time has already passed.';
    } else if (_repeat && interval == null) {
      error = 'Enter how often to repeat, such as "2 days" or "1h 30m".';
    } else if (_repeat && interval! < 5) {
      error = 'Repeat at most every 5 seconds.';
    } else if (_repeat && _end == _End.date && end == null) {
      error = 'Enter when to stop, such as "2 weeks" or "2027-01-31 18:00".';
    } else if (_repeat && _end == _End.count && count < 1) {
      error = 'Enter how many times to repeat.';
    }
    if (error != null) return setState(() => _error = error);

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      for (final (i, time) in times.indexed) {
        await widget.app.put({
          'message': message,
          'time': toEpoch(time!),
          'interval': interval,
          'end_time': _repeat && _end == _End.date ? toEpoch(end!) : null,
          'max_occurrences': _repeat && _end == _End.count ? count : null,
          'sensitive': _sensitive,
          'silent': _silent,
        }, id: i == 0 ? _old?.id : null);
      }
      if (mounted) {
        Navigator.pop(
          context,
          _old != null
              ? 'Reminder updated'
              : times.length == 1
              ? 'Reminder created'
              : '${times.length} reminders created',
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _pick(TextEditingController field) async {
    final now = DateTime.now();
    final start = parseTime(field.text, now) ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: start.isBefore(now) ? start : now,
      lastDate: DateTime(now.year + 50),
    );
    if (day == null || !mounted) return;
    final clock = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
    );
    if (clock == null) return;
    setState(
      () => field.text = typedTime(
        DateTime(day.year, day.month, day.day, clock.hour, clock.minute),
      ),
    );
  }

  Widget _timeField(
    TextEditingController field,
    String label,
    List<DateTime?> times,
  ) => TextField(
    style: _text,
    controller: field,
    onChanged: (_) => setState(() {}),
    onSubmitted: (_) => _save(),
    // Otherwise browsers get the hint too. They hide it, but extensions that
    // change colors make it visible, on top of the one drawn here.
    autofillHints: null,
    decoration: InputDecoration(
      labelText: label,
      hintText: '20 min, 6:30 pm, Friday at 2pm',
      // Shows how the text was understood.
      helperText: times.isEmpty
          ? ' '
          : times.contains(null)
          ? 'Keep typing…'
          : times.map((t) => formatTime(context, t!)).join('\n'),
      helperMaxLines: 10,
      suffixIcon: IconButton(
        tooltip: 'Pick a date and time',
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.calendar_month_outlined, size: 20),
        onPressed: () => _pick(field),
      ),
    ),
  );

  Widget _number(TextEditingController field, String label) => TextField(
    style: _text,
    controller: field,
    keyboardType: TextInputType.number,
    onSubmitted: (_) => _save(),
    decoration: InputDecoration(labelText: label),
  );

  Widget _option(
    String title,
    String details,
    bool value,
    ValueChanged<bool> set,
  ) {
    void toggle() => setState(() => set(!value));
    return MergeSemantics(
      child: InkWell(
        mouseCursor: clickable,
        borderRadius: BorderRadius.circular(6),
        canRequestFocus: false,
        onTap: toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              // Its top edge is level with the top of the title's capital letter,
              // which is a third of the font size below the top of the line.
              Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.textScalerOf(context).scale(14) * 0.33,
                ),
                child: SizedBox.square(
                  dimension: Checkbox.width,
                  child: Checkbox(value: value, onChanged: (_) => toggle()),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _text.copyWith(height: 1.4)),
                    Text(
                      details,
                      style: const TextStyle(fontSize: 12, color: Grays.faint),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      visualDensity: VisualDensity.compact,
      inputDecorationTheme: const InputDecorationThemeData(
        border: OutlineInputBorder(),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        suffixIconConstraints: BoxConstraints(minWidth: 40, minHeight: 40),
      ),
    ),
    child: _dialog(context),
  );

  Widget _dialog(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.all(16),
    titlePadding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
    titleTextStyle: Theme.of(context).textTheme.titleMedium,
    contentPadding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
    actionsPadding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
    title: Text(_old == null ? 'New reminder' : 'Edit reminder'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const SizedBox(height: 0),
          TextField(
            style: _text,
            controller: _message,
            autofocus: _old == null,
            maxLength: 1024,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Remind me to',
              hintText: _noMessage,
              counterText: '',
            ),
          ),
          _timeField(_time, _repeat ? 'First time' : 'When', _times()),
          if (_old == null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in const [
                  '10 min', '1 hour', 'tomorrow 9am', //
                ])
                  ActionChip(
                    mouseCursor: clickable,
                    label: Text(t),
                    onPressed: () => setState(() => _time.text = t),
                  ),
              ],
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            title: const Text('Repeat', style: _text),
            value: _repeat,
            onChanged: (on) => setState(() => _repeat = on),
          ),
          if (_repeat) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Expanded(
                  child: TextField(
                    style: _besideDropdown,
                    controller: _every,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                    autofillHints: null,
                    decoration: InputDecoration(
                      labelText: 'Every',
                      contentPadding: _besideDropdownPadding,
                      hintText: '2 days, 1h 30m, week',
                      helperMaxLines: 2,
                      helperText: _every.text.trim().isEmpty
                          ? ' '
                          : switch (parseInterval(_every.text)) {
                              null => 'Keep typing…',
                              final every => describeInterval(every.inSeconds),
                            },
                    ),
                  ),
                ),
                Expanded(
                  child: DropdownButtonFormField<_End>(
                    style: Theme.of(context).textTheme.bodyMedium!
                        .merge(_besideDropdown),
                    mouseCursor: clickable,
                    dropdownMenuItemMouseCursor: clickable,
                    isExpanded: true,
                    initialValue: _end,
                    decoration: const InputDecoration(
                      labelText: 'Stop',
                      contentPadding: _besideDropdownPadding,
                    ),
                    items: const [
                      DropdownMenuItem(value: _End.never, child: Text('Never')),
                      DropdownMenuItem(
                        value: _End.date,
                        child: Text('At a time'),
                      ),
                      DropdownMenuItem(
                        value: _End.count,
                        child: Text('After a count'),
                      ),
                    ],
                    onChanged: (e) => setState(() => _end = e!),
                  ),
                ),
              ],
            ),
            if (_end == _End.count) _number(_count, 'Times'),
            if (_end == _End.date)
              _timeField(_endTime, 'Stop at', [
                if (_endTime.text.trim().isNotEmpty)
                  parseTime(_endTime.text, DateTime.now()),
              ]),
          ],
          Column(
            children: [
              _option(
                'Sensitive',
                'Hides the text on the lock screen',
                _sensitive,
                (on) => _sensitive = on,
              ),
              _option(
                'Silent',
                'Shows a notification without a sound or pop-up',
                _silent,
                (on) => _silent = on,
              ),
            ],
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        style: TextButton.styleFrom(foregroundColor: Grays.faint),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
    ],
  );
}
