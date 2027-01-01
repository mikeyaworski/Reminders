import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'api.dart';
import 'links.dart';
import 'native.dart' as native;
import 'ui/theme.dart';
import 'updater.dart';

/// The order of upcoming reminders.
enum Sort {
  nextRun('Next run'),
  created('Date created');

  final String label;
  const Sort(this.label);
}

/// Everything the screens show, kept up to date by the server's events.
class AppModel extends ChangeNotifier with WidgetsBindingObserver {
  List<Reminder> reminders = [];
  List<Fired> history = [];
  bool signedIn = false, loaded = false, online = false;

  /// Whether the lists were received since logging in, and if not, whether
  /// trying failed.
  bool fetched = false, unreachable = false;

  /// The address and user that were last used.
  String server = '', username = '';

  /// Why this device gets no push notifications, if it should.
  String? pushProblem;
  bool canAskForPush = false;

  /// Null on the web, which is always the newest version, and while developing.
  final Updater? updater = native.createUpdater();
  bool checkUpdates = true;

  /// Keeps what reminders say off the lock screen.
  bool hideText = false;
  Sort sort = Sort.nextRun;

  final accent = ValueNotifier(Accent.blue);

  /// Called for reminders that the system can't show a notification for.
  void Function(String message)? showInApp;

  Api? _api;
  String? _token;

  /// The newest notification this device knows of.
  int? _lastId;
  bool _pushTried = false, _pushBusy = false, _pushOn = false;
  bool _paused = false;

  /// Goes up to end the current connection.
  int _run = 0;
  final _unseen = <Fired>[];
  Timer? _showUnseen;

  /// The newest notification the server told of, and the one up to which
  /// [history] is complete.
  int? _newest, _listed;

  /// The last one that was missed while there was no connection.
  int _missed = 0;

  /// Went off while the app was open, which marked them as read right away. Their
  /// notifications stay on this device until the user comes back to the app.
  final _inFront = <int>{};

  /// What the notifications for several reminders stand for, by their own ID.
  final _groups = <int, Set<int>>{};

  /// Buttons of notifications that were clicked, but not dealt with yet.
  final _clicked = <({int id, bool openLink})>[];

  static final _android =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    native.listen(opened: _onOpened, button: onButton);
    Map<String, dynamic> store = {};
    try {
      store = jsonDecode(await native.loadStore() ?? '{}');
    } catch (e) {
      debugPrint('The saved login could not be read: $e');
    }
    server = native.webServer ?? store['server'] ?? '';
    username = store['username'] ?? '';
    _token = store['token'];
    _lastId = store['lastId'];
    accent.value = Accent.values.asNameMap()[store['accent']] ?? accent.value;
    native.showIcon(accent.value.name);
    checkUpdates = store['checkUpdates'] ?? true;
    sort = Sort.values.asNameMap()[store['sort']] ?? sort;
    hideText = store['hideText'] ?? false;
    native.setHideText(hideText).catchError((Object e) {
      debugPrint('The lock screen setting was not applied: $e');
    });
    updater?.setAutomatic(checkUpdates);
    // Browsers can't see their cookie, so they remember that there is one.
    if (_token != null || store['signedIn'] == true) {
      try {
        // Without it, logging in again is the only way to read anything.
        if (await native.hasKey()) _connect();
      } catch (e) {
        debugPrint('The key could not be read: $e');
      }
    }
    loaded = true;
    notifyListeners();
  }

  void _save() => unawaited(
    native.saveStore(
      jsonEncode({
        'server': server,
        'username': username,
        'token': _token,
        'signedIn': signedIn,
        'lastId': _lastId,
        'checkUpdates': checkUpdates,
        'hideText': hideText,
        'sort': sort.name,
        'accent': accent.value.name,
      }),
    ),
  );

  void setAccent(Accent color) {
    accent.value = color;
    native.showIcon(color.name);
    _save();
  }

  void setSort(Sort by) {
    sort = by;
    _sortReminders();
    _save();
    notifyListeners();
  }

  void _sortReminders() {
    int byNext(Reminder a, Reminder b) =>
        (a.nextTime ?? a.time).compareTo(b.nextTime ?? b.time);
    reminders = [...reminders]
      ..sort((a, b) {
        if (sort == Sort.nextRun) return byNext(a, b);
        final newer = (b.created ?? 0).compareTo(a.created ?? 0);
        return newer != 0 ? newer : byNext(a, b);
      });
  }

  /// Only says that it is on once the system knows.
  Future<void> setHideText(bool on) async {
    await native.setHideText(on);
    hideText = on;
    _save();
    notifyListeners();
  }

  /// Returns what went wrong, if anything.
  Future<String?> testNotification() async {
    try {
      await native.notify(0, 'Reminder', 'Notifications work.');
      return null;
    } catch (e) {
      return native.describeError(e);
    }
  }

  void setCheckUpdates(bool on) {
    checkUpdates = on;
    updater?.setAutomatic(on);
    _save();
    notifyListeners();
  }

  /// Installs the newer version, or restarts into it once that is done.
  /// Returns what went wrong, if anything.
  Future<String?> continueUpdate() async {
    if (updater!.stage != UpdateStage.installed) return updater!.update();
    return await native.restart() ? null : 'Quit Reminders and open it again.';
  }

  /// Runs something from the platform's encryption.
  Future<T> _crypto<T>(Future<T> Function() work, {String? problem}) async {
    try {
      return await work();
    } catch (e) {
      throw ApiException(problem ?? "This device couldn't encrypt: $e");
    }
  }

  Future<dynamic> _callOnce(String server, String path, Object body) async {
    final api = Api(server, null);
    try {
      return await api.call('POST', path, body);
    } finally {
      api.close();
    }
  }

  Future<void> login(String address, String name, String password) async {
    final to = native.webServer ?? parseServer(address);
    name = name.trim().toLowerCase();
    final keys = await _crypto(() => native.derive(name, password));
    final result = await _callOnce(to, '/login', {
      'username': name,
      'login_key': keys.login,
      if (kIsWeb) 'cookie': true,
    });
    await _crypto(
      () => native.unlock(keys.wrap, result['wrapped_key']),
      problem: "This password doesn't open the account's reminders.",
    );
    _token = result['token'];
    server = to;
    username = name;
    _lastId = null;
    _connect();
    _save();
  }

  Future<void> signUp(
    String address,
    String invite,
    String name,
    String password,
  ) async {
    final to = native.webServer ?? parseServer(address);
    name = name.trim().toLowerCase();
    final keys = await _crypto(() => native.derive(name, password));
    await _callOnce(to, '/signup', {
      'invite': invite,
      'username': name,
      'login_key': keys.login,
      'wrapped_key': await _crypto(() => native.newWrappedKey(keys.wrap)),
    });
    await login(address, name, password);
  }

  /// Other devices have to log in again. Reminders stay as they are.
  Future<void> changePassword(String current, String password) async {
    final account = await _api!.call('GET', '/me');
    final old = await _crypto(
      () => native.derive(account['username'], current),
    );
    final keys = await _crypto(
      () => native.derive(account['username'], password),
    );
    await _api!.call('POST', '/password', {
      'login_key': old.login,
      'new_login_key': keys.login,
      'wrapped_key': await _crypto(
        () => native.rewrap(old.wrap, keys.wrap, account['wrapped_key']),
        problem: 'The current password is wrong.',
      ),
    });
  }

  Future<void> logout() async {
    final api = _api;
    try {
      // The server then also stops sending push notifications here.
      await api?.call('POST', '/logout');
    } on ApiException catch (e) {
      if (e.status != 401) rethrow;
    }
    _forget();
  }

  void _forget() {
    _run++;
    _api?.close();
    _api = null;
    _token = _lastId = null;
    reminders = [];
    history = [];
    _clicked.clear();
    _newest = _listed = null;
    _inFront.clear();
    _groups.clear();
    signedIn = online = fetched = unreachable = _pushTried = _pushOn =
        canAskForPush = false;
    pushProblem = null;
    native.forget().ignore();
    native.showUnread(false);
    _save();
    notifyListeners();
  }

  void _connect() {
    _api?.close();
    _api = Api(server, _token);
    signedIn = true;
    unawaited(_listen(++_run));
    notifyListeners();
  }

  Future<void> _listen(int run) async {
    var failures = 0;
    while (run == _run) {
      try {
        if (!_pushTried) unawaited(_setUpPush());
        await for (final (event, data) in _api!.events(_lastId)) {
          if (run != _run) return;
          failures = 0;
          switch (event) {
            case 'hello':
              // Lower if the server's database was replaced.
              final last = data['last'] as int;
              _newest = _missed = last;
              if (_lastId == null || _lastId! > last) {
                _lastId = last;
                _save();
              }
              await refresh();
              online = true;
              notifyListeners();
            case 'changed':
              await refresh();
            case 'fired':
              await _onFired(data, run);
          }
        }
      } catch (e) {
        if (run != _run) return;
        if (e is ApiException && e.status == 401) return _forget();
        debugPrint('Disconnected: $e');
        unreachable = true;
      }
      if (run != _run) return;
      online = false;
      notifyListeners();
      await Future<void>.delayed(Duration(seconds: min(30, 1 << failures++)));
    }
  }

  /// Decrypts the messages of what the server sent.
  Future<List<T>> _read<T>(
    List<dynamic> list,
    T Function(Map<String, dynamic>, String) make,
  ) async {
    final texts = await native.open([for (final j in list) j['message']]);
    return [
      for (final (i, j) in list.indexed)
        make(j, texts[i] ?? "(This message can't be decrypted)"),
    ];
  }

  Future<void> _onFired(Map<String, dynamic> data, int run) async {
    final [fired] = await _read([data], Fired.fromJson);
    if (run != _run || fired.id <= (_lastId ?? 0)) return;
    _lastId = fired.id;
    if (fired.id > (_newest ?? 0)) _newest = fired.id;
    _save();
    // Opening the app also takes away what was pushed before. Computers only show
    // what they missed from now on.
    final shownBefore = (kIsWeb || _android) && fired.id <= _missed;
    if (!shownBefore && await native.isOpen()) _inFront.add(fired.id);
    if (run != _run) return;
    if (!history.any((f) => f.id == fired.id)) {
      history = [fired, ...history];
      notifyListeners();
    }
    unawaited(_updateUnread());
    // Missed here, but read on another device.
    if (_pushOn || data['state'] == 'read') return;
    // Waits a moment, to show many missed ones as a single notification.
    _unseen.add(fired);
    _showUnseen ??= Timer(const Duration(milliseconds: 300), () {
      _showUnseen = null;
      // Another device may have been faster.
      final keep = _unreadHere();
      final all = [
        for (final f in _unseen)
          if (f.id > (_listed ?? 0) || keep.contains(f.id)) f,
      ];
      _unseen.clear();
      if (all.length > 3) {
        _groups[all.last.id] = {for (final f in all) f.id};
        _show(
          all.last.id,
          '${all.length} reminders while you were away',
          all.map((f) => f.message).join('\n'),
          sensitive: all.any((f) => f.sensitive),
          silent: all.every((f) => f.silent),
        );
      } else {
        for (final f in all) {
          _show(
            f.id,
            'Reminder',
            f.message,
            sensitive: f.sensitive,
            silent: f.silent,
            fired: f,
          );
        }
      }
    });
  }

  void _show(
    int id,
    String title,
    String body, {
    required bool sensitive,
    required bool silent,
    Fired? fired,
  }) {
    if (kIsWeb) {
      showInApp?.call(body);
    } else {
      native
          .notify(
            id,
            title,
            body,
            sensitive: sensitive,
            silent: silent,
            canRead: fired != null,
            hasLink: fired != null && onlyLink(fired.message) != null,
          )
          .catchError((Object e) {
            showInApp?.call(body);
          });
    }
  }

  Future<void> refresh() async {
    final api = _api!;
    // Newer ones may be missing in the list.
    final newest = _newest;
    final [list, past] = await Future.wait([
      api.call('GET', '/reminders'),
      api.call('GET', '/notifications'),
    ]);
    final (newReminders, newHistory) = await (
      _read(list, Reminder.fromJson),
      _read(past, Fired.fromJson),
    ).wait;
    if (api != _api) return;
    reminders = newReminders;
    _sortReminders();
    history = newHistory;
    _listed = newest;
    fetched = true;
    unreachable = false;
    notifyListeners();
    unawaited(_updateUnread());
    unawaited(_handleClicked());
  }

  /// A button of a notification was clicked, which may also have started the app.
  Future<void> onButton(int id, {required bool openLink}) {
    _clicked.add((id: id, openLink: openLink));
    return _handleClicked();
  }

  /// Waits for the list, and tries again with the next one if the server can't be
  /// reached.
  Future<void> _handleClicked() async {
    if (!fetched) return;
    final clicked = [..._clicked];
    _clicked.clear();
    for (final (:id, :openLink) in clicked) {
      final fired = history.where((f) => f.id == id).firstOrNull;
      if (fired == null) continue;
      final link = openLink ? onlyLink(fired.message) : null;
      if (link != null) await native.openLink('$link');
      if (!fetched) return;
      try {
        await markPast({id}, unread: false);
      } on ApiException catch (e) {
        if (fetched && (e.status ?? 500) >= 500) {
          _clicked.add((id: id, openLink: false));
        }
      }
    }
  }

  /// The user came back to the app, and so is done with the notifications.
  Future<void> _onOpened() {
    _inFront.clear();
    return _updateUnread();
  }

  /// The reminders whose notifications should stay on this device.
  Set<int> _unreadHere() => {
    for (final f in history)
      if (f.unread || _inFront.contains(f.id)) f.id,
  };

  /// Takes away the notifications of reminders that were read or deleted, here or
  /// on another device.
  void _clearRead() {
    final through = _listed;
    if (through == null) return;
    final keep = _unreadHere();
    _groups.removeWhere((id, ids) => id <= through && !ids.any(keep.contains));
    keep.addAll(_groups.keys);
    native.clearRead(keep: keep, through: through).catchError((Object e) {
      debugPrint('Notifications were not taken away: $e');
    });
  }

  /// New reminders count as read once the app is open, on all devices. Also keeps
  /// the dot of the tray or menu bar icon up to date, and takes away old notifications.
  Future<void> _updateUnread() async {
    final api = _api;
    if (api == null) return;
    if (history.any((f) => f.isNew) && await native.isOpen()) {
      if (api != _api) return;
      final fresh = [
        for (final f in history)
          if (f.isNew) f,
      ];
      if (fresh.isNotEmpty) {
        for (final f in fresh) {
          f.isNew = f.unread = false;
        }
        notifyListeners();
        // If this fails, they are still new in the next list from the server.
        api.call('POST', '/notifications/seen', {
          'through': fresh.map((f) => f.id).reduce(max),
        }).ignore();
      }
    }
    if (api != _api) return;
    native.showUnread(history.any((f) => f.unread));
    _clearRead();
  }

  /// Marks reminders that went off, on all devices.
  Future<void> markPast(Set<int> ids, {required bool unread}) async {
    await _api!.call('PUT', '/notifications', {
      'ids': [...ids],
      'unread': unread,
    });
    _inFront.removeAll(ids);
    for (final f in history.where((f) => ids.contains(f.id))) {
      f.isNew = false;
      f.unread = unread;
    }
    notifyListeners();
    unawaited(_updateUnread());
  }

  /// Runs next to the connection, as the user may take a while to answer. Tried
  /// again with the next connection if the server couldn't be reached.
  Future<void> _setUpPush() async {
    if (_pushBusy) return;
    _pushBusy = true;
    try {
      await enablePush(ask: false);
    } catch (e) {
      debugPrint('Push notifications were not set up: $e');
    } finally {
      _pushBusy = false;
    }
  }

  /// Browsers only let pages ask after a click.
  Future<void> enablePush({required bool ask}) async {
    final api = _api!;
    final result = await native.setUpPush(
      await api.call('GET', '/push'),
      ask: ask,
    );
    if (result.token != null) {
      await api.call('POST', '/devices', {
        'kind': native.pushKind,
        'token': result.token,
      });
    }
    if (api != _api) return;
    _pushTried = true;
    _pushOn = result.token != null;
    pushProblem = result.problem;
    canAskForPush = result.canAsk;
    notifyListeners();
  }

  /// Creates a reminder, or changes the one with [id].
  Future<void> put(Map<String, dynamic> fields, {String? id}) async {
    final message = fields['message'] as String;
    fields = {...fields, 'message': await _crypto(() => native.seal(message))};
    id == null
        ? await _api!.call('POST', '/reminders', fields)
        : await _api!.call('PUT', '/reminders/$id', fields);
    await refresh();
  }

  Future<void> delete(Reminder reminder) async {
    await _api!.call('DELETE', '/reminders/${reminder.id}');
    reminders = [...reminders]..removeWhere((r) => r.id == reminder.id);
    notifyListeners();
  }

  /// Deletes reminders that went off.
  Future<void> deletePast(Set<int> ids) async {
    await _api!.call('DELETE', '/notifications?ids=${ids.join(',')}');
    history = [...history]..removeWhere((f) => ids.contains(f.id));
    notifyListeners();
    unawaited(_updateUnread());
  }

  /// Deletes all reminders that went off, up to the newest one in the list.
  Future<void> purgePast() async {
    if (history.isEmpty) return;
    final through = history.map((f) => f.id).reduce(max);
    await _api!.call('DELETE', '/notifications?through=$through');
    history = [...history]..removeWhere((f) => f.id <= through);
    notifyListeners();
    unawaited(_updateUnread());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_onOpened());
    // The user may come back from the system's settings.
    if (!kIsWeb &&
        !_android &&
        signedIn &&
        pushProblem != null &&
        state == AppLifecycleState.resumed) {
      unawaited(_setUpPush());
    }
    // Android wakes the app with push notifications, and a connection in the
    // background would only use up the battery. Elsewhere it has to stay.
    if (!_android || !signedIn) return;
    if (state == AppLifecycleState.paused) {
      _paused = true;
      _run++;
      _api?.close();
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      // Permissions may have been changed in the meantime.
      _pushTried = false;
      _connect();
    }
  }
}
