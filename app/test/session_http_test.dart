import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:duodrop/net/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WebSocket'i geçirmeyen hosting gibi davranan sunucu: /ws düz HTML döner, /rt/* yoklama çalışır.
Future<HttpServer> _fakeHosting(List<Map<String, dynamic>> received) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final pending = <Map<String, dynamic>>[
    {
      't': 'hello',
      'user': {'id': 'u1', 'displayName': 'Test', 'level': 1, 'xp': 0, 'xpNext': 100},
    },
  ];
  Completer<void>? wake;
  server.listen((req) async {
    final res = req.response;
    switch (req.uri.path) {
      case '/rt/open':
        res.write(jsonEncode({'sid': 's1'}));
      case '/rt/poll':
        if (pending.isEmpty) {
          wake = Completer();
          await wake!.future.timeout(const Duration(seconds: 5), onTimeout: () {});
        }
        res.write(jsonEncode({'msgs': List.of(pending)}));
        pending.clear();
      case '/rt/send':
        final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
        for (final m in body['msgs'] as List) {
          received.add(m as Map<String, dynamic>);
          if (m['t'] == 'ping') pending.add({'t': 'pong'});
        }
        wake?.complete();
        res.statusCode = 204;
      default:
        res.headers.contentType = ContentType.html;
        res.write('<!doctype html><title>baska site</title>');
    }
    await res.close();
  });
  return server;
}

void main() {
  test('WebSocket kurulamazsa HTTP yoklamaya geçer', () async {
    final received = <Map<String, dynamic>>[];
    final server = await _fakeHosting(received);
    SharedPreferences.setMockInitialValues({'token': 't', 'serverUrl': 'http://127.0.0.1:${server.port}'});
    final session = Session();
    await session.load();

    for (var i = 0; i < 100 && !session.connected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(session.connected, isTrue);
    expect(session.user?.displayName, 'Test');

    session.send({'t': 'ping'});
    for (var i = 0; i < 100 && received.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(received, [
      {'t': 'ping'},
    ]);
    await session.logout();
    await server.close(force: true);
  });
}
