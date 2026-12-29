import 'package:fl_clash/common/mitm_pressure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime(2026, 12, 30, 8);
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));

  test('a rising mitm pressure shows its banner once', () {
    final notice = MitmPressureNotice();

    expect(notice.take(2, at(0)), MitmPressureBanner.noBodies);
    expect(notice.take(2, at(1)), isNull);
    expect(notice.take(3, at(2)), MitmPressureBanner.relay);
    expect(notice.take(1, at(3)), isNull);
  });

  test('an eased mitm pressure says so once', () {
    final notice = MitmPressureNotice();

    expect(notice.take(0, at(0)), isNull);
    expect(notice.take(1, at(1)), MitmPressureBanner.noScripts);
    expect(notice.take(0, at(2)), MitmPressureBanner.eased);
    expect(notice.take(0, at(3)), isNull);
  });

  test('a level that comes back within ten seconds is not shown again', () {
    final notice = MitmPressureNotice();

    expect(notice.take(2, at(0)), MitmPressureBanner.noBodies);
    expect(notice.take(0, at(2)), MitmPressureBanner.eased);
    expect(notice.take(2, at(4)), isNull);
    expect(notice.take(0, at(6)), isNull);
    expect(notice.take(2, at(11)), MitmPressureBanner.noBodies);
  });
}
