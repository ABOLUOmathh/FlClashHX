import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/ios/routed_core_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records what it was asked; its untyped answers fail the caller's await.
final class _Recording implements CoreApi {
  final List<Symbol> asked = [];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    asked.add(invocation.memberName);
    return null;
  }
}

void _ask(void Function() call) {
  try {
    call();
  } on TypeError {
    return;
  }
}

const _host = HostSettings(
  externalController: '',
  secret: '',
  externalControllerCors: ControllerCorsArg(
    allowOrigins: [],
    allowPrivateNetwork: false,
  ),
  hostCredential: '',
);

void main() {
  late _Recording app;
  late _Recording tunnel;
  late CoreApi live;
  late List<JsonMap> applied;
  late RoutedCoreApi api;

  setUp(() {
    app = _Recording();
    tunnel = _Recording();
    live = app;
    applied = [];
    api = RoutedCoreApi(
      app: app,
      live: () => live,
      onApplied: (params) async => applied.add(params),
    );
  });

  test('the offline methods always ask the app core', () {
    live = tunnel;

    _ask(() => api.decryptConfig('p', 'k'));
    _ask(() => api.previewProfile(const Recipe(source: '/p.yaml')));
    _ask(() => api.validateProxies([]));
    _ask(() => api.validateFilters([]));
    _ask(() => api.convertSubscription('p'));
    _ask(() => api.encodeLinks([]));
    _ask(() => api.decodeLinks([]));
    _ask(() => api.dumpRuleSet('p'));
    _ask(() => api.validateMitm({}));
    _ask(() => api.mitmCertificate());
    _ask(() => api.generateMitmCertificate());
    _ask(() => api.issueMitmCertificate('example.com'));
    _ask(() => api.readMitmModule<int>('', read: (_) => 0));

    expect(app.asked, [
      for (final name in [
        'decryptConfig',
        'previewProfile',
        'validateProxies',
        'validateFilters',
        'convertSubscription',
        'encodeLinks',
        'decodeLinks',
        'dumpRuleSet',
        'validateMitm',
        'mitmCertificate',
        'generateMitmCertificate',
        'issueMitmCertificate',
        'readMitmModule',
      ])
        Symbol(name),
    ]);
    expect(tunnel.asked, isEmpty);
  });

  test('live methods follow the core that carries the traffic', () {
    _ask(() => api.selectProxy('GLOBAL', 'a'));
    live = tunnel;
    _ask(() => api.selectProxy('GLOBAL', 'b'));
    _ask(() => api.inspectRuleSet('ads'));
    _ask(() => api.watchConnections());

    expect(app.asked, [#selectProxy]);
    expect(tunnel.asked, [#selectProxy, #inspectRuleSet, #watchConnections]);
  });

  test('an applied config is handed over for the tunnel snapshot', () async {
    final answer = ConfigApplyResult.fromJson(const {});
    final routed = RoutedCoreApi(
      app: app,
      live: () => _Applying(answer),
      onApplied: (params) async => applied.add(params),
    );

    final result = await routed.applyConfig(
      profile: const FallbackProfile('none'),
      selection: const {'GLOBAL': 'a'},
      options: const CoreOptionsArg(testUrl: 'https://example.com'),
      host: _host,
      tailscaleInbound: const {},
    );

    expect(result, same(answer));
    expect(applied, [
      configApplyParamsFor(const {'GLOBAL': 'a'}),
    ]);
  });

  test('a config the core refuses is not handed over', () async {
    final routed = RoutedCoreApi(
      app: app,
      live: () => _Applying(null),
      onApplied: (params) async => applied.add(params),
    );

    await expectLater(
      routed.applyConfig(
        profile: const FallbackProfile('none'),
        selection: const {},
        options: const CoreOptionsArg(testUrl: 'https://example.com'),
        host: _host,
        tailscaleInbound: const {},
      ),
      throwsStateError,
    );
    expect(applied, isEmpty);
  });
}

JsonMap configApplyParamsFor(Map<String, String> selection) => {
  'source': {
    'fallback': {
      'reason': 'none',
      'selection': selection,
      'options': const CoreOptionsArg(testUrl: 'https://example.com').toJson(),
      'host': _host.toJson(),
      'tailscaleInbound': const <String, Object?>{},
    },
  },
};

final class _Applying extends _Recording {
  final ConfigApplyResult? answer;

  _Applying(this.answer);

  @override
  Future<ConfigApplyResult> applyConfig({
    required ApplyProfile profile,
    required Map<String, String> selection,
    required CoreOptionsArg options,
    required HostSettings host,
    required JsonMap tailscaleInbound,
    int? generation,
  }) async => answer ?? (throw StateError('refused'));
}
