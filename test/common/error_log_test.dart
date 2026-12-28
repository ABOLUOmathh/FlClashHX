import 'dart:io';

import 'package:fl_clash/common/error_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

void main() {
  late Directory home;
  late String path;
  var now = DateTime.utc(2026, 12, 28, 9, 30, 5);

  setUp(() {
    home = Directory.systemTemp.createTempSync('error_log');
    path = join(home.path, 'logs', 'flutter_errors.log');
    now = DateTime.utc(2026, 12, 28, 9, 30, 5);
  });

  tearDown(() => home.deleteSync(recursive: true));

  ErrorLog log({int limit = 4096}) =>
      ErrorLog(Future.value(path), limit: limit, now: () => now);

  test('appends each error with its time, source and stack', () async {
    final errors = log();

    await errors.record(
      StateError('first'),
      StackTrace.fromString('#0 build (card.dart:1)'),
      source: 'building StatusCard',
    );
    now = now.add(const Duration(seconds: 1));
    await errors.record(ArgumentError('second'), null);

    final text = File(path).readAsStringSync();
    expect(
      text,
      '2026-12-28T09:30:05.000Z building StatusCard\n'
      'Bad state: first\n'
      '#0 build (card.dart:1)\n'
      '\n'
      '2026-12-28T09:30:06.000Z\n'
      'Invalid argument(s): second\n'
      '\n',
    );
  });

  test('moves a full file aside and starts a new one', () async {
    final errors = log(limit: 120);

    for (var index = 0; index < 4; index++) {
      await errors.record(StateError('error $index'), null);
    }

    final current = File(path).readAsStringSync();
    final previous = File('$path.1').readAsStringSync();
    expect(File(path).lengthSync(), lessThanOrEqualTo(120));
    expect(current, contains('error 3'));
    expect(previous, isNot(contains('error 3')));
    expect('$previous$current', contains('error 2'));
  });

  test('keeps errors recorded together whole and in order', () async {
    final errors = log();

    await Future.wait([
      for (var index = 0; index < 20; index++)
        errors.record(StateError('error $index'), null),
    ]);

    final messages = File(
      path,
    ).readAsLinesSync().where((line) => line.startsWith('Bad state')).toList();
    expect(messages, [for (var i = 0; i < 20; i++) 'Bad state: error $i']);
  });

  test('a file it cannot write leaves the app running', () async {
    File(join(home.path, 'logs')).writeAsStringSync('');

    await expectLater(log().record(StateError('lost'), null), completes);
  });
}
