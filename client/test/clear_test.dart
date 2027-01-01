// Runs the app as on a computer, against a server that only knows notifications.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reminders/app_model.dart';

class FakeServer {
  final HttpServer _http;
  final past = <Map<String, dynamic>>[];
  HttpResponse? events;

  /// Everything the app asked to be marked as read because it was open.
  final seen = <int>[];

  FakeServer(this._http) {
    _http.listen((request) async {
      final body = await utf8.decodeStream(request);
      final response = request.response;
      final path = request.uri.path;
      if (path == '/api/events') {
        response.bufferOutput = false;
        events = response;
        final after = int.parse(request.uri.queryParameters['after'] ?? '999');
        final missed = past.reversed.where((n) => n['id'] > after).toList();
        send('hello', {'last': past.firstOrNull?['id'] ?? 0});
        for (final n in missed) {
          send('fired', n);
        }
        return;
      }
      if (path == '/api/notifications/seen') {
        final through = jsonDecode(body)['through'] as int;
        seen.add(through);
        for (final n in past) {
          if (n['id'] <= through) n['state'] = 'read';
        }
        send('changed', {});
      }
      response.write(
        jsonEncode(switch (path) {
          '/api/notifications' => past,
          '/api/reminders' => [],
          _ => {},
        }),
      );
      await response.close();
    });
  }

  String get address => 'http://127.0.0.1:${_http.port}';

  void send(String event, Object data) =>
      events!.write('event: $event\ndata: ${jsonEncode(data)}\n\n');

  Map<String, dynamic> add(int id, {String state = 'new'}) {
    final n = {'id': id, 'time': 1, 'message': 'Message $id', 'state': state};
    past.insert(0, n);
    return n;
  }

  void fire(int id) => send('fired', add(id));

  void read(int id) {
    past.firstWhere((n) => n['id'] == id)['state'] = 'read';
    send('changed', {});
  }

  void delete(int id) {
    past.removeWhere((n) => n['id'] == id);
    send('changed', {});
  }

  Future<void> close() => _http.close(force: true);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  const channel = MethodChannel('reminders/native');
  late FakeServer server;

  /// The notifications on the screen, by ID.
  late Map<int, String> shown;
  late bool open;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    server = FakeServer(await HttpServer.bind('127.0.0.1', 0));
    shown = {};
    open = false;
  });
  tearDown(() async {
    await server.close();
    debugDefaultTargetPlatformOverride = null;
  });

  Future<AppModel> start({int lastId = 0}) async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      final args = call.arguments;
      switch (call.method) {
        case 'load':
          return jsonEncode({
            'server': server.address,
            'token': 't',
            'lastId': lastId,
            'checkUpdates': false,
          });
        case 'hasKey' || 'askPermission':
          return true;
        case 'isOpen':
          return open;
        case 'open':
          return args;
        case 'notify':
          shown[args['id']] = args['title'];
        case 'clearRead':
          shown.removeWhere(
            (id, _) => id <= args['through'] && !args['keep'].contains(id),
          );
      }
      return null;
    });
    final app = AppModel();
    await app.start();
    addTearDown(app.dispose);
    addTearDown(() => app.logout());
    return app;
  }

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 600));

  test('takes away what was read or deleted elsewhere', () async {
    await start();
    await settle();
    for (final id in [1, 2, 3]) {
      server.fire(id);
    }
    await settle();
    expect(shown.keys, {1, 2, 3});
    server.read(2);
    await settle();
    expect(shown.keys, {1, 3});
    server.delete(3);
    await settle();
    expect(shown.keys, {1});
  });

  test(
    'keeps what goes off in front of the user until they come back',
    () async {
      open = true;
      await start();
      await settle();
      server.fire(1);
      await settle();
      expect(server.seen, [1]);
      expect(shown.keys, {1});
      await binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('opened')),
        (_) {},
      );
      await settle();
      expect(shown, isEmpty);
    },
  );

  test('shows what was missed, apart from what was read elsewhere', () async {
    for (final id in [1, 2, 3]) {
      server.add(id, state: id == 2 ? 'read' : 'new');
    }
    await start();
    await settle();
    expect(shown.keys, {1, 3});
  });

  test('keeps one for several until all are read', () async {
    for (final id in [1, 2, 3, 4]) {
      server.add(id);
    }
    await start();
    await settle();
    expect(shown, {4: '4 reminders while you were away'});
    for (final id in [4, 3, 2]) {
      server.read(id);
    }
    await settle();
    expect(shown.keys, {4});
    server.read(1);
    await settle();
    expect(shown, isEmpty);
  });

  test("doesn't show what another device read right away", () async {
    await start();
    await settle();
    server.fire(1);
    server.read(1);
    await settle();
    expect(shown, isEmpty);
  });
}
