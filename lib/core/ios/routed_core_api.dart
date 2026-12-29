import 'dart:async';

import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
import 'package:fl_clash/enum/enum.dart';

/// The iOS app's two cores behind one API: what reads only files and text
/// asks the app's own core, everything about the running config asks [_live],
/// the tunnel's core while it carries the traffic.
final class RoutedCoreApi implements CoreApi {
  final CoreApi _app;
  final CoreApi Function() _live;
  final Future<void> Function(JsonMap applyParams) _onApplied;
  final Future<void> Function(JsonMap patch) _onPatched;
  final Future<void> Function(String group, String proxy) _onSelected;
  final bool Function() _onTunnel;
  final void Function(String step) _step;

  RoutedCoreApi({
    required CoreApi app,
    required CoreApi Function() live,
    required Future<void> Function(JsonMap applyParams) onApplied,
    required Future<void> Function(JsonMap patch) onPatched,
    required Future<void> Function(String group, String proxy) onSelected,
    bool Function()? onTunnel,
    void Function(String step)? step,
  }) : _app = app,
       _live = live,
       _onApplied = onApplied,
       _onPatched = onPatched,
       _onSelected = onSelected,
       _onTunnel = onTunnel ?? _never,
       _step = step ?? _quiet;

  static bool _never() => false;

  static void _quiet(String _) {}

  @override
  Future<void> init({required String home, int? sdkInt}) =>
      _live().init(home: home, sdkInt: sdkInt);

  @override
  Future<void> releaseMemory() => _live().releaseMemory();

  @override
  Future<CoreStats> stats({StatsView? view}) => _live().stats(view: view);

  @override
  Future<CapabilitiesInfo> capabilities() => _live().capabilities();

  @override
  Future<List<WarningInfo>> lastWarnings() => _live().lastWarnings();

  @override
  Future<void> debugCrash() => _live().debugCrash();

  @override
  Future<EngineStatus> engineStatus() => _live().engineStatus();

  @override
  Stream<EngineStatus> watchEngineStatus() => _live().watchEngineStatus();

  @override
  Future<MeshStatus> tailnetStatus() => _live().tailnetStatus();

  @override
  Stream<MeshStatus> watchTailnet() => _live().watchTailnet();

  @override
  Future<void> logoutTailnet() => _live().logoutTailnet();

  @override
  Future<void> loginTailnet() => _live().loginTailnet();

  @override
  Future<MeshPingResult> pingPeer(String addr, {required Duration timeout}) =>
      _live().pingPeer(addr, timeout: timeout);

  @override
  Future<void> startEngine() => _live().startEngine();

  @override
  Future<void> stopEngine() => _live().stopEngine();

  @override
  Future<ConfigApplyResult> applyConfig({
    required ApplyProfile profile,
    required Map<String, String> selection,
    required CoreOptionsArg options,
    required HostSettings host,
    required JsonMap tailscaleInbound,
    int? generation,
  }) async {
    final clock = _onTunnel() ? (Stopwatch()..start()) : null;
    if (clock != null) _step('config sent to the tunnel');
    final ConfigApplyResult result;
    try {
      result = await _live().applyConfig(
        profile: profile,
        selection: selection,
        options: options,
        host: host,
        tailscaleInbound: tailscaleInbound,
        generation: generation,
      );
    } catch (_) {
      if (clock != null) {
        _step(
          'config apply on the tunnel failed after ${clock.elapsedMilliseconds}ms',
        );
      }
      rethrow;
    }
    if (clock != null) {
      _step(
        'config applied on the tunnel after ${clock.elapsedMilliseconds}ms',
      );
    }
    await _onApplied(
      configApplyParams(
        profile: profile,
        selection: selection,
        options: options,
        host: host,
        tailscaleInbound: tailscaleInbound,
      ),
    );
    return result;
  }

  @override
  Future<int> patchConfig(ConfigPatch patch, {int? generation}) async {
    final seq = await _live().patchConfig(patch, generation: generation);
    await _onPatched(patch.toJson());
    return seq;
  }

  @override
  Future<GeneralStateDto> general() => _live().general();

  @override
  Future<TextOutput> decryptConfig(
    String profilePath,
    String key, {
    String? outputFile,
  }) => _app.decryptConfig(profilePath, key, outputFile: outputFile);

  @override
  Future<ProfilePreview> previewProfile(
    Recipe recipe, {
    bool document = false,
  }) => _app.previewProfile(recipe, document: document);

  @override
  Future<void> clearEffect(int profileId) => _live().clearEffect(profileId);

  @override
  Stream<ProxyUpdate> watchProxies() => _live().watchProxies();

  @override
  Future<SelectResult> selectProxy(String group, String proxy) async {
    final result = await _live().selectProxy(group, proxy);
    await _onSelected(group, proxy);
    return result;
  }

  @override
  Future<JsonMap?> proxyDefinition(String name) =>
      _live().proxyDefinition(name);

  @override
  Future<DelayResult> testDelay(
    String proxy, {
    String? url,
    int? timeout,
    Future<void>? abort,
  }) => _live().testDelay(proxy, url: url, timeout: timeout, abort: abort);

  @override
  Future<Map<int, String>> validateProxies(List<JsonMap> proxies) =>
      _app.validateProxies(proxies);

  @override
  Future<Map<int, String>> validateFilters(List<String> filters) =>
      _app.validateFilters(filters);

  @override
  Future<List<JsonMap>> convertSubscription(String profilePath) =>
      _app.convertSubscription(profilePath);

  @override
  Future<List<String>> encodeLinks(List<JsonMap> proxies) =>
      _app.encodeLinks(proxies);

  @override
  Future<List<List<JsonMap>>> decodeLinks(List<String> lines) =>
      _app.decodeLinks(lines);

  @override
  Future<List<ProviderInfo>> providers() => _live().providers();

  @override
  Future<ProviderInfo?> provider(String name) => _live().provider(name);

  @override
  Future<void> updateProvider(String name) => _live().updateProvider(name);

  @override
  Future<void> sideLoadProvider(String name, String data) =>
      _live().sideLoadProvider(name, data);

  @override
  Future<TextOutput> dumpRuleSet(String profilePath, {String? outputFile}) =>
      _app.dumpRuleSet(profilePath, outputFile: outputFile);

  @override
  Future<Object?> ruleList() => _live().ruleList();

  @override
  Future<RuleSetInfoDto> inspectRuleSet(String name, {String? url}) =>
      _live().inspectRuleSet(name, url: url);

  @override
  Future<void> updateGeo(String kind) => _live().updateGeo(kind);

  @override
  Stream<TrafficSample> watchTraffic({
    int? intervalMs,
    bool onlyProxy = false,
    bool changesOnly = false,
  }) => _live().watchTraffic(
    intervalMs: intervalMs,
    onlyProxy: onlyProxy,
    changesOnly: changesOnly,
  );

  @override
  Future<void> resetTraffic() => _live().resetTraffic();

  @override
  Future<UsageBatch> takeUsage() => _live().takeUsage();

  @override
  int? get readySession => _live().readySession;

  @override
  Future<void> ackUsage(int id) => _live().ackUsage(id);

  @override
  Future<void> stopUsage() => _live().stopUsage();

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) => _live().watchConnections(maxBatchMs: maxBatchMs, counters: counters);

  @override
  Future<void> closeConnections({List<int>? ids}) =>
      _live().closeConnections(ids: ids);

  @override
  Future<void> resetNetwork() => _live().resetNetwork();

  @override
  Future<void> updateNetwork({
    List<String>? dnsServers,
    bool interfaceChanged = false,
  }) => _live().updateNetwork(
    dnsServers: dnsServers,
    interfaceChanged: interfaceChanged,
  );

  @override
  Future<void> clearDnsCache() => _live().clearDnsCache();

  @override
  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug}) =>
      _live().watchLogs(level: level);

  @override
  Stream<({List<DnsEntry> entries, int dropped})> watchDns() =>
      _live().watchDns();

  @override
  Stream<RouteStampDto> watchRoute() => _live().watchRoute();

  @override
  Stream<List<CoreEventDto>> watchEvents({
    bool delays = false,
    bool state = false,
  }) => _live().watchEvents(delays: delays, state: state);

  @override
  Future<OutboundIp> outboundIp(
    String proxy,
    List<String> urls, {
    String? reuse,
    required int timeout,
    Duration? guard,
  }) => _live().outboundIp(
    proxy,
    urls,
    reuse: reuse,
    timeout: timeout,
    guard: guard,
  );

  @override
  Future<List<ServiceItem>> checkServices(
    String proxy,
    List<String> names, {
    required int timeout,
    Duration? guard,
  }) => _live().checkServices(proxy, names, timeout: timeout, guard: guard);

  @override
  Future<JsonMap?> mitmCertificate() => _app.mitmCertificate();

  @override
  Future<JsonMap> generateMitmCertificate() async {
    final made = await _app.generateMitmCertificate();
    if (_onTunnel()) {
      try {
        await _live().reloadMitmCertificate();
      } catch (error) {
        _step('the tunnel kept its mitm certificate: $error');
      }
    }
    return made;
  }

  @override
  Future<JsonMap?> reloadMitmCertificate() => _live().reloadMitmCertificate();

  @override
  Future<JsonMap> validateMitm(JsonMap config) => _app.validateMitm(config);

  @override
  Future<String> issueMitmCertificate(String host) =>
      _app.issueMitmCertificate(host);

  @override
  Future<Object?> runMitmScript(String name, {Duration? guard}) =>
      _live().runMitmScript(name, guard: guard);

  @override
  Future<Object?> mitmExchanges(int connectionId) =>
      _live().mitmExchanges(connectionId);

  @override
  Future<MitmQueryAnswer> mitmQuery({
    MitmFilter filter = const MitmFilter(),
    int? before,
    int? limit,
    int? since,
    bool facets = false,
    int? rateFrom,
  }) => _live().mitmQuery(
    filter: filter,
    before: before,
    limit: limit,
    since: since,
    facets: facets,
    rateFrom: rateFrom,
  );

  @override
  Future<Object?> mitmExchange(int id) => _live().mitmExchange(id);

  @override
  Future<Object?> mitmBody(int id, {required bool response}) =>
      _live().mitmBody(id, response: response);

  @override
  Future<T> readMitmModule<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    required T Function(JsonMap answer) read,
  }) => _app.readMitmModule<T>(
    text,
    arguments: arguments,
    attachments: attachments,
    language: language,
    read: read,
  );

  @override
  Future<JsonMap> mitmModuleStatus() => _live().mitmModuleStatus();

  @override
  Future<void> fetchMitmModule({String? name}) =>
      _live().fetchMitmModule(name: name);
}
