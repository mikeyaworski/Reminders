import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'updater.dart';
import 'version.dart';

const _channel = MethodChannel('reminders/native');
final _android = defaultTargetPlatform == TargetPlatform.android;

/// Where the web app is served from.
String? get webServer => null;

Future<String?> loadStore() => _channel.invokeMethod<String>('load');
Future<void> saveStore(String text) => _channel.invokeMethod('save', text);

/// The two keys that a password stands for: one to log in with, and one that
/// encrypts the key of the messages and never leaves the device.
Future<({String login, String wrap})> derive(
  String username,
  String password,
) async {
  final keys = await _channel.invokeMapMethod<String, String>('derive', {
    'username': username,
    'password': password,
  });
  return (login: keys!['login']!, wrap: keys['wrap']!);
}

/// Makes the key of the messages for a new account, encrypted with [wrapKey].
Future<String> newWrappedKey(String wrapKey) async =>
    (await _channel.invokeMethod<String>('newWrappedKey', wrapKey))!;

/// Encrypts the key of the messages with another password's key.
Future<String> rewrap(String oldKey, String newKey, String wrapped) async =>
    (await _channel.invokeMethod<String>('rewrap', {
      'oldKey': oldKey,
      'newKey': newKey,
      'wrapped': wrapped,
    }))!;

/// Decrypts the key of the messages and keeps it on this device.
Future<void> unlock(String wrapKey, String wrapped) =>
    _channel.invokeMethod('unlock', {'wrapKey': wrapKey, 'wrapped': wrapped});

Future<void> forget() => _channel.invokeMethod('forget');
Future<bool> hasKey() async =>
    await _channel.invokeMethod<bool>('hasKey') ?? false;

/// Encrypts a message.
Future<String> seal(String text) async =>
    (await _channel.invokeMethod<String>('seal', text))!;

/// Decrypts messages. Gives null for those that can't be.
Future<List<String?>> open(List<String> sealed) async =>
    (await _channel.invokeListMethod<String?>('open', sealed))!;

/// If [sensitive], the body is left out while the screen is locked. If [silent],
/// there is no sound and no pop-up. Windows has buttons to mark it as read and to
/// open its link; Android adds its own to what is pushed.
Future<void> notify(
  int id,
  String title,
  String body, {
  bool sensitive = false,
  bool silent = false,
  bool canRead = false,
  bool hasLink = false,
}) => _channel.invokeMethod('notify', {
  'id': id,
  'title': title,
  'body': body,
  'sensitive': sensitive,
  'silent': silent,
  'canRead': canRead,
  'hasLink': hasLink,
});

/// Takes away the notifications up to [through], apart from those to [keep].
Future<void> clearRead({required Set<int> keep, required int through}) =>
    _channel.invokeMethod('clearRead', {
      'keep': [...keep],
      'through': through,
    });

/// Whether the user has the app in front of them. The desktop apps ask the
/// system, as they also run without a window.
Future<bool> isOpen() async => _android
    ? WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed
    : await _channel.invokeMethod<bool>('isOpen') ?? false;

/// Calls back when the user opens the window or comes back to it, and for the
/// buttons of the notification with an ID.
void listen({
  required void Function() opened,
  required void Function(int id, {required bool openLink}) button,
}) => _channel.setMethodCallHandler((call) async {
  switch (call.method) {
    case 'opened':
      opened();
    case 'read':
      button(call.arguments, openLink: false);
    case 'openedLink':
      button(call.arguments, openLink: true);
  }
});

/// Shows a dot on the icon in the tray or menu bar.
void showUnread(bool on) {
  if (!_android) _channel.invokeMethod<void>('showUnread', on).ignore();
}

/// Whether all notifications leave out the text while the screen is locked.
Future<void> setHideText(bool on) => _channel.invokeMethod('hideText', on);

String describeError(Object e) =>
    e is PlatformException ? e.message ?? e.code : '$e';

/// Opens the system's settings for this app's notifications.
Future<void> openNotificationSettings() =>
    _channel.invokeMethod('notificationSettings');

/// Registers for push notifications where the system has them. Returns what to
/// send to the server, or why there are none. [ask] is only for browsers; in
/// apps, `canAsk` means that the system's settings can help.
Future<({String? token, String? problem, bool canAsk})> setUpPush(
  Map<String, dynamic> config, {
  required bool ask,
}) async {
  const none = (token: null, problem: null, canAsk: false);
  final bool allowed;
  try {
    allowed = await _channel.invokeMethod<bool>('askPermission') ?? false;
  } on PlatformException catch (e) {
    return (
      token: null,
      problem: 'The system refuses notifications: ${describeError(e)}',
      canAsk: true,
    );
  }
  if (!allowed) {
    return (
      token: null,
      problem: 'Notifications are off for Reminders in the system settings.',
      canAsk: true,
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

/// Opens a web page in the browser. False if that failed.
Future<bool> openLink(String link) async =>
    await _channel.invokeMethod<bool>('openLink', link) ?? false;

/// Shows the app's icon in an accent color: on Android's home screen, on the
/// Windows taskbar or in the Mac's Dock.
void showIcon(String color) =>
    _channel.invokeMethod<void>('showIcon', color).ignore();

/// Null while the app is being developed.
Updater? createUpdater() {
  if (!kReleaseMode) return null;
  if (Platform.isWindows) {
    final app = File(Platform.resolvedExecutable).parent.path;
    if (removeLeftovers(app)) {
      // Explorer would go on showing the old version's icon for the program.
      _channel.invokeMethod<void>('refreshIcons').ignore();
    }
    return Updater(
      version: appVersion,
      asset: 'reminders.zip',
      install: (zip) async {
        await installZip(zip, app);
        return true;
      },
    )..cleanUp();
  }
  return Updater(
    version: appVersion,
    asset: Platform.isAndroid ? 'reminders.apk' : 'reminders.dmg',
    install: _install,
  )..cleanUp();
}

/// Android asks the user, and ends the app if they agree. macOS only puts the
/// newer version in place.
Future<bool> _install(File file) async {
  try {
    return await _channel.invokeMethod<bool>('install', file.path) ?? false;
  } on PlatformException catch (e) {
    throw UpdateException(e.message ?? "The update couldn't be installed.");
  }
}

/// Starts the newer version that is now in place, and ends this one.
Future<bool> restart() async =>
    await _channel.invokeMethod<bool>('restart') ?? false;
