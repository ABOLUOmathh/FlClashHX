import 'package:fl_clash/common/script_notification_ask.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

MitmModule _module(int id, {int scripts = 0, bool enabled = true}) =>
    MitmModule(
      id: id,
      name: 'm$id',
      scripts: scripts,
      enabled: enabled,
      lastUpdateTime: DateTime(2026),
    );

void main() {
  late int asked;
  late ScriptNotificationAsk ask;

  setUp(() {
    asked = 0;
    ask = ScriptNotificationAsk(() async => asked++);
  });

  test('notifications are asked for once a module with scripts is on', () {
    ask.take([_module(1)]);
    expect(asked, 0);
    ask.take([_module(1), _module(2, scripts: 1)]);
    expect(asked, 1);
    ask.take([_module(2, scripts: 3)]);
    ask.take([_module(1), _module(2, scripts: 1), _module(3, scripts: 1)]);
    expect(asked, 1);
  });

  test('modules without scripts never ask for notifications', () {
    ask.take([_module(1)]);
    ask.take([_module(1), _module(2, scripts: 2, enabled: false)]);
    ask.take(const []);
    expect(asked, 0);
  });

  test('a module with scripts already on asks at launch', () {
    ask.take([_module(1, scripts: 1)]);
    expect(asked, 1);
  });
}
