import 'dart:async';
import 'dart:math';

import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/desktop/model.dart';

import 'routed_core_api.dart';
import 'tunnel_status.dart';

/// The iOS app's cores: its own, always running for what reads only files,
/// and the tunnel's while the VPN is connected, which carries the traffic.
/// The tunnel's session drops whenever iOS suspends the app; that is waited
/// out and redialled, not reported as a crash.
final class IosCore extends CoreBackend {
  final CoreBackend _app;
  final CoreBackend Function() _newTunnel;
  final List<Duration> _redialAfter;
  final void Function(String step) _step;
  Timer? _redial;
  final StreamController<void> _runEnded = StreamController<void>.broadcast();
  final StreamController<void> _reattached = StreamController<void>.broadcast();
  late final StreamSubscription<TunnelStatus> _statuses;
  late final StreamSubscription<void> _resumes;
  StreamSubscription<String>? _tunnelLosses;
  CoreBackend? _tunnel;
  TunnelStatus _status = TunnelStatus.disconnected;
  bool _lost = false;
  bool _reattaching = false;
  Future<void> _lastOperation = Future<void>.value();
  int _lifecycleRevision = 0;

  @override
  late final CoreApi api;

  IosCore({
    required CoreBackend app,
    required CoreBackend Function() tunnel,
    required Stream<TunnelStatus> status,
    required Stream<void> resumed,
    required Future<void> Function(JsonMap applyParams) onApplied,
    required Future<void> Function(JsonMap patch) onPatched,
    required Future<void> Function(String group, String proxy) onSelected,
    List<Duration> redialAfter = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    void Function(String step)? step,
  }) : _app = app,
       _newTunnel = tunnel,
       _redialAfter = redialAfter,
       _step = step ?? _quiet {
    api = RoutedCoreApi(
      app: app.api,
      live: () => _tunnel?.api ?? _app.api,
      onApplied: onApplied,
      onPatched: onPatched,
      onSelected: onSelected,
      onTunnel: () => _tunnel != null,
      step: _step,
    );
    _statuses = status.listen(_onStatus);
    _resumes = resumed.listen((_) => unawaited(_reattach()));
  }

  static void _quiet(String _) {}

  @override
  Stream<String> get crashes => _app.crashes;

  /// The tunnel carried the traffic and has gone.
  Stream<void> get runEnded => _runEnded.stream;

  /// The tunnel's session is back after being lost, so feeds and state are
  /// to be asked again.
  Stream<void> get reattached => _reattached.stream;

  @override
  bool get carriesTraffic => _tunnel != null;

  @override
  int get lifecycleRevision => _lifecycleRevision;

  void _onStatus(TunnelStatus next) {
    _status = next;
    switch (next) {
      case TunnelStatus.connected:
        unawaited(_reattach());
      case TunnelStatus.disconnected when _tunnel != null:
        unawaited(
          _enqueue((_) async {
            await _dropTunnel();
            _runEnded.add(null);
            return null;
          }),
        );
      default:
        break;
    }
  }

  /// A session lost with the app open is dialled again after a growing pause.
  void _redialLater(int attempt) {
    _redial?.cancel();
    if (!_lost || _tunnel == null || _status != TunnelStatus.connected) {
      return;
    }
    _redial = Timer(_redialAfter[min(attempt, _redialAfter.length - 1)], () {
      unawaited(_reattach().then((_) => _redialLater(attempt + 1)));
    });
  }

  Future<void> _reattach() async {
    final tunnel = _tunnel;
    if (!_lost || _reattaching || tunnel == null) {
      return;
    }
    if (_status != TunnelStatus.connected) {
      return;
    }
    _reattaching = true;
    try {
      await tunnel.restart();
      await tunnel.api.engineStatus();
      if (_tunnel == tunnel) {
        _lost = false;
        _reattached.add(null);
      }
    } catch (_) {
      // Still out of reach; the next return to the app tries again.
    } finally {
      _reattaching = false;
    }
  }

  Future<CoreLifecycleResult> _enqueue(
    Future<CoreLifecycleOutcome?> Function(int revision) transition,
  ) {
    final revision = ++_lifecycleRevision;
    final result = _lastOperation.then((_) async {
      final outcome = await transition(revision);
      return CoreLifecycleResult(
        revision: revision,
        outcome: outcome ?? CoreLifecycleOutcome.applied,
      );
    });
    _lastOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<CoreLifecycleResult> start() => _enqueue((_) async {
    return (await _app.start()).outcome;
  });

  @override
  Future<CoreLifecycleResult> restart() => _enqueue((_) async {
    if (_status == TunnelStatus.connected) {
      await _app.start();
      final tunnel = _tunnel;
      if (tunnel == null) {
        await _attachTunnel();
      } else {
        await tunnel.restart();
        _lost = false;
      }
      return CoreLifecycleOutcome.applied;
    }
    await _dropTunnel();
    return (await _app.restart()).outcome;
  });

  Future<void> _attachTunnel() async {
    final tunnel = _tunnel = _newTunnel();
    _lost = false;
    _tunnelLosses = tunnel.crashes.listen((_) {
      _lost = true;
      _redialLater(0);
    });
    final clock = Stopwatch()..start();
    await tunnel.start();
    _step('tunnel core attached in ${clock.elapsedMilliseconds}ms');
  }

  Future<void> _dropTunnel() async {
    final tunnel = _tunnel;
    if (tunnel == null) {
      return;
    }
    _tunnel = null;
    _lost = false;
    _redial?.cancel();
    await _tunnelLosses?.cancel();
    _tunnelLosses = null;
    await tunnel.close();
  }

  @override
  Future<CoreLifecycleResult> close() => _enqueue((_) async {
    await _statuses.cancel();
    await _resumes.cancel();
    await _dropTunnel();
    await _app.close();
    await _runEnded.close();
    await _reattached.close();
    return null;
  });
}
