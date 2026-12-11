import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../profile/domain/user_profile.dart';
import '../../../profile/data/staging_profile_media.dart';
import '../../../profile/presentation/widgets/owner_cover_editor.dart';
import '../../../profile/presentation/widgets/owner_photo_menu.dart';
import '../../../profile/presentation/widgets/profile_header_card.dart';
import '../../../profile/presentation/widgets/profile_avatar.dart';

class HomeProfileHeader extends ConsumerWidget {
  const HomeProfileHeader({required this.profile, super.key});
  final UserProfile profile;

  Future<void> _openAvatar(BuildContext context, WidgetRef ref) async {
    final image = ref.read(
      ownerAvatarImageProvider((profile.id, profile.avatarUri)),
    );
    final action = await chooseProfilePhotoAction(
      context,
      hasPhoto: profile.avatarUri?.isNotEmpty ?? false,
      canView: image != null,
      canRemove:
          !ref.read(useStagingProfileMediaProvider) ||
          const bool.fromEnvironment('ENABLE_PROFILE_PHOTO_REMOVAL'),
    );
    if (!context.mounted || action == null) return;
    if (action == OwnerPhotoAction.view && image != null) {
      await viewProfileImage(context, 'Profile photo', image);
    } else {
      context.go('${AppRoutes.profileEdit}?photo=${action.name}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the current avatar ready for the contextual full-image view.
    ref.watch(ownerAvatarImageProvider((profile.id, profile.avatarUri)));
    return OwnerCoverEditor(
      profile: profile,
      builder: (cover) => ProfileHeaderCard(
        compact: true,
        displayName: profile.displayName,
        city: profile.city?.trim() ?? '',
        bio: profile.bio?.trim() ?? '',
        avatar: Semantics(
          button: true,
          label: 'Profile photo options',
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _openAvatar(context, ref),
            child: ProfileAvatar(
              radius: AppSpacing.lg + AppSpacing.xs,
              displayName: profile.displayName,
              avatarUri: profile.avatarUri,
              ownerId: profile.id,
            ),
          ),
        ),
        coverImage: cover.image,
        coverKey: cover.imageKey,
        coverAlignment: cover.alignment,
        onCoverTap: cover.open,
        profileAction: IconButton(
          tooltip: 'Edit profile',
          onPressed: () => context.go(AppRoutes.profileEdit),
          icon: const Icon(Icons.edit_outlined),
        ),
      ),
    );
  }
}
