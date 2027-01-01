import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../times.dart';
import 'format.dart';
import 'message.dart';
import 'theme.dart';

const _cardWidth = 320.0, _gap = 12.0;
const listPadding = EdgeInsets.fromLTRB(12, 4, 12, 96);

/// Small, so that the buttons take no space away from the text.
class SmallButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color? color;
  final VoidCallback onPressed;
  const SmallButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, size: 20, color: color),
    visualDensity: VisualDensity.compact,
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: onPressed,
  );
}

/// As many cards next to each other as fit.
class CardGrid extends StatelessWidget {
  final int count;
  final Widget Function(int index) card;
  const CardGrid({super.key, required this.count, required this.card});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final width = size.maxWidth - listPadding.horizontal;
      final columns = ((width + _gap) / (_cardWidth + _gap)).floor().clamp(
        1,
        6,
      );
      return ListView.builder(
        padding: listPadding,
        itemCount: (count / columns).ceil(),
        itemBuilder: (_, row) => Padding(
          padding: const EdgeInsets.only(bottom: _gap),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                for (var i = row * columns; i < (row + 1) * columns; i++)
                  Expanded(child: i < count ? card(i) : const SizedBox()),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
    decoration: BoxDecoration(
      color: Grays.panel,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Grays.hover),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

/// Says what is special about a reminder.
class _Mark extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  const _Mark(this.tooltip, this.icon);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Tooltip(
      message: tooltip,
      child: Icon(icon, size: 18, color: Grays.faint),
    ),
  );
}

class ReminderCard extends StatelessWidget {
  final Reminder reminder;

  /// Changes every second.
  final ValueListenable<DateTime> clock;
  final VoidCallback onEdit, onDelete;
  const ReminderCard(
    this.reminder, {
    super.key,
    required this.clock,
    required this.onEdit,
    required this.onDelete,
  });

  Widget _field(String label, String value, {DateTime? until}) => Padding(
    padding: const EdgeInsets.only(top: 4, right: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 76,
          child: Text(label, style: const TextStyle(color: Grays.faint)),
        ),
        Expanded(
          child: until == null
              ? Text(value)
              : Countdown(until, clock, before: '$value\n(', after: ')'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = reminder;
    final next = fromEpoch(r.nextTime ?? r.time);
    final colors = Theme.of(context).colorScheme;
    return _Card(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 6),
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            child: MessageText(r.message),
          ),
        ),
        _field(
          r.interval == null ? 'Time' : 'Next run',
          formatTime(context, next),
        ),
        if (r.interval != null) ...[
          _field('Repeats', describeInterval(r.interval!)),
          // The server adds a second to the next time.
          if (r.nextTime != null && r.nextTime! > r.time + 1)
            _field('First time', formatTime(context, fromEpoch(r.time))),
          if (r.endTime != null)
            _field(
              'Ends',
              formatTime(context, fromEpoch(r.endTime!)),
              until: fromEpoch(r.endTime!),
            )
          else if (r.maxOccurrences != null)
            _field('Ends', 'After ${r.maxOccurrences} times in total'),
        ],
        const Spacer(),
        // Shares its line with the buttons.
        Row(
          children: [
            Expanded(
              child: Countdown(
                next,
                clock,
                before: 'in ',
                style: TextStyle(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (r.sensitive)
              const _Mark('Sensitive', Icons.lock_outline_rounded),
            if (r.silent)
              const _Mark('Silent', Icons.notifications_off_outlined),
            SmallButton(
              tooltip: 'Edit',
              icon: Icons.edit_outlined,
              onPressed: onEdit,
            ),
            SmallButton(
              tooltip: 'Delete',
              icon: Icons.delete_outline_rounded,
              color: colors.error,
              onPressed: onDelete,
            ),
          ],
        ),
      ],
    );
  }
}

/// How long it takes until [time], such as "4d 14h 35m 52s".
class Countdown extends StatelessWidget {
  final DateTime time;
  final ValueListenable<DateTime> clock;
  final String before, after;
  final TextStyle? style;
  const Countdown(
    this.time,
    this.clock, {
    super.key,
    this.before = '',
    this.after = '',
    this.style,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: clock,
    builder: (_, now, _) {
      final left = time.difference(now);
      return Text(
        left.inSeconds < 1
            ? '${before.replaceFirst('in ', '')}now$after'
            : '$before${describeDuration(left)}$after',
        style: (style ?? const TextStyle()).copyWith(
          // So that the text doesn't jump.
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    },
  );
}

/// Shown in place of the lists until they are there.
class LoadingCards extends StatefulWidget {
  const LoadingCards({super.key});
  @override
  State<LoadingCards> createState() => _LoadingCardsState();
}

class _LoadingCardsState extends State<LoadingCards>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.4,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _line(double width, double height) => Container(
    width: width,
    height: height,
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: Grays.raised,
      borderRadius: BorderRadius.circular(4),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading reminders',
    child: FadeTransition(
      opacity: _pulse,
      child: CardGrid(
        count: 3,
        card: (_) =>
            _Card(children: [_line(200, 18), _line(150, 13), _line(110, 13)]),
      ),
    ),
  );
}
