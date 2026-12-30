import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart'
    hide CustomProxies, ProxyGroups;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/switch.dart';

import '../helpers/database.dart';
import '../helpers/test_app.dart';

final _module = MitmModule(
  id: 7,
  name: 'Ads',
  url: 'https://modules.test/rewrite/ads.conf',
  lastUpdateTime: DateTime(2026, 12, 30),
  enabled: false,
  order: 0,
);

class _Failed extends MitmModuleUpdateErrors {
  @override
  Map<int, String> build() => {_module.id: 'gone'};
}

void main() {
  setUp(useTestDatabase);

  Future<void> pump(
    WidgetTester tester, {
    bool storedPage = false,
    bool failed = false,
  }) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await database.mitmModulesDao.putAll([_module.toCompanion()]);
    final container = ProviderContainer(
      overrides: [
        mitmModuleStatusProvider.overrideWith((ref) async => const {}),
        mitmModuleContentProvider(
          _module.id,
        ).overrideWithBuild((ref, _) async => null),
        mitmModuleStoredPageProvider(
          _module.id,
        ).overrideWith((ref) async => storedPage),
        if (failed) mitmModuleUpdateErrorsProvider.overrideWith(_Failed.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1000, 2000));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: MitmModulesView()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Switch toggle(WidgetTester tester) => tester.widget(find.byType(Switch));

  testWidgets('a module stored as a web page says so and stays off', (
    tester,
  ) async {
    await pump(tester, storedPage: true);

    expect(
      find.text(currentAppLocalizations.mitmModuleStoredWebPage),
      findsOneWidget,
    );
    expect(toggle(tester).onChanged, isNull);
  });

  testWidgets('a module whose update failed says why', (tester) async {
    await pump(tester, failed: true);

    expect(
      find.text(currentAppLocalizations.mitmModuleUpdateFailed('gone')),
      findsOneWidget,
    );
    expect(toggle(tester).onChanged, isNotNull);
  });

  testWidgets('a module read as a module reads as remote', (tester) async {
    await pump(tester);

    expect(find.text(currentAppLocalizations.remote), findsOneWidget);
    expect(toggle(tester).onChanged, isNotNull);
  });
}
