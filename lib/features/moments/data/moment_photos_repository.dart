import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';
import '../../profile/data/avatar_picker.dart';
import '../../profile/data/visitor_profile.dart';
import '../../profile/data/profile_image_encoder.dart';
import 'moments_repository.dart';

const momentPhotoLimit = 10;
typedef MomentPhoto = ({String id, String revision, bool isCover});
typedef MomentPhotoSummary = ({int count, MomentPhoto cover});
typedef MomentPhotoImage = ({
  MomentPhoto photo,
  bool thumbnail,
  VisitorTarget? visitor,
});

final momentPhotosEnabledProvider = Provider<bool>(
  (ref) =>
      const bool.fromEnvironment('ENABLE_MOMENT_PHOTOS') &&
      ref.watch(myMomentsEnabledProvider),
);

final momentPhotoPickerProvider = Provider<AvatarPicker>(
  (_) => ImagePickerAvatarPicker(
    ImagePicker(),
    maxWidth: 1200,
    maxHeight: 1200,
    requestFullMetadata: false,
  ),
);

final momentPhotosRepositoryProvider = Provider<MomentPhotosRepository>(
  (_) => MomentPhotosRepository(Supabase.instance.client),
);

final momentPhotosProvider = FutureProvider.autoDispose
    .family<List<MomentPhoto>, String>((ref, moment) {
      if (ref.watch(authSessionProvider).asData?.value == null) return [];
      return ref.watch(momentPhotosRepositoryProvider).list(moment);
    });

final momentPhotoSummariesProvider = FutureProvider.autoDispose
    .family<Map<String, MomentPhotoSummary>, String>((ref, key) {
      if (ref.watch(authSessionProvider).asData?.value == null || key.isEmpty) {
        return {};
      }
      return ref
          .watch(momentPhotosRepositoryProvider)
          .summaries(key.split(','));
    });

final momentPhotoImageProvider = FutureProvider.autoDispose
    .family<Uint8List?, MomentPhotoImage>((ref, image) {
      if (ref.watch(authSessionProvider).asData?.value == null) return null;
      return ref
          .watch(momentPhotosRepositoryProvider)
          .read(
            image.photo.id,
            thumbnail: image.thumbnail,
            visitor: image.visitor,
          );
    });

enum MomentPhotoAction { add, replace, remove, move, cover }

class MomentPhotosRepository {
  const MomentPhotosRepository(this.client);
  final SupabaseClient client;

  Future<List<MomentPhoto>> list(String moment) async {
    final rows = await client
        .rpc('list_moment_photos', params: {'p_moment': moment})
        .select();
    return _parsePhotos(rows);
  }

  Future<List<MomentPhoto>> listForVisitor(
    String moment,
    VisitorTarget visitor,
  ) async {
    final rows = await client
        .rpc(
          'list_visitor_experience_photos',
          params: {
            'p_moment': moment,
            'p_peer': visitor.peer,
            'p_username': visitor.username,
          },
        )
        .select();
    return _parsePhotos(rows);
  }

  List<MomentPhoto> _parsePhotos(List<Map<String, dynamic>> rows) => [
    for (final row in rows)
      (
        id: row['id'] as String,
        revision: row['revision'] as String,
        isCover: row['is_cover'] == true,
      ),
  ];

  Future<Map<String, MomentPhotoSummary>> summaries(
    List<String> moments,
  ) async {
    final rows = await client
        .rpc('moment_photo_summaries', params: {'p_moments': moments})
        .select();
    return {
      for (final row in rows)
        row['moment_id'] as String: (
          count: row['count'] as int,
          cover: (
            id: row['cover_id'] as String,
            revision: row['revision'] as String,
            isCover: true,
          ),
        ),
    };
  }

  Future<Uint8List?> read(
    String photo, {
    required bool thumbnail,
    VisitorTarget? visitor,
  }) async {
    try {
      final response = await client.functions.invoke(
        'moment-photos',
        body: {
          'action': 'read',
          'photo': photo,
          'thumbnail': thumbnail,
          if (visitor != null)
            'visitor': {'peer': visitor.peer, 'username': visitor.username},
        },
      );
      return response.data as Uint8List;
    } on FunctionException catch (failure) {
      if (failure.status == 404 ||
          (visitor != null && [401, 403].contains(failure.status))) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> change(
    String moment,
    MomentPhotoAction action, {
    String? photo,
    File? source,
    int? direction,
  }) async {
    final user = client.auth.currentUser?.id;
    if (user == null) throw StateError('Sign-in required');
    final png = source == null
        ? null
        : await encodeProfileImage(source, maxBytes: 768 * 1024);
    final thumbnail = source == null
        ? null
        : await encodeProfileImage(source, maxEdge: 320, maxBytes: 48 * 1024);
    if (client.auth.currentUser?.id != user) {
      throw StateError('Account changed');
    }
    await client.functions.invoke(
      'moment-photos',
      body: {
        'moment': moment,
        'action': action.name,
        'photo': photo,
        'png': png == null ? null : base64Encode(png),
        'thumbnail': thumbnail == null ? null : base64Encode(thumbnail),
        'direction': direction,
      },
    );
  }
}
