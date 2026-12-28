import 'dart:async';

import 'package:fl_clash/core/ios/ios_core.dart';
import 'package:fl_clash/core/ios/tunnel_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/ios_cores.dart';

void _ask(void Function() call) {
  try {
    call();
  } on TypeError {
    return;
  }
}

void main() {
  late FakeCoreBackend app;
  late List<FakeCoreBackend> tunnels;
  late StreamController<TunnelStatus> status;
  late StreamController<void> resumed;
  late IosCore core;
  late List<String> crashes;
  late int ended;
  late int reattached;
  late List<String> steps;

  setUp(() {
    steps = [];
    app = FakeCoreBackend();
    tunnels = [];
    status = StreamController<TunnelStatus>.broadcast();
    resumed = StreamController<void>.broadcast();
    core = IosCore(
      app: app,
      tunnel: () {
        final tunnel = FakeCoreBackend();
        tunnels.add(tunnel);
        return tunnel;
      },
      status: status.stream,
      resumed: resumed.stream,
      onApplied: (_) async {},
      onPatched: (_) async {},
      onSelected: (_, _) async {},
      redialAfter: const [Duration(milliseconds: 20)],
      step: steps.add,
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

  test(
    'a start with the tunnel up stays on the app core until a restart moves',
    () async {
      await tunnelIs(TunnelStatus.connected);

      await core.start();
      expect(tunnels, isEmpty);
      expect(core.carriesTraffic, isFalse);
      await core.restart();
      _ask(() => core.api.selectProxy('GLOBAL', 'a'));
      _ask(() => core.api.encodeLinks([]));

      expect(app.starts, 2);
      expect(tunnels.single.starts, 1);
      expect(tunnels.single.api.asked, [#selectProxy]);
      expect(app.api.asked, [#encodeLinks]);
    },
  );

  test('a restart once the tunnel is up moves onto it', () async {
    await tunnelIs(TunnelStatus.disconnected);
    await core.start();
    await tunnelIs(TunnelStatus.connected);

    await core.restart();
    _ask(() => core.api.selectProxy('GLOBAL', 'a'));

    expect(tunnels.single.starts, 1);
    expect(tunnels.single.api.asked, [#selectProxy]);
    expect(steps.single, matches(RegExp(r'^tunnel core attached in \d+ms$')));
  });

  test(
    'a session lost while the tunnel stays connected waits instead of crashing',
    () async {
      await tunnelIs(TunnelStatus.connected);
      await core.start();
      await core.restart();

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
      await core.restart();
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
    await core.restart();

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
      await core.restart();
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
    await core.restart();

    app.lost.add('app core gone');
    await pumpEventQueue();

    expect(crashes, ['app core gone']);
  });

  test('a close closes both cores', () async {
    await tunnelIs(TunnelStatus.connected);
    await core.start();
    await core.restart();

    await core.close();

    expect(app.closes, 1);
    expect(tunnels.single.closes, 1);
  });

  test('a session lost with the app open is dialled again', () async {
    await tunnelIs(TunnelStatus.connected);
    await core.start();
    await core.restart();
    final tunnel = tunnels.single..api.reachable = false;

    tunnel.lost.add('Core session lost');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(reattached, 0);
    tunnel.api.reachable = true;
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(tunnel.restarts, 2);
    expect(reattached, 1);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(tunnel.restarts, 2);
  });
}
