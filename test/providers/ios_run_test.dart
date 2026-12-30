import 'dart:async';

import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/core/ios/ios_core.dart';
import 'package:fl_clash/core/ios/tunnel_status.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/plugins/ios_tunnel.dart';
import 'package:fl_clash/providers/actions/setup_ios.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/ios_cores.dart';

final class _Tunnel implements IosTunnel {
  final StreamController<TunnelStatus> changes =
      StreamController<TunnelStatus>.broadcast();
  TunnelStatus now = TunnelStatus.disconnected;
  List<TunnelStatus> onStart = [
    TunnelStatus.connecting,
    TunnelStatus.connected,
  ];
  List<TunnelStatus> onStop = [TunnelStatus.disconnected];
  Exception? refusal;
  String systemSteps = '';
  bool silent = false;
  int starts = 0;
  int stops = 0;
  final List<bool> onDemandStarts = [];
  final List<bool> onDemandSet = [];

  void become(TunnelStatus next) {
    now = next;
    if (!silent) {
      changes.add(next);
    }
  }

  @override
  Future<String> start({bool onDemand = false}) async {
    starts++;
    onDemandStarts.add(onDemand);
    if (refusal case final refusal?) {
      throw refusal;
    }
    for (final next in onStart) {
      scheduleMicrotask(() => become(next));
    }
    return systemSteps;
  }

  @override
  Future<void> stop() async {
    stops++;
    for (final next in onStop) {
      scheduleMicrotask(() => become(next));
    }
  }

  @override
  Future<void> setOnDemand(bool on) async => onDemandSet.add(on);

  @override
  Future<TunnelStatus> status() async => now;

  @override
  Stream<TunnelStatus> get statuses => changes.stream;

  @override
  Future<void> close() async {}
}

void main() {
  late _Tunnel tunnel;
  late IosCore core;
  late List<FakeCoreBackend> tunnels;
  late bool running;
  late bool shared;
  late List<String> asked;
  late List<String> steps;
  late Completer<void>? moving;
  late Completer<void>? applying;
  late bool outdated;
  late bool autoConnect;
  late String? lastFailure;
  late StateError? restartError;
  late bool runFollowsSetting;
  late IosRun run;

  setUp(() {
    tunnel = _Tunnel();
    tunnels = [];
    core = IosCore(
      app: FakeCoreBackend(),
      tunnel: () {
        final backend = FakeCoreBackend();
        tunnels.add(backend);
        return backend;
      },
      status: tunnel.statuses,
      resumed: const Stream.empty(),
      onApplied: (_) async {},
      onPatched: (_) async {},
      onSelected: (_, _) async {},
    );
    running = false;
    shared = true;
    asked = [];
    steps = [];
    moving = null;
    applying = null;
    outdated = false;
    autoConnect = false;
    lastFailure = null;
    restartError = null;
    runFollowsSetting = false;
    run = IosRun(
      tunnel: tunnel,
      core: core,
      restartCore: () async {
        asked.add('restartCore');
        if (restartError case final error?) {
          throw error;
        }
        await core.restart();
        return true;
      },
      relaunchCore: () async {
        asked.add('relaunchCore');
        await moving?.future;
        await core.restart();
        return true;
      },
      setRunning: (on) async {
        asked.add('setRunning($on)');
        if (applying case final gate?) {
          await gate.future;
        }
        running = on;
        if (runFollowsSetting) {
          await run.listen(on, (_) async {});
        }
        return true;
      },
      wantsRunning: () => running,
      resubscribe: () => asked.add('resubscribe'),
      homeShared: () async => shared,
      tunnelOutdated: () async => outdated,
      autoConnect: () => autoConnect,
      lastTunnelFailure: () async => lastFailure,
      connectTimeout: const Duration(seconds: 1),
      stopTimeout: const Duration(seconds: 1),
      pollEvery: const Duration(milliseconds: 10),
      step: steps.add,
    )..observe();
  });

  tearDown(() async {
    await run.close();
    await tunnel.changes.close();
  });

  Future<void> engine(bool on) async => asked.add('engine($on)');

  test('a start brings the tunnel up and moves the core onto it', () async {
    running = true;

    await run.listen(true, engine);
    await pumpEventQueue();

    expect(tunnel.starts, 1);
    expect(asked, ['relaunchCore']);
    expect(core.carriesTraffic, isTrue);
    await run.listen(true, engine);
    expect(tunnel.starts, 1);
    expect(asked, ['relaunchCore', 'engine(true)']);
  });

  test('a start carries the auto connect choice', () async {
    running = true;
    autoConnect = true;

    await run.listen(true, engine);

    expect(tunnel.onDemandStarts, [true]);
  });

  test(
    'auto connect turned on while connected is handed to the system',
    () async {
      tunnel.now = TunnelStatus.connected;

      await run.autoConnectChanged(true);

      expect(tunnel.onDemandSet, [true]);
    },
  );

  test('auto connect changed while down asks the system nothing', () async {
    await run.autoConnectChanged(true);

    expect(tunnel.onDemandSet, isEmpty);
  });

  test('auto connect turned off while down is handed to the system', () async {
    await run.autoConnectChanged(false);

    expect(tunnel.onDemandSet, [false]);
  });

  test('a stop while down still turns auto connect off', () async {
    autoConnect = true;

    await run.listen(false, engine);

    expect(tunnel.stops, 1);
  });

  test('a failed start leaves auto connect off', () async {
    running = true;
    autoConnect = true;
    tunnel.onStart = [TunnelStatus.connecting, TunnelStatus.disconnected];

    await expectLater(
      run.listen(true, engine),
      throwsA(isA<IosTunnelException>()),
    );

    expect(tunnel.onDemandSet, [false]);
  });

  test('a start notes each step and how long the system took', () async {
    running = true;
    tunnel.systemSteps = 'load=12ms save=30ms reload=8ms start=2ms';

    await run.listen(true, engine);
    await pumpEventQueue();
    await run.listen(true, engine);

    final took = RegExp(r'(in|after) \d+ms');
    String timeless(String step) =>
        step.replaceAllMapped(took, (match) => '${match[1]} N');
    expect(steps.map(timeless), [
      'vpn start asked',
      'system asked in N: load=12ms save=30ms reload=8ms start=2ms',
      'tunnel connected after N',
      'core moving to the tunnel',
      'core on the tunnel after N, ok=true',
      'engine start asked',
      'tunnel already up',
      'engine started after N',
    ]);
  });

  test(
    'a tunnel refused by the user is the start failure with its reason',
    () async {
      tunnel.refusal = const IosTunnelException('permission_denied');

      final failure = run.listen(true, engine);

      await expectLater(failure, throwsA(isA<IosTunnelException>()));
      final error = await failure.then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      final l10n = lookupAppLocalizations(const Locale('zh'));
      expect(
        userFacingErrorMessage(error!, l10n),
        l10n.iosTunnelPermissionDenied,
      );
      expect(asked, isEmpty);
    },
  );

  test('a tunnel that stops while starting tells the reason it left', () async {
    tunnel.onStart = [TunnelStatus.connecting, TunnelStatus.disconnected];
    lastFailure = 'no_snapshot';

    await expectLater(
      run.listen(true, engine),
      throwsA(
        isA<IosTunnelException>().having(
          (it) => it.code,
          'code',
          'tunnel_no_snapshot',
        ),
      ),
    );
    expect(asked, isEmpty);
  });

  test('a tunnel that left no reason is a plain stop', () async {
    tunnel.onStart = [TunnelStatus.connecting, TunnelStatus.disconnected];

    await expectLater(
      run.listen(true, engine),
      throwsA(
        isA<IosTunnelException>().having(
          (it) => it.code,
          'code',
          'tunnel_stopped',
        ),
      ),
    );
  });

  test('a tunnel that never connects is a timeout of the start', () async {
    tunnel.onStart = [TunnelStatus.connecting];

    await expectLater(
      run.listen(true, engine),
      throwsA(
        isA<IosTunnelException>().having((it) => it.code, 'code', 'timeout'),
      ),
    );
  });

  test(
    'a home outside the app group refuses the start before the tunnel',
    () async {
      shared = false;

      await expectLater(
        run.listen(true, engine),
        throwsA(
          isA<IosTunnelException>().having(
            (it) => it.code,
            'code',
            'home_not_shared',
          ),
        ),
      );
      expect(tunnel.starts, 0);
    },
  );

  test('a stop takes the tunnel down', () async {
    tunnel.become(TunnelStatus.connected);
    await pumpEventQueue();

    await run.listen(false, engine);

    expect(tunnel.stops, 1);
    expect(tunnel.now, TunnelStatus.disconnected);
  });

  test('a stop with the tunnel down asks the system nothing', () async {
    await run.listen(false, engine);

    expect(tunnel.stops, 0);
  });

  test('a tunnel the system turns off ends the run', () async {
    tunnel.become(TunnelStatus.connected);
    running = true;
    await core.restart();
    asked.clear();

    tunnel.become(TunnelStatus.disconnected);
    await pumpEventQueue();

    expect(asked, ['setRunning(false)', 'restartCore']);
    expect(core.carriesTraffic, isFalse);
  });

  test(
    'a restart that throws after the tunnel ends is noted, not thrown',
    () async {
      tunnel.become(TunnelStatus.connected);
      running = true;
      await core.restart();
      restartError = StateError('no core');

      tunnel.become(TunnelStatus.disconnected);
      await pumpEventQueue();

      expect(asked, ['setRunning(false)', 'restartCore']);
      expect(steps, contains('run end failed: Bad state: no core'));
    },
  );

  test(
    'a tunnel that drops with auto connect on is left to the system',
    () async {
      autoConnect = true;
      runFollowsSetting = true;
      tunnel.become(TunnelStatus.connected);
      running = true;
      await core.restart();

      tunnel.become(TunnelStatus.disconnected);
      tunnel.now = TunnelStatus.connecting;
      await pumpEventQueue();

      expect(running, isFalse);
      expect(tunnel.stops, 0);
    },
  );

  test('a tunnel turned on outside the app starts the run', () async {
    tunnel.become(TunnelStatus.connected);
    await pumpEventQueue();

    expect(asked, ['setRunning(true)']);
  });

  for (final on in [true, false]) {
    test(
      'a tunnel already up takes auto connect ${on ? 'back' : 'as off'}',
      () async {
        running = true;
        autoConnect = on;
        tunnel.now = TunnelStatus.connected;

        await run.listen(true, engine);

        expect(tunnel.onDemandSet, on ? [true] : isEmpty);
      },
    );
  }

  test('a launch with no tunnel running says so', () async {
    expect(await run.restore(false), isNull);

    expect(steps, ['vpn not running at launch']);
  });

  test('a tunnel already up at launch is taken over as running', () async {
    expect(await run.restore(false), isNull);
    expect(await run.restore(true), 0);
    tunnel.now = TunnelStatus.connected;
    expect(await run.restore(false), 0);
  });

  test('a session found again resubscribes the feeds', () async {
    tunnel.become(TunnelStatus.connected);
    running = true;
    await core.restart();
    asked.clear();
    tunnels.single.lost.add('lost');
    await pumpEventQueue();

    tunnel.become(TunnelStatus.connected);
    await pumpEventQueue();

    expect(asked, ['resubscribe']);
  });

  test('a start the system tells no event of is seen by asking it', () async {
    running = true;
    tunnel.silent = true;

    await run.listen(true, engine);
    await pumpEventQueue();

    expect(tunnel.starts, 1);
    expect(asked, ['relaunchCore']);
  });

  test(
    'a connected seen while stopping does not start the run again',
    () async {
      tunnel.become(TunnelStatus.connected);
      running = true;
      await core.restart();
      asked.clear();
      running = false;
      tunnel.onStop = [TunnelStatus.connected, TunnelStatus.disconnected];

      await run.listen(false, engine);
      await pumpEventQueue();

      expect(asked, ['restartCore']);
      expect(steps, contains('connected ignored while stopping'));
    },
  );

  test('a connected the system does not confirm starts nothing', () async {
    tunnel.changes.add(TunnelStatus.connected);
    await pumpEventQueue();

    expect(asked, isEmpty);
  });

  test('a burst of connected takes the tunnel over once', () async {
    applying = Completer();
    for (var i = 0; i < 14; i++) {
      tunnel.become(TunnelStatus.connected);
    }
    await pumpEventQueue();
    applying!.complete();
    await pumpEventQueue();

    expect(asked, ['setRunning(true)']);
    expect(steps.where((step) => step == 'vpn started outside the app'), [
      'vpn started outside the app',
    ]);
  });

  test('starts asked together bring the tunnel up once', () async {
    running = true;

    await Future.wait([run.listen(true, engine), run.listen(true, engine)]);
    await pumpEventQueue();

    expect(tunnel.starts, 1);
    expect(asked, ['relaunchCore']);
  });

  test('a start asked while the core is moving moves it once', () async {
    running = true;
    tunnel.become(TunnelStatus.connected);
    moving = Completer<void>();

    await run.listen(true, engine);
    await run.listen(true, engine);
    moving!.complete();
    await pumpEventQueue();

    expect(asked, ['relaunchCore']);
    expect(core.carriesTraffic, isTrue);
  });

  test('a settings stop while the core moves leaves the run stopped', () async {
    running = true;
    moving = Completer<void>();

    await run.listen(true, engine);
    tunnel.become(TunnelStatus.disconnected);
    await pumpEventQueue();
    await run.listen(true, engine);
    moving!.complete();
    await pumpEventQueue();

    expect(tunnel.starts, 1);
    expect(asked.where((it) => it == 'setRunning(false)'), hasLength(1));
    expect(running, isFalse);
  });

  test('the old tunnel ending while a new one starts keeps the run', () async {
    tunnel.become(TunnelStatus.connected);
    running = true;
    await core.restart();
    asked.clear();
    tunnel.now = TunnelStatus.disconnected;
    tunnel.onStart = [
      TunnelStatus.disconnected,
      TunnelStatus.connecting,
      TunnelStatus.connected,
    ];

    await run.listen(true, engine);
    await pumpEventQueue();

    expect(asked, ['relaunchCore']);
    expect(running, isTrue);
  });

  test('a tunnel from another build is started again once', () async {
    running = true;
    tunnel.become(TunnelStatus.connected);
    outdated = true;

    await run.listen(true, engine);
    await pumpEventQueue();
    await run.listen(true, engine);

    expect(tunnel.stops, 1);
    expect(tunnel.starts, 1);
    expect(asked, ['relaunchCore', 'engine(true)']);
    expect(steps, contains('tunnel from another build, starting it again'));
  });
}
