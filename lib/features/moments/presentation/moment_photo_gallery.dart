import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../shared/widgets/mitzone_empty_state.dart';
import '../data/moment_photos_repository.dart';
import '../../profile/data/visitor_profile.dart';
import '../data/visitor_experiences.dart';

class MomentPhotoView extends ConsumerWidget {
  const MomentPhotoView({
    required this.photo,
    required this.thumbnail,
    required this.fit,
    this.visitor,
    this.onVisitorUnavailable,
    super.key,
  });

  final MomentPhoto photo;
  final bool thumbnail;
  final BoxFit fit;
  final VisitorTarget? visitor;
  final VoidCallback? onVisitorUnavailable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (photo: photo, thumbnail: thumbnail, visitor: visitor);
    final image = ref.watch(momentPhotoImageProvider(key));
    if (visitor != null &&
        onVisitorUnavailable != null &&
        image is AsyncData &&
        image.value == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) onVisitorUnavailable!();
      });
    }
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainer,
      child: image.when(
        skipLoadingOnRefresh: visitor == null,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: IconButton(
            tooltip: 'Retry photo',
            onPressed: () => ref.invalidate(momentPhotoImageProvider(key)),
            icon: const Icon(Icons.refresh),
          ),
        ),
        data: (bytes) => bytes == null
            ? const Center(child: Icon(Icons.image_not_supported_outlined))
            : Image.memory(
                bytes,
                fit: fit,
                width: double.infinity,
                height: double.infinity,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const Center(
                  child: Icon(Icons.image_not_supported_outlined),
                ),
              ),
      ),
    );
  }
}

class MomentPhotoGallery extends ConsumerStatefulWidget {
  const MomentPhotoGallery({
    required this.momentId,
    this.visitor,
    this.onVisitorUnavailable,
    super.key,
  });
  final VisitorTarget? visitor;
  final VoidCallback? onVisitorUnavailable;
  final String momentId;

  @override
  ConsumerState<MomentPhotoGallery> createState() => _MomentPhotoGalleryState();
}

class _MomentPhotoGalleryState extends ConsumerState<MomentPhotoGallery> {
  var controller = PageController(keepPage: false);
  int index = 0;
  bool busy = false;
  bool visitorAccessLost = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _change(
    MomentPhotoAction action, {
    String? photo,
    int? direction,
    bool pick = false,
  }) async {
    if (busy || widget.visitor != null) return;
    if (action == MomentPhotoAction.remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Remove this photo?'),
          content: const Text('The Moment stays in your private diary.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (!mounted || busy) return;
    setState(() => busy = true);
    try {
      final selection = pick
          ? await ref.read(momentPhotoPickerProvider).pickFromGallery()
          : null;
      if (!mounted || (pick && selection == null)) return;
      await ref
          .read(momentPhotosRepositoryProvider)
          .change(
            widget.momentId,
            action,
            photo: photo,
            direction: direction,
            source: selection == null ? null : File(selection.path),
          );
      if (!mounted) return;
      ref.invalidate(momentPhotoSummariesProvider);
      final refreshed = await ref.refresh(
        momentPhotosProvider(widget.momentId).future,
      );
      if (!mounted || refreshed.isEmpty) return;
      final selected = refreshed.indexWhere((entry) => entry.id == photo);
      final page = action == MomentPhotoAction.add
          ? refreshed.length - 1
          : selected >= 0
          ? selected
          : index.clamp(0, refreshed.length - 1);
      final previousController = controller;
      setState(() {
        index = page;
        controller = PageController(initialPage: page, keepPage: false);
      });
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => previousController.dispose(),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update this photo. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _denyVisitor() {
    if (!mounted || visitorAccessLost) return;
    setState(() => visitorAccessLost = true);
    widget.onVisitorUnavailable?.call();
  }

  @override
  Widget build(BuildContext context) {
    final visitor = widget.visitor;
    final provider = visitor == null
        ? momentPhotosProvider(widget.momentId)
        : visitorExperiencePhotosProvider((widget.momentId, visitor));
    if (visitor != null) {
      ref.listen(provider, (_, next) {
        if (next.asData?.value.isEmpty == true) _denyVisitor();
      });
    }
    final state = ref.watch(provider);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Moment photos')),
        body: SafeArea(
          top: false,
          child: visitorAccessLost
              ? const Center(child: Text('Photos unavailable'))
              : state.when(
                  skipLoadingOnRefresh: visitor == null,
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(provider),
                      child: const Text('Could not load photos. Retry'),
                    ),
                  ),
                  data: (photos) {
                    if (visitor != null && photos.isEmpty) {
                      return const Center(child: Text('Photos unavailable'));
                    }
                    final current = photos.isEmpty
                        ? null
                        : photos[index.clamp(0, photos.length - 1)];
                    final add = photos.length < momentPhotoLimit;
                    return Column(
                      children: [
                        if (busy) const LinearProgressIndicator(),
                        Expanded(
                          child: current == null
                              ? const Center(
                                  child: MitzoneEmptyState(
                                    title: 'No photos yet',
                                    message:
                                        'Add a photo to remember this experience.',
                                    icon: Icons.photo_library_outlined,
                                  ),
                                )
                              : PageView.builder(
                                  key: ObjectKey(controller),
                                  controller: controller,
                                  itemCount: photos.length,
                                  onPageChanged: (value) =>
                                      setState(() => index = value),
                                  itemBuilder: (_, offset) => Semantics(
                                    label:
                                        'Photo ${offset + 1} of ${photos.length}',
                                    image: true,
                                    child: MomentPhotoView(
                                      photo: photos[offset],
                                      thumbnail: false,
                                      visitor: visitor,
                                      onVisitorUnavailable: _denyVisitor,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: AppSpacing.sm,
                            children: [
                              if (current != null) ...[
                                Text(
                                  '${index.clamp(0, photos.length - 1) + 1} of ${photos.length}',
                                ),
                                if (visitor == null && current.isCover)
                                  const Chip(label: Text('Cover')),
                                if (visitor == null)
                                  PopupMenuButton<MomentPhotoAction>(
                                    tooltip: 'Photo options',
                                    enabled: !busy,
                                    onSelected: (action) => _change(
                                      action,
                                      photo: current.id,
                                      pick: action == MomentPhotoAction.replace,
                                    ),
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                        value: MomentPhotoAction.cover,
                                        child: Text('Use as cover'),
                                      ),
                                      const PopupMenuItem(
                                        value: MomentPhotoAction.replace,
                                        child: Text('Replace photo'),
                                      ),
                                      const PopupMenuItem(
                                        value: MomentPhotoAction.remove,
                                        child: Text('Remove photo'),
                                      ),
                                    ],
                                  ),
                                if (visitor == null)
                                  IconButton(
                                    tooltip: 'Move photo earlier',
                                    onPressed: busy || index <= 0
                                        ? null
                                        : () => _change(
                                            MomentPhotoAction.move,
                                            photo: current.id,
                                            direction: -1,
                                          ),
                                    icon: const Icon(Icons.arrow_back),
                                  ),
                                if (visitor == null)
                                  IconButton(
                                    tooltip: 'Move photo later',
                                    onPressed:
                                        busy || index >= photos.length - 1
                                        ? null
                                        : () => _change(
                                            MomentPhotoAction.move,
                                            photo: current.id,
                                            direction: 1,
                                          ),
                                    icon: const Icon(Icons.arrow_forward),
                                  ),
                              ],
                              if (visitor == null)
                                TextButton.icon(
                                  onPressed: busy || !add
                                      ? null
                                      : () => _change(
                                          MomentPhotoAction.add,
                                          pick: true,
                                        ),
                                  icon: const Icon(
                                    Icons.add_photo_alternate_outlined,
                                  ),
                                  label: Text(
                                    add
                                        ? 'Add photo'
                                        : '10 photo limit reached',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
}
