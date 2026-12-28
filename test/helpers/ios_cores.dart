import 'dart:async';

import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/desktop/model.dart';

final class FakeCoreApi implements CoreApi {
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
  Future<SelectResult> selectProxy(String group, String proxy) async {
    asked.add(#selectProxy);
    return (changed: true, seq: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    asked.add(invocation.memberName);
    return null;
  }
}

final class FakeCoreBackend extends CoreBackend {
  @override
  final FakeCoreApi api = FakeCoreApi();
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
