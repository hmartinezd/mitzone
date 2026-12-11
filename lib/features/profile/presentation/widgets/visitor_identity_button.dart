import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/staging_profile_media.dart';
import '../other_user_profile_screen.dart';
import 'profile_avatar.dart';

class VisitorIdentityButton extends ConsumerWidget {
  const VisitorIdentityButton({
    required this.name,
    this.peer,
    this.username,
    this.avatarUri,
    this.legacyOpen,
    super.key,
  });

  final String name;
  final String? peer;
  final String? username;
  final String? avatarUri;
  final VoidCallback? legacyOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staging = ref.watch(useStagingProfileMediaProvider);
    return InkWell(
      onTap: staging
          ? () => openVisitorProfile(context, peer: peer, username: username)
          : legacyOpen,
      child: Row(
        children: [
          ProfileAvatar(
            displayName: name,
            avatarUri: avatarUri,
            ownerId: peer,
            radius: 24,
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(name, style: Theme.of(context).textTheme.titleMedium),
          ),
        ],
      ),
    );
  }
}
