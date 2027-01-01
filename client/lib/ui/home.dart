import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_model.dart';
import '../native.dart' as native;
import '../times.dart';
import 'confirm.dart';
import 'edit.dart';
import 'past.dart';
import 'password.dart';
import 'settings.dart';
import 'theme.dart';
import 'upcoming.dart';
import 'update.dart';

class Home extends StatefulWidget {
  final AppModel app;
  const Home({super.key, required this.app});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with SingleTickerProviderStateMixin {
  AppModel get app => widget.app;
  late final _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  /// For the countdowns, so that not everything is built again each second.
  final _now = ValueNotifier(DateTime.now());
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      // "Today" and "Tomorrow" have to change.
      if (now.day != _now.value.day) setState(() {});
      _now.value = now;
    });
    app.showInApp = (message) => _say('⏰ $message', seconds: 30);
  }

  @override
  void dispose() {
    _clock.cancel();
    _tabs.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _now.dispose();
    app.showInApp = null;
    super.dispose();
  }

  void _say(String text, {int seconds = 5}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          persist: false,
          duration: Duration(seconds: seconds),
        ),
      );
  }

  Future<void> _try(Future<void> Function() action, {String? done}) async {
    try {
      await action();
      if (done != null) _say(done);
    } on ApiException catch (e) {
      _say(e.message);
    }
  }

  Future<void> _edit([Reminder? reminder]) async {
    final done = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditDialog(app: app, reminder: reminder),
    );
    if (done != null) _say(done);
  }

  Future<void> _delete(Reminder r) async {
    final left = fromEpoch(r.nextTime ?? r.time).difference(DateTime.now());
    final sure = await confirmDelete(
      context,
      'Delete this reminder?',
      details: left.inSeconds < 1
          ? r.message
          : '${r.message}\n\nin ${describeDuration(left)}',
    );
    if (sure) await _try(() => app.delete(r), done: 'Reminder deleted');
  }

  bool _matches(String message) =>
      message.toLowerCase().contains(_search.text.trim().toLowerCase());

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): _edit,
      const SingleActivator(LogicalKeyboardKey.keyN, meta: true): _edit,
      const SingleActivator(LogicalKeyboardKey.keyF, control: true):
          _searchFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
          _searchFocus.requestFocus,
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reminders'),
          actions: [
            if (!app.online)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'Connecting…',
                  style: TextStyle(color: Grays.faint),
                ),
              ),
            if (app.updater case final updater?)
              UpdateButton(
                app,
                updater,
                narrow: MediaQuery.sizeOf(context).width < 600,
              ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Account',
              icon: const Icon(Icons.account_circle_outlined),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(enabled: false, child: Text(app.username)),
                PopupMenuItem(
                  value: () => showDialog<void>(
                    context: context,
                    builder: (_) => PasswordDialog(app: app),
                  ),
                  child: const Text('Change password'),
                ),
                PopupMenuItem(
                  value: () => showDialog<void>(
                    context: context,
                    builder: (_) => SettingsDialog(app: app),
                  ),
                  child: const Text('Settings'),
                ),
                PopupMenuItem(
                  value: () => _try(app.logout),
                  child: const Text('Log out'),
                ),
              ],
            ),
            const SizedBox(width: 8),
          ],
          bottom: TabBar(
            controller: _tabs,
            tabs: [
              const Tab(text: 'Upcoming'),
              Tab(
                child: Badge(
                  isLabelVisible: app.history.any((f) => f.unread),
                  child: const Text('Past'),
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: _edit,
          tooltip: 'New reminder',
          child: const Icon(Icons.add_rounded),
        ),
        body: Column(
          children: [
            if (app.pushProblem != null)
              MaterialBanner(
                backgroundColor: Grays.hover,
                content: Text(app.pushProblem!),
                leading: const Icon(Icons.notifications_off_outlined),
                actions: [
                  if (app.canAskForPush)
                    TextButton(
                      onPressed: kIsWeb
                          ? () => _try(() => app.enablePush(ask: true))
                          : native.openNotificationSettings,
                      child: const Text(kIsWeb ? 'Turn on' : 'Settings'),
                    )
                  else
                    const SizedBox(),
                ],
              ),
            _tools(),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [_upcoming(), _past()],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// The search for both lists, and the order of the upcoming reminders.
  Widget _tools() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
    child: Row(
      spacing: 12,
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: TextField(
                controller: _search,
                focusNode: _searchFocus,
                autofillHints: null,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _tabs,
          builder: (_, _) => _tabs.index != 0
              ? const SizedBox()
              : SizedBox(
                  width: 160,
                  child: DropdownButtonFormField<Sort>(
                    mouseCursor: clickable,
                    dropdownMenuItemMouseCursor: clickable,
                    isDense: true,
                    isExpanded: true,
                    initialValue: app.sort,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Sort by',
                    ),
                    items: [
                      for (final s in Sort.values)
                        DropdownMenuItem(
                          value: s,
                          child: Text(
                            s.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (s) => app.setSort(s!),
                  ),
                ),
        ),
      ],
    ),
  );

  /// What to show in place of a list that is empty or not there yet.
  Widget? _instead(int total, int found, String empty) {
    if (!app.fetched && !app.unreachable) return const LoadingCards();
    final text = !app.fetched
        ? "Can't reach the server. Trying again…"
        : total == 0
        ? empty
        : found == 0
        ? 'Nothing found'
        : null;
    return text == null
        ? null
        : Center(
            child: Text(text, style: const TextStyle(color: Grays.faint)),
          );
  }

  Widget _upcoming() {
    final found = [
      for (final r in app.reminders)
        if (_matches(r.message)) r,
    ];
    return _instead(app.reminders.length, found.length, 'No reminders') ??
        CardGrid(
          count: found.length,
          card: (i) => ReminderCard(
            found[i],
            key: ValueKey(found[i].id),
            clock: _now,
            onEdit: () => _edit(found[i]),
            onDelete: () => _delete(found[i]),
          ),
        );
  }

  Widget _past() {
    final found = [
      for (final f in app.history)
        if (_matches(f.message)) f,
    ];
    return _instead(app.history.length, found.length, 'Nothing yet') ??
        PastList(
          items: found,
          total: app.history.length,
          onDelete: (ids) => _try(
            () => app.deletePast(ids),
            done: ids.length == 1
                ? 'Past reminder deleted'
                : '${ids.length} past reminders deleted',
          ),
          onMark: (ids, unread) =>
              _try(() => app.markPast(ids, unread: unread)),
          onPurge: () =>
              _try(app.purgePast, done: 'All past reminders deleted'),
        );
  }
}
