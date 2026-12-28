import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';

typedef _Wording = ({RegExp pattern, String Function(Match) text});

/// The Core words its warnings in English; the ones a profile commonly
/// meets are matched by their fixed text.
List<_Wording> _wordingsOf(AppLocalizations l10n) => [
  (
    pattern: RegExp(
      r'^`fingerprint` is used for TLS certificate pinning\. If you need to '
      r'specify the browser fingerprint, use `client-fingerprint`$',
    ),
    text: (_) => l10n.configWarningFingerprintPin,
  ),
  (
    pattern: RegExp(r"^proxy type '(.+)' is not supported by this core$"),
    text: (m) => l10n.configWarningProxyTypeUnsupported(m[1]!),
  ),
  (
    pattern: RegExp(r"^proxy type '(.+)' is not implemented yet$"),
    text: (m) => l10n.configWarningProxyTypeNotImplemented(m[1]!),
  ),
  (
    pattern: RegExp(
      r'^every member is unsupported, connections through this group are '
      r'refused$',
    ),
    text: (_) => l10n.configWarningGroupRefused,
  ),
  (
    pattern: RegExp(r'^dropped quarantined members: (.+)$'),
    text: (m) => l10n.configWarningMembersDropped(m[1]!),
  ),
  (
    pattern: RegExp(r"^default-selected '(.+)' is unsupported and ignored$"),
    text: (m) => l10n.configWarningDefaultIgnored(m[1]!),
  ),
  (
    pattern: RegExp(
      r'^rule script \[(.+)\] not found, so the rule never matches$',
    ),
    text: (m) => l10n.configWarningRuleScriptMissing(m[1]!),
  ),
  (
    pattern: RegExp(r'^key is not supported by this core and is ignored$'),
    text: (_) => l10n.configWarningKeyIgnored,
  ),
];

/// What [warning] says in [l10n]'s language, led by the node or listener it
/// is about unless [named] is false.
String configWarningText(
  AppLocalizations l10n,
  ConfigWarning warning, {
  bool named = true,
}) {
  final statement = warning.statement;
  String? text;
  for (final wording in _wordingsOf(l10n)) {
    final match = wording.pattern.firstMatch(statement);
    if (match != null) {
      text = wording.text(match);
      break;
    }
  }
  text ??= l10n.configWarningFromCore(statement);
  final name = warning.subject?.name;
  return named && name != null ? '$name: $text' : text;
}

/// One row for a group of warnings that say the same: a single one with its
/// place, several by what they share and how many.
({String text, String detail}) configWarningRow(
  AppLocalizations l10n,
  List<ConfigWarning> group,
) {
  final first = group.first;
  if (group.length == 1) {
    return (text: configWarningText(l10n, first), detail: first.path);
  }
  final nodes = group.every((item) => item.subject?.kind == 'node');
  return (
    text: configWarningText(l10n, first, named: false),
    detail: nodes
        ? l10n.configWarningNodes(group.length)
        : l10n.configWarningPlaces(group.length),
  );
}
