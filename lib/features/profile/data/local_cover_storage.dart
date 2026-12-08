import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
  static const _maxInputBytes = 8 * 1024 * 1024;
  static const _maxOutputBytes = 1536 * 1024;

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
    if (await source.length() > _maxInputBytes) {
      throw const FormatException('Cover image is too large');
    }
    final original = await source.readAsBytes();
    for (final limit in [1200, 900, 640]) {
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(original),
        getTargetSize: (width, height) {
          if (width * height > 20 * 1000 * 1000) {
            throw const FormatException('Cover image dimensions are too large');
          }
          final scale = math.min(1.0, limit / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          // Encoding decoded pixels as a new PNG drops EXIF and other source
          // metadata. No source file is copied into the account's cache.
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          if (png == null || png.lengthInBytes > _maxOutputBytes) continue;
          final destination = await _file(owner);
          await destination.parent.create(recursive: true);
          final staging = await destination.parent.createTemp('cover-');
          try {
            final file = File(p.join(staging.path, 'cover.png'));
            await file.writeAsBytes(
              png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
              flush: true,
            );
            return await file.rename(destination.path);
          } finally {
            try {
              await staging.delete(recursive: true);
            } on FileSystemException {
              // The cache owns any leftovers. Cleanup cannot undo a rename.
            }
          }
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
    throw const FormatException('Cover image could not be compressed');
  }

  Future<void> remove(String owner) async {
    final file = await _file(owner);
    if (await file.exists()) await file.delete();
  }
}
