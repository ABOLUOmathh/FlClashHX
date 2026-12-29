import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/ios/routed_core_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records what it was asked; its untyped answers fail the caller's await.
final class _Recording implements CoreApi {
  final List<Symbol> asked = [];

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
  late List<JsonMap> patched;
  late List<String> selected;
  late RoutedCoreApi api;

  setUp(() {
    app = _Recording();
    tunnel = _Recording();
    live = app;
    applied = [];
    patched = [];
    selected = [];
    api = RoutedCoreApi(
      app: app,
      live: () => live,
      onApplied: (params) async => applied.add(params),
      onPatched: (patch) async => patched.add(patch),
      onSelected: (group, proxy) async => selected.add('$group=$proxy'),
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
      onPatched: (patch) async => patched.add(patch),
      onSelected: (group, proxy) async => selected.add('$group=$proxy'),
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

  group('a certificate made', () {
    late _Certifying madeBy;
    late _Certifying reloadedBy;
    late bool onTunnel;
    late List<String> steps;
    late RoutedCoreApi routed;

    setUp(() {
      madeBy = _Certifying();
      reloadedBy = _Certifying();
      onTunnel = true;
      steps = [];
      routed = RoutedCoreApi(
        app: madeBy,
        live: () => reloadedBy,
        onApplied: (_) async {},
        onPatched: (_) async {},
        onSelected: (_, _) async {},
        onTunnel: () => onTunnel,
        step: steps.add,
      );
    });

    test('while the tunnel runs is reloaded there', () async {
      expect(await routed.generateMitmCertificate(), {'fingerprint': 'new'});
      expect(madeBy.asked, [#generateMitmCertificate]);
      expect(reloadedBy.asked, [#reloadMitmCertificate]);
    });

    test('with the tunnel down asks only the app core', () async {
      onTunnel = false;
      await routed.generateMitmCertificate();
      expect(madeBy.asked, [#generateMitmCertificate]);
      expect(reloadedBy.asked, isEmpty);
    });

    test('still returns when the tunnel cannot reload it', () async {
      reloadedBy.reloads = false;
      expect(await routed.generateMitmCertificate(), {'fingerprint': 'new'});
      expect(steps, ['the tunnel kept its mitm certificate: Bad state: down']);
    });
  });

  test('a move onto the tunnel notes the config apply', () async {
    final steps = <String>[];
    var onTunnel = false;
    ConfigApplyResult? answer = ConfigApplyResult.fromJson(const {});
    final routed = RoutedCoreApi(
      app: app,
      live: () => _Applying(answer),
      onApplied: (params) async => applied.add(params),
      onPatched: (patch) async => patched.add(patch),
      onSelected: (group, proxy) async => selected.add('$group=$proxy'),
      onTunnel: () => onTunnel,
      step: steps.add,
    );
    Future<void> apply() => routed.applyConfig(
      profile: const FallbackProfile('none'),
      selection: const {},
      options: const CoreOptionsArg(testUrl: 'https://example.com'),
      host: _host,
      tailscaleInbound: const {},
    );

    await apply();
    expect(steps, isEmpty);
    onTunnel = true;
    await apply();
    answer = null;
    await expectLater(apply(), throwsStateError);

    expect(steps.map((step) => step.replaceAll(RegExp(r'\d+ms'), 'Nms')), [
      'config sent to the tunnel',
      'config applied on the tunnel after Nms',
      'config sent to the tunnel',
      'config apply on the tunnel failed after Nms',
    ]);
  });

  test('a config the core refuses is not handed over', () async {
    final routed = RoutedCoreApi(
      app: app,
      live: () => _Applying(null),
      onApplied: (params) async => applied.add(params),
      onPatched: (patch) async => patched.add(patch),
      onSelected: (group, proxy) async => selected.add('$group=$proxy'),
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

  test(
    'a patch the core takes is handed over for the tunnel snapshot',
    () async {
      final routed = RoutedCoreApi(
        app: app,
        live: () => _Applying(null),
        onApplied: (params) async => applied.add(params),
        onPatched: (patch) async => patched.add(patch),
        onSelected: (group, proxy) async => selected.add('$group=$proxy'),
      );

      expect(await routed.patchConfig(const ConfigPatch(allowLan: false)), 7);

      expect(patched, [const ConfigPatch(allowLan: false).toJson()]);
    },
  );

  test('a patch the core refuses is not handed over', () async {
    final routed = RoutedCoreApi(
      app: app,
      live: () => _Applying(null, patches: false),
      onApplied: (params) async => applied.add(params),
      onPatched: (patch) async => patched.add(patch),
      onSelected: (group, proxy) async => selected.add('$group=$proxy'),
    );

    await expectLater(
      routed.patchConfig(const ConfigPatch(mode: 'rule')),
      throwsStateError,
    );
    expect(patched, isEmpty);
  });

  test(
    'a node the core takes is handed over for the tunnel snapshot',
    () async {
      final routed = RoutedCoreApi(
        app: app,
        live: () => _Applying(null),
        onApplied: (params) async => applied.add(params),
        onPatched: (patch) async => patched.add(patch),
        onSelected: (group, proxy) async => selected.add('$group=$proxy'),
      );

      expect((await routed.selectProxy('GLOBAL', 'a')).seq, 3);
      await expectLater(
        RoutedCoreApi(
          app: app,
          live: () => _Applying(null, patches: false),
          onApplied: (params) async {},
          onPatched: (patch) async {},
          onSelected: (group, proxy) async => selected.add('$group=$proxy'),
        ).selectProxy('GLOBAL', 'b'),
        throwsStateError,
      );

      expect(selected, ['GLOBAL=a']);
    },
  );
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
  final bool patches;

  _Applying(this.answer, {this.patches = true});

  @override
  Future<int> patchConfig(ConfigPatch patch, {int? generation}) async =>
      patches ? 7 : throw StateError('refused');

  @override
  Future<SelectResult> selectProxy(String group, String proxy) async =>
      patches ? (changed: true, seq: 3) : throw StateError('refused');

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

final class _Certifying extends _Recording {
  bool reloads = true;

  @override
  Future<JsonMap> generateMitmCertificate() async {
    asked.add(#generateMitmCertificate);
    return {'fingerprint': 'new'};
  }

  @override
  Future<JsonMap?> reloadMitmCertificate() async {
    asked.add(#reloadMitmCertificate);
    return reloads ? {'fingerprint': 'new'} : throw StateError('down');
  }
}
