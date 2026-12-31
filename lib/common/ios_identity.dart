import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' show join;

import 'ios_system.dart';
import 'path.dart';

class IosIdentity {
  final String appGroup;
  final bool derived;
  final String tunnelBundle;

  const IosIdentity({
    required this.appGroup,
    required this.derived,
    required this.tunnelBundle,
  });

  factory IosIdentity.fromMap(Map<Object?, Object?> map) => IosIdentity(
    appGroup: map['appGroup'] as String? ?? '',
    derived: map['derived'] as bool? ?? true,
    tunnelBundle: map['tunnelBundle'] as String? ?? '',
  );
}

bool iosResignWarning(IosIdentity identity, {String? tunnelGroup}) =>
    identity.derived ||
    (tunnelGroup != null && tunnelGroup != identity.appGroup);

/// Only TrollStore's entitlement raises the system's 50 MiB.
bool? iosStrictTier(Map<String, Object?>? memory) {
  final limit = memory?['limit_mib'];
  return limit is num ? limit < 100 : null;
}

Future<Map<String, Object?>?> iosRecord(String name) async {
  try {
    final home = await appPath.homeDirPath;
    final text = await File(join(home, 'ios', '$name.json')).readAsString();
    return switch (jsonDecode(text)) {
      final Map<String, Object?> record => record,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

Future<String?> checkIosIdentity(void Function(String step) note) async {
  final identity = await iosSystem?.appIdentity();
  if (identity == null) return null;
  final tunnelGroup = (await iosRecord('identity'))?['app_group'] as String?;
  note(
    'app identity group=${identity.appGroup} derived=${identity.derived} '
    'tunnel=${identity.tunnelBundle} tunnelGroup=${tunnelGroup ?? 'none'}',
  );
  return iosResignWarning(identity, tunnelGroup: tunnelGroup)
      ? identity.appGroup
      : null;
}
