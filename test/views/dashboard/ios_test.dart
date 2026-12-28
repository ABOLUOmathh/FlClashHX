import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart' show OutboundIpResult;
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/core_mocks.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  test('every system the app runs on has a platform', () {
    expect(
      ['windows', 'macos', 'linux', 'android', 'ios'].map(SupportPlatform.of),
      [
        SupportPlatform.Windows,
        SupportPlatform.MacOS,
        SupportPlatform.Linux,
        SupportPlatform.Android,
        SupportPlatform.IOS,
      ],
    );
    expect(() => SupportPlatform.of('fuchsia'), throwsUnsupportedError);
  });

  late ProviderContainer container;

  void useContainer({
    bool routeSynced = false,
    void Function(bool running)? setRunning,
    bool connected = false,
  }) {
    final mocks = coreMocks();
    when(() => mocks.backend.carriesTraffic).thenReturn(false);
    when(() => mocks.api.watchRoute()).thenAnswer((_) => const Stream.empty());
    container = ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
        if (setRunning != null)
          setupActionProvider.overrideWith(() => _AskedSetup(setRunning)),
        systemOutboundIpLookupProvider.overrideWithValue(
          () async => const OutboundIpResult(error: probeErrorTimeout),
        ),
        if (routeSynced)
          routeTrackerProvider.overrideWithBuild(
            (_, _) => const RouteState(
              coreEpoch: 1,
              routeVersion: 1,
              hostEpoch: 1,
              synced: true,
              live: true,
            ),
          ),
      ],
    );
    globalState.container = container;
    if (connected) {
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    }
  }

  setUp(useContainer);

  Future<void> pumpPhone(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: DashboardView(platform: SupportPlatform.IOS),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the start button on an iPhone asks for the vpn', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final asked = <bool>[];
    container.dispose();
    useContainer(setRunning: asked.add, connected: true);
    await pumpPhone(tester, const Size(390, 844));

    await tester.tap(find.bySemanticsLabel(currentAppLocalizations.start));
    await tester.pump(const Duration(milliseconds: 300));

    expect(asked, [true]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  tearDown(() => container.dispose());

  for (final (platform, shown) in const [
    (TargetPlatform.iOS, true),
    (TargetPlatform.android, false),
  ]) {
    testWidgets('a failed exit address on ${platform.name} '
        '${shown ? 'mentions' : 'leaves out'} the network access prompt', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      container.dispose();
      useContainer(routeSynced: true);
      await pumpPhone(tester, const Size(390, 844));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(currentAppLocalizations.serviceFailed), findsOneWidget);
      expect(
        find.text(currentAppLocalizations.iosNetworkAccessTip),
        shown ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 2));
    });
  }

  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('an iPhone with no profile shows the dashboard at '
        '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await pumpPhone(tester, size);

      expect(tester.takeException(), isNull);
      expect(find.byType(StatusCard), findsOneWidget);
      expect(find.byType(ProfilesCard), findsOneWidget);
      expect(find.byType(VpnCard), findsNothing);
      expect(find.byType(VpnTile), findsNothing);
      expect(find.byType(NetworkTakeoverCard), findsNothing);
      expect(find.byType(NetworkTakeoverTile), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}

class _AskedSetup extends SetupAction {
  final void Function(bool running) asked;

  _AskedSetup(this.asked);

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    asked(running);
    return true;
  }
}
