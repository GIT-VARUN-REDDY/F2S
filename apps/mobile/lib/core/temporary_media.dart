import 'dart:io';

import 'package:path_provider/path_provider.dart';

enum TemporaryMediaKind {
  drawing('drawing-', 'pairzee-drawing.png'),
  voice('voice-', 'recording.m4a');

  const TemporaryMediaKind(this.prefix, this.fileName);
  final String prefix;
  final String fileName;
}

/// Owns only disposable files created by the whiteboard and voice recorder.
/// Picker inputs, user exports, downloads, and uploaded files are never pruned.
class TemporaryMedia {
  TemporaryMedia({
    Future<Directory> Function()? cacheDirectory,
    DateTime Function()? now,
  })  : _cacheDirectory = cacheDirectory ?? getTemporaryDirectory,
        _now = now ?? DateTime.now;

  static final shared = TemporaryMedia();
  static const maxAge = Duration(days: 1);
  static const handoffGrace = Duration(minutes: 15);
  static const maxRetainedPerKind = 12;
  static const _namespace = 'pairzee-media-v1';

  final Future<Directory> Function() _cacheDirectory;
  final DateTime Function() _now;

  Future<Directory> _root() async =>
      Directory('${(await _cacheDirectory()).path}/$_namespace');

  Future<File> create(TemporaryMediaKind kind) async {
    final root = await _root();
    // FileSystemEntity.type does not follow links here. Do not walk outside the
    // app-owned namespace if a stale directory has been replaced with a link.
    final type = await FileSystemEntity.type(root.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      await root.create(recursive: true);
    } else if (type != FileSystemEntityType.directory) {
      throw FileSystemException('Temporary media directory unavailable');
    }
    await _prune(root, kind);
    final folder = await root.createTemp(kind.prefix);
    return File('${folder.path}/${kind.fileName}');
  }

  /// Best-effort cleanup after an upload or Android share handoff. [file] must be a handle
  /// returned by [create], not a file picker path or the recorder's return path.
  Future<void> discard(File file, TemporaryMediaKind kind) async {
    try {
      final root = await _root();
      final folder = file.parent;
      if (folder.parent.path != root.path) return;
      if (!folder.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .last
          .startsWith(kind.prefix)) {
        return;
      }
      if (file.uri.pathSegments.last != kind.fileName) return;
      if (await FileSystemEntity.type(root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          await FileSystemEntity.type(folder.path, followLinks: false) !=
              FileSystemEntityType.directory) {
        return;
      }
      await _remove(folder, kind);
    } catch (_) {
      // Best effort: a missing platform cache directory or concurrent cleanup
      // must not produce an unhandled error after a successful upload/share.
    }
  }

  Future<void> _prune(Directory root, TemporaryMediaKind kind) async {
    try {
      final now = _now();
      final candidates = <(Directory, DateTime)>[];
      await for (final entry in root.list(followLinks: false)) {
        if (entry is! Directory) continue;
        if (!entry.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .last
            .startsWith(kind.prefix)) {
          continue;
        }
        final stat = await entry.stat();
        if (stat.type != FileSystemEntityType.directory) continue;
        final generated = File('${entry.path}/${kind.fileName}');
        final modified =
            await FileSystemEntity.type(generated.path, followLinks: false) ==
                    FileSystemEntityType.file
                ? await generated.lastModified()
                : stat.modified;
        candidates.add((entry, modified));
      }
      candidates.sort((a, b) => b.$2.compareTo(a.$2));
      for (var index = 0; index < candidates.length; index++) {
        final (folder, modified) = candidates[index];
        final age = now.difference(modified);
        if (age > maxAge ||
            (index >= maxRetainedPerKind - 1 && age > handoffGrace)) {
          await _remove(folder, kind);
        }
      }
    } on FileSystemException {
      // Scratch may already have been pruned by Android.
    }
  }

  Future<void> _remove(Directory folder, TemporaryMediaKind kind) async {
    // Never recursively delete: only our known generated filename, then the
    // directory if empty. Do not follow links or touch unrelated files.
    try {
      final entry = File('${folder.path}/${kind.fileName}');
      if (await FileSystemEntity.type(entry.path, followLinks: false) ==
          FileSystemEntityType.file) {
        await entry.delete();
      }
      await folder.delete();
    } on FileSystemException {
      // Already missing, or the directory contains a file this helper doesn't own.
    }
  }
}
