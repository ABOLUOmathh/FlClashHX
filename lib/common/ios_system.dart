import 'package:flutter/services.dart';

import 'constant.dart';
import 'system.dart';

final class IosSystem {
  static const _channel = MethodChannel('$packageName/ios');

  Future<bool> mitmTrusted(String leaf, String ca, String host) async =>
      await _channel.invokeMethod<bool>('mitmTrusted', {
        'leaf': leaf,
        'ca': ca,
        'host': host,
      }) ??
      false;

  /// Null when the app was signed without its app group.
  Future<String?> appGroupPath() =>
      _channel.invokeMethod<String>('appGroupPath');

  /// The commit CI stamped into the build; null in a local build.
  Future<String?> commit() => _channel.invokeMethod<String>('commit');

  /// Whether the user lets the tunnel post its scripts' notifications.
  Future<bool> requestNotifications() async =>
      await _channel.invokeMethod<bool>('requestNotifications') ?? false;

  Future<void> holdBackground(Duration duration) =>
      _channel.invokeMethod('holdBackground', {'seconds': duration.inSeconds});
}

final iosSystem = system.isIOS ? IosSystem() : null;
