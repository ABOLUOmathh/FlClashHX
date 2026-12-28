import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/mitm_profile.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

const _pem = '''-----BEGIN CERTIFICATE-----
MIIBxjCCAW2gAwIBAgIUE7mKNCkR6iuATGzZPqCqjJNFbKswCgYIKoZIzj0EAwIw
MDEQMA4GA1UECgwHRmxDbGFzaDEcMBoGA1UEAwwTRmxDbGFzaCBDQSBURVNUMDAw
MTAgFw0yNjEwMjQxNjUzMTRaGA8yMTI2MDkzMDE2NTMxNFowMDEQMA4GA1UECgwH
RmxDbGFzaDEcMBoGA1UEAwwTRmxDbGFzaCBDQSBURVNUMDAwMTBZMBMGByqGSM49
AgEGCCqGSM49AwEHA0IABNn15sIzPbxvIn77jfHEL4v74KwWE39G7UhONuQavnNQ
Z8ozH+LJNXhfZ6E990ijPShyDUPcbGz8IUs0FkW46qWjYzBhMB0GA1UdDgQWBBTB
xMV0LGSPvHhH2n4Mg4I8o7ZSYjAfBgNVHSMEGDAWgBTBxMV0LGSPvHhH2n4Mg4I8
o7ZSYjAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIBBjAKBggqhkjOPQQD
AgNHADBEAiBjQdoVkwyA4Zdcrh1gSvx2PDQO6AxrH90fxTt4ZvNEIAIgBg80krDn
billN9o10i2kxHN/yZkuSW4xpVUtd6kxP2s=
-----END CERTIFICATE-----
''';

final _ca = MitmCertificate(
  pem: _pem,
  fingerprint:
      '56:84:B9:9A:4C:8E:9C:B4:F3:63:94:25:A5:D2:B6:1C:'
      '2D:4B:05:C6:53:15:36:26:8B:AC:4A:2F:D7:37:8D:17',
  subject: 'FlClash CA <TEST&0001>',
  notBefore: DateTime.utc(2026, 10, 24),
  notAfter: DateTime.utc(2126, 9, 30),
);

final _uuid = RegExp(
  r'^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$',
);

Map<String, XmlElement> _dict(XmlElement dict) {
  final children = dict.childElements.toList();
  return {
    for (var index = 0; index < children.length; index += 2)
      children[index].innerText: children[index + 1],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? bindingOverrides;
  setUp(() {
    bindingOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDown(() => HttpOverrides.global = bindingOverrides);
  test('a profile holds the CA as a root certificate payload', () {
    final plist = XmlDocument.parse(utf8.decode(mitmMobileConfig(_ca)));
    final profile = _dict(plist.rootElement.childElements.single);
    final payload = _dict(profile['PayloadContent']!.childElements.single);

    expect(profile['PayloadType']!.innerText, 'Configuration');
    expect(profile['PayloadDisplayName']!.innerText, _ca.subject);
    expect(payload['PayloadType']!.innerText, 'com.apple.security.root');
    expect(
      base64.decode(payload['PayloadContent']!.innerText),
      mitmCertificateDer(_ca),
    );
    expect(profile['PayloadUUID']!.innerText, matches(_uuid));
    expect(payload['PayloadUUID']!.innerText, matches(_uuid));
    expect(
      profile['PayloadUUID']!.innerText,
      isNot(payload['PayloadUUID']!.innerText),
    );
  });

  test('the same CA always makes the same profile, another CA another', () {
    final renewed = _ca.copyWith(
      fingerprint: '01:${_ca.fingerprint.substring(3)}',
    );

    expect(mitmMobileConfig(_ca), mitmMobileConfig(_ca));
    expect(
      mitmMobileConfigIdentifier(renewed),
      isNot(mitmMobileConfigIdentifier(_ca)),
    );
  });

  group('the profile server', () {
    Future<HttpClientResponse> get(Uri uri) async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      return (await client.getUrl(uri)).close();
    }

    test('hands the profile to Safari on this device only, once', () async {
      final profile = mitmMobileConfig(_ca);
      final server = await MitmProfileServer.start(profile);

      expect(server.uri.host, '127.0.0.1');
      expect(server.uri.path, endsWith('.mobileconfig'));
      final response = await get(server.uri);
      expect(response.statusCode, HttpStatus.ok);
      expect(
        response.headers.contentType?.mimeType,
        'application/x-apple-aspen-config',
      );
      expect(await response.expand((chunk) => chunk).toList(), profile);
      await server.done;
      await expectLater(get(server.uri), throwsA(isA<SocketException>()));
    });

    test('answers any other path with nothing', () async {
      final server = await MitmProfileServer.start(mitmMobileConfig(_ca));
      addTearDown(server.close);

      final response = await get(server.uri.replace(path: '/favicon.ico'));
      await response.drain<void>();

      expect(response.statusCode, HttpStatus.notFound);
    });

    test('stops on its own when nobody comes for the profile', () async {
      final server = await MitmProfileServer.start(
        mitmMobileConfig(_ca),
        lifetime: const Duration(milliseconds: 50),
      );

      await server.done.timeout(const Duration(seconds: 5));
    });
  });
}
