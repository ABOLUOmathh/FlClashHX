import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/ios/tunnel_status.dart';
import 'package:fl_clash/plugins/ios_tunnel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methods = MethodChannel('$packageName/tunnel');
  const events = EventChannel('$packageName/tunnel/status');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late IosTunnel tunnel;

  setUp(() => tunnel = IosTunnel());

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  test('statuses from the system map onto the tunnel states', () async {
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          for (final status in [
            'invalid',
            'connecting',
            'connected',
            'reasserting',
            'disconnecting',
            'disconnected',
          ]) {
            sink.success(status);
          }
          sink.endOfStream();
        },
      ),
    );

    expect(await tunnel.statuses.toList(), [
      TunnelStatus.disconnected,
      TunnelStatus.connecting,
      TunnelStatus.connected,
      TunnelStatus.connecting,
      TunnelStatus.disconnecting,
      TunnelStatus.disconnected,
    ]);
  });

  test('start, stop and status ask the runner', () async {
    final asked = <String>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      asked.add(call.method);
      return call.method == 'status' ? 'connected' : null;
    });

    await tunnel.start();
    await tunnel.stop();

    expect(await tunnel.status(), TunnelStatus.connected);
    expect(asked, ['start', 'stop', 'status']);
  });

  test('the start sends the on demand choice', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return '';
    });

    await tunnel.start(onDemand: true);

    expect(calls.single.method, 'start');
    expect(calls.single.arguments, {'onDemand': true});
  });

  test('set on demand sends the choice', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return null;
    });

    await tunnel.setOnDemand(false);

    expect(calls.single.method, 'setOnDemand');
    expect(calls.single.arguments, {'on': false});
  });

  test('a refused vpn configuration is a permission error', () async {
    messenger.setMockMethodCallHandler(
      methods,
      (_) async => throw PlatformException(
        code: 'permission_denied',
        message: 'permission denied',
      ),
    );

    await expectLater(
      tunnel.start(),
      throwsA(
        isA<IosTunnelException>()
            .having((it) => it.code, 'code', 'permission_denied')
            .having((it) => it.permissionDenied, 'permissionDenied', isTrue),
      ),
    );
  });

  test('a tunnel the system cannot start carries its reason', () async {
    messenger.setMockMethodCallHandler(
      methods,
      (_) async => throw PlatformException(
        code: 'start_failed',
        message: 'the extension is missing',
      ),
    );

    await expectLater(
      tunnel.start(),
      throwsA(
        isA<IosTunnelException>()
            .having((it) => it.message, 'message', 'the extension is missing')
            .having((it) => it.permissionDenied, 'permissionDenied', isFalse),
      ),
    );
  });

  test(
    'every listener shares one system watch and starts with the latest',
    () async {
      var listens = 0;
      late MockStreamHandlerEventSink system;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (_, sink) {
            listens++;
            system = sink..success('connected');
          },
        ),
      );
      final first = <TunnelStatus>[];
      final second = <TunnelStatus>[];

      final one = tunnel.statuses.listen(first.add);
      await pumpEventQueue();
      final two = tunnel.statuses.listen(second.add);
      await pumpEventQueue();
      system.success('disconnecting');
      await pumpEventQueue();

      expect(listens, 1);
      expect(first, [TunnelStatus.connected, TunnelStatus.disconnecting]);
      expect(second, [TunnelStatus.connected, TunnelStatus.disconnecting]);
      await one.cancel();
      await two.cancel();
    },
  );
}
