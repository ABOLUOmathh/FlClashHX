import 'dart:async';

import 'package:flutter/services.dart';

import 'constant.dart';
import 'ios_identity.dart';
import 'network.dart';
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

  Future<IosIdentity?> appIdentity() async {
    final map = await _channel.invokeMethod<Map<Object?, Object?>>(
      'appIdentity',
    );
    return map == null ? null : IosIdentity.fromMap(map);
  }

  /// The commit CI stamped into the build; null in a local build.
  Future<String?> commit() => _channel.invokeMethod<String>('commit');

  /// Whether the user lets the tunnel post its scripts' notifications.
  Future<bool> requestNotifications() async =>
      await _channel.invokeMethod<bool>('requestNotifications') ?? false;

  /// Also hands over the tap that launched the app.
  void watchScriptLinks(void Function(String url) open) {
    Future<void> take() async {
      final link = httpUri(
        await _channel.invokeMethod<String>('takeScriptLink') ?? '',
      );
      if (link != null) {
        open(link.toString());
      }
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'scriptLinkTapped') {
        await take();
      }
    });
    unawaited(take());
  }

  Future<void> holdBackground(Duration duration) =>
      _channel.invokeMethod('holdBackground', {'seconds': duration.inSeconds});
}

final iosSystem = system.isIOS ? IosSystem() : null;
