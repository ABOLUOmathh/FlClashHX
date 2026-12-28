import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' show dirname, join;

import 'path.dart';
import 'system.dart';

/// Uncaught errors appended to a file, for a build whose console nobody can
/// read: a full file moves to `<path>.1`, so at most twice [limit] is kept.
class ErrorLog {
  ErrorLog(this._path, {this.limit = 256 * 1024, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Future<String> _path;
  final int limit;
  final DateTime Function() _now;
  Future<void> _tail = Future.value();

  Future<void> record(Object error, StackTrace? stack, {String? source}) {
    final time = _now().toUtc().toIso8601String();
    final head = source == null ? time : '$time $source';
    final trace = stack?.toString().trimRight() ?? '';
    final text = '$head\n$error\n${trace.isEmpty ? '' : '$trace\n'}\n';
    return _tail = _tail.then((_) => _append(text));
  }

  Future<void> _append(String text) async {
    try {
      var bytes = utf8.encode(text);
      if (bytes.length > limit) {
        bytes = utf8.encode(
          '${utf8.decode(bytes.sublist(0, limit - 4), allowMalformed: true)}'
          '…\n\n',
        );
      }
      final path = await _path;
      final file = File(path);
      await Directory(dirname(path)).create(recursive: true);
      if (await file.exists() && await file.length() + bytes.length > limit) {
        await file.rename('$path.1');
      }
      await file.writeAsBytes(bytes, mode: FileMode.append, flush: true);
    } catch (_) {}
  }
}

final ErrorLog? errorLog = system.isIOS
    ? ErrorLog(
        appPath.homeDirPath.then(
          (home) => join(home, 'logs', 'flutter_errors.log'),
        ),
      )
    : null;
