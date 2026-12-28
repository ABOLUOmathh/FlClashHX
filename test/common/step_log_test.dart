import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/step_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

void main() {
  late Directory home;
  late String path;
  var now = DateTime.utc(2026, 12, 28, 9, 30, 5, 120);

  setUp(() {
    home = Directory.systemTemp.createTempSync('step_log');
    path = join(home.path, 'logs', 'ios_start.log');
    now = DateTime.utc(2026, 12, 28, 9, 30, 5, 120);
  });

  tearDown(() => home.deleteSync(recursive: true));

  StepLog log({int limit = 4096}) =>
      StepLog(Future.value(path), limit: limit, now: () => now);

  test('writes each step on a line of its own after its time', () async {
    final steps = log();

    unawaited(steps.write('start asked'));
    now = now.add(const Duration(milliseconds: 640));
    await steps.write('tunnel connected after 640ms');

    expect(
      File(path).readAsStringSync(),
      '2026-12-28T09:30:05.120Z start asked\n'
      '2026-12-28T09:30:05.760Z tunnel connected after 640ms\n',
    );
  });

  test('keeps only the scheme and host of a link', () async {
    await log().write(
      'apply failed: https://user:secret@sub.example.com/link?token=abc '
      'and socks5://10.0.0.1:1080',
    );

    expect(
      File(path).readAsStringSync(),
      endsWith(
        'apply failed: https://sub.example.com/… '
        'and socks5://10.0.0.1:1080/…\n',
      ),
    );
  });

  test('moves a full file aside and starts a new one', () async {
    final steps = log(limit: 80);

    for (var index = 0; index < 4; index++) {
      await steps.write('step $index');
    }

    expect(File(path).lengthSync(), lessThanOrEqualTo(80));
    expect(File(path).readAsStringSync(), contains('step 3'));
    expect(File('$path.1').readAsStringSync(), contains('step 0'));
  });

  test('a file it cannot write leaves the app running', () async {
    File(join(home.path, 'logs')).writeAsStringSync('');

    await expectLater(log().write('lost'), completes);
  });
}
