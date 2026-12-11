import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_providers.dart';
import '../../profile/data/visitor_profile.dart';
import 'moment_photos_repository.dart';
import 'moments_repository.dart';

const experiencePageSize = 12;
typedef VisitorExperience = ({Moment moment, MomentPhotoSummary? photos});

final visitorExperiencesProvider = FutureProvider.autoDispose
    .family<List<VisitorExperience>, (VisitorTarget, int)>((ref, key) async {
      final viewer = ref.watch(authSessionProvider).asData?.value?.user.id;
      if (viewer == null) return [];
      final (visitor, page) = key;
      final client = ref.watch(momentsRepositoryProvider).client;
      final rows = await client
          .rpc(
            'list_visitor_experiences',
            params: {
              'p_peer': visitor.peer,
              'p_username': visitor.username,
              'p_offset': page * experiencePageSize,
            },
          )
          .select();
      return [
        for (final row in rows)
          (
            moment: parseMoment(row),
            photos: row['cover_id'] == null
                ? null
                : (
                    count: row['photo_count'] as int,
                    cover: (
                      id: row['cover_id'] as String,
                      revision: row['cover_revision'] as String,
                      isCover: true,
                    ),
                  ),
          ),
      ];
    });

final visitorExperiencePhotosProvider = FutureProvider.autoDispose
    .family<List<MomentPhoto>, (String, VisitorTarget)>((ref, key) {
      final viewer = ref.watch(authSessionProvider).asData?.value?.user.id;
      if (viewer == null) return [];
      return ref
          .watch(momentPhotosRepositoryProvider)
          .listForVisitor(key.$1, key.$2);
    });
