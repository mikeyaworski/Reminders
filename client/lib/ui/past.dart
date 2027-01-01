import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'confirm.dart';
import 'format.dart';
import 'message.dart';
import 'theme.dart';
import 'upcoming.dart';

/// The reminders that went off, to delete one, several or all of.
class PastList extends StatefulWidget {
  /// What the search found, and how many there are without it.
  final List<Fired> items;
  final int total;
  final Future<void> Function(Set<int> ids) onDelete;
  final Future<void> Function(Set<int> ids, bool unread) onMark;
  final Future<void> Function() onPurge;
  const PastList({
    super.key,
    required this.items,
    required this.total,
    required this.onDelete,
    required this.onMark,
    required this.onPurge,
  });
  @override
  State<PastList> createState() => _PastListState();
}

class _PastListState extends State<PastList>
    with AutomaticKeepAliveClientMixin {
  final _chosen = <int>{};

  @override
  bool get wantKeepAlive => true;

  /// Only what is in the list: nothing should be deleted that can't be seen.
  Set<int> get _selected => {
    for (final f in widget.items)
      if (_chosen.contains(f.id)) f.id,
  };

  Future<void> _delete(Set<int> ids, {String? details}) async {
    final sure = await confirmDelete(
      context,
      ids.length == 1
          ? 'Delete this past reminder?'
          : 'Delete ${ids.length} past reminders?',
      details: details,
    );
    if (!sure) return;
    await widget.onDelete(ids);
    if (mounted) setState(() => _chosen.removeAll(ids));
  }

  Future<void> _purge() async {
    final sure = await confirmDelete(
      context,
      'Delete all past reminders?',
      details:
          'This also deletes them on your other devices. Upcoming '
          'reminders stay.',
      action: 'Delete all',
    );
    if (!sure) return;
    await widget.onPurge();
    if (mounted) setState(_chosen.clear);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = widget.items, selected = _selected;
    final red = TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.error,
    );
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Checkbox(
                    semanticLabel: 'Select all',
                    tristate: true,
                    value: selected.isEmpty
                        ? false
                        : selected.length == items.length
                        ? true
                        : null,
                    onChanged: (_) => setState(() {
                      final all = selected.length == items.length;
                      _chosen.clear();
                      if (!all) _chosen.addAll(items.map((f) => f.id));
                    }),
                  ),
                  Expanded(
                    child: Text(
                      selected.isEmpty
                          ? 'Select all'
                          : '${selected.length} selected',
                      style: const TextStyle(color: Grays.faint),
                    ),
                  ),
                  if (selected.isNotEmpty)
                    _markButton(
                      selected,
                      // Like in mail apps: only all read ones become unread.
                      items.every((f) => !selected.contains(f.id) || !f.unread),
                    ),
                  if (selected.isNotEmpty)
                    TextButton.icon(
                      style: red,
                      onPressed: () => _delete(selected),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Delete selected'),
                    )
                  else if (items.length == widget.total)
                    TextButton.icon(
                      style: red,
                      onPressed: _purge,
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: const Text('Delete all'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: listPadding,
                itemCount: items.length,
                itemBuilder: (_, i) => _row(items[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _markButton(Set<int> ids, bool unread) => SmallButton(
    tooltip: unread ? 'Mark as unread' : 'Mark as read',
    icon: unread
        ? Icons.mark_chat_unread_outlined
        : Icons.mark_chat_read_outlined,
    onPressed: () => widget.onMark(ids, unread),
  );

  Widget _row(Fired f) => Container(
    key: ValueKey(f.id),
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.only(top: 2, bottom: 2, right: 8),
    decoration: BoxDecoration(
      color: _chosen.contains(f.id) ? Grays.raised : Grays.panel,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          semanticLabel: 'Select',
          value: _chosen.contains(f.id),
          onChanged: (on) =>
              setState(() => on! ? _chosen.add(f.id) : _chosen.remove(f.id)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontWeight: f.unread ? FontWeight.w700 : null,
                  ),
                  child: MessageText(f.message),
                ),
              ),
              Row(
                children: [
                  if (f.unread)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Badge(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        smallSize: 8,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      formatTime(context, fromEpoch(f.time)),
                      style: const TextStyle(color: Grays.faint),
                    ),
                  ),
                  _markButton({f.id}, !f.unread),
                  SmallButton(
                    tooltip: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    onPressed: () => _delete({f.id}, details: f.message),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
