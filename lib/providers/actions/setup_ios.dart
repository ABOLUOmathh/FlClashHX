import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/ios_system.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/ios/ios_core.dart';
import 'package:fl_clash/core/ios/tunnel_status.dart';
import 'package:fl_clash/plugins/ios_tunnel.dart';
import 'package:path/path.dart' show isWithin, join;

/// The iOS run is the system's VPN: a start brings the tunnel up and moves
/// the app onto its core, a stop takes it down. The tunnel can also start or
/// end outside the app, from Settings or another VPN taking over.
final class IosRun {
  final IosTunnel _tunnel;
  final IosCore _core;
  final Future<bool> Function() _restartCore;
  final Future<bool> Function() _relaunchCore;
  final Future<bool> Function(bool running) _setRunning;
  final bool Function() _wantsRunning;
  final void Function() _resubscribe;
  final Future<bool> Function() _homeShared;
  final Future<bool> Function() _tunnelOutdated;
  final bool Function() _autoConnect;
  final Future<String?> Function() _lastTunnelFailure;
  final Duration _connectTimeout;
  final Duration _stopTimeout;
  final Duration _pollEvery;
  final void Function(String step) _step;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Future<void>? _starting;
  Future<void>? _adopting;
  Future<bool>? _moving;
  var _endedWhileMoving = false;
  var _tunnelEnded = false;
  var _stopping = false;
  var _buildChecked = false;

  IosRun({
    required IosTunnel tunnel,
    required IosCore core,
    required Future<bool> Function() restartCore,
    required Future<bool> Function() relaunchCore,
    required Future<bool> Function(bool running) setRunning,
    required bool Function() wantsRunning,
    required void Function() resubscribe,
    required Future<bool> Function() homeShared,
    Future<bool> Function()? tunnelOutdated,
    bool Function()? autoConnect,
    Future<String?> Function()? lastTunnelFailure,
    Duration connectTimeout = const Duration(seconds: 210),
    Duration stopTimeout = const Duration(seconds: 10),
    Duration pollEvery = const Duration(seconds: 1),
    void Function(String step)? step,
  }) : _tunnel = tunnel,
       _core = core,
       _restartCore = restartCore,
       _relaunchCore = relaunchCore,
       _setRunning = setRunning,
       _wantsRunning = wantsRunning,
       _resubscribe = resubscribe,
       _homeShared = homeShared,
       _tunnelOutdated = tunnelOutdated ?? _current,
       _autoConnect = autoConnect ?? _never,
       _lastTunnelFailure = lastTunnelFailure ?? _noFailure,
       _connectTimeout = connectTimeout,
       _stopTimeout = stopTimeout,
       _pollEvery = pollEvery,
       _step = step ?? _quiet;

  static void _quiet(String _) {}

  static Future<bool> _current() async => false;

  static bool _never() => false;

  static Future<String?> _noFailure() async => null;

  void observe() {
    if (_subscriptions.isNotEmpty) {
      return;
    }
    _subscriptions
      ..add(
        _tunnel.statuses.listen(
          (status) => _noting('status $status', _onStatus(status)),
        ),
      )
      ..add(_core.runEnded.listen((_) => _noting('run end', _ended())))
      ..add(_core.reattached.listen((_) => _resubscribe()));
  }

  /// Work no caller waits on, whose failure would otherwise go unseen.
  void _noting(String what, Future<void> work) => unawaited(
    work.catchError((Object error) => _step('$what failed: $error')),
  );

  /// A late connected from the tunnel a stop is taking down is no start.
  Future<void> _onStatus(TunnelStatus status) async {
    if (status == TunnelStatus.disconnected && _moving != null) {
      _step('tunnel ended while the core moved');
      _endedWhileMoving = true;
    }
    if (status != TunnelStatus.connected || _wantsRunning()) {
      return;
    }
    if (_stopping) {
      _step('connected ignored while stopping');
      return;
    }
    await (_adopting ??= _adopt().whenComplete(() => _adopting = null));
  }

  /// The system posts a status for each connection object the app loaded.
  Future<void> _adopt() async {
    if (await _tunnel.status() == TunnelStatus.connected &&
        !_stopping &&
        !_wantsRunning()) {
      _step('vpn started outside the app');
      await _setRunning(true);
    }
  }

  Future<void> _ended() async {
    if (_starting != null) {
      _step('old tunnel ended while starting');
      return;
    }
    await _endRun();
  }

  /// Leaves alone a tunnel the system is already bringing back on demand.
  Future<void> _endRun() async {
    if (_wantsRunning()) {
      _tunnelEnded = true;
      try {
        await _setRunning(false);
      } finally {
        _tunnelEnded = false;
      }
    }
    await _restartCore();
  }

  /// A tunnel left running, by the app or by Settings, is the run to restore.
  Future<int?> restore(bool autoRun) async {
    if (autoRun || await _tunnel.status() == TunnelStatus.connected) return 0;
    _step('vpn not running at launch');
    return null;
  }

  Future<void> listen(bool on, Future<void> Function(bool on) engine) =>
      on ? _up(engine) : _down();

  Future<void> _up(Future<void> Function(bool on) engine) =>
      _starting ??= _start(engine).whenComplete(() => _starting = null);

  Future<void> _start(Future<void> Function(bool on) engine) async {
    final clock = Stopwatch()..start();
    String took() => '${clock.elapsedMilliseconds}ms';
    _step(_core.carriesTraffic ? 'engine start asked' : 'vpn start asked');
    if (_endedWhileMoving) {
      _step('not started again: the tunnel ended while the core moved');
      return;
    }
    await _replaceOutdated();
    if (await _tunnel.status() != TunnelStatus.connected) {
      if (!await _homeShared()) {
        throw const IosTunnelException('home_not_shared');
      }
      var connecting = false;
      Future<void> start() async {
        final steps = await _tunnel.start(onDemand: _autoConnect());
        _step('system asked in ${took()}: $steps');
      }

      try {
        await _waitWhile(start, (status) {
          if (status == TunnelStatus.connecting) {
            connecting = true;
          }
          if (status == TunnelStatus.disconnected && connecting) {
            throw const IosTunnelException('tunnel_stopped');
          }
          return status == TunnelStatus.connected;
        }, _connectTimeout);
      } on IosTunnelException catch (error) {
        await _onDemandOffAfterFailure();
        if (error.code != 'tunnel_stopped') {
          rethrow;
        }
        final code = await _lastTunnelFailure();
        throw IosTunnelException(code == null ? error.code : 'tunnel_$code');
      }
      _step('tunnel connected after ${took()}');
    } else {
      _step('tunnel already up');
      await _onDemandBack();
    }
    if (!_core.carriesTraffic) {
      if (_moving != null) {
        _step('core already moving to the tunnel');
        return;
      }
      _step('core moving to the tunnel');
      // The relaunch leaves the run to the tunnel core, which sends it again.
      final moving = _moving = _relaunchCore().whenComplete(() {
        _moving = null;
        if (_endedWhileMoving) {
          _endedWhileMoving = false;
          _noting('run end', _endRun());
        }
      });
      _noting(
        'core move',
        moving.then(
          (ok) => _step('core on the tunnel after ${took()}, ok=$ok'),
        ),
      );
      return;
    }
    await engine(true);
    _step('engine started after ${took()}');
  }

  Future<void> autoConnectChanged(bool on) async {
    if (!on || await _tunnel.status() == TunnelStatus.connected) {
      await _tunnel.setOnDemand(on);
    }
  }

  /// Settings starts a tunnel without the auto connect a stop in the app took.
  Future<void> _onDemandBack() async {
    if (!_autoConnect()) return;
    try {
      await _tunnel.setOnDemand(true);
      _step('auto connect turned on again');
    } on Object catch (error) {
      _step('auto connect not turned on again: $error');
    }
  }

  Future<void> _onDemandOffAfterFailure() async {
    if (!_autoConnect()) {
      return;
    }
    try {
      await _tunnel.setOnDemand(false);
    } on Object catch (error) {
      _step('auto connect not turned off: $error');
    }
  }

  /// An update leaves the old extension running until the VPN restarts.
  Future<void> _replaceOutdated() async {
    if (_buildChecked) {
      return;
    }
    _buildChecked = true;
    if (await _tunnel.status() == TunnelStatus.connected &&
        await _tunnelOutdated()) {
      _step('tunnel from another build, starting it again');
      await _down();
    }
  }

  Future<void> _down() async {
    if (_tunnelEnded) {
      _step('stop left to the system: the tunnel ended');
      return;
    }
    _stopping = true;
    try {
      if (await _tunnel.status() == TunnelStatus.disconnected) {
        if (_autoConnect()) {
          _step('auto connect turned off');
          await _tunnel.stop();
        }
        return;
      }
      _step('vpn stop asked');
      await _waitWhile(
        _tunnel.stop,
        (status) => status == TunnelStatus.disconnected,
        _stopTimeout,
      );
    } on IosTunnelException catch (error) {
      if (error.code != 'timeout') {
        rethrow;
      }
    } finally {
      _stopping = false;
    }
  }

  /// Watches before [act] runs, so an immediate answer is not missed.
  Future<void> _waitWhile(
    Future<void> Function() act,
    bool Function(TunnelStatus status) reached,
    Duration timeout,
  ) async {
    final done = Completer<void>();
    void seen(TunnelStatus status) {
      try {
        if (reached(status) && !done.isCompleted) {
          done.complete();
        }
      } catch (error) {
        if (!done.isCompleted) {
          done.completeError(error);
        }
      }
    }

    final subscription = _tunnel.statuses.listen(seen);
    Timer? poll;
    try {
      await act();
      poll = Timer.periodic(_pollEvery, (_) async {
        if (!done.isCompleted) seen(await _tunnel.status());
      });
      await done.future.timeout(
        timeout,
        onTimeout: () => throw const IosTunnelException('timeout'),
      );
    } finally {
      poll?.cancel();
      await subscription.cancel();
    }
  }

  Future<void> close() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
  }
}

Future<bool> iosTunnelOutdated() async {
  final app = await iosSystem?.commit();
  if (app == null || app.isEmpty) {
    return false;
  }
  try {
    final home = await appPath.homeDirPath;
    final record = await File(join(home, 'ios', 'running.json')).readAsString();
    return (jsonDecode(record) as Map<String, Object?>)['commit'] != app;
  } catch (_) {
    return false;
  }
}

/// The code the tunnel extension left when its last start failed.
Future<String?> iosLastTunnelFailure() async {
  try {
    final home = await appPath.homeDirPath;
    final record = await File(
      join(home, 'ios', 'last_failure.json'),
    ).readAsString();
    return switch (jsonDecode(record)) {
      {'code': final String code} when RegExp(r'^[a-z_]+$').hasMatch(code) =>
        code,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

Future<bool> iosHomeShared() async {
  final group = await iosSystem?.appGroupPath();
  return group != null && isWithin(group, await appPath.homeDirPath);
}
