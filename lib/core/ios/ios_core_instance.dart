import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/step_log.dart';
import 'package:fl_clash/core/lib.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/ios_host.dart';
import 'package:fl_clash/plugins/ios_tunnel.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';

import 'ios_core.dart';
import 'tunnel_snapshot.dart';

IosCore? _iosCore;

final iosTunnel = system.isIOS ? IosTunnel() : null;

IosCore? get iosCore {
  final tunnel = iosTunnel;
  if (tunnel == null) {
    return null;
  }
  return _iosCore ??= IosCore(
    app: CoreLib(),
    tunnel: () => CoreLib.host(TunnelHost()),
    status: tunnel.statuses,
    resumed: _resumes(),
    onApplied: (params) => _keepSnapshot(() async {
      final vpn = await globalState.container.read(vpnOptionsProvider.future);
      await TunnelSnapshot.save(
        await _snapshotFile(),
        apply: params,
        mtu: vpn.mtu,
        ipv6: vpn.ipv6,
      );
    }),
    onPatched: (patch) => _keepSnapshot(() async {
      await TunnelSnapshot.addPatch(await _snapshotFile(), patch);
    }),
    onSelected: (group, proxy) => _keepSnapshot(() async {
      await TunnelSnapshot.select(await _snapshotFile(), group, proxy);
    }),
    step: noteIosStart,
  );
}

Future<File> _snapshotFile() async =>
    tunnelSnapshotFile(await appPath.homeDirPath);

/// A snapshot that cannot be written fails only a start from Settings, never
/// the config the app just applied.
Future<void> _keepSnapshot(Future<void> Function() write) async {
  try {
    await write();
  } catch (error) {
    commonPrint.log(
      'tunnel snapshot not written: $error',
      logLevel: LogLevel.error,
    );
  }
}

final _resumeEvents = StreamController<void>.broadcast();
AppLifecycleListener? _resumeListener;

Stream<void> _resumes() {
  _resumeListener ??= AppLifecycleListener(
    onResume: () => _resumeEvents.add(null),
  );
  return _resumeEvents.stream;
}
