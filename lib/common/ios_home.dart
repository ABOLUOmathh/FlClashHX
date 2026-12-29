import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart';

import 'print.dart';

const _adoptedMark = '.adopted';
const _backupSuffix = '.1a-backup';

/// The home the app should use, moving 1a's data out of [legacy] into the
/// app group the tunnel also reads. The copy is checked before it is taken,
/// and [legacy] is kept under a backup name rather than deleted.
Future<String> adoptIosHome({
  required Directory legacy,
  required Directory shared,
}) async {
  final home = Directory(join(shared.path, 'home'));
  final mark = File(join(home.path, _adoptedMark));
  if (await mark.exists()) {
    return home.path;
  }
  if (await _holdsUserData(home) || !await _holdsData(legacy)) {
    await mark.create(recursive: true);
    return home.path;
  }
  final partial = Directory(join(shared.path, 'home.partial'));
  try {
    if (await partial.exists()) {
      await partial.delete(recursive: true);
    }
    await _copyTree(legacy, partial);
    if (!await _sameTree(legacy, partial)) {
      throw const FileSystemException('the copied home differs from the old');
    }
    if (await home.exists()) {
      await home.delete(recursive: true);
    }
    await partial.rename(home.path);
    await mark.create();
  } catch (error) {
    commonPrint.log('ios home kept in place: $error', logLevel: LogLevel.error);
    if (await partial.exists()) {
      await partial.delete(recursive: true);
    }
    return legacy.path;
  }
  try {
    await legacy.rename(await _freeName('${legacy.path}$_backupSuffix'));
  } catch (error) {
    commonPrint.log(
      'ios home backup not set aside: $error',
      logLevel: LogLevel.error,
    );
  }
  return home.path;
}

/// Puts 1a's backed up home back in place, setting the app group's home
/// aside; null when there is no backup or [legacy] already holds data.
Future<String?> restoreIosHomeBackup({
  required Directory legacy,
  required Directory shared,
}) async {
  final backup = Directory('${legacy.path}$_backupSuffix');
  if (!await backup.exists() || await _holdsData(legacy)) {
    return null;
  }
  if (await legacy.exists()) {
    await legacy.delete();
  }
  final home = Directory(join(shared.path, 'home'));
  if (await home.exists()) {
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    await home.rename(
      await _freeName(join(shared.path, 'home.rolled-back-$stamp')),
    );
  }
  await backup.rename(legacy.path);
  return legacy.path;
}

Future<bool> _holdsData(Directory directory) async =>
    await directory.exists() && !await directory.list().isEmpty;

/// The tunnel writes its logs and records into the shared home even before
/// the app has moved its data in.
Future<bool> _holdsUserData(Directory home) async =>
    await home.exists() &&
    await home.list().any((entry) {
      final name = basename(entry.path);
      return name != 'logs' && name != 'ios' && !name.startsWith('.');
    });

Future<String> _freeName(String path) async {
  var candidate = path;
  for (
    var n = 2;
    await FileSystemEntity.type(candidate) != FileSystemEntityType.notFound;
    n++
  ) {
    candidate = '$path.$n';
  }
  return candidate;
}

Future<void> _copyTree(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final entity in from.list(followLinks: false)) {
    final target = join(to.path, basename(entity.path));
    switch (entity) {
      case Directory():
        await _copyTree(entity, Directory(target));
      case File():
        await entity.copy(target);
      case Link():
        await Link(target).create(await entity.target());
    }
  }
}

Future<bool> _sameTree(Directory a, Directory b) async {
  final left = await _sizes(a);
  final right = await _sizes(b);
  return left.length == right.length &&
      left.entries.every((entry) => right[entry.key] == entry.value);
}

Future<Map<String, int>> _sizes(Directory root) async => {
  await for (final entity in root.list(recursive: true, followLinks: false))
    relative(entity.path, from: root.path): entity is File
        ? await entity.length()
        : -1,
};
