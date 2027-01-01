import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('reminders/native');
final _android = defaultTargetPlatform == TargetPlatform.android;

/// Where the web app is served from.
String? get webServer => null;

Future<String?> loadStore() => _channel.invokeMethod<String>('load');
Future<void> saveStore(String text) => _channel.invokeMethod('save', text);

Future<void> notify(int id, String title, String body) =>
    _channel.invokeMethod('notify', {'id': id, 'title': title, 'body': body});

/// Registers for push notifications where the system has them. Returns what to
/// send to the server, or why there are none. [ask] is only for browsers.
Future<({String? token, String? problem, bool canAsk})> setUpPush(
  Map<String, dynamic> config, {
  required bool ask,
}) async {
  const none = (token: null, problem: null, canAsk: false);
  final allowed = await _channel.invokeMethod<bool>('askPermission') ?? false;
  if (!allowed) {
    return (
      token: null,
      problem: 'Notifications are off for Reminders in the system settings.',
      canAsk: false,
    );
  }
  if (!_android) return none;
  final firebase = config['firebase'];
  if (firebase == null) {
    return (
      token: null,
      problem:
          "Push notifications aren't set up on the server yet, so reminders "
          'only arrive while the app is open.',
      canAsk: false,
    );
  }
  try {
    final token = await _channel.invokeMethod<String>('pushToken', firebase);
    return (token: token, problem: null, canAsk: false);
  } on PlatformException catch (e) {
    return (
      token: null,
      problem: 'Push notifications failed: ${e.message}',
      canAsk: false,
    );
  }
}

const pushKind = 'fcm';
