import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'profile_image_encoder.dart';

final coverStorageProvider = Provider<LocalCoverStorage>((ref) {
  return LocalCoverStorage();
});

final localCoverProvider = FutureProvider.autoDispose.family<File?, String>((
  ref,
  owner,
) {
  return ref.watch(coverStorageProvider).read(owner);
});

/// Device-only preview storage. Originals never enter managed storage.
class LocalCoverStorage {
  LocalCoverStorage({Future<Directory> Function()? cacheDirectory})
    : _cacheDirectory = cacheDirectory ?? getApplicationCacheDirectory;

  final Future<Directory> Function() _cacheDirectory;
  Future<File> _file(String owner) async {
    if (owner.isEmpty) throw ArgumentError('A cover needs an owner');
    final key = base64Url.encode(utf8.encode(owner));
    return File(
      p.join((await _cacheDirectory()).path, 'home_covers', key, 'cover.png'),
    );
  }

  Future<File?> read(String owner) async {
    final file = await _file(owner);
    return await file.exists() ? file : null;
  }

  Future<File> replace(String owner, File source) async {
    final bytes = await encodeProfileImage(source);
    final destination = await _file(owner);
    await destination.parent.create(recursive: true);
    final staging = await destination.parent.createTemp('cover-');
    try {
      final file = File(p.join(staging.path, 'cover.png'));
      await file.writeAsBytes(bytes, flush: true);
      return await file.rename(destination.path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // Cache cleanup cannot undo the completed rename.
      }
    }
  }

  Future<void> remove(String owner) async {
    final file = await _file(owner);
    if (await file.exists()) await file.delete();
  }
}
