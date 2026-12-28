import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/config/mitm_certificate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/mitm_fakes.dart';

void main() {
  final harness = MitmViewHarness();
  const sheet = MitmCertificateSheet(isAndroid: false, isIOS: true);

  Finder button(String label) => find.widgetWithText(TextButton, label);

  Future<void> pump(WidgetTester tester, FakeMitmTrustStore store) =>
      harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
        view: sheet,
      );

  testWidgets('a certificate not fully trusted lists the steps to trust '
      'it', (tester) async {
    await pump(tester, FakeMitmTrustStore(MitmTrust.untrusted));

    expect(
      find.text(currentAppLocalizations.mitmCertificateIosTip),
      findsOneWidget,
    );
  });

  testWidgets('a trusted certificate needs no steps', (tester) async {
    await pump(tester, FakeMitmTrustStore(MitmTrust.ready));

    expect(
      find.text(currentAppLocalizations.mitmCertificateIosTip),
      findsNothing,
    );
  });

  testWidgets('an install says what Safari and Settings will ask before '
      'it goes there', (tester) async {
    final store = FakeMitmTrustStore(MitmTrust.untrusted);
    await pump(tester, store);

    await tester.tap(find.text(currentAppLocalizations.installCertificate));
    await tester.pumpAndSettle();

    expect(
      find.text(currentAppLocalizations.mitmIosInstallTip),
      findsOneWidget,
    );
    expect(store.installed, isEmpty);

    await tester.tap(button(currentAppLocalizations.installCertificate));
    await tester.pumpAndSettle();

    expect(store.installed, [testMitmCertificate]);
  });

  testWidgets('a removal says where in Settings the profile goes', (
    tester,
  ) async {
    await pump(
      tester,
      FakeMitmTrustStore(
        MitmTrust.ready,
        removeOutcome: MitmRemoveOutcome.userStore,
      ),
    );

    await tester.tap(find.text(currentAppLocalizations.removeCertificate));
    await tester.pumpAndSettle();
    await tester.tap(button(currentAppLocalizations.removeCertificate));
    await tester.pumpAndSettle();

    expect(
      find.text(
        currentAppLocalizations.mitmRemoveIosProfileTip(
          testMitmCertificate.subject,
        ),
      ),
      findsOneWidget,
    );
    expect(button(currentAppLocalizations.openSettings), findsNothing);
  });
}
