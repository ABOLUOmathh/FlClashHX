import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/plugins/ios_tunnel_access.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('$packageName/ios');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('the tunnel access the runner gives is read as is', () async {
    MethodCall? asked;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked = call;
      return {'socket': '/group/c.sock', 'token': 'ab' * 16};
    });

    final access = await readTunnelAccess(channel);

    expect(asked?.method, 'tunnelAccess');
    expect(access.socket, '/group/c.sock');
    expect(access.token, 'ab' * 16);
  });

  test('a runner without an app group is a tunnel access error', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'no_app_group'),
    );

    await expectLater(
      readTunnelAccess(channel),
      throwsA(
        isA<TunnelAccessException>().having(
          (it) => it.code,
          'code',
          'no_app_group',
        ),
      ),
    );
  });

  test('an answer without a token is a tunnel access error', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'socket': '/group/c.sock'},
    );

    await expectLater(
      readTunnelAccess(channel),
      throwsA(
        isA<TunnelAccessException>().having(
          (it) => it.code,
          'code',
          'no_token',
        ),
      ),
    );
  });
}
