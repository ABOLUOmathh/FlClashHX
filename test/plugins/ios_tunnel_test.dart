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
  const tunnel = IosTunnel();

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
}
