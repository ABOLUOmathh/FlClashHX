import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';

class _CountingCoreAction extends CoreAction {
  int restarts = 0;
  Completer<CoreLifecycleResult>? restart;

  @override
  Future<void> initCore() async {}

  @override
  Future<CoreLifecycleResult> startLifecycle() async => _applied;

  @override
  Future<CoreLifecycleResult> restartLifecycle() {
    restarts++;
    return restart?.future ?? Future.value(_applied);
  }
}

class _HeldSetupAction extends SetupAction {
  int applies = 0;
  final firstStarted = Completer<void>();
  final firstDone = Completer<void>();

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async =>
      true;

  @override
  Future<SetupResult> runSetup({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
    CoreRestart? restart,
  }) async {
    applies++;
    if (applies == 1) {
      firstStarted.complete();
      await firstDone.future;
    }
    return SetupResult.applied;
  }
}

const _applied = CoreLifecycleResult(
  revision: 1,
  outcome: CoreLifecycleOutcome.applied,
);

void main() {
  late ProviderContainer container;
  late _CountingCoreAction core;
  late _HeldSetupAction setup;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
        coreActionProvider.overrideWith(_CountingCoreAction.new),
        setupActionProvider.overrideWith(_HeldSetupAction.new),
      ],
    );
    core = container.read(coreActionProvider.notifier) as _CountingCoreAction;
    setup = container.read(setupActionProvider.notifier) as _HeldSetupAction;
  });

  tearDown(() => container.dispose());

  test(
    'a relaunch asked while a restart applies launches the core again',
    () async {
      final first = setup.restartCore();
      await setup.firstStarted.future;

      final second = setup.relaunchCore();
      setup.firstDone.complete();
      await Future.wait([first, second]);

      expect(core.restarts, 2);
      expect(setup.applies, 2);
    },
  );

  test('a relaunch with no restart running launches the core once', () async {
    setup.firstDone.complete();

    await setup.relaunchCore();

    expect(core.restarts, 1);
  });
}
