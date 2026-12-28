import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/models/models.dart';

import 'mitm_trust.dart';

String mitmMobileConfigIdentifier(MitmCertificate ca) =>
    'io.github.aboluomathh.flclashhx.mitm.${mitmSha256Hex(ca).substring(0, 16)}';

String _uuid(String hex) =>
    '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
    '${hex.substring(16, 20)}-${hex.substring(20, 32)}';

String _escape(String text) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(text);

/// iOS installs a CA from a configuration profile that Safari, Mail or AirDrop
/// hands over; its UUIDs come from the fingerprint, so a repeat install
/// replaces the profile instead of adding a second.
Uint8List mitmMobileConfig(MitmCertificate ca) {
  final hex = mitmSha256Hex(ca);
  final identifier = mitmMobileConfigIdentifier(ca);
  final name = _escape(ca.subject);
  return utf8.encode('''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>PayloadContent</key>
<array>
<dict>
<key>PayloadCertificateFileName</key>
<string>$name.cer</string>
<key>PayloadContent</key>
<data>${base64.encode(mitmCertificateDer(ca))}</data>
<key>PayloadDisplayName</key>
<string>$name</string>
<key>PayloadIdentifier</key>
<string>$identifier.root</string>
<key>PayloadType</key>
<string>com.apple.security.root</string>
<key>PayloadUUID</key>
<string>${_uuid(hex.substring(32))}</string>
<key>PayloadVersion</key>
<integer>1</integer>
</dict>
</array>
<key>PayloadDisplayName</key>
<string>$name</string>
<key>PayloadIdentifier</key>
<string>$identifier</string>
<key>PayloadRemovalDisallowed</key>
<false/>
<key>PayloadType</key>
<string>Configuration</string>
<key>PayloadUUID</key>
<string>${_uuid(hex)}</string>
<key>PayloadVersion</key>
<integer>1</integer>
</dict>
</plist>
''');
}

/// Serves a profile on the loopback address until Safari has fetched it once
/// or [lifetime] has passed.
class MitmProfileServer {
  MitmProfileServer._(this._server, this._profile, Duration lifetime)
    : uri = Uri(
        scheme: 'http',
        host: _server.address.address,
        port: _server.port,
        path: _path,
      ) {
    _timer = Timer(lifetime, close);
    _server.listen(_answer, onDone: _closed.complete);
  }

  static Future<MitmProfileServer> start(
    Uint8List profile, {
    Duration lifetime = const Duration(minutes: 2),
  }) async => MitmProfileServer._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    profile,
    lifetime,
  );

  static const _path = '/FlClashHX-CA.mobileconfig';

  final Uri uri;
  final HttpServer _server;
  final Uint8List _profile;
  late final Timer _timer;
  final _closed = Completer<void>();

  Future<void> get done => _closed.future;

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    if (request.method != 'GET' || request.uri.path != _path) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    response.headers
      ..contentType = ContentType('application', 'x-apple-aspen-config')
      ..contentLength = _profile.length;
    response.add(_profile);
    await response.close();
    await close();
  }

  Future<void> close() async {
    _timer.cancel();
    await _server.close(force: true);
  }
}
