import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/database.dart';
import '../helpers/module_reads.dart';

const _page = '<!DOCTYPE html>\n<html><body>Install the app</body></html>';
const _module = '#!name=Ads\n[Rule]\nDOMAIN,ads.example.com,REJECT\n';

/// A site that answers a module only to a module client, over loopback.
void main() {
  late HttpServer server;
  late List<String?> agents;
  late bool pageOnly;
  late ProviderContainer container;

  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clashhx',
      version: '1.0.0',
      buildNumber: '1',
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final agent = request.headers.value(HttpHeaders.userAgentHeader);
      agents.add(agent);
      if (request.uri.path.startsWith('/moved/')) {
        await request.response.redirect(Uri.parse('/'));
        return;
      }
      final module = !pageOnly && agent == mitmModuleClientUas.first;
      request.response.headers.contentType = module
          ? ContentType.text
          : ContentType.html;
      request.response.write(module ? _module : _page);
      await request.response.close();
    });
  });

  tearDownAll(() => server.close(force: true));

  setUp(() async {
    final bindingOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = bindingOverrides);
    agents = [];
    pageOnly = false;
    final home = await Directory.systemTemp.createTemp('mitm_web_page');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    useTestDatabase();
    final mocks = coreMocks();
    stubModuleReads(mocks.api, (text, _) {
      if (text != _module) throw StateError('No reading for: $text');
      return moduleRead(
        meta: {'name': 'Ads'},
        rules: [
          {
            'line': 3,
            'rule': 'DOMAIN,ads.example.com',
            'policy': {'builtin': 'REJECT'},
          },
        ],
      );
    });
    container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    addTearDown(
      () => container.read(mitmModulesActionProvider.notifier).clean(),
    );
    globalState.container = container;
    container.listen(mitmModulesProvider, (_, _) {});
    container.listen(patchClashConfigProvider, (_, _) {});
  });

  String url() => 'http://127.0.0.1:${server.port}/AdBlock/Ads.conf';

  MitmModulesAction action() =>
      container.read(mitmModulesActionProvider.notifier);

  test(
    'a module link that answers a web page is fetched again as a module client',
    () async {
      final added = await action().addFromUrl(url());

      expect(agents, hasLength(2));
      expect(agents.last, 'Quantumult%20X/1.5.0');
      expect(added.url, url());
      await pumpEventQueue();
      expect(await db.database.mitmModulesDao.query().get(), hasLength(1));
    },
  );

  test('a module link that keeps answering a web page says so', () async {
    pageOnly = true;

    await expectLater(
      action().addFromUrl(url()),
      throwsA(
        isA<MessageException>().having(
          (error) => error.message,
          'message',
          currentAppLocalizations.mitmModuleIsWebPage,
        ),
      ),
    );
    expect(agents, hasLength(1 + mitmModuleClientUas.length));
    await pumpEventQueue();
    expect(await db.database.mitmModulesDao.query().get(), isEmpty);
  });

  test('a module link sent to its site\'s home page says so', () async {
    await expectLater(
      action().addFromUrl('http://127.0.0.1:${server.port}/moved/Ads.conf'),
      throwsA(
        isA<MessageException>().having(
          (error) => error.message,
          'message',
          currentAppLocalizations.mitmModuleSentHome,
        ),
      ),
    );
  });

  test('an update that answers a web page keeps the module it had', () async {
    final added = await action().addFromUrl(url());
    final kept = await mitmModuleText(added);
    pageOnly = true;

    await expectLater(
      action().updateModule(added),
      throwsA(isA<MessageException>()),
    );

    expect(await mitmModuleText(added), kept);
    expect(
      container.read(mitmModuleUpdateErrorsProvider)[added.id],
      currentAppLocalizations.mitmModuleIsWebPage,
    );
    pageOnly = false;
    await action().updateModule(added);
    expect(container.read(mitmModuleUpdateErrorsProvider), isEmpty);
  });
}
