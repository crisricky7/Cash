import 'dart:convert';
import 'dart:io';

import 'package:cash_app/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers like Render's free plan: its own errors while the server is off, and the API afterwards.
class _Host {
  final HttpServer _server;
  final String url;
  final Duration sleepsFor;
  final Duration uptimeAtStart;
  final List<String> received = []; // What reached the API
  final _clock = Stopwatch()..start();
  int _refused = 0;

  _Host._(this._server, this.sleepsFor, this.uptimeAtStart)
      : url = 'http://localhost:${_server.port}' {
    _server.listen(_answer);
  }

  static Future<_Host> start(
          {Duration sleepsFor = Duration.zero,
          Duration uptimeAtStart = Duration.zero}) async =>
      _Host._(await HttpServer.bind('localhost', 0), sleepsFor, uptimeAtStart);

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    if (_clock.elapsed < sleepsFor) {
      final isLimited = _refused++ > 2;
      response
        ..statusCode = isLimited ? 429 : 502
        ..headers.set('x-render-routing',
            isLimited ? 'hibernate-rate-limited' : 'no-deploy')
        ..write('<html>Render</html>');
    } else if (request.uri.path == '/health/live') {
      response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'uptimeMs': (_clock.elapsed - sleepsFor + uptimeAtStart).inMilliseconds
        }));
    } else {
      received.add('${request.method} ${request.uri.path}');
      response
        ..headers.contentType = ContentType.json
        ..write('{"ok":true}');
    }
    await response.close();
  }
}

void main() {
  final noConnection = isA<CashActionException>()
      .having((e) => e.noConnection, 'noConnection', isTrue);

  test('a change waits for the server to wake up and is made once', () async {
    final host = await _Host.start(sleepsFor: const Duration(seconds: 5));
    addTearDown(host.stop);
    final waits = <bool>[];
    final api =
        ApiClient(baseUrl: host.url, token: () => null, onSlow: waits.add);

    final answers = await Future.wait(
        [api.post('/api/bills', {}), api.get('/api/catalogs')]);

    expect(answers, everyElement({'ok': true}));
    expect(host.received,
        unorderedEquals(['POST /api/bills', 'GET /api/catalogs']));
    expect(waits, [true, false]);
  });

  test('a change that the server may have received is not repeated', () async {
    // It was already running: only the way to it failed.
    final host = await _Host.start(
        sleepsFor: const Duration(milliseconds: 500),
        uptimeAtStart: const Duration(hours: 1));
    addTearDown(host.stop);
    final api = ApiClient(baseUrl: host.url, token: () => null);

    await expectLater(api.post('/api/bills', {}), throwsA(noConnection));
    expect(host.received, isEmpty);
  });

  test('without a connection it answers at once', () async {
    final host = await _Host.start();
    await host.stop();
    final api = ApiClient(baseUrl: host.url, token: () => null);
    final clock = Stopwatch()..start();

    await expectLater(api.get('/api/catalogs'), throwsA(noConnection));
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
  });
}
