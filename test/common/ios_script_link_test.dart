import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/ios_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('$packageName/ios');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String?> links;

  setUp(() {
    links = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takeScriptLink');
      return links.isEmpty ? null : links.removeAt(0);
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> tap(String link) async {
    links.add(link);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('scriptLinkTapped'),
      ),
      (_) {},
    );
  }

  test(
    'the link of the notification that launched the app is opened',
    () async {
      links.add('https://example.com/launch');
      final opened = <String>[];
      IosSystem().watchScriptLinks(opened.add);
      await pumpEventQueue();
      expect(opened, ['https://example.com/launch']);
    },
  );

  test('a tapped script notification hands its link to the app', () async {
    final opened = <String>[];
    IosSystem().watchScriptLinks(opened.add);
    await pumpEventQueue();
    await tap('https://example.com/a');
    await pumpEventQueue();
    expect(opened, ['https://example.com/a']);
  });

  test('a link that is not http or https is not opened', () async {
    final opened = <String>[];
    IosSystem().watchScriptLinks(opened.add);
    await tap('tel:123');
    await pumpEventQueue();
    expect(opened, isEmpty);
  });
}
