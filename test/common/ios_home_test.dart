import 'dart:io';

import 'package:fl_clash/common/ios_home.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

void main() {
  late Directory root;
  late Directory legacy;
  late Directory shared;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ios_home_');
    legacy = Directory(join(root.path, 'Application Support'))..createSync();
    shared = Directory(join(root.path, 'group'))..createSync();
  });

  tearDown(() {
    Process.runSync('chmod', ['-R', 'u+rwX', root.path]);
    root.deleteSync(recursive: true);
  });

  void put(Directory directory, String path, String text) {
    File(join(directory.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  String read(String path) => File(path).readAsStringSync();

  String home() => join(shared.path, 'home');

  String backup() => '${legacy.path}.1a-backup';

  test(
    'the legacy home is copied into the app group and kept as a backup',
    () async {
      put(legacy, 'profiles/a.yaml', 'proxies: []');
      put(legacy, 'database.sqlite', 'rows');

      final path = await adoptIosHome(legacy: legacy, shared: shared);

      expect(path, home());
      expect(read(join(home(), 'profiles', 'a.yaml')), 'proxies: []');
      expect(read(join(home(), 'database.sqlite')), 'rows');
      expect(File(join(home(), '.adopted')).existsSync(), isTrue);
      expect(read(join(backup(), 'profiles', 'a.yaml')), 'proxies: []');
      expect(read(join(backup(), 'database.sqlite')), 'rows');
      expect(legacy.existsSync(), isFalse);
    },
  );

  test(
    'a shared home holding only tunnel logs still adopts the legacy data',
    () async {
      put(legacy, 'profiles/a.yaml', 'proxies: []');
      put(shared, 'home/logs/tunnel.log', 'tunnel start');
      put(shared, 'home/ios/memory.json', '{}');
      put(shared, 'home/.DS_Store', '');

      final path = await adoptIosHome(legacy: legacy, shared: shared);

      expect(path, home());
      expect(read(join(home(), 'profiles', 'a.yaml')), 'proxies: []');
      expect(read(join(backup(), 'profiles', 'a.yaml')), 'proxies: []');
    },
  );

  test('a copy that fails leaves the old home in use', () async {
    put(legacy, 'profiles/a.yaml', 'proxies: []');
    put(legacy, 'locked.bin', 'secret');
    Process.runSync('chmod', ['000', join(legacy.path, 'locked.bin')]);

    final path = await adoptIosHome(legacy: legacy, shared: shared);

    expect(path, legacy.path);
    expect(read(join(legacy.path, 'profiles', 'a.yaml')), 'proxies: []');
    expect(Directory(join(shared.path, 'home.partial')).existsSync(), isFalse);
    expect(Directory(home()).existsSync(), isFalse);
    expect(Directory(backup()).existsSync(), isFalse);
  }, skip: _runsAsRoot ? 'root reads any file' : false);

  test('a partial copy left by a killed launch is redone', () async {
    put(legacy, 'profiles/a.yaml', 'proxies: []');
    put(legacy, 'database.sqlite', 'rows');
    put(shared, 'home.partial/profiles/a.yaml', 'prox');

    final path = await adoptIosHome(legacy: legacy, shared: shared);

    expect(path, home());
    expect(read(join(home(), 'profiles', 'a.yaml')), 'proxies: []');
    expect(read(join(home(), 'database.sqlite')), 'rows');
    expect(Directory(join(shared.path, 'home.partial')).existsSync(), isFalse);
  });

  test('an app group home that already holds data is kept', () async {
    put(shared, 'home/profiles/b.yaml', 'b');
    put(legacy, 'profiles/a.yaml', 'a');

    final path = await adoptIosHome(legacy: legacy, shared: shared);

    expect(path, home());
    expect(read(join(home(), 'profiles', 'b.yaml')), 'b');
    expect(File(join(home(), 'profiles', 'a.yaml')).existsSync(), isFalse);
    expect(read(join(legacy.path, 'profiles', 'a.yaml')), 'a');
  });

  test('an empty legacy home starts a fresh app group home', () async {
    final path = await adoptIosHome(legacy: legacy, shared: shared);

    expect(path, home());
    expect(File(join(home(), '.adopted')).existsSync(), isTrue);
    expect(Directory(backup()).existsSync(), isFalse);
  });

  test('a second adoption moves nothing', () async {
    put(legacy, 'profiles/a.yaml', 'a');
    await adoptIosHome(legacy: legacy, shared: shared);
    put(legacy, 'late.txt', 'late');

    final path = await adoptIosHome(legacy: legacy, shared: shared);

    expect(path, home());
    expect(read(join(legacy.path, 'late.txt')), 'late');
    expect(File(join(home(), 'late.txt')).existsSync(), isFalse);
  });

  test('the backup can be put back', () async {
    put(legacy, 'profiles/a.yaml', 'a');
    await adoptIosHome(legacy: legacy, shared: shared);
    put(shared, 'home/profiles/new.yaml', 'new');
    legacy.createSync();

    final path = await restoreIosHomeBackup(legacy: legacy, shared: shared);

    expect(path, legacy.path);
    expect(read(join(legacy.path, 'profiles', 'a.yaml')), 'a');
    expect(Directory(backup()).existsSync(), isFalse);
    expect(Directory(home()).existsSync(), isFalse);
    final aside = shared.listSync().whereType<Directory>().where(
      (it) => basename(it.path).startsWith('home.rolled-back-'),
    );
    expect(aside, hasLength(1));
    expect(read(join(aside.single.path, 'profiles', 'new.yaml')), 'new');
  });

  test('there is nothing to put back without a backup', () async {
    final path = await restoreIosHomeBackup(legacy: legacy, shared: shared);

    expect(path, isNull);
  });
}

final _runsAsRoot =
    Process.runSync('id', ['-u']).stdout.toString().trim() == '0';
