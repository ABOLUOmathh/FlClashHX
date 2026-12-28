import 'dart:async';

import 'package:path/path.dart' show join;

import 'log_file.dart';
import 'path.dart';
import 'system.dart';

/// Uncaught errors appended to a file, for a build whose console nobody can
/// read: a full file moves to `<path>.1`, so at most twice [limit] is kept.
class ErrorLog {
  ErrorLog(
    Future<String> path, {
    int limit = 256 * 1024,
    DateTime Function()? now,
  }) : _file = LogFile(path, limit: limit),
       _now = now ?? DateTime.now;

  final LogFile _file;
  final DateTime Function() _now;

  Future<void> record(Object error, StackTrace? stack, {String? source}) {
    final time = _now().toUtc().toIso8601String();
    final head = source == null ? time : '$time $source';
    final trace = stack?.toString().trimRight() ?? '';
    return _file.append('$head\n$error\n${trace.isEmpty ? '' : '$trace\n'}\n');
  }
}

final ErrorLog? errorLog = system.isIOS
    ? ErrorLog(
        appPath.homeDirPath.then(
          (home) => join(home, 'logs', 'flutter_errors.log'),
        ),
      )
    : null;
