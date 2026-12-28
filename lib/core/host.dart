import 'package:fl_clash/models/models.dart';

import 'api/frame_channel.dart';

/// What the app process runs its own core through: the Android service, or the iOS runner.
abstract interface class CoreHost {
  SessionFrameChannel get frames;

  bool get startsVpn;

  /// Starts the core; an empty string means it runs, anything else is why it does not.
  Future<String> init();

  Future<String> syncState(SharedState state);
}
