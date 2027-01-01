import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_model.dart';
import '../times.dart';
import 'edit.dart';
import 'format.dart';
import 'password.dart';
import 'theme.dart';

class Home extends StatefulWidget {
  final AppModel app;
  const Home({super.key, required this.app});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  AppModel get app => widget.app;
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    // Keeps "in 5 min" right.
    _clock = Timer.periodic(
      const Duration(seconds: 10),
      (_) => setState(() {}),
    );
    app.showInApp = (message) => _say('⏰ $message', seconds: 30);
  }

  @override
  void dispose() {
    _clock.cancel();
    app.showInApp = null;
    super.dispose();
  }

  void _say(String text, {SnackBarAction? action, int seconds = 5}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: action,
          persist: false,
          duration: Duration(seconds: seconds),
        ),
      );
  }

  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (e) {
      _say(e.message);
    }
  }

  void _edit([Reminder? reminder]) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EditDialog(app: app, reminder: reminder),
  );

  Future<void> _delete(Reminder r) => _try(() async {
    await app.delete(r);
    _say(
      'Reminder deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => _try(() => app.put(r.fields)),
      ),
    );
  });

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): _edit,
      const SingleActivator(LogicalKeyboardKey.keyN, meta: true): _edit,
    },
    child: Focus(
      autofocus: true,
      child: DefaultTabController(
        length: 2,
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
                    value: () => _try(app.logout),
                    child: const Text('Log out'),
                  ),
                ],
              ),
              const SizedBox(width: 8),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Upcoming'),
                Tab(text: 'Past'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _edit,
            icon: const Icon(Icons.add_rounded),
            label: const Text('New reminder'),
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
                        onPressed: () => _try(() => app.enablePush(ask: true)),
                        child: const Text('Turn on'),
                      )
                    else
                      const SizedBox(),
                  ],
                ),
              Expanded(
                child: TabBarView(
                  children: [
                    _List(
                      empty: app.online ? 'No reminders' : '',
                      children: [for (final r in app.reminders) _upcoming(r)],
                    ),
                    _List(
                      empty: app.online ? 'Nothing yet' : '',
                      children: [
                        for (final f in app.history)
                          ListTile(
                            title: Text(f.message),
                            subtitle: Text(
                              formatTime(context, fromEpoch(f.time)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _upcoming(Reminder r) {
    final next = fromEpoch(r.nextTime ?? r.time);
    final wait = next.difference(DateTime.now());
    return ListTile(
      key: ValueKey(r.id),
      onTap: () => _edit(r),
      title: Text(r.message),
      subtitle: Text(
        [
          formatTime(context, next),
          wait.isNegative ? 'now' : describeWait(wait),
          if (r.interval != null) describeInterval(r.interval!).toLowerCase(),
          if (r.interval != null && r.endTime != null)
            'until ${formatTime(context, fromEpoch(r.endTime!))}'
          else if (r.interval != null && r.maxOccurrences != null)
            '${r.maxOccurrences} times in total',
        ].join('  ·  '),
      ),
      trailing: IconButton(
        tooltip: 'Delete',
        icon: const Icon(Icons.delete_outline_rounded),
        onPressed: () => _delete(r),
      ),
    );
  }
}

class _List extends StatelessWidget {
  final List<Widget> children;
  final String empty;
  const _List({required this.children, required this.empty});

  @override
  Widget build(BuildContext context) => children.isEmpty
      ? Center(
          child: Text(empty, style: const TextStyle(color: Grays.faint)),
        )
      : Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            // Leaves room to see the last one above the button.
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 96),
              children: children,
            ),
          ),
        );
}
