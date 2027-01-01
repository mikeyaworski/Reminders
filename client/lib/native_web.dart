import 'dart:js_interop';

// See web/native.js.
@JS('reminders.load')
external String? _load();
@JS('reminders.save')
external void _save(String text);
@JS('reminders.subscribe')
external JSPromise<JSString> _subscribe(String key, bool ask);

String? get webServer => Uri.base.origin;

Future<String?> loadStore() async => _load();
Future<void> saveStore(String text) async => _save(text);

/// Browsers only show notifications that were pushed.
Future<void> notify(int id, String title, String body) async {}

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
