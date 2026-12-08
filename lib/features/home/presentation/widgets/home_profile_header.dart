import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/valinor_colors.dart';
import '../../../../core/identity/current_user_provider.dart';
import '../../../profile/data/local_cover_storage.dart';
import '../../../profile/data/profile_providers.dart';
import '../../../profile/domain/user_profile.dart';
import '../../../profile/presentation/widgets/profile_avatar.dart';

class HomeProfileHeader extends ConsumerStatefulWidget {
  const HomeProfileHeader({required this.profile, super.key});
  final UserProfile profile;

  @override
  ConsumerState<HomeProfileHeader> createState() => _HomeProfileHeaderState();
}

class _HomeProfileHeaderState extends ConsumerState<HomeProfileHeader> {
  bool _busy = false;
  int _coverRevision = 0;

  Future<void> _changeCover(File? previous) async {
    final owner = widget.profile.id;
    final storage = ref.read(coverStorageProvider);
    final picker = ref.read(coverPickerProvider);
    setState(() => _busy = true);
    try {
      final choice = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Cover photo'),
                subtitle: Text('Saved only on this device.'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(previous == null ? 'Choose photo' : 'Change photo'),
                onTap: () => Navigator.pop(sheet, true),
              ),
              if (previous != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Remove cover photo'),
                  onTap: () => Navigator.pop(sheet, false),
                ),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      final image = choice ? await picker.pickFromGallery() : null;
      if (choice && image == null) return;
      if (!mounted || ref.read(currentUserIdProvider).value != owner) return;

      if (image == null) {
        await storage.remove(owner);
      } else {
        await storage.replace(owner, File(image.path));
      }
      if (previous != null) await FileImage(previous).evict();
      if (mounted) {
        setState(() => _coverRevision++);
        ref.invalidate(localCoverProvider(owner));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update your cover photo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = widget.profile;
    final current = ref.watch(localCoverProvider(profile.id));
    final cover = current.value;
    final city = profile.city?.trim() ?? '';
    final bio = profile.bio?.trim() ?? '';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
                child: LayoutBuilder(
                  builder: (context, constraints) => SizedBox(
                    height: (constraints.maxWidth / 3).clamp(96, 144),
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            ValinorColors.surfaceLow,
                            ValinorColors.blueGray,
                            ValinorColors.blue,
                          ],
                          stops: [0, .64, 1],
                        ),
                      ),
                      child: cover == null
                          ? const SizedBox.expand()
                          : Image.file(
                              cover,
                              key: ValueKey(_coverRevision),
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.expand(),
                            ),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: AppSpacing.lg,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: ProfileAvatar(
                      radius: AppSpacing.xxxl,
                      displayName: profile.displayName,
                      avatarUri: profile.avatarUri,
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                end: AppSpacing.sm,
                top: AppSpacing.sm,
                child: IconButton.filledTonal(
                  tooltip: 'Edit cover photo',
                  onPressed: _busy || current.isLoading
                      ? null
                      : () => _changeCover(cover),
                  icon: const Icon(Icons.photo_camera_outlined),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(
                        profile.displayName,
                        style: theme.textTheme.titleLarge,
                      ),
                      TextButton(
                        onPressed: () => context.go(AppRoutes.profileEdit),
                        child: const Text('Edit profile'),
                      ),
                    ],
                  ),
                ),
                if (city.isNotEmpty)
                  Text(
                    city,
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    bio,
                    style: theme.textTheme.bodyMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
