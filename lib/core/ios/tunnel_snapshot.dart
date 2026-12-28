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
  final List<JsonMap> patches;

  const TunnelSnapshot({
    required this.revision,
    required this.apply,
    required this.mtu,
    required this.ipv6,
    this.patches = const [],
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
            patches: switch (json['patches']) {
              final List<Object?> list => [
                for (final patch in list)
                  if (patch is Map<String, Object?>) patch,
              ],
              _ => const [],
            },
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
    return _write(
      file,
      TunnelSnapshot(
        revision: (last?.revision ?? 0) + 1,
        apply: apply,
        mtu: mtu > 0 ? mtu : _defaultMtu,
        ipv6: ipv6,
      ),
    );
  }

  /// A patch the running config took, replayed by the tunnel after the config.
  static Future<TunnelSnapshot?> addPatch(File file, JsonMap patch) async {
    final last = await read(file);
    if (last == null) {
      return null;
    }
    return _write(
      file,
      TunnelSnapshot(
        revision: last.revision + 1,
        apply: last.apply,
        mtu: last.mtu,
        ipv6: last.ipv6,
        patches: [...last.patches, patch],
      ),
    );
  }

  /// A node picked while running, which a start from Settings keeps.
  static Future<TunnelSnapshot?> select(
    File file,
    String group,
    String proxy,
  ) async {
    final last = await read(file);
    if (last == null) {
      return null;
    }
    return _write(
      file,
      TunnelSnapshot(
        revision: last.revision,
        apply: _withSelection(last.apply, group, proxy),
        mtu: last.mtu,
        ipv6: last.ipv6,
        patches: last.patches,
      ),
    );
  }

  static JsonMap _withSelection(JsonMap apply, String group, String proxy) {
    final source = apply['source'];
    if (source is! Map<String, Object?>) {
      return apply;
    }
    return {
      ...apply,
      'source': {
        for (final MapEntry(:key, :value) in source.entries)
          key: value is Map<String, Object?>
              ? {
                  ...value,
                  'selection': {
                    ...?switch (value['selection']) {
                      final Map<String, Object?> picked => picked,
                      _ => null,
                    },
                    group: proxy,
                  },
                }
              : value,
      },
    };
  }

  static Future<TunnelSnapshot> _write(File file, TunnelSnapshot next) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(next._toJson()), flush: true);
    await temporary.rename(file.path);
    return next;
  }

  JsonMap _toJson() => {
    'version': _version,
    'revision': revision,
    'apply': apply,
    'tun': {'mtu': mtu, 'ipv6': ipv6},
    'patches': patches,
  };
}
