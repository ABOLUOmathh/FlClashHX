import 'dart:async';

import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/ios/ios_core.dart';
import 'package:fl_clash/core/ios/tunnel_status.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Api implements CoreApi {
  final List<Symbol> asked = [];
  bool reachable = true;

  @override
  Future<EngineStatus> engineStatus() async {
    asked.add(#engineStatus);
    return reachable
        ? const EngineStatus(state: EngineState.running)
        : throw StateError('no session');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    asked.add(invocation.memberName);
    return null;
  }
}

final class _Core extends CoreBackend {
  @override
  final _Api api = _Api();
  final StreamController<String> lost = StreamController<String>.broadcast();
  int starts = 0;
  int restarts = 0;
  int closes = 0;

  @override
  Stream<String> get crashes => lost.stream;

  @override
  int get lifecycleRevision => 0;

  CoreLifecycleResult get _applied => const CoreLifecycleResult(
    revision: 0,
    outcome: CoreLifecycleOutcome.applied,
  );

  @override
  Future<CoreLifecycleResult> start() async {
    starts++;
    return _applied;
  }

  @override
  Future<CoreLifecycleResult> restart() async {
    restarts++;
    return _applied;
  }

  @override
  Future<CoreLifecycleResult> close() async {
    closes++;
    await lost.close();
    return _applied;
  }
}

void _ask(void Function() call) {
  try {
    call();
  } on TypeError {
    return;
  }
}

void main() {
  late _Core app;
  late List<_Core> tunnels;
  late StreamController<TunnelStatus> status;
  late StreamController<void> resumed;
  late IosCore core;
  late List<String> crashes;
  late int ended;
  late int reattached;

  setUp(() {
    app = _Core();
    tunnels = [];
    status = StreamController<TunnelStatus>.broadcast();
    resumed = StreamController<void>.broadcast();
    core = IosCore(
      app: app,
      tunnel: () {
        final tunnel = _Core();
        tunnels.add(tunnel);
        return tunnel;
      },
      status: status.stream,
      resumed: resumed.stream,
      onApplied: (_) async {},
      onPatched: (_) async {},
    );
    crashes = [];
    ended = 0;
    reattached = 0;
    core.crashes.listen(crashes.add);
    core.runEnded.listen((_) => ended++);
    core.reattached.listen((_) => reattached++);
  });

  tearDown(() async {
    await status.close();
    await resumed.close();
  });

  Future<void> tunnelIs(TunnelStatus next) async {
    status.add(next);
    await pumpEventQueue();
  }

  test('the ios core starts the vpn', () {
    expect(core.startsVpn, isTrue);
  });

  test(
    'a tunnel that is not connected leaves the requests on the app core',
    () async {
      await tunnelIs(TunnelStatus.disconnected);

      await core.start();
      _ask(() => core.api.selectProxy('GLOBAL', 'a'));

      expect(app.starts, 1);
      expect(tunnels, isEmpty);
      expect(app.api.asked, [#selectProxy]);
    },
  );

  test('a connected tunnel carries the live requests', () async {
    await tunnelIs(TunnelStatus.connected);

    await core.start();
    _ask(() => core.api.selectProxy('GLOBAL', 'a'));
    _ask(() => core.api.encodeLinks([]));

    expect(app.starts, 1);
    expect(tunnels.single.starts, 1);
    expect(tunnels.single.api.asked, [#selectProxy]);
    expect(app.api.asked, [#encodeLinks]);
  });

  test('a restart once the tunnel is up moves onto it', () async {
    await tunnelIs(TunnelStatus.disconnected);
    await core.start();
    await tunnelIs(TunnelStatus.connected);

    await core.restart();
    _ask(() => core.api.selectProxy('GLOBAL', 'a'));

    expect(tunnels.single.starts, 1);
    expect(tunnels.single.api.asked, [#selectProxy]);
  });

  test(
    'a session lost while the tunnel stays connected waits instead of crashing',
    () async {
      await tunnelIs(TunnelStatus.connected);
      await core.start();

      tunnels.single.lost.add('Core session lost');
      await pumpEventQueue();

      expect(crashes, isEmpty);
      expect(ended, 0);
      resumed.add(null);
      await pumpEventQueue();
      expect(tunnels.single.restarts, 1);
      expect(reattached, 1);
      _ask(() => core.api.selectProxy('GLOBAL', 'a'));
      expect(tunnels.single.api.asked.last, #selectProxy);
    },
  );

  test(
    'a lost session out of reach is tried again at the next return',
    () async {
      await tunnelIs(TunnelStatus.connected);
      await core.start();
      final tunnel = tunnels.single..api.reachable = false;
      tunnel.lost.add('Core session lost');
      await pumpEventQueue();

      resumed.add(null);
      await pumpEventQueue();
      expect(reattached, 0);
      tunnel.api.reachable = true;
      resumed.add(null);
      await pumpEventQueue();

      expect(tunnel.restarts, 2);
      expect(reattached, 1);
    },
  );

  test('a return with the session in place asks nothing again', () async {
    await tunnelIs(TunnelStatus.connected);
    await core.start();

    resumed.add(null);
    await pumpEventQueue();

    expect(tunnels.single.restarts, 0);
    expect(reattached, 0);
  });

  test(
    'a tunnel that disconnects hands the requests back to the app core and ends the run',
    () async {
      await tunnelIs(TunnelStatus.connected);
      await core.start();
      final tunnel = tunnels.single;

      tunnel.lost.add('Core session lost');
      await tunnelIs(TunnelStatus.disconnecting);
      expect(ended, 0);
      await tunnelIs(TunnelStatus.disconnected);
      _ask(() => core.api.selectProxy('GLOBAL', 'a'));

      expect(ended, 1);
      expect(crashes, isEmpty);
      expect(tunnel.closes, 1);
      expect(app.api.asked, [#selectProxy]);
      resumed.add(null);
      await pumpEventQueue();
      expect(tunnel.restarts, 0);
    },
  );

  test('a disconnected tunnel that was never carried ends nothing', () async {
    await tunnelIs(TunnelStatus.disconnected);
    await core.start();

    await tunnelIs(TunnelStatus.disconnected);

    expect(ended, 0);
  });

  test('the app core crash is still reported', () async {
    await tunnelIs(TunnelStatus.connected);
    await core.start();

    app.lost.add('app core gone');
    await pumpEventQueue();

    expect(crashes, ['app core gone']);
  });

  test('a close closes both cores', () async {
    await tunnelIs(TunnelStatus.connected);
    await core.start();

    await core.close();

    expect(app.closes, 1);
    expect(tunnels.single.closes, 1);
  });
}
