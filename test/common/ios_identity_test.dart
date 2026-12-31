import 'package:fl_clash/common/ios_identity.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _signed = IosIdentity(
  appGroup: 'group.a.b',
  derived: false,
  tunnelBundle: 'a.b.tunnel',
);

void main() {
  group('resign text', resignTextTests);

  test('a derived group warns', () {
    expect(
      iosResignWarning(
        const IosIdentity(
          appGroup: 'group.a.b',
          derived: true,
          tunnelBundle: 'a.b.tunnel',
        ),
      ),
      isTrue,
    );
  });

  test('a signed group the tunnel shares does not warn', () {
    expect(iosResignWarning(_signed), isFalse);
    expect(
      iosResignWarning(
        IosIdentity.fromMap(const {
          'appGroup': 'group.a.b',
          'derived': false,
          'tunnelBundle': 'a.b.tunnel',
          'tunnelGroup': 'group.a.b',
        }),
      ),
      isFalse,
    );
  });

  test('a tunnel signed into another group warns', () {
    expect(
      iosResignWarning(
        IosIdentity.fromMap(const {
          'appGroup': 'group.a.b',
          'derived': false,
          'tunnelBundle': 'a.b.tunnel',
          'tunnelGroup': 'group.other',
        }),
      ),
      isTrue,
    );
  });

  test('no memory record yet decides nothing', () {
    expect(iosStrictTier(null), isNull);
    expect(iosStrictTier(const {}), isNull);
  });

  test('a limit the system kept is the strict tier', () {
    expect(iosStrictTier(const {'limit_mib': 50}), isTrue);
  });

  test('a raised limit is not', () {
    expect(iosStrictTier(const {'limit_mib': 200}), isFalse);
  });

  test('identity reads from the channel map', () {
    final identity = IosIdentity.fromMap(const {
      'appGroup': 'group.a.b',
      'derived': true,
      'tunnelBundle': 'a.b.tunnel',
    });
    expect(
      [identity.appGroup, identity.derived, identity.tunnelBundle],
      ['group.a.b', true, 'a.b.tunnel'],
    );
  });
}

void resignTextTests() {
  final zh = lookupAppLocalizations(const Locale('zh'));

  test('a guessed group names the guess', () {
    expect(
      iosResignText(
        zh,
        const IosIdentity(
          appGroup: 'group.a.b',
          derived: true,
          tunnelBundle: 'a.b.tunnel',
        ),
      ),
      contains('推算的名称 group.a.b'),
    );
  });

  test('groups that differ name both', () {
    final text = iosResignText(
      zh,
      const IosIdentity(
        appGroup: 'group.a.b',
        derived: false,
        tunnelBundle: 'a.b.tunnel',
        tunnelGroup: 'group.other',
      ),
    );
    expect(text, allOf(contains('group.a.b'), contains('group.other')));
  });
}
