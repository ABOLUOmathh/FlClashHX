import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/ios_host.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.follow.clashhx/ios');
  late List<String> calls;

  void answer(Object? Function(MethodCall call) handler) {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return handler(call);
        });
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'an ios host reports the error the runner gives for a core that did not start',
    () async {
      answer((_) => 'The core did not start');
      final host = IosHost();
      addTearDown(host.frames.close);

      expect(await host.init(), 'The core did not start');
      expect(calls, ['init']);
    },
  );

  test('an ios host reports a started core as no error', () async {
    answer((_) => '');
    final host = IosHost();
    addTearDown(host.frames.close);

    expect(await host.init(), '');
  });

  test('an ios host starts no vpn yet', () {
    final host = IosHost();
    addTearDown(host.frames.close);

    expect(host.startsVpn, isFalse);
  });

  test('an ios host has no service state to sync', () async {
    answer((_) => fail('syncState reached the runner'));
    final host = IosHost();
    addTearDown(host.frames.close);

    expect(
      await host.syncState(
        const SharedState(
          stopTip: '',
          startTip: '',
          currentProfileName: '',
          stopText: '',
          onlyStatisticsProxy: false,
        ),
      ),
      '',
    );
    expect(calls, isEmpty);
  });
}
