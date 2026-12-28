import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/dto.dart';
import 'package:path/path.dart';

const _version = 1;
const _defaultMtu = 9000;

File tunnelSnapshotFile(String home) => File(join(home, 'ios', 'tunnel.json'));

/// What the tunnel loads when it starts without the app; [revision] tells which.
final class TunnelSnapshot {
  final int revision;
  final JsonMap apply;
  final int mtu;
  final bool ipv6;

  const TunnelSnapshot({
    required this.revision,
    required this.apply,
    required this.mtu,
    required this.ipv6,
  });

  static Future<TunnelSnapshot?> read(File file) async {
    try {
      final json = jsonDecode(await file.readAsString());
      return switch (json) {
        {
          'version': _version,
          'revision': final int revision,
          'apply': final Map<String, Object?> apply,
          'tun': {'mtu': final int mtu, 'ipv6': final bool ipv6},
        } =>
          TunnelSnapshot(
            revision: revision,
            apply: apply,
            mtu: mtu,
            ipv6: ipv6,
          ),
        _ => null,
      };
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// The next revision, renamed into place so the tunnel never reads half.
  static Future<TunnelSnapshot> save(
    File file, {
    required JsonMap apply,
    required int mtu,
    required bool ipv6,
  }) async {
    final last = await read(file);
    final snapshot = TunnelSnapshot(
      revision: (last?.revision ?? 0) + 1,
      apply: apply,
      mtu: mtu > 0 ? mtu : _defaultMtu,
      ipv6: ipv6,
    );
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(snapshot._toJson()), flush: true);
    await temporary.rename(file.path);
    return snapshot;
  }

  JsonMap _toJson() => {
    'version': _version,
    'revision': revision,
    'apply': apply,
    'tun': {'mtu': mtu, 'ipv6': ipv6},
  };
}
