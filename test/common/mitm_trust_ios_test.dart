import 'dart:io';

import 'package:fl_clash/common/mitm_profile.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/common/mitm_trust_ios.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/mitm_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? bindingOverrides;
  setUp(() {
    bindingOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDown(() => HttpOverrides.global = bindingOverrides);
  final ca = testMitmCertificate.copyWith(
    fingerprint:
        '56:84:B9:9A:4C:8E:9C:B4:F3:63:94:25:A5:D2:B6:1C:'
        '2D:4B:05:C6:53:15:36:26:8B:AC:4A:2F:D7:37:8D:17',
  );

  late List<(String, String, String)> verified;
  late bool trusted;
  late List<Duration> held;
  late List<Uri> opened;
  late bool opens;
  late IosMitmTrustStore store;

  setUp(() {
    verified = [];
    trusted = false;
    held = [];
    opened = [];
    opens = true;
    store = IosMitmTrustStore(
      verify: (leaf, ca, host) async {
        verified.add((leaf, ca, host));
        return trusted;
      },
      holdBackground: (duration) async => held.add(duration),
      open: (uri) async {
        opened.add(uri);
        return opens;
      },
    );
  });

  test('a leaf the system trusts for TLS makes the CA ready', () async {
    trusted = true;

    final check = await store.check(ca, () async => 'LEAF');

    expect(check.trust, MitmTrust.ready);
    expect(verified, [('LEAF', ca.pem, mitmCheckHost)]);
  });

  test('a leaf it does not trust leaves the CA not fully trusted, since iOS '
      'cannot tell an installed profile from a missing one', () async {
    final check = await store.check(ca, () async => 'LEAF');

    expect(check.trust, MitmTrust.untrusted);
  });

  test('an install hands Safari the profile while the app stays awake '
      'for it', () async {
    final outcome = await store.install(ca);

    expect(outcome, MitmInstallOutcome.prompted);
    expect(held, [IosMitmTrustStore.serveFor]);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(opened.single)).close();
    expect(
      await response.expand((chunk) => chunk).toList(),
      mitmMobileConfig(ca),
    );
  });

  test('a Safari that does not open stops the server', () async {
    opens = false;

    await expectLater(store.install(ca), throwsA(isA<Exception>()));

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    await expectLater(
      client.getUrl(opened.single),
      throwsA(isA<SocketException>()),
    );
  });

  test('only the user can remove a profile', () async {
    expect(await store.remove(ca), MitmRemoveOutcome.userStore);
  });
}
