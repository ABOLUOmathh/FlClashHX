enum MitmPressureBanner { noScripts, noBodies, relay, eased }

/// A banner as the level rises and one as it eases, each at most once in [repeat].
final class MitmPressureNotice {
  MitmPressureNotice({this.repeat = const Duration(seconds: 10)});

  final Duration repeat;
  int _level = 0;
  final _shown = <MitmPressureBanner, DateTime>{};

  MitmPressureBanner? take(int level, DateTime now) {
    final before = _level;
    _level = level;
    final banner = switch (level) {
      _ when level <= before && level > 0 => null,
      0 when before > 0 => MitmPressureBanner.eased,
      1 => MitmPressureBanner.noScripts,
      2 => MitmPressureBanner.noBodies,
      >= 3 => MitmPressureBanner.relay,
      _ => null,
    };
    if (banner == null) return null;
    final last = _shown[banner];
    if (last != null && now.difference(last) < repeat) return null;
    _shown[banner] = now;
    return banner;
  }
}
