import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/host.dart';
import 'package:fl_clash/core/ios/unix_frame_channel.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';

import 'ios_tunnel_access.dart';

final class IosHost implements CoreHost {
  static const _channel = MethodChannel('$packageName/ios');

  @override
  final SessionFrameChannel frames = FfiFrameChannel();

  @override
  bool get startsVpn => false;

  @override
  Future<String> init() async =>
      await _channel.invokeMethod<String>('init') ?? '';

  @override
  Future<String> syncState(SharedState state) async => '';
}

final class TunnelHost implements CoreHost {
  @override
  final SessionFrameChannel frames = UnixFrameChannel(
    access: () => readTunnelAccess(IosHost._channel),
  );

  @override
  bool get startsVpn => true;

  @override
  Future<String> init() async => '';

  @override
  Future<String> syncState(SharedState state) async => '';
}
