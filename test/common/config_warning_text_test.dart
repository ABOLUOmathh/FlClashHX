import 'package:fl_clash/common/config_warning_text.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

ConfigWarning _warning(String statement, {String? node}) => ConfigWarning(
  level: ConfigWarningLevel.warning,
  path: 'proxies.x',
  message: node == null ? statement : '$node: $statement',
  subject: node == null ? null : (kind: 'node', name: node),
);

void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));
  final en = lookupAppLocalizations(const Locale('en'));

  test('a fingerprint used as a browser name reads in Chinese', () {
    final warning = _warning(
      '`fingerprint` is used for TLS certificate pinning. If you need to '
      'specify the browser fingerprint, use `client-fingerprint`',
      node: 'HK 01',
    );

    expect(
      configWarningText(zh, warning),
      'HK 01: ${zh.configWarningFingerprintPin}',
    );
    expect(
      configWarningText(zh, warning, named: false),
      zh.configWarningFingerprintPin,
    );
  });

  test('the common warnings carry their names into Chinese', () {
    final cases = {
      "proxy type 'easytier' is not supported by this core": zh
          .configWarningProxyTypeUnsupported('easytier'),
      "proxy type 'wireguard' is not implemented yet": zh
          .configWarningProxyTypeNotImplemented('wireguard'),
      'every member is unsupported, connections through this group are '
              'refused':
          zh.configWarningGroupRefused,
      'dropped quarantined members: a, b': zh.configWarningMembersDropped(
        'a, b',
      ),
      "default-selected 'HK' is unsupported and ignored": zh
          .configWarningDefaultIgnored('HK'),
      'rule script [pick] not found, so the rule never matches': zh
          .configWarningRuleScriptMissing('pick'),
      'key is not supported by this core and is ignored':
          zh.configWarningKeyIgnored,
    };
    for (final MapEntry(key: statement, value: text) in cases.entries) {
      expect(configWarningText(zh, _warning(statement)), text);
    }
    expect(
      zh.configWarningProxyTypeUnsupported('easytier'),
      contains('easytier'),
    );
  });

  test('any other warning keeps the Core words behind a note', () {
    final warning = _warning('something new', node: 'JP');

    expect(configWarningText(zh, warning), 'JP: 内核提示：something new');
    expect(configWarningText(en, warning), 'JP: something new');
  });

  test('a row says one warning with its place and a group once', () {
    const fingerprint =
        '`fingerprint` is used for TLS certificate pinning. If you need to '
        'specify the browser fingerprint, use `client-fingerprint`';

    expect(configWarningRow(zh, [_warning(fingerprint, node: 'HK')]), (
      text: 'HK: ${zh.configWarningFingerprintPin}',
      detail: 'proxies.x',
    ));
    expect(
      configWarningRow(zh, [
        _warning(fingerprint, node: 'HK'),
        _warning(fingerprint, node: 'JP'),
      ]),
      (text: zh.configWarningFingerprintPin, detail: zh.configWarningNodes(2)),
    );
    expect(configWarningRow(zh, [_warning('odd'), _warning('odd')]), (
      text: '内核提示：odd',
      detail: zh.configWarningPlaces(2),
    ));
  });
}
