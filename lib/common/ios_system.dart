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

  Future<void> holdBackground(Duration duration) =>
      _channel.invokeMethod('holdBackground', {'seconds': duration.inSeconds});
}

final iosSystem = system.isIOS ? IosSystem() : null;
