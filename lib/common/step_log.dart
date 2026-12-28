import 'dart:async';

import 'package:path/path.dart' show join;

import 'log_file.dart';
import 'path.dart';
import 'system.dart';

final _links = RegExp(
  r'''([a-zA-Z][a-zA-Z0-9+.-]*://)(?:[^/\s?#"'@]*@)?([^/\s?#"'@]+)[^\s"']*''',
);

/// Timed steps of a slow path, one line each, read off the device afterwards.
/// A link keeps only its scheme and host, as in the tunnel's own log.
class StepLog {
  StepLog(
    Future<String> path, {
    int limit = 256 * 1024,
    DateTime Function()? now,
  }) : _file = LogFile(path, limit: limit),
       _now = now ?? DateTime.now;

  final LogFile _file;
  final DateTime Function() _now;

  Future<void> write(String step) {
    final text = step.replaceAllMapped(
      _links,
      (link) => '${link[1]}${link[2]}/…',
    );
    return _file.append('${_now().toUtc().toIso8601String()} $text\n');
  }
}

final StepLog? iosStartLog = system.isIOS
    ? StepLog(
        appPath.homeDirPath.then((home) => join(home, 'logs', 'ios_start.log')),
      )
    : null;

void noteIosStart(String step) => unawaited(iosStartLog?.write(step));
