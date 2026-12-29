import 'dart:async';

import 'package:fl_clash/models/models.dart';

/// Asks once a module on runs scripts; iOS prompts only the first time.
class ScriptNotificationAsk {
  final Future<void> Function() _ask;
  bool _asked = false;

  ScriptNotificationAsk(this._ask);

  void take(Iterable<MitmModule> modules) {
    if (_asked ||
        !modules.any((module) => module.enabled && module.scripts > 0)) {
      return;
    }
    _asked = true;
    unawaited(_ask());
  }
}
