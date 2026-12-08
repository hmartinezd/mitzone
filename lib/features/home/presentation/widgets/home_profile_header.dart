import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/valinor_colors.dart';
import '../../../../core/identity/current_user_provider.dart';
import '../../../profile/data/local_cover_storage.dart';
import '../../../profile/data/profile_providers.dart';
import '../../../profile/data/profile_image_encoder.dart';
import '../../../profile/data/staging_profile_media.dart';
import '../../../profile/domain/user_profile.dart';
import '../../../profile/presentation/widgets/profile_avatar.dart';

enum _CoverAction { pick, reposition, remove }

class HomeProfileHeader extends ConsumerStatefulWidget {
  const HomeProfileHeader({required this.profile, super.key});
  final UserProfile profile;

  @override
  ConsumerState<HomeProfileHeader> createState() => _HomeProfileHeaderState();
}

class _HomeProfileHeaderState extends ConsumerState<HomeProfileHeader> {
  bool _busy = false;
  int _coverRevision = 0;

  Future<void> _changeCover(
    File? previous,
    ProfileMedia? remote,
    bool staging,
  ) async {
    final owner = widget.profile.id;
    final key = (owner: owner, kind: ProfileMediaKind.cover);
    final storage = ref.read(coverStorageProvider);
    final picker = ref.read(coverPickerProvider);
    final hasCover = previous != null || remote != null;
    bool stillOwner() =>
        mounted && ref.read(currentUserIdProvider).value == owner;

    setState(() => _busy = true);
    try {
      final action = await showModalBottomSheet<_CoverAction>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Text('Cover photo'),
                subtitle: Text(
                  staging
                      ? 'Private to your account.'
                      : 'Saved only on this device.',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(hasCover ? 'Change photo' : 'Choose photo'),
                onTap: () => Navigator.pop(sheet, _CoverAction.pick),
              ),
              if (remote != null)
                ListTile(
                  leading: const Icon(Icons.crop_outlined),
                  title: const Text('Reposition cover photo'),
                  onTap: () => Navigator.pop(sheet, _CoverAction.reposition),
                ),
              if (hasCover)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Remove cover photo'),
                  onTap: () => Navigator.pop(sheet, _CoverAction.remove),
                ),
            ],
          ),
        ),
      );
      if (action == null || !stillOwner()) return;
      final selected = action == _CoverAction.pick
          ? await picker.pickFromGallery()
          : null;
      if (action == _CoverAction.pick && selected == null) return;
      if (!stillOwner()) return;

      if (staging) {
        final png = selected == null
            ? remote?.bytes
            : await encodeProfileImage(File(selected.path));
        if (!mounted || !stillOwner()) return;
        final alignment = action == _CoverAction.remove
            ? Alignment.center
            : await showDialog<Alignment>(
                context: context,
                builder: (_) => _CoverPositionDialog(
                  image: MemoryImage(png!),
                  initial: selected == null
                      ? remote!.alignment
                      : Alignment.center,
                ),
              );
        if (alignment == null || !stillOwner()) return;
        final client = Supabase.instance.client;
        final params = <String, dynamic>{
          'p_owner': owner,
          'p_x': alignment.x,
          'p_y': alignment.y,
        };
        if (action == _CoverAction.reposition) {
          await client.rpc<void>('reposition_my_cover', params: params);
        } else {
          params['p_png'] = selected == null ? null : base64Encode(png!);
          await client.rpc<void>('write_my_cover', params: params);
        }
        if (mounted) ref.invalidate(stagingProfileMediaProvider(key));
      } else {
        if (selected == null) {
          await storage.remove(owner);
        } else {
          await storage.replace(owner, File(selected.path));
        }
        if (previous != null) await FileImage(previous).evict();
        if (mounted) {
          setState(() => _coverRevision++);
          ref.invalidate(localCoverProvider(owner));
        }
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
    final staging = ref.watch(useStagingProfileMediaProvider);
    final current = staging ? null : ref.watch(localCoverProvider(profile.id));
    final cover = current?.value;
    final stored = staging
        ? ref.watch(
            stagingProfileMediaProvider((
              owner: profile.id,
              kind: ProfileMediaKind.cover,
            )),
          )
        : null;
    final remote = stored?.asData?.value;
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
                      child: remote != null
                          ? Image.memory(
                              remote.bytes,
                              fit: BoxFit.cover,
                              alignment: remote.alignment,
                              excludeFromSemantics: true,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.expand(),
                            )
                          : cover == null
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
                      ownerId: profile.id,
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                end: AppSpacing.sm,
                top: AppSpacing.sm,
                child: IconButton.filledTonal(
                  tooltip: 'Edit cover photo',
                  onPressed:
                      _busy ||
                          (current?.isLoading ?? stored?.isLoading ?? false)
                      ? null
                      : () => _changeCover(cover, remote, staging),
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

class _CoverPositionDialog extends StatefulWidget {
  const _CoverPositionDialog({required this.image, required this.initial});

  final ImageProvider image;
  final Alignment initial;

  @override
  State<_CoverPositionDialog> createState() => _CoverPositionDialogState();
}

class _CoverPositionDialogState extends State<_CoverPositionDialog> {
  late Alignment _alignment = widget.initial;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Position cover photo'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 3,
            child: Image(
              image: widget.image,
              fit: BoxFit.cover,
              alignment: _alignment,
            ),
          ),
          const Text('Horizontal position'),
          Slider(
            value: _alignment.x,
            min: -1,
            max: 1,
            semanticFormatterCallback: (value) =>
                'Horizontal position ${((value + 1) * 50).round()} percent',
            onChanged: (value) =>
                setState(() => _alignment = Alignment(value, _alignment.y)),
          ),
          const Text('Vertical position'),
          Slider(
            value: _alignment.y,
            min: -1,
            max: 1,
            semanticFormatterCallback: (value) =>
                'Vertical position ${((value + 1) * 50).round()} percent',
            onChanged: (value) =>
                setState(() => _alignment = Alignment(_alignment.x, value)),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _alignment),
          child: const Text('Save position'),
        ),
      ],
    );
  }
}
