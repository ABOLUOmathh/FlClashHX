import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

IpInfo _trace(String body) => IpInfo.fromCloudflareTrace(body);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late HttpOverrides? overrides;

  setUp(() async {
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final (status, body, delay) = switch (request.uri.path) {
        '/down' => (500, '', Duration.zero),
        '/captcha' => (200, '<html>are you human?</html>', Duration.zero),
        '/slow' => (200, 'ip=3.3.3.3\nloc=JP\n', const Duration(seconds: 2)),
        _ => (200, 'ip=2.2.2.2\nloc=US\n', Duration.zero),
      };
      await Future<void>.delayed(delay);
      request.response
        ..statusCode = status
        ..write(body);
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    HttpOverrides.global = overrides;
  });

  String at(String path) => 'http://127.0.0.1:${server.port}$path';

  test('the first source naming an address answers', () async {
    final result = await lookupOutboundIpOverSystem(
      Dio(),
      sources: {at('/down'): _trace, at('/slow'): _trace, at('/ok'): _trace},
    );

    expect(result.error, isNull);
    expect(result.url, at('/ok'));
    expect(_trace(result.body).ip, '2.2.2.2');
  });

  test('a page that names no address does not answer', () async {
    final result = await lookupOutboundIpOverSystem(
      Dio(),
      sources: {at('/captcha'): _trace, at('/slow'): _trace},
    );

    expect(result.url, at('/slow'));
  });

  test('no source answering is a failure', () async {
    final result = await lookupOutboundIpOverSystem(
      Dio(),
      sources: {at('/down'): _trace, at('/captcha'): _trace},
    );

    expect(result.error, probeErrorFailed);
    expect(result.body, isEmpty);
  });

  test('a source slower than the timeout is a timeout', () async {
    final result = await lookupOutboundIpOverSystem(
      Dio(),
      sources: {at('/slow'): _trace},
      timeout: const Duration(milliseconds: 300),
    );

    expect(result.error, probeErrorTimeout);
  });
}
