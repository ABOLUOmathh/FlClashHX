import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_profiles.dart';

class _Setup extends SetupAction {
  final listening = <bool>[];

  @override
  Future<AuthorizeCode> authorizeCore() async => AuthorizeCode.none;

  @override
  Future<void> setListening(bool running) async => listening.add(running);

  @override
  Future<SetupResult> runSetup({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
    CoreRestart? restart,
  }) async {
    await preloadInvoke?.call();
    return SetupResult.applied;
  }
}

class _CommonAction extends CommonAction {
  @override
  void setTrafficFeed(TrafficFeed feed) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Setup setup;
  late ProviderContainer container;

  void build({required bool startsVpn}) {
    final mocks = coreMocks();
    when(() => mocks.backend.startsVpn).thenReturn(startsVpn);
    setup = _Setup();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        setupActionProvider.overrideWith(() => setup),
        commonActionProvider.overrideWith(_CommonAction.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(appSettingProvider.notifier).value = const AppSettingProps(
      autoRun: true,
    );
  }

  test('auto-run starts a core that brings up the VPN', () async {
    build(startsVpn: true);

    await container.read(setupActionProvider.notifier).initStatus();

    expect(setup.listening, [true]);
  });

  test('auto-run leaves a core that runs no VPN stopped', () async {
    build(startsVpn: false);

    await container.read(setupActionProvider.notifier).initStatus();

    expect(setup.listening, isEmpty);
    expect(container.read(isStartProvider), isFalse);
  });

  test('a start asked of a core that runs no VPN does nothing', () async {
    build(startsVpn: false);
    await container.read(setupActionProvider.notifier).initStatus();

    final started = await container
        .read(setupActionProvider.notifier)
        .setRunning(true, initialize: true);

    expect(started, isFalse);
    expect(setup.listening, isEmpty);
    expect(container.read(isStartProvider), isFalse);
  });
}
