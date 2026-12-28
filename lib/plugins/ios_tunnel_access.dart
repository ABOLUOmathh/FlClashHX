import 'package:flutter/services.dart';

/// The socket the tunnel's core listens on and the token both sides prove.
typedef TunnelAccess = ({String socket, String token});

final class TunnelAccessException implements Exception {
  final String code;
  final String? message;

  const TunnelAccessException(this.code, [this.message]);

  @override
  String toString() => 'TunnelAccessException($code, $message)';
}

Future<TunnelAccess> readTunnelAccess(MethodChannel channel) async {
  final Map<String, String>? answer;
  try {
    answer = await channel.invokeMapMethod<String, String>('tunnelAccess');
  } on PlatformException catch (error) {
    throw TunnelAccessException(error.code, error.message);
  }
  final socket = answer?['socket'];
  final token = answer?['token'];
  if (socket == null || socket.isEmpty) {
    throw const TunnelAccessException('no_app_group');
  }
  if (token == null || token.isEmpty) {
    throw const TunnelAccessException('no_token');
  }
  return (socket: socket, token: token);
}
