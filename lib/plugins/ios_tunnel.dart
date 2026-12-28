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

/// The app's VPN in NETunnelProviderManager; [statuses] opens with the current.
final class IosTunnel {
  final MethodChannel _methods;
  final EventChannel _events;

  const IosTunnel({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('$packageName/tunnel'),
      _events = events ?? const EventChannel('$packageName/tunnel/status');

  Future<void> start() => _invoke('start');

  Future<void> stop() => _invoke('stop');

  Future<TunnelStatus> status() async =>
      tunnelStatusOf(await _invoke<String>('status'));

  Stream<TunnelStatus> get statuses =>
      _events.receiveBroadcastStream().map(tunnelStatusOf);

  Future<T?> _invoke<T>(String method) async {
    try {
      return await _methods.invokeMethod<T>(method);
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
