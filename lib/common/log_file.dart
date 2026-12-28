import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' show dirname;

/// Appends in order; a full file moves to `<path>.1`, keeping at most 2×[limit].
class LogFile {
  LogFile(this._path, {required this.limit});

  final Future<String> _path;
  final int limit;
  Future<void> _tail = Future.value();

  Future<void> append(String text) => _tail = _tail.then((_) => _write(text));

  Future<void> _write(String text) async {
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
