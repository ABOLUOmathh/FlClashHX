import 'dart:async';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/plugins/ios_tunnel.dart';

import 'api/errors.dart';
import 'desktop/launch_policy.dart';
import 'desktop/model.dart';
import 'network_error.dart';

String? coreLaunchBlockedMessage(
  Object error,
  AppLocalizations appLocalizations,
) {
  if (!isPolicyBlockedLaunch(error)) {
    return null;
  }
  return switch (smartAppControlStateReader()) {
    SmartAppControlState.on || SmartAppControlState.evaluation =>
      appLocalizations.coreBlockedBySmartAppControlTip,
    _ => appLocalizations.coreBlockedByPolicyTip(launchOsError(error)!),
  };
}

Object _displayError(Object error) => switch (error) {
  DesktopCoreFailure(
    cause: final cause? && (CoreMethodException() || TimeoutException()),
  ) =>
    cause,
  _ => error,
};

String userFacingErrorMessage(
  Object error,
  AppLocalizations appLocalizations,
) => _message(_displayError(error), appLocalizations);

String _message(Object error, AppLocalizations appLocalizations) {
  return networkErrorMessage(error, appLocalizations) ??
      coreLaunchBlockedMessage(error, appLocalizations) ??
      switch (error) {
        IosTunnelException(permissionDenied: true) =>
          appLocalizations.iosTunnelPermissionDenied,
        IosTunnelException(code: 'home_not_shared') =>
          appLocalizations.iosTunnelHomeNotShared,
        IosTunnelException(code: 'timeout') =>
          appLocalizations.iosTunnelStartFailed(appLocalizations.timeout),
        IosTunnelException(code: 'stop_failed', :final message) =>
          appLocalizations.iosTunnelStopFailed(message ?? 'stop_failed'),
        IosTunnelException(code: 'save_failed', :final message) =>
          appLocalizations.iosTunnelSaveFailed(message ?? 'save_failed'),
        IosTunnelException(:final code) when code.startsWith('tunnel_') =>
          _tunnelLeft(code, appLocalizations),
        IosTunnelException(:final code, :final message) =>
          appLocalizations.iosTunnelStartFailed(message ?? code),
        AgeSecretKeyRequiredException() =>
          appLocalizations.ageSecretKeyRequiredTip,
        ReleaseNotVerifiedException() => appLocalizations.updateNotVerified,
        SystemDownloadException() => appLocalizations.updateDownloadFailed,
        CoreMethodException(code: 'rule_set_empty') =>
          appLocalizations.ruleSetEmptyTip,
        CoreMethodException(code: 'rule_set_invalid') =>
          appLocalizations.ruleSetInvalidTip,
        CoreMethodException(isCoreUnavailable: true) =>
          appLocalizations.coreUnavailableTip,
        CoreMethodException(:final message) => message,
        TimeoutException() => appLocalizations.coreUnavailableTip,
        _ => error.toString(),
      };
}

/// Why the tunnel extension gave up its start, by the code it left behind.
String _tunnelLeft(String code, AppLocalizations appLocalizations) =>
    switch (code) {
      'tunnel_no_snapshot' => appLocalizations.iosTunnelNoSnapshot,
      'tunnel_core_start' ||
      'tunnel_core_open' ||
      'tunnel_fd' => appLocalizations.iosTunnelCoreFailed,
      'tunnel_apply' => appLocalizations.iosTunnelApplyFailed,
      'tunnel_network' => appLocalizations.iosTunnelNetworkFailed,
      'tunnel_listen' => appLocalizations.iosTunnelListenFailed,
      _ => appLocalizations.iosTunnelStopped,
    };

String coreStopReason(Object error, AppLocalizations appLocalizations) {
  final cause = _displayError(error);
  final reason = _message(cause, appLocalizations);
  final code = switch (cause) {
    CoreMethodException(:final code) => code,
    TimeoutException() => 'timeout',
    _ => null,
  };
  return code == null ? reason : '$reason [$code]';
}

String coreSessionLostMessage(
  Object? cause,
  AppLocalizations appLocalizations, {
  String? code,
}) {
  final reason = switch (cause) {
    null => '',
    _ when code != null => userFacingErrorMessage(cause, appLocalizations),
    CoreMethodException(
      details: final StateError original,
      code: final category,
    ) =>
      '$original [$category]',
    _ => coreStopReason(cause, appLocalizations),
  };
  final message = reason.isEmpty
      ? appLocalizations.coreStoppedDesc
      : appLocalizations.coreStoppedWithReason(reason);
  return code == null ? message : '$message [$code]';
}
