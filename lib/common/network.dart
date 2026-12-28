import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:native/native.dart' show NetworkState;

typedef NetworkInterfaceLister =
    Future<List<NetworkInterface>> Function({bool includeLoopback});

@visibleForTesting
NetworkInterfaceLister listNetworkInterfaces =
    ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);

Uri? httpUri(String text) {
  final uri = Uri.tryParse(text);
  return uri != null &&
          (uri.isScheme('http') || uri.isScheme('https')) &&
          uri.host.isNotEmpty
      ? uri
      : null;
}

extension NetworkInterfaceExt on NetworkInterface {
  bool get isWifi {
    final nameLowCase = name.toLowerCase();
    if (nameLowCase.contains('wlan') ||
        nameLowCase.contains('wi-fi') ||
        nameLowCase == 'en0' ||
        nameLowCase == 'eth0') {
      return true;
    }

    return false;
  }

  bool get includesIPv4 {
    return addresses.any((addr) => addr.isIPv4);
  }
}

extension InternetAddressExt on InternetAddress {
  bool get isIPv4 {
    return type == InternetAddressType.IPv4;
  }
}

Future<List<NetworkInterface>> _interfaces() async {
  try {
    return await listNetworkInterfaces(includeLoopback: false);
  } catch (_) {
    return [];
  }
}

/// iOS has no network watch until its VPN extension: read on each return.
Stream<NetworkState> networkStatesOnResume(Stream<void> resumes) async* {
  Future<NetworkState> read() async => NetworkState(
    wifi: (await _interfaces()).any((i) => i.isWifi && i.includesIPv4),
    vpn: false,
  );
  yield await read();
  await for (final _ in resumes) {
    yield await read();
  }
}

Future<String?> getLocalIpAddress() async {
  final List<NetworkInterface> interfaces = await _interfaces()
    ..sort((a, b) {
      if (a.isWifi && !b.isWifi) return -1;
      if (!a.isWifi && b.isWifi) return 1;
      if (a.includesIPv4 && !b.includesIPv4) return -1;
      if (!a.includesIPv4 && b.includesIPv4) return 1;
      return 0;
    });
  for (final interface in interfaces) {
    final addresses = interface.addresses;
    if (addresses.isEmpty) {
      continue;
    }
    addresses.sort((a, b) {
      if (a.isIPv4 && !b.isIPv4) return -1;
      if (!a.isIPv4 && b.isIPv4) return 1;
      return 0;
    });
    return addresses.first.address;
  }
  return '';
}
