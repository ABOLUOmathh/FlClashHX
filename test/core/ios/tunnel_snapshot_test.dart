import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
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

  test('the snapshot keeps the mitm section the tunnel starts with', () async {
    const mitm = {
      'enable': true,
      'modules': [
        {'name': 'check', 'text': '[Script]'},
        {'name': 'off', 'path': 'mitm/2.txt', 'enabled': false},
      ],
    };
    final apply = configApplyParams(
      profile: const ComposeProfile(
        Recipe(
          source: 'profiles/1.yaml',
          patch: [
            PatchEntry.replace(['mitm'], mitm),
          ],
        ),
      ),
      selection: const {},
      options: const CoreOptionsArg(testUrl: ''),
      host: const HostSettings(
        externalController: '',
        secret: '',
        externalControllerCors: ControllerCorsArg(
          allowOrigins: [],
          allowPrivateNetwork: false,
        ),
        hostCredential: '',
      ),
      tailscaleInbound: const {},
    );
    await TunnelSnapshot.save(file, apply: apply, mtu: 1500, ipv6: false);

    final read = await TunnelSnapshot.read(file);
    final source = read?.apply['source'] as Map<String, Object?>;
    final recipe = (source['compose'] as Map<String, Object?>)['compose'];
    final patch = (recipe as Map<String, Object?>)['patch'] as List<Object?>;

    expect(patch, [
      {'op': 'replace', 'path': '/mitm', 'value': mitm},
    ]);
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

  group('tunnel settings', () {
    TunnelSnapshot snapshot({int mtu = 1500, bool ipv6 = false}) =>
        TunnelSnapshot(
          revision: 1,
          apply: const {'source': 'b'},
          mtu: mtu,
          ipv6: ipv6,
        );
    const running = {
      'revision': 1,
      'tun': {'mtu': 1500, 'ipv6': false},
    };

    test('a changed mtu asks for a reconnect', () {
      expect(
        tunnelSettingsChanged(running: running, snapshot: snapshot(mtu: 1400)),
        isTrue,
      );
      expect(
        tunnelSettingsChanged(running: running, snapshot: snapshot(ipv6: true)),
        isTrue,
      );
    });

    test('a changed rule set asks nothing', () {
      expect(
        tunnelSettingsChanged(running: running, snapshot: snapshot()),
        isFalse,
      );
    });

    test('no running record asks nothing', () {
      expect(
        tunnelSettingsChanged(running: const {}, snapshot: snapshot(mtu: 1400)),
        isFalse,
      );
    });

    test('new tunnel settings reach the snapshot', () async {
      await TunnelSnapshot.save(
        file,
        apply: const {'source': 'a'},
        mtu: 1500,
        ipv6: false,
      );

      final same = await TunnelSnapshot.retune(file, mtu: 1500, ipv6: false);
      final next = await TunnelSnapshot.retune(file, mtu: 1400, ipv6: true);

      expect(same?.revision, 1);
      final read = await TunnelSnapshot.read(file);
      expect(next?.revision, 2);
      expect((read?.mtu, read?.ipv6), (1400, true));
      expect(read?.apply, {'source': 'a'});
    });

    test('the record the tunnel left is read back, or nothing', () async {
      expect(await readTunnelRunning(home.path), isEmpty);
      File(join(home.path, 'ios', 'running.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(running));
      expect(await readTunnelRunning(home.path), running);
    });
  });

  test('a second patch of the same keys replaces the first', () async {
    await TunnelSnapshot.save(
      file,
      apply: const {'source': 'a'},
      mtu: 1500,
      ipv6: false,
    );

    await TunnelSnapshot.addPatch(file, const {'mode': 'rule'});
    await TunnelSnapshot.addPatch(file, const {'mode': 'global'});

    expect((await TunnelSnapshot.read(file))?.patches, [
      {'mode': 'global'},
    ]);
  });

  test('patches of different keys are both kept', () async {
    await TunnelSnapshot.save(
      file,
      apply: const {'source': 'a'},
      mtu: 1500,
      ipv6: false,
    );

    await TunnelSnapshot.addPatch(file, const {'mode': 'rule'});
    await TunnelSnapshot.addPatch(file, const {
      'mode': 'rule',
      'allowLan': true,
    });
    await TunnelSnapshot.addPatch(file, const {'logLevel': 'info'});

    expect((await TunnelSnapshot.read(file))?.patches, [
      {'mode': 'rule'},
      {'mode': 'rule', 'allowLan': true},
      {'logLevel': 'info'},
    ]);
  });
}
