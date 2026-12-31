import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:path/path.dart' show join;

import 'ios_system.dart';
import 'path.dart';

class IosIdentity {
  final String appGroup;
  final bool derived;
  final String tunnelBundle;

  /// Read from the tunnel's own signature; null when it could not be read.
  final String? tunnelGroup;

  const IosIdentity({
    required this.appGroup,
    required this.derived,
    required this.tunnelBundle,
    this.tunnelGroup,
  });

  factory IosIdentity.fromMap(Map<Object?, Object?> map) => IosIdentity(
    appGroup: map['appGroup'] as String? ?? '',
    derived: map['derived'] as bool? ?? true,
    tunnelBundle: map['tunnelBundle'] as String? ?? '',
    tunnelGroup: map['tunnelGroup'] as String?,
  );
}

bool iosResignWarning(IosIdentity identity) =>
    identity.derived ||
    (identity.tunnelGroup != null && identity.tunnelGroup != identity.appGroup);

String iosResignText(AppLocalizations l10n, IosIdentity identity) =>
    switch (identity.tunnelGroup) {
      final tunnel? when !identity.derived && tunnel != identity.appGroup =>
        l10n.iosGroupMismatch(identity.appGroup, tunnel),
      _ => l10n.iosResignWarning(identity.appGroup),
    };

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

Future<IosIdentity?> checkIosIdentity(void Function(String step) note) async {
  final identity = await iosSystem?.appIdentity();
  if (identity == null) return null;
  note(
    'app identity group=${identity.appGroup} derived=${identity.derived} '
    'tunnel=${identity.tunnelBundle} '
    'tunnelGroup=${identity.tunnelGroup ?? 'none'}',
  );
  return iosResignWarning(identity) ? identity : null;
}
