import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'app_localizations.dart';
import 'exception.dart';
import 'mitm_profile.dart';
import 'mitm_trust.dart';

/// iOS takes a CA only from a profile the user installs by hand, and lets no
/// app read or remove one.
class IosMitmTrustStore implements MitmTrustStore {
  IosMitmTrustStore({
    required this.verify,
    required this.holdBackground,
    required this.open,
  });

  static const serveFor = Duration(seconds: 25);

  final Future<bool> Function(String leaf, String ca, String host) verify;

  final Future<void> Function(Duration duration) holdBackground;
  final Future<bool> Function(Uri uri) open;

  @override
  Future<MitmTrustCheck> check(
    MitmCertificate ca,
    Future<String> Function() issueLeaf,
  ) async {
    final trusted = await verify(await issueLeaf(), ca.pem, mitmCheckHost);
    return MitmTrustCheck(trusted ? MitmTrust.ready : MitmTrust.untrusted);
  }

  @override
  Future<MitmInstallOutcome> install(MitmCertificate ca) async {
    final server = await MitmProfileServer.start(
      mitmMobileConfig(ca),
      lifetime: serveFor,
    );
    await holdBackground(serveFor);
    if (!await open(server.uri)) {
      await server.close();
      throw MessageException(currentAppLocalizations.mitmIosSafariFailed);
    }
    return MitmInstallOutcome.prompted;
  }

  @override
  Future<MitmRemoveOutcome> remove(MitmCertificate ca) async =>
      MitmRemoveOutcome.userStore;
}
