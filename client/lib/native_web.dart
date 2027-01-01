import 'dart:convert';
import 'dart:js_interop';

import 'updater.dart';

// See web/native.js.
@JS('reminders.load')
external String? _load();
@JS('reminders.save')
external void _save(String text);
@JS('reminders.derive')
external JSPromise<JSString> _derive(String username, String password);
@JS('reminders.newWrappedKey')
external JSPromise<JSString> _newWrappedKey(String wrapKey);
@JS('reminders.rewrap')
external JSPromise<JSString> _rewrap(
  String oldKey,
  String newKey,
  String wrapped,
);
@JS('reminders.unlock')
external JSPromise<JSAny?> _unlock(String wrapKey, String wrapped);
@JS('reminders.forget')
external JSPromise<JSAny?> _forget();
@JS('reminders.hasKey')
external JSPromise<JSBoolean> _hasKey();
@JS('reminders.seal')
external JSPromise<JSString> _seal(String text);
@JS('reminders.open')
external JSPromise<JSString> _open(String list);
@JS('reminders.hideText')
external JSPromise<JSAny?> _hideText(bool on);
@JS('reminders.clearRead')
external JSPromise<JSAny?> _clearRead(String keep, int through);
@JS('reminders.subscribe')
external JSPromise<JSString> _subscribe(String key, bool ask);

String? get webServer => Uri.base.origin;

Future<String?> loadStore() async => _load();
Future<void> saveStore(String text) async => _save(text);

Future<({String login, String wrap})> derive(
  String username,
  String password,
) async {
  final keys = jsonDecode((await _derive(username, password).toDart).toDart);
  return (login: keys['login'] as String, wrap: keys['wrap'] as String);
}

Future<String> newWrappedKey(String wrapKey) async =>
    (await _newWrappedKey(wrapKey).toDart).toDart;
Future<String> rewrap(String oldKey, String newKey, String wrapped) async =>
    (await _rewrap(oldKey, newKey, wrapped).toDart).toDart;
Future<void> unlock(String wrapKey, String wrapped) =>
    _unlock(wrapKey, wrapped).toDart;
Future<void> forget() => _forget().toDart;
Future<bool> hasKey() async => (await _hasKey().toDart).toDart;
Future<String> seal(String text) async => (await _seal(text).toDart).toDart;
Future<List<String?>> open(List<String> sealed) async =>
    (jsonDecode((await _open(jsonEncode(sealed)).toDart).toDart) as List)
        .cast();

/// Browsers only show notifications that were pushed.
Future<void> notify(
  int id,
  String title,
  String body, {
  bool sensitive = false,
  bool silent = false,
  bool canRead = false,
  bool hasLink = false,
}) async {}

/// Takes away the notifications up to [through], apart from those to [keep].
Future<void> clearRead({required Set<int> keep, required int through}) =>
    _clearRead(jsonEncode([...keep]), through).toDart;

@JS('document.hasFocus')
external bool _hasFocus();
Future<bool> isOpen() async => _hasFocus();

/// Flutter itself notices when the page is opened.
void listen({
  required void Function() opened,
  required void Function(int id, {required bool openLink}) button,
}) {}
void showUnread(bool on) {}

Future<void> setHideText(bool on) => _hideText(on).toDart;
String describeError(Object e) => '$e';
Future<void> openNotificationSettings() async {}

Future<({String? token, String? problem, bool canAsk})> setUpPush(
  Map<String, dynamic> config, {
  required bool ask,
}) async {
  final String result;
  try {
    final key = config['vapidPublicKey'] as String;
    result = (await _subscribe(key, ask).toDart).toDart;
  } catch (_) {
    return (
      token: null,
      problem: "This browser couldn't turn on notifications.",
      canAsk: true,
    );
  }
  return switch (result) {
    'default' => (
      token: null,
      problem: 'Get notified in this browser, also while the page is closed.',
      canAsk: true,
    ),
    'denied' => (
      token: null,
      problem: 'Notifications are blocked for this page in the browser.',
      canAsk: false,
    ),
    'unsupported' => (
      token: null,
      problem:
          'To get notifications on an iPad or iPhone, add this page to the '
          'Home Screen and open it from there. Other browsers need HTTPS.',
      canAsk: false,
    ),
    _ => (token: result, problem: null, canAsk: false),
  };
}

const pushKind = 'web';

@JS('window.open')
external JSAny? _openWindow(String url, String target, String features);

Future<bool> openLink(String link) async {
  // Gives nothing back because of noopener, so a failure can't be noticed.
  _openWindow(link, '_blank', 'noopener');
  return true;
}

/// Browsers keep the icon that the page came with.
void showIcon(String color) {}

/// The server always has the newest version.
Updater? createUpdater() => null;
Future<bool> restart() async => false;
