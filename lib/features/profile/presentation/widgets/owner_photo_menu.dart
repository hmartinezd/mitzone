import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/staging_profile_media.dart';
import 'package:flutter/material.dart';

enum OwnerPhotoAction { view, change, remove }

Future<OwnerPhotoAction?> chooseProfilePhotoAction(
  BuildContext context, {
  required bool hasPhoto,
  required bool canView,
  required bool canRemove,
}) => showModalBottomSheet<OwnerPhotoAction>(
  context: context,
  showDragHandle: true,
  builder: (sheet) => SafeArea(
    top: false,
    child: ListView(
      shrinkWrap: true,
      children: [
        const ListTile(title: Text('Profile photo')),
        if (canView)
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('View profile photo'),
            onTap: () => Navigator.pop(sheet, OwnerPhotoAction.view),
          ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: Text(
            hasPhoto ? 'Change profile photo' : 'Choose profile photo',
          ),
          onTap: () => Navigator.pop(sheet, OwnerPhotoAction.change),
        ),
        if (hasPhoto && canRemove)
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Remove profile photo'),
            onTap: () => Navigator.pop(sheet, OwnerPhotoAction.remove),
          ),
      ],
    ),
  ),
);

Future<void> viewProfileImage(
  BuildContext context,
  String title,
  ImageProvider image,
) => showDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: Text(title),
    content: InteractiveViewer(
      child: Image(
        image: image,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Text('Photo unavailable'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: const Text('Close'),
      ),
    ],
  ),
);

final ownerAvatarImageProvider = Provider.autoDispose
    .family<ImageProvider?, (String, String?)>((ref, key) {
      final (owner, uri) = key;
      if (uri == null || uri.isEmpty) return null;
      if (uri == 'mitzone:avatar') {
        final media = ref
            .watch(
              stagingProfileMediaProvider((
                owner: owner,
                kind: ProfileMediaKind.avatar,
              )),
            )
            .asData
            ?.value;
        return media == null ? null : MemoryImage(media.bytes);
      }
      final file = File(uri);
      return file.existsSync() ? FileImage(file) : null;
    });
