import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

  setUp(() {
    container = ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        profilesProvider.overrideWith(TestProfiles.new),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('an iPhone with no profile shows the dashboard at '
        '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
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
