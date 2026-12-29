import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/ios/tunnel_status.dart';
import 'package:flutter/services.dart';

final class IosTunnelException implements Exception {
  final String code;
  final String? message;

  const IosTunnelException(this.code, [this.message]);

  bool get permissionDenied => code == 'permission_denied';

  @override
  String toString() => 'IosTunnelException($code, $message)';
}

/// The app's VPN; its status is watched once and replayed to each listener.
class IosTunnel {
  final MethodChannel _methods;
  final EventChannel _events;
  final StreamController<TunnelStatus> _changes =
      StreamController<TunnelStatus>.broadcast();
  StreamSubscription<TunnelStatus>? _system;
  TunnelStatus? _latest;

  IosTunnel({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('$packageName/tunnel'),
      _events = events ?? const EventChannel('$packageName/tunnel/status');

  /// What each step of the start took, as the system's calls answered.
  /// [onDemand] lets the system bring the VPN back on its own after it ends.
  Future<String> start({bool onDemand = false}) async =>
      await _invoke<String>('start', {'onDemand': onDemand}) ?? '';

  Future<void> setOnDemand(bool on) => _invoke('setOnDemand', {'on': on});

  Future<void> stop() => _invoke('stop');

  Future<TunnelStatus> status() async =>
      tunnelStatusOf(await _invoke<String>('status'));

  late final Stream<TunnelStatus> statuses = Stream.multi((listener) {
    if (_latest case final latest?) {
      listener.add(latest);
    }
    final changes = _changes.stream.listen(
      listener.add,
      onError: listener.addError,
      onDone: listener.close,
    );
    listener.onCancel = changes.cancel;
    _system ??= _events
        .receiveBroadcastStream()
        .map(tunnelStatusOf)
        .listen(
          (status) => _changes.add(_latest = status),
          onError: _changes.addError,
          onDone: _changes.close,
        );
  }, isBroadcast: true);

  Future<void> close() async {
    await _system?.cancel();
    _system = null;
    await _changes.close();
  }

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _methods.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw IosTunnelException(error.code, error.message);
    }
  }
}

TunnelStatus tunnelStatusOf(Object? status) => switch (status) {
  'connected' => TunnelStatus.connected,
  'connecting' || 'reasserting' => TunnelStatus.connecting,
  'disconnecting' => TunnelStatus.disconnecting,
  _ => TunnelStatus.disconnected,
};
