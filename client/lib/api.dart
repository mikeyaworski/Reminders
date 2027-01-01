import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Epoch seconds, as used by the server.
int toEpoch(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
DateTime fromEpoch(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);

/// The server only has messages encrypted, so they come separately.
class Reminder {
  final String id, message;
  final int time;
  final int? nextTime, endTime, maxOccurrences, interval;

  /// Null for reminders from before the server kept this.
  final int? created;

  /// Keeps what it says off the lock screen.
  final bool sensitive;

  /// Notifies without a sound or a pop-up.
  final bool silent;

  Reminder.fromJson(Map<String, dynamic> j, this.message)
    : id = j['id'],
      time = j['time'],
      nextTime = j['next_time'],
      endTime = j['end_time'],
      maxOccurrences = j['max_occurrences'],
      interval = j['interval'],
      created = j['created'],
      sensitive = j['sensitive'] ?? false,
      silent = j['silent'] ?? false;
}

/// A reminder that went off.
class Fired {
  final int id, time;
  final String message;
  final bool sensitive, silent;

  /// Nobody opened the app since it went off.
  bool isNew;

  /// New, or marked as unread by hand.
  bool unread;

  Fired.fromJson(Map<String, dynamic> j, this.message)
    : id = j['id'],
      time = j['time'],
      sensitive = j['sensitive'] ?? false,
      silent = j['silent'] ?? false,
      isNew = j['state'] == 'new',
      unread = j['state'] == 'new' || j['state'] == 'unread';
}

class ApiException implements Exception {
  final String message;
  final int? status;
  const ApiException(this.message, [this.status]);
  @override
  String toString() => message;
}

/// Passwords and messages may only cross the internet encrypted, so plain HTTP
/// is limited to this computer, private networks and Tailscale.
bool _isPrivate(String host) =>
    host == 'localhost' ||
    RegExp(
      r'^(127|10)(\.\d+){3}$|^192\.168(\.\d+){2}$|^172\.(1[6-9]|2\d|3[01])(\.\d+){2}$|^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])(\.\d+){2}$',
    ).hasMatch(host);

/// Reads the address that someone typed. Throws an [ApiException].
String parseServer(String input) {
  var text = input.trim();
  if (!text.contains('://')) {
    final host = Uri.tryParse('http://$text')?.host ?? '';
    text = '${_isPrivate(host) ? 'http' : 'https'}://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty || !uri.scheme.startsWith('http')) {
    throw const ApiException('Enter the address of your server.');
  }
  if (uri.scheme == 'http' && !_isPrivate(uri.host)) {
    throw const ApiException('The address has to start with https://.');
  }
  return uri.origin;
}

class Api {
  /// Such as https://reminders.example.com
  final String server;

  /// Null in browsers, which keep the login in a cookie.
  final String? token;
  final _client = http.Client();

  Api(this.server, this.token);

  void close() => _client.close();

  Uri _uri(String path) => Uri.parse('$server/api$path');
  Map<String, String> get _auth => {
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<dynamic> call(String method, String path, [Object? body]) async {
    final request = http.Request(method, _uri(path))..headers.addAll(_auth);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request))
          .timeout(const Duration(seconds: 15));
    } on Exception {
      throw const ApiException("Can't reach the server.");
    }
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw ApiException(
        "That address doesn't answer like a Reminders server.",
        response.statusCode,
      );
    }
    if (response.statusCode != 200) {
      throw ApiException(
        data is Map && data['error'] is String
            ? data['error']
            : 'The server refused this.',
        response.statusCode,
      );
    }
    return data;
  }

  /// The server's events, starting with what was missed since [after]. Ends
  /// with an error if the connection is lost.
  Stream<(String, Map<String, dynamic>)> events(int? after) async* {
    final request = http.Request(
      'GET',
      _uri('/events${after == null ? '' : '?after=$after'}'),
    )..headers.addAll(_auth);
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw ApiException('No events', response.statusCode);
    }
    var event = '';
    // The server sends something every 20 seconds.
    final lines = response.stream
        .timeout(const Duration(seconds: 50))
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (line.startsWith('event: ')) event = line.substring(7);
      if (line.startsWith('data: ')) {
        yield (event, jsonDecode(line.substring(6)) as Map<String, dynamic>);
      }
    }
  }
}
