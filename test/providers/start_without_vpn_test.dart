import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';

class _CountingCoreAction extends CoreAction {
  int restarts = 0;

  @override
  Future<bool> restartCore() async {
    restarts++;
    return true;
  }
}

class _CountingSetupAction extends SetupAction {
  final calls = <String>[];

  @override
  void resumeOnRestart() => calls.add('resumeOnRestart');

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    calls.add('setRunning');
    return true;
  }
}

void main() {
  for (final status in [CoreStatus.disconnected, CoreStatus.connected]) {
    testWidgets(
      'a start on a core that runs no VPN says so and starts nothing ($status)',
      (tester) async {
        final logs = <String>[];
        final previous = logPort;
        addTearDown(() => logPort = previous);
        logPort = (log) => logs.add(log.payload);
        final mocks = coreMocks();
        when(() => mocks.backend.startsVpn).thenReturn(false);
        final container = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(mocks.controller),
            coreActionProvider.overrideWith(_CountingCoreAction.new),
            setupActionProvider.overrideWith(_CountingSetupAction.new),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        container.read(coreStatusProvider.notifier).value = status;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const TestApp(child: SizedBox.shrink()),
          ),
        );

        container.read(commonActionProvider.notifier).toggleRunning();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final coreAction =
            container.read(coreActionProvider.notifier) as _CountingCoreAction;
        final setupAction =
            container.read(setupActionProvider.notifier)
                as _CountingSetupAction;
        expect(coreAction.restarts, 0);
        expect(setupAction.calls, isEmpty);
        expect(
          find.text(currentAppLocalizations.iosVpnPendingTip),
          findsOneWidget,
        );

        await tester.pump(const Duration(seconds: 6));
        expect(
          logs,
          contains(
            endsWith('banner: ${currentAppLocalizations.iosVpnPendingTip}'),
          ),
        );
      },
    );
  }
}
