import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/ios/tunnel_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

void main() {
  late Directory home;
  late File file;

  setUp(() {
    home = Directory.systemTemp.createTempSync('tunnel_snapshot_');
    file = tunnelSnapshotFile(home.path);
  });

  tearDown(() => home.deleteSync(recursive: true));

  test('the snapshot sits where the tunnel looks for it', () {
    expect(file.path, join(home.path, 'ios', 'tunnel.json'));
  });

  test('a snapshot written is read back with the next revision', () async {
    final first = await TunnelSnapshot.save(
      file,
      apply: const {'source': 'a'},
      mtu: 1500,
      ipv6: true,
    );
    final second = await TunnelSnapshot.save(
      file,
      apply: const {'source': 'b'},
      mtu: 1500,
      ipv6: true,
    );

    final read = await TunnelSnapshot.read(file);

    expect(first.revision, 1);
    expect(second.revision, 2);
    expect(read?.revision, 2);
    expect(read?.apply, {'source': 'b'});
    expect(read?.mtu, 1500);
    expect(read?.ipv6, isTrue);
    expect(jsonDecode(file.readAsStringSync()), {
      'version': 1,
      'revision': 2,
      'apply': {'source': 'b'},
      'tun': {'mtu': 1500, 'ipv6': true},
      'patches': [],
    });
  });

  test('a patch after the config is carried to the next start', () async {
    await TunnelSnapshot.save(file, apply: const {}, mtu: 1500, ipv6: false);

    final patched = await TunnelSnapshot.addPatch(file, const {
      'allowLan': false,
    });
    await TunnelSnapshot.addPatch(file, const {'mode': 'rule'});

    expect(patched?.revision, 2);
    final read = await TunnelSnapshot.read(file);
    expect(read?.revision, 3);
    expect(read?.patches, [
      {'allowLan': false},
      {'mode': 'rule'},
    ]);
  });

  test('a new config drops the patches made to the last one', () async {
    await TunnelSnapshot.save(file, apply: const {}, mtu: 1500, ipv6: false);
    await TunnelSnapshot.addPatch(file, const {'allowLan': false});

    await TunnelSnapshot.save(file, apply: const {}, mtu: 1500, ipv6: false);

    expect((await TunnelSnapshot.read(file))?.patches, isEmpty);
  });

  test('a patch with no config written keeps no snapshot', () async {
    expect(await TunnelSnapshot.addPatch(file, const {'mode': 'rule'}), isNull);
    expect(file.existsSync(), isFalse);
  });

  test('an mtu left at zero is written as the tunnel default', () async {
    final saved = await TunnelSnapshot.save(
      file,
      apply: const {},
      mtu: 0,
      ipv6: false,
    );

    expect(saved.mtu, 9000);
    expect((await TunnelSnapshot.read(file))?.mtu, 9000);
  });

  test('a snapshot of an unknown version is not read', () async {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'version': 2,
          'revision': 3,
          'apply': {},
          'tun': {'mtu': 1500, 'ipv6': false},
        }),
      );

    expect(await TunnelSnapshot.read(file), isNull);
  });

  test('no snapshot or a broken one reads as none', () async {
    expect(await TunnelSnapshot.read(file), isNull);
    file
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version":1,');
    expect(await TunnelSnapshot.read(file), isNull);
  });

  test('a half written snapshot leaves the last one', () async {
    await TunnelSnapshot.save(
      file,
      apply: const {'source': 'a'},
      mtu: 1500,
      ipv6: false,
    );
    final before = file.readAsStringSync();
    Directory('${file.path}.tmp').createSync();

    await expectLater(
      TunnelSnapshot.save(
        file,
        apply: const {'source': 'b'},
        mtu: 1500,
        ipv6: false,
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect(file.readAsStringSync(), before);
  });

  test('a node picked while running is carried to the next start', () async {
    await TunnelSnapshot.save(
      file,
      apply: const {
        'source': {
          'file': {
            'path': 'p',
            'selection': {'G': 'a'},
          },
        },
      },
      mtu: 1500,
      ipv6: false,
    );

    final picked = await TunnelSnapshot.select(file, 'G', 'b');
    await TunnelSnapshot.select(file, 'H', 'c');

    final read = await TunnelSnapshot.read(file);
    expect(picked?.revision, 1);
    expect(read?.revision, 1);
    expect(read?.apply, {
      'source': {
        'file': {
          'path': 'p',
          'selection': {'G': 'b', 'H': 'c'},
        },
      },
    });
  });

  test('a pick with no config written keeps no snapshot', () async {
    expect(await TunnelSnapshot.select(file, 'G', 'b'), isNull);
    expect(file.existsSync(), isFalse);
  });
}
