import 'dart:io';

import 'package:firefly/Services/FileTypes.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/p2p/p2p_client.dart';
import 'package:firefly/Model/models.dart';
import 'package:path_provider/path_provider.dart';


class StorageService {
  StorageService(this._db, this._p2p);

  final AppDatabase _db;
  final P2pClient _p2p;

  static const maxAge = Duration(days: 30);

  String? mediaPath;

  Future<Directory> _dir() async {
    final p = mediaPath ??
        '${(await getApplicationSupportDirectory()).path}/media_cache';
    final d = Directory(p);
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<({String path, int size})> importFile(String src, String name,
      String id) async {
    final dir = await _dir();
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00]'), '_');
    final dest = '${dir.path}/$id-$safe';
    final tmp = (await getTemporaryDirectory()).path;
    final file = File(src);
    if (src.startsWith(tmp)) {
      try {
        await file.rename(dest);
      } on FileSystemException {
        await file.copy(dest);
      }
    } else {
      await file.copy(dest);
    }
    return (path: dest, size: await File(dest).length());
  }

  Future<void> deleteQuietly(String? path) async {
    if (path == null) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<int> purgeExpired() async {
    final cutoff = DateTime.now().subtract(maxAge);
    final rows = await _db.cachedBefore(cutoff.millisecondsSinceEpoch);
    var n = 0;
    for (final r in rows) {
      await deleteQuietly(r.localPath);
      await _db.markExpired(r.id);
      n++;
    }
    final orphanCutoff = DateTime.now().subtract(const Duration(days: 1));
    final dir = await _dir();
    final known = (await _db.cachedRows()).map((r) => r.localPath).whereType<
        String>().toSet();
    await for (final e in dir.list()) {
      if (e is File && !known.contains(e.path)) {
        final st = await e.stat();
        if (st.modified.isBefore(orphanCutoff)) {
          await deleteQuietly(e.path);
          n++;
        }
      }
    }
    return n;
  }

  Future<int> clearCache() async {
    final rows = await _db.cachedRows();
    for (final r in rows) {
      await deleteQuietly(r.localPath);
      await _db.markExpired(r.id);
    }
    return rows.length;
  }

  Future<StorageUsage> usage() async {
    var img = 0;
    var vid = 0;
    var other = 0;

    var imgCount = 0;
    var vidCount = 0;
    var otherCount = 0;

    final rows = await _db.cachedRows();

    for (final r in rows) {
      switch (enumAt(MsgKind.values, r.kind)) {
        case MsgKind.image:
          img += r.fileSize;
          imgCount++;

        case MsgKind.video:
          vid += r.fileSize;
          vidCount++;

        default:
          other += r.fileSize;
          otherCount++;
      }
    }

    return StorageUsage(
      images: img,
      videos: vid,
      files: other,
      imageCount: imgCount,
      videoCount: vidCount,
      fileCount: otherCount,
      cachedCount: rows.length,
      expiredCount: await _db.expiredCount(),
      exportedCount: await _db.exportedCount(),
    );
  }

  Future<String> export(MessageRow m) async {
    final path = m.localPath;
    if (path == null || !await File(path).exists()) throw StateError(
        'File is no longer in the cache');
    final name = m.fileName ?? 'file';
    final uri = await _p2p.exportFile(
        path: path, name: name, mime: m.mime ?? mimeForName(name));
    await _db.setExported(m.id, uri);
    return uri;
  }
}