import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/models/models.dart';
import 'package:riverpod/riverpod.dart' show Provider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'core.dart';
import 'route_state.dart';
import 'routed_probe.dart';

part 'generated/outbound_ip.g.dart';

/// How a host whose Core carries no traffic, iOS before its VPN, reads the
/// address: the Core's direct dial follows a profile's DNS, which can need a
/// proxy the Core is not running.
final systemOutboundIpLookupProvider =
    Provider<Future<OutboundIpResult> Function()>(
      (ref) =>
          () => lookupOutboundIpOverSystem(request.dio),
    );

/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.
@Riverpod(keepAlive: true)
class OutboundIpProbe extends _$OutboundIpProbe
    with RoutedProbe<String, IpInfo> {
  @override
  RoutedProbeState<String, IpInfo> build() => buildProbe();

  /// A first launch can fail while iOS still asks for network access.
  @override
  bool get recheckFailures => true;

  @override
  List<Duration> get recheckDelays => const [
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(minutes: 1),
  ];

  @override
  Future<Map<String, ProbeAnswer<IpInfo>>> probe(
    String target,
    RouteState route,
  ) async {
    final proxyName = target == routedOutbound && !route.proxied
        ? directOutbound
        : target;
    final kept = state.entryOf(target).kept;
    final core = ref.read(coreHandlerProvider);
    final result = proxyName == directOutbound && !core.carriesTraffic
        ? (await ref.read(systemOutboundIpLookupProvider)()).copyWith(
            coreEpoch: route.coreEpoch,
            routeVersion: route.routeVersion,
          )
        : await lookupOutboundIp(core, proxyName, reuse: kept?.route);
    if (result.reused && kept != null) {
      return {
        target: ProbeAnswer(
          value: kept.value,
          route: kept.route,
          coreEpoch: result.coreEpoch,
          routeVersion: result.routeVersion,
        ),
      };
    }
    final value = parseOutboundIp(result);
    final exit = result.chains.firstOrNull;
    return {
      target: ProbeAnswer(
        value: value,
        route: result.route,
        coreEpoch: result.coreEpoch,
        routeVersion: result.routeVersion,
        timedOut: result.error == probeErrorTimeout,
      ),
      // A node leaves through the same address whatever it is asked for.
      if (value != null && exit != null && exit != target)
        exit: ProbeAnswer(
          value: value,
          coreEpoch: result.coreEpoch,
          routeVersion: result.routeVersion,
        ),
    };
  }
}
